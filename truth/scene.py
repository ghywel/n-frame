"""Scenes: layers of moving surfaces, the camera that photographs them, and the exact motion between any two moments.

The camera. Each layer has a hard outline (its shape, in its own moving coordinates). Every outline is blurred by a
Gaussian of EDGE pixels and read at SS x SS points spread over the pixel, so a pixel's aperture for outlines is a
small comb of Gaussians: smooth, the same wherever the outline falls (an edge moved by a hundredth of a pixel changes
the picture by exactly what it should), and within one percent of a box average. Layers are composited front to back
on those points, so two outlines crossing one pixel cover exactly what they should. Textures are averaged over the
pixel analytically (texture.py). Light is linear until the very end. A shutter that stays open averages instants
spread across the exposure, two for each pixel of the fastest motion and four more, which is within about a
thousandth of a continuous exposure.

One rule for scene writers: never butt two outlines together, because each is blurred on its own and the background
would show through the seam. Let the nearer surface overlap the farther one.

The truth. Because every surface carries a map between its own coordinates and the screen at every time, the
displacement of the surface point under any pixel, from any time to any other, is known in closed form, and so is
whether that point can still be seen there.
"""
import math

import numpy as np

from .core import NP, fn, is_arr, ramp, srgb_encode, take
from .motion import is_similarity, still
from .texture import Flat

EDGE = 0.25
SS = 3
EPS = 1e-7


class Layer:
    """One surface.

    tex       its texture (a Texture, or a colour for a flat one)
    motion    how its material moves (a Motion; at rest by default)
    shape     where the material exists, in material coordinates (None: everywhere)
    clips     further outlines that do not ride on the material: (shape, motion) pairs, or a bare shape fixed on the
              screen. The layer shows only inside all of them: a window, a mask, a conveyor seen through a slot
    z         stacking, larger is nearer the viewer; a number or a function of t (default: position in the list)
    opacity   0 to 1, a number or a function of t
    mode      "over" hides what is behind; "add" adds its light (a reflection, a glow); "gain" multiplies what is
              behind by its colour (a shadow below 1, a pool of light above)
    soft      defocus, as the width in pixels of a Gaussian blur, a number or a function of t
    matte     a texture read as a soft opacity in material coordinates (smoke)
    shade     lighting: a function (t, x, y, u, xp) giving a multiplier per point
    span      (start, end): the layer exists only for start <= t < end
    gain      brightness of this layer alone, a number or a function of t
    """

    def __init__(self, tex, motion=None, shape=None, clips=(), z=None, opacity=1.0, mode="over", soft=0.0,
                 matte=None, shade=None, span=None, gain=1.0, name=None):
        self.tex = tex if hasattr(tex, "rgb") else Flat(tex)
        self.motion = motion if motion is not None else still()
        self.shape = shape
        self.clips = [c if isinstance(c, tuple) else (c, still()) for c in clips]
        self.z = None if z is None else fn(z)
        self.opacity, self.soft, self.gain = fn(opacity), fn(soft), fn(gain)
        self.mode, self.matte, self.shade, self.span, self.name = mode, matte, shade, span, name
        self.index = None

    def active(self, t):
        return self.span is None or self.span[0] <= t < self.span[1]

    def solid(self, t):
        """Can this layer own a pixel (hide what is behind it) at t?"""
        return self.mode == "over" and self.active(t) and float(self.opacity(t)) >= 0.5


class _Geom:
    __slots__ = ("pix", "xs", "ys", "u", "J", "ins", "bnd", "pieces", "full")

    def glob(self, loc):
        return loc if self.pix is None else self.pix[loc]

    def sub_u(self, loc):
        return tuple(c[loc] for c in self.u)

    def sub_J(self, loc):
        return tuple(tuple(take(e, loc) for e in row) for row in self.J)


def _frob(J, xp):
    s = 0.0
    for row in J:
        for e in row:
            s = s + e * e
    return xp.sqrt(s) if is_arr(s) else math.sqrt(s)


def _fold(m, v, xp):
    return v if m is None else xp.maximum(m, v)


def _col(v):
    return v[:, None] if is_arr(v) else v


