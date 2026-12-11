"""Random scenes for training. sample(index) builds a scene from the same language as the catalogue, and the same
index (with the same seed and size) always builds the same scene, so a training set is a range of whole numbers.

What is drawn: a background (a textured wall, a patterned one, a plain one, a ground under a moving camera, or two
depths) moved as a camera moves it (pan, push, roll, each with a velocity and sometimes acceleration and jerk); then
up to a dozen objects of every outline and filling, each on its own path, some turning, growing, swaying,
see-through, out of focus, or casting light or shade; sometimes a figure, a fence, wires, weather, smoke, a hinged
panel of slats, a ball, a flag; sometimes what the cutting room adds (black bars, a caption at rest); and a camera
with or without an open shutter and grain. Speeds are log-uniform, so most scenes are gentle and a tail of them is
violent.

The catalogue's cases are never drawn: the sampler knows the same ingredients and the same kinds of shot (a big
figure in front of a panning wall, a panel of slats swinging on a hinge), not the same scenes.

Times follow the catalogue: the pair is frames 2 and 3, and paths are written around t = 2.5.

`draw(index, ..., mix)` picks the kind of draw: "any" is `sample` above; "front" is `front`, a narrower draw of the
shot RIFE and its fine-tunes do worst on (something big in front of a wall with a regular pattern under a fast pan,
usually moving against it), for sets that need more of it. A set records its mix (set.json), and everything that
builds its scenes again reads it from there.
"""
import math

import numpy as np

from .cases import kit, people
from .core import TAU, poly, rgb
from .motion import Camera, Move, SmallWarp, spin, waves
from .scene import Layer, Scene
from .shape import Blob, Capsule, Disc, Dots, Ellipse, NoiseMask, Polygon, Rect, Ring, Stripes, Text, checker, grid
from .texture import Flat, Gradient, bars, cloud, noise

MID = kit.MID
NAMES = sorted(kit.COL)
WORDS = ("EXIT", "HOTEL", "NO ENTRY", "TAXI", "OPEN", "24", "CAFE", "STOP", "A113", "PLATFORM 9", "SALE", "WAY OUT")
SALT = 20261210


def _logu(rs, lo, hi):
    return float(math.exp(rs.uniform(math.log(lo), math.log(hi))))


def _dir(rs, level=0.6):
    """A direction: more often near level than not."""
    a = rs.normal(0.0, 0.3) if rs.uniform() < level else rs.uniform(0.0, TAU)
    if rs.uniform() < 0.5:
        a += math.pi
    return math.cos(a), math.sin(a)


def _path(rs, p, top, still=0.1, acc=0.35, jerk=0.15, level=0.6):
    """A point path through p at t = 2.5: a speed up to `top` px a frame, sometimes accelerating, sometimes with
    jerk."""
    sp = 0.0 if rs.uniform() < still else _logu(rs, 0.2, top)
    d = _dir(rs, level)
    v, a, j = (sp * d[0], sp * d[1]), (0.0, 0.0), (0.0, 0.0)
    if rs.uniform() < acc:
        m, e = _logu(rs, 0.05, 0.2 * top + 0.5), _dir(rs, 0.3)
        a = (m * e[0], m * e[1])
    if rs.uniform() < jerk:
        m, e = _logu(rs, 0.03, 0.06 * top + 0.3), _dir(rs, 0.3)
        j = (m * e[0], m * e[1])
    return poly(p, v, a, j, t0=MID)


def _scalar(rs, q, top, still=0.5, acc=0.3, jerk=0.1, lo=None):
    """A scalar path (an angle, a log-scale): value q at t = 2.5, a rate up to `top` either way."""
    r = a = j = 0.0
    lo = lo or top / 100.0
    if rs.uniform() >= still:
        r = _logu(rs, lo, top) * rs.choice([-1.0, 1.0])
        if rs.uniform() < acc:
            a = _logu(rs, lo, 0.4 * top) * rs.choice([-1.0, 1.0])
        if rs.uniform() < jerk:
            j = _logu(rs, lo, 0.2 * top) * rs.choice([-1.0, 1.0])
    return poly(q, r, a, j, t0=MID)


