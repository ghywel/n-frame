"""RIFE 4.25 (Practical-RIFE, IFNet_HDv3) over the suite.

Run with the PyTorch environment, from the repository root:

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/estimators/rife.py [cases] [--weights FILE] [--name NAME] [--blocks 4] [--curve cubic|paper] [--flows]
    python3 -I truth/__main__.py score NAME=<the directory it prints>

Without --weights it loads the released weights; with it, a state dict saved by truth/train (a fine-tuned copy).
The network is used as its authors' inference script uses it: scale 1, frames padded with black to a multiple of 128.

--curve uses four frames with a two-frame network and no training. The network's half-way fields for the pair
before (A, 0) and the pair after (1, B) are turned into the motion from frame 0 to A and from frame 1 to B on those
frames' own pixels (ifnet.leads), and carried to the in-between along the motions already found. That gives every
point's two accelerations (the second differences of its places in frames A, 0, 1 and in frames 0, 1, B), trusted
only as far as the pictures bear them out (ifnet.seed: across a cut, at a clip's end, or where a point is hidden,
there is none), and the straight-line answer is moved by the bend they imply: `cubic` moves the whole answer by w (1 - w) / 2
times the acceleration at time (1 + w) / 3 (exact for a cubic path), `paper` gives each of the two motions its own
parabola, as Quadratic Video Interpolation (Xu et al. 2019) does. A player that doubles the frame rate has the two
neighbouring pairs' half-way fields already, so there the bend costs warps and no further run of the network, and
one frame of look-ahead.

--flows also writes the network's frame-to-frame motions (`flow` 2 -> 3, `flow_2_1`, `flow_2_4`), for the suite's
motion and change-of-motion scores. (The network cannot be asked for them directly: with the in-between placed on
a frame itself, w = 0, its fields are 6 to 14 px out on plain cases. They are made from its half-way fields.)

A curved network (truth/train/fit.py --curved) is given its leads by the released two-frame network, as it was in
training.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import torch                                                                         # noqa: E402

from truth import suite                                                              # noqa: E402
from truth.estimators import host                                                    # noqa: E402
from truth.estimators.ifnet import bend, from_first, halfway, is_curved, ladder, leads, load_ifnet, merge, seed, warp  # noqa: E402


def as_fn(net, blocks=5, curve=None, probe=None):
    """blocks = 4 stops before the network's last block, as the form that runs in real time on the Neural Engine does.
    curve: None, "cubic" or "paper" (see the module's notes). probe: the two-frame network that measures a curved
    network's leads (the released one if None)."""
    if curve and curve.startswith("half"):              # Cadence's form: half-size fields, leads at phases tb, tf
        from truth.estimators import halfbend
        p = curve.split(":")
        return halfbend.as_fn(net, *((float(p[1]), float(p[2])) if len(p) == 3 else (None, None)), blocks=blocks)
    if is_curved(net) and probe is None:
        probe = load_ifnet().to(next(net.parameters()).device)

    def fn(img0, img1, w, outer=None):
        lead = None
        if is_curved(net):
            lead = leads(probe, *((None, img0, img1, None) if outer is None else (outer[0], img0, img1, outer[1])), blocks)
        last = ladder(net, img0, img1, w, outer, lead=lead)[blocks - 1]
        flow, logit = last[0], last[1]
        a, b = outer if (curve and outer is not None) else (None, None)
        if a is None or b is None:                           # the bend needs both outer frames
            return merge(last), flow, torch.sigmoid(logit)
        return bent(flow, logit, leads(net, a, img0, img1, b, blocks), img0, img1, w, curve)
    return fn


def bent(flow, logit, lead, img0, img1, w, curve="cubic"):
    """A two-frame network's answer (its two motions and mask logit at w) moved by the bend that the leads (see
    ifnet.leads) imply: (the in-between, the motions, the mask)."""
    acc = seed(lead, flow, img0, img1)
    ts = torch.full_like(flow[:, :1], float(w))
    if curve == "paper":                                     # each motion by its own parabola
        k = ts * (1.0 - ts) / 2.0
        flow = torch.cat((flow[:, :2] + k * acc[:, :2], flow[:, 2:4] + k * acc[:, 2:]), 1)
    else:                                                    # the whole straight-line answer, moved by the bend
        by = bend(acc, ts)
        flow, logit = warp(flow, by) + by.repeat(1, 2, 1, 1), warp(logit, by)
    share = torch.sigmoid(logit)
    return warp(img0, flow[:, :2]) * share + warp(img1, flow[:, 2:4]) * (1.0 - share), flow, share


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cases", nargs="*")
    ap.add_argument("--weights")
    ap.add_argument("--name", default=None)
    ap.add_argument("--blocks", type=int, choices=(4, 5), default=5)
    ap.add_argument("--curve", help="four frames, no training: the bend from measured accelerations: cubic or paper; "
                    "half (Cadence's form, straight) or half:TB:TF (Cadence's form bent, leads from the neighbouring "
                    "pairs' half-size fields at phases TB and TF; see halfbend.py)")
    ap.add_argument("--flows", action="store_true", help="also write the frame-to-frame motions 2 -> 3, 2 -> 1, 2 -> 4")
    args = ap.parse_args()
    name = args.name or ("rife425" if not args.weights else os.path.splitext(os.path.basename(args.weights))[0])
    dev = host.device()
    net = load_ifnet(args.weights).to(dev)
    out = host.run(as_fn(net, args.blocks, args.curve), suite.select(args.cases), host.answers_dir(name), dev,
                   multiple=128, fill="zero", flow_fn=(lambda a, b: from_first(halfway(net, a, b, args.blocks))) if args.flows else None)
    print(out)


if __name__ == "__main__":
    main()
