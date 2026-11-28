#!/usr/bin/env python3
"""Generate the tridirectional shader from the core.

    gen_tridirectional.py <dst.glsl> <core.glsl>

generate.py runs this on the core (source/bidirectional.glsl with every switch off) to write
shaders/tridirectional.glsl. gen_quaddirectional.py, gen_quintdirectional.py and foresight.py import its pass
machinery: LEVELS, chunk, block_id, add_binds, shift_lumas, fullres_luma and to_fullres.

WHAT IT BUILDS. A two-frame shader encodes only constant velocity: content seen in A and in B is placed on the straight
line between them, which under an acceleration a (px per interval^2) is wrong by a/8 px at mid-interval. Three frames
determine a quadratic, velocity and acceleration, so this shader fits one per texel and places content on it. It is
the core's pipeline plus a third luma pyramid, the flows between slots 1 and 2, a full-resolution flow level and a
quadratic final pass. Everything else (the block match, tie-breaking, regularisation, medians, caching) is the core's,
carried over by text transforms, so a change to the source reaches this shader when it is regenerated.

THE WINDOW. Binding FRAME2 makes the patched libplacebo deliver three frames (frame_mix_count = 3): the two that
straddle the output time and the temporally nearest third. The window is {prev2, prev, next} while the output sits in
the first half of a source interval and {prev, next, next2} in the second half.

SLOTS, NOT ROLES. Every pass works on fixed slots, 0, 1 and 2 in ascending time (HOOKED, FRAME1 and FRAME2; A, B and
C in texture names). Roles rotate within one window: at 24->60 two consecutive outputs share the window {S0, S1, S2}
while the straddling pair advances from (S0, S1) to (S1, S2). `pair_changed` reports that the window changed, so it is
the right invalidation signal for whatever is keyed on slots and the wrong one for whatever is keyed on roles: a
cached role-keyed flow would survive a rotation it should not. So the cached flows are the four adjacent-slot flows
F01, F10, F12 and F21 (FLOW_*_AB, _BA, _BC and _CB), and only the final pass knows roles, deriving them per output
frame from rts_mix. The anchor, the frame with a flow to each of the others, is then always slot 1, and for uniform
spacing the acceleration is a = F10 + F12 with no phase dependence. An N-frame window has N-1 adjacent slot pairs and
fits a polynomial of degree N-1; the quad and quint generators extend the scheme.

THE ALGEBRA. Let s in [0, 1] be the output's position across the straddling interval, f the flow across it and a the
acceleration. The constant-acceleration trajectory through the three frames displaces the straddling frames' content
by

    d(s) = f*s - (a/2)*s*(1-s)

the linear warp plus a correction that vanishes at both ends and peaks at a/8 mid-interval. Both warp directions take
the same correction (one trajectory, seen from either end). The final pass solves for a with non-uniform (VFR)
spacing; at a = 0 it is the bidirectional warp exactly.
"""
import pathlib
import re
import sys

import add_human_reading as READING   # the human-reading tail every n-directional shader carries (idle by default)

LEVELS = [("S", 16), ("E", 8), ("Q", 4), ("H", 2)]   # the pyramid below full resolution: level letter, divisor

# The frame binds of a pass that reads frames: binding FRAME2 is what declares the three-frame window.
THREE_BINDS = "//!BIND HOOKED\n//!BIND FRAME1\n//!BIND FRAME2"


def chunk(text):
    """Split a shader into per-pass blocks, each keeping its banner comments and its //!TEXTURE declarations."""
    lines = text.split("\n")
    blocks, cur = [], []
    for ln in lines:
        # A //!HOOK or //!TEXTURE line starts a new block, unless the block holds //!TEXTURE declarations and no
        # //!HOOK yet: then a HOOK attaches to those declarations, and a further TEXTURE joins them (a pass may own
        # more than one storage texture).
        if ln.startswith("//!HOOK") or ln.startswith("//!TEXTURE"):
            has_tex = any(l.startswith("//!TEXTURE") for l in cur)
            has_hook = any(l.startswith("//!HOOK") for l in cur)
            starts = not (has_tex and not has_hook)
        else:
            starts = False
        if starts and cur:
            blocks.append(cur)
            cur = []
        cur.append(ln)
    if cur:
        blocks.append(cur)
    # Move each block's trailing banner (the comment and blank lines after its last code line) to the head of the
    # next block, where it belongs.
    for i in range(len(blocks) - 1):
        b = blocks[i]
        j = len(b)
        while j > 0 and (b[j - 1].strip() == "" or b[j - 1].lstrip().startswith("//")):
            # Never peel back past directive lines.
            if b[j - 1].startswith("//!"):
                break
            j -= 1
        blocks[i + 1] = b[j:] + blocks[i + 1]
        del b[j:]
    return ["\n".join(b) for b in blocks]


