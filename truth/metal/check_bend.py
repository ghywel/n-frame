"""The measured bend on Metal (truth/metal/bend.metal) against its PyTorch reference (truth/estimators/ifnet.py,
rife.py --curve cubic), on suite cases. No timing is taken.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/metal/check_bend.py [cases] [--w 0.5] [--weights RUN/last.pt]

For each case the released two-frame network (or --weights) is run in PyTorch, on the CPU so that the run is the
same every time, for the pair (frames 2, 3) at w and for the pairs on either side (1-2 and 3-4) half way. Those
fields and the four frames go to the Metal passes; the reference goes through the same steps in PyTorch, and also
through rife.py's own `as_fn`, which the suite was scored with. Reported: the largest difference of each stage
(the leads in px, the trusts, the bend in px, the moved motions in px, the picture in 8-bit levels), the picture's
PSNR between Metal and the reference, and both against the exact in-between.

The harness (bendcheck.swift) is built once into <cache>/metal/ with swiftc; the kernels are compiled from
bend.metal when it runs.
"""
import argparse
import json
import os
import subprocess as sp
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(os.path.dirname(HERE)))

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth import suite                                                              # noqa: E402
from truth.estimators.ifnet import TRUST, bend, from_first, from_second, halfway, ladder, load_ifnet, seed, trust, warp   # noqa: E402
from truth.estimators.rife import as_fn                                              # noqa: E402

CASES = ["accel/pan-acc", "accel/crash-zoom", "hard/head-pan-accel", "toon/on-twos", "kin/disc-flat-grow-acc", "film/night", "aperture/barber"]
ROUNDS = 3


def build(out):
    exe = os.path.join(out, "bendcheck")
    src = os.path.join(HERE, "bendcheck.swift")
    if not os.path.exists(exe) or os.path.getmtime(exe) < os.path.getmtime(src):
        os.makedirs(out, exist_ok=True)
        sp.run(["swiftc", "-O", src, "-o", exe], check=True)
    return exe


def psnr8(x, y):
    d = np.round(np.clip(x, 0, 1) * 255.0) - np.round(np.clip(y, 0, 1) * 255.0)
    return 10.0 * np.log10(65025.0 / max(float((d * d).mean()), 1e-10))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cases", nargs="*")
    ap.add_argument("--w", type=float, default=0.5)
    ap.add_argument("--weights")
    args = ap.parse_args()
    torch.set_grad_enabled(False)
    suite.load_all()
    root = os.path.join(suite.cache_dir(), "metal")
    exe = build(root)
    net = load_ifnet(args.weights)
    fn = as_fn(net, 5, "cubic")
    print("%-24s %8s %8s %8s %8s %8s %8s %9s | %8s | %8s %8s %8s" % (
        "case (max |Metal - ref|)", "lead a", "lead b", "trust a", "trust b", "trust p", "bend", "motions", "levels",
        "dB M:ref", "M:truth", "ref:truth"))
    worst = 0.0
    for case in suite.select(args.cases or CASES):
        clip = suite.load(case)
        H, W = clip.src.shape[1:3]
        ph, pw = (-H) % 128, (-W) % 128
        fr = {t: F.pad(torch.from_numpy(f).permute(2, 0, 1)[None].float() / 255.0, (0, pw, 0, ph)) for t, f in zip(case.src, clip.src)}
        a, img0, img1, b = fr[1.0], fr[2.0], fr[3.0], fr[4.0]
        g = halfway(net, torch.cat((a, img1)), torch.cat((img0, b)))
        ga, gb = g[:1], g[1:]
        last = ladder(net, img0, img1, args.w)[4]
        flow, logit = last[0], last[1]
        # the reference, step by step (ifnet.leads, seed; rife.as_fn)
        ma = from_second(ga, ROUNDS)
        ma = torch.cat((ma, trust(warp(a, ma), img0)), 1)
        mb = from_first(gb, ROUNDS)
        mb = torch.cat((mb, trust(warp(b, mb), img1)), 1)
        tp = trust(warp(img0, flow[:, :2]), warp(img1, flow[:, 2:4]))
        keep = torch.ones(1, 2, dtype=torch.bool)
        acc = seed((ma, mb, keep), flow, img0, img1)
        ts = torch.full_like(flow[:, :1], args.w)
        by = bend(acc, ts)
        moved, lg = warp(flow, by) + by.repeat(1, 2, 1, 1), warp(logit, by)
        share = torch.sigmoid(lg)
        ref = warp(img0, moved[:, :2]) * share + warp(img1, moved[:, 2:4]) * (1.0 - share)
        whole = fn(img0, img1, args.w, (a, b))[0]
        same = float((whole - ref).abs().max())
        # the Metal passes
        work = os.path.join(root, "check", case.family, case.name)
        os.makedirs(work, exist_ok=True)
        Hp, Wp = img0.shape[2:]
        json.dump({"W": Wp, "H": Hp, "w": args.w, "rounds": ROUNDS, "scale": TRUST}, open(os.path.join(work, "meta.json"), "w"))
        for k, v in (("a", a), ("img0", img0), ("img1", img1), ("b", b), ("ga", ga), ("gb", gb), ("flow", flow), ("logit", logit)):
            v[0].contiguous().numpy().astype("<f4").tofile(os.path.join(work, k + ".f32"))
        sp.run([exe, work, os.path.join(HERE, "bend.metal")], check=True, capture_output=True)
        got = lambda k, c: np.fromfile(os.path.join(work, "metal-%s.f32" % k), "<f4").reshape(c, Hp, Wp)   # noqa: E731
        diff = lambda k, c, r: float(np.abs(got(k, c) - r[0].numpy()).max())                                 # noqa: E731
        out_m, out_r = got("out", 3)[:, :H, :W], ref[0, :, :H, :W].numpy()
        gt = clip.mid[list(case.mid).index(2.0 + args.w)].astype(np.float64).transpose(2, 0, 1) / 255.0 if (2.0 + args.w) in case.mid else None
        levels = float(np.abs(np.round(np.clip(out_m, 0, 1) * 255) - np.round(np.clip(out_r, 0, 1) * 255)).max())
        worst = max(worst, levels)
        print("%-24s %8.1e %8.1e %8.1e %8.1e %8.1e %8.1e %9.1e | %8.0f | %8.2f %8s %8s%s" % (
            case.id, float(np.abs(got("ma", 3)[:2] - ma[0, :2].numpy()).max()), float(np.abs(got("mb", 3)[:2] - mb[0, :2].numpy()).max()),
            float(np.abs(got("ma", 3)[2] - ma[0, 2].numpy()).max()), float(np.abs(got("mb", 3)[2] - mb[0, 2].numpy()).max()),
            diff("tp", 1, tp), diff("by", 2, by), diff("flow", 4, moved), levels, psnr8(out_m, out_r),
            "%.2f" % psnr8(out_m, gt) if gt is not None else "-", "%.2f" % psnr8(out_r, gt) if gt is not None else "-",
            "" if same < 1e-4 else "   (the step-by-step reference differs from as_fn by %.1e)" % same), flush=True)
        case.drop()
    print("largest difference in the picture: %.0f 8-bit level%s" % (worst, "" if worst == 1 else "s"))


if __name__ == "__main__":
    main()
