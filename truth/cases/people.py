"""People, built from parts on chains of joints: a head-and-shoulders outline, a face, a front-view torso with arms,
a side-view walker, a hand. Every part is its own layer riding its own motion, so the truth knows each one."""
from .kit import *


def tone(c, k):
    """A colour made darker (k < 1) or lighter."""
    return tuple(float(k * v) for v in col(c))


def bust(s=1.0, seed=None):
    """Head and shoulders as one outline, the origin at the chin. With a seed the head has a ragged, hair-like edge."""
    if seed is None:
        head = Ellipse(60 * s, 76 * s).at(0, -72 * s)
    else:
        head = Blob(70 * s, seed, rough=0.16, harmonics=(3, 5, 8, 13, 21, 34, 55), squash=1.2).at(0, -72 * s)
    return head | Rect(58 * s, 70 * s, 14 * s).at(0, 12 * s) | Ellipse(185 * s, 110 * s).at(0, 150 * s)


def face(m, s=1.0, flat=False, gaze=(0.0, 0.0), blink=0.0, talk=0.12, brow=0.0, turn=0.0, hair="wood", skin="skin",
         seed=1, name="face"):
    """A face riding on the motion m, the origin at the centre of the head (120 x 152 px at s = 1).

    gaze    where the eyes look, (x, y) each -1 to 1      blink   0 open to 1 shut
    talk    how far the mouth is open, 0 to 1              brow    0 at rest, 1 raised
    turn    the head turned away, -1 to 1: the features slide across the head and narrow
    Each a constant or a function of t."""
    gaze, blink, talk, brow, turn = fn(gaze), fn(blink), fn(talk), fn(brow), fn(turn)
    f = m @ Move(lambda t: (20.0 * s * turn(t), 0.0), 0.0, lambda t: (1.0 - 0.2 * abs(turn(t)), 1.0))
    hair_fill = col(hair) if flat else tex(seed + 41, hair, contrast=0.6, fmin=1.0 / 30)
    out = []

    def part(fill, motion, shape, nm, **kw):
        out.append(Layer(fill, motion, shape, name=name + "-" + nm, **kw))

    part(hair_fill, m, Blob(86 * s, seed + 3, rough=0.14, squash=1.12).at(0, -14 * s), "hair")
    for sx, nm in ((-1, "ear-l"), (1, "ear-r")):
        part(tone(skin, 0.8), m, Ellipse(11 * s, 19 * s).at(sx * 60 * s, 2 * s), nm)
    part(col(skin) if flat else tex(seed + 40, skin, contrast=0.22, fmin=1.0 / 60), m, Ellipse(60 * s, 76 * s), "head")
    part(hair_fill, m, Ellipse(63 * s, 44 * s).at(0, -50 * s) - Ellipse(66 * s, 52 * s).at(0, 2 * s), "fringe")
    for sx, nm in ((-1, "l"), (1, "r")):
        ex, ey = sx * 24 * s, -8 * s
        eye = Ellipse(13 * s, 7.5 * s).at(ex, ey)
        part(col("white"), f, eye, "eye-" + nm)
        iris = f @ Move(lambda t, ex=ex, ey=ey: (ex + 5.0 * s * gaze(t)[0], ey + 3.0 * s * gaze(t)[1]))
        part(col("teal"), iris, Disc(6.0 * s), "iris-" + nm, clips=[(eye, f)])
        part(col("ink"), iris, Disc(2.8 * s), "pupil-" + nm, clips=[(eye, f)])
        lid = f @ Move(lambda t, ex=ex, ey=ey: (ex, ey - 19.0 * s + 17.0 * s * blink(t)))
        part(tone(skin, 0.86), lid, Rect(32 * s, 22 * s), "lid-" + nm, clips=[(eye.grow(1.5 * s), f)])
        part(col("ink") if flat else tone(hair, 0.6),
             f @ Move(lambda t, ex=ex, ey=ey: (ex, ey - 17.0 * s - 5.0 * s * brow(t))),
             Capsule(-11 * s, 1.5 * s * sx, 11 * s, -1.5 * s * sx, 2.2 * s), "brow-" + nm)
    part(tone(skin, 0.78), f, Capsule(0, -4 * s, 0, 16 * s, 3.2 * s) | Ellipse(8 * s, 4 * s).at(0, 18 * s), "nose")
    part(tone("red", 0.8), f @ Move((0.0, 40.0 * s), 0.0, lambda t: (1.0 - 0.15 * talk(t), 0.45 + 1.1 * talk(t))),
         Ellipse(19 * s, 9 * s), "lips")
    part(col("ink"), f @ Move((0.0, 40.0 * s), 0.0, lambda t: (1.0 - 0.15 * talk(t), 0.12 + 1.2 * talk(t))),
         Ellipse(14 * s, 6.5 * s), "mouth")
    return out


