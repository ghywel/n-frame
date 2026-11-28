#!/usr/bin/env python3
"""Field and picture accuracy, per direction, on textured scenes whose motion is known exactly.

    exact.py scenes <dir> [name ...]              make the scenes (ffv1, 1920x1080, 24000/1001)
    exact.py field <shader.glsl> <scene.mkv> <probe> <out.npy>
    exact.py score <dir> <label> <shader.glsl> [stage ...]    field error after each stage (SCENES="pan obj")
    exact.py picture <shader.glsl> [label]                   each midpoint against the exact frame (scenes in ./scenes)

Run score with an UNPRUNED build (generate.py --prune 0): the pruner drops the B->A passes nothing reads.

A probe names a field, its direction, its level's divisor and where to read it:
    <AB|BA>:<texture>:<div>[:after=<DESC prefix>][:img]
The diagnostic copy of the shader replaces its final pass by one that writes the field at the output position
(nearest texel of its level) in full-res px, 0.5 + px/256 in R and G; with after=, a copy pass right after the named
pass saves the field there first (the name is reused by later passes). img reads a storage image instead.

Scenes (the truth is exact: every frame is the analytic texture at its own position, so a midpoint has an exact
answer too; the texture is 64 sinusoids at log-uniform frequencies, noise-like with no dominant period):
    pan, pan_<vx>_<vy>   the texture panning (6.5, -2.25) px per frame, or the given motion (m for minus)
    acc                  an accelerating pan: x = 3 n + 0.75 n^2, y = -0.5 n
    obj                  a textured 360 x 360 square moving (10.5, 3.0) px per frame over a still textured background
    objflat              the same square over a flat grey background
Scores, per pair, on A's grid for A->B (truth: the object's motion on the object, zero elsewhere) and B's grid for
B->A (the negated motion): median and mean endpoint error and the share over 1 px, in four regions: interior (12 px
inside the object; for a pan, all but the frame's 48-px border), background (12 px outside the object), the edge
band between (for a pan, the border), and the occluded texels (those the other frame cannot show: covered for A->B,
uncovered for B->A), which have no correct answer. The first pair has no history and the last midpoint no second
frame, so both are left out. Pictures are scored inside a 48-px border: the edges show what neither frame has.
"""
import json
import os
import pathlib
import re
import subprocess
import sys

import numpy as np

W, H, RATE = 1920, 1080, "24000/1001"
NFR = 10
FF = os.environ.get("FFMPEG", "ffmpeg")   # an ffmpeg built with platform/'s patches
ENV = dict(os.environ, MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS="0", MVK_CONFIG_MAX_ACTIVE_METAL_COMMAND_BUFFERS_PER_QUEUE="1")
PAN_V = np.array([6.5, -2.25])
OBJ_V, OBJ_P0, OBJ_S = np.array([10.5, 3.0]), np.array([600.0, 320.0]), 360.0


def texture(x, y, seed):
    rng = np.random.default_rng(seed)
    out = np.zeros_like(x, dtype=np.float64)
    for _ in range(64):     # log-uniform frequencies, equal amplitudes: noise-like, no dominant period
        f = 0.04 * np.exp(rng.uniform(0, np.log(12.0)))
        a = rng.uniform(0, np.pi)
        ph = rng.uniform(0, 2 * np.pi)
        out += np.sin(f * (np.cos(a) * x + np.sin(a) * y) + ph)
    out /= np.abs(out).max() + 1e-9
    return 128 + 95 * out


def coverage(x, y, x0, y0, s):
    cx = np.clip(np.minimum(x0 + s, x + 1) - np.maximum(x0, x), 0, 1)
    cy = np.clip(np.minimum(y0 + s, y + 1) - np.maximum(y0, y), 0, 1)
    return cx * cy


def pan_v(scene):
    """pan -> PAN_V; pan_<vx>_<vy> -> that motion (px per frame, m for minus)."""
    if scene == "pan":
        return PAN_V
    _, vx, vy = scene.split("_")
    return np.array([float(vx.replace("m", "-")), float(vy.replace("m", "-"))])


ACC = (3.0, 0.75, -0.5)       # x(n) = a n + b n^2, y(n) = c n


def acc_pos(n):
    return np.array([ACC[0] * n + ACC[1] * n * n, ACC[2] * n])


