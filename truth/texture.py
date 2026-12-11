"""Textures: what a surface looks like at each material point, in linear light.

A texture is asked for its colour at material coordinates u together with the local Jacobian J = d u / d screen, and
answers with what the camera's pixel sees there: the texture already averaged over the pixel aperture. The workhorse
is a sum of plane waves. A Gaussian aperture simply attenuates each wave by an amount that depends on its frequency
as it lands on the screen, so every picture is free of aliasing at any scale, rotation, shear or perspective, and
sub-pixel motion is exact: nothing is ever resampled.
"""
import math

import numpy as np

from .core import TAU, fn, is_arr

SIGMA = 0.40          # the pixel aperture seen by a texture: a Gaussian of this width in pixels ...
F0, F1 = 0.42, 0.50   # ... with what is left tapered to nothing between these frequencies (cycles per pixel)


class Waves:
    """sum over i of a_i sin(k_i . u + p_i + w_i t), seen through the pixel aperture. K is (n, dim) in radians per
    material pixel."""

    def __init__(self, K, ph, am, om=None):
        self.K = np.asarray(K, dtype=np.float64).tolist()
        self.ph = [float(v) for v in ph]
        self.am = [float(v) for v in am]
        self.om = None if om is None else [float(v) for v in om]
        self.dim = len(self.K[0]) if self.K else 2

    def sum(self, u, J, t, xp, soft=0.0):
        D = self.dim
        const = not any(is_arr(J[a][b]) for a in range(D) for b in range(2))
        c = 2.0 * math.pi ** 2 * (SIGMA * SIGMA + soft * soft)
        s = None
        for i, k in enumerate(self.K):
            k0 = k[0] * J[0][0] + k[1] * J[1][0]
            k1 = k[0] * J[0][1] + k[1] * J[1][1]
            if D == 3:
                k0, k1 = k0 + k[2] * J[2][0], k1 + k[2] * J[2][1]
            f2 = (k0 * k0 + k1 * k1) * (1.0 / (TAU * TAU))
            if const:
                f = math.sqrt(f2)
                if f >= F1:
                    continue
                tp = min(1.0, (F1 - f) / (F1 - F0))
                w = self.am[i] * math.exp(-c * f2) * tp * tp * (3.0 - 2.0 * tp)
                if abs(w) < 1e-6:
                    continue
            else:
                tp = xp.clip((F1 - xp.sqrt(f2)) * (1.0 / (F1 - F0)), 0.0, 1.0)
                w = (self.am[i] * xp.exp(-c * f2)) * (tp * tp * (3.0 - 2.0 * tp))
            p = self.ph[i] + (self.om[i] * t if self.om is not None else 0.0)
            arg = k[0] * u[0] + k[1] * u[1] + p
            if D == 3:
                arg = arg + k[2] * u[2]
            term = w * xp.sin(arg)
            s = term if s is None else s + term
        return s


class Texture:
    def rgb(self, u, J, t, xp, soft=0.0):
        """Linear-light colour, shape (3,) + u[0].shape."""
        raise NotImplementedError

    def value(self, u, J, t, xp, soft=0.0):
        """One number per point (the first channel): what a matte reads."""
        return self.rgb(u, J, t, xp, soft)[0]

    def __mul__(self, other):
        return Product(self, other)


def _stack(chans, xp):
    return xp.stack(chans, 0)


class Spectrum(Texture):
    """base * (1 + sum of colour_g * waves_g) in mode "mul" (an albedo with relative modulation), or
    base + sum of colour_g * waves_g in mode "add". Nothing is clipped here, so the result stays band-limited; the
    camera clips at black and white when it encodes."""

    def __init__(self, base, groups, mode="mul"):
        self.base = [float(v) for v in base]
        self.groups = [([float(c) for c in col], w) for col, w in groups]
        self.mode = mode

    def rgb(self, u, J, t, xp, soft=0.0):
        acc = [None, None, None]
        for col, w in self.groups:
            s = w.sum(u, J, t, xp, soft)
            if s is None:
                continue
            for c in range(3):
                if col[c] != 0.0:
                    acc[c] = col[c] * s if acc[c] is None else acc[c] + col[c] * s
        zero = 0.0 * u[0]
        out = []
        for c in range(3):
            a = zero if acc[c] is None else acc[c]
            out.append(self.base[c] * (1.0 + a) if self.mode == "mul" else self.base[c] + a)
        return _stack(out, xp)


class Flat(Texture):
    """One colour everywhere: the hardest surface to follow, since only its outline says where it went."""

    def __init__(self, colour):
        self.c = [float(v) for v in (colour if np.ndim(colour) else (colour, colour, colour))]

    def rgb(self, u, J, t, xp, soft=0.0):
        z = 0.0 * u[0]
        return _stack([z + self.c[0], z + self.c[1], z + self.c[2]], xp)


class Gradient(Texture):
    """A smooth ramp from colour c0 to c1 over `length` pixels along `angle`, centred on the origin: shading with no
    detail to lock on to."""

    def __init__(self, c0, c1, length, angle=0.0):
        self.c0, self.c1 = [float(v) for v in c0], [float(v) for v in c1]
        self.k = (math.cos(angle) / length, math.sin(angle) / length)

    def rgb(self, u, J, t, xp, soft=0.0):
        q = xp.clip(0.5 + self.k[0] * u[0] + self.k[1] * u[1], 0.0, 1.0)
        q = q * q * (3.0 - 2.0 * q)
        return _stack([self.c0[c] + (self.c1[c] - self.c0[c]) * q for c in range(3)], xp)


class Product(Texture):
    def __init__(self, a, b):
        self.a, self.b = a, b

    def rgb(self, u, J, t, xp, soft=0.0):
        return self.a.rgb(u, J, t, xp, soft) * self.b.rgb(u, J, t, xp, soft)


