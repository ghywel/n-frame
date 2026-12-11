"""Motions: the map between a surface's own (material) coordinates and the screen, at every time t.

A motion must be invertible at every t, because the renderer asks "which material point is under this pixel"
(to_object) and the truth asks "where is that material point at another time" (to_screen). Material coordinates are
in pixels at the scene's nominal scale, so a texture frequency means the same thing on every surface.

Small values (matrices, centres, angles) are turned into plain Python floats before they meet a per-pixel array, so
that the same code runs on numpy and on torch.
"""
import math

import numpy as np

from .core import R, S, Sh, T, fn, is_arr, rot3


def _affine(M):
    return abs(M[2, 0]) + abs(M[2, 1]) < 1e-12 * abs(M[2, 2])


def _pt(v):
    return [float(c) for c in v]


class Motion:
    dim = 2          # number of material coordinates

    def to_object(self, t, x, y, xp, jac=True):
        """Screen -> material. Returns (u, J, valid): u a tuple of `dim` arrays shaped like x; J[a][b] = d u_a / d
        screen_b (plain floats for an affine map, arrays otherwise; None when jac is False); valid None or a bool
        array."""
        raise NotImplementedError

    def to_screen(self, t, u, xp):
        """Material -> screen. Returns (x, y, front): front None, or a bool array that is False where the surface
        has turned away from the camera."""
        raise NotImplementedError

    def clip_sdf(self, t, x, y, xp):
        """A silhouette the motion itself imposes (a sphere's disc), as a signed distance in screen pixels."""
        return None

    def bbox(self, t, bound, pad):
        """Screen box (x0, y0, x1, y1) holding everything within `bound` of the material origin, grown by `pad`;
        None when it is not known (then the whole frame is examined)."""
        return None

    def warp(self, bij, side="object"):
        return Warped(self, bij, side)


class Projective(Motion):
    """A plane under a homography H(t), object -> screen. Affine maps (translation, rotation, scale, shear) are the
    special case with a last row of (0, 0, 1) and get a constant Jacobian."""

    def __init__(self, H):
        self.H = H

    def __matmul__(self, other):
        return Projective(lambda t, a=self.H, b=other.H: a(t) @ b(t))

    def to_object(self, t, x, y, xp, jac=True):
        Hi = np.linalg.inv(np.asarray(self.H(t), dtype=np.float64))
        if _affine(Hi):
            a = (Hi[:2] / Hi[2, 2]).tolist()
            u0 = a[0][0] * x + a[0][1] * y + a[0][2]
            u1 = a[1][0] * x + a[1][1] * y + a[1][2]
            return (u0, u1), ((a[0][0], a[0][1]), (a[1][0], a[1][1])), None
        h = Hi.tolist()
        w = h[2][0] * x + h[2][1] * y + h[2][2]
        valid = w > 1e-12
        ws = xp.where(valid, w, 1e-9 + 0.0 * w)
        u0 = (h[0][0] * x + h[0][1] * y + h[0][2]) / ws
        u1 = (h[1][0] * x + h[1][1] * y + h[1][2]) / ws
        if not jac:
            return (u0, u1), None, valid
        J = (((h[0][0] - u0 * h[2][0]) / ws, (h[0][1] - u0 * h[2][1]) / ws),
             ((h[1][0] - u1 * h[2][0]) / ws, (h[1][1] - u1 * h[2][1]) / ws))
        return (u0, u1), J, valid

    def to_screen(self, t, u, xp):
        Hm = np.asarray(self.H(t), dtype=np.float64)
        if _affine(Hm):
            h = (Hm[:2] / Hm[2, 2]).tolist()
            return (h[0][0] * u[0] + h[0][1] * u[1] + h[0][2], h[1][0] * u[0] + h[1][1] * u[1] + h[1][2], None)
        h = Hm.tolist()
        w = h[2][0] * u[0] + h[2][1] * u[1] + h[2][2]
        front = w > 1e-12
        ws = xp.where(front, w, 1.0 + 0.0 * w)
        return ((h[0][0] * u[0] + h[0][1] * u[1] + h[0][2]) / ws,
                (h[1][0] * u[0] + h[1][1] * u[1] + h[1][2]) / ws, front)

    def clip_sdf(self, t, x, y, xp):
        """A plane seen in perspective ends at its horizon: the signed distance to that line."""
        Hi = np.linalg.inv(np.asarray(self.H(t), dtype=np.float64))
        if _affine(Hi):
            return None
        k = 1.0 / math.hypot(Hi[2, 0], Hi[2, 1])
        return -(float(Hi[2, 0] * k) * x + float(Hi[2, 1] * k) * y + float(Hi[2, 2] * k))

    def bbox(self, t, bound, pad):
        if bound is None:
            return None
        Hm = np.asarray(self.H(t), dtype=np.float64)
        if not _affine(Hm):
            return None
        A = Hm[:2] / Hm[2, 2]
        r = bound * float(np.linalg.norm(A[:, :2], 2)) + pad
        return (A[0, 2] - r, A[1, 2] - r, A[0, 2] + r, A[1, 2] + r)


