"""Shapes: where a surface exists, as a signed distance in material coordinates (pixels, negative inside).

A shape rides on its layer's material, so it moves, turns and stretches with the surface. Shapes combine with
`|` (union), `&` (intersection), `-` (difference) and `~` (complement), and `.at(...)` places one inside another's
coordinates, which is how composite objects (a face, a grid, a figure) are built from parts.
"""
import math

import numpy as np

from .core import TAU, const_like


def _pos(v, xp):
    return xp.clip(v, 0.0, 1e30)


def _neg(v, xp):
    return xp.clip(v, -1e30, 0.0)


class Shape:
    slack = 1.0          # over 1 where sdf is an estimate, not an exact distance: the anti-aliasing band is widened

    def sdf(self, u, xp):
        raise NotImplementedError

    def bound(self):
        """Radius of a circle about the origin that holds the whole shape; None when it has no end."""
        return None

    def __or__(self, other):
        return Union(self, other)

    def __and__(self, other):
        return Intersect(self, other)

    def __sub__(self, other):
        return Intersect(self, Not(other))

    def __invert__(self):
        return Not(self)

    def at(self, x=0.0, y=0.0, angle=0.0, scale=1.0):
        return Placed(self, x, y, angle, scale)

    def grow(self, d):
        return Grown(self, d)


class Rect(Shape):
    """w x h, centred on the origin, corners rounded by r."""

    def __init__(self, w, h, r=0.0):
        self.hw, self.hh, self.r = w / 2.0, h / 2.0, r

    def sdf(self, u, xp):
        qx = xp.abs(u[0]) - (self.hw - self.r)
        qy = xp.abs(u[1]) - (self.hh - self.r)
        ox, oy = _pos(qx, xp), _pos(qy, xp)
        return xp.sqrt(ox * ox + oy * oy) + _neg(xp.maximum(qx, qy), xp) - self.r

    def bound(self):
        return math.hypot(self.hw, self.hh)


class Disc(Shape):
    def __init__(self, r):
        self.r = r

    def sdf(self, u, xp):
        return xp.sqrt(u[0] * u[0] + u[1] * u[1]) - self.r

    def bound(self):
        return self.r


class Ellipse(Shape):
    slack = 1.5

    def __init__(self, a, b):
        self.a, self.b = a, b

    def sdf(self, u, xp):
        k0 = xp.sqrt((u[0] / self.a) ** 2 + (u[1] / self.b) ** 2)
        k1 = xp.sqrt((u[0] / (self.a * self.a)) ** 2 + (u[1] / (self.b * self.b)) ** 2)
        return k0 * (k0 - 1.0) / xp.clip(k1, 1e-9, 1e30) + (k0 < 1e-9) * (-min(self.a, self.b))

    def bound(self):
        return max(self.a, self.b)


class Capsule(Shape):
    """A segment from (x0, y0) to (x1, y1) thickened by radius r: a limb, a wire, a strand."""

    def __init__(self, x0, y0, x1, y1, r):
        self.a, self.b, self.r = (x0, y0), (x1, y1), r

    def sdf(self, u, xp):
        bx, by = self.b[0] - self.a[0], self.b[1] - self.a[1]
        px, py = u[0] - self.a[0], u[1] - self.a[1]
        h = xp.clip((px * bx + py * by) / (bx * bx + by * by), 0.0, 1.0)
        dx, dy = px - bx * h, py - by * h
        return xp.sqrt(dx * dx + dy * dy) - self.r

    def bound(self):
        return max(math.hypot(*self.a), math.hypot(*self.b)) + self.r


class Ring(Shape):
    """A circle of radius r drawn with a line of width w."""

    def __init__(self, r, w):
        self.r, self.w = r, w

    def sdf(self, u, xp):
        return xp.abs(xp.sqrt(u[0] * u[0] + u[1] * u[1]) - self.r) - self.w / 2.0

    def bound(self):
        return self.r + self.w / 2.0


class Band(Shape):
    """|coordinate[axis]| <= half: an infinite strip."""

    def __init__(self, half, axis=1):
        self.half, self.axis = half, axis

    def sdf(self, u, xp):
        return xp.abs(u[self.axis]) - self.half


class HalfPlane(Shape):
    """Inside where n . u <= d (n is normalised here)."""

    def __init__(self, nx, ny, d=0.0):
        k = math.hypot(nx, ny)
        self.nx, self.ny, self.d = nx / k, ny / k, d / k

    def sdf(self, u, xp):
        return self.nx * u[0] + self.ny * u[1] - self.d