def _edge_scale(shape, ub, Jb, xp):
    """How fast the shape's distance changes per screen pixel at each point: what turns it into a distance on the
    screen. Exact for a similarity; otherwise measured across the pixel and held between the Jacobian's extremes."""
    if is_similarity(Jb):
        return math.sqrt(abs(Jb[0][0] * Jb[1][1] - Jb[0][1] * Jb[1][0]))
    h = 0.5

    def at(sx, sy):
        return shape.sdf(tuple(ub[a] + Jb[a][0] * sx + Jb[a][1] * sy for a in range(len(ub))), xp)
    gx, gy = (at(h, 0.0) - at(-h, 0.0)) / (2 * h), (at(0.0, h) - at(0.0, -h)) / (2 * h)
    g = xp.sqrt(gx * gx + gy * gy)
    s00 = sum(row[0] * row[0] for row in Jb)
    s11 = sum(row[1] * row[1] for row in Jb)
    s01 = sum(row[0] * row[1] for row in Jb)
    fro2 = s00 + s11
    det2 = s00 * s11 - s01 * s01
    k = shape.slack
    if is_arr(fro2):
        hi = xp.sqrt(fro2)
        lo = xp.sqrt(xp.clip(det2, 0.0, 1e30)) / hi
        return xp.maximum(xp.minimum(g, hi * k), lo / k)
    hi = math.sqrt(fro2)
    lo = math.sqrt(max(det2, 0.0)) / hi
    return xp.clip(g, lo / k, hi * k)


