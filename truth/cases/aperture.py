"""The aperture problem: places where only part of the motion can be seen, or none of it."""
from .kit import *

A = math.radians(30.0)
PL = 26.0
_plaid_basis = ((PL / (2 * math.cos(0.6)), PL / (2 * math.sin(0.6))), (PL / (2 * math.cos(0.6)), -PL / (2 * math.sin(0.6))))


def _edge():
    return scene(Layer(col("ash"), name="ground"),
                 Layer(col("navy"), Move(at((CX, CY), (6.0, 0.0)), 0.5), HalfPlane(1, 0, 0), name="half"))


def _oblique():
    return scene(Layer(bars(24, A, 0.5, col("ink"), col("paper")), Move(at((0, 0), (10.0, 0.0))), name="bars"))


def _barber():
    return scene(wall(1), Layer(bars(22, math.pi / 4, 0.5, col("red"), col("white")), Move(at((0, 0), (10.0, 0.0))),
                                clips=[Rect(130, 360, 8).at(CX, CY)], name="stripes"))


def _plaid():
    t = Sum(bars(PL, 0.6, 0.5, (0.01, 0.01, 0.01), (0.4, 0.4, 0.4)), bars(PL, -0.6, 0.5, (0.01, 0.01, 0.01), (0.4, 0.4, 0.4)))
    return scene(Layer(t, Move(at((0, 0), (9.0, 0.0))), name="plaid"))


def _line():
    return scene(Layer(col("ash"), name="ground"),
                 Layer(col("paper"), None, Disc(125).at(CX, CY), name="disc"),
                 Layer(col("ink"), Move(at((CX, CY), (10.0, 0.0)), 0.6), Capsule(-500, 0, 500, 0, 2.5),
                       clips=[Disc(125).at(CX, CY)], name="line"))


def _moire():
    return scene(Layer(bars(10, 0.0, 0.5, col("ink"), col("paper")), name="fixed"),
                 Layer(bars(11, 0.0, 0.5, col("ink"), col("paper")), Move(at((0, 0), (1.0, 0.0))), opacity=0.5, name="sliding"))


add("aperture", "edge", _edge, "a straight boundary between two plain fields moves at an angle to itself: only the motion across it shows",
    "aperture flat disagree", alts=(("slide", (0.0, 1.0), "half"),))
add("aperture", "bars-oblique", _oblique, "slanted bars move sideways: they could as well be moving along their own normal",
    "aperture periodic disagree", alts=(("slide", (-math.sin(A), math.cos(A)), "bars", 24.0),))
add("aperture", "barber", _barber, "slanted stripes move sideways inside a tall window, and appear to climb",
    "aperture periodic disagree", alts=(("slide", (-math.sin(math.pi / 4), math.cos(math.pi / 4)), "stripes", 22.0),))
add("aperture", "plaid", _plaid, "two crossed gratings on one surface: each alone is ambiguous, together they pin the motion, up to the weave",
    "aperture periodic disagree", alts=(("lattice", _plaid_basis, "plaid"),))
add("aperture", "slide-along", lambda: scene(wall(1), body(Rect(560, 70, 4), "navy", v=(14.0, 0.0))),
    "a long plain bar slides along its own length: its sides show nothing, only its ends move", "aperture flat")
add("aperture", "shaded-disc",
    lambda: scene(Layer(Gradient(col("ash"), col("steel"), 800, 0.3)), body(Disc(110), Gradient(col("cream"), col("rust"), 220, 0.9), v=(10.0, 3.0))),
    "a smoothly shaded disc over a smooth ground: no detail anywhere", "aperture flat")
add("aperture", "shadow-edge",
    lambda: scene(Layer(col("ash"), name="ground"),
                  Layer(Flat(0.4), Move(at((CX, CY), (8.0, 0.0)), 0.3), HalfPlane(1, 0, 0), mode="gain", soft=12.0, name="shadow")),
    "the soft edge of a shadow crosses a plain resting floor: the only thing that moves is not a surface",
    "aperture flat photometric disagree", alts=(("layer", "shadow"),))
add("aperture", "kinematogram", lambda: scene(wall(1), body(Rect(240, 200), tex(31), v=(8.0, 0.0))),
    "a square of texture slides over the same kind of texture: no edge in any one frame, a clear square in motion",
    "aperture occlusion lowcontrast")
add("aperture", "ring-flat", lambda: scene(wall(1), Layer(col("navy"), Move((CX, CY), lin(0.0, 0.2)), Ring(120, 40), name="ring")),
    "a plain ring turns in place: nothing in the picture changes", "aperture rotation flat disagree", flow="free",
    alts=(("turn", 0.0, "ring"),))
add("aperture", "line-in-window", _line, "a line seen through a round window moves sideways: its ends are hidden, so only the motion across it shows",
    "aperture thin disagree", alts=(("slide", (1.0, 0.0), "line"),))
add("aperture", "moire", _moire, "two gratings of nearly the same pitch, one creeping a pixel a frame: the beat between them races",
    "aperture periodic transparent disagree", alts=(("layer", "fixed"),))