def _sway(rs, path, top=30.0, lo=1.5, fast=4.0):
    """The path with a to-and-fro added."""
    amp, period, ph, (dx, dy) = _logu(rs, lo, top), _logu(rs, fast, 24.0), rs.uniform(0, TAU), _dir(rs, 0.4)
    return lambda t: path(t) + amp * math.sin(TAU * (t - MID) / period + ph) * np.array([dx, dy])


def _colour(rs):
    if rs.uniform() < 0.7:
        return kit.COL[NAMES[rs.randint(len(NAMES))]]
    return rgb(*rs.uniform(0.04, 0.96, 3))


def _texture(rs, colour=None, **kw):
    args = dict(base=colour if colour is not None else _colour(rs), contrast=rs.uniform(0.35, 1.1), fmin=1.0 / _logu(rs, 40.0, 400.0),
                slope=rs.uniform(0.2, 0.8), chroma=rs.uniform(0.0, 0.1))
    args.update(kw)
    return noise(int(rs.randint(1 << 30)), **args)


def _bars(rs):
    lo, hi = sorted((_colour(rs), _colour(rs)), key=lambda c: float(np.sum(c)))
    return bars(_logu(rs, 5.0, 40.0), rs.uniform(0, math.pi), rs.uniform(0.3, 0.7), lo, hi)


def _fill(rs, near=None):
    """What an object is made of. `near` is the background's colour, for objects that hardly differ from it."""
    r = rs.uniform()
    if r < 0.50:
        return _texture(rs)
    if r < 0.70:
        return _colour(rs)
    if r < 0.76:
        return (0.004, 0.004, 0.005)                                                 # a silhouette
    if r < 0.83:
        return Gradient(_colour(rs), _colour(rs), _logu(rs, 40.0, 400.0), rs.uniform(0, TAU))
    if r < 0.92:
        return _bars(rs)
    if near is None:
        return _colour(rs)
    k = rs.uniform(0.85, 1.18)
    return _texture(rs, tuple(float(k * c) for c in near)) if rs.uniform() < 0.5 else tuple(float(k * c) for c in near)


def _shape(rs, R):
    r = rs.uniform()
    if r < 0.36:
        return Blob(R, int(rs.randint(1 << 30)), rough=rs.uniform(0.08, 0.5), squash=_logu(rs, 0.6, 1.6))
    if r < 0.50:
        w, h = R * _logu(rs, 0.6, 2.4), R * _logu(rs, 0.6, 2.4)
        return Rect(w, h, rs.uniform(0.0, 0.3) * min(w, h))
    if r < 0.58:
        return Disc(R)
    if r < 0.65:
        return Ellipse(R * _logu(rs, 0.5, 1.6), R * _logu(rs, 0.5, 1.6))
    if r < 0.73:
        return Capsule(0.0, -R, 0.0, R, max(1.5, R * _logu(rs, 0.06, 0.4)))
    if r < 0.77:
        return Ring(R, max(1.5, R * _logu(rs, 0.06, 0.5)))
    if r < 0.86:
        n = rs.randint(3, 8)
        ang = np.sort(rs.uniform(0, TAU, n))
        return Polygon([(R * q * math.cos(a), R * q * math.sin(a)) for a, q in zip(ang, rs.uniform(0.45, 1.0, n))])
    if r < 0.91:
        return Text(WORDS[rs.randint(len(WORDS))], max(1.2, R / 14.0))
    if r < 0.96:
        return Capsule(-4.0 * R, 0.0, 4.0 * R, 0.0, _logu(rs, 0.6, 2.2))             # a wire
    return Rect(2.2 * R, 2.0 * R) & Stripes(_logu(rs, 6.0, 30.0), rs.uniform(0.25, 0.6), rs.uniform(0, math.pi))


