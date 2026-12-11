"""The measured bend as Cadence can afford it: on the half-size fields its Neural Engine core already makes.

Cadence runs RIFE 4.25 without its last block (`blocks=4`): the core gives, for each in-between it is asked for, the
two motions and the mask logit at half size, and one Metal pass upsamples them and blends (`blend_up`). The bend as
first written (`ifnet.leads`, `rife.as_fn(curve="cubic")`) asks the network for a fresh half-way run of each
neighbouring pair, which at 24 -> 60 would be one more core run per source frame (about 13 ms of a 16.7 ms
budget). Here nothing more is asked of the network:

- The lead into a frame from the pair before it comes from that pair's field at the phase nearest the frame (its
  last in-between, tb: 0.6 or 0.8 at 24 -> 60, 0.5 at 2x); the lead out of the next frame from the next pair's field
  at its first in-between (tf: 0.2 or 0.4, or 0.5). `ifnet._unwind` reads a field at any phase onto a frame's pixels.
  The next pair's first field is needed one in-between early; Cadence then keeps it for that in-between.
- Everything is at half size, in half-size pixels: the bend moves the half-size motions and logit, and Cadence's own
  blend then draws the picture as before. The limits halve with the unit (WILD / 2, AGREE / 2); trust is taken over
  3 x 3 half-size pixels (5 x 5 full ones before), and its whole-frame mean over the picture only.
- Pictures are read where Cadence reads them: the full-size frame, bilinear, clamped to the picture, at the half-size
  pixel's centre (2x + 0.5, 2y + 0.5) moved by twice the half-size motion.

`metal/halfbend.metal` is this, pass for pass; `metal/check_halfbend.py` compares the two.
"""
import torch
import torch.nn.functional as F

from .ifnet import AGREE, TRUST, WILD, _tame, bend, from_first, from_second, ladder, warp

BOX = 3


def fields(net, img0, img1, t, blocks=4):
    """The half-size fields of the pair at phase t, as Cadence's core gives them: (motions (B, 4, h, w) in half-size
    pixels, mask logit (B, 1, h, w)). Made here as the 2 x 2 mean of the network's full-size answer after `blocks`
    blocks (Cadence's core computes them at half size directly; the two agree to Core ML's own float16 error)."""
    flow, logit = ladder(net, img0, img1, t)[blocks - 1][:2]
    return F.avg_pool2d(flow, 2) / 2.0, F.avg_pool2d(logit, 2)


def sample(img, flow, H, W):
    """img (B, C, >=H, >=W) full size, read at each half-size pixel's centre moved by flow (B, 2, h, w, half-size
    pixels): bilinear, clamped to the picture's H x W."""
    B, _, h, w = flow.shape
    pic = img[:, :, :H, :W]
    x = (torch.arange(w, device=flow.device, dtype=flow.dtype).view(1, 1, w) + flow[:, 0]) * 2.0 + 0.5
    y = (torch.arange(h, device=flow.device, dtype=flow.dtype).view(1, h, 1) + flow[:, 1]) * 2.0 + 0.5
    g = torch.stack((x / max(W - 1, 1) * 2.0 - 1.0, y / max(H - 1, 1) * 2.0 - 1.0), -1)
    return F.grid_sample(pic, g, mode="bilinear", padding_mode="border", align_corners=True)


