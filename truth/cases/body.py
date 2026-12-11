"""Solid bodies that turn: the far side comes round, and what faces the camera moves at its own speed."""
from .kit import *

AX = (0.25, 1.0, 0.15)


POLE_R = 62.0
_kx, _ky = 6 / (TAU * POLE_R), 1.0 / 85.0             # six stripes round the pole, one turn of the helix every 85 px
POLE_P, POLE_A = 1.0 / math.hypot(_kx, _ky), math.atan2(_ky, _kx)


def _pole():
    return scene(wall(7, c="cream"),
                 Layer(bars(POLE_P, POLE_A, 0.5, col("red"), col("white")), Cylinder((CX, CY), POLE_R, lin(0.0, 0.11)),
                       Band(170, axis=1), name="pole"))


add("body", "sphere-spin", lambda: scene(wall(1), ball((CX, CY), 120.0, spin(AX, 0.12, 0.0), tex(2, "rust", dim=3))),
    "a textured ball turns in place: fastest at its middle, still at its poles, the far side arriving at the rim",
    "rotation selfocclusion")
add("body", "sphere-roll",
    lambda: scene(wall(1), ball(at((CX, CY), (13.2, 0.0)), 110.0, spin((0.0, 1.0, 0.0), 0.12, 0.0), tex(3, "teal", dim=3))),
    "a ball rolls to the right without slipping", "rotation selfocclusion translate")
add("body", "sphere-fast", lambda: scene(wall(1), ball((CX, CY), 120.0, spin(AX, 0.5, 0.0), tex(4, "gold", dim=3))),
    "a ball turning half a radian a frame", "rotation selfocclusion large")
add("body", "sphere-flat", lambda: scene(wall(1), ball((CX, CY), 120.0, spin(AX, 0.12, 0.0), Flat(col("steel")))),
    "a plain shaded ball turning: nothing shows that it turns", "rotation flat disagree", flow="free", alts=(("zero",),))
add("body", "sphere-grow",
    lambda: scene(wall(1), ball((CX, CY), lambda t: 110.0 * math.exp(0.07 * (t - MID)), spin(AX, 0.05, 0.0),
                                tex(5, "plum", dim=3))),
    "a slowly turning ball approaches", "scale rotation occlusion")
add("body", "spheres-cross",
    lambda: scene(wall(1), ball(at((300, 200), (15.0, 2.0)), 85.0, spin(AX, 0.1, 0.0), tex(6, "rust", dim=3), name="a"),
                  ball(at((470, 235), (-12.0, -1.0)), 100.0, spin((1.0, 0.2, 0.0), -0.08, 0.0), tex(8, "denim", dim=3),
                       name="b")),
    "two turning balls pass, one in front of the other", "rotation occlusion")
add("body", "cylinder-spin",
    lambda: scene(wall(7, c="cream"), Layer(tex(9, "moss", wrap=(TAU * 70.0, None)), Cylinder((CX, CY), 70.0, lin(0.0, 0.1), 0.25),
                                            Band(165, axis=1), name="drum")),
    "a textured drum turns on a tilted axis", "rotation selfocclusion")
add("body", "barber-pole", _pole,
    "a striped pole turns: the surface moves across, the stripes appear to climb", "rotation periodic disagree",
    alts=(("slide", (-math.sin(POLE_A), math.cos(POLE_A)), "pole", POLE_P),))
