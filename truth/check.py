"""Self-tests of the generator: each claim the suite rests on, measured.

    python3 -m truth check

Every test returns (passed, what was measured). They need numpy only and take a few seconds together.
"""
import math

import numpy as np

from . import viz
from .core import NP, TAU, poly, rgb, rot3
from .motion import (Camera, Cylinder, Move, RowShift, SmallWarp, Sphere, Twist, bump, pulse, spin, still, sum_fields,
                     waves)
from .scene import EDGE, SS, Layer, Scene
from .shape import Blob, Disc, HalfPlane, Rect
from .texture import Flat, bars, noise

TESTS = []


def test(f):
    TESTS.append(f)
    return f


def _phi(z):
    return 0.5 * math.erfc(-z / math.sqrt(2.0))


_TAPS = [(k + 0.5) / SS - 0.5 for k in range(SS)]


@test
def edge_profile():
    """A straight edge at any angle, scale, shear and sub-pixel offset is the blurred step seen through the pixel's
    aperture, to the accuracy of the error function; and that aperture is close to a box."""
    worst = box = 0.0
    q = (np.arange(24) + 0.5) / 24 - 0.5
    for ang in (0.0, 0.2, math.pi / 4, 1.1, math.pi / 2, 2.5):
        for off in (0.0, 0.13, 0.5, 0.77):
            for scale, shear in ((1.0, 0.0), ((1.7, 0.6), 0.0), ((0.8, 1.3), 0.4)):
                mv = Move(pos=(8.0 + off, 6.0 + 0.31 * off), angle=ang, scale=scale, shear=shear)
                got = Scene([Layer(Flat(1.0), mv, HalfPlane(1, 0, 0))], size=(16, 12)).linear(0.0)[0]
                n = np.linalg.inv(mv.H(0.0)[:2, :2]).T @ np.array([1.0, 0.0])
                nx, ny = n / np.linalg.norm(n)
                for i in range(2, 10):
                    for j in range(2, 14):
                        d = (j + 0.5 - 8.0 - off) * nx + (i + 0.5 - 6.0 - 0.31 * off) * ny
                        if abs(d) > 1.6:
                            continue
                        ref = np.mean([_phi(-(d + a * nx + b * ny) / EDGE) for a in _TAPS for b in _TAPS])
                        worst = max(worst, abs(ref - got[i, j]))
                        if scale == 1.0 and off == 0.13:
                            ideal = np.mean([_phi(-(d + a * nx + b * ny) / EDGE) for a in q for b in q])
                            box = max(box, abs(ideal - got[i, j]))
    return worst < 2e-6 and box < 0.012, "largest coverage error %.1e; furthest from a box average %.1e" % (worst, box)


@test
def corner_composite():
    """Two outlines crossing inside one pixel: each part of the pixel goes to the right layer."""
    worst = 0.0
    for ex, ey in ((8.3, 6.6), (8.5, 6.5), (7.9, 6.05)):
        back = Layer(Flat((1.0, 0.0, 0.0)), Move(pos=(ex, 0.0)), HalfPlane(1, 0, 0))        # x < ex
        front = Layer(Flat((0.0, 1.0, 0.0)), Move(pos=(0.0, ey)), HalfPlane(0, 1, 0))       # y < ey
        got = Scene([back, front], size=(16, 12), bg=(0, 0, 1)).linear(0.0)
        for i in range(4, 9):
            for j in range(6, 11):
                ax = _box_edge(ex - (j + 0.5))
                ay = _box_edge(ey - (i + 0.5))
                ref = ((1 - ay) * ax, ay, (1 - ay) * (1 - ax))
                worst = max(worst, max(abs(ref[c] - got[c, i, j]) for c in range(3)))
    return worst < 2e-6, "largest share error %.1e" % worst


def _box_edge(d):
    """Share of a pixel inside a blurred edge whose boundary lies d to the right of the pixel centre."""
    return sum(_phi((d - o) / EDGE) for o in _TAPS) / SS


