"""The whole frame, or a large object, under rotation, zoom, shear and their mixtures."""
from .kit import *


def _about_centre(angle=0.0, scale=1.0, shear=0.0, p=(CX, CY)):
    return Move(p, angle, scale, pivot=(CX, CY), shear=shear)


for deg in (0.5, 2, 5):
    add("affine", "rot-%sdeg" % num(deg),
        lambda d=deg: scene(Layer(tex(1), _about_centre(lin(0.0, math.radians(d))))),
        "the frame rotates about its centre %g degrees a frame" % deg, "rotation")
for pc in (1, 3, 8):
    add("affine", "zoom-in-%dpc" % pc, lambda r=pc / 100.0: scene(Layer(tex(2), _about_centre(0.0, grow(r)))),
        "the frame grows %d%% a frame about its centre" % pc, "scale")
add("affine", "zoom-out-3pc", lambda: scene(Layer(tex(3), _about_centre(0.0, grow(-0.03)))),
    "the frame shrinks 3% a frame about its centre", "scale")
add("affine", "rot-zoom-pan",
    lambda: scene(Layer(tex(4), _about_centre(lin(0.0, 0.03), grow(0.025), p=at((CX, CY), (5, -2))))),
    "rotation, zoom and pan together", "rotation scale")
add("affine", "shear", lambda: scene(Layer(tex(5), _about_centre(shear=lin(0.0, 0.03)))),
    "the frame shears: rows slide past each other, faster away from the centre", "shear")
add("affine", "stretch",
    lambda: scene(Layer(tex(6), _about_centre(scale=lambda t: (math.exp(0.03 * (t - MID)), math.exp(-0.02 * (t - MID)))))),
    "the frame stretches one way and squeezes the other", "scale")
add("affine", "pivot-corner", lambda: scene(Layer(tex(7), Move((0.0, 0.0), lin(0.0, math.radians(1.2))))),
    "the frame rotates about its top-left corner: motion grows across the whole picture", "rotation large")
add("affine", "orbit",
    lambda: scene(wall(8), Layer(tex(9, "teal"), Move(lambda t: (CX + 150 * math.cos(0.12 * (t - MID)),
                                                                 CY + 150 * math.sin(0.12 * (t - MID)))), Blob(60, 2))),
    "an object circles a far point without turning", "accel")
add("affine", "orbit-locked",
    lambda: scene(wall(8), Layer(tex(9, "teal"), Move((CX, CY), lin(0.0, 0.12), pivot=(-150.0, 0.0)), Blob(60, 2))),
    "an object circles a far point, turning with it like the moon", "rotation accel")
for deg in (20, 45):
    add("affine", "spin-%ddeg" % deg,
        lambda d=deg: scene(wall(10), Layer(tex(11, "gold"), Move((CX, CY), lin(0.2, math.radians(d))), Disc(150))),
        "a textured disc spins %d degrees a frame" % deg, "rotation large")
