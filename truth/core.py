"""Array helpers, the edge profile, the transfer function, time paths and 2-D transforms.

Everything a scene is made of is a function of continuous time t, in units of source frames: frame k is the scene at
t = k. Big arrays (one value per pixel) go through `xp`, which is numpy for the reference suite and torch for the
training generator; everything small (a path's value, a 3x3 matrix) is plain Python or numpy float64.

Conventions:
    screen      x right, y down, in pixels; pixel (row i, column j) has its centre at (j + 0.5, i + 0.5)
    flow        (dx, dy) in pixels, indexed [row, column]
    colour      linear light inside the renderer, sRGB-encoded [0, 1] in every frame it returns
"""
import math

import numpy as np

PI = math.pi
TAU = 2.0 * math.pi
SQ2 = math.sqrt(2.0)


def get_xp(a):
    """numpy for numpy arrays, torch for tensors."""
    if isinstance(a, (np.ndarray, np.generic, float, int)):
        return np
    import torch
    return torch


def is_arr(v):
    return hasattr(v, "shape") and len(v.shape) > 0


def take(v, m):
    """v[m] for an array, v itself for a scalar: per-pixel quantities are either."""
    return v[m] if is_arr(v) else v


def zeros(shape, ref, xp):
    if xp is np:
        return np.zeros(shape, dtype=ref.dtype)
    return xp.zeros(shape, dtype=ref.dtype, device=ref.device)


def ones(shape, ref, xp):
    if xp is np:
        return np.ones(shape, dtype=ref.dtype)
    return xp.ones(shape, dtype=ref.dtype, device=ref.device)


def const_like(arr, ref, xp, cache=None, key=None):
    """A numpy constant as an array of ref's backend (cached per device for torch)."""
    if xp is np:
        return arr
    if cache is not None:
        k = (key, str(ref.device), str(ref.dtype))
        if k not in cache:
            cache[k] = xp.as_tensor(np.asarray(arr), dtype=ref.dtype, device=ref.device)
        return cache[k]
    return xp.as_tensor(np.asarray(arr), dtype=ref.dtype, device=ref.device)


def to_numpy(a):
    if isinstance(a, np.ndarray):
        return a
    return a.detach().cpu().numpy()


def _exp(v, xp):
    return xp.exp(v) if is_arr(v) else math.exp(v)


def _sqrt(v, xp):
    return xp.sqrt(v) if is_arr(v) else math.sqrt(v)


class Backend:
    """Where the big arrays live: numpy float64 for the reference suite, torch (any device, float32 by default) for
    the training generator. Everything the renderer needs beyond elementwise maths goes through here."""

    def __init__(self, xp=np, dtype=None, device=None):
        self.xp, self.is_np = xp, xp is np
        if self.is_np:
            self.dtype, self.device = dtype or np.float64, None
        else:
            self.dtype, self.device = dtype or xp.float32, device or "cpu"
        self._memo = {}

    def arr(self, a):
        if self.is_np:
            return np.asarray(a, dtype=self.dtype)
        return self.xp.as_tensor(np.asarray(a, dtype=np.float64), dtype=self.dtype, device=self.device)

    def full(self, shape, v=0.0):
        if self.is_np:
            return np.full(shape, v, dtype=self.dtype)
        return self.xp.full(shape, v, dtype=self.dtype, device=self.device)

    def bools(self, n, v):
        if self.is_np:
            return np.full(n, v, dtype=bool)
        return self.xp.full((n,), v, dtype=self.xp.bool, device=self.device)

    def ints(self, n, v):
        if self.is_np:
            return np.full(n, v, dtype=np.int64)
        return self.xp.full((n,), v, dtype=self.xp.int64, device=self.device)

    def nz(self, mask):
        """Indices where a 1-D mask is set."""
        if self.is_np:
            return np.flatnonzero(mask)
        return self.xp.nonzero(mask)[:, 0]

    def cat(self, parts, axis=0):
        if self.is_np:
            return np.concatenate(parts, axis)
        return self.xp.cat(parts, axis)

    def stack(self, parts):
        return np.stack(parts, 0) if self.is_np else self.xp.stack(parts, 0)

    def idx(self, n):
        """0 .. n-1 as an index array."""
        k = ("idx", n)
        if k not in self._memo:
            self._memo[k] = np.arange(n, dtype=np.int64) if self.is_np else self.xp.arange(n, device=self.device)
        return self._memo[k]

    def rect(self, i0, i1, j0, j1, W):
        """Flat indices of the pixels in rows i0..i1-1, columns j0..j1-1 of an image W wide."""
        if self.is_np:
            return (np.arange(i0, i1, dtype=np.int64)[:, None] * W + np.arange(j0, j1, dtype=np.int64)).reshape(-1)
        t = self.xp
        return (t.arange(i0, i1, device=self.device)[:, None] * W + t.arange(j0, j1, device=self.device)).reshape(-1)

    def grid(self, W, H):
        """Pixel centres of a W x H image, flattened row by row: x (N,), y (N,)."""
        k = ("grid", W, H)
        if k not in self._memo:
            xs, ys = np.meshgrid(np.arange(W) + 0.5, np.arange(H) + 0.5)
            self._memo[k] = (self.arr(xs.reshape(-1)), self.arr(ys.reshape(-1)))
        return self._memo[k]

    def offsets(self, S):
        """The S x S sample positions inside a pixel, relative to its centre."""
        k = ("off", S)
        if k not in self._memo:
            o = (np.arange(S) + 0.5) / S - 0.5
            ox, oy = np.meshgrid(o, o)
            self._memo[k] = (self.arr(ox.reshape(-1)), self.arr(oy.reshape(-1)))
        return self._memo[k]

    def host(self, a):
        return to_numpy(a)

    @staticmethod
    def count(a):
        return int(a.shape[0])


