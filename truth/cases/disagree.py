"""Fields that disagree: places where two motions each have a claim, or where the outline says one thing and the
surface another. (Many more cases across the catalogue carry the tag `disagree`; these are the ones made for it.)"""
from .kit import *


def _cutter():
    return scene(wall(1), Layer(tex(3, "rust"), None, clips=[(Blob(100, 4), Move(at((CX, CY), (10.0, 0.0))))], name="patch"))


def _belt():
    return scene(wall(1, c="slate"), Layer(tex(3, "sand"), Move(at((0, 0), (12.0, 0.0))), clips=[Rect(460, 130, 10).at(CX, CY)],
                                           name="belt"))


def _tread():
    return scene(wall(1), Layer(tex(3, "olive"), Move(at((0, 0), (-6.0, 0.0))),
                                clips=[(Rect(300, 110, 50), Move(at((CX, CY), (8.0, 0.0))))], name="tread"))


def _shear():
    return scene(Layer(tex(1), Move(at((0, 0), (7.0, 0.0))), name="upper"),
                 Layer(tex(2), Move(at((0, 0), (-7.0, 0.0))), clips=[HalfPlane(0, -1, -CY)], name="lower"))


def _porthole():
    return scene(wall(1, (6.0, 0.0), "slate"),
                 Layer(tex(3, "moss"), Move((CX, CY), 0.0, grow(0.06)), clips=[(Disc(120), Move(at((CX, CY), (6.0, 0.0))))],
                       name="view"))


def _wallpaper(v=28.0):
    m = Move(at((0, 0), (v, 0.0)))
    return scene(Layer(col("cream"), m, name="paper"), Layer(col("plum"), m, Dots(28, 8, True), name="dots"),
                 Layer(col("wood"), None, Rect(180, 130, 4).at(CX, CY) - Rect(150, 100).at(CX, CY), name="frame"),
                 Layer(tex(4, "sky"), None, Rect(150, 100).at(CX, CY), name="picture"))


def _roll():
    r, v = 95.0, 11.0
    m = Move(at((CX, 300.0 - r), (v, 0.0)), lin(0.0, v / r))
    return scene(wall(1, c="sky", contrast=0.4), Layer(tex(2, "moss", fmin=1.0 / 300), None, HalfPlane(0, -1, -300), name="ground"),
                 Layer(tex(3, "rust"), m, Disc(r), name="wheel"), Layer(col("ink"), m, Spokes(5, 4, 12, r - 6) | Ring(r - 4, 8), name="spokes"))


def _mirror():
    flip = np.array([[-1.0, 0.0, 2.0 * CX], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]])
    right = HalfPlane(-1, 0, -CX)
    w, o = Move(at((0, 0), (5.0, 0.0))), Move(at((CX - 150, CY), (9.0, -2.0)), lin(0.0, 0.03))
    return scene(Layer(tex(1), w, name="wall"), Layer(tex(2, "rust"), o, Blob(80, 3), name="obj"),
                 Layer(tex(1), Projective(lambda t: flip @ w.H(t)), clips=[right], gain=0.8, name="wall-mirrored"),
                 Layer(tex(2, "rust"), Projective(lambda t: flip @ o.H(t)), Blob(80, 3), clips=[right], gain=0.8, name="obj-mirrored"),
                 Layer(col("steel"), None, Rect(5, H + 40).at(CX, CY), name="edge"))


def _shadow():
    return scene(wall(1, c="sand"),
                 Layer(Flat(0.35), Move(at((CX + 40, CY + 60), (-9.0, 0.0))), Blob(90, 3, squash=0.6), mode="gain", soft=5.0, name="shadow"),
                 body(Blob(80, 3), tex(2, "plum"), (CX, CY - 40), (9.0, 0.0), name="obj"))


def _gears():
    return scene(wall(1), Layer(tex(2, "teal"), Move((CX, CY), lin(0.0, 0.05)), Disc(190), name="outer"),
                 Layer(tex(3, "rust"), Move((CX, CY), lin(0.0, -0.09)), Disc(105), name="inner"))


def _breath():
    return scene(Layer(tex(1), Move((CX, CY), 0.0, grow(0.04)), name="outer"),
                 Layer(tex(2, "plum"), Move((CX, CY), 0.0, grow(-0.04)), Disc(150), name="inner"))


add("disagree", "cookie-cutter", _cutter, "an outline slides over a surface at rest: the edge moves, what is inside it does not",
    "disagree occlusion", alts=(("flow", (10.0, 0.0), "patch"),))
add("disagree", "belt", _belt, "a belt runs through a slot at rest: what is inside moves, the edge does not", "disagree occlusion")
add("disagree", "tread", _tread, "an outline moves right while the surface inside it runs left, like the track of a vehicle",
    "disagree occlusion", alts=(("flow", (8.0, 0.0), "tread"),))
add("disagree", "shear-line", _shear, "two halves of the frame slide opposite ways along the line where they meet", "disagree occlusion")
add("disagree", "porthole", _porthole, "a round window pans with its wall while the view inside it grows", "disagree occlusion scale")
add("disagree", "wallpaper", _wallpaper, "a dotted wall moves exactly one pitch behind a picture at rest: to the eye, nothing moved at all",
    "disagree periodic flat", alts=(("lattice", ((28.0, 0.0), (14.0, 14.0 * math.sqrt(3.0))), ("paper", "dots")), ("scene", lambda: _wallpaper(0.0))))
add("disagree", "rolling", _roll, "a wheel rolls along the ground: its foot is at rest, its top moves at twice its speed",
    "disagree rotation occlusion")
add("disagree", "mirror", _mirror, "a scene and its reflection in a mirror: every motion meets its opposite at the glass",
    "disagree occlusion")
add("disagree", "shadow-opposed", _shadow, "an object goes one way while its shadow, cast by a moving lamp, goes the other",
    "disagree photometric occlusion", alts=(("layer", "shadow"),))
add("disagree", "gears", _gears, "a disc turns one way inside a ring turning the other", "disagree rotation occlusion")
add("disagree", "breath", _breath, "the centre of the picture shrinks while its surround grows", "disagree scale occlusion")
add("disagree", "featureless", lambda: scene(Layer(col("ash"), Move(at((0, 0), (8.0, 0.0))), name="wall")),
    "a plain wall pans: no pixel changes, and no motion is wrong", "disagree flat", flow="free", alts=(("zero",),))
