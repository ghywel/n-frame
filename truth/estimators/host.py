"""Running a two-frame PyTorch interpolator over the suite.

The network is given as a function fn(img0, img1, w, outer) on (1, 3, H, W) tensors in 0-1 (sRGB-encoded, as the
frames are stored), w the in-between's position between the two frames (0.5 is half way), outer the frame before
the pair and the frame after it (None where the clip has none), for networks that look further. It returns the
in-between frame and, if it has them, its two motion fields from the in-between to each source frame (1, 4, H, W:
dx, dy to the first, dx, dy to the second, in pixels) and its mixing mask (1, 1, H, W: the share taken from the
first frame).

Answers go to <out>/<family>/<name>.npz: `mid` (k, H, W, 3) uint8 with `mid_t`, and for the canonical in-between
(t = 2.5) `tflow` (4, H, W) float16 and `tmask` (H, W) uint8. With flow_fn(a, b), the motion from frame a to frame b
on a's pixels (1, 2, H, W), the frame-to-frame motions 2 -> 3, 2 -> 1 and 2 -> 4 are written too (`flow`,
`flow_2_1`, `flow_2_4`).
"""
import fcntl
import os
import sys

import numpy as np
import torch
import torch.nn.functional as F

from .. import suite

LOCK = os.path.expanduser("~/np-scratch-int/n-frame/truth/gpu.lock")
FRACTION = float(os.environ.get("NFRAME_MPS_FRACTION", "0.6"))
_held = None


def device():
    """The GPU (Metal, through PyTorch) where there is one.

    The first call takes the GPU lock for the rest of the process's life: another process that calls this waits until
    the first one ends. It also caps this process's GPU memory at FRACTION (env NFRAME_MPS_FRACTION, default 0.6) of
    Metal's recommended working set (11.8 GB on this 16 GB machine), so that a job that needs more fails with an
    out-of-memory error instead of taking the machine down. Why: on 2026-12-10 two of these jobs ran at once, each
    drawing 1080p in-betweens with the four-frame bend (about 5 GB of GPU memory a call); GPU memory is wired (it
    cannot be compressed or swapped), wired memory reached 14.7 of 16 GB, and the kernel's watchdog panicked."""
    global _held
    if not torch.backends.mps.is_available():
        return torch.device("cpu")
    if _held is None:
        os.makedirs(os.path.dirname(LOCK), exist_ok=True)
        fh = open(LOCK, "a+")
        try:
            fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("waiting for the GPU: another job holds %s" % LOCK, file=sys.stderr, flush=True)
            fcntl.flock(fh, fcntl.LOCK_EX)
        fh.seek(0); fh.truncate(); fh.write("%d %s\n" % (os.getpid(), " ".join(sys.argv)[:300])); fh.flush()
        torch.mps.set_per_process_memory_fraction(FRACTION)
        _held = fh
    return torch.device("mps")


def answers_dir(name):
    return os.path.join(suite.cache_dir(), "answers", name)


def run(fn, cases, out, dev=None, multiple=64, fill="edge", log=print, flow_fn=None):
    """multiple: rows and columns are padded (below and to the right) up to a multiple of this; fill "edge" repeats
    the last row and column, "zero" pads with black as the published RIFE scripts do."""
    dev = dev or device()
    for n, case in enumerate(cases):
        clip = suite.load(case)
        H, W = clip.src.shape[1:3]
        ph, pw = (-H) % multiple, (-W) % multiple
        src = {}
        for t, f in zip(case.src, clip.src):
            x = torch.from_numpy(f).to(dev).permute(2, 0, 1)[None].float() / 255.0
            if ph or pw:
                x = F.pad(x, (0, pw, 0, ph), mode="replicate") if fill == "edge" else F.pad(x, (0, pw, 0, ph))
            src[t] = x
        mids, extra = [], {}
        for tau in case.mid:
            t0, t1 = suite.pair_of(tau)
            with torch.no_grad():
                frame, tflow, tmask = fn(src[t0], src[t1], (tau - t0) / (t1 - t0), (src.get(t0 - 1.0), src.get(t1 + 1.0)))
            mids.append((frame[0, :, :H, :W].clamp(0, 1) * 255.0 + 0.5).permute(1, 2, 0).to(torch.uint8).cpu().numpy())
            if abs(tau - 2.5) < 1e-9 and tflow is not None:
                extra["tflow"] = tflow[0, :, :H, :W].float().cpu().numpy().astype(np.float16)
                if tmask is not None:
                    extra["tmask"] = (tmask[0, 0, :H, :W].clamp(0, 1) * 255.0 + 0.5).to(torch.uint8).cpu().numpy()
        if flow_fn is not None:
            with torch.no_grad():
                for key, t in (("flow", 3.0), ("flow_2_1", 1.0), ("flow_2_4", 4.0)):
                    if t in src:
                        extra[key] = flow_fn(src[2.0], src[t])[0, :, :H, :W].float().cpu().numpy().astype(np.float32)
        p = os.path.join(out, case.family, case.name + ".npz")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        np.savez_compressed(p + ".tmp.npz", mid=np.stack(mids), mid_t=np.array(case.mid), **extra)
        os.replace(p + ".tmp.npz", p)
        if log and (n + 1) % 40 == 0:
            log("  %d of %d" % (n + 1, len(cases)))
    return out
