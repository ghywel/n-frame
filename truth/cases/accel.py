"""Paths that bend between frames: what two frames cannot tell, and more frames can."""
from .kit import *

BALL = lambda seed=2, r=42: (Disc(r), tex(seed, "rust", contrast=0.7))        # noqa: E731


def _thing(path, r=42, seed=2, angle=0.0):
    shape, fill = BALL(seed, r)
    return Layer(fill, Move(path, angle), shape, name="ball")


def _bounce(t_hit):
    floor_y = 360.0
    path = lambda t: (CX + 10.0 * (t - MID), floor_y - 42.0 - 30.0 * abs(t - t_hit) + 4.0 * (t - t_hit) ** 2)   # noqa: E731
    return scene(wall(1), Layer(tex(3, "wood"), None, Rect(W + 40, 80).at(CX, floor_y + 40), name="floor"), _thing(path))


def _pendulum():
    ang = lambda t: 0.5 * math.sin(TAU * (t - MID) / 12.0 + 0.6)                 # noqa: E731
    m = Move((CX, 70.0), ang)
    return scene(wall(1), Layer(col("ink"), m, Capsule(0, 0, 0, 220, 3.0), name="rod"),
                 Layer(tex(4, "gold"), m, Disc(40).at(0, 220), name="bob"))


def _step(v0, v1, t_c=MID):
    return piecewise((t_c, lambda t: (CX + v0 * (t - t_c), CY)), lambda t: (CX + v1 * (t - t_c), CY))


def _shake(rms):
    s = shake(5, rms)
    return scene(Layer(tex(1), Move(s)), Layer(tex(6, "teal"), Move(plus((270, 210), s)), Blob(70, 3)),
                 Layer(col("navy"), Move(plus((520, 250), s)), Rect(130, 180, 10)))


add("accel", "bounce", lambda: _bounce(2.5),
    "a ball strikes the floor exactly between two frames: both show it in the air", "accel nframe")
add("accel", "bounce-early", lambda: _bounce(2.2), "a ball strikes the floor a fifth of the way between two frames",
    "accel nframe")
add("accel", "fall", lambda: scene(wall(1), _thing(lambda t: (CX, 60.0 + 9.0 * t * t))),
    "a ball falls from rest: nine pixels a frame faster every frame", "accel nframe")
add("accel", "arc", lambda: scene(wall(1), _thing(at((CX, 120.0), (16.0, 0.0), (0.0, 14.0)))),
    "a thrown ball at the top of its arc", "accel nframe")
add("accel", "pendulum", _pendulum, "a pendulum: rotation that speeds, slows and reverses", "accel rotation nframe")
add("accel", "orbit-tight",
    lambda: scene(wall(1), _thing(lambda t: (CX + 60.0 * math.cos(TAU * t / 8.0), CY + 60.0 * math.sin(TAU * t / 8.0)), 30)),
    "a ball on a small circle, an eighth of a turn a frame: a straight path between frames cuts the corner",
    "accel nframe")
add("accel", "stop", lambda: scene(wall(1), _thing(_step(22.0, 0.0))),
    "a ball moving 22 px a frame stops dead between two frames", "accel nframe")
add("accel", "start", lambda: scene(wall(1), _thing(_step(0.0, 22.0))),
    "a resting ball leaves at 22 px a frame between two frames", "accel nframe")
add("accel", "reverse", lambda: scene(wall(1), _thing(_step(-22.0, 22.0))),
    "a ball turns back between two frames: both show it in the same place, and it was never there in between",
    "accel nframe disagree", alts=(("zero",),))
add("accel", "shake-small", lambda: _shake(1.5), "a hand-held frame: the whole picture wanders a pixel or two", "accel camera subpixel")
add("accel", "shake-large", lambda: _shake(7.0), "a badly shaken frame", "accel camera")
add("accel", "pan-acc", lambda: scene(wall(1, (15.0, 0.0), a=(5.0, 0.0))), "a pan that gains 5 px a frame every frame",
    "accel nframe")
add("accel", "pan-jerk", lambda: scene(wall(1, (10.0, 0.0), j=(8.0, 0.0))),
    "a pan whose acceleration passes through zero at the middle", "jerk nframe")
add("accel", "rot-acc", lambda: scene(Layer(tex(1), Move((CX, CY), lin(0.0, 0.02, 0.02), pivot=(CX, CY)))),
    "the frame rotates faster and faster", "accel rotation nframe")
add("accel", "crash-zoom", lambda: scene(Layer(tex(1), Move((CX, CY), 0.0, grow(0.04, 0.03), pivot=(CX, CY)))),
    "a zoom that keeps accelerating", "accel scale nframe")
add("accel", "spiral",
    lambda: scene(wall(1), Layer(tex(7, "teal"), Move(lambda t: (CX + (40.0 + 14.0 * t) * math.cos(0.5 * t),
                                                                  CY + (40.0 + 14.0 * t) * math.sin(0.5 * t)),
                                                      lin(0.0, 0.3), grow(0.06)), Blob(55, 4), name="obj")),
    "an object spirals outward, turning and growing", "accel rotation scale nframe")