def frame(scene, n):
    y, x = np.mgrid[0:H, 0:W].astype(np.float64)
    if scene == "acc":
        p = acc_pos(n)
        return texture(x - p[0], y - p[1], 1)
    if scene.startswith("pan"):
        v = pan_v(scene)
        return texture(x - v[0] * n, y - v[1] * n, 1)
    p = OBJ_P0 + OBJ_V * n
    c = coverage(x, y, p[0], p[1], OBJ_S)
    bg = np.full_like(x, 128.0) if scene == "objflat" else texture(x, y, 1)
    return bg * (1 - c) + texture(x - p[0], y - p[1], 2) * c


def make_scenes(d, names=("pan", "obj")):
    d = pathlib.Path(d)
    d.mkdir(parents=True, exist_ok=True)
    for s in names:
        out = d / f"{s}.mkv"
        if out.exists():
            continue
        p = subprocess.Popen([FF, "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "gray", "-s", f"{W}x{H}", "-r", RATE,
                              "-i", "-", "-c:v", "ffv1", "-pix_fmt", "yuv444p", str(out)], stdin=subprocess.PIPE)
        for n in range(NFR):
            p.stdin.write(np.clip(np.round(frame(s, n)), 0, 255).astype(np.uint8).tobytes())
        p.stdin.close()
        p.wait()
        print("made", out)


def blocks(text):
    return re.split(r"(?m)^(?=//!(?:HOOK|TEXTURE|PARAM|BUFFER)\b)", text)


def read_expr(tex, div, img, pos="HOOKED_pos"):
    if img:
        return f"imageLoad({tex}, ivec2({pos} * (HOOKED_size / {div}.0))).xy"
    return f"{tex}_tex((floor({pos} * {tex}_size) + 0.5) / {tex}_size).xy"


def diag(text, spec):
    parts = spec.split(":")
    _, tex, div = parts[0], parts[1], int(parts[2])
    after = next((p[6:] for p in parts[3:] if p.startswith("after=")), None)
    img = "img" in parts[3:]
    bs = blocks(text)
    src_tex, src_img = tex, img
    if after:
        k = [i for i, b in enumerate(bs) if b.startswith("//!HOOK") and re.search(r"(?m)^//!DESC " + re.escape(after), b)]
        assert len(k) >= 1, f"no pass {after!r}"
        k = k[-1] if "last" in parts[3:] else k[0]
        copy = (f"//!HOOK FRAME_MIX\n//!BIND HOOKED\n//!BIND {tex}\n//!SAVE PROBE_COPY\n"
                f"//!WIDTH HOOKED.w {div} /\n//!HEIGHT HOOKED.h {div} /\n//!COMPONENTS 2\n//!DESC probe copy\n"
                "vec4 hook() {\n"
                + (f"    return vec4(imageLoad({tex}, ivec2(gl_FragCoord.xy)).xy, 0.0, 0.0);\n" if img else
                   f"    return vec4({tex}_tex({tex}_pos).xy, 0.0, 0.0);\n") + "}\n\n")
        bs.insert(k + 1, copy)
        src_tex, src_img = "PROBE_COPY", False
    last = max(i for i, b in enumerate(bs) if b.startswith("//!HOOK"))
    assert "motion-compensated warp" in bs[last], "the final pass is not the warp"
    bs[last] = (f"//!HOOK FRAME_MIX\n//!BIND HOOKED\n//!BIND NEXT\n//!BIND {src_tex}\n//!SAVE FRAME_MIX\n"
                "//!WIDTH HOOKED.w\n//!HEIGHT HOOKED.h\n//!DESC probe\n"
                "vec4 hook() {\n"
                f"    vec2 v = {read_expr(src_tex, div, src_img)} * {float(div)};\n"
                "    return vec4(0.5 + v / 256.0, 0.0, 1.0);\n}\n")
    return "".join(bs)


