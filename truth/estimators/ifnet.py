"""RIFE 4.25's network (Practical-RIFE, IFNet_HDv3), loaded from the copy under the scratch folder, with its forward
pass written out so that every stage can be read, and a wider form that also sees the frames outside the pair.

The wide form: block 0 is given frames A and B (the one before the pair and the one after) and their features;
blocks 1 to 4 are given A and B pulled to the in-between along the motion found so far, carried on in a straight
line. Every added input weight starts at zero, so a widened network gives exactly the answers of the one it came
from until it is trained.

The curved form is the wide one with the path's bend made explicit. Every block also gives two accelerations a
pixel: A0, the second difference of the point's places in frames A, 0 and 1, and A1, of its places in frames 0, 1
and B. With the two motions they are the point's place in all four frames, so A and B are pulled to the in-between
exactly (not along a straight line), and the two motions are moved by the bend those accelerations imply:

    bend = w (1 - w) / 2 * (A0 (2 - w) / 3 + A1 (1 + w) / 3)

which is how far a point on a cubic path is, at time w, from the straight line between its places in frames 0 and
1. With A0 = A1 it is the parabola of Quadratic Video Interpolation (Xu et al. 2019, arXiv 1911.00627); with the two
kept apart it is also right under jerk, where that paper's two one-sided parabolas disagree. The law is applied, not
learned: the network only has to find the accelerations, which exact truth can teach it directly. Its added weights
start at zero too.

The accelerations need not start from nothing. Given the `leads` (the motion from frame 0 to A on frame 0's pixels
and from frame 1 to B on frame 1's, as any two-frame method measures them: here the half-way fields of the pairs
A-0 and 1-B, read on the frames' own pixels), every stage's accelerations are those the leads imply along the
motions found so far (`seed`), plus what the network adds. So before training a curved network with leads gives the
plain network's answer moved by the measured bend, and training teaches it the correction. A player that doubles
the frame rate has the neighbouring pairs' half-way fields already, so the leads cost it warps, no further run of
the network, and one frame of look-ahead.

A measured acceleration is only as good as the places it is made from, and across a cut, or where the point is
hidden in one of the frames, it is nonsense of any size. So the two are trusted, together, only as far as the
pictures bear them out (`trust`): each outer frame pulled back along its lead must look like the frame it leads
from, and the pair's two frames pulled to the in-between must look like each other. Where they do not, or an outer
frame is missing, there is no acceleration, which is the plain network's straight line; and where most of a frame
does not, none of it is believed. The pictures cannot catch everything: on a repeating pattern a motion that has
slipped a period looks right. So the two accelerations must also bear each other out (`agreement`).
"""
import os
import sys

import torch
import torch.nn as nn
import torch.nn.functional as F

DL = os.path.expanduser("~/np-scratch-int/n-frame/learned-ceiling/dl")
SCALES = [16, 8, 4, 2, 1]
TRUST = 0.05                                         # two views of a point this far apart (of full scale) keep a third of the trust
BATCH_PIXELS = 1 << 20          # above this (a frame bigger than about 1 megapixel) the two outer pairs run one
                                # after the other: the same scores, and 1080p with six nets holds 4.1 GB instead of 6.1
WILD = 16.0                                          # no measured acceleration is believed beyond this, px a frame^2
AGREE = 1.0                                          # accelerations under this are not asked to agree, px a frame^2
FIRST = "block0.conv0.0.0.weight"                    # its second dimension tells a wide network from a plain one
LAST = "block0.lastconv.0.weight"                    # its second dimension tells a curved network from the others


def _blocks(net):
    return (net.block0, net.block1, net.block2, net.block3, net.block4)


def _grow(conv, at, extra):
    """The convolution with `extra` more inputs before input `at`, at zero weight."""
    new = nn.Conv2d(conv.in_channels + extra, conv.out_channels, conv.kernel_size, conv.stride, conv.padding)
    with torch.no_grad():
        new.weight.zero_()
        new.weight[:, :at] = conv.weight[:, :at]
        new.weight[:, at + extra:] = conv.weight[:, at:]
        new.bias.copy_(conv.bias)
    return new.to(conv.weight.device)


def widen(net):
    """Add the inputs for the outer frames, at zero weight."""
    for i, b in enumerate(_blocks(net)):
        b.conv0[0][0] = _grow(b.conv0[0][0], 15, 14) if i == 0 else _grow(b.conv0[0][0], 24, 6)
    return net


