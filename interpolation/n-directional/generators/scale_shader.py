#!/usr/bin/env python3
"""Rescale a shader of this family for a larger frame.

    ./scale_shader.py <in.glsl> <out.glsl> <factor>
        <factor> is a power of two above 1: how many times larger the frame is (generate.py uses 2 for the 4K twin)

WHY. Every rule in the tracker is in pixels and frames: the coarse level is 1/16 of the frame, the search reaches
about 23 px per frame, the block matcher's windows are 5x5 texels of their level, and the thresholds are tuned on
1280x720 synthetic scenes and 1080p footage. At twice the pixel count every motion is twice as many pixels while the
reach, the windows and the thresholds stay where they were: the reach halves as a fraction of the screen, the coarse
level sees half the context, and the picture comes out differently.

WHAT IT DOES. Multiplies every pyramid level's divisor by the factor -- `//!WIDTH HOOKED.w 16 /` becomes `32 /` for a
factor of 2 -- so each level of the larger frame has the texel count the shader was tuned on. Everything expressed in
a level's own texels is then unchanged by construction: the search radius, the matching windows, the regularisation,
the cost margins, the propagation reach, the medians, and the hand-offs between two pyramid levels
(`FLOW_<coarser>_... * 2.0 * LUMA_x_<finer>_pt` keeps its 2.0, since both levels scale alike). What changes is
everything measured against the frame, which does not scale:
  - the hand-off from the half-resolution level to a full-resolution flow level, `* 2.0 * LUMA_x_F_pt`, becomes 2.0
    times the factor (the full-resolution level is the frame);
  - half-resolution flow converted to the frame's pixels, `* 2.0 * HOOKED_pt` (the warp, and a reading tail's copy
    of the final pass), likewise; quarter-resolution flow, `* 4.0 * HOOKED_pt`, becomes 4.0 times the factor;
  - every quantity in the frame's pixels (a `const float` named *_PX, *_DIAG_FS or *_MACHINE_FS_*, a region
    `N.N * HOOKED_pt.x`, the texture-energy taps, the print lattice's samplers) is multiplied by the factor, so the
    shader's judgement is the same fraction of the screen and a painted field is comparable with the original's; a
    machine reader decodes a scaled shader's field at the scaled full scale, and the field is in the frame's own
    pixels. The print lattice's cost budget divides by the factor instead.
The full-resolution flow level's reads (`FLOW_F_... * HOOKED_pt`, one texel per pixel) are correct as they are and are
left alone; so are the edge masks' one-pixel neighbourhoods (an edge is an edge at any size). The tool counts every
hand-off in the file against what it classified and refuses a shader with a pixel use it does not know.

The storage caches are declared at literal sizes chosen for 4K at the original divisors, so a scaled shader at 4K
still fits them. The output is a generated file; generate.py remakes it from the source.
"""
import pathlib
import re
import sys

src = pathlib.Path(sys.argv[1])
dst = pathlib.Path(sys.argv[2])
spec = sys.argv[3]
FACTOR = int(spec)              # how many times larger the frame is than the one the shader was tuned on
assert FACTOR > 1 and (FACTOR & (FACTOR - 1)) == 0, "the factor must be a power of two above 1"
LEVELS = ("S", "E", "Q", "H")
DIV = {16: "S", 8: "E", 4: "Q", 2: "H"}
t = src.read_text(encoding="utf-8")
report = []

# 1. the pyramid divisors (the reading tail's 1/8-res passes are sized the same way and scale the same way)
n_div = {}
def div(m):
    n = int(m.group(2)); lv = DIV[n]
    n_div[lv] = n_div.get(lv, 0) + 1
    return "%s%d /" % (m.group(1), n * FACTOR)
t = re.sub(r"^(//!(?:WIDTH|HEIGHT) HOOKED\.[wh] )(16|8|4|2) /$", div, t, flags=re.M)
assert set(n_div) == set(LEVELS), "levels found: %s" % sorted(n_div)
report.append("divisors " + " ".join("%s:%d" % (lv, n_div[lv]) for lv in LEVELS))
# ... and the outline adoption's coarse grid: a cell is 8 quarter-resolution texels, sized `HOOKED.w 31 + 32 /` (a
# ceiling), so it scales like the quarter level; left alone it would be correct but larger than it needs to be
n_grid = [0]
def grid(m):
    n_grid[0] += 1; c = 32 * FACTOR
    return "%s%d + %d /" % (m.group(1), c - 1, c)