class Sum(Texture):
    def __init__(self, a, b):
        self.a, self.b = a, b

    def rgb(self, u, J, t, xp, soft=0.0):
        return self.a.rgb(u, J, t, xp, soft) + self.b.rgb(u, J, t, xp, soft)


class Fade(Texture):
    """a where w(t) = 0, b where w(t) = 1: a surface whose appearance changes while it does not move."""

    def __init__(self, a, b, w):
        self.a, self.b, self.w = a, b, fn(w)

    def rgb(self, u, J, t, xp, soft=0.0):
        w = float(self.w(t))
        if w <= 0.0:
            return self.a.rgb(u, J, t, xp, soft)
        if w >= 1.0:
            return self.b.rgb(u, J, t, xp, soft)
        return (1.0 - w) * self.a.rgb(u, J, t, xp, soft) + w * self.b.rgb(u, J, t, xp, soft)


class Cloud(Texture):
    """A soft matte in [0, 1]: clip(level + gain * smooth noise). Puffs of smoke, patches of mist, dappled light."""

    def __init__(self, waves, level=0.5, gain=1.5):
        self.waves, self.level, self.gain = waves, level, gain

    def value(self, u, J, t, xp, soft=0.0):
        s = self.waves.sum(u, J, t, xp, soft)
        v = xp.clip(self.level + self.gain * (0.0 * u[0] if s is None else s), 0.0, 1.0)
        return v * v * (3.0 - 2.0 * v)

    def rgb(self, u, J, t, xp, soft=0.0):
        v = self.value(u, J, t, xp, soft)
        return _stack([v, v, v], xp)


# --- makers -------------------------------------------------------------------------------------------------------
def _directions(rs, n, dim):
    if dim == 2:
        a = rs.uniform(0.0, math.pi, n)
        return np.stack([np.cos(a), np.sin(a)], 1)
    v = rs.normal(size=(n, 3))
    return v / np.linalg.norm(v, axis=1, keepdims=True)


def _waves(rs, n, fmin, fmax, slope, rms, dim, wrap, drift):
    f = fmin * (fmax / fmin) ** ((np.arange(n) + rs.uniform(size=n)) / n)
    K = TAU * f[:, None] * _directions(rs, n, dim)
    if wrap is not None:
        for a, period in enumerate(wrap):
            if period:
                K[:, a] = np.round(K[:, a] * period / TAU) * TAU / period
    am = f ** (-slope)
    am = am * (rms / math.sqrt(0.5 * float((am ** 2).sum())))
    ph = rs.uniform(0.0, TAU, n)
    om = rs.normal(size=n) * drift * TAU * f / fmin if drift else None
    return Waves(K, ph, am, om)


def noise(seed, base=(0.2, 0.2, 0.2), contrast=0.8, n=64, fmin=1.0 / 200, fmax=0.40, slope=0.4, chroma=0.05, dim=2,
          wrap=None, drift=0.0):
    """A natural-looking random surface: n plane waves with frequencies spread evenly in octaves from fmin to fmax
    cycles per pixel, random directions and phases, amplitudes falling as frequency ** -slope (0 is equal energy an
    octave, the statistics of photographs). The albedo is base * (1 + s) with s of rms contrast / 3, plus slow
    colour variation of rms `chroma`. dim = 3 fills space (for a Sphere); wrap = (period, None) makes it repeat
    along a coordinate (for a Cylinder); drift makes it boil in place (radians of phase a frame at fmin)."""
    rs = np.random.RandomState(seed)
    groups = [((1.0, 1.0, 1.0), _waves(rs, n, fmin, fmax, slope, contrast / 3.0, dim, wrap, drift))]
    if chroma:
        nc = max(3, n // 5)
        groups.append(((1.0, 0.0, -1.0), _waves(rs, nc, fmin, min(fmax, 6 * fmin), 0.0, chroma, dim, wrap, drift)))
        groups.append(((-0.5, 1.0, -0.5), _waves(rs, nc, fmin, min(fmax, 6 * fmin), 0.0, chroma, dim, wrap, drift)))
    return Spectrum(base, groups, "mul")


def bars(period, angle=0.0, duty=0.5, lo=(0.02, 0.02, 0.02), hi=(0.8, 0.8, 0.8), phase=0.0, zoom=1.5):
    """Hard-edged parallel bars as a Fourier series, so they stay exactly band-limited however they are scaled or
    foreshortened: colour `hi` for a fraction `duty` of each period, `lo` between, varying along the direction at
    `angle`, a `hi` bar centred on `phase`. zoom is the largest magnification they will be seen at."""
    n = int(min(128, max(1, math.ceil(period * zoom / 2.0))))
    i = np.arange(1, n + 1)
    K = (TAU * i / period)[:, None] * np.array([[math.cos(angle), math.sin(angle)]])
    am = 2.0 / (i * math.pi) * np.sin(i * math.pi * duty)
    ph = math.pi / 2.0 - TAU * i * phase / period
    base = [lo[c] + (hi[c] - lo[c]) * duty for c in range(3)]
    return Spectrum(base, [([hi[c] - lo[c] for c in range(3)], Waves(K, ph, am))], "add")


def cloud(seed, scale=80.0, level=0.5, gain=1.5, n=10, drift=0.0, dim=2):
    """A soft random matte with features about `scale` pixels across; `level` is the mean cover."""
    rs = np.random.RandomState(seed)
    return Cloud(_waves(rs, n, 0.25 / scale, 1.0 / scale, 0.5, 1.0 / 3.0, dim, None, drift), level, gain)


def flat(colour):
    return Flat(colour)