@test
def whole_pixel_shift():
    """Moving everything by whole pixels moves the picture by whole pixels, and changes nothing else."""
    def scene(v):
        return Scene([Layer(noise(3), Move(pos=poly((0, 0), v))),
                      Layer(noise(4, base=rgb(0.6, 0.3, 0.2)), Move(pos=poly((70, 50), v), angle=0.4), Blob(30, 5)),
                      Layer(Flat(0.6), Move(pos=poly((110, 40), v)), Rect(30, 18, 4), soft=1.2)], size=(160, 96))
    a = scene((0, 0)).linear(1.0)
    b = scene((7, -3)).linear(1.0)
    d = float(np.abs(b[:, 0:90, 7:160] - a[:, 3:93, 0:153]).max())
    return d < 1e-9, "largest difference %.1e" % d


@test
def sub_pixel_shift():
    """A texture moved by a fraction of a pixel is exactly the band-limited picture resampled there."""
    W, H = 128, 96
    tex = noise(5, wrap=(W, H), fmin=1.0 / 64)
    a = Scene([Layer(tex)], size=(W, H)).linear(0.0)
    worst = 0.0
    for sx, sy in ((0.37, -0.61), (0.5, 0.5), (-2.25, 1.125)):
        b = Scene([Layer(tex, Move(pos=(sx, sy)))], size=(W, H)).linear(0.0)
        fx, fy = np.fft.fftfreq(W)[None, :], np.fft.fftfreq(H)[:, None]
        ref = np.fft.ifft2(np.fft.fft2(a) * np.exp(-1j * TAU * (fx * sx + fy * sy))).real
        worst = max(worst, float(np.abs(ref - b).max()))
    return worst < 1e-9, "largest difference from the Fourier shift %.1e" % worst


@test
def band_limit():
    """No texture energy at or beyond half a cycle per pixel, at any scale or rotation."""
    W, H = 128, 128
    worst = 0.0
    for scale, ang in ((1.0, 0.0), (0.5, 0.3), (0.23, 1.0), (2.2, 0.7)):
        for tex in (noise(6), bars(9.0, 0.4)):
            f = Scene([Layer(tex, Move(pos=(64, 64), angle=ang, scale=scale))], size=(W, H)).linear(0.0)[1]
            win = np.outer(np.hanning(H), np.hanning(W))
            P = np.abs(np.fft.fft2((f - f.mean()) * win)) ** 2
            fx, fy = np.fft.fftfreq(W)[None, :], np.fft.fftfreq(H)[:, None]
            out = np.hypot(fx, fy) > 0.5 + 2.5 / W
            worst = max(worst, float(P[out].sum() / max(P.sum(), 1e-300)))
    return worst < 1e-6, "largest share of energy beyond the limit %.1e (the window's own leakage)" % worst


def _motions():
    cam = Camera((160, 96), f=180.0, pos=lambda t: (3.0 * t, -1.0 * t, 5.0 * t), yaw=lambda t: 0.02 * t,
                 pitch=lambda t: -0.01 * t, roll=lambda t: 0.03 * t)
    cam0 = Camera((160, 96), f=180.0)
    soft = SmallWarp(sum_fields(waves((5, 3, 0.04, 0.02, 0.7, 0.3), (0, 4, -0.03, 0.05, 1.1, 2.0)),
                                bump((60, 40), 25.0, lambda t: (4.0 * t, -3.0 * t)), pulse((100, 50), 30.0, 0.1)))
    return {
        "move": Move(poly((40, 30), (5, -2), (0.5, 0.2)), lambda t: 0.2 * t, lambda t: (1 + 0.1 * t, 1 - 0.05 * t),
                     (10, 5), lambda t: 0.1 * t),
        "facing": cam.facing(260.0),
        "hinged": cam0.hinged(30.0, 180.0, lambda t: 0.3 * t),
        "swung": cam0.swung(40.0, 180.0, lambda t: -0.25 * t),
        "ground": cam.ground(60.0),
        "cloth": Move(pos=(10, 5), angle=0.1).warp(soft),
        "vortex": still().warp(Twist((80, 48), lambda r, t, xp: 0.2 * t * xp.exp(-(r / 40.0) ** 2))),
        "rows": still().warp(RowShift(lambda y, t, xp: 3.0 * t * xp.sin(y / 20.0))),
        "shimmer": Move(pos=poly((0, 0), (2, 1))).warp(soft, side="screen"),
        "sphere": Sphere(poly((80, 48), (2, 1)), lambda t: 40.0 + 2.0 * t, spin((0.2, 1.0, 0.4), 0.3, 0.5)),
        "cylinder": Cylinder(poly((80, 48), (1, 0)), 35.0, lambda t: 0.3 * t, tilt=0.4),
    }


