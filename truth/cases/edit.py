"""What the cutting room and the graphics desk add: cuts, flashes, captions, bugs, bars, splits, rolls and crawls."""
from .kit import *

EVER = (-1e9, 1e9)


def _shot_a(span=None, clips=(), seed=1):
    return [Layer(tex(seed), Move(at((0, 0), (8.0, 0.0))), span=span, clips=clips, name="a-wall"),
            Layer(tex(seed + 1, "rust"), Move(at((CX - 80, CY), (-6.0, 2.0))), Blob(85, 3), span=span, clips=clips, name="a-obj")]


def _shot_b(span=None, clips=(), c="teal", seed=7):
    return [Layer(tex(seed, c), Move(at((0, 0), (-5.0, 3.0))), span=span, clips=clips, name="b-wall"),
            Layer(tex(seed + 1, "gold"), Move(at((CX + 90, CY - 20), (9.0, 0.0))), Rect(170, 130, 14), span=span, clips=clips,
                  name="b-obj")]


def _cut(tc, alike=False):
    return scene(_shot_a((-1e9, tc)), _shot_b((tc, 1e9), c="stone" if alike else "teal", seed=21 if alike else 7))


def _caption(lines, y=368.0, cell=3.0, span=None):
    t = Text(lines, cell).at(CX, y)
    return [Layer(col("ink"), None, t.grow(2.0), span=span, name="caption-edge"),
            Layer(col("white"), None, t, span=span, name="caption")]


def _bug():
    mark = (Ring(26, 6) | Text("NF", 3.0)).at(690, 62)
    return scene(_shot_a(), Layer(col("white"), None, mark, opacity=0.45, name="bug"))


def _bars():
    return scene(_shot_a(), Layer((0.0, 0.0, 0.0), None, Rect(W + 40, 58).at(CX, 29), name="bar-top"),
                 Layer((0.0, 0.0, 0.0), None, Rect(W + 40, 58).at(CX, H - 29), name="bar-foot"))


def _split():
    return scene(Layer(tex(1), Move(at((0, 0), (0.0, 9.0))), name="left"),
                 Layer(tex(7, "teal"), Move(at((0, 0), (0.0, -9.0))), clips=[HalfPlane(-1, 0, -CX)], name="right"))


def _pip():
    win = Rect(250, 150, 6).at(560, 118)
    return scene(_shot_a(), Layer(col("white"), None, win.grow(4.0), name="frame"),
                 Layer(tex(7, "teal"), Move(at((0, 0), (-10.0, 4.0))), clips=[win], name="inset"),
                 Layer(tex(8, "gold"), Move(at((560, 118), (7.0, 0.0))), Disc(40), clips=[win], name="inset-obj"))


_NAMES = ["DIRECTED BY", "A. N. OTHER", " ", "PRODUCED BY", "J. DOE", " ", "PHOTOGRAPHED BY", "R. ROE", " ", "EDITED BY",
          "M. MUSTER", " ", "MUSIC BY", "T. ATKINS"]


def _credits(v):
    return scene(Layer(col("night")), Layer(col("paper"), Move(at((CX, CY), (0.0, -float(v)))), Text(_NAMES, 2.5), name="roll"))


def _ticker():
    msg = "MARKETS STEADY ... RAIN LATER ... SIGNAL FAILURE AT THE JUNCTION ... CAT RESCUED FROM TREE ... MARKETS STEADY ..."
    bar = Rect(W + 40, 46).at(CX, 396)
    return scene(_shot_a(), Layer(col("navy"), None, bar, name="bar"),
                 Layer(col("white"), Move(at((CX + 200, 396.0), (-12.0, 0.0))), Text(msg, 3.0), clips=[bar], name="crawl"))


def _wipe():
    edge = (HalfPlane(1, 0, 0), Move(at((CX, CY), (70.0, 0.0)), 0.15))
    return scene(_shot_a(), _shot_b(clips=[edge]))


add("edit", "cut-mid", lambda: _cut(2.5), "a cut between the two frames: nothing in one is in the other, and the in-between is one shot or the other, never a mix",
    "cut unknowable disagree nframe", alts=(("scene", lambda: scene(_shot_a())),))
add("edit", "cut-before", lambda: _cut(1.5), "a cut two frames earlier: the first two frames belong to another shot", "cut nframe")
add("edit", "cut-after", lambda: _cut(3.5), "a cut one frame later: the last two frames belong to another shot", "cut nframe")
add("edit", "cut-alike", lambda: _cut(2.5, True), "a cut between two takes that look alike: the same kind of wall, a different wall",
    "cut unknowable disagree nframe", alts=(("scene", lambda: scene(_shot_a())),))
add("edit", "flash", lambda: scene(_shot_a(), gain=lambda t: 3.2 if abs(t - 3.0) < 0.2 else 1.0),
    "a flashgun fires on one frame of a moving shot", "photometric nframe")
add("edit", "caption", lambda: scene(_shot_a(), _caption(["I NEVER JOKE", "ABOUT MY WORK"])),
    "a caption at rest over a moving picture", "overlay text occlusion")
add("edit", "caption-on", lambda: scene(_shot_a(), _caption(["I NEVER JOKE", "ABOUT MY WORK"], span=(2.5, 1e9))),
    "a caption that comes on between the two frames", "overlay text unknowable disagree",
    alts=(("scene", lambda: scene(_shot_a())),))
add("edit", "bug", _bug, "a see-through station mark at rest in the corner of a moving picture", "overlay transparent disagree",
    alts=(("zero", "bug"),))
add("edit", "letterbox", _bars, "black bars above and below a moving picture", "overlay occlusion")
add("edit", "split", _split, "a split screen: the left half moves down, the right half up", "overlay occlusion")
add("edit", "inset", _pip, "a framed inset with its own moving picture, over another", "overlay occlusion")
for v in (2, 4, 8):
    add("edit", "credits-%d" % v, lambda v=v: _credits(v), "a credit roll rising %d px a frame" % v, "overlay text thin")
add("edit", "ticker", _ticker, "a crawl of text moving 12 px a frame along a bar under a moving picture", "overlay text thin occlusion")
add("edit", "wipe", _wipe, "a wipe: an edge sweeps 70 px a frame across the frame, one moving shot replacing another",
    "overlay occlusion large")