def curve(net):
    """Make a network carry the path's bend: every block also gives the change in two accelerations (four numbers a
    pixel, after its 13 outputs), and blocks 1 to 4 are told the accelerations so far (four inputs, after the
    motion). All at zero weight. The network is widened first if it is not wide."""
    if not is_wide(net):
        widen(net)
    for i, b in enumerate(_blocks(net)):
        old = b.lastconv[0]
        new = nn.ConvTranspose2d(old.in_channels, old.out_channels + 16, old.kernel_size, old.stride, old.padding)
        with torch.no_grad():
            new.weight.zero_()
            new.bias.zero_()
            new.weight[:, :old.out_channels] = old.weight
            new.bias[:old.out_channels] = old.bias
        b.lastconv[0] = new.to(old.weight.device)
        if i:
            b.conv0[0][0] = _grow(b.conv0[0][0], 34, 4)
    return net


def is_wide(net):
    return net.block0.conv0[0][0].in_channels == 29


def is_curved(net):
    return net.block0.lastconv[0].out_channels == 68


def added(net):
    """The weights the wider forms added: [(a parameter, the index of its new part)]."""
    out, wide, curved = [], is_wide(net), is_curved(net)
    for i, b in enumerate(_blocks(net)):
        if wide:
            out.append((b.conv0[0][0].weight, (slice(None), slice(15, 29) if i == 0 else slice(24, 30))))
        if curved:
            out.append((b.lastconv[0].weight, (slice(None), slice(52, 68))))
            out.append((b.lastconv[0].bias, (slice(52, 68),)))
            if i:
                out.append((b.conv0[0][0].weight, (slice(None), slice(34, 38))))
    return out


def bend(acc, ts):
    """How far a point is, at the in-between's time, from the straight line between its places in the two frames:
    (B, 2, H, W) from the accelerations (B, 4, H, W: A0 then A1) and the time (B, 1, H, W). Exact for a cubic path."""
    return ts * (1.0 - ts) / 2.0 * (acc[:, :2] * (2.0 - ts) / 3.0 + acc[:, 2:4] * (1.0 + ts) / 3.0)


def load_ifnet(weights=None):
    """The network with the released weights, or with a state dict from `weights` (plain or wide)."""
    for p in (os.path.join(DL, "rife-repo"), os.path.join(DL, "rife")):
        if p not in sys.path:
            sys.path.insert(0, p)
    from train_log.IFNet_HDv3 import IFNet
    net = IFNet()
    if weights:
        state = torch.load(weights, map_location="cpu", weights_only=True)
        if state[FIRST].shape[1] == 29:
            widen(net)
        if state[LAST].shape[1] == 68:
            curve(net)
        net.load_state_dict(state)
    else:
        state = torch.load(os.path.join(DL, "rife/train_log/flownet.pkl"), map_location="cpu", weights_only=True)
        state = {k.replace("module.", ""): v for k, v in state.items() if "module." in k}
        missing, unexpected = net.load_state_dict(state, strict=False)
        assert not missing and all(k.startswith(("teacher.", "caltime.")) for k in unexpected), (missing, unexpected)
    return net.eval()


def warp(img, flow):
    """out(p) = img(p + flow(p)), bilinear, edge-clamped: RIFE's own warp, without its global cache."""
    B, _, H, W = flow.shape
    gx = torch.linspace(-1.0, 1.0, W, device=flow.device).view(1, 1, 1, W).expand(B, 1, H, W)
    gy = torch.linspace(-1.0, 1.0, H, device=flow.device).view(1, 1, H, 1).expand(B, 1, H, W)
    g = torch.cat((gx + flow[:, 0:1] / ((W - 1.0) / 2.0), gy + flow[:, 1:2] / ((H - 1.0) / 2.0)), 1)
    return F.grid_sample(img, g.permute(0, 2, 3, 1), mode="bilinear", padding_mode="border", align_corners=True)


def halfway(net, a, b, blocks=5):
    """A network's two motions for the in-between half way from frame a to frame b (B, 4, H, W), as a two-frame
    network (nothing outside the pair is shown to it)."""
    return ladder(net, a, b, 0.5)[blocks - 1][0]


def _unwind(g, to, other, rounds=3):
    """Fields given on an in-between's pixels, read on a frame's own: g (B, 4, H, W) holds, for the in-between pixel
    q, the point's place in that frame (channels `to`) and in the other frame (channels `other`), each less q. For
    each pixel P of the frame, the q with q + g_to(q) = P is found by a few rounds of q = P - g_to(q); the answer is
    the point's place in the other frame, less P."""
    gt, go = g[:, to], g[:, other]
    u = -gt
    for _ in range(rounds):
        u = -warp(gt, u)
    return warp(go - gt, u)


