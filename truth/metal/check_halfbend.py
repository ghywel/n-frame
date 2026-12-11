"""The bend in Cadence's form on Metal (truth/metal/halfbend.metal, run by halfcheck.swift as RIFEEngine runs it)
against its PyTorch reference (truth/estimators/halfbend.py).

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/metal/check_halfbend.py

Cases: two pairs of the pan clip and one of the dash clip at 1920x816 in Cadence's 1920x896 model (24 -> 60 phases:
the pair at 0.4 or 0.2, its leads from the pair before at 0.6 or 0.8 and the pair after at 0.2 or 0.4), and one
suite case at 768x432. The fields are the released network's after four blocks, rounded to float16 as the core
writes them; the reference runs on the same rounded values. Printed: the largest difference of each stage, and
the in-between drawn with Cadence's blend from the Metal field against the one from the reference field.
"""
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
from truth.estimators import footage, halfbend, host                                 # noqa: E402
from truth.estimators.ifnet import load_ifnet                                        # noqa: E402

CLIPS = os.path.expanduser("~/np-scratch-int/n-frame/hard-20261210")


def clip_frames(path, first, count):
    w, h, n = footage.probe(path)
    out = []
    for i, f in enumerate(footage.frames(path, w, h)):
        if i >= first:
            out.append(f)
        if len(out) == count:
            break
    return out, w, h


def main():
    torch.set_grad_enabled(False)
    dev = host.device()
    net = load_ifnet().to(dev).eval()
    root = os.path.join(suite.cache_dir(), "metal")
    os.makedirs(root, exist_ok=True)
    exe = os.path.join(root, "halfcheck")
    src = os.path.join(HERE, "halfcheck.swift")
    if not os.path.exists(exe) or os.path.getmtime(exe) < os.path.getmtime(src):
        sp.run(["swiftc", "-O", src, "-o", exe], check=True)
    cases = []
    for name, path, first, t, tb, tf in (("pan 32-33", "pan.mkv", 31, 0.4, 0.6, 0.2), ("pan 33-34", "pan.mkv", 32, 0.2, 0.8, 0.4),
                                         ("dash 76-77", "dash.mkv", 75, 0.4, 0.6, 0.2)):
        fr, w, h = clip_frames(os.path.join(CLIPS, path), first, 4)
        cases.append((name, fr, w, h, t, tb, tf))
    case = suite.select(["accel/pan-acc"])[0]
    clip = suite.load(case)
    cases.append(("suite accel/pan-acc", [clip.frame(float(k)).astype(np.float32) / 255.0 for k in (1, 2, 3, 4)],
                  clip.src.shape[2], clip.src.shape[1], 0.5, 0.5, 0.5))
    print("%-20s %9s %9s %9s %9s %9s %9s  %s" % ("case", "lead A", "lead B", "trust A", "trust B", "pair tr", "bent", "picture (Metal field vs reference field)"))
    for name, fr, W, H, t, tb, tf in cases:
        pic = [torch.from_numpy(np.ascontiguousarray(f, dtype=np.float32)).to(dev).permute(2, 0, 1)[None] for f in fr]
        pad = [F.pad(x, (0, (-W) % 128, 0, (-H) % 128)) for x in pic]
        half = lambda a, b, ph: tuple(x.half().float() for x in halfbend.fields(net, a, b, ph))   # noqa: E731
        fa, fm, fb = half(pad[0], pad[1], tb), half(pad[1], pad[2], t), half(pad[2], pad[3], tf)
        la = halfbend.lead_into(fa[0], pad[0], pad[1], H, W)
        lb = halfbend.lead_out(fb[0], pad[2], pad[3], H, W)
        parts = {}
        flow, logit = halfbend.bent(fm[0], fm[1], la, lb, pad[1], pad[2], t, H, W, parts)
        tp = halfbend.trust(halfbend.sample(pad[1], fm[0][:, :2], H, W), halfbend.sample(pad[2], fm[0][:, 2:4], H, W), H, W)
        h2, w2 = fm[0].shape[2:]
        work = os.path.join(root, "half-" + name.replace(" ", "-").replace("/", "-"))
        os.makedirs(work, exist_ok=True)
        json.dump({"w2": w2, "h2": h2, "Wc": W, "Hc": H, "t": t}, open(os.path.join(work, "meta.json"), "w"))
        for key, (fl, lg) in (("fa", fa), ("fm", fm), ("fb", fb)):
            torch.cat((fl, lg), 1)[0].reshape(5 * h2, w2).half().cpu().numpy().astype("<f2").tofile(os.path.join(work, key + ".f16"))
        for key, x in zip(("prev", "f0", "f1", "next"), pic):
            rgba = torch.cat((x[0], torch.ones_like(x[0, :1])), 0).permute(1, 2, 0)
            rgba.cpu().numpy().astype("<f4").tofile(os.path.join(work, key + ".f32"))
        sp.run([exe, work, os.path.join(HERE, "halfbend.metal")], check=True, capture_output=True)
        got = lambda k, c: torch.from_numpy(np.fromfile(os.path.join(work, "metal-%s.f32" % k), "<f4").reshape(1, c, h2, w2)).to(dev)   # noqa: E731
        mla, mlb, mtp, mbent = got("la", 3), got("lb", 3), got("tp", 1), got("bent", 5)
        sa, sb, spair = np.fromfile(os.path.join(work, "metal-scales.f32"), "<f4")
        worst = lambda a, b: float((a - b).abs().max())                               # noqa: E731
        ref_pic = halfbend.blend_up(flow, logit, pad[1], pad[2], H, W)
        met_pic = halfbend.blend_up(mbent[:, :4], mbent[:, 4:5], pad[1], pad[2], H, W)
        straight = halfbend.blend_up(fm[0], fm[1], pad[1], pad[2], H, W)
        q = lambda x: (x * 255.0 + 0.5).floor()                                       # noqa: E731
        psnr = 10 * np.log10(255.0 ** 2 / max(float(((q(ref_pic) - q(met_pic)) ** 2).mean()), 1e-12))
        moved = float(parts["by"].norm(dim=1).max())
        print("%-20s %9.1e %9.1e %9.1e %9.1e %9.1e %9.1e  %.1f dB apart, largest %d levels; the bend moved up to %.2f half-size px, "
              "%.1f levels of picture at most" % (
                  name, worst(mla[:, :2], la[:, :2]), worst(mlb[:, :2], lb[:, :2]), worst(mla[:, 2:] * float(sa), la[:, 2:]),
                  worst(mlb[:, 2:] * float(sb), lb[:, 2:]), worst(mtp * float(spair), tp), worst(mbent, torch.cat((flow, logit), 1)),
                  psnr, int((q(ref_pic) - q(met_pic)).abs().max()), moved, float((q(ref_pic) - q(straight)).abs().max())))


if __name__ == "__main__":
    main()
