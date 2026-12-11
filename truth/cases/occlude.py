"""One surface hides another: every way a boundary can cover, uncover, close, open, enter and leave."""
from .kit import *


def _over(v, bg=(0.0, 0.0)):
    return scene(wall(1, bg), body(Blob(85, 3), tex(2, "rust"), v=v))


def _cross():
    return scene(wall(1), body(Blob(80, 4), tex(2, "rust"), (330, 205), (14.0, 1.0), name="a"),
                 body(Rect(170, 150, 14), tex(3, "denim"), (440, 235), (-12.0, -1.0), name="b"))


def _pillar():
    return scene(wall(1), body(Disc(70), tex(2, "teal"), (CX - 10, CY), (18.0, 0.0), name="obj"),
                 Layer(tex(4, "slate", fmin=1.0 / 60), None, Rect(80, H + 40).at(CX, CY), name="pillar"))


def _fence(vf=0.0, vb=12.0):
    return scene(wall(1), body(Blob(95, 5), tex(2, "rust"), v=(vb, 0.0), name="obj"),
                 Layer(tex(6, "wood", fmin=1.0 / 50), Move(at((0, 0), (vf, 0.0))), Stripes(52, 0.36), name="fence"))


def _pinch(sign):
    return scene(wall(1, (0.0, 5.0)), body(Rect(260, 300, 10), tex(2, "moss"), (CX - 135, CY), (sign * 14.0, 0.0), name="left"),
                 body(Rect(260, 300, 10), tex(3, "plum"), (CX + 135, CY), (-sign * 14.0, 0.0), name="right"))


def _edge(x, v):
    return scene(wall(1), body(Blob(90, 7), tex(2, "gold"), (x, CY), (v, 3.0)))


def _emerge():
    return scene(wall(1), body(Disc(75), tex(2, "teal"), (CX + 30, CY), (16.0, -4.0), name="obj"),
                 body(Rect(230, 260, 16), tex(3, "brick"), (CX - 90, CY), name="cover"))


def _confetti():
    rs = np.random.RandomState(7)
    cols = ["rust", "navy", "teal", "gold", "plum", "moss", "red", "cream", "denim", "ink"]
    parts = []
    for i in range(44):
        p = (rs.uniform(40, W - 40), rs.uniform(40, H - 40))
        v = (rs.uniform(-22, 22), rs.uniform(-14, 14))
        r = rs.uniform(9, 26)
        shape = Blob(r, 100 + i) if i % 3 else Rect(2.2 * r, 1.4 * r, 2)
        fill = tex(200 + i, cols[i % len(cols)]) if i % 2 else col(cols[i % len(cols)])
        parts.append(Layer(fill, Move(at(p, v), lin(rs.uniform(0, 6), rs.uniform(-0.3, 0.3))), shape, name="c%d" % i))
    return scene(wall(1, (2.0, 1.0)), parts)


def _camouflage(same):
    return scene(wall(1), body(Blob(95, 3), tex(1 if same else 31), v=(8.0, 2.0)))


def _swap():
    def circle(sign):
        return lambda t: (CX + sign * 70 * math.cos(0.5 * (t - MID)), CY + sign * 30 * math.sin(0.5 * (t - MID)))
    return scene(wall(1),
                 Layer(tex(2, "rust"), Move(circle(1.0)), Disc(80), name="a", z=lambda t: 3.0 if t >= MID else 1.0),
                 Layer(tex(3, "denim"), Move(circle(-1.0)), Disc(80), name="b", z=2.0))


def _window():
    return scene(wall(1, (16.0, 0.0), "moss", name="outside"),
                 Layer(tex(2, "cream"), None, ~Rect(330, 220, 18).at(CX, CY), name="room"))


def _propeller():
    return scene(wall(1), Layer(col("ink"), Move((CX, CY), lin(0.0, 0.5)), Spokes(3, 17, 0, 230) | Disc(30), name="blades"))


def _stack():
    return scene(wall(1, (6.0, 0.0)), body(Blob(130, 8), tex(2, "moss"), (CX - 30, CY), (-8.0, 2.0), name="mid"),
                 body(Rect(150, 210, 12), tex(3, "rust"), (CX + 40, CY + 10), (20.0, -3.0), name="near"))