class Move(Projective):
    """The rigid-and-more workhorse: the object's `pivot` point sits at pos(t) on the screen; the object is turned by
    angle(t) (radians, clockwise on screen), scaled by scale(t) (a number or (sx, sy)) and sheared by shear(t), all
    about the pivot. Every argument is a constant or a function of t."""

    def __init__(self, pos=(0.0, 0.0), angle=0.0, scale=1.0, pivot=(0.0, 0.0), shear=0.0):
        pos, angle, scale, shear = fn(pos), fn(angle), fn(scale), fn(shear)
        px, py = pivot

        def H(t):
            m = T(pos(t)) @ R(angle(t)) @ S(scale(t))
            sh = shear(t)
            if sh:
                m = m @ Sh(sh)
            return m @ T(-px, -py)
        super().__init__(H)


def still():
    return Move()


class Camera:
    """A pinhole camera. World axes: x right, y down, z forward (away from the camera). A world unit is one pixel
    at depth z = f0, the focal length at t = 0. yaw > 0 turns the camera right (the scene moves left), pitch > 0
    tilts it up (the scene moves down), roll > 0 turns the picture clockwise."""

    def __init__(self, size=(768, 432), f=800.0, pos=(0.0, 0.0, 0.0), yaw=0.0, pitch=0.0, roll=0.0):
        self.pp = (size[0] / 2.0, size[1] / 2.0)
        self.f, self.pos, self.yaw, self.pitch, self.roll = fn(f), fn(pos), fn(yaw), fn(pitch), fn(roll)
        self.f0 = float(self.f(0.0))

    def K(self, t):
        f = self.f(t)
        return np.array([[f, 0.0, self.pp[0]], [0.0, f, self.pp[1]], [0.0, 0.0, 1.0]])

    def Rc(self, t):
        a, b, c = self.yaw(t), self.pitch(t), self.roll(t)
        ry = np.array([[math.cos(a), 0.0, -math.sin(a)], [0.0, 1.0, 0.0], [math.sin(a), 0.0, math.cos(a)]])
        rx = np.array([[1.0, 0.0, 0.0], [0.0, math.cos(b), math.sin(b)], [0.0, -math.sin(b), math.cos(b)]])
        rz = np.array([[math.cos(c), -math.sin(c), 0.0], [math.sin(c), math.cos(c), 0.0], [0.0, 0.0, 1.0]])
        return rz @ rx @ ry

    def plane(self, origin, e1=(1.0, 0.0, 0.0), e2=(0.0, 1.0, 0.0), inner=None):
        """A plane through `origin` spanned by e1 and e2 (world vectors, each a constant or a function of t); material
        coordinates (a, b) are the world point origin + a e1 + b e2. `inner` moves the material within its plane."""
        origin, e1, e2 = fn(origin), fn(e1), fn(e2)

        def H(t):
            O = np.asarray(origin(t), dtype=np.float64)
            C = np.asarray(self.pos(t), dtype=np.float64)
            M = np.stack([np.asarray(e1(t), dtype=np.float64), np.asarray(e2(t), dtype=np.float64), O - C], axis=1)
            h = self.K(t) @ self.Rc(t) @ M
            return h @ inner.H(t) if inner is not None else h
        return Projective(H)

    def facing(self, z, inner=None):
        """A plane facing the camera at depth z, whose material coordinates equal screen pixels while the camera is
        at rest at the origin: a layer at z = f0 is at unit scale, one at 2 f0 has half the parallax."""
        k = z / self.f0
        return self.plane((-self.pp[0] * k, -self.pp[1] * k, z), (k, 0.0, 0.0), (0.0, k, 0.0), inner)

    def hinged(self, hinge_y, z, phi, inner=None):
        """A panel hinged on the horizontal screen line y = hinge_y at depth z. Material (a, b): a is the screen x at
        rest, b the distance below the hinge (negative above it). phi(t) swings it about the hinge: a point at b > 0
        comes toward the camera for phi > 0; a point at b < 0 comes toward it for phi < 0."""
        phi = fn(phi)
        k = z / self.f0
        yh = (hinge_y - self.pp[1]) * k
        return self.plane((-self.pp[0] * k, yh, z), (k, 0.0, 0.0),
                          lambda t: (0.0, k * math.cos(phi(t)), -k * math.sin(phi(t))), inner)

    def swung(self, hinge_x, z, phi, inner=None):
        """A panel hinged on the vertical screen line x = hinge_x (a door). Material (a, b): a the distance right of
        the hinge, b the screen y at rest. A point at a > 0 comes toward the camera for phi > 0."""
        phi = fn(phi)
        k = z / self.f0
        xh = (hinge_x - self.pp[0]) * k
        return self.plane((xh, -self.pp[1] * k, z), lambda t: (k * math.cos(phi(t)), 0.0, -k * math.sin(phi(t))),
                          (0.0, k, 0.0), inner)

    def ground(self, height, inner=None):
        """A horizontal plane `height` world units below the camera's starting height (a floor; negative for a
        ceiling). Material (a, b): a to the right, b forward, in world units."""
        return self.plane((0.0, height, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), inner)