def from_first(g, rounds=3):
    """The motion from a pair's first frame to its second, on the first frame's pixels, from its half-way fields."""
    return _unwind(g, slice(0, 2), slice(2, 4), rounds)


def from_second(g, rounds=3):
    """The motion from a pair's second frame to its first, on the second frame's pixels, from its half-way fields."""
    return _unwind(g, slice(2, 4), slice(0, 2), rounds)


def trust(x, y, scale=TRUST):
    """How far two pictures of the same points bear each other out, 0 to 1 a pixel (B, 1, H, W): from the mean over
    colours of their absolute difference, each smoothed over 5 x 5 first (grain averages away, a different picture
    does not). And a frame that mostly fails is not believed where it happens to pass (a cut to a shot of the same
    tone, a flash, a fade): the whole map is scaled by its own mean, from nothing at 0.5 to all of it at 0.8."""
    d = F.avg_pool2d(F.pad(x - y, (2, 2, 2, 2), mode="replicate"), 5, 1).abs().mean(1, keepdim=True)
    t = torch.exp(-(d / scale) ** 2)
    return t * ((t.mean(dim=(1, 2, 3), keepdim=True) - 0.5) / 0.3).clamp(0.0, 1.0)


def leads(net, a, img0, img1, b, blocks=5):
    """(the motion from frame 0 to the frame before it, a, on frame 0's pixels, and how far it is to be trusted, (B,
    3, H, W); the same from frame 1 to the frame after it, b, on frame 1's pixels; which of the two are there, (B,
    2) bool), as the two-frame network `net` measures them. a or b may be None. Nothing is learned through them."""
    n = img0.shape[0]
    with torch.no_grad():
        if a is not None and b is not None and img0[0, 0].numel() <= BATCH_PIXELS:   # both pairs in one run
            g = halfway(net, torch.cat((a, img1)), torch.cat((img0, b)), blocks)
            ga, gb = g[:n], g[n:]
        else:
            ga = halfway(net, a, img0, blocks) if a is not None else None
            gb = halfway(net, img1, b, blocks) if b is not None else None
    return leads_from(ga, gb, a, img0, img1, b)


def leads_from(ga, gb, a, img0, img1, b):
    """`leads` from half-way fields already made: ga for the pair (a, img0), gb for (img1, b), either None where that
    frame is missing. This is how a player that has each pair's fields once uses them."""
    keep = torch.ones(img0.shape[0], 2, dtype=torch.bool, device=img0.device)
    ma = mb = torch.zeros_like(img0)
    with torch.no_grad():
        if a is not None:
            ma = from_second(ga)
            ma = torch.cat((ma, trust(warp(a, ma), img0)), 1)
        if b is not None:
            mb = from_first(gb)
            mb = torch.cat((mb, trust(warp(b, mb), img1)), 1)
    keep[:, 0], keep[:, 1] = a is not None, b is not None
    return ma, mb, keep


def _tame(x, top):
    return x * (top / torch.linalg.vector_norm(x, dim=1, keepdim=True).clamp_min(1e-6)).clamp(max=1.0)


def measured(lead, flow):
    """What the leads say at the in-between's pixels, given its two motions: the mean of the point's two
    accelerations (A0: its place in A less twice its place in frame 0 plus its place in frame 1; A1: the same one
    frame on) and their difference, the jerk, each (B, 2, H, W); and how far the two leads are trusted together
    (B, 1, H, W), nothing where one is missing. A0 = mean - jerk / 2, A1 = mean + jerk / 2. The mean is (lead to A +
    lead to B) / 2: the pair's own motion is not in it."""
    ma, mb, keep = lead
    d = flow[:, 2:4] - flow[:, :2]
    la, lb = warp(ma, flow[:, :2]), warp(mb, flow[:, 2:4])
    return (la[:, :2] + lb[:, :2]) / 2.0, lb[:, :2] - la[:, :2] - 2.0 * d, la[:, 2:3] * lb[:, 2:3] * (keep[:, 0] & keep[:, 1]).view(-1, 1, 1, 1)


def agreement(mean, jerk):
    """How far two accelerations bear each other out, 0 to 1: all where they are the same, nothing where one stands
    alone or they are opposite, 1 - (|A1 - A0| / (|A0| + |A1| + AGREE))^2. One alone is what a motion that has
    slipped a period of a repeating pattern in one of the outer pairs looks like, and what a sudden start or stop
    looks like, where no smooth law holds either."""
    size = lambda x: torch.linalg.vector_norm(x, dim=1, keepdim=True)   # noqa: E731
    return 1.0 - (size(jerk) / (size(mean - jerk / 2.0) + size(mean + jerk / 2.0) + AGREE)) ** 2


