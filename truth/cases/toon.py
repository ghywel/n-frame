"""Drawn pictures and held frames: flat colour, hard outlines, and motion that updates on some frames only."""
from .kit import *


def _scenery(m):
    return [Layer(col("sky"), m, name="sky"),
            Layer(col("gold"), m, Disc(46).at(600, 90), name="sun"),
            Layer(col("moss"), m, Blob(260, 3, rough=0.15, squash=0.5).at(200, 430), name="hill-a"),
            Layer(col("leaf"), m, Blob(300, 4, rough=0.12, squash=0.45).at(640, 470), name="hill-b"),
            Layer(col("cream"), m, Rect(110, 80).at(420, 330), name="house"),
            Layer(col("brick"), m, Polygon([(350, 292), (420, 240), (490, 292)]), name="roof")]


def _figure(m):
    """A drawn character: outline and fill, riding the motion m."""
    body_ = Blob(60, 6, rough=0.12, squash=1.4)
    return [Layer(col("ink"), m, body_.grow(5), name="outline"), Layer(col("red"), m, body_, name="body"),
            Layer(col("ink"), m, Disc(33).at(0, -105), name="head-outline"), Layer(col("skin"), m, Disc(28).at(0, -105), name="head")]


def _twos(n, phase, smooth=False):
    path = at((CX, 250.0), (11.0, 0.0))
    return scene(_scenery(Move(at((0, 0), (-4.0, 0.0)))), _figure(Move(path if smooth else hold(path, n, phase))))


def _pulldown(smooth=False):
    k = (lambda t: 0.6 * t + 0.2) if smooth else table([0, 1, 1, 2, 3, 3])
    return scene(Layer(tex(1), Move(lambda t: (12.0 * k(t), 0.0)), name="wall"),
                 Layer(tex(2, "rust"), Move(lambda t: (CX - 9.0 * k(t) + 25, CY)), Blob(80, 3), name="obj"))


def _limited():
    sh = Move((CX, 200.0))
    arm = sh @ Move((55.0, -20.0), lambda t: -1.0 + 0.7 * math.sin(TAU * (t - MID) / 10.0))
    return scene(Layer(col("cream"), name="ground"), _figure(sh),
                 Layer(col("ink"), arm, Capsule(0, 0, 0, 95, 13), name="arm-outline"), Layer(col("red"), arm, Capsule(0, 0, 0, 95, 9), name="arm"))


def _squash():
    y = lambda t: 330.0 - 170.0 * abs(math.sin(TAU * (t - 2.5) / 9.0))             # noqa: E731
    s = lambda t: (1.0 + 0.35 * math.exp(-((330.0 - y(t)) / 18.0) ** 2), 1.0 / (1.0 + 0.35 * math.exp(-((330.0 - y(t)) / 18.0) ** 2)))   # noqa: E731
    m = Move(lambda t: (CX + 9.0 * (t - MID), y(t)), 0.0, s, pivot=(0.0, 50.0))
    return scene(Layer(col("sky"), name="sky"), Layer(col("moss"), None, Rect(W + 40, 120).at(CX, 440), name="ground"),
                 Layer(col("ink"), m, Disc(55), name="outline"), Layer(col("gold"), m, Disc(50), name="ball"))


add("toon", "cel-pan", lambda: scene(_scenery(Move(at((0, 0), (8.0, 0.0))))), "a painted background of plain colours pans 8 px a frame",
    "flat toon")
add("toon", "outlined", lambda: scene(Layer(col("cream"), name="ground"), _figure(Move(at((CX, 250.0), (12.0, -3.0)), lin(0.0, 0.05)))),
    "a drawn character with a hard outline crosses a plain ground", "flat toon occlusion")
add("toon", "on-twos", lambda: _twos(2, 0.0), "a character drawn on twos over a background moving every frame: here it holds still",
    "flat toon cadence disagree", alts=(("scene", lambda: _twos(2, 0.0, True)),))
add("toon", "on-twos-step", lambda: _twos(2, 1.0), "a character drawn on twos over a background moving every frame: here it takes its double step",
    "flat toon cadence disagree", alts=(("scene", lambda: _twos(2, 1.0, True)),))
add("toon", "on-threes", lambda: _twos(3, 0.0), "a character drawn on threes over a background moving every frame",
    "flat toon cadence disagree", alts=(("scene", lambda: _twos(3, 0.0, True)),))
add("toon", "pulldown", lambda: _pulldown(), "film cadence in a faster stream: every third frame is a repeat, so motion stutters",
    "cadence disagree", alts=(("scene", lambda: _pulldown(True)),))
add("toon", "limited", _limited, "limited animation: one arm swings, everything else is a held drawing", "flat toon rotation")
add("toon", "squash", _squash, "a drawn ball bounces, flattening where it lands", "flat toon accel nonrigid")