# --- non-projective motions ------------------------------------------------------------------------------------------
def _mm(A, B):
    """(r x 2) times (2 x 2), entries floats or per-pixel arrays."""
    return tuple((row[0] * B[0][0] + row[1] * B[1][0], row[0] * B[0][1] + row[1] * B[1][1]) for row in A)


def _inv2(F):
    det = F[0][0] * F[1][1] - F[0][1] * F[1][0]
    return ((F[1][1] / det, -F[0][1] / det), (-F[1][0] / det, F[0][0] / det))


def _jac_fwd(bij, q, t, xp, h=0.25):
    """d fwd / d q of a bijection, by central differences over half a pixel."""
    a = bij.fwd((q[0] + h, q[1]), t, xp)
    b = bij.fwd((q[0] - h, q[1]), t, xp)
    c = bij.fwd((q[0], q[1] + h), t, xp)
    d = bij.fwd((q[0], q[1] - h), t, xp)
    k = 1.0 / (2.0 * h)
    return (((a[0] - b[0]) * k, (c[0] - d[0]) * k), ((a[1] - b[1]) * k, (c[1] - d[1]) * k))


class Warped(Motion):
    """A base motion with a bijection of the plane applied on the material side (the surface itself deforms) or on
    the screen side (the picture of the surface is bent: refraction, heat shimmer)."""

    def __init__(self, base, bij, side="object"):
        self.base, self.bij, self.side = base, bij, side
        self.dim = base.dim

    def to_object(self, t, x, y, xp, jac=True):
        if self.side == "object":
            v, Jb, valid = self.base.to_object(t, x, y, xp, jac)
            u = self.bij.inv(v, t, xp)
            if not jac:
                return u, None, valid
            return u, _mm(_inv2(_jac_fwd(self.bij, u, t, xp)), Jb), valid
        q = self.bij.inv((x, y), t, xp)
        u, Jb, valid = self.base.to_object(t, q[0], q[1], xp, jac)
        if not jac:
            return u, None, valid
        return u, _mm(Jb, _inv2(_jac_fwd(self.bij, q, t, xp))), valid

    def to_screen(self, t, u, xp):
        if self.side == "object":
            return self.base.to_screen(t, self.bij.fwd(u, t, xp), xp)
        x, y, front = self.base.to_screen(t, u, xp)
        q = self.bij.fwd((x, y), t, xp)
        return q[0], q[1], front

    def clip_sdf(self, t, x, y, xp):
        return self.base.clip_sdf(t, x, y, xp) if self.side == "object" else None


class SmallWarp:
    """v = u + d(u, t) with |grad d| well under 1: inverted by fixed-point iteration, which gains a factor of the
    gradient bound each step and stops when it no longer moves."""

    def __init__(self, d, iters=80):
        self.d, self.iters = d, iters

    def fwd(self, u, t, xp):
        d = self.d(u, t, xp)
        return (u[0] + d[0], u[1] + d[1])

    def inv(self, v, t, xp):
        if v[0].shape[0] == 0:
            return v
        tol = 1e-10 if "64" in str(v[0].dtype) else 2e-4
        u = v
        for _ in range(self.iters):
            d = self.d(u, t, xp)
            n0, n1 = v[0] - d[0], v[1] - d[1]
            err = float(xp.max(xp.abs(n0 - u[0]) + xp.abs(n1 - u[1])))
            u = (n0, n1)
            if err < tol:
                break
        return u