@test
def round_trip():
    """Every motion's two directions agree: material -> screen undoes screen -> material."""
    rs = np.random.RandomState(1)
    x, y = rs.uniform(10, 150, 4000), rs.uniform(8, 88, 4000)
    worst, where = 0.0, ""
    for name, m in _motions().items():
        for t in (0.0, 1.3, 2.5):
            u, _, valid = m.to_object(t, x, y, np)
            sx, sy, front = m.to_screen(t, u, np)
            ok = np.ones(x.shape, bool) if valid is None else valid
            if front is not None:
                ok = ok & front
            if name in ("sphere", "cylinder"):
                c = m.clip_sdf(t, x, y, np)
                ok = ok & (c < -1.0)
            e = float(np.hypot(sx - x, sy - y)[ok].max())
            if e > worst:
                worst, where = e, "%s at t=%.1f" % (name, t)
    return worst < 1e-7, "largest error %.1e px (%s)" % (worst, where)


@test
def jacobians():
    """Every motion's Jacobian matches the slope of its screen -> material map."""
    rs = np.random.RandomState(2)
    x, y = rs.uniform(10, 150, 2000), rs.uniform(8, 88, 2000)
    h = 1e-4
    worst, where = 0.0, ""
    for name, m in _motions().items():
        t = 1.7
        u, J, valid = m.to_object(t, x, y, np)
        ok = np.ones(x.shape, bool) if valid is None else valid
        if name in ("sphere", "cylinder"):
            ok = ok & (m.clip_sdf(t, x, y, np) < -3.0)
        ok = ok & (np.hypot(u[0], u[1]) < 3000.0)            # stay clear of a plane's horizon
        ux1, ux0 = m.to_object(t, x + h, y, np)[0], m.to_object(t, x - h, y, np)[0]
        uy1, uy0 = m.to_object(t, x, y + h, np)[0], m.to_object(t, x, y - h, np)[0]
        tol = 5e-3 if name in ("cloth", "vortex", "rows", "shimmer") else 1e-5
        for a in range(len(u)):
            for b, (p, q) in enumerate(((ux1, ux0), (uy1, uy0))):
                fd = (p[a] - q[a]) / (2 * h)
                e = float((np.abs(fd - J[a][b]) / (1.0 + np.abs(fd)))[ok].max())
                if e / tol > worst:
                    worst, where = e / tol, "%s: %.1e against %.0e" % (name, e, tol)
    return worst < 1.0, "worst case %s" % where


@test
def flow_carries_the_picture():
    """Where the truth says a point stays visible, the next frame sampled at its new place shows the same thing."""
    S = (240, 144)
    cam = Camera(S, f=260.0, pos=lambda t: (4.0 * t, 0.0, 6.0 * t))
    sph = Sphere(poly((170, 80), (-3, 1)), 30.0, spin((0.1, 1.0, 0.3), 0.15))
    sc = Scene([Layer(noise(1, fmax=0.2), cam.facing(520.0)),
                Layer(noise(2, base=rgb(0.7, 0.4, 0.2), fmax=0.2), Move(poly((80, 70), (6, 2)), lambda t: 0.1 * t,
                      lambda t: 1 + 0.04 * t), Blob(32, 4)),
                Layer(noise(3, base=rgb(0.3, 0.5, 0.7), fmax=0.2, dim=3), sph),
                Layer(noise(4, base=rgb(0.5, 0.6, 0.3), fmax=0.2), Move(pos=(120, 110)).warp(
                    SmallWarp(waves((4, 6, 0.05, 0.02, 0.8, 0.0)))), Rect(90, 40, 6))], size=S)
    a, b = sc.linear(2.0).transpose(1, 2, 0), sc.linear(3.0).transpose(1, 2, 0)
    r = sc.flow(2.0, 3.0)
    err = np.abs(viz.warp(b, r["flow"]) - a).mean(-1)
    own = r["owner"]
    edge = np.zeros(own.shape, bool)
    for dy in (-2, -1, 0, 1, 2):
        for dx in (-2, -1, 0, 1, 2):
            edge |= np.roll(np.roll(own, dy, 0), dx, 1) != own
    good = r["vis"] & ~edge
    seen, hidden = float(err[good].mean()), float(err[~r["vis"] & ~edge].mean())
    return seen < 2e-3 and hidden > 10 * seen, "mean error where visible %.1e, where hidden %.1e" % (seen, hidden)


