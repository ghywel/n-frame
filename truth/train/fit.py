"""Fitting RIFE 4.25's network to exact truth.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/train/fit.py --data SET --val SET --out DIR [--steps 3000] [--batch 8] [--lr 3e-5] [--init FILE]

The network starts from the released weights (or --init) and is trained on random scenes (truth/sample.py, written
out by `truth dataset`) with three losses, each asked only where the truth can answer:

    picture   the in-between it makes against the true one: a Laplacian pyramid, as RIFE's own training uses; asked
              only of samples whose frames are clean (see below)
    motion    its two motion fields, at every stage of its coarse-to-fine ladder, against the exact ones, wherever
              the point they lead to can be seen in that frame
    mask      which frame it takes the picture from, wherever the point can be seen in only one of them

--frames 4 trains the wide form (truth/estimators/ifnet.py), which also sees the frame before the pair and the frame
after it; it starts as the plain network, because every added weight starts at zero. One time in ten an outer frame
is withheld (black), so the network also works at the ends of a clip.

--curved trains the curved form: the wide one carrying two accelerations a pixel, from which the bend of the path is
worked out by law rather than learned (see ifnet.py). The accelerations start from those the released two-frame
network's own fields show over the four frames (its `leads`, measured afresh for every sample and not trained), so
before training the answer is the plain network's moved by the measured bend, and the network learns the correction.
A fourth loss asks for the accelerations:

    accel     its two accelerations, at every stage, against the second differences of the point's exact places in
              the four frames (the set needs `dataset --far`)

The picture is not asked for where the camera's frames have grain (45% of the samples) unless --grainy-picture is
given. The target has none, and the network makes its picture by mixing the two frames it has pulled into place: with
grain in them and none in the target, mixing them half and half is rewarded as denoising. A first pilot learned to do
that nearly everywhere (86 to 97% of points, against 1 to 8% for the released network on moving pictures), which
blurs a clean picture wherever its two motions disagree a little (the head pans lost 3 dB) and on film would give
in-betweens with less grain than their neighbours. Those samples still teach the motion and the mask.

Nor does the picture loss reach the mask (unless --free-mask): the picture is made with the mask as it stands, so
only the two motions are moved by it. A pixel loss rewards mixing wherever the two pulled frames disagree, grain or
none (two guesses averaged are nearer the truth than either, and softer), and with the picture asked of clean
samples only the mixing still rose from 13% of points to 37% in 60 steps. And that is still not enough: with
nothing holding it, the mask drifts to a mix on its own as the rest of the network changes under it (13% to 38% in
50 steps). So a fifth loss holds it:

    keep      where a point is seen in both frames, the mask of the released network on the same pair (--keep)

The mask is taught by the truth where the truth has an answer (a point seen in one frame only) and otherwise keeps
the released network's habit. Whether to mix or to pick where both frames show the point is a choice about the look
(a mix is right through a fade and keeps half the grain; a pick is sharp and repeats one frame's grain), not
something this training should change by accident.

Validation reports `psnr_clean` and `psnr_grainy` apart, and `mix`, the share of points seen in both frames where
the mask is between 0.4 and 0.6.

Training runs on the GPU (Metal, through PyTorch): the Neural Engine runs finished networks, it does not train them.
Checkpoints are plain state dicts, which truth/estimators/rife.py --weights reads.
"""
import argparse
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth.estimators.ifnet import added, curve, is_curved, is_wide, ladder, leads, load_ifnet, merge, widen  # noqa: E402
from truth.estimators import host                                                    # noqa: E402
from truth.train import data                                                         # noqa: E402

GAMMA = 0.8                                          # each coarser stage's motion counts this much less


