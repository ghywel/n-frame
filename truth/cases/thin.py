"""Things thinner than the motion: wires, hair, leaves, nets. Mostly background shows through them."""
from .kit import *


def _wire():
    return scene(wall(1, (9.0, 0.0)), body(Capsule(-520, 0, 520, 0, 0.75), "ink", v=(0.0, 7.0), angle=0.08, name="wire"))


def _wires():
    return scene(wall(1), body(Capsule(-520, 0, 520, 0, 1.5), "ink", v=(8.0, 3.0), angle=0.5, name="a"),
                 body(Capsule(-520, 0, 520, 0, 1.5), "red", v=(-6.0, 5.0), angle=-0.7, name="b"))


def _hair():
    rs = np.random.RandomState(3)
    head = Move(at((CX, CY + 60), (3.0, 0.0)))
    parts = [Layer(col("ink"), head, Ellipse(95, 120), name="head")]
    for i in range(22):
        a = -math.pi * (0.08 + 0.84 * (i + rs.uniform(0.2, 0.8)) / 22)
        root = (92 * math.cos(a), 116 * math.sin(a))
        sway = lambda t, a=a, ph=rs.uniform(0, TAU), k=rs.uniform(0.08, 0.2): a + math.pi / 2 + k * math.sin(TAU * (t - MID) / 5.0 + ph)   # noqa: E731
        parts.append(Layer(col("ink"), head @ Move(root, sway), Capsule(0, 0, 0, -rs.uniform(50, 120), rs.uniform(0.6, 1.2)),
                           name="h%d" % i))
    return scene(wall(1, (-6.0, 0.0), "sky", contrast=0.4), parts)


def _foliage(sky):
    leaves = NoiseMask(5, 15.0, 0.25)
    if sky:
        m = Move(lambda t: (7.0 * math.sin(TAU * (t - MID) / 9.0), 2.0 * math.cos(TAU * (t - MID) / 7.0))).warp(
            SmallWarp(waves((3, 2, 0.03, 0.02, 0.9, 0.0), (1, 3, -0.02, 0.04, 1.3, 1.0))))
        return scene(Layer(Gradient(col("sky"), col("paper"), 500, math.pi / 2)), Layer(tex(2, "leaf"), m, leaves, name="leaves"))
    return scene(wall(1, (5.0, 0.0)), Layer(tex(2, "leaf"), Move(at((0, 0), (14.0, 0.0))), leaves, name="leaves"))


def _rigging():
    return scene(wall(1, (-4.0, 0.0), "sky", contrast=0.4),
                 Layer(col("ink"), Move((CX, 30.0), lin(0.2, 0.025)), Spokes(9, 0.8, 10, 620), name="lines"),
                 Layer(col("wood"), Move((CX, CY)), Rect(10, H + 40), name="mast"))


add("thin", "wire", _wire, "a wire a pixel and a half thick drifts down over a panning wall", "thin occlusion")
add("thin", "wires-cross", _wires, "two wires at an angle, each going its own way", "thin occlusion")
add("thin", "hair", _hair, "a head of loose strands, each swaying, in front of a moving sky", "thin occlusion many nonrigid")
add("thin", "pole-still", lambda: scene(wall(1, (30.0, 0.0)), Layer(col("ink"), None, Rect(5, H + 40).at(CX, CY), name="pole")),
    "a resting pole five pixels wide before a wall panning 30 px a frame", "thin occlusion large")
add("thin", "foliage-sky", lambda: _foliage(True), "leaves swaying against a plain sky", "thin occlusion nonrigid")
add("thin", "foliage-wall", lambda: _foliage(False), "a screen of leaves passing 14 px a frame in front of a wall moving 5",
    "thin occlusion many")
add("thin", "net", lambda: scene(wall(1, (-5.0, 0.0)), Layer(col("ink"), Move(at((0, 0), (6.0, 3.0))), grid(30, 1.8), name="net")),
    "a fine net moves one way over a wall moving the other: both are seen everywhere", "thin occlusion periodic")
add("thin", "rigging", _rigging, "taut lines fanning from a masthead turn slowly against a moving sky", "thin occlusion rotation")
add("thin", "small-print",
    lambda: scene(wall(1, c="paper", contrast=0.25), body(Text(["THE QUICK BROWN FOX JUMPS", "OVER THE LAZY DOG 0123456789"], 1.6), "ink",
                                                          v=(5.0, 1.0), name="text")),
    "two lines of very small print drift over a pale wall", "thin text")