t = re.sub(r"^(//!(?:WIDTH|HEIGHT) HOOKED\.[wh] )31 \+ 32 /", grid, t, flags=re.M)
if n_grid[0]:
    report.append("adopt grid %d -> %d px" % (n_grid[0], 32 * FACTOR))
# ... and the print lattice's 1/8-level grids: a fused pass is two halves of N cells' slots each,
# `HOOKED.w 8 / N * 2 *`, so its divisor scales like the 1/8 level itself
n_pgrid = [0]
def pgrid(m):
    n_pgrid[0] += 1
    return "%s%d /%s" % (m.group(1), 8 * FACTOR, m.group(2))
t = re.sub(r"^(//!WIDTH HOOKED\.w )8 /((?: \d+ \*)? 2 \*)$", pgrid, t, flags=re.M)
if n_pgrid[0]:
    report.append("print grids %d" % n_pgrid[0])

# 2. the hand-offs between levels. Those between two pyramid levels keep their 2.0 and are matched only so that every
#    hand-off in the file is accounted for; the half-resolution -> full-resolution one takes the factor.
n_total = len(re.findall(r"\* 2\.0 \* LUMA_[A-E]_[EQHF]_pt", t))
n_hand = {}
# A pruned file (generate.py's header says PRUNE=2) has lost the B->A twin at some levels and carries only the A->B
# hand-off there, so it needs at least one per level; an unpruned file needs one per direction.
pruned = "PRUNE=" in t[:4000]
for coarse, fine in (("S", "E"), ("E", "Q"), ("Q", "H"), ("H", "F")):
    ratio = 2.0 * FACTOR if fine == "F" else 2.0
    # a hand-off reads the coarser flow on the same line, or -- the 1/8 refine -- from the `seeds` it loaded from the
    # coarse level on the line before
    src_forms = r"FLOW_%s_[A-E]{2}\w*(?:_tex\(|, )[^;]*?" % coarse
    if coarse == "S":
        for b in t.split("//!HOOK FRAME_MIX"):
            if "seeds.xy * 2.0 * LUMA_" in b:
                assert re.search(r"vec4 seeds = (?:imageLoad\()?FLOW_S_", b), "a pass converts `seeds` it did not load from the coarse level"
        # the global-motion seed: the frame's shift, found at the coarse level, handed to the 1/8 level's prior -- a
        # coarse-to-1/8 hand-off like any other
        src_forms = r"(?:%s|seeds\.(?:xy|zw)|GLOBAL_SHIFT_tex\(vec2\(0\.5\)\)\.xy)" % src_forms
    pat = re.compile(r"(%s) \* 2\.0 \* (LUMA_[A-E]_%s_pt)" % (src_forms, fine))
    t, n = pat.subn(lambda m: "%s * %.1f * %s" % (m.group(1), ratio, m.group(2)), t)
    n_hand[coarse + fine] = n
    if fine != "F":
        assert n >= (1 if pruned else 2), "hand-off %s -> %s: found %d (expected %s)" % (
            coarse, fine, n, "at least one in a pruned file" if pruned else "one per direction at least")
assert sum(n_hand.values()) == n_total, ("hand-offs in the file: %d, classified: %d" % (n_total, sum(n_hand.values())))
report.append("hand-offs " + " ".join("%s:%d" % kv for kv in n_hand.items() if kv[1]))

# 3. half-resolution flow to the frame's pixels, wherever it is read that way (the warp; a reading tail's copy of the
#    final pass): every such line must be reading a half-resolution flow
conv = "* %.1f * HOOKED_pt" % (2.0 * FACTOR)
n_warp = 0
lines = t.split("\n")
for i, l in enumerate(lines):
    if "* 2.0 * HOOKED_pt" in l and not l.strip().startswith("//"):
        assert "FLOW_H_" in l, "a '* 2.0 * HOOKED_pt' that is not a half-resolution flow read: " + l.strip()[:100]
        lines[i] = l.replace("* 2.0 * HOOKED_pt", conv); n_warp += l.count("* 2.0 * HOOKED_pt")