def block_id(b):
    """(the //!SAVE name, the //!DESC text) of a block, each None when absent."""
    save = re.search(r"^//!SAVE (\S+)", b, re.M)
    desc = re.search(r"^//!DESC (.+)$", b, re.M)
    return (save.group(1) if save else None,
            desc.group(1).strip() if desc else None)


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: gen_tridirectional.py <dst.glsl> <core.glsl>")
    dst, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    text = READING.strip_tail(src.read_text())   # the core's own tail is not carried; this shader gets its own

    # Drop the core's file-header comment: it documents two-frame semantics (mix_t from HOOKED to NEXT) that are false
    # here. This file's banner takes its place.
    first = text.index("//!")
    text = text[first:]

    # SUB-PIXEL REFINEMENT IS A FIELD FEATURE, so it is off in the core and on here. The bidirectional shader is a pure
    # interpolator, and fractional flow only costs it resampling sharpness; this shader's product is the acceleration
    # field, where the integer lattice is the dominant error at low |a|. ACCEL_DEADBAND in the final pass pays back
    # what it costs the warp. The self-referenced fit (SUBPEL_SELFREF) rides with the refinement.
    for name in ("SUBPEL_REFINE", "SUBPEL_SELFREF"):
        n = text.count(f"const int {name} = 0;")
        assert n == 2, f"expected 2 {name} sites in the core, found {n}"
        text = text.replace(f"const int {name} = 0;", f"const int {name} = 1;")

    blocks = chunk(text)
    hook_blocks = [b for b in blocks if "//!HOOK" in b]
    # The core is its eight lumas (slots 0 and 1 at four levels), its cut statistic, its final pass and its flow
    # passes. A pass of any other kind needs its slots decided here, so it stops the build.
    n_flow = sum(1 for b in hook_blocks if re.match(r"FLOW_[SEQH]_(AB|BA)", block_id(b)[0] or ""))
    assert len(hook_blocks) == 10 + n_flow, \
        f"expected 10 core passes besides the {n_flow} flow passes, found {len(hook_blocks) - n_flow}"

    out = []

    def find(save, desc_frag=None):
        """The one block that saves `save` and whose description contains desc_frag."""
        cands = [b for b in blocks if block_id(b)[0] == save and
                 (desc_frag is None or desc_frag in (block_id(b)[1] or ""))]
        assert len(cands) == 1, f"lookup {save}/{desc_frag}: {len(cands)} matches"
        return cands[0]

    # -- per-block transforms, applied as the core streams through --------
    for b in blocks:
        save, desc = block_id(b)
        nb = b

        # LUMA_A is slot 0, and the core already reads HOOKED, so its body is correct unchanged. It only takes the
        # three frame binds.
        if save and re.fullmatch(r"LUMA_A_[SEQH]", save):
            nb = nb.replace("//!BIND HOOKED", THREE_BINDS)
            nb = nb.replace("[bi] downsample frame A", "[tri] downsample slot 0")

        # LUMA_B is slot 1. The core reads NEXT, which is slot 1 only in a two-frame window, so here it is named
        # FRAME1. LUMA_C (slot 2) follows it.
        elif save and re.fullmatch(r"LUMA_B_[SEQH]", save):
            lvl = save[-1]
            nb = nb.replace("//!BIND NEXT", THREE_BINDS)
            nb = nb.replace("NEXT_tex(NEXT_pos)", "FRAME1_tex(HOOKED_pos)")
            nb = nb.replace("[bi] downsample frame B", "[tri] downsample slot 1")
            div = dict(LEVELS)[lvl]
            nb += f"""

//!HOOK FRAME_MIX
{THREE_BINDS}
//!SAVE LUMA_C_{lvl}
//!WIDTH HOOKED.w {div} /
//!HEIGHT HOOKED.h {div} /
//!COMPONENTS 1
//!DESC [tri] downsample slot 2 to 1/{div} res (luma)
vec4 hook() {{
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}}"""

        elif save == "SCENE_DIFF":
            # The core's statistic covers slots 0-1; slots 1-2 follow. Both are functions of the window; the final
            # pass picks, by phase, which one belongs to the straddling pair.
            nb = nb.replace("[bi] scene-cut statistic (whole-frame luma difference)",
                            "[tri] scene-cut statistic, slots 0-1")
            nb += """

//!HOOK FRAME_MIX
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!SAVE SCENE_DIFF_BC
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [tri] scene-cut statistic, slots 1-2
vec4 hook() {
    const int N = 24;
    float acc = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            acc += abs(LUMA_B_S_tex(uv).r - LUMA_C_S_tex(uv).r);
        }
    }
    return vec4(acc / float(N * N), 0.0, 0.0, 0.0);
}"""

        elif save == "FRAME_MIX":
            nb = FINAL_PASS  # replaced wholesale, banner included

        out.append(nb)

        # -- after the core's last half-res pass: the slot-1 <-> slot-2 chains, then the full-res level --
        if save == "FLOW_H_BA" and desc and "pass 2" in desc:
            out.append(pair_walk(blocks))
            # Full-res level: lumas, then one refine per pair per direction, each seeded from the post-median H flow
            # emitted above.
            out.append(fullres_luma("A", 0, "HOOKED", THREE_BINDS, "tri"))
            out.append(fullres_luma("B", 1, "FRAME1", THREE_BINDS, "tri"))
            out.append(fullres_luma("C", 2, "FRAME2", THREE_BINDS, "tri"))
            out.append(to_fullres(find("FLOW_H_AB", "refine"), "AB", "tri"))
            out.append(to_fullres(find("FLOW_H_BA", "refine"), "BA", "tri"))
            out.append(to_fullres(shift_slot(find("FLOW_H_AB", "refine"), "H", "BC"), "BC", "tri"))
            out.append(to_fullres(shift_slot(find("FLOW_H_BA", "refine"), "H", "CB"), "CB", "tri"))

    result = "\n".join(out)

    # -- assertions: nothing two-frame-only survived --------------------------
    # Code only: a comment may name mix_t to say why it is not used. A stale reference in code would silently read a
    # uniform the patch fills only for num_mix == 2.
    code = "\n".join(l for l in result.split("\n")
                     if not l.lstrip().startswith("//"))
    for bad in ("BIND NEXT", "NEXT_tex(", "NEXT_pos", "NEXT_size", "NEXT_pt"):
        assert bad not in code, f"residual 2-frame reference in code: {bad}"
    assert not re.search(r"\bmix_t\b", code), \
        "mix_t survived in code -- it is only valid for num_mix == 2"
    hooks = result.count("//!HOOK")
    braces = result.count("{") - result.count("}")
    parens = result.count("(") - result.count(")")
    # every core pass once, a slot-1 <-> slot-2 copy of each flow pass, 4 slot-2 lumas, 1 cut statistic, 3 full-res
    # lumas and 4 full-res refines
    expected = len(hook_blocks) + n_flow + 4 + 1 + 3 + 4
    assert hooks == expected, f"expected {expected} passes, got {hooks}"
    assert braces == 0 and parens == 0, f"unbalanced: braces {braces}, parens {parens}"
    text = READING.add_tail(HEADER + result)
    dst.write_text(text, newline="\n")
    print(f"  {dst.name}: {hooks} passes ({len(hook_blocks)} from the core + 4 slot-2 lumas + 1 cut statistic + "
          f"{n_flow} slot-1 <-> slot-2 flow passes + 3 full-res lumas + 4 full-res refines), braces/parens balanced")


