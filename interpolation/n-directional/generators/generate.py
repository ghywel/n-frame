#!/usr/bin/env python3
"""Make every n-directional shader from the one source, source/bidirectional.glsl.

    generate.py                      write shaders/ (bidirectional, its 4K twin, tri-, quad- and quintdirectional)
    generate.py --check              write nothing; exit 1 if any file in shaders/ differs from what would be written
    generate.py --switches A,B --out x.glsl [--prune 0|2]
                                     one bidirectional build with exactly these switches on (an experiment)

THE SOURCE. source/bidirectional.glsl is the production bidirectional shader with its switchable parts fenced:

    //#if FAR_ADOPT          lines present when the switch is on
    //#else                  lines present when it is off (what the feature replaces)
    //#endif                 (//#if !FAR_ADOPT opens a fence on the switch being off)

render() keeps a line when every fence around it holds; nothing else is rewritten, except that a block between
//#repeat N and //#endrepeat is written N times with {iter} numbered from 1 (the variational iterations). The
switches, in the order they were built up (each needs the ones it names):

    PRODUCTION      everything production adds over the shared core: the variational cascade and medians, the
                    global-motion seed, the zero-descent Moire guard, the coherence gate, the coarse texture energy, the
                    alias prior and carry, the outline adoption, the print lattice, the motion-aware cut gate and the
                    fade compensation. Off, the source is the CORE the multi-frame shaders are generated from.
    WARP_VOTE       the final warp's vote among four vectors                          (needs PRODUCTION)
    BRANCH_MEMORY   the previous pair's field offered to the 1/8 level                (needs PRODUCTION)
    FAR_ADOPT       a badly matched texel takes a far one's vector; lattice ties      (needs BRANCH_MEMORY)
    ONE_SIDED       what a moving object covers or uncovers drawn from one frame      (needs FAR_ADOPT, WARP_VOTE)
    PROP_SYM        the B->A propagation weighted by frame B's contrast, not frame A's
    SEED_SYM        the B->A temporal seed trusted by the previous pair's round trip, as A->B's is
    SUBPEL          sub-pixel refinement at half resolution (equiangular fit, its self-reference bias removed)
    SYM_WARP        the final warp from both fields, each inverted at the output instant, drawn from both frames
                    where the point round-trips (FLOW_H_BA refined without variational passes, to keep 60 fps)
    EDGE_CLAMP      a fused B->A twin's neighbour reads clamped at the frame's edge, as its A->B partner's are

Opt-in diagnostic switches:
    HALO_MASK       export OCC_MASK for a host that blends reconstructions at competing motion boundaries
                    (needs PRODUCTION and SYM_WARP)
    HALO_MASK_VIEW  draw the mask as grayscale for footage comparisons               (needs HALO_MASK)

    NATIVE_SILHOUETTE  reconstruct the foreground edge from the two source frames (needs HALO_MASK and ONE_SIDED)

    NATIVE_PAN_TRACK   verify the preceding pan against patches in this pair (needs NATIVE_SILHOUETTE)

    NATIVE_LAYER_OWNERSHIP  draw background where either source is visible or both agree (needs NATIVE_PAN_TRACK)

THE OUTPUTS.
    bidirectional.glsl        the production switches on (Cadence plays it)
    bidirectional-4k.glsl     FAR_ADOPT, ONE_SIDED and SYM_WARP off, then scale_shader.py x2: it holds 60 fps at 4K on
                              an M5, where the full set does not
    tri-, quad-, quintdirectional.glsl
                              their generators run on the core (every switch off)
Dead passes are pruned (prune_passes.py, twins included): a pass nothing live reads is not dispatched.
"""
import argparse
import os
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
SOURCE = ROOT / "source" / "bidirectional.glsl"
OUT = ROOT / "shaders"
sys.path.insert(0, str(HERE))
import prune_passes  # noqa: E402

PRODUCTION_SWITCHES = ["PRODUCTION", "WARP_VOTE", "BRANCH_MEMORY", "FAR_ADOPT", "ONE_SIDED", "PROP_SYM", "SEED_SYM", "SUBPEL", "SYM_WARP", "EDGE_CLAMP"]
EXPERIMENTAL_SWITCHES = ["HALO_MASK", "HALO_MASK_VIEW", "NATIVE_SILHOUETTE", "NATIVE_PAN_TRACK", "NATIVE_LAYER_OWNERSHIP"]
SWITCHES = PRODUCTION_SWITCHES + EXPERIMENTAL_SWITCHES
NEEDS = {"WARP_VOTE": {"PRODUCTION"}, "BRANCH_MEMORY": {"PRODUCTION"}, "FAR_ADOPT": {"BRANCH_MEMORY"},
         "ONE_SIDED": {"FAR_ADOPT", "WARP_VOTE"}, "HALO_MASK": {"PRODUCTION", "SYM_WARP"},
         "HALO_MASK_VIEW": {"HALO_MASK"}, "NATIVE_SILHOUETTE": {"HALO_MASK", "ONE_SIDED"},
         "NATIVE_PAN_TRACK": {"NATIVE_SILHOUETTE"},
         "NATIVE_LAYER_OWNERSHIP": {"NATIVE_PAN_TRACK"}}