# ... and quarter-resolution flow to the frame's pixels (the warp vote's reads of the B -> A field)
convq = "* %.1f * HOOKED_pt" % (4.0 * FACTOR)
n_q = 0
for i, l in enumerate(lines):
    if "* 4.0 * HOOKED_pt" in l and "FLOW_Q_" in l and not l.strip().startswith("//"):
        lines[i] = l.replace("* 4.0 * HOOKED_pt", convq); n_q += l.count("* 4.0 * HOOKED_pt")
t = "\n".join(lines)
assert n_warp >= 1, "no half-resolution-to-frame conversion found"
report.append("H->frame %d -> %.1f" % (n_warp, 2.0 * FACTOR))
if n_q:
    report.append("Q->frame %d -> %.1f" % (n_q, 4.0 * FACTOR))

# 4. constants in the frame's pixels
n_px = []
def px(m):
    v = float(m.group(2)) * FACTOR
    n_px.append("%s %s->%g" % (m.group(1), m.group(2), v))
    return "const float %s = %s;" % (m.group(1), ("%.1f" % v) if v == int(v) else repr(v))
t = re.sub(r"const float (\w+(?:_PX|_DIAG_FS|_MACHINE_FS_\w+)) = ([0-9.]+);", px, t)
report.append("px constants x%d: %s" % (FACTOR, ", ".join(sorted(set(n_px))) or "none"))
# ... and regions measured in the frame's pixels (`24.0 * HOOKED_pt.x`: a corner swatch), likewise
n_reg = []
def reg(m):
    v = float(m.group(1)) * FACTOR
    n_reg.append("%s->%g" % (m.group(1), v))
    return "%.1f * HOOKED_pt.%s" % (v, m.group(2))
t = re.sub(r"\b(\d+\.\d+) \* HOOKED_pt\.([xy])\b", reg, t)
if n_reg:
    report.append("px regions x%d: %s" % (FACTOR, ", ".join(sorted(set(n_reg)))))
# ... and the coarse texture-energy passes, one per frame: each block's four taps sit 1 px from its centre and its
# gradient steps 2 px, both in the frame's pixels, so both scale with the frame (the pass itself is a 1/4-resolution
# level and took its factor in step 1). The second frame's pass reads NEXT_pt, which no other pass of the family uses
# -- step 6 checks it too, or a scaled A beside an unscaled B would bias every score.
n_en = 0
for fr in ("HOOKED", "NEXT"):
    tap = "(vec2(float(i), float(j)) * 2.0 - 1.0) * %s_pt;" % fr
    grad = "abs(lum_q(p + vec2(2.0, 0.0) * %s_pt) - c) + abs(lum_q(p + vec2(0.0, 2.0) * %s_pt) - c)" % (fr, fr)
    lum = "float lum_q(vec2 p) { return dot(%s_tex(p).rgb" % fr
    if fr == "NEXT" and t.count(lum) == 0:   # the fade compensation wraps frame B's read in gg_b(...)
        lum = "float lum_q(vec2 p) { return gg_b(dot(%s_tex(p).rgb" % fr
    assert t.count(tap) == t.count(grad) == t.count(lum) <= 1, "an energy pass for %s not in its known form" % fr
    if t.count(tap):
        t = t.replace(tap, "(vec2(float(i), float(j)) * 2.0 - 1.0) * ENERGY_FRAME_PX * %s_pt;" % fr)
        t = t.replace(grad, "abs(lum_q(p + vec2(2.0, 0.0) * ENERGY_FRAME_PX * %s_pt) - c) + "
                            "abs(lum_q(p + vec2(0.0, 2.0) * ENERGY_FRAME_PX * %s_pt) - c)" % (fr, fr))
        t = t.replace(lum, "const float ENERGY_FRAME_PX = %.1f;   // (scale_shader) the frame's pixels per original pixel\n%s"
                      % (FACTOR, lum))
        n_en += 1
assert n_en in (0, 2), "one frame's energy pass without the other's"
if n_en:
    report.append("energy taps x%d (both frames)" % FACTOR)