class Pyramid:
    """Mean absolute difference of two pictures' Laplacian pyramids (five band-pass levels and what is left)."""

    def __init__(self, dev, levels=5):
        k = torch.tensor([1.0, 4.0, 6.0, 4.0, 1.0])
        self.k = (k[:, None] * k[None, :] / 256.0).repeat(3, 1, 1, 1).to(dev)
        self.levels = levels

    def _blur(self, x, gain=1.0):
        return F.conv2d(F.pad(x, (2, 2, 2, 2), mode="reflect"), self.k * gain, groups=3)

    def split(self, x):
        out = []
        for _ in range(self.levels):
            down = self._blur(x)[:, :, ::2, ::2]
            up = torch.zeros_like(x)
            up[:, :, ::2, ::2] = down
            out.append(x - self._blur(up, 4.0))
            x = down
        return out + [x]

    def __call__(self, a, b, keep=None):
        """keep: (B,) the samples that count (all of them if None)."""
        per = sum((p - q).abs().mean(dim=(1, 2, 3)) for p, q in zip(self.split(a), self.split(b)))
        return per.mean() if keep is None else (per * keep).sum() / keep.sum().clamp_min(1.0)


class Feed:
    """Batches from a set on disk, on the device: frames (B, 5, 3, H, W) in 0-1 (frames 1, 2, 3, 4, the in-between),
    motion (B, 4, H, W) in px, masks (B, 3, H, W) bool (motion defined, seen in frame 2, seen in frame 3), w (B,).
    Where the set holds the outer frames' truth, the motion has four more channels (to frame 1, to frame 4) and
    the masks one more (those are defined). Last, clean (B,) bool: the sample's frames have no grain."""

    def __init__(self, ds, dev, seed=0):
        self.ds, self.dev = ds, dev
        self.grain = ds.grains()
        self.rs = np.random.RandomState(seed)
        self.order, self.at = np.zeros(0, dtype=np.int64), 0

    def take(self, ids, augment=False):
        rows = [self.ds[int(i)] for i in ids]
        img = torch.from_numpy(np.stack([r[0] for r in rows])).to(self.dev).permute(0, 1, 4, 2, 3).float() / 255.0
        flow = torch.from_numpy(np.stack([r[1] for r in rows])).to(self.dev).float() / data.STEP
        vis = np.stack([r[2] for r in rows])
        m = torch.from_numpy(np.stack([(vis & 1) > 0, (vis & 2) > 0, (vis & 4) > 0], axis=1)).to(self.dev)
        if self.ds.has_far:
            out = [self.ds.outer(int(i)) for i in ids]
            flow = torch.cat((flow, torch.from_numpy(np.stack([o[0] for o in out])).to(self.dev).float() / data.STEP), 1)
            m = torch.cat((m, torch.from_numpy(np.stack([(o[1] & 1) > 0 for o in out])[:, None]).to(self.dev)), 1)
        w = torch.from_numpy(np.array([float(r[3][0]) - 2.0 for r in rows], dtype=np.float32)).to(self.dev)
        clean = torch.from_numpy(np.array([self.grain[int(i)] == 0.0 for i in ids])).to(self.dev)
        if augment:
            B, n = len(ids), flow.shape[1] // 2
            pick = lambda: torch.from_numpy(self.rs.uniform(size=B) < 0.5).to(self.dev)   # noqa: E731
            sign = lambda s: torch.tensor(s * n, device=self.dev).view(1, 2 * n, 1, 1)    # noqa: E731
            for axis, s in ((-1, [-1.0, 1.0]), (-2, [1.0, -1.0])):                        # mirrored left-right, up-down
                k = pick()
                img = torch.where(k.view(B, 1, 1, 1, 1), img.flip(axis), img)
                flow = torch.where(k.view(B, 1, 1, 1), flow.flip(axis) * sign(s), flow)
                m = torch.where(k.view(B, 1, 1, 1), m.flip(axis), m)
            k = pick()                                                                    # run backwards
            img = torch.where(k.view(B, 1, 1, 1, 1), img[:, [3, 2, 1, 0, 4]], img)
            flow = torch.where(k.view(B, 1, 1, 1), flow[:, [2, 3, 0, 1, 6, 7, 4, 5][:2 * n]], flow)
            m = torch.where(k.view(B, 1, 1, 1), m[:, [0, 2, 1, 3][:m.shape[1]]], m)
            w = torch.where(k, 1.0 - w, w)
            if self.rs.uniform() < 0.5:                                                   # colours changed round
                img = img[:, :, [int(c) for c in self.rs.permutation(3)]]
        return img, flow, m, w, clean

    def next(self, batch):
        if self.at + batch > len(self.order):
            self.order, self.at = self.rs.permutation(len(self.ds)), 0
        ids = self.order[self.at:self.at + batch]
        self.at += batch
        return self.take(ids, augment=True)