PRODUCTION = set(PRODUCTION_SWITCHES)                           # what Cadence plays
PRODUCTION_4K = PRODUCTION - {"FAR_ADOPT", "ONE_SIDED", "SYM_WARP"}  # each of the three takes it past real time at 4K
MULTIFRAME = {"tridirectional": "gen_tridirectional.py", "quaddirectional": "gen_quaddirectional.py",
              "quintdirectional": "gen_quintdirectional.py"}
CORE_NAME = "core.glsl"    # the core is written here for the multi-frame generators
FENCE = re.compile(r"//#if (!?)(\w+)\n")
REPEAT = re.compile(r"//#repeat (\d+)\n(.*?)//#endrepeat\n", re.S)


def expand(text):
    """//#repeat N ... //#endrepeat: the block N times, {iter} numbered from 1 (the variational iterations)."""
    return REPEAT.sub(lambda m: "".join(m.group(2).replace("{iter}", str(i)) for i in range(1, int(m.group(1)) + 1)), text)


def render(text, on):
    """Keep a line when every enclosing fence holds."""
    unknown = set(on) - set(SWITCHES)
    assert not unknown, f"unknown switches: {sorted(unknown)}"
    for s in on:
        missing = NEEDS.get(s, set()) - set(on)
        assert not missing, f"{s} needs {sorted(missing)}"
    if "NATIVE_SILHOUETTE" in on and "HALO_MASK_VIEW" in on:
        raise ValueError("choose either the silhouette draw or the mask view")
    out, stack = [], []
    for line in expand(text).splitlines(keepends=True):
        m = FENCE.fullmatch(line)
        if m:
            assert m.group(2) in SWITCHES, f"a fence on an unknown switch: {line.strip()}"
            stack.append((m.group(2) in on) != (m.group(1) == "!"))
        elif line == "//#else\n":
            stack[-1] = not stack[-1]
        elif line == "//#endif\n":
            stack.pop()
        elif all(stack):
            out.append(line)
    assert not stack, "an unclosed fence"
    return "".join(out)


def header(on, note, pruned=True):
    off = [s for s in PRODUCTION_SWITCHES if s not in on]
    return ("// =====================================================================\n"
            "// GENERATED FILE -- DO NOT EDIT. Made by interpolation/n-directional/generators/generate.py from\n"
            "// source/bidirectional.glsl; edit the source and regenerate.\n"
            f"// Switches on: {' '.join(s for s in SWITCHES if s in on) or '(none)'}\n"
            f"// Switches off: {' '.join(off) or '(none)'}\n"
            f"// {note}\n"
            + ("// Dead passes pruned: PRUNE=2 (prune_passes.py, fused twins included).\n" if pruned else "")
            + "// =====================================================================\n\n")


def bidirectional(on, note, prune=True):
    text = render(SOURCE.read_text(), on)
    if prune:
        text, _ = prune_passes.prune(text, twins=True, report=open(os.devnull, "w"))
    return header(on, note, prune) + text


def scale(text, factor="2"):
    with tempfile.TemporaryDirectory() as d:
        a, b = pathlib.Path(d) / "bidirectional.glsl", pathlib.Path(d) / "bidirectional-4k.glsl"
        a.write_text(text)
        subprocess.run([sys.executable, str(HERE / "scale_shader.py"), str(a), str(b), factor], check=True,
                       capture_output=True, env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
        return b.read_text()


def multiframe(name):
    with tempfile.TemporaryDirectory() as d:
        core = pathlib.Path(d) / CORE_NAME
        core.write_text(render(SOURCE.read_text(), set()))
        dst = pathlib.Path(d) / f"{name}.glsl"
        r = subprocess.run([sys.executable, str(HERE / MULTIFRAME[name]), str(dst), str(core)], capture_output=True, text=True,
                           env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
        if r.returncode:
            sys.exit(f"{MULTIFRAME[name]} failed: {r.stderr[-600:]}")
        return dst.read_text()


def everything():
    files = {"bidirectional.glsl": bidirectional(PRODUCTION, "The production shader."),
             "bidirectional-4k.glsl": scale(bidirectional(PRODUCTION_4K, "The 4K twin before scaling: FAR_ADOPT and ONE_SIDED off."))}
    for name in MULTIFRAME:
        files[f"{name}.glsl"] = multiframe(name)
    return files


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--switches")
    ap.add_argument("--out")
    ap.add_argument("--prune", default="2", choices=["0", "2"])
    a = ap.parse_args()
    if a.switches is not None:
        on = {s for s in a.switches.split(",") if s}
        text = bidirectional(on, f"An experiment: generate.py --switches {a.switches}", prune=a.prune == "2")
        pathlib.Path(a.out).write_text(text)
        print(f"{a.out}: {text.count('//!HOOK')} passes")
        return
    files = everything()
    bad = []
    for name, text in files.items():
        p = OUT / name
        if a.check:
            if not p.exists() or p.read_text() != text:
                bad.append(name)
        else:
            p.write_text(text)
            print(f"shaders/{name}: {text.count('//!HOOK')} passes")
    if a.check:
        if bad:
            sys.exit("differs from the source: " + ", ".join(bad))
        print(f"all {len(files)} shaders are what the source makes")


if __name__ == "__main__":
    main()
