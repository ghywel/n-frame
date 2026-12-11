"""A clip at twice its frame rate, to be watched: every in-between drawn by each network and written between the
photographed frames, losslessly; then stacks of two (on top the first net, below each of the others) at full and
half speed.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/estimators/double.py CLIP --nets released released+cubic pilot+cubic=RUN/last.pt ... --out DIR [--blocks 4]

Nets are named as in footage.py: `released` or name=FILE, `+cubic` or `+paper` for the measured bend. Each network
runs once a pair, as a player would run it, and the bend uses the half-way fields of the pairs on either side that
are already made (one frame of look-ahead); a curved network (fit.py --curved) is given its leads from the released
network's fields. The clip's first and last pairs, which lack an outer frame, are drawn straight.

Written to DIR: <clip>-<net>.mkv (FFV1, 48000/1001 fps) for each net, and <clip>-<first>-over-<net>[-halfspeed].mp4.
"""
import argparse
import os
import subprocess as sp
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth.estimators import footage, host                                           # noqa: E402
from truth.estimators.ifnet import is_curved, ladder, leads_from, load_ifnet, merge, warp   # noqa: E402
from truth.estimators.rife import bent                                               # noqa: E402

FF = footage.FFMPEG


def writer(path, w, h):
    return sp.Popen([FF, "-nostdin", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb48le", "-s", "%dx%d" % (w, h), "-r", "48000/1001", "-i", "-",
                     "-vf", "scale=out_color_matrix=bt709:out_range=tv:flags=bicubic+accurate_rnd+full_chroma_int,format=yuv420p",
                     "-c:v", "ffv1", "-level", "3", "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", path],
                    stdin=sp.PIPE)


def stack(top, bottom, out, slow):
    sp.run([FF, "-nostdin", "-v", "error", "-y", "-i", top, "-i", bottom, "-filter_complex",
            "[0]settb=1001/48000,setpts=N*%d[x];[1]settb=1001/48000,setpts=N*%d[y];[x][y]vstack,fps=48000/1001,format=yuv420p" % (slow, slow),
            "-an", "-c:v", "h264_videotoolbox", "-b:v", "40M", "-profile:v", "high", "-color_range", "tv", "-colorspace", "bt709",
            "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", out], check=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip"); ap.add_argument("--nets", nargs="+", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--blocks", type=int, choices=(4, 5), default=5)
    args = ap.parse_args()
    torch.set_grad_enabled(False)
    dev = host.device()
    bases, specs = {}, []
    for spec in args.nets:
        name, _, path = spec.partition("=")
        key = path or "released"
        if key not in bases:
            bases[key] = load_ifnet(path or None).to(dev).eval()
        specs.append((name, key, name.partition("+")[2] or None))
    if any(is_curved(bases[k]) for _, k, _ in specs) and "released" not in bases:
        bases["released"] = load_ifnet().to(dev).eval()
    plain = [k for k, net in bases.items() if not is_curved(net)]                   # nets whose half-way fields are kept
    w, h, n = footage.probe(args.clip)
    ph, pw = (-h) % 128, (-w) % 128
    os.makedirs(args.out, exist_ok=True)
    stem = os.path.splitext(os.path.basename(args.clip))[0]
    files = {name: os.path.join(args.out, "%s-%s.mkv" % (stem, name.replace("+", "-"))) for name, _, _ in specs}
    pipes = {name: writer(files[name], w, h) for name, _, _ in specs}

    def put(name, x):
        y = (x[0, :, :h, :w].clamp(0, 1) * 65535.0 + 0.5).to(torch.int32).permute(1, 2, 0).cpu().numpy().astype("<u2")
        pipes[name].stdin.write(y.tobytes())

    win, fields = {}, {k: {} for k in plain}

    def draw(k):
        a, img0, img1, b = win.get(k - 1), win[k], win[k + 1], win.get(k + 2)
        for name, key, curve in specs:
            put(name, img0)
            net = bases[key]
            if is_curved(net):
                rel = fields["released"]
                lead = leads_from(rel[k - 1][0] if a is not None else None, rel[k + 1][0] if b is not None else None, a, img0, img1, b)
                out = merge(ladder(net, img0, img1, 0.5, (a, b), lead=lead)[args.blocks - 1])
            else:
                flow, logit = fields[key][k]
                if curve and a is not None and b is not None:
                    out = bent(flow, logit, leads_from(fields[key][k - 1][0], fields[key][k + 1][0], a, img0, img1, b), img0, img1, 0.5, curve)[0]
                else:
                    m = torch.sigmoid(logit)
                    out = warp(img0, flow[:, :2]) * m + warp(img1, flow[:, 2:4]) * (1.0 - m)
            put(name, out)
            if dev.type == "mps":                    # see footage.py: the cache grows across nets otherwise
                torch.mps.empty_cache()

    for i, f in enumerate(footage.frames(args.clip, w, h)):
        win[i] = F.pad(torch.from_numpy(f).to(dev).permute(2, 0, 1)[None], (0, pw, 0, ph))
        if i >= 1:
            for key in plain:
                last = ladder(bases[key], win[i - 1], win[i], 0.5)[args.blocks - 1]
                fields[key][i - 1] = (last[0], last[1])
        if i >= 2:
            draw(i - 2)
        win.pop(i - 4, None)
        for key in plain:
            fields[key].pop(i - 4, None)
        if (i + 1) % 40 == 0:
            print("  %d of %d frames" % (i + 1, n), flush=True)
    last = max(win)
    draw(last - 1)
    for name, _, _ in specs:
        put(name, win[last])
        pipes[name].stdin.close()
        pipes[name].wait()
    first = specs[0][0]
    for name, _, _ in specs[1:]:
        for slow, sfx in ((1, ""), (2, "-halfspeed")):
            stack(files[first], files[name], os.path.join(args.out, "%s-%s-over-%s%s.mp4" % (stem, first.replace("+", "-"), name.replace("+", "-"), sfx)), slow)
    if dev.type == "mps":
        print("GPU memory held: %.2f GB" % (torch.mps.driver_allocated_memory() / 2**30))
    print("written to %s" % args.out)


if __name__ == "__main__":
    main()