class Scene:
    def __init__(self, layers, size=(768, 432), bg=(0.0, 0.0, 0.0), shutter=0.0, gain=1.0, lift=0.0, grain=0.0,
                 seed=0, ss=SS, steps=None, kmax=48):
        """layers   back to front
        size     (width, height)
        bg       linear colour where no layer covers
        shutter  how long the shutter is open, as a fraction of the frame interval (0.5 is a 180 degree shutter),
                 centred on the frame's time
        gain, lift   exposure and veil of the whole picture in linear light, numbers or functions of t
        grain    sigma of the grain added to encoded values (0 to 1 scale); never added to clean frames
        steps    instants averaged per exposure (default: two per pixel of the fastest motion plus four, at most
                 kmax)"""
        self.layers = list(layers)
        for i, L in enumerate(self.layers):
            L.index = i
        self.size, self.bg = (int(size[0]), int(size[1])), [float(c) for c in bg]
        self.shutter, self.gain, self.lift = float(shutter), fn(gain), fn(lift)
        self.grain, self.seed, self.ss, self.steps, self.kmax = float(grain), int(seed), int(ss), steps, int(kmax)
        self._own = None

    # --- order ------------------------------------------------------------------------------------------------
    def order(self, t):
        """Layers front to back at t."""
        keyed = [((float(L.z(t)) if L.z is not None else float(i)), i, L) for i, L in enumerate(self.layers)]
        keyed.sort(key=lambda e: (-e[0], -e[1]))
        return [L for _, _, L in keyed]

    # --- geometry of one layer ---------------------------------------------------------------------------------
    def _geom(self, L, t, bk, x, y, B):
        xp = bk.xp
        W, H = self.size
        g = _Geom()
        g.pix = None
        slack = L.shape.slack if L.shape is not None else 1.0
        box = L.motion.bbox(t, L.shape.bound() if L.shape is not None else None, (B + 1.0) * slack)
        if box is not None:
            j0, j1 = max(0, int(math.floor(box[0]))), min(W, int(math.ceil(box[2])))
            i0, i1 = max(0, int(math.floor(box[1]))), min(H, int(math.ceil(box[3])))
            if j1 <= j0 or i1 <= i0:
                return None
            if not (j0 == 0 and i0 == 0 and j1 == W and i1 == H):
                g.pix = bk.rect(i0, i1, j0, j1, W)
        g.xs, g.ys = (x, y) if g.pix is None else (x[g.pix], y[g.pix])
        n = bk.count(g.xs)
        g.u, g.J, valid = L.motion.to_object(t, g.xs, g.ys, xp)
        g.pieces = []
        m = None
        scr = L.motion.clip_sdf(t, g.xs, g.ys, xp)
        if scr is not None:
            valid, m = None, scr
            g.pieces.append((None, L.motion, None, None))
        if L.shape is not None:
            m = _fold(m, L.shape.sdf(g.u, xp) / (_frob(g.J, xp) * L.shape.slack), xp)
            g.pieces.append((L.shape, None, g.u, g.J))
        for shp, mot in L.clips:
            uc, Jc, vc = mot.to_object(t, g.xs, g.ys, xp)
            sc = mot.clip_sdf(t, g.xs, g.ys, xp)
            if sc is not None:
                vc, m = None, _fold(m, sc, xp)
                g.pieces.append((None, mot, None, None))
            if vc is not None:
                valid = vc if valid is None else valid & vc
            if shp is not None:
                m = _fold(m, shp.sdf(uc, xp) / (_frob(Jc, xp) * shp.slack), xp)
                g.pieces.append((shp, None, uc, Jc))
        g.full = False
        if m is None:
            if valid is None:
                g.ins, g.full = bk.idx(n), g.pix is None
            else:
                g.ins = bk.nz(valid)
            g.bnd = bk.idx(0)
        else:
            inside, band = m < -B, (m >= -B) & (m <= B)
            if valid is not None:
                inside, band = inside & valid, band & valid
            g.ins, g.bnd = bk.nz(inside), bk.nz(band)
        return g

    def _coverage(self, g, t, bk, dx, dy, sig):
        """Coverage of the layer's outline at each of the SS x SS points of each pixel in its edge band."""
        xp = bk.xp
        b = g.bnd
        tot = None
        for shp, mot, u, J in g.pieces:
            if shp is None:
                sd = mot.clip_sdf(t, g.xs[b][:, None] + dx, g.ys[b][:, None] + dy, xp)
            else:
                ub = [c[b] for c in u]
                Jb = [[take(e, b) for e in row] for row in J]
                gs = _edge_scale(shp, ub, Jb, xp)
                us = tuple(ub[a][:, None] + _col(Jb[a][0]) * dx + _col(Jb[a][1]) * dy for a in range(len(ub)))
                sd = shp.sdf(us, xp) / _col(gs)
            tot = sd if tot is None else xp.maximum(tot, sd)
        return ramp(tot, sig, xp)

    # --- the camera -----------------------------------------------------------------------------------------------
    def _instant(self, t, bk, weights=None):
        """The scene at one instant in linear light, (3, N). weights, when given a dict, receives each layer's
        share of every pixel."""
        xp = bk.xp
        W, H = self.size
        N = W * H
        x, y = bk.grid(W, H)
        dx, dy = bk.offsets(self.ss)
        out = bk.full((3, N), 0.0)
        T = bk.full((N, self.ss * self.ss), 1.0)        # what still gets through, at each point of each pixel
        Tm = bk.full((N,), 1.0)                         # its mean per pixel
        tint = None
        closed = False
        for L in self.order(t):
            if not L.active(t):
                continue
            op = float(L.opacity(t))
            if op <= 0.0:
                continue
            soft = float(L.soft(t))
            sig = math.hypot(EDGE, soft)
            g = self._geom(L, t, bk, x, y, 0.48 + 4.5 * sig)
            if g is None:
                continue
            ins, bnd = g.ins, g.bnd
            ni, nb = bk.count(ins), bk.count(bnd)
            if ni + nb == 0:
                continue
            if L.matte is not None:
                both = bk.cat([ins, bnd])
                mv = L.matte.value(g.sub_u(both), g.sub_J(both), t, xp, soft) * op
                a_i, a_b = mv[:ni], mv[ni:]
            else:
                a_i = a_b = op
            gi, gb = g.glob(ins), g.glob(bnd)
            w_i = Tm[gi] * a_i
            if nb:
                al = self._coverage(g, t, bk, dx, dy, sig) * _col(a_b)
                Tb = T[gb]
                w_b = (Tb * al).mean(1)
            if L.mode == "gain":
                both = bk.cat([ins, bnd]) if nb else ins
                ab = a_i if is_arr(a_i) else bk.full((ni,), a_i)
                if nb:
                    ab = bk.cat([ab, al.mean(1)])
                col = L.tex.rgb(g.sub_u(both), g.sub_J(both), t, xp, soft) * float(L.gain(t))
                if tint is None:
                    tint = bk.full((3, N), 1.0)
                gl = g.glob(both)
                tint[:, gl] = tint[:, gl] * (1.0 - ab + ab * col)
                continue
            if weights is not None:
                wm = bk.full((N,), 0.0)
                wm[gi] = w_i
                if nb:
                    wm[gb] = w_b
                weights[L.index] = wm
            ki = bk.nz(w_i > EPS)
            loc, w = ins[ki], w_i[ki]
            if nb:
                kb = bk.nz(w_b > EPS)
                loc, w = bk.cat([loc, bnd[kb]]), bk.cat([w, w_b[kb]])
            if bk.count(loc):
                us = g.sub_u(loc)
                col = L.tex.rgb(us, g.sub_J(loc), t, xp, soft)
                if L.shade is not None:
                    col = col * L.shade(t, g.xs[loc], g.ys[loc], us, xp)
                gn = float(L.gain(t))
                if gn != 1.0:
                    col = col * gn
                gl = g.glob(loc)
                if tint is not None:
                    col = col * tint[:, gl]
                out[:, gl] = out[:, gl] + col * w
            if L.mode != "over":
                continue
            if g.full and op >= 1.0 and L.matte is None:
                closed = True
                break
            if nb:
                nT = Tb * (1.0 - al)
                T[gb] = nT
                Tm[gb] = nT.mean(1)
            if ni:
                if is_arr(a_i):
                    f = 1.0 - a_i
                    T[gi] = T[gi] * f[:, None]
                    Tm[gi] = Tm[gi] * f
                elif a_i >= 1.0:
                    T[gi] = 0.0
                    Tm[gi] = 0.0
                else:
                    T[gi] = T[gi] * (1.0 - a_i)
                    Tm[gi] = Tm[gi] * (1.0 - a_i)
        if not closed:
            for c in range(3):
                if self.bg[c]:
                    out[c] = out[c] + (Tm * self.bg[c] if tint is None else Tm * tint[c] * self.bg[c])
            if weights is not None:
                weights[-1] = Tm
        return out

    def exposure_steps(self, t):
        """How many instants the exposure at t is averaged over."""
        if self.shutter <= 0.0:
            return 1
        if self.steps:
            return int(self.steps)
        t0, t1 = t - self.shutter / 2.0, t + self.shutter / 2.0
        D = 0.0
        for L in self.layers:
            if not L.active(t) or float(L.opacity(t)) <= 0.0:
                continue
            D = max(D, self._travel(L.motion, L.shape, t, t0, t1))
            for shp, mot in L.clips:
                D = max(D, self._travel(mot, shp, t, t0, t1))
        return 1 if D < 0.02 else int(min(self.kmax, math.ceil(2.0 * D) + 4))

    def _travel(self, motion, shape, t, t0, t1):
        """The largest distance (pixels) any visible point of a surface moves on screen between t0 and t1."""
        W, H = self.size
        box = motion.bbox(t, shape.bound() if shape is not None else None, 0.0)
        if box is None:
            box = (0.0, 0.0, float(W), float(H))
        x0, y0, x1, y1 = max(box[0], -W), max(box[1], -H), min(box[2], 2.0 * W), min(box[3], 2.0 * H)
        gx, gy = np.meshgrid(np.linspace(x0, x1, 7), np.linspace(y0, y1, 5))
        gx, gy = gx.reshape(-1), gy.reshape(-1)
        u, _, valid = motion.to_object(t, gx, gy, np, False)
        ax, ay, fa = motion.to_screen(t0, u, np)
        bx, by, fb = motion.to_screen(t1, u, np)
        d = np.hypot(bx - ax, by - ay)
        ok = np.isfinite(d)
        for m in (valid, fa, fb):
            if m is not None:
                ok = ok & m
        return float(d[ok].max()) if ok.any() else 0.0

    def linear(self, t, bk=NP):
        """The exposed frame at t in linear light, (3, H, W), before gain, lift, encoding and grain."""
        K = self.exposure_steps(t)
        acc = None
        for i in range(K):
            f = self._instant(t + self.shutter * ((i + 0.5) / K - 0.5), bk)
            acc = f if acc is None else acc + f
        if K > 1:
            acc = acc * (1.0 / K)
        return acc.reshape(3, self.size[1], self.size[0])

    def frame(self, t, bk=NP, clean=False):
        """The frame at t, sRGB-encoded in [0, 1], (3, H, W). clean leaves the grain off."""
        lin = self.linear(t, bk)
        g, lift = float(self.gain(t)), float(self.lift(t))
        if g != 1.0 or lift != 0.0:
            lin = lin * g + lift
        enc = srgb_encode(lin, bk.xp)
        if self.grain > 0.0 and not clean:
            enc = bk.xp.clip(enc + self._grain(t, bk), 0.0, 1.0)
        return enc

    def frame_u8(self, t, clean=False):
        """The frame at t as 8-bit (H, W, 3), the reference path (numpy, float64)."""
        f = self.frame(t, NP, clean)
        return np.clip(np.rint(f.transpose(1, 2, 0) * 255.0), 0, 255).astype(np.uint8)

    def _grain(self, t, bk):
        W, H = self.size
        rs = np.random.RandomState((self.seed * 1000003 + int(round(t * 4096)) * 7919 + 12345) % (2 ** 32))
        lum = rs.standard_normal((1, H, W))
        chroma = rs.standard_normal((3, H, W))
        return bk.arr(self.grain * (0.9 * lum + 0.45 * chroma))

    def weights(self, t, bk=NP):
        """Each layer's share of every pixel at the instant t: {layer index: (H, W)}; -1 is the bare background."""
        w = {}
        self._instant(t, bk, w)
        return {k: v.reshape(self.size[1], self.size[0]) for k, v in w.items()}

    # --- the truth ------------------------------------------------------------------------------------------------
    def _clipped(self, L, t, x, y, bk):
        """Are these screen points inside all of the layer's clips at t? None when it has none."""
        xp = bk.xp
        ok = None
        for shp, mot in L.clips:
            uc, _, vc = mot.to_object(t, x, y, xp, False)
            sc = mot.clip_sdf(t, x, y, xp)
            k = (sc < 0.0) if sc is not None else vc
            if shp is not None:
                s = shp.sdf(uc, xp) < 0.0
                k = s if k is None else k & s
            if k is not None:
                ok = k if ok is None else ok & k
        return ok

    def _cover(self, L, t, x, y, bk):
        """Does the layer's surface cover each of these screen points at t (a hard test, no anti-aliasing), and
        which material point is there."""
        xp = bk.xp
        u, J, valid = L.motion.to_object(t, x, y, xp, L.matte is not None)
        scr = L.motion.clip_sdf(t, x, y, xp)
        ok = (scr < 0.0) if scr is not None else valid
        if L.shape is not None:
            s = L.shape.sdf(u, xp) < 0.0
            ok = s if ok is None else ok & s
        c = self._clipped(L, t, x, y, bk)
        if c is not None:
            ok = c if ok is None else ok & c
        if L.matte is not None:
            s = L.matte.value(u, J, t, xp, float(L.soft(t))) * float(L.opacity(t)) >= 0.5
            ok = s if ok is None else ok & s
        if ok is None:
            ok = bk.bools(bk.count(x), True)
        return ok, u

    def _owners(self, t0, bk):
        """Which layer is seen at the centre of each pixel at t0, and at which of its material points."""
        if self._own is not None and self._own[0] == (t0, id(bk)):
            return self._own[1]
        W, H = self.size
        N = W * H
        x, y = bk.grid(W, H)
        owner = bk.ints(N, -1)
        rem = bk.bools(N, True)
        left = N
        sets = []
        for L in self.order(t0):
            if not L.solid(t0) or left == 0:
                continue
            cov, u = self._cover(L, t0, x, y, bk)
            idx = bk.nz(cov & rem)
            n = bk.count(idx)
            if n:
                owner[idx] = L.index
                rem[idx] = False
                left -= n
                sets.append((L, idx, tuple(c[idx] for c in u)))
        self._own = ((t0, id(bk)), (owner, sets))
        return owner, sets

    def flows(self, t0, times, bk=NP):
        """Exact motion from the frame at t0 to each time in `times` (earlier or later).

        Returns a dict:
            owner   (H, W) index of the layer seen at each pixel centre at t0, -1 where there is none
            valid   (H, W) owner >= 0: the motion is defined
            flow    list, one (2, H, W) per time: where the surface point under each pixel is at that time, minus
                    where it is now (dx, dy)
            vis     list, one (H, W) per time: that point is inside the frame and can be seen there (not hidden,
                    not turned away, not clipped, its layer still present)
        """
        xp = bk.xp
        W, H = self.size
        N = W * H
        x, y = bk.grid(W, H)
        owner, sets = self._owners(t0, bk)
        flow, vis = [], []
        for t1 in times:
            fx, fy, vs = bk.full((N,), 0.0), bk.full((N,), 0.0), bk.bools(N, False)
            front_first = self.order(t1)
            for L, idx, us in sets:
                x1, y1, front = L.motion.to_screen(t1, us, xp)
                fx[idx] = x1 - x[idx]
                fy[idx] = y1 - y[idx]
                if not L.solid(t1):
                    continue
                v = (x1 >= 0.0) & (x1 < W) & (y1 >= 0.0) & (y1 < H)
                if front is not None:
                    v = v & front
                c = self._clipped(L, t1, x1, y1, bk)
                if c is not None:
                    v = v & c
                for M in front_first:
                    if M is L:
                        break
                    if M.solid(t1):
                        v = v & ~self._cover(M, t1, x1, y1, bk)[0]
                vs[idx] = v
            flow.append(bk.stack([fx, fy]).reshape(2, H, W))
            vis.append(vs.reshape(H, W))
        own = owner.reshape(H, W)
        return {"owner": own, "valid": own >= 0, "flow": flow, "vis": vis}

    def flow(self, t0, t1, bk=NP):
        """flows() for a single time: {"flow", "vis", "valid", "owner"}."""
        r = self.flows(t0, [t1], bk)
        return {"flow": r["flow"][0], "vis": r["vis"][0], "valid": r["valid"], "owner": r["owner"]}

    def kinematics(self, t0, h=0.05, bk=NP):
        """Velocity, acceleration and jerk of the surface point under each pixel at t0, each (2, H, W), in pixels
        per frame, per frame squared and per frame cubed: derivatives of the exact path, taken with five-point
        stencils of step h frames."""
        xp = bk.xp
        W, H = self.size
        N = W * H
        owner, sets = self._owners(t0, bk)
        v, a, j = bk.full((2, N), 0.0), bk.full((2, N), 0.0), bk.full((2, N), 0.0)
        for L, idx, us in sets:
            p = [L.motion.to_screen(t0 + m * h, us, xp) for m in (-2, -1, 0, 1, 2)]
            for c in (0, 1):
                a2, a1, z0, b1, b2 = (p[k][c] for k in range(5))
                v[c, idx] = (a2 - 8.0 * a1 + 8.0 * b1 - b2) / (12.0 * h)
                a[c, idx] = (-a2 + 16.0 * a1 - 30.0 * z0 + 16.0 * b1 - b2) / (12.0 * h * h)
                j[c, idx] = (b2 - 2.0 * b1 + 2.0 * a1 - a2) / (2.0 * h ** 3)
        own = owner.reshape(H, W)
        return {"velocity": v.reshape(2, H, W), "acceleration": a.reshape(2, H, W), "jerk": j.reshape(2, H, W),
                "owner": own, "valid": own >= 0}

    def layer_fields(self, t0, t1, bk=NP):
        """Every layer's own motion from t0 to t1, whether or not it is the one in front: for scenes where more
        than one motion is present at a pixel (a reflection on glass, a shadow crossing a floor, smoke).

        Returns a list of dicts, front to back: index, name, mode, cover (H, W) where the layer's surface is,
        weight (H, W) its share of the picture at t0, flow (2, H, W)."""
        xp = bk.xp
        W, H = self.size
        N = W * H
        x, y = bk.grid(W, H)
        wts = {}
        self._instant(t0, bk, wts)
        res = []
        for L in self.order(t0):
            if not L.active(t0) or float(L.opacity(t0)) <= 0.0:
                continue
            cov, u = self._cover(L, t0, x, y, bk) if L.matte is None else self._cover_any(L, t0, x, y, bk)
            idx = bk.nz(cov)
            fx, fy = bk.full((N,), 0.0), bk.full((N,), 0.0)
            if bk.count(idx):
                x1, y1, _ = L.motion.to_screen(t1, tuple(c[idx] for c in u), xp)
                fx[idx] = x1 - x[idx]
                fy[idx] = y1 - y[idx]
            wt = wts.get(L.index)
            res.append({"index": L.index, "name": L.name, "mode": L.mode, "cover": cov.reshape(H, W),
                        "weight": None if wt is None else wt.reshape(H, W),
                        "flow": bk.stack([fx, fy]).reshape(2, H, W)})
        return res

    def _cover_any(self, L, t, x, y, bk):
        """_cover without the matte's threshold: wherever the surface is, however thin."""
        matte, L.matte = L.matte, None
        try:
            return self._cover(L, t, x, y, bk)
        finally:
            L.matte = matte