# ---------------------------------------------------------------------------
# The slot-1 <-> slot-2 flow chains: textual copies of the core's slot-0 <-> slot-1 passes with the luma pair shifted
# along by one. Everything else (search shape, TIE_MARGIN, regularisation, caching, medians) is the core's verbatim.
# They are cached: a flow between two fixed slots is a function of the window, so `pair_changed` is exactly its
# invalidation signal.
# ---------------------------------------------------------------------------
def pair_walk(blocks):
    """Slot 1 <-> slot 2, both directions, in the core's own pass order.

    A block that saves an A->B name, including a fused block that carries both directions in one dispatch, takes the
    BC tag; a block that saves a B->A name takes CB; shift_slot maps each block's cross-direction references to the
    other tag. The core's order matters: the passes that stay single-direction (the 1/8 refines, which read the other
    direction's coarse cache) run between the fused coarse search and the fused propagation, where the core puts them.
    """
    parts = ["""\
// =====================================================================
// SLOT 1 <-> SLOT 2 flow chains ([tri], generated): the core's slot-0 <->
// slot-1 passes with the luma pair shifted along by one, in the core's own
// order. The forward chain is the anchor's forward flow; the reverse closes
// a round trip on it (an unchecked flow is indistinguishable from real
// acceleration).
// ====================================================================="""]
    for b in blocks:
        save, _ = block_id(b)
        m = re.match(r"FLOW_([SEQH])_(AB|BA)", save or "")
        if not m:
            continue
        lvl, own = m.group(1), m.group(2)
        parts.append(shift_slot(b, lvl, "BC" if own == "AB" else "CB"))
    return "\n\n".join(parts)


