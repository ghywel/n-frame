"""Crops of withheld frames, side by side: the photographed frame and each net's drawing of it, from the same pair
and outer frames that footage.py uses, so a score there can be looked at here.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/estimators/stills.py CLIP --frames 63 65 127 --nets released released+cubic pilot=FILE --out SHEET.png

Each row is one withheld frame; the crop (--crop W H, default 480 320) is centred where the nets disagree most (the
spread of their luma errors, averaged over 64 px), and its label gives each net's PSNR on the whole frame. A second
sheet, SHEET-err.png, shows each net's luma error in the same crops (white = 32 levels or more).
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth import viz                                                                # noqa: E402
from truth.estimators import footage, host                                           # noqa: E402
from truth.estimators.ifnet import load_ifnet                                        # noqa: E402
from truth.estimators.rife import as_fn                                              # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip"); ap.add_argument("--frames", type=int, nargs="+", required=True)
    ap.add_argument("--nets", nargs="+", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--crop", type=int, nargs=2, default=(480, 320)); ap.add_argument("--blocks", type=int, choices=(4, 5), default=5)
    args = ap.parse_args()
    torch.set_grad_enabled(False)
    dev = host.device()
    nets, loaded = [], {}
    for spec in args.nets:
        name, _, path = spec.partition("=")
        if path not in loaded:
            loaded[path] = load_ifnet(path or None).to(dev).eval()
        nets.append((name, as_fn(loaded[path], args.blocks, name.partition("+")[2] or None)))
    w, h, n = footage.probe(args.clip)
    cw, ch = min(args.crop[0], w), min(args.crop[1], h)
    pad = lambda x: None if x is None else F.pad(x.permute(2, 0, 1)[None], (0, (-w) % 128, 0, (-h) % 128))   # noqa: E731
    want, keep, tiles, errs, labels = sorted(set(args.frames)), {}, [], [], []
    for i, f in enumerate(footage.frames(args.clip, w, h)):
        keep[i] = torch.from_numpy(f).to(dev)
        keep.pop(i - 7, None)
        for q in [q for q in want if q + 3 == i or (i == n - 1 and q + 3 > i)]:
            t = keep[q]
            outs, lum = [], []
            for name, fn in nets:
                out = fn(pad(keep[q - 1]), pad(keep[q + 1]), 0.5, (pad(keep.get(q - 3)), pad(keep.get(q + 3))))[0][0, :, :h, :w].clamp(0, 1).permute(1, 2, 0)
                outs.append(out)
                lum.append((footage.luma8(out) - footage.luma8(t)).abs())
            psnr = [10.0 * np.log10(255.0 ** 2 / max(float((e ** 2).mean()), 0.01)) for e in lum]
            pooled = torch.stack([F.avg_pool2d(e[None, None], 64, 16)[0, 0] for e in lum])
            spread = pooled.max(0).values - pooled.min(0).values
            r, c = divmod(int(spread.argmax()), spread.shape[1])
            y0 = int(np.clip(r * 16 + 32 - ch // 2, 0, h - ch)); x0 = int(np.clip(c * 16 + 32 - cw // 2, 0, w - cw))
            crop = lambda x: (x[y0:y0 + ch, x0:x0 + cw].cpu().numpy() * 255.0 + 0.5).astype(np.uint8)   # noqa: E731
            tiles += [crop(t)] + [crop(o) for o in outs]
            errs += [crop(t)] + [np.repeat((e[y0:y0 + ch, x0:x0 + cw].cpu().numpy() * (255.0 / 32.0)).clip(0, 255).astype(np.uint8)[..., None], 3, 2) for e in lum]
            labels += ["F%d PHOTO %d,%d" % (q, x0, y0)] + ["%s %.1f" % (name, p) for (name, _), p in zip(nets, psnr)]
            print("frame %d: crop at x %d y %d; " % (q, x0, y0) + "  ".join("%s %.2f" % (name, p) for (name, _), p in zip(nets, psnr)), flush=True)
    viz.write_png(args.out, viz.sheet(tiles, cols=len(nets) + 1, labels=labels))
    viz.write_png(os.path.splitext(args.out)[0] + "-err.png", viz.sheet(errs, cols=len(nets) + 1, labels=labels))
    print("written %s" % args.out)


if __name__ == "__main__":
    main()