# 5. the print lattice's luma samplers: the passes work in TUNED pixels (8 per 1/8 cell, 4 per quarter texel, which the
#    divisors keep), so only the reading of the frame scales: a tuned pixel p is the frame's (p + 0.5) * FACTOR, the
#    corner of its FACTOR x FACTOR block, where bilinear averages the block. There are 16, or 20 with the cost cap's
#    borrowing.
n_ps = len(re.findall(r"_tex\(\(p \+ 0\.5\) \* (?:HOOKED|NEXT)_pt\)", t))
assert n_ps in (0, 16, 20), "the print lattice's samplers not in their known form: %d" % n_ps
t = re.sub(r"_tex\(\(p \+ 0\.5\) \* (HOOKED|NEXT)_pt\)",
           lambda m: "_tex(((p + 0.5) * %.1f) * %s_pt)" % (FACTOR, m.group(1)), t)
if n_ps:
    report.append("print samplers %d x%d" % (n_ps, FACTOR))
# ... and its cost cap's budget (opened cells per direction): the grid keeps its cell count, but a cell's samples lie
# FACTOR times further apart and cost about FACTOR times as much (cache locality), so the budget divides by FACTOR
n_bud = [0]
def bud(m):
    n_bud[0] += 1
    return "/ %.1f, 1.0)" % (float(m.group(1)) / FACTOR)
t = re.sub(r"/ (\d+\.\d), 1\.0\)", bud, t)
if n_bud[0]:
    report.append("print budget %d sites /%d" % (n_bud[0], FACTOR))

# 6. nothing else may carry the frame's own scale. Every remaining HOOKED_pt use must be one the tool
#    knows to be right as it stands.
KNOWN = (
    re.compile(r"vec2 o = vec2\(float\(x\), float\(y\)\) \* HOOKED_pt;"),   # the edge masks' 1-px neighbourhood
    re.compile(r"FLOW_F_[A-E]{2}\w*_tex\([^;]*\)\.xy \* HOOKED_pt"),        # full-res flow, one texel per pixel
    re.compile(r"/ (?:length\()?HOOKED_pt\)?"),                              # pixels out of a full-res quantity
    re.compile(r"\w+_PX \* (?:HOOKED|NEXT)_pt"),                            # a scaled cap or tap in pixels
    re.compile(r"\d+\.\d+ \* HOOKED_pt\.[xy]\b"),                            # a scaled region in pixels
    re.compile(re.escape(conv)),
    re.compile(r"FLOW_Q_\w+_tex\([^;]*\)\.xy " + re.escape(convq)),          # the warp vote's quarter-resolution reads
    re.compile(r"_tex\(\(\(p \+ 0\.5\) \* \d+\.\d\) \* (?:HOOKED|NEXT)_pt\)"),   # a scaled print sampler
)
other = [l.strip() for l in t.split("\n")
         if ("HOOKED_pt" in l or "NEXT_pt" in l) and not l.strip().startswith("//") and not any(k.search(l) for k in KNOWN)]
assert not other, ("unexpected HOOKED_pt / NEXT_pt use, decide how it scales: " + str(other[:3]))

# 7. the header
levels = ", ".join("%s x%d" % (lv, FACTOR) for lv in LEVELS)
head = """// =====================================================================
// GENERATED FILE -- DO NOT EDIT BY HAND.
//
// Made by interpolation/n-directional/generators/scale_shader.py, run by
// generators/generate.py, from %s with factor %s at every level
// (%s). It is that shader with each pyramid level's divisor
// multiplied by the factor, so that level of a frame %d times larger has
// the texel count the shader was tuned on; everything expressed in a
// level's own texels (the search reach, the matching windows, the
// thresholds, the propagation reach, the medians) is unchanged by
// construction. Half-resolution flow converts to the frame with %.1f
// instead of 2.0, and every constant in the frame's pixels is
// %d times the original's -- so the field is in this frame's own pixels
// and a painted or machine-read field is comparable with the original's
// at %d times its full scale. Storage caches were sized for 4K at the
// original divisors, so this file is safe to %d times 4K. The comments
// below describe the pyramid in the original shader's terms ("1/16
// resolution" is 1/%d of this frame, and so on).
// =====================================================================

""" % (src.name, spec, levels, FACTOR, 2.0 * FACTOR, FACTOR, FACTOR, FACTOR, 16 * FACTOR)
dst.write_text(head + t, encoding="utf-8", newline="\n")
print("%s: %s; %d passes" % (dst.name, "; ".join(report), t.count("//!HOOK")))
