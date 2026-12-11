"""Scoring: how near an in-between frame, or a motion field, is to the truth, and where it goes wrong.

Two things are judged.

An in-between frame is compared with the frame the scene really shows at that time. The result is a PSNR over the
whole frame and over the parts of it that fail for different reasons: places seen in both source frames, places seen
in only one (just uncovered, or about to be covered), places seen in neither, the bands along motion boundaries, and
the interior. Interpolation fails locally, so the worst 16 x 16 tile is reported too. Where a case names other scenes
as equally good answers, `best` is the score against the nearest of them.

A motion field from the frame at t0 to the frame at t1 is compared with the exact one: mean end-point error over the
same kinds of region, and the share of pixels more than 1 and 3 px out. Where a case names other defensible motions,
`best` takes at each pixel the nearest of them.

An estimator that also gives the motion from frame 2 back to frame 1 (and on to frame 4) is judged on what those
motions say together: the acceleration at each point of frame 2 (the second difference of its three places) and the
jerk (the third difference of four), each against the same difference of the exact motions. A field can be wrong
about the motion and right about how it changes, or the other way round.

An estimator is anything with a `frame(clip, tau)` and a `flow(clip, t0, t1)`, either of which may return None.
Estimators that live outside Python (a Metal shader, a Core ML model) write their answers to files and are read back
by `Files`; `truth export` writes the inputs they need.
"""
import json
import math
import os

import numpy as np

from . import suite
from .core import NP, srgb_decode, srgb_encode
from .suite import pair_of
from .viz import warp

TILE = 16
REGIONS = ("both", "only0", "only1", "neither", "edge", "interior")
PAIR = (2.0, 3.0)                                        # the pair whose motion field is scored


def db(mse):
    return float(-10.0 * math.log10(max(float(mse), 1e-10)))


def sq_err(a, b):
    """Squared error per pixel (the mean over channels) of two uint8 frames, on a 0-1 scale."""
    d = (a.astype(np.float32) - b.astype(np.float32)) * (1.0 / 255.0)
    return (d * d).mean(-1)