def _pattern(rs):
    r, p = rs.uniform(), _logu(rs, 8.0, 64.0)
    if r < 0.3:
        return grid(p, p * rs.uniform(0.08, 0.3), rs.uniform(0, 0.3) if rs.uniform() < 0.3 else 0.0)
    if r < 0.6:
        return Stripes(p, rs.uniform(0.2, 0.6), rs.choice([0.0, math.pi / 2, rs.uniform(0, math.pi)]))
    if r < 0.8:
        return checker(p)
    return Dots(p, p * rs.uniform(0.15, 0.4), bool(rs.randint(2)))


def draw(index, size=(448, 256), seed=0, attempt=0, mix="any"):
    """The scene of this index in the given mix ("any" or "front")."""
    if mix == "any":
        return sample(index, size, seed, attempt)
    if mix == "front":
        return front(index, size, seed, attempt)
    raise ValueError("no mix called %r" % mix)


def _camera_kw(rs):
    """The camera's shutter, exposure and grain, as `sample` draws them."""
    r = rs.uniform()
    shutter = 0.0 if r < 0.70 else (0.5 if r < 0.92 else rs.uniform(0.2, 1.0))
    kw = dict(shutter=shutter, kmax=24, grain=0.0 if rs.uniform() < 0.55 else _logu(rs, 0.004, 0.04), seed=int(rs.randint(1 << 30)))
    r = rs.uniform()
    if r < 0.06:
        kw["gain"] = rs.uniform(0.4, 1.7)
    elif r < 0.09:
        g0, g1 = rs.uniform(0.5, 1.5), rs.uniform(0.5, 1.5)
        kw["gain"] = lambda t: g0 + (g1 - g0) * min(max((t - 1.0) / 3.0, 0.0), 1.0)
    return kw


