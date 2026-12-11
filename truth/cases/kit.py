"""Common ingredients of the catalogue: the frame, the palette, paths centred on the canonical in-between."""
import math

import numpy as np

from .. import *                                     # the scene language
from ..suite import add                              # noqa: F401  (re-exported to the family modules)

W, H = 768, 432
SIZE = (W, H)
CX, CY = W / 2.0, H / 2.0
MID = 2.5                                            # paths are written around the middle of the pair (2, 3)

COL = {
    "stone": rgb(0.50, 0.47, 0.42), "sand": rgb(0.72, 0.62, 0.45), "brick": rgb(0.55, 0.27, 0.20),
    "moss": rgb(0.33, 0.42, 0.25), "slate": rgb(0.30, 0.34, 0.40), "sky": rgb(0.50, 0.66, 0.86),
    "skin": rgb(0.80, 0.60, 0.48), "navy": rgb(0.12, 0.17, 0.33), "rust": rgb(0.66, 0.33, 0.14),
    "cream": rgb(0.90, 0.86, 0.74), "ink": rgb(0.06, 0.06, 0.07), "paper": rgb(0.93, 0.93, 0.90),
    "teal": rgb(0.16, 0.48, 0.50), "plum": rgb(0.42, 0.20, 0.40), "gold": rgb(0.83, 0.67, 0.22),
    "ash": rgb(0.45, 0.45, 0.45), "night": rgb(0.10, 0.11, 0.15), "leaf": rgb(0.20, 0.36, 0.16),
    "wood": rgb(0.45, 0.31, 0.19), "red": rgb(0.75, 0.15, 0.12), "white": rgb(0.97, 0.97, 0.97),
    "steel": rgb(0.58, 0.61, 0.65), "denim": rgb(0.22, 0.30, 0.48), "olive": rgb(0.42, 0.42, 0.22),
}


def col(c):
    return COL[c] if isinstance(c, str) else c


def tex(seed, c="stone", **kw):
    """A natural random texture in the named colour."""
    return noise(seed, base=col(c), **kw)


def at(p, v=(0.0, 0.0), a=(0.0, 0.0), j=(0.0, 0.0)):
    """A point path: at p, with velocity v, acceleration a and jerk j, all at t = 2.5."""
    return poly(p, v, a, j, t0=MID)


def lin(q=0.0, r=0.0, a=0.0, j=0.0):
    """A scalar path (an angle, a log-scale): value q, rate r, acceleration a, jerk j at t = 2.5."""
    return poly(q, r, a, j, t0=MID)


def grow(r=0.0, a=0.0, j=0.0, s0=1.0):
    """A scale path: s0 at t = 2.5, growing at the relative rate r a frame."""
    q = lin(0.0, r, a, j)
    return lambda t: s0 * math.exp(q(t))


def wall(seed=1, v=(0.0, 0.0), c="stone", a=(0.0, 0.0), j=(0.0, 0.0), name="wall", **kw):
    """A textured surface filling the frame, moving at v."""
    return Layer(tex(seed, c, **kw), Move(at((0.0, 0.0), v, a, j)), name=name)


def body(shape, fill, p=(CX, CY), v=(0.0, 0.0), a=(0.0, 0.0), j=(0.0, 0.0), angle=0.0, scale=1.0, name="obj", **kw):
    """An object: `shape` filled with a texture or a flat colour, its centre following at(p, v, a, j)."""
    return Layer(col(fill) if isinstance(fill, str) else fill, Move(at(p, v, a, j), angle, scale), shape, name=name,
                 **kw)


def scene(*layers, **kw):
    out = []
    for L in layers:
        if L is None:
            continue
        out.extend(L) if isinstance(L, (list, tuple)) else out.append(L)
    return Scene(out, SIZE, **kw)


def num(v):
    """A number as it appears in a case name: 0.25 -> 0p25, -8 -> m8."""
    s = ("%g" % abs(v)).replace(".", "p")
    return ("m" if v < 0 else "") + s


def table(values):
    """A path held from each frame to the next: values[k] for k <= t < k + 1."""
    vals = [np.asarray(v, dtype=np.float64) for v in values]

    def f(t):
        r = vals[int(min(max(math.floor(t + 1e-9), 0), len(vals) - 1))]
        return float(r) if r.ndim == 0 else r
    return f


def keyed(values):
    """A path through values[k] at t = k, straight between."""
    vals = np.asarray(values, dtype=np.float64)

    def f(t):
        k = min(max(t, 0.0), len(vals) - 1.0)
        i = int(min(math.floor(k), len(vals) - 2))
        r = vals[i] + (vals[i + 1] - vals[i]) * (k - i)
        return float(r) if r.ndim == 0 else r
    return f


def plus(p, f):
    """A fixed point plus a moving offset."""
    p = np.asarray(p, dtype=np.float64)
    return lambda t: p + np.asarray(f(t), dtype=np.float64)


def camera(**kw):
    return Camera(SIZE, f=kw.pop("f", 800.0), **kw)


def lambert(motion, light=(0.35, -0.55, 0.75), ambient=0.3):
    """Shading for a Sphere: a distant light from the upper right, in front."""
    k = math.sqrt(sum(c * c for c in light))
    lx, ly, lz = (c / k for c in light)

    def f(t, x, y, u, xp):
        nx, ny, nz = motion.normal(t, x, y, xp)
        return ambient + (1.0 - ambient) * xp.clip(lx * nx + ly * ny + lz * nz, 0.0, 1.0)
    return f


def ball(center, radius, rot, texture, shade=True, name="ball", **kw):
    m = Sphere(center, radius, rot)
    return Layer(texture, m, shade=lambert(m) if shade else None, name=name, **kw)