@test
def there_and_back():
    """Following the truth forward and then backward returns to the start, wherever the point is seen both ways."""
    S = (240, 144)
    sc = Scene([Layer(noise(1), Move(pos=poly((0, 0), (5.0, -2.0)))),
                Layer(noise(2), Move(poly((120, 70), (-8, 3)), lambda t: 0.2 * t, lambda t: 1 + 0.1 * t),
                      Blob(40, 7))], size=S)
    f = sc.flow(2.0, 3.0)
    b = sc.flow(3.0, 2.0)
    xs, ys = np.meshgrid(np.arange(S[0]) + 0.5, np.arange(S[1]) + 0.5)
    x1, y1 = xs + f["flow"][0], ys + f["flow"][1]
    j, i = np.clip(np.floor(x1).astype(int), 0, S[0] - 1), np.clip(np.floor(y1).astype(int), 0, S[1] - 1)
    same = f["vis"] & (b["owner"][i, j] == f["owner"])
    # the backward flow is affine within a layer, so it can be carried from the pixel centre to the landing point
    A = {}
    for L in sc.layers:
        Hm = np.linalg.inv(L.motion.H(3.0)) if True else None
        A[L.index] = (L.motion.H(2.0) @ Hm)[:2]
    worst = 0.0
    for k, M in A.items():
        sel = same & (f["owner"] == k)
        bx = M[0, 0] * x1[sel] + M[0, 1] * y1[sel] + M[0, 2]
        by = M[1, 0] * x1[sel] + M[1, 1] * y1[sel] + M[1, 2]
        worst = max(worst, float(np.hypot(bx - xs[sel], by - ys[sel]).max()))
        cx, cy = j[sel] + 0.5, i[sel] + 0.5
        px = M[0, 0] * cx + M[0, 1] * cy + M[0, 2] - cx
        py = M[1, 0] * cx + M[1, 1] * cy + M[1, 2] - cy
        worst = max(worst, float(np.hypot(px - b["flow"][0][i[sel], j[sel]], py - b["flow"][1][i[sel], j[sel]]).max()))
    return worst < 1e-8, "largest error %.1e px" % worst


@test
def derivatives():
    """Velocity, acceleration and jerk fields match a path whose derivatives are known."""
    v, a, j = np.array([7.0, -3.0]), np.array([1.5, 0.8]), np.array([-0.6, 0.9])
    sc = Scene([Layer(noise(1), Move(pos=poly((0, 0), v, a, j, t0=2.5)))], size=(64, 48))
    k = sc.kinematics(2.0)
    s = 2.0 - 2.5
    ev = float(np.abs(k["velocity"] - (v + a * s + j * s * s / 2)[:, None, None]).max())
    ea = float(np.abs(k["acceleration"] - (a + j * s)[:, None, None]).max())
    ej = float(np.abs(k["jerk"] - j[:, None, None]).max())
    # and a rotation: speed w r, centripetal acceleration w^2 r toward the pivot
    w = 0.3
    sc = Scene([Layer(noise(1), Move(pos=(32, 24), angle=lambda t: w * t, pivot=(32, 24)))], size=(64, 48))
    k = sc.kinematics(1.0)
    xs, ys = np.meshgrid(np.arange(64) + 0.5 - 32, np.arange(48) + 0.5 - 24)
    er = float(np.abs(k["velocity"][0] + w * ys).max() + np.abs(k["velocity"][1] - w * xs).max()
               + np.abs(k["acceleration"][0] + w * w * xs).max() + np.abs(k["acceleration"][1] + w * w * ys).max())
    worst = max(ev, ea, ej, er)
    return worst < 1e-6, "largest error: velocity %.1e, acceleration %.1e, jerk %.1e, rotation %.1e" % (ev, ea, ej, er)