def seed(lead, flow, img0=None, img1=None):
    """The two accelerations (B, 4, H, W: A0 then A1) to start from at the in-between's pixels: those the leads
    imply (`measured`), as far as they are believed.

    Where the motion changes sharply the two are large and opposite and the bend is the little that is left of
    their sum, so whatever is done to one must be done to the other. Both carry one weight: the two leads' trust
    (and, with the pair's frames given, the trust of the two motions), times the two accelerations' agreement with
    each other. Where a lead is missing or not trusted there is no acceleration at all, which is the plain network's
    straight line."""
    mean, jerk, sure = measured(lead, flow)
    if img0 is not None:
        sure = sure * trust(warp(img0, flow[:, :2]), warp(img1, flow[:, 2:4]))
    mean, jerk = _tame(mean, WILD), _tame(jerk, 2.0 * WILD)
    sure = sure * agreement(mean, jerk)
    return torch.cat(((mean - jerk / 2.0) * sure, (mean + jerk / 2.0) * sure), 1)


def ladder(net, img0, img1, w, outer=None, scales=SCALES, accs=None, lead=None):
    """The forward pass with every stage kept, coarse to fine: [(flow (B, 4, H, W): from the in-between to frame 0
    (dx, dy) and to frame 1 (dx, dy), mask logit (B, 1, H, W): the share taken from frame 0 before the sigmoid,
    frame 0 pulled to the in-between, frame 1 pulled to it)]. w is the in-between's position between the two frames,
    a number or (B,). A wide network also takes outer = (A, B); a missing one is black (and None means both are).
    A curved network's accelerations at every stage (B, 4, H, W: A0 then A1) are appended to `accs` if it is a
    list; with lead (see `leads`) they start from the measured ones at every stage."""
    B, _, H, W = img0.shape
    w = torch.as_tensor(w, dtype=img0.dtype, device=img0.device).expand(B) if not torch.is_tensor(w) or w.dim() == 0 else w
    ts = w.view(B, 1, 1, 1).expand(B, 1, H, W)
    f0, f1 = net.encode(img0), net.encode(img1)
    wide, curved = is_wide(net), is_curved(net)
    if wide:
        a, b = outer if outer is not None else (None, None)
        a = torch.zeros_like(img0) if a is None else a
        b = torch.zeros_like(img0) if b is None else b
    flow = mask = feat = acc = fix = None
    w0, w1, out = img0, img1, []
    for i, blk in enumerate(_blocks(net)):
        if flow is None:
            x = (img0, img1, f0, f1, ts) + ((a, b, net.encode(a), net.encode(b)) if wide else ())
            flow, mask, feat = blk(torch.cat(x, 1), None, scale=scales[i])
            if curved:
                feat, acc = feat[:, :8], feat[:, 8:] * scales[i]
                if lead is not None:                 # what the network adds to the measured accelerations
                    fix, acc = acc, acc + seed(lead, flow.detach(), img0, img1)
                flow = flow + bend(acc, ts).repeat(1, 2, 1, 1)
        else:
            x = (w0, w1, warp(f0, flow[:, :2]), warp(f1, flow[:, 2:4]), ts, mask, feat)
            if wide:                                 # the outer frames, along the same path carried on
                v = flow[:, 2:4] - flow[:, :2]
                pa, pb = flow[:, :2] - v, flow[:, 2:4] + v
                if curved:
                    pa, pb = pa + acc[:, :2], pb + acc[:, 2:4]
                x = x + (warp(a, pa), warp(b, pb))
            fd, mask, feat = blk(torch.cat(x, 1), torch.cat((flow, acc), 1) if curved else flow, scale=scales[i])
            flow = flow + fd
            if curved:
                feat, da = feat[:, :8], feat[:, 8:] * scales[i]
                if lead is None:
                    new = acc + da
                else:                                # measured again along the better motions
                    fix = fix + da
                    new = fix + seed(lead, flow.detach(), img0, img1)
                flow = flow + bend(new - acc, ts).repeat(1, 2, 1, 1)
                acc = new
        w0, w1 = warp(img0, flow[:, :2]), warp(img1, flow[:, 2:4])
        out.append((flow, mask, w0, w1))
        if accs is not None and curved:
            accs.append(acc)
    return out


def merge(stage):
    """The in-between of a stage: the two pulled frames mixed by its mask."""
    flow, logit, w0, w1 = stage
    m = torch.sigmoid(logit)
    return w0 * m + w1 * (1.0 - m)