def add_binds(nb, names):
    """Add a //!BIND line for each name the block does not bind yet.

    Inserted after the block's last //!BIND, which keeps the directive header contiguous. A read of an unbound texture
    is not an error the loader reports usefully: libplacebo disables the whole hook at run time and falls back to its
    own mixer, silently.
    """
    for n in names:
        if "//!BIND " + n + "\n" in nb:
            continue
        lines = nb.split("\n")
        i = max(k for k, l in enumerate(lines) if l.startswith("//!BIND"))
        lines.insert(i + 1, "//!BIND " + n)
        nb = "\n".join(lines)
    return nb


def shift_lumas(nb, la, lb):
    """Move every luma read in a block onto the pair (la, lb), at every level.

    Every level, not only the pass's own: the 1/8 refines also sample the 1/16 lumas (the Moire evidence behind the
    zero seed's gate). The placeholders keep the two substitutions from feeding each other (A -> B, then B -> C, would
    put both reads on C). Geometry identifiers (_pos, _pt, _size) are not rewritten: every slot's pyramid has the same
    geometry at a level, and LUMA_A's bind stays for them.
    """
    for lv in ("S", "E", "Q", "H"):
        touched = any(s % lv in nb for s in ("LUMA_A_%s_tex(", "LUMA_B_%s_tex(",
                                             "//!BIND LUMA_A_%s\n", "//!BIND LUMA_B_%s\n"))
        if not touched:
            continue
        nb = re.sub(r"\bLUMA_B_%s_tex\(" % lv, "__LB__(", nb)
        nb = re.sub(r"\bLUMA_A_%s_tex\(" % lv, "__LA__(", nb)
        nb = nb.replace("__LB__(", "LUMA_%s_%s_tex(" % (lb, lv))
        nb = nb.replace("__LA__(", "LUMA_%s_%s_tex(" % (la, lv))
        # Bind both lumas of every level the pass touches, whether or not its code reads both, so a shifted copy
        # never binds less than the pass it copies (an unbound read disables the hook; see add_binds).
        nb = add_binds(nb, ["LUMA_%s_%s" % (x, lv) for x in (la, lb)])
    return nb


def shift_slot(b, lvl, tag):
    """Shift a core flow pass one slot later: A->B becomes B->C (tag BC), B->A becomes C->B (tag CB)."""
    nb = shift_lumas(b, "B", "C")
    # LUMA_A's bind stays though no read of it survives: the body still takes texel geometry from LUMA_A_*_pt, _pos
    # and _size, which exist only while the texture is bound (without it the shader fails to load, and libplacebo
    # silently falls back to its own mixer).
    # Same-direction flow references take the pair tag; a cross-direction reference (the reverse flow, read for a
    # round-trip check) takes the reversed tag. The block's own direction is read from its //!SAVE line.
    own = "BA" if re.search(r"^//!SAVE FLOW_[SEQH]_BA", nb, re.M) else "AB"
    other = "BA" if own == "AB" else "AB"
    nb = re.sub(rf"FLOW_([SEQH])_{other}", rf"FLOW_\1_{tag[::-1]}", nb)
    nb = re.sub(rf"FLOW_([SEQH])_{own}", rf"FLOW_\1_{tag}", nb)
    # descriptions and comments: slot names for A and B
    nb = nb.replace("flow search A->B and B->A", "flow search slot1->slot2 and slot2->slot1")
    nb = nb.replace("flow A->B", "flow slot1->slot2")
    nb = nb.replace("propagation AB", "propagation slot1->slot2")
    nb = nb.replace("data check AB", "data check slot1->slot2")
    nb = nb.replace("flow B->A", "flow slot2->slot1")
    nb = nb.replace("[bi]", "[tri]")
    return nb