NP = Backend()


# --- the edge profile ---------------------------------------------------------------------------------------------
def erfc(x, xp):
    """Complementary error function, Abramowitz and Stegun 7.1.26 (absolute error under 1.5e-7). Written out so
    that numpy and torch give the same edge."""
    ax = xp.abs(x)
    t = 1.0 / (1.0 + 0.3275911 * ax)
    y = t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429))))
    y = y * xp.exp(-ax * ax)
    return xp.where(x >= 0, y, 2.0 - y)


def ramp(sd_px, sigma, xp):
    """Coverage of an edge at signed distance sd_px (negative inside), seen through a Gaussian of width sigma."""
    return 0.5 * erfc(sd_px / (SQ2 * sigma), xp)


# --- transfer function --------------------------------------------------------------------------------------------
def srgb_encode(x, xp):
    x = xp.clip(x, 0.0, 1.0)
    return xp.where(x <= 0.0031308, 12.92 * x, 1.055 * x ** (1.0 / 2.4) - 0.055)


def srgb_decode(v):
    v = np.asarray(v, dtype=np.float64)
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def rgb(r, g=None, b=None):
    """A colour given as sRGB-encoded values in [0, 1] (what it looks like), returned in linear light."""
    if g is None:
        g = b = r
    return srgb_decode([r, g, b])


def gray(v):
    return rgb(v, v, v)


# --- time paths ---------------------------------------------------------------------------------------------------
def fn(v):
    """A constant or a callable of t, as a callable of t."""
    return v if callable(v) else (lambda t, _v=v: _v)


def vec(*c):
    return np.asarray(c, dtype=np.float64)


def poly(p0, v=0.0, a=0.0, j=0.0, t0=0.0):
    """p0 + v s + a s^2 / 2 + j s^3 / 6 with s = t - t0: position, velocity, acceleration and jerk at t0.
    Scalars or vectors."""
    p0, v, a, j = (np.asarray(q, dtype=np.float64) for q in (p0, v, a, j))

    def f(t):
        s = t - t0
        r = p0 + v * s + a * (s * s / 2.0) + j * (s * s * s / 6.0)
        return float(r) if r.ndim == 0 else r
    return f


def sine(amp, period, phase=0.0, mean=0.0):
    """mean + amp sin(2 pi t / period + phase)."""
    amp, mean = np.asarray(amp, dtype=np.float64), np.asarray(mean, dtype=np.float64)

    def f(t):
        r = mean + amp * math.sin(TAU * t / period + phase)
        return float(r) if r.ndim == 0 else r
    return f


def add(*fs):
    fs = [fn(f) for f in fs]
    return lambda t: sum(f(t) for f in fs[1:]) + fs[0](t)


def piecewise(*segments):
    """piecewise((t1, f1), (t2, f2), ..., f_last): f1 for t < t1, f2 for t1 <= t < t2, ..., f_last after."""
    *segs, last = segments
    segs = [(tb, fn(f)) for tb, f in segs]
    last = fn(last)

    def f(t):
        for tb, g in segs:
            if t < tb:
                return g(t)
        return last(t)
    return f


def hold(f, n=2, phase=0.0):
    """f sampled and held for n frames: animation on twos is hold(f, 2)."""
    f = fn(f)
    return lambda t: f(math.floor((t - phase) / n + 1e-9) * n + phase)


def smoothstep(t0, t1, a, b):
    """a before t0, b after t1, a cubic ease between."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)

    def f(t):
        s = min(max((t - t0) / (t1 - t0), 0.0), 1.0)
        r = a + (b - a) * (s * s * (3.0 - 2.0 * s))
        return float(r) if r.ndim == 0 else r
    return f


def shake(seed, rms, periods=(9.7, 5.3, 3.1), falloff=0.6):
    """A handheld camera's wander: a 2-vector, the sum of sinusoids of the given periods (frames) with random
    phases, the shorter ones weaker; rms in pixels per axis."""
    rs = np.random.RandomState(seed)
    ph = rs.uniform(0, TAU, (2, len(periods)))
    am = np.array([falloff ** i for i in range(len(periods))])
    am = am * (rms / math.sqrt(0.5 * float((am ** 2).sum())))

    def f(t):
        return np.array([sum(am[i] * math.sin(TAU * t / periods[i] + ph[ax, i]) for i in range(len(periods)))
                         for ax in range(2)])
    return f


# --- 2-D transforms as 3x3 matrices (object -> screen) --------------------------------------------------------------
def T(x, y=None):
    if y is None:
        x, y = x
    return np.array([[1.0, 0.0, x], [0.0, 1.0, y], [0.0, 0.0, 1.0]])


def R(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0.0], [s, c, 0.0], [0.0, 0.0, 1.0]])


def S(sx, sy=None):
    if sy is None:
        if np.ndim(sx) > 0:
            sx, sy = sx
        else:
            sy = sx
    return np.array([[sx, 0.0, 0.0], [0.0, sy, 0.0], [0.0, 0.0, 1.0]])


def Sh(kx, ky=0.0):
    return np.array([[1.0, kx, 0.0], [ky, 1.0, 0.0], [0.0, 0.0, 1.0]])


def rot3(axis, angle):
    """3x3 rotation about an axis (Rodrigues)."""
    ax = np.asarray(axis, dtype=np.float64)
    ax = ax / np.linalg.norm(ax)
    K = np.array([[0.0, -ax[2], ax[1]], [ax[2], 0.0, -ax[0]], [-ax[1], ax[0], 0.0]])
    return np.eye(3) + math.sin(angle) * K + (1.0 - math.cos(angle)) * (K @ K)