@test
def exposure():
    """A moving edge photographed with an open shutter is the average over the exposure."""
    v, sh = 12.0, 0.5
    sc = Scene([Layer(Flat(1.0), Move(pos=poly((30.3, 0), (v, 0))), HalfPlane(1, 0, 0))], size=(64, 8), shutter=sh)
    got = sc.linear(0.0)[0, 4]
    ref = np.zeros(64)
    n = 4000
    for k in range(n):
        e = 30.3 + v * sh * ((k + 0.5) / n - 0.5)
        ref += np.array([_box_edge(e - (jj + 0.5)) for jj in range(64)])
    worst = float(np.abs(ref / n - got).max())
    return worst < 2.5e-3, "largest error %.1e with %d instants" % (worst, sc.exposure_steps(0.0))


@test
def repeatable():
    """The same scene renders to the same bytes every time."""
    def make():
        return Scene([Layer(noise(1), Move(pos=poly((0, 0), (3.3, 1.1)))),
                      Layer(noise(2), Move(pos=(60, 40), angle=lambda t: 0.3 * t), Blob(25, 3))], size=(120, 80),
                     grain=0.02, seed=5, shutter=0.4)
    a, b = make().frame_u8(1.5), make().frame_u8(1.5)
    return bool((a == b).all()), "%d of %d bytes equal" % (int((a == b).sum()), a.size)


@test
def alternatives():
    """Where a surface looks the same after a slide, a step of its lattice or a turn, an answer that lands on such a
    point scores as right, and an answer that lands anywhere else scores its full distance from the nearest one."""
    from . import score
    from .shape import Spokes, grid
    from .suite import Case
    size, worst = (96, 64), 0.0

    def case(layers, alts):
        return Case("periodic", "_t", lambda: Scene(layers, size=size), "", alts=alts)

    def off(c, d):
        tr = c.scene.flow(2.0, 3.0)["flow"]
        return score.flow_scores(tr + np.array(d, dtype=np.float64)[:, None, None], c)

    c = case([Layer(bars(16.0, 0.0), Move(poly((0.0, 0.0), (6.0, 0.0))), name="bars")], (("slide", (0.0, 1.0), "bars", 16.0),))
    for d, want in (((0.0, 0.0), 0.0), ((-16.0, 0.0), 0.0), ((32.0, 7.0), 0.0), ((3.0, -2.0), 3.0), ((11.0, 0.0), 5.0)):
        r = off(c, d)
        worst = max(worst, abs(r["best"] - want), abs(r["epe"] - math.hypot(*d)))
    m = Move(poly((0.0, 0.0), (3.0, 1.0)))
    c = case([Layer(Flat(0.8), m, name="ground"), Layer(Flat(0.1), m, grid(16.0, 3.0), name="lines")],
             (("lattice", ((16.0, 0.0), (0.0, 16.0)), None),))
    for d, want in (((16.0, -32.0), 0.0), ((5.0, 0.0), 5.0), ((13.0, 16.0), 3.0), ((9.0, 7.0), math.hypot(7.0, 7.0))):
        worst = max(worst, abs(off(c, d)["best"] - want))

    def wheel(rate):
        return Scene([Layer(Flat(0.5), name="wall"),
                      Layer(Flat(0.0), Move((48.0, 32.0), poly(0.0, rate)), Spokes(8, 2.0, 4.0, 28.0), name="wheel")], size=size)

    c = Case("periodic", "_t", lambda: wheel(0.1), "", alts=(("turn", TAU / 8, "wheel"),))
    f = c.scene.flow(2.0, 3.0)
    on = f["owner"] == 1
    for extra, want in ((TAU / 8, 0.0), (-TAU / 4, 0.0)):
        est = wheel(0.1 + extra).flow(2.0, 3.0)["flow"]
        worst = max(worst, float(np.abs(score.alt_errors(c, est, 2.0, 3.0)[0][on] - want).max()))
    slipped = float(np.hypot(*(est - f["flow"]))[on].mean())
    c = case([Layer(noise(3), name="wall"),
              Layer(Flat(2.0), Move(poly((48.0, 32.0), (5.0, 0.0))), Disc(14.0), mode="gain", name="light")], (("layer", "light"),))
    cover = [g["cover"] for g in c.scene.layer_fields(2.0, 3.0) if g["name"] == "light"][0]
    est = np.stack([np.where(cover, 5.0, 0.0), np.zeros(cover.shape)])
    r = score.flow_scores(est, c)
    worst = max(worst, r["best"], abs(r["epe"] - 5.0 * cover.mean()))
    return worst < 1e-6 and slipped > 5.0, "largest departure %.1e over slides, lattice steps, turns and a second layer" % worst