def waves(*terms):
    """Displacement field: the sum of a sin(k . u - omega t + phase) over terms (ax, ay, kx, ky, omega, phase).
    Keep sum(|a| |k|) under about 0.6."""
    terms = [tuple(float(c) for c in term) for term in terms]

    def d(u, t, xp):
        d0 = d1 = 0.0
        for ax, ay, kx, ky, om, ph in terms:
            s = xp.sin(kx * u[0] + ky * u[1] + (ph - om * t))
            d0 = d0 + ax * s
            d1 = d1 + ay * s
        return d0, d1
    return d


def bump(center, radius, vec_t):
    """A local push: displacement vec(t) exp(-r^2 / 2 radius^2) around `center` (a point, or a function of t for a
    push that travels through the material). Keep |vec| under about radius."""
    vec_t, center = fn(vec_t), fn(center)

    def d(u, t, xp):
        v, (cx, cy) = _pt(vec_t(t)), _pt(center(t))
        e = xp.exp(-((u[0] - cx) ** 2 + (u[1] - cy) ** 2) / (2.0 * radius * radius))
        return v[0] * e, v[1] * e
    return d


def pulse(center, radius, amount_t):
    """Breathing: every point pushed along its ray from `center` by amount(t) r exp(-r^2 / 2 radius^2)."""
    amount_t, center = fn(amount_t), fn(center)

    def d(u, t, xp):
        a, (cx, cy) = float(amount_t(t)), _pt(center(t))
        dx, dy = u[0] - cx, u[1] - cy
        e = a * xp.exp(-(dx * dx + dy * dy) / (2.0 * radius * radius))
        return dx * e, dy * e
    return d


def sum_fields(*ds):
    def d(u, t, xp):
        d0 = d1 = 0.0
        for f in ds:
            a, b = f(u, t, xp)
            d0, d1 = d0 + a, d1 + b
        return d0, d1
    return d


class Twist:
    """Rotation about `center` by an angle theta(r, t) that depends on the distance r from it: a vortex. r does not
    change, so the inverse is the same rotation backwards."""

    def __init__(self, center, theta):
        self.c, self.theta = _pt(center), theta

    def _turn(self, u, t, xp, sign):
        dx, dy = u[0] - self.c[0], u[1] - self.c[1]
        a = sign * self.theta(xp.sqrt(dx * dx + dy * dy), t, xp)
        c, s = xp.cos(a), xp.sin(a)
        return (self.c[0] + c * dx - s * dy, self.c[1] + s * dx + c * dy)

    def fwd(self, u, t, xp):
        return self._turn(u, t, xp, 1.0)

    def inv(self, v, t, xp):
        return self._turn(v, t, xp, -1.0)


class RowShift:
    """x += s(y, t): every row slides along itself at its own speed (a shear flow with no boundary)."""

    def __init__(self, s):
        self.s = s

    def fwd(self, u, t, xp):
        return (u[0] + self.s(u[1], t, xp), u[1])

    def inv(self, v, t, xp):
        return (v[0] - self.s(v[1], t, xp), v[1])


def spin(axis, rate, phase=0.0, then=None):
    """A 3-D rotation path for a Sphere: about `axis` by phase + rate t radians (or by rate(t) when rate is a
    function), applied after the fixed rotation `then`."""
    angle = rate if callable(rate) else (lambda t, _r=rate: phase + _r * t)

    def f(t):
        m = rot3(axis, angle(t))
        return m @ then if then is not None else m
    return f