def trust(x, y, H, W):
    """ifnet.trust at half size: the colours' mean absolute difference over 3 x 3, exp(-(d / TRUST)^2), scaled by
    the map's mean over the picture (rows < H / 2, columns < W / 2), from nothing at 0.5 to all at 0.8."""
    d = F.avg_pool2d(F.pad(x - y, (1, 1, 1, 1), mode="replicate"), BOX, 1).abs().mean(1, keepdim=True)
    t = torch.exp(-(d / TRUST) ** 2)
    m = t[:, :, :(H + 1) // 2, :(W + 1) // 2].mean(dim=(1, 2, 3), keepdim=True)
    return t * ((m - 0.5) / 0.3).clamp(0.0, 1.0)


def lead_into(field, prev, cur, H, W):
    """From the pair (prev, cur)'s half-size field at any phase: the motion from cur to prev on cur's half-size
    pixels, and its trust (B, 3, h, w)."""
    m = from_second(field)
    zero = torch.zeros_like(m)
    return torch.cat((m, trust(sample(prev, m, H, W), sample(cur, zero, H, W), H, W)), 1)


def lead_out(field, cur, nxt, H, W):
    """From the pair (cur, nxt)'s half-size field at any phase: the motion from cur to nxt on cur's half-size
    pixels, and its trust (B, 3, h, w)."""
    m = from_first(field)
    zero = torch.zeros_like(m)
    return torch.cat((m, trust(sample(nxt, m, H, W), sample(cur, zero, H, W), H, W)), 1)


def agreement(mean, jerk):
    size = lambda x: torch.linalg.vector_norm(x, dim=1, keepdim=True)   # noqa: E731
    return 1.0 - (size(jerk) / (size(mean - jerk / 2.0) + size(mean + jerk / 2.0) + AGREE / 2.0)) ** 2


def bent(flow, logit, la_lead, lb_lead, img0, img1, t, H, W, parts=None):
    """The pair's half-size motions and logit at phase t moved by the bend its two leads imply (both (B, 3, h, w)
    from lead_into / lead_out): (motions, logit), still at half size. `parts`, a dict, gets the stages for checks."""
    la, lb = warp(la_lead, flow[:, :2]), warp(lb_lead, flow[:, 2:4])
    d = flow[:, 2:4] - flow[:, :2]
    mean, jerk = (la[:, :2] + lb[:, :2]) / 2.0, lb[:, :2] - la[:, :2] - 2.0 * d
    sure = la[:, 2:3] * lb[:, 2:3] * trust(sample(img0, flow[:, :2], H, W), sample(img1, flow[:, 2:4], H, W), H, W)
    mean, jerk = _tame(mean, WILD / 2.0), _tame(jerk, WILD)
    sure = sure * agreement(mean, jerk)
    acc = torch.cat(((mean - jerk / 2.0) * sure, (mean + jerk / 2.0) * sure), 1)
    by = bend(acc, torch.full_like(flow[:, :1], float(t)))
    if parts is not None:
        parts.update(la=la, lb=lb, sure=sure, acc=acc, by=by)
    return warp(flow, by) + by.repeat(1, 2, 1, 1), warp(logit, by)


def blend_up(flow, logit, img0, img1, H, W):
    """Cadence's blend: the half-size fields upsampled (bilinear, align_corners false, motions doubled), both frames
    warped (bilinear, clamped to the picture) and mixed by the sigmoid mask. (B, 3, H, W)."""
    up = F.interpolate(torch.cat((flow * 2.0, logit), 1), scale_factor=2, mode="bilinear", align_corners=False)[:, :, :H, :W]
    m = torch.sigmoid(up[:, 4:5])
    return warp(img0[:, :, :H, :W], up[:, :2]) * m + warp(img1[:, :, :H, :W], up[:, 2:4]) * (1.0 - m)


def as_fn(net, tb=None, tf=None, blocks=4):
    """An interpolator for host.run / footage.py: Cadence's form (half-size fields, its blend), straight when tb is
    None, else bent with the leads taken at phases tb (pair before) and tf (pair after). Frames come padded; the
    padded size is taken as the picture."""
    def fn(img0, img1, w, outer=None):
        H, W = img0.shape[2:]
        flow, logit = fields(net, img0, img1, w, blocks)
        a, b = outer if outer is not None else (None, None)
        if tb is not None and a is not None and b is not None:
            la = lead_into(fields(net, a, img0, tb, blocks)[0], a, img0, H, W)
            lb = lead_out(fields(net, img1, b, tf, blocks)[0], img1, b, H, W)
            flow, logit = bent(flow, logit, la, lb, img0, img1, w, H, W)
        out = blend_up(flow, logit, img0, img1, H, W)
        return F.pad(out, (0, img0.shape[3] - W, 0, img0.shape[2] - H)), None, None
    return fn