def front(index, size=(448, 256), seed=0, attempt=0):
    """Something big in front of a wall with a regular pattern on it, under a fast pan: the kind of shot of the head
    pan, drawn from its ingredients (not the catalogue's scene). The pan runs 3 to 40 px a frame, sometimes speeding
    up or held in the hand; the wall is textured, and most often carries a grid, else stripes, a checker or dots;
    the thing in front (a head and shoulders, a blob, a slab) is most often dark, and moves against the pan, still,
    or across it; up to three small things beside it."""
    rs = np.random.RandomState([seed & 0x7fffffff, index & 0x7fffffff, SALT + 2, attempt])
    W, H = size
    cx, cy, m = W / 2.0, H / 2.0, float(min(W, H))
    sp, d = _logu(rs, 3.0, 40.0), np.array(_dir(rs, 0.8))
    acc = np.array(_dir(rs, 0.5)) * _logu(rs, 0.1, 0.12 * sp + 0.5) if rs.uniform() < 0.3 else np.zeros(2)
    pan = poly((cx, cy), sp * d, acc, t0=MID)
    if rs.uniform() < 0.15:
        pan = _sway(rs, pan, 8.0, 0.3, 3.0)
    cam = Move(pan, _scalar(rs, 0.0, 0.02, still=0.85, lo=0.001), 1.0, (cx, cy))
    base = _colour(rs)
    layers = [Layer(_texture(rs, base), cam, name="wall")]
    r, p = rs.uniform(), _logu(rs, 8.0, 48.0)
    if r < 0.6:
        pat = grid(p, p * rs.uniform(0.06, 0.25), rs.uniform(-0.1, 0.1) if rs.uniform() < 0.2 else 0.0)
    elif r < 0.9:
        pat = _pattern(rs)
    else:
        pat = None
    if pat is not None:
        ink = (0.02, 0.02, 0.025) if rs.uniform() < 0.5 else _colour(rs)
        layers.append(Layer(ink, cam, pat, name="pattern"))
    for i in range(int(rs.choice([0, 1, 2, 3], p=[0.4, 0.3, 0.2, 0.1]))):          # small things on the wall or near it
        R = _logu(rs, 5.0, 0.15 * m)
        mv = Move(_path(rs, (rs.uniform(0, W), rs.uniform(0, H)), 24.0, still=0.2), _scalar(rs, rs.uniform(0, TAU), 0.2, still=0.6))
        layers.append(Layer(_fill(rs, base), cam @ mv if rs.uniform() < 0.6 else mv, _shape(rs, R), name="o%d" % i))
    R = rs.uniform(0.18, 0.45) * m
    r = rs.uniform()
    if r < 0.55:                                                                     # a head, mostly on shoulders
        shape = Blob(R, int(rs.randint(1 << 30)), rough=rs.uniform(0.02, 0.2), squash=_logu(rs, 1.0, 1.35))
        if rs.uniform() < 0.8:
            shape = shape | Ellipse(rs.uniform(1.5, 2.4) * R, rs.uniform(0.8, 1.2) * R).at(0.0, rs.uniform(1.5, 1.9) * R)
    elif r < 0.85:
        shape = Blob(R, int(rs.randint(1 << 30)), rough=rs.uniform(0.05, 0.4), squash=_logu(rs, 0.6, 1.6))
    else:
        shape = Rect(R * _logu(rs, 0.5, 2.0), R * _logu(rs, 1.0, 3.0), rs.uniform(0.0, 0.3) * R)
    r = rs.uniform()
    fill = (0.004, 0.004, 0.005) if r < 0.5 else (_colour(rs) if r < 0.7 else _texture(rs))
    r = rs.uniform()
    if r < 0.6:                                                                      # against the pan
        fv = -d * _logu(rs, 0.3, 16.0)
    elif r < 0.8:
        fv = np.zeros(2)
    else:
        fv = np.array(_dir(rs, 0.3)) * _logu(rs, 0.3, 16.0)
    fa = np.array(_dir(rs, 0.5)) * _logu(rs, 0.05, 1.5) if rs.uniform() < 0.25 else np.zeros(2)
    path = poly((rs.uniform(0.25, 0.75) * W, rs.uniform(0.35, 0.85) * H), fv, fa, t0=MID)
    if rs.uniform() < 0.15:
        path = _sway(rs, path, 6.0)
    kw = {"soft": _logu(rs, 0.8, 4.0)} if rs.uniform() < 0.15 else {}
    layers.append(Layer(fill, Move(path, _scalar(rs, 0.0, 0.03, still=0.7)), shape, name="front", **kw))
    return Scene(layers, size, **_camera_kw(rs))


