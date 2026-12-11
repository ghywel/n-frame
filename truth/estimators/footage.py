"""Real footage against itself, for networks: every second frame withheld, drawn from its two neighbours, compared
with the frame that was photographed. The protocol of evaluation/footage/withheld.py, for PyTorch interpolators.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/estimators/footage.py CLIP [CLIP ...] --nets released pilot=FILE [--pairs 16] [--range A:B] [--out FILE.json]

A net is `released` (RIFE 4.25 as published) or name=FILE (a state dict from truth/train). `+paper` or `+cubic`
after the name (`released+cubic`, `pilot+paper=FILE`) bends a two-frame network's answer by the accelerations its
own fields show over the four frames (see rife.py --curve). For each clip, `--pairs` withheld frames spread evenly through it (or through
frames A to B) are drawn (0: all of them). The score is luma PSNR in dB on the 8-bit
video scale, so the numbers sit beside withheld.py's; the first net is the reference for the differences. Motion is
twice what the shot has at its own rate, and a pixel measure prefers a blur to a sharp picture slightly out of
place: look at the worst pairs before believing a mean.

`detail` is the answer's fine detail as a share of the photographed frame's (mean absolute Laplacian of luma). A
method that mixes its two frames half and half averages their grain away: its PSNR rises, because the photographed
frame's own grain cannot be predicted, and its in-betweens have less grain than the frames either side, which shows
as flicker. Read the two numbers together.
"""
import argparse
import json
import os
import subprocess as sp
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth.estimators import host                                                    # noqa: E402
from truth.estimators.ifnet import load_ifnet                                        # noqa: E402
from truth.estimators.rife import as_fn                                              # noqa: E402

FFMPEG = "/opt/homebrew/bin/ffmpeg"
TO_RGB = ("scale=in_color_matrix=bt709:in_range=tv:out_range=pc:"
          "flags=bicubic+accurate_rnd+full_chroma_int+full_chroma_inp,format=rgb48le")


def probe(path):
    out = sp.run([FFMPEG.replace("ffmpeg", "ffprobe"), "-v", "error", "-select_streams", "v:0", "-count_packets", "-show_entries",
                  "stream=width,height,nb_read_packets", "-of", "json", path], capture_output=True, text=True, check=True).stdout
    s = json.loads(out)["streams"][0]
    return int(s["width"]), int(s["height"]), int(s["nb_read_packets"])


def frames(path, w, h):
    p = sp.Popen([FFMPEG, "-nostdin", "-v", "error", "-i", path, "-vf", TO_RGB, "-fps_mode", "passthrough", "-f", "rawvideo", "-"],
                 stdout=sp.PIPE)
    size = w * h * 6
    while True:
        raw = p.stdout.read(size)
        if len(raw) < size:
            break
        yield np.frombuffer(raw, dtype="<u2").reshape(h, w, 3).astype(np.float32) / 65535.0
    p.wait()


def luma8(x):
    """(H, W, 3) full-range R'G'B' in 0-1 -> the 8-bit video luma plane (16-235), as float."""
    return torch.round(16.0 + 219.0 * (0.2126 * x[..., 0] + 0.7152 * x[..., 1] + 0.0722 * x[..., 2]).clamp(0, 1))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clips", nargs="+"); ap.add_argument("--nets", nargs="+", required=True)
    ap.add_argument("--pairs", type=int, default=16); ap.add_argument("--out"); ap.add_argument("--range")
    ap.add_argument("--blocks", type=int, choices=(4, 5), default=5, help="4: stop before the network's last block")
    args = ap.parse_args()
    dev = host.device()
    nets, loaded = [], {}
    for spec in args.nets:                           # each weights file is loaded once, whatever is done with it
        name, _, path = spec.partition("=")
        if path not in loaded:
            loaded[path] = load_ifnet(path or None).to(dev).eval()
        nets.append((name, as_fn(loaded[path], args.blocks, name.partition("+")[2] or None)))
    res = {}
    for clip in args.clips:
        w, h, n = probe(clip)
        lo, hi = (int(v) for v in args.range.split(":")) if args.range else (0, n - 1)
        mids = [q for q in range(1, n - 1, 2) if lo < q < hi]
        if args.pairs and len(mids) > args.pairs:
            mids = [mids[int(round(i * (len(mids) - 1) / (args.pairs - 1)))] for i in range(args.pairs)]
        want, ph, pw = set(mids), (-h) % 128, (-w) % 128
        keep, rows, fine = {}, {name: [] for name, _ in nets}, {name: [] for name, _ in nets}
        lap = lambda y: (4.0 * y[1:-1, 1:-1] - y[:-2, 1:-1] - y[2:, 1:-1] - y[1:-1, :-2] - y[1:-1, 2:]).abs().mean()   # noqa: E731
        for i, f in enumerate(frames(clip, w, h)):
            keep[i] = torch.from_numpy(f).to(dev)
            keep.pop(i - 7, None)
            m = i - 3                                # the withheld frame; its pair is m - 1, m + 1, the outer frames m - 3, m + 3
            if i == n - 1:                           # the clip's last frames have no frame after the pair
                todo = [q for q in (n - 3, n - 2) if q in want and q > m]
            else:
                todo = []
            for q in ([m] if m in want else []) + todo:
                a, t, b = keep[q - 1], keep[q], keep[q + 1]
                pad = lambda x: None if x is None else F.pad(x.permute(2, 0, 1)[None], (0, pw, 0, ph))   # noqa: E731
                outer = (pad(keep.get(q - 3)), pad(keep.get(q + 3)))
                for name, fn in nets:
                    with torch.no_grad():
                        merged = fn(pad(a), pad(b), 0.5, outer)[0]
                    out = merged[0, :, :h, :w].clamp(0, 1).permute(1, 2, 0)
                    mse = float(((luma8(out) - luma8(t)) ** 2).mean())
                    rows[name].append(10.0 * np.log10(255.0 ** 2 / max(mse, 0.01)))
                    fine[name].append(float(lap(luma8(out)) / lap(luma8(t)).clamp_min(1e-6)))
                    del merged, out
                    if dev.type == "mps":            # each net alone needs 3 to 4 GB at 1920x1152, but six in a row
                        torch.mps.empty_cache()      # kept growing past the 7.1 GB cap (guard clip g04, 23:00)
        if dev.type == "mps":
            print("  GPU memory held: %.2f GB" % (torch.mps.driver_allocated_memory() / 2**30), flush=True)
            torch.mps.empty_cache()
        stem = os.path.splitext(os.path.basename(clip))[0]
        res[stem] = {"frames": mids, **{k: [float(v) for v in vs] for k, vs in rows.items()}, **{k + ":detail": vs for k, vs in fine.items()}}
        ref = np.array(rows[nets[0][0]])
        print("%-10s " % stem + "  ".join("%s %.2f" % (k, np.mean(v)) + ("" if j == 0 else " (%+.3f, worst pair %+.2f, best %+.2f)" % (
            float((np.array(v) - ref).mean()), float((np.array(v) - ref).min()), float((np.array(v) - ref).max())))
            for j, (k, v) in enumerate(rows.items())), flush=True)
    names = [k for k, _ in nets]
    print("mean       " + "  ".join("%s %.3f" % (k, np.mean([np.mean(r[k]) for r in res.values()])) for k in names))
    print("detail     " + "  ".join("%s %.3f" % (k, np.mean([np.mean(r[k + ":detail"]) for r in res.values()])) for k in names))
    if args.out:
        with open(args.out, "w") as fh:
            json.dump(res, fh, indent=1)


if __name__ == "__main__":
    main()