add("occlude", "over-still-v4", lambda: _over((4.0, 1.0)), "a textured object crosses a resting wall at 4 px a frame", "occlusion")
add("occlude", "over-still-v16", lambda: _over((16.0, 3.0)), "a textured object crosses a resting wall at 16 px a frame", "occlusion")
add("occlude", "over-still-v48", lambda: _over((48.0, 6.0)), "a textured object crosses a resting wall at 48 px a frame",
    "occlusion large")
add("occlude", "counter-8", lambda: _over((-8.0, 0.0), (8.0, 0.0)), "object and wall move opposite ways at 8 px a frame each",
    "occlusion")
add("occlude", "counter-24", lambda: _over((-24.0, 0.0), (24.0, 0.0)),
    "object and wall move opposite ways at 24 px a frame each", "occlusion large")
add("occlude", "cross", _cross, "two textured objects pass, one in front of the other", "occlusion")
add("occlude", "behind-pillar", _pillar, "an object passes behind a resting pillar", "occlusion")
add("occlude", "behind-fence", lambda: _fence(), "an object passes behind a fence of pickets: covered and uncovered again and again",
    "occlusion periodic")
add("occlude", "pinch-close", lambda: _pinch(1.0), "two objects close the last of a gap over a moving wall: the strip between them is in one frame only", "occlusion nframe")
add("occlude", "pinch-open", lambda: _pinch(-1.0), "two objects part, opening a gap onto a moving wall: the strip between them is in one frame only", "occlusion nframe")
add("occlude", "enter", lambda: _edge(20.0, 22.0), "an object comes in over the left edge of the frame", "occlusion frame-edge")
add("occlude", "leave", lambda: _edge(W - 20.0, 22.0), "an object goes out over the right edge of the frame", "occlusion frame-edge")
add("occlude", "emerge", _emerge, "an object comes out from behind another", "occlusion")
add("occlude", "pole-fast", lambda: scene(wall(1), body(Rect(9, H + 60), "ink", v=(40.0, 0.0), angle=0.06)),
    "a thin pole sweeps 40 px a frame across a wall: it moves many times its own width", "occlusion thin large")
add("occlude", "bullet", lambda: scene(wall(1), body(Disc(11), tex(2, "red"), v=(60.0, 9.0))),
    "a small object moves 60 px a frame: several times its own size", "occlusion large small")
add("occlude", "confetti", _confetti, "forty-four small objects, flat and textured, each with its own velocity and spin",
    "occlusion small many")
add("occlude", "flat-on-flat",
    lambda: scene(Layer(Gradient(col("ash"), col("steel"), 700, 0.5)), body(Disc(95), "slate", v=(10.0, 2.0))),
    "a flat disc over a featureless ground: only the outline moves", "occlusion flat")
add("occlude", "camouflage", lambda: _camouflage(False),
    "an object with the wall's own colour and grain: only its motion gives it away", "occlusion lowcontrast")
add("occlude", "self-similar", lambda: _camouflage(True),
    "an object carrying a copy of the wall's texture: every patch of it has a twin behind", "occlusion lowcontrast")
add("occlude", "depth-swap", _swap, "two discs circle each other and change places in depth between two frames",
    "occlusion nframe")
add("occlude", "window", _window, "a moving scene seen through a hole in a resting wall", "occlusion")
add("occlude", "propeller", _propeller, "three blades sweep the frame, half a radian a frame", "occlusion rotation large flat")
add("occlude", "loom", lambda: scene(wall(1), body(Blob(80, 6), tex(2, "plum"), scale=grow(0.09))),
    "an object swells 9% a frame, covering the wall on every side", "occlusion scale")
add("occlude", "shrink", lambda: scene(wall(1), body(Blob(120, 6), tex(2, "plum"), scale=grow(-0.09))),
    "an object shrinks 9% a frame, uncovering the wall on every side", "occlusion scale")
add("occlude", "stack", _stack, "three depths, each moving its own way, overlapping at the centre", "occlusion")
add("occlude", "fence-moving", lambda: _fence(10.0, 0.0), "a fence slides across a resting object and wall", "occlusion periodic")