def frame_scores(pred, clip, tau):
    i = clip.index(tau)
    se = sq_err(pred, clip.mid[i])
    best, which = float(se.mean()), -1
    for k, alt in enumerate(clip.alts):
        m = float(sq_err(pred, alt[i]).mean())
        if m < best:
            best, which = m, k
    reg = clip.regions(tau)
    out = {"psnr": db(se.mean()), "best": db(best), "alt": which}
    for name in REGIONS:
        m = reg[name]
        out[name] = db(se[m].mean()) if int(m.sum()) >= 64 else None
    h, w = se.shape
    tiles = se[:h - h % TILE, :w - w % TILE].reshape(h // TILE, TILE, w // TILE, TILE).mean((1, 3))
    out["worst"] = db(tiles.max())
    return out


# --- motion fields ----------------------------------------------------------------------------------------------------
def _pick(scene, sel):
    if sel is None:
        return list(scene.layers)
    names = (sel,) if isinstance(sel, str) else tuple(sel)
    return [L for L in scene.layers if L.name in names]


def _solve(J, r0, r1):
    """d with J d = r, for J = du/dx given as ((a, b), (c, d)) of numbers or arrays."""
    (a, b), (c, d) = J
    det = a * d - b * c
    return (d * r0 - b * r1) / det, (a * r1 - c * r0) / det


def symmetry_error(alt, scene, sets, est, t1, x, y):
    """The error of `est` in pixels when landing on any point that looks the same counts as right; inf where the
    symmetry does not apply. `sets` is what scene._owners gives: each owning layer with its pixels and their
    material points."""
    kind, pick = alt[0], _pick(scene, alt[2])
    err = np.full(x.shape[0], np.inf)
    ex, ey = est[0].reshape(-1), est[1].reshape(-1)
    for L, idx, us in sets:
        if L not in pick or len(us) != 2 or idx.shape[0] == 0:
            continue
        x1, y1 = x[idx] + ex[idx], y[idx] + ey[idx]
        u, J, valid = L.motion.to_object(t1, x1, y1, np, jac=True)
        d0, d1 = u[0] - us[0], u[1] - us[1]
        if kind == "slide":
            k = math.hypot(*alt[1])
            nx, ny = -alt[1][1] / k, alt[1][0] / k
            c = d0 * nx + d1 * ny
            if len(alt) > 3 and alt[3]:
                c = c - alt[3] * np.round(c / alt[3])
            r0, r1 = c * nx, c * ny
        elif kind == "lattice":
            (ax, ay), (bx, by) = alt[1]
            det = ax * by - ay * bx
            c1, c2 = (d0 * by - d1 * bx) / det, (ax * d1 - ay * d0) / det
            c1, c2 = c1 - np.round(c1), c2 - np.round(c2)
            best = r0 = r1 = None
            for i in (-1, 0, 1):
                for j in (-1, 0, 1):
                    q0, q1 = (c1 + i) * ax + (c2 + j) * bx, (c1 + i) * ay + (c2 + j) * by
                    m = q0 * q0 + q1 * q1
                    if best is None:
                        best, r0, r1 = m, q0, q1
                    else:
                        nearer = m < best
                        best, r0, r1 = np.where(nearer, m, best), np.where(nearer, q0, r0), np.where(nearer, q1, r1)
        elif kind == "turn":
            step = alt[1]
            cx, cy = alt[3] if len(alt) > 3 else (0.0, 0.0)
            ax, ay, bx, by = us[0] - cx, us[1] - cy, u[0] - cx, u[1] - cy
            ra, rb = np.hypot(ax, ay), np.maximum(np.hypot(bx, by), 1e-9)
            dth = np.arctan2(by, bx) - np.arctan2(ay, ax)
            dth = dth - step * np.round(dth / step) if step else 0.0 * dth
            r0 = (rb - ra) * bx / rb - ra * dth * by / rb
            r1 = (rb - ra) * by / rb + ra * dth * bx / rb
        else:
            raise ValueError(kind)
        p0, p1 = _solve(J, r0, r1)
        e = np.hypot(p0, p1)
        if valid is not None:
            e = np.where(valid, e, np.inf)
        on = np.zeros(e.shape, dtype=bool)                   # the landing point must be on the patterned surface
        for M in pick:
            um, _, vm = (u, None, valid) if M is L else M.motion.to_object(t1, x1, y1, np, jac=False)
            inside = np.ones(e.shape, dtype=bool) if M.shape is None else M.shape.sdf(um, np) <= 0.5
            on |= inside if vm is None else inside & vm
        err[idx] = np.where(on, e, np.inf)
    return err


def alt_errors(case, est, t0, t1):
    """One error map (H, W) per alternative answer of the case, inf where that answer does not apply."""
    sc = case.scene
    W, H = sc.size
    x, y = NP.grid(W, H)
    sets = fields = None
    twins = iter(suite.alt_scenes(case))
    out = []

    def cover(sel):
        nonlocal fields
        if sel is None:
            return np.ones((H, W), dtype=bool)
        if fields is None:
            fields = sc.layer_fields(t0, t1)
        names = (sel,) if isinstance(sel, str) else tuple(sel)
        m = np.zeros((H, W), dtype=bool)
        for f in fields:
            if f["name"] in names:
                m |= f["cover"]
        return m

    for alt in case.alts:
        kind = alt[0]
        if kind in ("slide", "lattice", "turn"):
            if sets is None:
                sets = sc._owners(t0, NP)[1]
            out.append(symmetry_error(alt, sc, sets, est, t1, x, y).reshape(H, W))
        elif kind == "scene":
            f = next(twins).flow(t0, t1)
            out.append(np.where(f["valid"], np.hypot(est[0] - f["flow"][0], est[1] - f["flow"][1]), np.inf))
        elif kind == "zero":
            out.append(np.where(cover(alt[1] if len(alt) > 1 else None), np.hypot(est[0], est[1]), np.inf))
        elif kind == "flow":                                 # a constant velocity, in px a frame
            vx, vy = alt[1][0] * (t1 - t0), alt[1][1] * (t1 - t0)
            out.append(np.where(cover(alt[2]), np.hypot(est[0] - vx, est[1] - vy), np.inf))
        elif kind == "layer":
            cover(alt[1])
            e = np.full((H, W), np.inf)
            for f in fields:
                if f["name"] == alt[1]:
                    e = np.where(f["cover"], np.hypot(est[0] - f["flow"][0], est[1] - f["flow"][1]), e)
            out.append(e)
        else:
            raise ValueError("unknown alternative %r in %s" % (kind, case.id))
    return out


def flow_scores(est, case, t0=PAIR[0], t1=PAIR[1]):
    tr = case.scene.flow(t0, t1)
    truth, vis, valid, own = tr["flow"], tr["vis"], tr["valid"], tr["owner"]
    e = np.hypot(est[0] - truth[0], est[1] - truth[1])
    best = e
    for a in alt_errors(case, est, t0, t1):
        best = np.minimum(best, a)
    edge = suite.motion_edges(own, truth, 3)

    def mean(v, m):
        return float(v[m].mean()) if m.any() else None

    out = {"best": mean(best, valid), "best_out3": mean(best > 3.0, valid), "size": mean(np.hypot(truth[0], truth[1]), valid)}
    strict = {"epe": mean(e, valid), "seen": mean(e, valid & vis), "hidden": mean(e, valid & ~vis), "edge": mean(e, valid & edge),
              "interior": mean(e, valid & vis & ~edge), "out1": mean(e > 1.0, valid), "out3": mean(e > 3.0, valid)}
    if case.flow_rule == "free":
        strict = {k: None for k in strict}
    out.update(strict)
    return out


def kin_scores(est, case, t=PAIR[0]):
    """Acceleration and jerk at frame t, read from an estimator's motions out of it. `est` maps a destination time to
    a (2, H, W) motion from frame t; it must hold t - 1 and t + 1 and may hold t + 2.

    The acceleration the motions imply at a pixel is their second difference, f(t -> t+1) + f(t -> t-1), in px a
    frame squared; the jerk is the third, f(t -> t+2) - 3 f(t -> t+1) - f(t -> t-1), in px a frame cubed. (For a
    constant acceleration the first is that acceleration; it is what Quadratic Video Interpolation's motion model
    is made of.) Each is compared with the same difference of the exact motions:

        back            mean error of the motion t -> t-1 itself, px
        accel, jerk     mean error of the difference, over every point whose path is defined
        aseen, jseen    the same where the point can be seen in every frame used
        asize, jsize    how large the true quantity is, for scale

    Judged only where the motion is not in doubt: nowhere in a case whose motion is free, and not on a surface for
    which the case allows another answer."""
    back, fwd, far = est.get(t - 1.0), est.get(t + 1.0), est.get(t + 2.0)
    if case.flow_rule == "free" or back is None or fwd is None:
        return None
    tr = case.scene.flows(t, [t - 1.0, t + 1.0, t + 2.0])
    (tb, tf, t2), (vb, vf, v2), judged = tr["flow"], tr["vis"], tr["valid"]
    if case.alts:
        for a in alt_errors(case, tf, t, t + 1.0):
            judged = judged & ~np.isfinite(a)
    if int(judged.sum()) < 64:
        return None

    def mean(d, m):
        return float(np.hypot(d[0], d[1])[m].mean()) if m.any() else None

    a_true, a_est = tf + tb, fwd + back
    out = {"back": mean(back - tb, judged), "accel": mean(a_est - a_true, judged), "aseen": mean(a_est - a_true, judged & vb & vf),
           "asize": mean(a_true, judged)}
    if far is not None:
        j_true, j_est = t2 - 3.0 * tf - tb, far - 3.0 * fwd - back
        out.update(jerk=mean(j_est - j_true, judged), jseen=mean(j_est - j_true, judged & vb & vf & v2), jsize=mean(j_true, judged))
    return out


def mid_scores(tflow, tmask, case, tau=2.5):
    """A flow-and-mask interpolator's own fields, judged at the in-between: tflow (4, H, W) is its motion from the
    in-between to the earlier frame (dx, dy) and to the later one (dx, dy); tmask (H, W), 0-1, the share it takes
    from the earlier frame. Errors in px: `both` and `interior` average the two fields where the point is seen in
    both frames, `edge` the same along motion boundaries; `only0` and `only1` judge the one field that leads to the
    frame where the point can be seen. `mask0` and `mask1` are how much of the picture it takes from the wrong frame
    in those one-sided places (0 is right, 0.5 is an even mix, 1 is all wrong). `best` is `both` with every answer the
    case allows counted as right. Nothing is judged where the case says motion cannot be judged."""
    if case.flow_rule == "free":
        return None
    t0, t1 = pair_of(tau)
    reg = suite.regions(case.scene, tau, t0, t1)
    e0 = np.hypot(tflow[0] - reg["flow0"][0], tflow[1] - reg["flow0"][1])
    e1 = np.hypot(tflow[2] - reg["flow1"][0], tflow[3] - reg["flow1"][1])
    b0, b1 = e0, e1
    if case.alts:
        for a in alt_errors(case, tflow[:2], tau, t0):
            b0 = np.minimum(b0, a)
        for a in alt_errors(case, tflow[2:], tau, t1):
            b1 = np.minimum(b1, a)

    def mean(v, m):
        return float(v[m].mean()) if int(m.sum()) >= 64 else None

    out = {"both": mean(0.5 * (e0 + e1), reg["both"]), "interior": mean(0.5 * (e0 + e1), reg["interior"]),
           "edge": mean(0.5 * (e0 + e1), reg["both"] & reg["edge"]), "only0": mean(e0, reg["only0"]), "only1": mean(e1, reg["only1"]),
           "best": mean(0.5 * (b0 + b1), reg["both"])}
    if tmask is not None:
        out.update(mask0=mean(1.0 - tmask, reg["only0"]), mask1=mean(tmask, reg["only1"]))
    return out


def curve(case, tau):
    """How far the true position at tau is from the straight-line guess between the two frames, in pixels (mean and
    largest over the frame): the part of the motion that two frames cannot know and more frames can."""
    t0, t1 = pair_of(tau)
    w = (tau - t0) / (t1 - t0)
    f = case.scene.flows(tau, [t0, t1])
    d = np.hypot((1 - w) * f["flow"][0][0] + w * f["flow"][1][0], (1 - w) * f["flow"][0][1] + w * f["flow"][1][1])
    v = f["valid"]
    return (float(d[v].mean()), float(d[v].max())) if v.any() else (0.0, 0.0)


# --- estimators -------------------------------------------------------------------------------------------------------
class Estimator:
    name = "?"

    def frame(self, clip, tau):
        """The in-between at tau as (H, W, 3) uint8, or None."""
        return None

    def flow(self, clip, t0, t1):
        """The motion from the frame at t0 to the frame at t1 as (2, H, W), or None. The suite asks for 2 -> 3, and
        then for 2 -> 1 and 2 -> 4, from which it reads acceleration and jerk."""
        return None


class Repeat(Estimator):
    """The nearer source frame, untouched: what a player does without interpolation."""
    name = "repeat"

    def frame(self, clip, tau):
        t0, t1 = pair_of(tau)
        return clip.frame(t0 if tau - t0 <= t1 - tau else t1)

    def flow(self, clip, t0, t1):
        return np.zeros((2, clip.size[1], clip.size[0]))


class Blend(Estimator):
    """The two source frames mixed: what a player does with frame blending."""
    name = "blend"

    def frame(self, clip, tau):
        t0, t1 = pair_of(tau)
        w = (tau - t0) / (t1 - t0)
        a, b = clip.frame(t0).astype(np.float32), clip.frame(t1).astype(np.float32)
        return np.clip(np.rint((1 - w) * a + w * b), 0, 255).astype(np.uint8)


class Oracle(Estimator):
    """The true motion and the true visibility, used the way a flow-and-warp interpolator uses its estimates: each
    source frame pulled to the in-between time along the exact field (bilinear, in linear light) and mixed by what
    is truly visible. What it still gets wrong is what no such interpolator can get right from two frames: places
    seen in neither, light that changes between them, blur, transparency, and the softening of the resampling."""
    name = "oracle"

    def frame(self, clip, tau):
        t0, t1 = pair_of(tau)
        w = (tau - t0) / (t1 - t0)
        reg = suite.regions(clip.scene, tau, t0, t1)
        a = warp(srgb_decode(clip.frame(t0) / 255.0), reg["flow0"])
        b = warp(srgb_decode(clip.frame(t1) / 255.0), reg["flow1"])
        wb = np.where(reg["only0"], 0.0, np.where(reg["only1"], 1.0, w))[..., None]
        return np.clip(np.rint(srgb_encode((1 - wb) * a + wb * b, np) * 255.0), 0, 255).astype(np.uint8)

    def flow(self, clip, t0, t1):
        return clip.scene.flow(t0, t1)["flow"]


class Path(Estimator):
    """Oracles that are blind only about time. Each knows exactly where every point of the in-between is in the
    source frames it may use, and which of the pair it can be seen in; it differs from `oracle` only in where it
    believes the point is at the in-between's time:

        straight    half way (or wherever) along the straight line between its places in the two frames of the pair,
                    at a steady speed: the most any linear two-frame method can know
        quadratic   on the parabola of a constant acceleration, as Quadratic Video Interpolation (Xu et al. 2019,
                    arXiv 1911.00627, eq. 3) places it: from the earlier frame with the frame before it, from the
                    later frame with the frame after it
        cubic       on the one cubic through its places in all four frames

    What each loses to `oracle` is what its model of time cannot hold; what `straight` loses to the others is what
    the frames outside the pair are for. Where the clip has no frame outside the pair, that side falls back a step.
    Each source frame is drawn where the model puts it: the picture is the true one, locally shifted by the model's
    error."""
    order = 1

    def steps(self, clip, tau):
        """The model's displacement of each point from the earlier frame to the in-between, and from the later frame
        to it: two (2, H, W) fields on the in-between's pixels, with the region masks."""
        t0, t1 = pair_of(tau)
        w = (tau - t0) / (t1 - t0)
        sc = clip.scene
        reg = suite.regions(sc, tau, t0, t1)
        p0, p1 = reg["flow0"], reg["flow1"]                  # where the point is in each frame, from where it is now
        before = t0 - 1.0 if self.order > 1 and (t0 - 1.0) in clip.case.src else None
        after = t1 + 1.0 if self.order > 1 and (t1 + 1.0) in clip.case.src else None
        out = [t for t in (before, after) if t is not None]
        far = dict(zip(out, sc.flows(tau, out)["flow"])) if out else {}
        pm, p2 = far.get(before), far.get(after)

        def parabola(a, b, c, s):                            # through a at -1, b at 0, c at 1; the step from b to time s
            return (c - b + a - b) / 2.0 * s * s + (c - b - (a - b)) / 2.0 * s

        line0, line1 = w * (p1 - p0), (1.0 - w) * (p0 - p1)
        if self.order == 3 and pm is not None and p2 is not None:
            la = [-w * (w - 1) * (w - 2) / 6.0, (w + 1) * (w - 1) * (w - 2) / 2.0, -(w + 1) * w * (w - 2) / 2.0, (w + 1) * w * (w - 1) / 6.0]
            q = la[0] * pm + la[1] * p0 + la[2] * p1 + la[3] * p2
            return q - p0, q - p1, reg, w
        if self.order == 3 and (pm is not None or p2 is not None):      # three frames: one parabola for both sides
            q = p0 + parabola(pm, p0, p1, w) if pm is not None else p1 + parabola(p2, p1, p0, 1.0 - w)
            return q - p0, q - p1, reg, w
        d0 = parabola(pm, p0, p1, w) if pm is not None else line0
        d1 = parabola(p2, p1, p0, 1.0 - w) if p2 is not None else line1
        return d0, d1, reg, w

    def frame(self, clip, tau):
        d0, d1, reg, w = self.steps(clip, tau)
        t0, t1 = pair_of(tau)
        a = warp(srgb_decode(clip.frame(t0) / 255.0), -d0)
        b = warp(srgb_decode(clip.frame(t1) / 255.0), -d1)
        wb = np.where(reg["only0"], 0.0, np.where(reg["only1"], 1.0, w))[..., None]
        return np.clip(np.rint(srgb_encode((1 - wb) * a + wb * b, np) * 255.0), 0, 255).astype(np.uint8)

    def miss(self, clip, tau=2.5):
        """How far the model puts each point from where it is, in px, averaged where the point is seen in both."""
        d0, d1, reg, w = self.steps(clip, tau)
        e = 0.5 * (np.hypot(*(d0 + reg["flow0"])) + np.hypot(*(d1 + reg["flow1"])))
        return float(e[reg["both"]].mean()) if reg["both"].any() else None


class Straight(Path):
    name, order = "straight", 1


class Quadratic(Path):
    name, order = "quadratic", 2


class Cubic(Path):
    name, order = "cubic", 3


class Files(Estimator):
    """Answers written by something else: <root>/<family>/<name>.npz holding `mid` (k, H, W, 3) uint8 with `mid_t`
    (k,) the times they are for, and optionally `flow` (2, H, W), the motion from frame 2 to frame 3."""

    def __init__(self, root, name=None):
        self.root, self.name = root, name or os.path.basename(os.path.normpath(root))
        self._at, self._z = None, None

    def _open(self, clip):
        if self._at != clip.case.id:
            p = os.path.join(self.root, clip.case.family, clip.case.name + ".npz")
            self._z = dict(np.load(p)) if os.path.exists(p) else {}
            self._at = clip.case.id
        return self._z

    def frame(self, clip, tau):
        z = self._open(clip)
        if "mid" not in z:
            return None
        hit = np.flatnonzero(np.abs(z["mid_t"] - tau) < 1e-6)
        return z["mid"][int(hit[0])] if hit.size else None

    def flow(self, clip, t0, t1):
        z = self._open(clip)
        key = "flow_%g_%g" % (t0, t1)                        # flow_2_1, flow_2_4; the pair's own may be plain `flow`
        if key not in z and (t0, t1) == PAIR:
            key = "flow"
        return z[key].astype(np.float64) if key in z else None

    def fields(self, clip):
        """The estimator's own in-between fields at t = 2.5, if it wrote them: (tflow, tmask) or None."""
        z = self._open(clip)
        if "tflow" not in z:
            return None
        return z["tflow"].astype(np.float64), (z["tmask"] / 255.0 if "tmask" in z else None)


BUILTIN = {"repeat": Repeat, "blend": Blend, "oracle": Oracle, "straight": Straight, "quadratic": Quadratic, "cubic": Cubic}


def get(spec):
    """An estimator from its name, or from a directory of answers (optionally `name=directory`)."""
    if spec in BUILTIN:
        return BUILTIN[spec]()
    name, _, root = spec.rpartition("=")
    root = os.path.expanduser(root)
    kept = os.path.join(suite.cache_dir(), "answers", root)             # answers a host left in the cache, by name
    if not name and not os.path.isdir(root) and os.path.isdir(kept):
        name, root = root, kept
    if not os.path.isdir(root):
        raise SystemExit("no estimator called %r, and no such directory" % spec)
    return Files(root, name or None)


# --- running --------------------------------------------------------------------------------------------------------
def score_case(est, case, flow=True):
    clip = suite.load(case)
    r = {"frames": {}, "flow": None}
    for tau in case.mid:
        pred = est.frame(clip, tau)
        if pred is not None:
            r["frames"]["%g" % tau] = frame_scores(pred, clip, tau)
    if flow:
        f = est.flow(clip, *PAIR)
        if f is not None:
            r["flow"] = flow_scores(f, case)
            more = {t: est.flow(clip, PAIR[0], t) for t in (PAIR[0] - 1.0, PAIR[0] + 2.0)}
            if more[PAIR[0] - 1.0] is not None:
                r["kin"] = kin_scores({PAIR[1]: f, **more}, case)
        g = est.fields(clip) if hasattr(est, "fields") else None
        if g is not None:
            r["fields"] = mid_scores(g[0], g[1], case)
    case.drop()
    return r


def _one(args):
    spec, cid, flow = args
    suite.load_all()
    return cid, score_case(get(spec), suite.CASES[cid], flow)


def run(spec, cases, flow=True, jobs=1, out=None):
    """Score the estimator named by `spec` on the cases: {case id: {"frames": {tau: scores}, "flow": scores}}."""
    todo = [(spec, c.id, flow) for c in cases]
    res = {}
    if jobs > 1 and len(todo) > 1:
        import multiprocessing as mp
        with mp.get_context("spawn").Pool(jobs) as pool:
            for cid, r in pool.imap_unordered(_one, todo, chunksize=2):
                res[cid] = r
                if out:
                    out(cid)
    else:
        est = get(spec)
        for c in cases:
            res[c.id] = score_case(est, c, flow)
            if out:
                out(c.id)
    return {k: res[k] for k in sorted(res)}


def scores_dir():
    return os.path.join(suite.cache_dir(), "scores")


def save(name, res):
    os.makedirs(scores_dir(), exist_ok=True)
    p = os.path.join(scores_dir(), name + ".json")
    old = {}
    if os.path.exists(p):
        with open(p) as f:
            old = json.load(f)
    old.update(res)
    with open(p + ".tmp", "w") as f:
        json.dump({k: old[k] for k in sorted(old)}, f)
    os.replace(p + ".tmp", p)
    return p


def read(name):
    p = os.path.join(scores_dir(), name + ".json")
    if not os.path.exists(p):
        raise SystemExit("no saved scores for %r: run `score %s` first" % (name, name))
    with open(p) as f:
        return json.load(f)


# --- tables -----------------------------------------------------------------------------------------------------------
HALF, ENDS, QUARTER = ("2.5",), ("0.5", "1.5", "3.5", "4.5"), ("2.25", "2.75")
COLS = (("mid", "psnr", HALF), ("best", "best", HALF), ("inter", "interior", HALF), ("edge", "edge", HALF), ("only0", "only0", HALF),
        ("only1", "only1", HALF), ("neith", "neither", HALF), ("worst", "worst", HALF), ("others", "psnr", ENDS), ("quart", "psnr", QUARTER))
FLOW_COLS = (("epe", "epe"), ("inter", "interior"), ("edge", "edge"), ("hidden", "hidden"), (">3px", "out3"), ("best", "best"))
KIN_COLS = (("back", "back"), ("accel", "accel"), ("seen", "aseen"), ("size", "asize"), ("jerk", "jerk"), ("seen", "jseen"), ("size", "jsize"))
FIELD_COLS = (("inter", "interior"), ("edge", "edge"), ("best", "best"), ("only0", "only0"), ("only1", "only1"), ("mask0", "mask0"),
              ("mask1", "mask1"))


def _mean(vals):
    vals = [v for v in vals if v is not None]
    return sum(vals) / len(vals) if vals else None


def _cell(v, fmt="%7.2f"):
    return fmt % v if v is not None else " " * (len(fmt % 0.0) - 1) + "-"


def groups(ids, by="family"):
    """Case ids gathered under a heading each: by family, or by tag (a case appears under each of its tags)."""
    out = {}
    for cid in ids:
        c = suite.CASES[cid]
        for key in ((c.family,) if by == "family" else c.tags):
            out.setdefault(key, []).append(cid)
    order = list(suite.FAMILIES) if by == "family" else sorted(out, key=lambda k: -len(out[k]))
    return [(k, out[k]) for k in order if k in out]


def frame_row(res, ids):
    row = []
    for _, key, taus in COLS:
        row.append(_mean([_mean([res[c]["frames"].get(t, {}).get(key) for t in taus]) for c in ids]))
    return row


def flow_row(res, ids):
    return [_mean([(res[c]["flow"] or {}).get(key) for c in ids]) for _, key in FLOW_COLS]


def kin_row(res, ids):
    return [_mean([(res[c].get("kin") or {}).get(key) for c in ids]) for _, key in KIN_COLS]


def field_row(res, ids):
    return [_mean([(res[c].get("fields") or {}).get(key) for c in ids]) for _, key in FIELD_COLS]


def table(res, by="family", against=None):
    """The scores as text: one row a group, in-between PSNR (dB) by region, then motion error (px). With `against`,
    the same table for the difference (this minus that) on the cases both have."""
    ids = [c for c in res if c in suite.CASES and (against is None or c in against)]
    lines = []
    has_frames = any(res[c]["frames"] for c in ids)
    has_flow = any(res[c]["flow"] for c in ids)

    def rows(fn, cols, fmt):
        lines.append("%-10s %4s " % (by, "n") + " ".join("%7s" % c[0] for c in cols))
        for key, members in groups(ids, by) + [("all", ids)]:
            a = fn(res, members)
            if against is not None:
                b = fn(against, members)
                a = [None if (p is None or q is None) else p - q for p, q in zip(a, b)]
            lines.append("%-10s %4d " % (key[:10], len(members)) + " ".join(_cell(v, fmt) for v in a))

    if has_frames:
        lines.append("in-between frames, PSNR in dB" + (" (difference)" if against is not None else ""))
        rows(frame_row, COLS, "%+7.2f" if against is not None else "%7.2f")
    if has_flow:
        lines.append("")
        lines.append("motion 2 -> 3, error in px (>3px: share of pixels)" + (" (difference)" if against is not None else ""))
        rows(flow_row, FLOW_COLS, "%+7.3f" if against is not None else "%7.3f")
    if any(res[c].get("kin") for c in ids) and (against is None or any(against[c].get("kin") for c in ids)):
        lines.append("")
        lines.append("change of motion at frame 2, from its motions to frames 1, 3 and 4: back, the motion 2 -> 1 (px); accel, "
                     "px a frame^2; jerk, px a frame^3; seen, where every frame used shows the point; size, the true quantity"
                     + (" (difference)" if against is not None else ""))
        rows(kin_row, KIN_COLS, "%+7.3f" if against is not None else "%7.3f")
    if any(res[c].get("fields") for c in ids) and (against is None or any(against[c].get("fields") for c in ids)):
        lines.append("")
        lines.append("its own fields at 2.5: error in px toward a frame where the point is seen; mask0, mask1: share taken "
                     "from the wrong frame" + (" (difference)" if against is not None else ""))
        rows(field_row, FIELD_COLS, "%+7.3f" if against is not None else "%7.3f")
    return "\n".join(lines)


def ranking(res, against=None, key="psnr", tau="2.5", n=15):
    """The cases where the estimator does worst (or, with `against`, loses most to the other one)."""
    rows = []
    for c, r in res.items():
        v = r["frames"].get(tau, {}).get(key)
        if v is None:
            continue
        if against is not None:
            w = against.get(c, {}).get("frames", {}).get(tau, {}).get(key)
            if w is None:
                continue
            rows.append((v - w, c, v, w))
        else:
            rows.append((v, c, v, None))
    rows.sort()
    return rows[:n], rows[-n:][::-1]
