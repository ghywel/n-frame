"""More than one motion at a pixel: reflections, smoke, glass, weather."""
from .kit import *


def _reflection():
    return scene(wall(1, (6.0, 0.0), name="scene"),
                 Layer(tex(2, "sky", contrast=1.2), Move(at((0, 0), (-9.0, 2.0))), mode="add", opacity=0.35, name="reflection"))


def _sheets():
    return scene(wall(1, (7.0, 0.0), name="lower"),
                 Layer(tex(2, "teal"), Move(at((0, 0), (-7.0, 3.0))), opacity=0.5, name="upper"))


def _smoke(level, opacity=1.0):
    return scene(wall(1, (-4.0, 0.0)),
                 Layer(col("paper"), Move(at((0, 0), (8.0, -3.0))), matte=cloud(3, 110, level, 2.0), opacity=opacity, name="smoke"))


def _glass():
    return scene(wall(1), Layer(Flat((0.55, 0.8, 0.7)), Move(at((CX, CY), (12.0, 2.0))), Rect(260, 190, 14), mode="gain", name="glass"))


def _veil():
    return scene(wall(1), body(Blob(110, 4), tex(2, "red"), v=(12.0, 0.0), opacity=0.5, name="veil"))


def _snow():
    rs = np.random.RandomState(4)
    flakes = []
    for i in range(70):
        near = i % 2
        p = (rs.uniform(0, W), rs.uniform(0, H))
        v = (rs.uniform(-2, 3) + (2 if near else 0), 16.0 if near else 8.0)
        flakes.append(Layer(col("white"), Move(at(p, v)), Disc(3.2 if near else 1.8), opacity=0.85, soft=1.4 if near else 0.6,
                            name="f%d" % i))
    return scene(wall(1, (3.0, 0.0), "night"), flakes)


def _rain():
    rs = np.random.RandomState(5)
    drops = []
    for i in range(60):
        p = (rs.uniform(0, W), rs.uniform(0, H))
        drops.append(Layer(col("white"), Move(at(p, (6.0, 52.0)), 0.0), Capsule(0, 0, 3.5, 30, 0.9), mode="add", opacity=0.4,
                           name="d%d" % i))
    return scene(wall(1, c="slate"), body(Blob(90, 3), tex(2, "rust"), v=(5.0, 0.0)), drops)


def _pane():
    return scene(wall(1, c="sand", name="room"), body(Blob(80, 3), tex(2, "plum"), (CX - 40, CY + 10), (7.0, 0.0), name="inside"),
                 Layer(tex(3, "sky", contrast=1.3), Move(at((0, 0), (-12.0, 0.0))), clips=[Rect(520, 300, 6).at(CX, CY)], mode="add",
                       opacity=0.3, name="reflection"),
                 Layer(col("wood"), None, Rect(560, 340, 8).at(CX, CY) - Rect(520, 300, 6).at(CX, CY), name="frame"))


add("transp", "reflection", _reflection, "a faint reflection drifts one way over a scene moving the other",
    "transparent disagree", alts=(("layer", "reflection"),))
add("transp", "two-sheets", _sheets, "two textured sheets, each half of the picture, sliding opposite ways",
    "transparent disagree", alts=(("layer", "lower"), ("layer", "upper")))
add("transp", "smoke", lambda: _smoke(0.45), "dense smoke drifts over a moving wall: thick in places, absent in others",
    "transparent disagree", alts=(("layer", "smoke"), ("layer", "wall")))
add("transp", "haze", lambda: _smoke(0.5, 0.3), "thin haze drifts over a moving wall and never hides it",
    "transparent disagree", alts=(("layer", "smoke"),))
add("transp", "glass", _glass, "a pane of tinted glass slides over a resting wall", "transparent disagree", alts=(("layer", "glass"),))
add("transp", "veil", _veil, "a half-transparent textured object crosses a resting wall", "transparent disagree",
    alts=(("layer", "veil"), ("layer", "wall")))
add("transp", "snow", _snow, "snow at two depths falls across a slow pan", "transparent small many")
add("transp", "rain", _rain, "streaks of rain fall 52 px a frame over a slow scene", "transparent thin large many")
add("transp", "pane", _pane, "a window: a room behind, a reflection of the street in front, a frame around",
    "transparent disagree occlusion", alts=(("layer", "reflection"),))