class Blob(Shape):
    """A star-shaped body bounded by a Fourier series in polar form, r(phi) = R (1 + sum a_n cos(n phi + psi_n)),
    with amplitudes rough / n: a 1/f boundary, lobes and ripple at once, the gnarly edge real things have. The
    default harmonics (3, 5, 8, 13, 21, 34) share no factor, so they never add into a regular polygon; give more
    (55, 89) for hair-fine ripple."""
    slack = 1.6

    def __init__(self, R, seed=1, rough=0.36, harmonics=(3, 5, 8, 13, 21, 34), squash=1.0):
        rs = np.random.RandomState(seed)
        self.R, self.squash = R, squash
        self.n = [int(h) for h in harmonics]
        self.a = [rough / h for h in self.n]
        self.psi = [float(p) for p in rs.uniform(0, TAU, len(self.n))]
        self.rmax = R * (1.0 + sum(self.a))

    def sdf(self, u, xp):
        x, y = u[0], u[1] / self.squash
        rho = xp.sqrt(x * x + y * y)
        phi = xp.arctan2(y, x)
        r = 1.0
        dr = 0.0
        for n, a, p in zip(self.n, self.a, self.psi):
            r = r + a * xp.cos(n * phi + p)
            dr = dr - (n * a) * xp.sin(n * phi + p)
        r, dr = self.R * r, self.R * dr
        g = dr / xp.clip(rho, 0.25 * self.R, 1e30)
        return (rho - r) / xp.sqrt(1.0 + g * g) * min(1.0, self.squash)

    def bound(self):
        return self.rmax * max(1.0, self.squash)


class Polygon(Shape):
    """A simple polygon through the given points (exact distance)."""

    def __init__(self, pts):
        self.pts = [(float(a), float(b)) for a, b in pts]

    def sdf(self, u, xp):
        x, y = u[0], u[1]
        pts = self.pts
        d = (x - pts[0][0]) ** 2 + (y - pts[0][1]) ** 2
        s = 1.0 + 0.0 * x
        j = len(pts) - 1
        for i in range(len(pts)):
            ex, ey = pts[j][0] - pts[i][0], pts[j][1] - pts[i][1]
            wx, wy = x - pts[i][0], y - pts[i][1]
            h = xp.clip((wx * ex + wy * ey) / (ex * ex + ey * ey), 0.0, 1.0)
            bx, by = wx - ex * h, wy - ey * h
            d = xp.minimum(d, bx * bx + by * by)
            c1, c2, c3 = y >= pts[i][1], y < pts[j][1], ex * wy > ey * wx
            flip = (c1 & c2 & c3) | (~c1 & ~c2 & ~c3)
            s = xp.where(flip, -s, s)
            j = i
        return s * xp.sqrt(d)

    def bound(self):
        return max(math.hypot(a, b) for a, b in self.pts)


class Stripes(Shape):
    """Parallel bars: width duty * period, repeating every `period` along the direction at `angle`, a bar centred
    on the line through `phase` along that direction."""

    def __init__(self, period, duty=0.5, angle=0.0, phase=0.0):
        self.p, self.hw, self.c, self.s, self.ph = period, duty * period / 2.0, math.cos(angle), math.sin(angle), phase

    def sdf(self, u, xp):
        q = u[0] * self.c + u[1] * self.s - self.ph
        m = xp.remainder(q + self.p / 2.0, self.p) - self.p / 2.0
        return xp.abs(m) - self.hw


class Spokes(Shape):
    """n straight spokes of half-width hw from radius r0 to r1, evenly spaced: a wheel."""

    def __init__(self, n, hw, r0, r1, phase=0.0):
        self.n, self.hw, self.r0, self.r1, self.ph = n, hw, r0, r1, phase

    def sdf(self, u, xp):
        seg = TAU / self.n
        rho = xp.sqrt(u[0] * u[0] + u[1] * u[1])
        m = xp.remainder(xp.arctan2(u[1], u[0]) - self.ph + seg / 2.0, seg) - seg / 2.0
        lx, ly = rho * xp.cos(m), rho * xp.sin(m)
        dx = lx - xp.clip(lx, self.r0, self.r1)
        return xp.sqrt(dx * dx + ly * ly) - self.hw

    def bound(self):
        return self.r1 + self.hw


class Dots(Shape):
    """Discs of radius r on a lattice of the given pitch (square, or hexagonal when hexa is set)."""

    def __init__(self, pitch, r, hexa=False):
        self.px = pitch
        self.py = pitch * math.sqrt(3.0) if hexa else pitch
        self.r, self.hexa = r, hexa

    def _cell(self, x, y, xp):
        mx = xp.remainder(x + self.px / 2.0, self.px) - self.px / 2.0
        my = xp.remainder(y + self.py / 2.0, self.py) - self.py / 2.0
        return xp.sqrt(mx * mx + my * my)

    def sdf(self, u, xp):
        d = self._cell(u[0], u[1], xp)
        if self.hexa:
            d = xp.minimum(d, self._cell(u[0] + self.px / 2.0, u[1] + self.py / 2.0, xp))
        return d - self.r


