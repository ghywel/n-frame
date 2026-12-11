"""Patterns that repeat: a move by a whole period shows nothing, a move by half a period could be either way."""
from .kit import *

P = 16.0


def _bars(v):
    return scene(Layer(bars(P, 0.0, 0.5, col("ink"), col("paper")), Move(at((0, 0), (v, 0.0))), name="bars"))


def _bars_on_wall(v):
    m = Move(at((0, 0), (v, 0.0)))
    return scene(Layer(tex(1), m, name="wall"), Layer(col("ink"), m, Stripes(P, 0.5), name="bars"))


def _lattice(shape, v, bg="paper", fg="ink"):
    m = Move(at((0, 0), v))
    return scene(Layer(col(bg), m, name="ground"), Layer(col(fg), m, shape, name="pattern"))


def _bricks(flat, v=32.0):
    m = Move(at((0, 0), (v, 0.0)))
    rows = Stripes(64, 0.5, math.pi / 2)
    mortar = Stripes(32, 0.14, math.pi / 2, 16.0) | (Stripes(64, 0.07, 0.0) & rows) | (Stripes(64, 0.07, 0.0, 32.0) - rows)
    return scene(Layer(col("brick") if flat else tex(1, "brick", fmin=1.0 / 60), m, name="bricks"),
                 Layer(col("cream"), m, mortar, name="mortar"))


def _wheel(frac):
    step = TAU / 12
    return scene(wall(1), Layer(col("ink"), Move((CX, CY), lin(0.1, frac * step)),
                                Spokes(12, 5, 20, 160) | Ring(165, 14) | Disc(24), name="wheel"))


def _stripes_on_stripes(inside=8.0):
    """A striped object moving 8 px a frame; `inside` is how fast its stripes go (the same, unless they slip)."""
    return scene(Layer(bars(P, 0.0, 0.5, col("slate"), col("cream")), name="wall"),
                 Layer(bars(P, 0.0, 0.5, col("navy"), col("gold")), Move(at((CX, CY), (inside, 0.0))),
                       clips=[(Blob(110, 3), Move(at((CX, CY), (8.0, 0.0))))], name="obj"))


for v in (2, 4, 6, 8, 10, 16, 24):
    frac = {2: "an eighth of", 4: "a quarter of", 6: "three eighths of", 8: "half", 10: "five eighths of", 16: "exactly one",
            24: "one and a half"}[v]
    twins = [w for w in (v - 16, v - 32) if abs(w) <= max(abs(v), 8) + 2]           # as likely to the eye as v itself
    add("periodic", "bars-v%d" % v, lambda v=v: _bars(v),
        "bars of period 16 px move %s a period a frame, with nothing else in the picture" % frac, "periodic disagree",
        alts=(("slide", (0.0, 1.0), "bars", P),) + tuple(("scene", lambda w=w: _bars(w)) for w in twins))
for v in (8, 16):
    add("periodic", "bars-on-wall-v%d" % v, lambda v=v: _bars_on_wall(v),
        "bars of period 16 px painted on a textured wall move %d px a frame: the texture between settles it" % v, "periodic")
add("periodic", "grid-half", lambda: _lattice(grid(32, 6), (16.0, 16.0)), "a square grid moves half its period both ways",
    "periodic disagree", alts=(("lattice", ((32.0, 0.0), (0.0, 32.0)), None),) + tuple(
        ("scene", lambda w=w: _lattice(grid(32, 6), w)) for w in ((-16.0, 16.0), (16.0, -16.0), (-16.0, -16.0))))
add("periodic", "checker-half", lambda: _lattice(checker(24), (24.0, 0.0)), "a checkerboard moves by one square",
    "periodic disagree", alts=(("lattice", ((24.0, 24.0), (24.0, -24.0)), None),
                               ("scene", lambda: _lattice(checker(24), (-24.0, 0.0))), ("scene", lambda: _lattice(checker(24), (0.0, 24.0))),
                               ("scene", lambda: _lattice(checker(24), (0.0, -24.0)))))
add("periodic", "dots-half", lambda: _lattice(Dots(28, 8, True), (14.0, 0.0), "cream", "navy"),
    "a hexagonal array of dots moves half a pitch", "periodic disagree",
    alts=(("lattice", ((28.0, 0.0), (14.0, 14.0 * math.sqrt(3.0))), None),
          ("scene", lambda: _lattice(Dots(28, 8, True), (-14.0, 0.0), "cream", "navy"))))
add("periodic", "bricks", lambda: _bricks(False), "a textured brick wall moves half a brick: the courses repeat, the faces do not",
    "periodic")
add("periodic", "bricks-flat", lambda: _bricks(True), "a plain brick wall moves half a brick: it lands on the next course's pattern",
    "periodic disagree flat", alts=(("lattice", ((64.0, 0.0), (32.0, 32.0)), None), ("scene", lambda: _bricks(True, -32.0))))
def _blinds(v):
    return scene(Layer(bars(20, math.pi / 2, 0.6, col("slate"), col("cream")), Move(at((0, 0), (0.0, v))), name="blinds"))


add("periodic", "blinds", lambda: _blinds(10.0), "horizontal slats of period 20 px move down half a period", "periodic disagree",
    alts=(("slide", (1.0, 0.0), "blinds", 20.0), ("scene", lambda: _blinds(-10.0))))
for name, frac, words, twin in (("q", 0.25, "a quarter of", None), ("h", 0.5, "half", -0.5), ("1", 1.0, "exactly", 0.0)):
    add("periodic", "wheel-" + name, lambda f=frac: _wheel(f),
        "a twelve-spoked wheel turns %s a spoke spacing a frame" % words, "periodic rotation disagree flat",
        alts=(("turn", TAU / 12, "wheel"),) + ((("scene", lambda f=twin: _wheel(f)),) if twin is not None else ()))
add("periodic", "stripes-on-stripes", _stripes_on_stripes, "a striped object moves half a period over a wall striped the same way",
    "periodic occlusion disagree", alts=(("slide", (0.0, 1.0), "obj", P), ("scene", lambda: _stripes_on_stripes(-8.0))))
