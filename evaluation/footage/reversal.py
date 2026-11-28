#!/usr/bin/env python3
"""Reversal symmetry on real footage: does the shader draw the same in-between frame when time runs backwards?

    reversal.py <clip.mkv> <work-dir> label=shader.glsl [label=shader.glsl ...] [--frames N]

The first N source frames are cut losslessly and also reversed. Each shader doubles both at the exact input
timestamps. The midpoint of pair (k, k+1) forward and of the same two frames in the reversed run are the same instant
seen from opposite ends: a symmetric interpolator draws them alike. Reported per shader: the mean PSNR between the two
(luma, 8-bit scale; the first and last 4 pairs left out, so each run has history), and the share of pixels that differ
by more than 8 levels. Higher PSNR and fewer differing pixels mean less directional bias. It measures symmetry only;
an interpolator can be symmetric and wrong.
"""
import os
import pathlib
import subprocess
import sys

import numpy as np

FF = os.environ.get("FFMPEG", "ffmpeg")   # an ffmpeg built with platform/'s patches
FP = str(pathlib.Path(FF).with_name("ffprobe"))
ENV = dict(os.environ, MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS="0", MVK_CONFIG_MAX_ACTIVE_METAL_COMMAND_BUFFERS_PER_QUEUE="1")


def size(path):
    r = subprocess.run([FP, "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of",
                        "csv=p=0", str(path)], capture_output=True, text=True, check=True)
    w, h = map(int, r.stdout.strip().split(","))
    return w, h


def render(shader, src, w, h):
    vf = (f"settb=expr=1/48000,setpts=N*2002,libplacebo=fps=48000/1001:frame_mixer=custom_n:"
          f"custom_shader_path={pathlib.Path(shader).resolve()}:dithering=none:format=rgb48le,format=rgb48le")
    cmd = [FF, "-nostdin", "-y", "-v", "warning", "-init_hw_device", "vulkan=vk", "-filter_hw_device", "vk",
           "-i", str(src), "-vf", vf, "-f", "rawvideo", "-"]
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ENV)
    fb = w * h * 6
    mids, j = [], 0
    while True:
        b = p.stdout.read(fb)
        if len(b) < fb:
            break
        if j % 2 == 1:
            rgb = np.frombuffer(b, "<u2").reshape(h, w, 3).astype(np.float32) * (255 / 65535)
            mids.append((0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]).astype(np.float32))
        j += 1
    err = p.stderr.read().decode(errors="replace").lower()
    p.wait()
    if p.returncode or any(t in err for t in ("compile status", "disabling", "failed to")):
        sys.exit(f"REFUSED {shader}: {err[-800:]}")
    return mids


def main():
    args = [a for a in sys.argv[1:]]
    n = 48
    if "--frames" in args:
        i = args.index("--frames")
        n = int(args[i + 1])
        del args[i:i + 2]
    clip, work = pathlib.Path(args[0]), pathlib.Path(args[1])
    work.mkdir(parents=True, exist_ok=True)
    fwd, rev = work / f"{clip.stem}-fwd.mkv", work / f"{clip.stem}-rev.mkv"
    if not fwd.exists():
        subprocess.run([FF, "-v", "error", "-y", "-i", str(clip), "-frames:v", str(n), "-an", "-c:v", "ffv1", str(fwd)],
                       check=True)
        subprocess.run([FF, "-v", "error", "-y", "-i", str(fwd), "-vf", "reverse", "-an", "-c:v", "ffv1", str(rev)],
                       check=True)
    w, h = size(fwd)
    for spec in args[2:]:
        label, shader = spec.split("=", 1)
        a, b = render(shader, fwd, w, h), render(shader, rev, w, h)
        ps, big = [], []
        for k in range(4, n - 1 - 4):
            x, y = a[k], b[n - 2 - k]
            d = (x - y)[16:-16, 16:-16]
            ps.append(10 * np.log10(255 ** 2 / max((d ** 2).mean(), 1e-6)))
            big.append((np.abs(d) > 8).mean() * 100)
        print(f"{clip.stem:12} {label:22} symmetry {np.mean(ps):6.2f} dB (worst pair {min(ps):6.2f})  "
              f"pixels off by >8: {np.mean(big):5.2f}%", flush=True)


if __name__ == "__main__":
    main()