class NoiseMask(Shape):
    """Inside where a smooth random field exceeds `level` (in units of its rms): irregular clumps and holes,
    foliage against a sky. `scale` is the size of the smallest feature in pixels."""
    slack = 2.5

    def __init__(self, seed, scale=24.0, level=0.0, n=14, spread=4.0):
        rs = np.random.RandomState(seed)
        f = (1.0 / (scale * spread)) * spread ** ((np.arange(n) + rs.uniform(size=n)) / n)
        ang = math.pi * (rs.permutation(n) + rs.uniform(size=n)) / n          # directions spread evenly, in no order
        self.kx = [float(v) for v in TAU * f * np.cos(ang)]
        self.ky = [float(v) for v in TAU * f * np.sin(ang)]
        self.ph = [float(v) for v in rs.uniform(0, TAU, n)]
        self.am = math.sqrt(2.0 / n)
        self.level = level
        self.gmin = 0.35 * TAU * float(np.sqrt(np.mean(f ** 2)))

    def sdf(self, u, xp):
        v = gx = gy = 0.0
        for kx, ky, ph in zip(self.kx, self.ky, self.ph):
            a = kx * u[0] + ky * u[1] + ph
            v = v + xp.sin(a)
            c = xp.cos(a)
            gx, gy = gx + kx * c, gy + ky * c
        v, gx, gy = v * self.am, gx * self.am, gy * self.am
        return (self.level - v) / xp.clip(xp.sqrt(gx * gx + gy * gy), self.gmin, 1e30)


# --- lettering: a 5 x 7 bitmap font, turned into a distance field once -------------------------------------------------
_FONT = {
    "A": "0E11111F111111", "B": "1E11111E11111E", "C": "0E11101010110E", "D": "1E11111111111E", "E": "1F10101E10101F",
    "F": "1F10101E101010", "G": "0E11101711110F", "H": "1111111F111111", "I": "0E04040404040E", "J": "0702020202120C",
    "K": "11121418141211", "L": "1010101010101F", "M": "111B1515111111", "N": "11191513111111", "O": "0E11111111110E",
    "P": "1E11111E101010", "Q": "0E11111115120D", "R": "1E11111E141211", "S": "0F10100E01011E", "T": "1F040404040404",
    "U": "1111111111110E", "V": "11111111110A04", "W": "1111111515 1B11".replace(" ", ""), "X": "11110A040A1111",
    "Y": "11110A04040404", "Z": "1F01020408101F", "0": "0E11131519110E", "1": "040C040404040E", "2": "0E11010204081F",
    "3": "1F02040201110E", "4": "02060A121F0202", "5": "1F101E0101110E", "6": "0608101E11110E", "7": "1F010204080808",
    "8": "0E11110E11110E", "9": "0E11110F01020C", " ": "00000000000000", ".": "00000000000C0C", ",": "000000000C0408",
    "-": "0000001F000000", ":": "000C0C000C0C00", "!": "04040404040004", "'": "04040800000000",
}


def _bitmap(lines):
    rows = []
    width = max(len(s) for s in lines) * 6 - 1
    for li, s in enumerate(lines):
        block = np.zeros((7, width), dtype=bool)
        for ci, ch in enumerate(s.upper()):
            g = _FONT.get(ch, _FONT[" "])
            for r in range(7):
                bits = int(g[2 * r:2 * r + 2], 16)
                for c in range(5):
                    block[r, ci * 6 + c] = bool(bits & (1 << (4 - c)))
        rows.append(block)
        if li < len(lines) - 1:
            rows.append(np.zeros((3, width), dtype=bool))
    return np.concatenate(rows, axis=0)


def _distance_field(mask, up=4, reach=10):
    """Signed distance (in bitmap cells) to the boundary of a boolean bitmap, on a grid `up` times finer, exact out
    to `reach` fine cells and clamped beyond."""
    pad = reach
    m = np.pad(np.repeat(np.repeat(mask, up, axis=0), up, axis=1), pad, mode="constant")
    best = np.full(m.shape, float(reach + 1))
    for dy in range(-reach, reach + 1):
        for dx in range(-reach, reach + 1):
            dist = math.hypot(dx, dy)
            if dist > reach:
                continue
            sh = np.roll(np.roll(m, dy, axis=0), dx, axis=1)
            diff = sh != m
            best = np.where(diff & (dist < best), dist, best)
    sd = (best - 0.5) / up
    return np.where(m, -sd, sd), pad