# ---------------------------------------------------------------------------
# THE FULL-RESOLUTION LEVEL, a field feature like sub-pixel refinement and absent from the bidirectional shader for the
# same reason: an interpolator gains little from flows finer than its warp can express, while the acceleration and
# jerk fields, built from several flows, inherit every halving of the flow quantum.
#
# Each full-res refine is the H refine moved one level down. It is seeded from the post-median H flow: the medians stay
# at H, because full-res medians would be the most expensive passes in the shader and the isolated false matches they
# remove are gone before the seed is handed over. The radius-2 search, the tie-breaking, the regularisation toward the
# seed and the sub-pixel fit are the H pass's, now on a 1-px lattice, and the level is storage-cached like the others.
# ---------------------------------------------------------------------------
def fullres_luma(letter, slot_index, frame_tex, binds, tag):
    """The full-res luma pass LUMA_<letter>_F of one slot, read from frame_tex."""
    return f"""\
//!HOOK FRAME_MIX
{binds}
//!SAVE LUMA_{letter}_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [{tag}] slot {slot_index} luma at full res
vec4 hook() {{
    return vec4(dot({frame_tex}_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}}"""


def to_fullres(h_block, pair, tag):
    """Turn an H-level refine pass (slot-shifted first if needed) into the full-res refine for the same pair.

    Save and cache one level down, seed from the post-median H flow, read the full-res lumas at full-res geometry, and
    match A against B with a 5x5 SAD.
    """
    nb = h_block
    nb = nb.replace(f"FLOW_H_{pair}", f"FLOW_F_{pair}")   # save + cache + stores
    nb = nb.replace(f"FLOW_Q_{pair}", f"FLOW_H_{pair}")   # seed: one level up
    nb = re.sub(r"\bLUMA_([A-F])_H", r"LUMA_\1_F", nb)    # every slot's half-res luma becomes its full-res luma
    nb = nb.replace("3x3_h", "3x3_f")
    # The A-against-B SAD widens to 5x5 at this level only. A full-res 3x3 sees half the context per axis that the
    # H-level 3x3 does, and on smooth texture at small displacement its valley flattens and the estimate scatters.
    # The sum is scaled to its 3x3 equivalent so REFINE_REG_LAMBDA keeps its meaning; TIE_MARGIN is relative and
    # unaffected. The contrast window stays 3x3 (this level does not call it).
    nb = re.sub(
        r"float sad3x3_f(2?)\(vec2 (\w+), vec2 (\w+)\) \{\n"
        r"    float s = 0\.0;\n"
        r"    for \(int y = -1; y <= 1; y\+\+\) \{\n"
        r"        for \(int x = -1; x <= 1; x\+\+\) \{",
        "float sad5x5_f\\1(vec2 \\2, vec2 \\3) {\n"
        "    float s = 0.0;\n"
        "    for (int y = -2; y <= 2; y++) {\n"
        "        for (int x = -2; x <= 2; x++) {",
        nb)
    nb = nb.replace("sad3x3_f", "sad5x5_f")   # every name, sad3x3_f_self included (its loop stays 3x3)
    # Scale the widened sum back to 3x3-equivalent magnitude.
    nb = re.sub(r"(float sad5x5_f2?\(.*?\n)(    \}\n    return s;)",
                lambda m: m.group(1) + "    }\n    return s * (9.0 / 25.0);",
                nb, flags=re.S)
    nb = nb.replace("//!WIDTH HOOKED.w 2 /", "//!WIDTH HOOKED.w")
    nb = nb.replace("//!HEIGHT HOOKED.h 2 /", "//!HEIGHT HOOKED.h")
    nb = nb.replace("(half res)", "(full res)")
    nb = re.sub(r"\[(bi|tri|quad)\] refine", f"[{tag}] refine", nb)
    return nb