def torso(root, s=1.0, flat=False, fill=None, shirt="denim", left=(0.12, 0.10), right=(0.12, 0.10), tilt=0.0,
          breathe=0.0, seed=1, name="torso", **face_kw):
    """A front view of a person from the hips up, riding on `root` (the origin midway between the shoulders).

    left, right   each arm as (shoulder, elbow) angles, constants or functions of t: 0 hangs straight down, a
                  positive shoulder angle lifts the arm outward, a positive elbow angle bends the forearm the same way
    tilt          the head's tilt about the neck          breathe   the chest's swell, a fraction of its size
    fill          one colour for every part: a silhouette (no face)"""
    br, tilt = fn(breathe), fn(tilt)

    def mat(c, k, **kw):
        if fill is not None:
            return col(fill)
        return col(c) if flat else tex(seed + k, c, **kw)

    def arm(side, pose, nm):
        sh, el = fn(pose[0]), fn(pose[1])
        up = root @ Move((side * 62.0 * s, 8.0 * s), lambda t: -side * sh(t))
        lo = up @ Move((0.0, 78.0 * s), lambda t: -side * el(t))
        return ([Layer(mat(shirt, 5, fmin=1.0 / 40), up, Capsule(0, 0, 0, 78 * s, 19 * s), name=name + "-upper-" + nm)],
                [Layer(mat("skin", 6, contrast=0.22, fmin=1.0 / 60), lo,
                       Capsule(0, 0, 0, 66 * s, 13 * s) | Disc(17 * s).at(0, 74 * s), name=name + "-fore-" + nm)])

    (ul, fl), (ur, fr) = arm(-1, left, "l"), arm(1, right, "r")
    trunk = root @ Move((0.0, 0.0), 0.0, lambda t: (1.0 + 0.6 * br(t), 1.0 + br(t)))
    head = root @ Move((0.0, -40.0 * s), tilt, 1.0, (0.0, 43.0 * s))
    out = ul + ur
    out.append(Layer(mat(shirt, 4, fmin=1.0 / 40), trunk, Rect(132 * s, 300 * s, 46 * s).at(0, 142 * s), name=name + "-trunk"))
    out.append(Layer(col(fill) if fill is not None else tone("skin", 0.85), root, Rect(40 * s, 50 * s, 10 * s).at(0, -22 * s),
                     name=name + "-neck"))
    if fill is not None:
        out.append(Layer(col(fill), head, Blob(53 * s, seed + 3, rough=0.14, squash=1.12).at(0, -9 * s) | Ellipse(37 * s, 47 * s),
                         name=name + "-head"))
    else:
        out += face(head, 0.62 * s, flat=flat, seed=seed, name=name + "-face", **face_kw)
    return out + fl + fr