def sample(index, size=(448, 256), seed=0, attempt=0):
    """The scene of this index. `attempt` draws another scene for the same index (used when one cannot be drawn)."""
    rs = np.random.RandomState([seed & 0x7fffffff, index & 0x7fffffff, SALT, attempt])
    W, H = size
    cx, cy, m = W / 2.0, H / 2.0, float(min(W, H))
    here = lambda: (rs.uniform(-0.08, 1.08) * W, rs.uniform(-0.08, 1.08) * H)        # noqa: E731
    layers = []

    # --- the camera's own motion, which everything in the world shares -------------------------------------------------
    r = rs.uniform()
    pan = _path(rs, (cx, cy), 48.0, still=0.22, level=0.75)
    hand = np.random.RandomState([seed & 0x7fffffff, index & 0x7fffffff, SALT + 1, attempt])
    if hand.uniform() < 0.2:                                                         # held in the hand: it never moves evenly
        pan = _sway(hand, _sway(hand, pan, 8.0, 0.3, 3.0), 8.0, 0.3, 3.0)
    push = _scalar(rs, 0.0, 0.06, still=0.72, lo=0.002)
    roll = _scalar(rs, 0.0, 0.05, still=0.8, lo=0.001)
    cam = Move(pan, roll, lambda t: math.exp(push(t)), (cx, cy))
    base = _colour(rs)
    ride = lambda: cam                                                               # noqa: E731  what the world rides on
    if r < 0.50:
        layers.append(Layer(_texture(rs, base), cam, name="wall"))
    elif r < 0.66:
        layers.append(Layer(_texture(rs, base), cam, name="wall"))
        layers.append(Layer(_colour(rs), cam, _pattern(rs), name="pattern"))
    elif r < 0.73:
        layers.append(Layer(base if rs.uniform() < 0.5 else Gradient(base, _colour(rs), _logu(rs, 200.0, 900.0), rs.uniform(0, TAU)),
                            cam, name="wall"))
    elif r < 0.81:
        layers.append(Layer(base, cam, name="wall"))
        layers.append(Layer(_colour(rs), cam, _pattern(rs), name="pattern"))
    elif r < 0.86:
        layers.append(Layer(_bars(rs), cam, name="wall"))
    elif r < 0.93:
        f = float(W)
        vx, vz = (0.0 if rs.uniform() < 0.4 else rs.normal(0, 8.0)), (0.0 if rs.uniform() < 0.3 else _logu(rs, 2.0, 40.0))
        yaw = _scalar(rs, 0.0, 0.03, still=0.6, lo=0.001)
        c = Camera(size, f, pos=lambda t: (vx * (t - MID), 0.0, vz * (t - MID)), yaw=yaw, pitch=rs.uniform(-0.12, 0.05),
                   roll=_scalar(rs, 0.0, 0.03, still=0.85, lo=0.001))
        layers.append(Layer(Gradient(_colour(rs), _colour(rs), 1.5 * H, math.pi / 2), name="sky"))
        layers.append(Layer(_texture(rs, base, fmin=1.0 / _logu(rs, 200.0, 900.0)), c.ground(_logu(rs, 60.0, 260.0)), name="ground"))
        ride = lambda: c.facing(f * _logu(rs, 0.6, 3.0))                             # noqa: E731  a plane at some depth
    else:                                                                            # two depths: a far wall through holes
        c0 = np.array([cx, cy])
        far = Move(lambda t: c0 + 0.4 * (pan(t) - c0), roll, lambda t: math.exp(0.4 * push(t)), (cx, cy))
        layers.append(Layer(_texture(rs), far, name="far"))
        holes = NoiseMask(int(rs.randint(1 << 30)), _logu(rs, 18.0, 70.0), rs.uniform(-0.6, 0.4))
        layers.append(Layer(_texture(rs, base), cam, holes, name="wall"))

    # --- objects -------------------------------------------------------------------------------------------------------
    count = int(rs.choice([0, 1, 2, 3, 4, 6, 9, 12], p=[0.05, 0.17, 0.22, 0.2, 0.15, 0.11, 0.06, 0.04]))
    for i in range(count):
        R = _logu(rs, 5.0, 0.36 * m)
        path = _path(rs, here(), 64.0, still=0.08, acc=0.4, jerk=0.18)
        if rs.uniform() < 0.12:
            path = _sway(rs, path)
        grow_ = _scalar(rs, 0.0, 0.09, still=0.78, lo=0.004)
        mv = Move(path, _scalar(rs, rs.uniform(0, TAU), 0.35, still=0.58, lo=0.004), lambda t, g=grow_: math.exp(g(t)))
        motion = ride() @ mv if rs.uniform() < 0.7 else mv
        kw, fill, r = {}, _fill(rs, base), rs.uniform()
        if r < 0.05:                                                                 # a shadow or a pool of light
            fill = Flat(rs.uniform(0.25, 0.6) if rs.uniform() < 0.7 else rs.uniform(1.5, 2.4))
            kw.update(mode="gain", soft=_logu(rs, 2.0, 12.0))
        elif r < 0.08:                                                               # a glint or a reflection
            kw.update(mode="add", opacity=rs.uniform(0.25, 0.7), soft=_logu(rs, 0.5, 8.0))
        else:
            if rs.uniform() < 0.07:
                kw["opacity"] = rs.uniform(0.3, 0.85)
            if rs.uniform() < 0.08:
                kw["soft"] = _logu(rs, 0.8, 4.0)
        layers.append(Layer(fill, motion, _shape(rs, R), name="o%d" % i, **kw))

    if rs.uniform() < 0.08:                                                          # something big in front, against the pan
        R = rs.uniform(0.26, 0.5) * m
        back = pan(MID + 0.5) - pan(MID - 0.5)
        sp = float(np.linalg.norm(back))
        d = -back / sp if sp > 0.3 and rs.uniform() < 0.7 else np.array(_dir(rs))
        shape = Blob(R, int(rs.randint(1 << 30)), rough=rs.uniform(0.05, 0.3), squash=_logu(rs, 0.75, 1.4))
        if rs.uniform() < 0.5:                                                       # on shoulders
            shape = shape | Ellipse(rs.uniform(1.4, 2.4) * R, rs.uniform(0.7, 1.1) * R).at(0.0, rs.uniform(1.4, 1.8) * R)
        path = poly((rs.uniform(0.2, 0.8) * W, rs.uniform(0.35, 0.9) * H), _logu(rs, 0.5, 24.0) * d, t0=MID)
        if rs.uniform() < 0.15:
            path = _sway(rs, path, 8.0)
        layers.append(Layer(_fill(rs, base), Move(path, _scalar(rs, 0.0, 0.02, still=0.7)), shape, name="front"))

    # --- now and then, something with more to it -----------------------------------------------------------------------
    if rs.uniform() < 0.10:                                                          # a person walking or running
        s = _logu(rs, 0.35, 1.3) * m / 256.0
        layers += people.walker((rs.uniform(0.15, 0.85) * W, rs.uniform(0.35, 0.7) * H), s=s, period=rs.uniform(12.0, 26.0),
                                phase=rs.uniform(0, TAU), facing=int(rs.choice([-1, 1])), run=bool(rs.uniform() < 0.25),
                                flat=bool(rs.uniform() < 0.6), fill="ink" if rs.uniform() < 0.2 else None,
                                shirt=NAMES[rs.randint(len(NAMES))], legs=NAMES[rs.randint(len(NAMES))], seed=int(rs.randint(1 << 20)),
                                v=None if rs.uniform() < 0.7 else 0.0, name="walker", base=ride() if rs.uniform() < 0.5 else None)
    if rs.uniform() < 0.05:                                                          # a person from the front, arms moving
        s = _logu(rs, 0.35, 1.0) * m / 256.0
        p1, p2 = rs.uniform(5.0, 14.0), rs.uniform(5.0, 14.0)
        root = Move(_path(rs, (rs.uniform(0.2, 0.8) * W, rs.uniform(0.3, 0.6) * H), 10.0), _scalar(rs, 0.0, 0.03, still=0.6))
        layers += people.torso(root, s, flat=bool(rs.uniform() < 0.5), fill="ink" if rs.uniform() < 0.2 else None,
                               left=(lambda t: 0.6 + 0.5 * math.sin(TAU * (t - MID) / p1), lambda t: 0.6 * math.sin(TAU * (t - MID) / p2)),
                               right=(lambda t: 1.4 + 0.9 * math.sin(TAU * (t - MID) / p2 + 1.0), lambda t: 0.4 + 0.7 * math.sin(TAU * (t - MID) / p1)),
                               talk=lambda t: 0.3 + 0.25 * math.sin(TAU * (t - MID) / 3.3), seed=int(rs.randint(1 << 20)))
    if rs.uniform() < 0.03:
        p1 = rs.uniform(5.0, 12.0)
        root = Move(_path(rs, here(), 12.0), _scalar(rs, rs.uniform(-0.5, 0.5), 0.05))
        layers += people.hand(root, lambda t: 0.5 + 0.5 * math.sin(TAU * (t - MID) / p1), 0.2, _logu(rs, 0.4, 1.2) * m / 256.0,
                              flat=bool(rs.uniform() < 0.6))
    if rs.uniform() < 0.06:                                                          # a fence or railings sweeping by
        layers.append(Layer(_fill(rs), Move(_path(rs, (0.0, 0.0), 60.0, still=0.2, level=0.9), rs.uniform(-0.15, 0.15)),
                            Stripes(_logu(rs, 20.0, 160.0), rs.uniform(0.06, 0.4)), soft=0.0 if rs.uniform() < 0.7 else _logu(rs, 1.0, 4.0),
                            name="fence"))
    if rs.uniform() < 0.06:                                                          # leaves in front
        w = SmallWarp(waves((_logu(rs, 1.0, 4.0), _logu(rs, 1.0, 4.0), 0.03, 0.02, rs.uniform(0.5, 1.4), 0.0)))
        layers.append(Layer(_texture(rs, kit.COL["leaf"]), Move(_path(rs, (0.0, 0.0), 14.0)).warp(w),
                            NoiseMask(int(rs.randint(1 << 30)), _logu(rs, 10.0, 40.0), rs.uniform(0.2, 1.0)), name="leaves"))
    if rs.uniform() < 0.05:                                                          # snow, sparks, confetti
        v0, n = np.array(_dir(rs, 0.2)) * _logu(rs, 3.0, 40.0), rs.randint(15, 60)
        tint, big = _colour(rs), _logu(rs, 1.2, 5.0)
        for k in range(n):
            layers.append(Layer(tint, Move(poly(here(), v0 * rs.uniform(0.6, 1.4) + rs.normal(0, 1.5, 2), t0=MID)), Disc(big * rs.uniform(0.6, 1.3)),
                                opacity=rs.uniform(0.5, 1.0), soft=rs.uniform(0.0, 1.5), name="speck%d" % k))
    if rs.uniform() < 0.12:                                                          # a hinged panel of slats, or a door
        c = Camera(size, float(W))
        swing = _logu(rs, 0.03, 0.5) * rs.choice([-1.0, 1.0])
        t_on = rs.uniform(1.0, 3.0)
        open_ = rs.uniform(0.0, 0.6) * rs.choice([-1.0, 1.0])
        ease = lambda q: q * q * (3.0 - 2.0 * q)                                     # noqa: E731
        raw = (lambda t: open_ + swing * (t - MID)) if rs.uniform() < 0.5 else \
            (lambda t: open_ + swing * 3.0 * ease(min(max((t - t_on) / 3.0, 0.0), 1.0)))
        phi = lambda t: min(max(raw(t), -1.4), 1.4)                                  # noqa: E731  it stops before edge-on
        pw, ph_ = rs.uniform(0.25, 0.7) * W, rs.uniform(0.2, 0.6) * H
        px, py = rs.uniform(0.3, 0.7) * W, rs.uniform(0.35, 0.75) * H
        slats = rs.uniform() < 0.7
        if rs.uniform() < 0.6:
            mo, at_ = c.hinged(py, float(W), phi), (px, -ph_ / 2 if rs.uniform() < 0.5 else ph_ / 2)
            face = bars(_logu(rs, 6.0, 28.0), math.pi / 2, 0.5, (0.02, 0.02, 0.025), _colour(rs)) if slats else _texture(rs)
        else:
            mo, at_ = c.swung(px, float(W), phi), (pw / 2 if rs.uniform() < 0.5 else -pw / 2, py)
            face = bars(_logu(rs, 6.0, 28.0), 0.0, 0.5, (0.02, 0.02, 0.025), _colour(rs)) if slats else _texture(rs)
        layers.append(Layer(face, mo, Rect(pw, ph_).at(*at_), name="panel"))
        if rs.uniform() < 0.5:
            layers.append(Layer(_colour(rs), mo, Rect(pw, ph_).at(*at_) - Rect(pw - 12, ph_ - 12).at(*at_), name="rim"))
    if rs.uniform() < 0.04:                                                          # a ball turning as it goes
        rad = _logu(rs, 12.0, 0.3 * m)
        axis = rs.normal(size=3)
        layers += [kit.ball(_path(rs, here(), 30.0), rad, spin(tuple(axis / np.linalg.norm(axis)), _logu(rs, 0.02, 0.4)),
                            _texture(rs, dim=3), shade=bool(rs.uniform() < 0.7))]
    if rs.uniform() < 0.04:                                                          # cloth
        w = SmallWarp(waves((_logu(rs, 2.0, 7.0), _logu(rs, 1.0, 5.0), rs.uniform(0.02, 0.05), rs.uniform(0.0, 0.03), rs.uniform(0.6, 1.6), 0.0),
                            (rs.uniform(0.0, 3.0), _logu(rs, 1.0, 5.0), rs.uniform(-0.03, 0.03), rs.uniform(0.02, 0.05), rs.uniform(0.6, 1.6), 2.0)))
        layers.append(Layer(_fill(rs), Move(_path(rs, here(), 16.0)).warp(w), Rect(rs.uniform(0.2, 0.6) * W, rs.uniform(0.2, 0.6) * H),
                            name="flag"))

    if rs.uniform() < 0.04:                                                          # smoke or mist drifting across
        layers.append(Layer(_colour(rs) if rs.uniform() < 0.4 else kit.COL["paper"], Move(_path(rs, (0.0, 0.0), 16.0)),
                            matte=cloud(int(rs.randint(1 << 30)), _logu(rs, 40.0, 160.0), rs.uniform(0.15, 0.5), rs.uniform(1.2, 2.2)),
                            opacity=rs.uniform(0.3, 0.9), name="smoke"))

    # --- what the cutting room adds, at rest on the screen ---------------------------------------------------------------
    if rs.uniform() < 0.05:                                                          # black bars
        b = rs.uniform(0.06, 0.16)
        if rs.uniform() < 0.75:
            band = Rect(2.0 * W, 2.0 * b * H).at(cx, 0.0) | Rect(2.0 * W, 2.0 * b * H).at(cx, float(H))
        else:
            band = Rect(2.0 * b * W, 2.0 * H).at(0.0, cy) | Rect(2.0 * b * W, 2.0 * H).at(float(W), cy)
        layers.append(Layer((0.0, 0.0, 0.0), None, band, name="bars"))
    if rs.uniform() < 0.06:                                                          # a caption or a logo
        words = [WORDS[rs.randint(len(WORDS))] for _ in range(rs.randint(1, 3))]
        text = Text(words, max(1.2, _logu(rs, 1.3, 3.0) * m / 256.0)).at(rs.uniform(0.3, 0.7) * W, rs.uniform(0.15, 0.88) * H)
        if rs.uniform() < 0.6:
            layers.append(Layer(kit.COL["ink"], None, text.grow(1.5), name="caption-edge"))
        layers.append(Layer(_colour(rs) if rs.uniform() < 0.3 else kit.COL["white"], None, text,
                            opacity=1.0 if rs.uniform() < 0.7 else rs.uniform(0.5, 0.9), name="caption"))

    # --- the camera's shutter, exposure and grain ------------------------------------------------------------------------
    r = rs.uniform()
    shutter = 0.0 if r < 0.70 else (0.5 if r < 0.92 else rs.uniform(0.2, 1.0))
    kw = dict(shutter=shutter, kmax=24, grain=0.0 if rs.uniform() < 0.55 else _logu(rs, 0.004, 0.04), seed=int(rs.randint(1 << 30)))
    r = rs.uniform()
    if r < 0.06:
        kw["gain"] = rs.uniform(0.4, 1.7)
    elif r < 0.09:                                                                   # light that changes across the pair
        g0, g1 = rs.uniform(0.5, 1.5), rs.uniform(0.5, 1.5)
        kw["gain"] = lambda t: g0 + (g1 - g0) * min(max((t - 1.0) / 3.0, 0.0), 1.0)
    return Scene(layers, size, **kw)