class Text(Shape):
    """Lines of capitals in a 5 x 7 bitmap font, each font cell `cell` pixels, centred on the origin: credits,
    subtitles, a ticker."""
    slack = 1.6

    def __init__(self, lines, cell=3.0):
        if isinstance(lines, str):
            lines = [lines]
        bm = _bitmap(lines)
        self.cell, self.up = cell, 4
        self.field, self.pad = _distance_field(bm, self.up)
        self.h, self.w = bm.shape
        self._cache = {}

    def sdf(self, u, xp):
        f = const_like(self.field, u[0], xp, self._cache, "f")
        fh, fw = self.field.shape
        gx = (u[0] / self.cell + self.w / 2.0) * self.up + self.pad - 0.5
        gy = (u[1] / self.cell + self.h / 2.0) * self.up + self.pad - 0.5
        gx, gy = xp.clip(gx, 0.0, fw - 1.001), xp.clip(gy, 0.0, fh - 1.001)
        x0, y0 = xp.floor(gx), xp.floor(gy)
        ax, ay = gx - x0, gy - y0
        if xp is np:
            i0, j0 = y0.astype(np.int64), x0.astype(np.int64)
        else:
            i0, j0 = y0.long(), x0.long()
        flat = f.reshape(-1)
        a = flat[i0 * fw + j0]
        b = flat[i0 * fw + j0 + 1]
        c = flat[(i0 + 1) * fw + j0]
        d = flat[(i0 + 1) * fw + j0 + 1]
        v = (a * (1 - ax) + b * ax) * (1 - ay) + (c * (1 - ax) + d * ax) * ay
        return v * self.cell

    def bound(self):
        return 0.5 * self.cell * math.hypot(self.w, self.h) + self.cell


# --- combinators --------------------------------------------------------------------------------------------------
class Union(Shape):
    def __init__(self, *parts):
        self.parts = parts
        self.slack = max(p.slack for p in parts)

    def sdf(self, u, xp):
        d = self.parts[0].sdf(u, xp)
        for p in self.parts[1:]:
            d = xp.minimum(d, p.sdf(u, xp))
        return d

    def bound(self):
        b = [p.bound() for p in self.parts]
        return None if any(v is None for v in b) else max(b)


class Intersect(Shape):
    def __init__(self, *parts):
        self.parts = parts
        self.slack = max(p.slack for p in parts)

    def sdf(self, u, xp):
        d = self.parts[0].sdf(u, xp)
        for p in self.parts[1:]:
            d = xp.maximum(d, p.sdf(u, xp))
        return d

    def bound(self):
        b = [v for v in (p.bound() for p in self.parts) if v is not None]
        return min(b) if b else None


class Not(Shape):
    def __init__(self, part):
        self.part, self.slack = part, part.slack

    def sdf(self, u, xp):
        return -self.part.sdf(u, xp)


class Placed(Shape):
    """A shape moved to (x, y), turned by `angle` and scaled, inside another's coordinates."""

    def __init__(self, part, x=0.0, y=0.0, angle=0.0, scale=1.0):
        self.part, self.x, self.y, self.k, self.slack = part, x, y, scale, part.slack
        self.c, self.s = math.cos(angle), math.sin(angle)

    def sdf(self, u, xp):
        dx, dy = u[0] - self.x, u[1] - self.y
        v = ((dx * self.c + dy * self.s) / self.k, (-dx * self.s + dy * self.c) / self.k)
        return self.part.sdf(v, xp) * self.k

    def bound(self):
        b = self.part.bound()
        return None if b is None else math.hypot(self.x, self.y) + self.k * b


class Grown(Shape):
    def __init__(self, part, d):
        self.part, self.d, self.slack = part, d, part.slack

    def sdf(self, u, xp):
        return self.part.sdf(u, xp) - self.d

    def bound(self):
        b = self.part.bound()
        return None if b is None else b + max(self.d, 0.0)


def checker(size):
    """Squares of the given size, alternately in and out."""
    a, b = Stripes(2 * size, 0.5, 0.0, size / 2.0), Stripes(2 * size, 0.5, math.pi / 2, size / 2.0)
    return (a & b) | (Not(a) & Not(b))


def grid(period, bar, angle=0.0):
    """A lattice of bars `bar` wide every `period`, both ways."""
    return Stripes(period, bar / period, angle) | Stripes(period, bar / period, angle + math.pi / 2)