def field(shader, mkv, spec, out):
    text = pathlib.Path(shader).read_text()
    g = pathlib.Path(out).with_suffix(".glsl")
    g.write_text(diag(text, spec))
    vf = (f"settb=expr=1/48000,setpts=N*2002,libplacebo=fps=48000/1001:frame_mixer=custom_n:"
          f"custom_shader_path={g.resolve()}:dithering=none:format=rgb48le,format=rgb48le")
    cmd = [FF, "-nostdin", "-y", "-v", "warning", "-init_hw_device", "vulkan=vk", "-filter_hw_device", "vk",
           "-i", str(mkv), "-vf", vf, "-f", "rawvideo", "-"]
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ENV)
    fb = W * H * 6
    keep, j = [], 0
    while True:
        b = p.stdout.read(fb)
        if len(b) < fb:
            break
        if j % 2 == 1:
            f = np.frombuffer(b, "<u2").reshape(H, W, 3)[::2, ::2, :2].astype(np.float32) / 65535
            keep.append(((f - 0.5) * 256).astype(np.float32))
        j += 1
    err = p.stderr.read().decode(errors="replace")
    p.wait()
    low = err.lower()
    if p.returncode or any(x in low for x in ("compile status", "disabling", "failed to")):
        sys.exit(f"REFUSED {spec}: rc {p.returncode}: {err[-1500:]}")
    arr = np.stack(keep)
    np.save(out, arr)
    return arr


def regions(scene, k, direction):
    """truth (h, w, 2) and region masks on the grid of the pair's frame A (A->B) or B (B->A), at the probe's sub 2."""
    y, x = np.mgrid[0:H:2, 0:W:2].astype(np.float64) + 0.5
    if scene.startswith("pan") or scene == "acc":
        v = pan_v(scene) if scene != "acc" else acc_pos(k + 1) - acc_pos(k)
        t = np.broadcast_to(v if direction == "AB" else -v, x.shape + (2,)).copy()
        inner = (x >= 48) & (x < W - 48) & (y >= 48) & (y < H - 48)
        ones = np.ones(x.shape, bool)
        return t, dict(interior=inner, background=~ones, edge=~inner, occluded=~ones)   # edge: the frame's border
    pa, pb = OBJ_P0 + OBJ_V * k, OBJ_P0 + OBJ_V * (k + 1)
    here, there = (pa, pb) if direction == "AB" else (pb, pa)
    v = OBJ_V if direction == "AB" else -OBJ_V

    def inside(p, m):
        return (x >= p[0] + m) & (x < p[0] + OBJ_S - m) & (y >= p[1] + m) & (y < p[1] + OBJ_S - m)
    obj = inside(here, 0)
    t = np.zeros(x.shape + (2,))
    t[obj] = v
    occluded = ~obj & inside(there, 0)
    interior = inside(here, 12)
    background = ~inside(here, -12) & ~occluded
    edge = ~interior & ~background & ~occluded
    return t, dict(interior=interior, background=background, edge=edge, occluded=occluded)


def score(arr, scene, direction):
    rows = {}
    for r in ("interior", "background", "edge", "occluded"):
        e = []
        for k in range(1, NFR - 1):           # pair 0 has no history; the last midpoint has no second frame
            t, m = regions(scene, k, direction)
            if m[r].any():
                e.append(np.linalg.norm(arr[k] - t, axis=-1)[m[r]])
        if e:
            e = np.concatenate(e)
            rows[r] = (float(np.median(e)), float(e.mean()), float((e > 1).mean() * 100))
    return rows