TAILS = ((4, 1.0), (3, 0.5))                         # the stages whose picture and mask are asked for, and how much
WILD = 64.0                                          # px a frame^2: beyond this an acceleration is not asked for


def true_acc(flow, m):
    """The two accelerations of every point of the in-between (B, 4, H, W: A0 then A1) from its exact places in the
    four frames, and where they can be asked for."""
    f0, f1, fa, fb = flow[:, :2], flow[:, 2:4], flow[:, 4:6], flow[:, 6:8]
    acc = torch.cat((fa - 2.0 * f0 + f1, f0 - 2.0 * f1 + fb), 1)
    return acc, m[:, 0] & m[:, 3] & (acc.abs().amax(1) < WILD)


def mixed(stage, hold):
    """The stage's in-between; hold: with the mask as it stands, so that a loss on the picture does not move it."""
    flow, logit, w0, w1 = stage
    m = torch.sigmoid(logit.detach() if hold else logit)
    return w0 * m + w1 * (1.0 - m)


def losses(stages, gt, flow, m, pyramid, tails=TAILS, accs=None, keep=None, hold=True, ref=None):
    """(picture loss, motion loss in px, mask loss, acceleration loss in px a frame^2, the loss that holds the mask).
    The picture and the mask are asked of the last stage and, at half weight, of the one before it, which is where
    the network stops in the form that runs in real time on the Neural Engine (without its last block). keep: (B,)
    the samples whose picture is asked for (all of them if None). ref: the released network's stages for the same
    pair, whose mask is to be kept where both frames show the point."""
    valid, s0, s1 = m[:, 0], m[:, 1], m[:, 2]
    m0, m1 = valid & s0, valid & s1
    n = m0.sum() + m1.sum() + 1
    motion = 0.0
    for i, (fl, _, _, _) in enumerate(stages):
        e0 = (fl[:, :2] - flow[:, :2]).abs().sum(1)
        e1 = (fl[:, 2:4] - flow[:, 2:4]).abs().sum(1)
        motion = motion + GAMMA ** (len(stages) - 1 - i) * ((e0 * m0).sum() + (e1 * m1).sum()) / n
    only0, only1 = m0 & ~s1, m1 & ~s0
    picture = mask = 0.0
    held = torch.zeros((), device=gt.device)
    for k, wt in tails:
        picture = picture + wt * pyramid(mixed(stages[k], hold), gt, keep)
        bce = F.binary_cross_entropy_with_logits(stages[k][1][:, 0], only0.float(), reduction="none")
        mask = mask + wt * (bce * (only0 | only1)).sum() / valid.numel()
        if ref is not None:
            was = torch.sigmoid(ref[k][1][:, 0])
            bce = F.binary_cross_entropy_with_logits(stages[k][1][:, 0], was, reduction="none") - F.binary_cross_entropy(was, was, reduction="none")
            held = held + wt * (bce * (m0 & m1)).sum() / valid.numel()
    accel = torch.zeros((), device=gt.device)
    if accs:
        want, ask = true_acc(flow, m)
        for i, a in enumerate(accs):
            accel = accel + GAMMA ** (len(accs) - 1 - i) * ((a - want).abs().sum(1) * ask).sum() / (2.0 * ask.sum() + 1)
    return picture, motion, mask, accel, held