class Sphere(Motion):
    """A ball seen orthographically: centre(t) on screen, radius(t) in pixels, and rot(t) a 3x3 rotation taking body
    axes to view axes (x right, y down, z toward the viewer). Material coordinates are the body-frame point on a
    sphere of the radius at t = 0, in pixels, so a 3-D texture has the same scale as a flat one."""
    dim = 3

    def __init__(self, center, radius, rot):
        self.center, self.radius, self.rot = fn(center), fn(radius), fn(rot)
        self.r0 = float(self.radius(0.0))

    def _state(self, t):
        return _pt(self.center(t)), float(self.radius(t)), np.asarray(self.rot(t), dtype=np.float64).tolist()

    def to_object(self, t, x, y, xp, jac=True):
        c, r, m = self._state(t)
        nx, ny = (x - c[0]) / r, (y - c[1]) / r
        rr = nx * nx + ny * ny
        valid = rr < 1.0
        nz = xp.sqrt(xp.clip(1.0 - rr, 1e-4, 1.0))
        s = self.r0
        u = tuple(s * (m[0][a] * nx + m[1][a] * ny + m[2][a] * nz) for a in range(3))
        if not jac:
            return u, None, valid
        k = s / r
        J = tuple((k * (m[0][a] - m[2][a] * nx / nz), k * (m[1][a] - m[2][a] * ny / nz)) for a in range(3))
        return u, J, valid

    def to_screen(self, t, u, xp):
        c, r, m = self._state(t)
        k = r / self.r0
        x = c[0] + k * (m[0][0] * u[0] + m[0][1] * u[1] + m[0][2] * u[2])
        y = c[1] + k * (m[1][0] * u[0] + m[1][1] * u[1] + m[1][2] * u[2])
        front = (m[2][0] * u[0] + m[2][1] * u[1] + m[2][2] * u[2]) > 0.0
        return x, y, front

    def clip_sdf(self, t, x, y, xp):
        c, r, _ = self._state(t)
        return xp.sqrt((x - c[0]) ** 2 + (y - c[1]) ** 2) - r

    def bbox(self, t, bound, pad):
        c, r, _ = self._state(t)
        return (c[0] - r - pad, c[1] - r - pad, c[0] + r + pad, c[1] + r + pad)

    def normal(self, t, x, y, xp):
        """The view-space surface normal at each screen point (for shading)."""
        c, r, _ = self._state(t)
        nx, ny = (x - c[0]) / r, (y - c[1]) / r
        nz = xp.sqrt(xp.clip(1.0 - nx * nx - ny * ny, 0.0, 1.0))
        return nx, ny, nz


class Cylinder(Motion):
    """A cylinder seen orthographically from the side: centre(t) on screen, radius in pixels, its axis tilted by
    `tilt` from the screen's vertical, turning by spin(t) radians (the near surface moves toward +across for a
    growing spin). Material coordinates: (arc length round the axis, distance along the axis), in pixels; a texture
    on it must repeat every 2 pi radius along the first."""

    def __init__(self, center, radius, spin, tilt=0.0):
        self.center, self.spin = fn(center), fn(spin)
        self.r, self.ct, self.st = float(radius), math.cos(tilt), math.sin(tilt)

    def _ab(self, t, x, y):
        c = _pt(self.center(t))
        dx, dy = x - c[0], y - c[1]
        return dx * self.ct + dy * self.st, dy * self.ct - dx * self.st

    def to_object(self, t, x, y, xp, jac=True):
        a, b = self._ab(t, x, y)
        q = a / self.r
        valid = xp.abs(q) < 1.0
        qc = xp.clip(q, -0.99995, 0.99995)
        u0 = self.r * (xp.arcsin(qc) - float(self.spin(t)))
        if not jac:
            return (u0, b), None, valid
        g = 1.0 / xp.sqrt(1.0 - qc * qc)
        return (u0, b), ((g * self.ct, g * self.st), (-self.st, self.ct)), valid

    def to_screen(self, t, u, xp):
        c = _pt(self.center(t))
        th = u[0] / self.r + float(self.spin(t))
        a = self.r * xp.sin(th)
        return (c[0] + a * self.ct - u[1] * self.st, c[1] + a * self.st + u[1] * self.ct, xp.cos(th) > 0.0)

    def clip_sdf(self, t, x, y, xp):
        a, _ = self._ab(t, x, y)
        return xp.abs(a) - self.r


def is_similarity(J):
    """True when a constant 2 x 2 Jacobian is a rotation times a uniform scale (one scale serves every direction)."""
    if len(J) != 2 or any(is_arr(e) for row in J for e in row):
        return False
    (a, b), (c, d) = J
    s = math.sqrt(abs(a * d - b * c)) + 1e-30
    return (abs(a - d) < 1e-9 * s and abs(b + c) < 1e-9 * s) or (abs(a + d) < 1e-9 * s and abs(b - c) < 1e-9 * s)