@test
def changes_of_motion():
    """Acceleration and jerk read from motions to neighbouring frames: the exact motions give the exact path's own
    acceleration and jerk, an error in velocity alone leaves both untouched, and an error in acceleration is
    measured as itself."""
    from . import score
    from .suite import Case
    v, a, j = np.array([5.0, -2.0]), np.array([1.5, 0.8]), np.array([-0.6, 0.9])
    c = Case("accel", "_t", lambda: Scene([Layer(noise(1), name="wall"),
                                           Layer(noise(2), Move(poly((48.0, 32.0), v, a, j, t0=2.5)), Disc(20.0), name="disc")],
                                          size=(96, 64)), "")
    sc = c.scene
    f = sc.flows(2.0, [1.0, 3.0, 4.0])
    on = f["owner"] == 1
    k = sc.kinematics(2.0)
    acc, jerk = f["flow"][1] + f["flow"][0], f["flow"][2] - 3.0 * f["flow"][1] - f["flow"][0]
    exact = max(float(np.abs(acc - k["acceleration"])[:, on].max()), float(np.abs(jerk - k["jerk"])[:, on].max()),
                float(np.abs(acc[:, ~on]).max()), float(np.abs(jerk[:, ~on]).max()))
    est = lambda d1, d3, d4: {t: g + np.array(d, dtype=np.float64)[:, None, None]                     # noqa: E731
                              for t, g, d in zip((1.0, 3.0, 4.0), f["flow"], (d1, d3, d4))}
    worst = 0.0
    for e, want in ((est((0, 0), (0, 0), (0, 0)), (0.0, 0.0, 0.0)),
                    (est((-3.0, 1.0), (3.0, -1.0), (6.0, -2.0)), (math.hypot(3.0, 1.0), 0.0, 0.0)),     # a velocity error
                    (est((0.5, 0.0), (0.5, 0.0), (2.0, 0.0)), (0.5, 1.0, 0.0)),                          # an acceleration error
                    (est((0.0, 0.0), (0.0, 0.0), (0.0, 0.75)), (0.0, 0.0, 0.75))):                       # a jerk error
        r = score.kin_scores(e, c)
        worst = max(worst, abs(r["back"] - want[0]), abs(r["accel"] - want[1]), abs(r["jerk"] - want[2]))
    return max(exact, worst) < 1e-6, "largest departure: differences of the exact motions %.1e, known errors %.1e" % (exact, worst)


def run(names=None, out=print):
    failed = 0
    for f in TESTS:
        if names and f.__name__ not in names:
            continue
        try:
            ok, detail = f()
        except Exception as e:                      # a crash is a failure with a reason
            import traceback
            ok, detail = False, "crashed: %s\n%s" % (e, traceback.format_exc())
        failed += 0 if ok else 1
        out("%s  %-26s %s" % ("ok  " if ok else "FAIL", f.__name__, detail))
    return failed