def picture(shader, scene_dir, scene):
    """PSNR of each midpoint against the exact frame at k + 0.5: all, and for obj its interior, background and the
    16-px band round the object's edge at that instant (where halos and dragged edges show)."""
    mkv = pathlib.Path(scene_dir) / f"{scene}.mkv"
    vf = (f"settb=expr=1/48000,setpts=N*2002,libplacebo=fps=48000/1001:frame_mixer=custom_n:"
          f"custom_shader_path={pathlib.Path(shader).resolve()}:dithering=none:format=rgb48le,format=rgb48le")
    cmd = [FF, "-nostdin", "-y", "-v", "warning", "-init_hw_device", "vulkan=vk", "-filter_hw_device", "vk",
           "-i", str(mkv), "-vf", vf, "-f", "rawvideo", "-"]
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ENV)
    fb = W * H * 6
    se = {r: [0.0, 0] for r in ("all", "interior", "background", "band")}
    y, x = np.mgrid[0:H, 0:W].astype(np.float64)
    j = 0
    while True:
        b = p.stdout.read(fb)
        if len(b) < fb:
            break
        k = j // 2
        if j % 2 == 1 and 1 <= k <= NFR - 2:
            out = np.frombuffer(b, "<u2").reshape(H, W, 3)[..., 1].astype(np.float64) * 255 / 65535
            truth = np.clip(frame(scene, k + 0.5), 0, 255)
            e2 = (out - truth) ** 2
            m = dict(all=(x >= 48) & (x < W - 48) & (y >= 48) & (y < H - 48))   # the edges show what neither frame has
            if scene.startswith("obj"):
                pt = OBJ_P0 + OBJ_V * (k + 0.5)
                def ins(mg):
                    return (x >= pt[0] + mg) & (x < pt[0] + OBJ_S - mg) & (y >= pt[1] + mg) & (y < pt[1] + OBJ_S - mg)
                m.update(interior=ins(16), background=~ins(-16) & m["all"], band=ins(-16) & ~ins(16))
            for r, mm in m.items():
                se[r][0] += e2[mm][8:-8].sum() if False else e2[mm].sum()
                se[r][1] += mm.sum()
        j += 1
    err = p.stderr.read().decode(errors="replace")
    p.wait()
    if p.returncode or any(t in err.lower() for t in ("compile status", "disabling", "failed to")):
        sys.exit(f"REFUSED picture {shader}: {err[-1200:]}")
    return {r: 10 * np.log10(255 ** 2 / (v[0] / v[1])) for r, v in se.items() if v[1]}


PROBES = {
    "S":   ("{d}:FLOW_S_AB:16", "{d}:FLOW_S_BA_CACHE:16:img"),
    "E1":  ("{d}:FLOW_E_AB_RAW:8", "{d}:FLOW_E_BA_RAW:8"),
    "Ep":  ("{d}:FLOW_E_AB_PROP:8:after=[prop12] contrast-weighted flow propagation AB (pass 3",
            "{d}:FLOW_E_BA_PROP_ST3:8:img"),
    "E":   ("{d}:FLOW_E_AB:8", "{d}:FLOW_E_BA_ST:8:img"),
    "Q1":  ("{d}:FLOW_Q_AB:4:after=[bi] refine flow A->B (1/4 res)", "{d}:FLOW_Q_BA:4:after=[bi] refine flow B->A (1/4 res)"),
    "Q":   ("{d}:FLOW_Q_AB:4", "{d}:FLOW_Q_BA:4"),
    "H":   ("{d}:FLOW_H_AB:2", "{d}:FLOW_H_BA:2"),
}


def main():
    cmd = sys.argv[1]
    if cmd == "scenes":
        make_scenes(sys.argv[2], sys.argv[3:] or ("pan", "obj"))
    elif cmd == "field":
        field(*sys.argv[2:6])
    elif cmd == "picture":
        shader = sys.argv[2]
        for scene in os.environ.get("SCENES", "pan obj").split():
            r = picture(shader, "scenes", scene)
            print(f"{sys.argv[3] if len(sys.argv) > 3 else shader:24} {scene:10} " +
                  "  ".join(f"{k} {v:6.2f}" for k, v in r.items()), flush=True)
    elif cmd == "score":
        d, label, shader = pathlib.Path(sys.argv[2]), sys.argv[3], sys.argv[4]
        stages = sys.argv[5:] or list(PROBES)
        res = {}
        for scene in os.environ.get("SCENES", "pan obj").split():
            for st in stages:
                for di, direction in enumerate(("AB", "BA")):
                    spec = PROBES[st][di].format(d=direction)
                    out = d / label / f"{scene}-{st}-{direction}.npy"
                    out.parent.mkdir(parents=True, exist_ok=True)
                    arr = field(shader, d / f"{scene}.mkv", spec, out)
                    res[f"{scene} {st} {direction}"] = score(arr, scene, direction)
                    rr = res[f"{scene} {st} {direction}"]
                    print(f"{label:10} {scene:4} {st:3} {direction}  " + "  ".join(
                        f"{r[:4]} {v[0]:5.2f}/{v[1]:5.2f}/{v[2]:5.1f}%" for r, v in rr.items()), flush=True)
        (d / label / "scores.json").write_text(json.dumps(res, indent=1))


if __name__ == "__main__":
    main()
