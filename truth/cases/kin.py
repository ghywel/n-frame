"""The kinematics matrix: one object over a resting wall.

    shape    rect (straight edges, corners) | disc (no orientation) | blob (a gnarly, natural outline)
    fill     tex (textured) | flat (one colour: only the outline says where it went)
    motion   move | turn | grow | sway (translate, rotate, expand or contract, oscillate)
    profile  cv, acc, jerk (constant rate; accelerating; zero acceleration at the middle but changing fast)
             for sway: slow, mid, fast (period 12, 6 and 3.3 frames)
"""
from .kit import *

SHAPES = {"rect": lambda: Rect(250, 165), "disc": lambda: Disc(100), "blob": lambda: Blob(105, 5)}
FILLS = {"tex": lambda: tex(21, "rust", contrast=0.7), "flat": lambda: col("navy")}
MOVE = {"cv": dict(v=(14, -5)), "acc": dict(v=(14, -5), a=(8, 4)), "jerk": dict(v=(9, -3), j=(9, 5))}
TURN = {"cv": dict(r=0.14), "acc": dict(r=0.14, a=0.08), "jerk": dict(r=0.10, j=0.10)}
GROW = {"cv": dict(r=0.05), "acc": dict(r=0.05, a=0.03), "jerk": dict(r=0.03, j=0.06)}
SWAY = {"slow": (40.0, 12.0, 0.0), "mid": (30.0, 6.0, math.pi / 4), "fast": (24.0, 3.3, math.pi / 3)}
WORDS = {"cv": "at a constant rate", "acc": "accelerating", "jerk": "with jerk (the acceleration passes through zero)",
         "slow": "slowly (period 12 frames)", "mid": "with period 6 frames", "fast": "fast (period 3.3 frames)"}


def _obj(shape, fill, motion):
    return Layer(FILLS[fill](), motion, SHAPES[shape](), name="obj")


def _sway(amp, period, phase):
    return lambda t: (CX + amp * math.sin(TAU * (t - MID) / period + phase),
                      CY + 0.3 * amp * math.sin(TAU * (t - MID) / period + phase))


for shape in SHAPES:
    for fill in FILLS:
        what = "a %s %s" % ("textured" if fill == "tex" else "flat-coloured", shape)
        flat = " flat" if fill == "flat" else ""
        for prof, kw in MOVE.items():
            add("kin", "%s-%s-move-%s" % (shape, fill, prof),
                lambda s=shape, f=fill, kw=kw: scene(wall(1), _obj(s, f, Move(at((CX, CY), **kw)))),
                "%s translating %s" % (what, WORDS[prof]), "translate %s%s" % (prof, flat))
        for prof, kw in TURN.items():
            unseen = shape == "disc" and fill == "flat"
            add("kin", "%s-%s-turn-%s" % (shape, fill, prof),
                lambda s=shape, f=fill, kw=kw: scene(wall(1), _obj(s, f, Move((CX, CY), lin(0.3, **kw)))),
                "%s rotating about its centre %s%s" % (what, WORDS[prof],
                                                      ": the rotation cannot be seen" if unseen else ""),
                "rotation %s%s%s" % (prof, flat, " disagree" if unseen else ""),
                **(dict(flow="free", alts=(("zero",),)) if unseen else {}))
        for prof, kw in GROW.items():
            add("kin", "%s-%s-grow-%s" % (shape, fill, prof),
                lambda s=shape, f=fill, kw=kw: scene(wall(1), _obj(s, f, Move((CX, CY), 0.0, grow(**kw)))),
                "%s expanding about its centre %s" % (what, WORDS[prof]), "scale %s%s" % (prof, flat))
        for prof, (amp, period, phase) in SWAY.items():
            add("kin", "%s-%s-sway-%s" % (shape, fill, prof),
                lambda s=shape, f=fill, p=(amp, period, phase): scene(wall(1), _obj(s, f, Move(_sway(*p)))),
                "%s swinging to and fro %s" % (what, WORDS[prof]), "oscillate accel %s%s" % (prof, flat))