# ---------------------------------------------------------------------------
FINAL_PASS = """\
// ---------------------------------------------------------------------
// Final pass: TRIDIRECTIONAL warp -- quadratic (constant-acceleration)
// placement, full resolution.
//
// The bidirectional warp assumes constant velocity across the straddling
// interval: content moves f*s by output time s. Three frames determine a
// quadratic, and the constant-acceleration trajectory through them puts
// the straddling frames' content at
//
//     d(s) = f*s - (a/2)*s*(1-s)
//
// -- the linear warp plus a correction that vanishes at both endpoints
// and peaks at a/8 mid-interval. Both warp directions get the same
// +(a/2)*s*(1-s) term on their sample position (one trajectory, seen
// from either end). At a = 0 this pass is the bidirectional final pass
// exactly.
//
// EVERYTHING READ HERE IS SLOT-KEYED. The four flows are between fixed
// adjacent slots, so they are functions of the window and the core's
// caching holds for them unmodified. This pass alone knows ROLES, and it
// derives them per output frame from rts_mix without recomputing anything.
//
// WARP ON H, MEASURE ON F. The full-res flows are the finest measurement
// and feed the acceleration estimate, which wants them without the
// medians' smoothing. The warp keeps the median-filtered half-res flows:
// the full-res level has no medians, and its scatter would move pixels.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND SCENE_DIFF
//!BIND SCENE_DIFF_BC
//!BIND FLOW_H_AB
//!BIND FLOW_H_BC
//!BIND FLOW_F_AB
//!BIND FLOW_F_BA
//!BIND FLOW_F_BC
//!BIND FLOW_F_CB
//!SAVE FRAME_MIX
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [tri] motion-compensated warp (quadratic placement)

// The bidirectional shader's cut threshold (see its final pass).
const float SCENE_CUT_DIFF = 0.125;

// Acceleration clamp, in full-res px per straddle-interval^2. A physical
// bound, not a tuning knob: sustained acceleration beyond a few px per
// frame^2 leaves the search's ~23 px per frame reach within a few frames,
// so anything much past this is estimation noise. Clamping it degrades the
// shader toward the bidirectional warp instead of warping on noise. Set by
// that reasoning, not by a sweep.
const float ACCEL_MAX_PX = 16.0;

// Acceleration is a SMALL RESIDUAL of two large, near-cancelling flows:
// under smooth motion the anchor's two outgoing flows point opposite ways,
// and what survives their sum is the acceleration. So it needs a gate;
// ungated, a constant-velocity pan, whose true acceleration is zero, is
// warped on noise. Two different things stop the flows cancelling:
//
//   OCCLUSION: one flow matched unrelated content. The residual is junk.
//   REVERSAL:  the object turned around. Both flows are good matches
//              pointing the same way, and the residual is the largest,
//              most REAL acceleration in the scene.
//
// A gate on magnitude cannot tell them apart and discards the signal where
// it is strongest. Round-trip consistency can: a reversal round-trips
// perfectly and an occlusion cannot. Judge the answer's provenance, not its
// size. Thresholds in px of round-trip error, set by a sweep.
const float ACCEL_TRUST_LO = 2.0;
const float ACCEL_TRUST_HI = 5.0;

// DEADBAND on the acceleration the WARP uses -- not on the field the
// diagnostics report: a sensing consumer wants what was measured, an
// interpolator only what is safe to move pixels with.
//
// Sub-pixel refinement lifts the flow off the integer lattice, which makes
// the field usable at low |a|, but on content whose true acceleration is
// zero the field keeps a heavy tail (p99 about 3.9 px/interval^2 on a
// constant-velocity pan), and the correction would warp on it.
//
// In px/interval^2, so it reads against the field directly; HI = 0
// disables it. 0.5/1.5 is the knee of a sweep: narrower leaves noise on
// constant-velocity content, wider starts to cost oscillating content its
// real correction. Suppressing corrections below ~1 px/interval^2 costs at
// most a/8 ~ 0.12 px of placement, which is not visible.
const float ACCEL_DEADBAND_LO = 0.5;
const float ACCEL_DEADBAND_HI = 1.5;

// TRI_DIAG -- in-shader diagnostic output: the estimator's internal fields,
// readable without a separate visualiser.
//
//   0 = normal interpolated output
//   1 = the quadratic CORRECTION, i.e. how far this texel is being moved off
//       the constant-velocity straight line, in px
//   2 = the ACCELERATION field, in px per interval^2
//   3 = acceleration MAGNITUDE as a heat map, full scale at ACCEL_DIAG_FS
//   4 = acceleration magnitude as LINEAR LUMA -- a measurement mode, so a
//       whole-frame average is proportional to mean |a|. No marker.
//
// Modes 1 and 2 encode a 2D vector in R and G around a mid-grey zero, so
// mid-grey means "nothing here" and the hue gives the direction. Mode 3
// discards direction and shows only magnitude, which is easier to read when
// the question is "is there any acceleration in this shot at all".
//
// A MODE MARKER, a solid block of one colour per mode, is burned into the
// top-left corner whenever TRI_DIAG is non-zero. On real footage a screen
// of near-uniform mid-grey is the common result, since ordinary camera
// motion carries little acceleration; the marker tells "mode active, field
// near zero" apart from "my edit did not take effect".
const int TRI_DIAG = 0;

// Full-scale values for the diagnostic encodings, in real units, so a pixel
// converts back to a number. They are set for real footage, whose camera
// motion carries one to two orders of magnitude less acceleration than
// synthetic tests: raise them for synthetic tests, lower them to see
// subtler motion.
const float ACCEL_DIAG_FS = 2.0;   // px/interval^2 at full scale (modes 2, 3)
const float CORR_DIAG_FS  = 0.25;  // px of correction at full scale (mode 1)

// Mode marker: a solid block in the top-left corner, 24px square.
vec4 tri_diag_marker() {
    if (TRI_DIAG == 1) return vec4(1.0, 0.2, 0.2, 1.0);   // red   -- correction
    if (TRI_DIAG == 2) return vec4(0.2, 0.6, 1.0, 1.0);   // blue  -- acceleration
    return vec4(0.2, 1.0, 0.3, 1.0);                      // green -- magnitude
}

vec4 hook() {
    // ---- roles, derived per output frame from slot-keyed fields ----
    // rts_mix[1] > 0 means slot 1 is still in the future, so the output sits
    // in the FIRST interval (slots 0-1). Otherwise it sits in the second.
    bool first_half = rts_mix[1] > 0.0;

    float tA = first_half ? rts_mix[0] : rts_mix[1];
    float tB = first_half ? rts_mix[1] : rts_mix[2];
    float L  = tB - tA;                       // straddle interval, > 0
    float s  = clamp((0.0 - tA) / L, 0.0, 1.0);

    // Straddling flow: slots 0-1 or slots 1-2.
    vec2 f_fwd = (first_half ? FLOW_H_AB_tex(HOOKED_pos).xy
                             : FLOW_H_BC_tex(HOOKED_pos).xy) * 2.0 * HOOKED_pt;

    // Cut inside the straddling pair: reproduce the cut (core behaviour).
    float cut_straddle = first_half ? SCENE_DIFF_tex(vec2(0.5)).r
                                    : SCENE_DIFF_BC_tex(vec2(0.5)).r;
    if (cut_straddle > SCENE_CUT_DIFF) {
        if (first_half)
            return s < 0.5 ? HOOKED_tex(HOOKED_pos) : FRAME1_tex(HOOKED_pos);
        return s < 0.5 ? FRAME1_tex(HOOKED_pos) : FRAME2_tex(HOOKED_pos);
    }

    // ---- acceleration: the anchor is ALWAYS slot 1 ----
    // Whichever half the output sits in, slot 1 is the frame with two
    // outgoing flows inside the window, so the solve has no phase
    // dependence at all. f10 and f12 are its flows toward slots 0 and 2.
    vec2 f10 = FLOW_F_BA_tex(HOOKED_pos).xy * HOOKED_pt;
    vec2 f12 = FLOW_F_BC_tex(HOOKED_pos).xy * HOOKED_pt;

    // Quadratic through slot 1's three sampled positions, in units of the
    // straddle interval. For uniform spacing tau0 = -1 and tau2 = +1, and
    // this reduces to a = f10 + f12: the two flows cancel under constant
    // velocity and whatever survives IS the acceleration. Written out in
    // full so non-uniform (VFR) spacing is exact rather than assumed away.
    float tau0 = (rts_mix[0] - rts_mix[1]) / L;
    float tau2 = (rts_mix[2] - rts_mix[1]) / L;
    vec2 accel = 2.0 * (f12 * tau0 - f10 * tau2)
               / (tau2 * tau0 * (tau2 - tau0));

    // A cut between slot 1 and the far slot does not stop the straddling
    // pair being blendable -- it only makes the acceleration meaningless. So
    // zero it and degrade exactly to bidirectional, rather than cutting.
    float cut_far = first_half ? SCENE_DIFF_BC_tex(vec2(0.5)).r
                               : SCENE_DIFF_tex(vec2(0.5)).r;
    if (cut_far > SCENE_CUT_DIFF)
        accel = vec2(0.0);

    // ---- confidence: round-trip BOTH of the anchor's flows ----
    // Follow each flow out and back. Content visible in both frames lands
    // where it started; occluded content does not. Both are checked at slot
    // 1's own grid, and the worse of the two decides -- a texel has to
    // survive both to be believed, because the acceleration is built from
    // both and either being wrong is enough to ruin it.
    vec2 r10 = FLOW_F_AB_tex(HOOKED_pos + f10).xy * HOOKED_pt;
    float rt10 = length(f10 + r10) / length(HOOKED_pt);

    vec2 r12 = FLOW_F_CB_tex(HOOKED_pos + f12).xy * HOOKED_pt;
    float rt12 = length(f12 + r12) / length(HOOKED_pt);

    accel *= 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(rt10, rt12));

    // NO SPANNING slot-0 -> slot-2 TEST, by a count of degrees of freedom.
    // Three frames give TWO unknown displacements and THREE measurements, so
    // exactly ONE redundancy, and the triangle identity d01 + d12 == d02
    // spends it constraining their SUM. Acceleration is their DIFFERENCE,
    // orthogonal to it, so the constraint cannot touch it: a common-mode
    // error, which is what a moving edge produces, is invisible to it by
    // construction. Validating acceleration needs a FOURTH frame.

    vec2 amax = ACCEL_MAX_PX * HOOKED_pt;
    accel = clamp(accel, -amax, amax);

    // ---- quadratic placement: linear warp plus the s(1-s) correction ----
    // The warp's copy of the acceleration, deadbanded; `accel` itself is left
    // alone so TRI_DIAG still reports the measurement rather than the gate.
    vec2 accel_w = accel;
    if (ACCEL_DEADBAND_HI > 0.0)
        accel_w *= smoothstep(ACCEL_DEADBAND_LO, ACCEL_DEADBAND_HI,
                              length(accel / HOOKED_pt));

    vec2 corr = 0.5 * accel_w * s * (1.0 - s);

    if (TRI_DIAG != 0) {
        // Mode 4 is a MEASUREMENT mode, not an eyeball mode: |a| as linear
        // luma, so a whole-frame average is directly proportional to the mean
        // acceleration in the frame and the field reduces to one number per
        // frame (ffmpeg's signalstats, for example). No marker, deliberately:
        // a 24x24 patch would bias that average.
        if (TRI_DIAG == 4)
            return vec4(vec3(clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS,
                                   0.0, 1.0)), 1.0);

        // Mode marker first, so an active-but-empty diagnostic is never
        // mistaken for an edit that did not take effect.
        if (HOOKED_pos.x < 24.0 * HOOKED_pt.x && HOOKED_pos.y < 24.0 * HOOKED_pt.y)
            return tri_diag_marker();

        if (TRI_DIAG == 1)
            return vec4(0.5 + (corr / HOOKED_pt) * (0.5 / CORR_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 2)
            return vec4(0.5 + (accel / HOOKED_pt) * (0.5 / ACCEL_DIAG_FS), 0.5, 1.0);

        // Mode 3: magnitude only, blue -> cyan -> red across 0..ACCEL_DIAG_FS.
        float m = clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS, 0.0, 1.0);
        vec3 c = m < 0.5 ? mix(vec3(0.0, 0.0, 0.25), vec3(0.0, 0.9, 0.9), m * 2.0)
                         : mix(vec3(0.0, 0.9, 0.9), vec3(1.0, 0.1, 0.0), (m - 0.5) * 2.0);
        return vec4(c, 1.0);
    }

    vec2 uv_a = HOOKED_pos - f_fwd * s + corr;
    vec2 uv_b = HOOKED_pos + f_fwd * (1.0 - s) + corr;

    vec4 sa = first_half ? HOOKED_tex(uv_a) : FRAME1_tex(uv_a);
    vec4 sb = first_half ? FRAME1_tex(uv_b) : FRAME2_tex(uv_b);

    return mix(sa, sb, s);
}"""

HEADER = """\
// =====================================================================
// GENERATED FILE -- DO NOT EDIT. Made by interpolation/n-directional/generators/gen_tridirectional.py,
// run by generators/generate.py, from the core: source/bidirectional.glsl with every switch off.
// Edit the source or the generator and run generate.py.
//
// TRIDIRECTIONAL INTERPOLATION. A two-frame shader encodes only constant
// velocity, so it places an inserted frame's content at the constant-
// velocity midpoint -- wrong by a/8 px under acceleration a. This shader
// binds THREE frames (the straddling pair plus the temporally nearest
// outer frame), adds the flows between slots 1 and 2, solves per-texel
// acceleration from slot 1's two outgoing flows, and places content on the
// quadratic trajectory instead of the straight line. With zero estimated
// acceleration it is the bidirectional warp exactly.
//
// Slots 0, 1 and 2 are HOOKED, FRAME1 and FRAME2 (A, B and C in texture
// names). Over the core it adds the slot-2 lumas and cut statistic, a
// slot-1 <-> slot-2 copy of every flow pass, a full-resolution flow level
// and the quadratic final pass, and it switches on the core's sub-pixel
// refinement and self-referenced fit.
// =====================================================================

"""


if __name__ == "__main__":
    main()