BENT = 0.25                                          # px off the straight line at which a path counts as bent


@torch.no_grad()
def measure(net, feed, count, batch=8, probe=None):
    """How the network does on the first `count` samples of a set, with nothing changed about them.

    `bent` is what no two-frame method can know: the points whose true place in the in-between is at least BENT px
    off the straight line between their places in the two frames (and the samples where that is so on average).
    `even` is the rest. Motion errors are averaged over points, pictures over samples. `psnr_clean` and
    `psnr_grainy` are the samples whose frames have no grain and those that have; `mix` is the share of points seen
    in both frames where the two are mixed about half and half (mask 0.4 to 0.6)."""
    db, db4, lap, bend_of, cleans = [], [], [], [], []
    tot = dict.fromkeys(("both", "n_both", "bent", "n_bent", "even", "n_even", "one", "n_one", "wrong", "acc", "acc0", "n_acc", "mix"), 0.0)
    pyr = Pyramid(feed.dev)

    def psnr(x, gt):
        mse = ((torch.round(x.clamp(0, 1) * 255.0) - torch.round(gt * 255.0)) ** 2).mean(dim=(1, 2, 3)) / 65025.0
        return (-10.0 * torch.log10(mse.clamp_min(1e-10))).tolist()

    for a in range(0, count, batch):
        img, flow, m, w, clean = feed.take(range(a, min(a + batch, count)))
        cleans += clean.tolist()
        accs = []
        lead = leads(probe, img[:, 0], img[:, 1], img[:, 2], img[:, 3]) if probe is not None else None
        st = ladder(net, img[:, 1], img[:, 2], w, (img[:, 0], img[:, 3]), accs=accs, lead=lead)
        out, fl, mk = merge(st[-1]).clamp(0, 1), st[-1][0], torch.sigmoid(st[-1][1][:, 0])
        gt = img[:, 4]
        if flow.shape[1] == 8:                               # the accelerations, where the set knows them
            want, ask = true_acc(flow, m)
            got = accs[-1] if accs else torch.zeros_like(want)
            for k, d in (("acc", got - want), ("acc0", want)):
                tot[k] += float(((torch.linalg.vector_norm(d[:, :2], dim=1) + torch.linalg.vector_norm(d[:, 2:], dim=1)) * 0.5 * ask).sum())
            tot["n_acc"] += float(ask.sum())
        db += psnr(out, gt)
        db4 += psnr(merge(st[-2]), gt)
        lap.append(float(pyr(out, gt)))
        valid, s0, s1 = m[:, 0], m[:, 1], m[:, 2]
        e0, e1 = torch.linalg.vector_norm(fl[:, :2] - flow[:, :2], dim=1), torch.linalg.vector_norm(fl[:, 2:4] - flow[:, 2:4], dim=1)
        both, only0, only1 = valid & s0 & s1, valid & s0 & ~s1, valid & s1 & ~s0
        wv = w.view(-1, 1, 1, 1)
        bend = torch.linalg.vector_norm((1.0 - wv) * flow[:, :2] + wv * flow[:, 2:4], dim=1)
        e, bent = 0.5 * (e0 + e1), both & (bend >= BENT)
        for k, sel in (("both", both), ("bent", bent), ("even", both & ~bent)):
            tot[k] += float((e * sel).sum())
            tot["n_" + k] += float(sel.sum())
        bend_of += ((bend * both).sum(dim=(1, 2)) / both.sum(dim=(1, 2)).clamp_min(1)).tolist()
        tot["one"] += float((e0 * only0).sum() + (e1 * only1).sum())
        tot["wrong"] += float(((1.0 - mk) * only0).sum() + (mk * only1).sum())
        tot["mix"] += float(((mk > 0.4) & (mk < 0.6) & both).sum())
        tot["n_one"] += float(only0.sum() + only1.sum())

    def mean(xs, keep):
        xs = [x for x, b in zip(xs, bend_of) if keep(b)]
        return float(np.mean(xs)) if xs else None

    per = lambda k: tot[k] / max(tot["n_" + k], 1.0)                                 # noqa: E731
    part = lambda want: float(np.mean([x for x, c in zip(db, cleans) if c == want])) if any(c == want for c in cleans) else None   # noqa: E731
    return {"psnr": float(np.mean(db)), "psnr_4_blocks": float(np.mean(db4)), "psnr_clean": part(True), "psnr_grainy": part(False),
            "mix": tot["mix"] / max(tot["n_both"], 1.0),
            "psnr_bent": mean(db, lambda b: b >= BENT), "psnr_even": mean(db, lambda b: b < BENT),
            "psnr_4_blocks_bent": mean(db4, lambda b: b >= BENT), "bent_samples": int(sum(b >= BENT for b in bend_of)),
            "picture": float(np.mean(lap)), "epe_both": per("both"), "epe_bent": per("bent"), "epe_even": per("even"),
            "bent_share": tot["n_bent"] / max(tot["n_both"], 1.0), "epe_one_sided": per("one"),
            "mask_wrong": tot["wrong"] / max(tot["n_one"], 1.0),
            **({"acc_error": tot["acc"] / tot["n_acc"], "acc_size": tot["acc0"] / tot["n_acc"]} if tot["n_acc"] else {})}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", required=True, nargs="+", help="one set, or several read as one")
    ap.add_argument("--val", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--init"); ap.add_argument("--steps", type=int, default=3000); ap.add_argument("--batch", type=int, default=8)
    ap.add_argument("--lr", type=float, default=3e-5); ap.add_argument("--warm", type=int, default=100)
    ap.add_argument("--motion", type=float, default=0.01, help="weight of the motion loss (per px)")
    ap.add_argument("--mask", type=float, default=0.5, help="weight of the mask loss")
    ap.add_argument("--clip", type=float, default=5.0); ap.add_argument("--every", type=int, default=500)
    ap.add_argument("--val-count", type=int, default=256); ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--frames", type=int, choices=(2, 4), default=2, help="4: also the frame before the pair and the one after")
    ap.add_argument("--boost", type=float, default=10.0, help="how many times faster the weights of the added inputs move (they start at zero)")
    ap.add_argument("--curved", action="store_true", help="the curved form: four frames in, and the path's bend from two accelerations a pixel")
    ap.add_argument("--accel", type=float, default=0.02, help="weight of the acceleration loss (per px a frame^2)")
    ap.add_argument("--grainy-picture", action="store_true", help="ask for the picture of samples with grain in their frames too")
    ap.add_argument("--free-mask", action="store_true", help="let the picture loss move the mask (it then learns to mix the two frames)")
    ap.add_argument("--keep", type=float, default=0.5, help="weight of the loss that holds the mask to the released network's where both frames show the point (0: off)")
    args = ap.parse_args()

    dev = host.device()                              # the GPU lock and the memory cap (see host.device)
    torch.manual_seed(args.seed)
    os.makedirs(args.out, exist_ok=True)
    net = load_ifnet(args.init)
    if args.curved and not is_curved(net):
        curve(net)
    elif args.frames == 4 and not is_wide(net):
        widen(net)
    net = net.to(dev).train()
    wide, curved, grown = is_wide(net), is_curved(net), added(net)
    size = lambda: {"added_weights": float(np.mean([float(p.detach()[ix].abs().mean()) for p, ix in grown]))} if grown else {}   # noqa: E731
    train, val = Feed(data.Set.open(args.data), dev, args.seed), Feed(data.Set(args.val), dev)
    if curved and not train.ds.has_far:
        raise SystemExit("the curved form needs the outer frames' truth: run `truth dataset %s --far` first" % args.data)
    released = load_ifnet().to(dev)                          # measures the leads and keeps the mask; never trained
    for p in released.parameters():
        p.requires_grad_(False)
    probe = released if curved else None
    nval = min(args.val_count, len(val.ds))
    pyr = Pyramid(dev)
    opt = torch.optim.AdamW(net.parameters(), lr=args.lr, weight_decay=1e-4)
    rate = lambda s: args.lr * (min(1.0, (s + 1) / max(args.warm, 1)) * (0.55 + 0.45 * math.cos(math.pi * s / args.steps)))  # noqa: E731
    log = open(os.path.join(args.out, "log.jsonl"), "a")

    def note(rec):
        log.write(json.dumps(rec) + "\n"); log.flush()
        print("  ".join("%s %s" % (k, ("%.4g" % v) if isinstance(v, float) else v) for k, v in rec.items()), flush=True)

    note({"what": "start", "args": vars(args), "train": len(train.ds), "val": nval})
    note({"what": "val", "step": 0, **measure(net, val, nval, args.batch, probe)})
    run, t0 = {}, time.time()
    for step in range(args.steps):
        for g in opt.param_groups:
            g["lr"] = rate(step)
        img, flow, m, w, clean = train.next(args.batch)
        outer = None
        if wide:                                     # one time in ten an outer frame is not there
            gone = torch.from_numpy(train.rs.uniform(size=(2, args.batch)) < 0.1).to(dev)
            outer = tuple(torch.where(g.view(-1, 1, 1, 1), torch.zeros_like(x), x) for g, x in zip(gone, (img[:, 0], img[:, 3])))
        accs, lead = ([] if curved else None), None
        if curved:
            lead = leads(probe, img[:, 0], img[:, 1], img[:, 2], img[:, 3])[:2] + ((~gone).t(),)
        stages = ladder(net, img[:, 1], img[:, 2], w, outer, accs=accs, lead=lead)
        ref = None
        if args.keep > 0.0:
            with torch.no_grad():
                ref = ladder(released, img[:, 1], img[:, 2], w)
        picture, motion, mask, accel, held = losses(stages, img[:, 4], flow, m, pyr, accs=accs, keep=None if args.grainy_picture else clean.float(),
                                                    hold=not args.free_mask, ref=ref)
        loss = picture + args.motion * motion + args.mask * mask + args.accel * accel + args.keep * held
        opt.zero_grad(set_to_none=True)
        loss.backward()
        norm = float(torch.nn.utils.clip_grad_norm_(net.parameters(), args.clip))
        if not math.isfinite(float(loss.detach())) or not math.isfinite(norm):
            note({"what": "skipped", "step": step + 1})
            continue
        before = [p.detach()[ix].clone() for p, ix in grown]
        opt.step()
        with torch.no_grad():                        # the added weights start from nothing: let them move faster
            for (p, ix), was in zip(grown, before):
                p[ix] = was + args.boost * (p[ix] - was)
        for k, v in (("loss", loss), ("picture", picture), ("motion", motion), ("mask", mask), ("keep", held)) + ((("accel", accel),) if curved else ()):
            run.setdefault(k, []).append(float(v.detach()))
        run.setdefault("grad", []).append(norm)
        if (step + 1) % 50 == 0:
            note({"what": "train", "step": step + 1, **{k: float(np.mean(v)) for k, v in run.items()},
                  "lr": rate(step), "minutes": (time.time() - t0) / 60.0})
            run = {}
        if (step + 1) % args.every == 0 or step + 1 == args.steps:
            state = {k: v.detach().cpu() for k, v in net.state_dict().items()}
            torch.save(state, os.path.join(args.out, "step-%05d.pt" % (step + 1)))
            torch.save(state, os.path.join(args.out, "last.pt"))
            note({"what": "val", "step": step + 1, **measure(net, val, nval, args.batch, probe), **size()})


if __name__ == "__main__":
    main()