def walker(p, v=None, period=20.0, phase=0.0, s=1.0, facing=1, run=False, flat=True, fill=None, shirt="red",
           legs="navy", seed=1, name="walker", base=None):
    """A side view of a person walking (or running): fourteen parts on chains from the hip. p is the hip at t = 2.5,
    `facing` +1 for walking right and -1 for left, `period` the frames in one full stride cycle. Without v the speed
    is the one that plants the standing foot on the ground. `base` is a motion the whole figure rides on (a plane in
    front of a moving camera)."""
    w = TAU / period
    A, K, AA, EL, lean = (0.80, 1.7, 1.0, 0.9, 0.28) if run else (0.46, 0.95, 0.45, 0.3, 0.06)
    if v is None:
        v = 90.0 * s * A * w
    th = lambda t: w * (t - MID) + phase                                             # noqa: E731
    root = Move(lambda t: (p[0] + facing * v * (t - MID), p[1] + 3.0 * s * math.cos(2.0 * th(t))), 0.0, (facing * s, s))
    if base is not None:
        root = base @ root
    trunk = root @ Move((0.0, 0.0), lean)

    def mat(c, k, far=False):
        if fill is not None:
            return col(fill)
        c = tone(c, 0.68) if far else col(c)
        return c if flat else tex(seed + k, c, fmin=1.0 / 30)

    def leg(side, far, nm):
        q = lambda t: th(t) + side * math.pi                                         # noqa: E731
        thigh = root @ Move((0.0, 0.0), lambda t: -A * math.sin(q(t)))
        shin = thigh @ Move((0.0, 46.0), lambda t: K * max(0.0, math.cos(q(t))) ** 2)
        return [Layer(mat(legs, 1, far), thigh, Capsule(0, 0, 0, 46, 10.5), name="%s-thigh-%s" % (name, nm)),
                Layer(mat(legs, 2, far), shin, Capsule(0, 0, 0, 44, 8.5), name="%s-shin-%s" % (name, nm)),
                Layer(col(fill if fill is not None else "ink"), shin, Capsule(-2, 47, 15, 47, 5.5), name="%s-foot-%s" % (name, nm))]

    def arm(side, far, nm):
        q = lambda t: th(t) + (1 - side) * math.pi                                   # noqa: E731
        up = trunk @ Move((0.0, -54.0), lambda t: -AA * math.sin(q(t)))
        lo = up @ Move((0.0, 36.0), lambda t: -(0.35 + EL * (0.5 + 0.5 * math.sin(q(t)))))
        return [Layer(mat(shirt, 3, far), up, Capsule(0, 0, 0, 36, 7.0), name="%s-upper-%s" % (name, nm)),
                Layer(mat(shirt, 4, far), lo, Capsule(0, 0, 0, 32, 6.0), name="%s-fore-%s" % (name, nm)),
                Layer(col(fill) if fill is not None else tone("skin", 0.8 if far else 1.0), lo, Disc(7.0).at(0, 35),
                      name="%s-hand-%s" % (name, nm))]

    out = arm(0, True, "far") + leg(0, True, "far")
    out.append(Layer(mat(shirt, 5), trunk, Capsule(0, 0, 0, -62, 17.0), name=name + "-trunk"))
    out.append(Layer(col(fill if fill is not None else "skin"), trunk, Disc(17.0).at(4.0, -92.0), name=name + "-head"))
    out.append(Layer(col(fill if fill is not None else "wood"), trunk, Ellipse(17.5, 11.0).at(1.0, -101.0), name=name + "-hair"))
    return out + leg(1, False, "near") + arm(1, False, "near")


def hand(root, spread=1.0, curl=0.0, s=1.0, flat=True, seed=1, name="hand"):
    """An open hand seen from the back, riding on `root` (the origin at the centre of the palm): four fingers of two
    joints and a thumb. spread 0 (fingers together) to 1 (fanned), curl 0 (straight) to 1 (bent), constants or
    functions of t."""
    spread, curl = fn(spread), fn(curl)
    fill = col("skin") if flat else tex(seed, "skin", contrast=0.22, fmin=1.0 / 60)
    out = []
    for i, (x, fan, n1, n2, r) in enumerate(((-33, -0.42, 40, 30, 9.5), (-11, -0.14, 48, 36, 10.5), (11, 0.12, 45, 34, 10.0),
                                             (32, 0.40, 36, 26, 8.5))):
        a = root @ Move((x * s, -44.0 * s), lambda t, fan=fan: fan * (0.25 + 0.75 * spread(t)))
        b = a @ Move((0.0, -n1 * s), lambda t, i=i: (0.9 if i < 2 else -0.9) * curl(t))
        out.append(Layer(fill, b, Capsule(0, 0, 0, -n2 * s, 0.9 * r * s), name="%s-tip-%d" % (name, i)))
        out.append(Layer(fill, a, Capsule(0, 0, 0, -n1 * s, r * s), name="%s-finger-%d" % (name, i)))
    th = root @ Move((-42.0 * s, 8.0 * s), lambda t: -0.7 - 0.6 * spread(t))
    out.append(Layer(fill, th, Capsule(0, 0, 0, -50 * s, 11.5 * s), name=name + "-thumb"))
    out.append(Layer(fill, root, Rect(96 * s, 104 * s, 30 * s), name=name + "-palm"))
    out.append(Layer(tone("skin", 0.85) if flat else fill, root, Rect(64 * s, 150 * s, 20 * s).at(0, 115 * s), name=name + "-wrist"))
    return out
