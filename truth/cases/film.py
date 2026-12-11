"""Shots put together the way real ones are: several depths, a camera that moves, people, a shutter, grain. These are
the closest the catalogue comes to footage, with every pixel's motion still known."""
from .kit import *
from .people import face, torso, walker, hand, tone
from .hard import dash_parts, _swing

FILM = dict(shutter=0.5, grain=0.012)
GROUND = 230.0                                           # world units from the camera down to the ground


def _floor(z):
    """The screen row where the ground meets a plane at depth z."""
    return CY + 800.0 * GROUND / z


def _person(c, z, x, **kw):
    """A walker standing on the ground at depth z, in front of camera c."""
    s = 1.25 * 1000.0 / z
    return walker((x, _floor(z) - 95.0 * s), s=s, base=c.facing(z), **kw)


def _street():
    c = camera(pos=lambda t: (12.0 * (t - MID), 0.0, 0.0))
    far, mid = c.facing(3200.0), c.facing(1500.0)
    parts = [Layer(Gradient(col("sky"), col("paper"), 400, math.pi / 2), name="sky"),
             Layer(tex(1, "stone", fmin=1.0 / 120), far, HalfPlane(0, -1, -70), name="buildings"),
             Layer(col("night"), far, Stripes(46, 0.5) & Stripes(64, 0.55, math.pi / 2) & HalfPlane(0, -1, -85) & HalfPlane(0, 1, 250),
                   name="windows"),
             Layer(tex(2, "slate", fmin=1.0 / 600), c.ground(GROUND), HalfPlane(0, 1, 3200), name="road")]
    for i, x in enumerate((130.0, 610.0)):
        parts.append(Layer(tex(3, "wood", fmin=1.0 / 40), mid, Rect(16, 160).at(x, _floor(1500.0) - 78), name="trunk%d" % i))
        parts.append(Layer(tex(4 + i, "leaf", fmin=1.0 / 50), mid, Blob(64, 20 + i).at(x, _floor(1500.0) - 190), name="crown%d" % i))
    parts += _person(c, 1000.0, 300.0, flat=False, name="walker")
    parts.append(Layer(col("ink"), c.facing(420.0), Rect(30, 700).at(600, CY), name="pole"))
    return scene(parts, **FILM)


_talk = lambda t: 0.30 + 0.28 * math.sin(TAU * (t - MID) / 3.3 + 0.4)                 # noqa: E731


def _dialogue():
    sh = shake(3, 1.2)
    c = camera(yaw=lambda t: sh(t)[0] / 800.0, pitch=lambda t: sh(t)[1] / 800.0)
    back = c.facing(800.0, Move(at((0, 0), (-2.5, 0.0))))
    m = c.facing(800.0) @ Move(at((CX - 40, CY - 10), (1.0, 0.3)), lambda t: 0.03 * math.sin(TAU * (t - MID) / 9.0))
    lights = [Layer(Flat(tone(cn, 0.9)), back, Disc(r).at(x, y), mode="add", soft=9.0, opacity=0.5, name="light%d" % i)
              for i, (x, y, r, cn) in enumerate(((120, 90, 22, "gold"), (640, 130, 28, "cream"), (580, 300, 18, "teal"),
                                                 (60, 330, 25, "rust")))]
    return scene(Layer(tex(11, "night", fmin=1.0 / 150), back, soft=5.0, name="room"), lights,
                 Layer(tex(9, "navy", fmin=1.0 / 40), m, Rect(70, 200, 14).at(0, 190) | Ellipse(290, 120).at(0, 330), name="shoulders"),
                 Layer(tone("skin", 0.85), m, Rect(74, 90, 16).at(0, 150), name="neck"),
                 face(m, 1.7, talk=_talk, blink=lambda t: max(0.0, 1.0 - abs(t - 3.3) / 0.9),
                      gaze=smoothstep(1.0, 2.2, (0.0, 0.0), (0.7, 0.1))), grain=0.02, seed=21)


def _chase():
    v = 42.0
    m = Move(at((0, 0), (-v, 0.0)))
    return scene(Layer(tex(1, "stone"), m, name="wall"),
                 Layer(col("night"), m, Stripes(230, 0.35) & HalfPlane(0, -1, -120) & HalfPlane(0, 1, 340), name="doorways"),
                 Layer(tex(2, "slate", fmin=1.0 / 300), m, HalfPlane(0, -1, -375), name="ground"),
                 walker((CX - 30, 235.0), v=0.0, s=1.5, run=True, period=12.0, flat=False, name="runner"),
                 Layer(col("ink"), Move(at((0, 0), (-70.0, 0.0))), Stripes(540, 0.07), soft=3.0, name="posts"), **FILM)


def _crowd():
    c = camera(pos=lambda t: (3.0 * (t - MID), 0.0, 0.0))
    rs = np.random.RandomState(8)
    shirts = ["red", "teal", "gold", "plum", "cream", "denim", "moss", "rust", "steel"]
    trousers = ["navy", "ink", "wood", "slate", "olive"]
    who = sorted(((float(rs.uniform(850, 2300)), float(rs.uniform(60, 710)), int(rs.choice([-1, 1])), float(rs.uniform(0, TAU)), i)
                  for i in range(9)), reverse=True)
    parts = [Layer(Gradient(col("sky"), col("paper"), 400, math.pi / 2), name="sky"),
             Layer(tex(1, "sand", fmin=1.0 / 120), c.facing(3000.0), HalfPlane(0, -1, -110), name="wall"),
             Layer(tex(2, "stone", fmin=1.0 / 600), c.ground(GROUND), HalfPlane(0, 1, 3000), name="square")]
    for z, x, way, ph, i in who:
        parts += _person(c, z, x, facing=way, phase=ph, shirt=shirts[i], legs=trousers[i % 5], period=18.0 + 2.0 * (i % 3),
                         name="p%d" % i)
    return scene(parts, shutter=0.5, grain=0.01, seed=5)


def _foliage():
    def sway(k, ph):
        return SmallWarp(waves((3.0 * k, 2.0 * k, 0.03, 0.02, 0.9, ph), (1.0 * k, 3.0 * k, -0.02, 0.04, 1.3, 1.0 + ph)))
    far = Move(lambda t: (5.0 * math.sin(TAU * (t - MID) / 11.0), 0.0)).warp(sway(1.0, 0.0))
    near = Move(lambda t: (9.0 * math.sin(TAU * (t - MID) / 8.0 + 1.0), 2.0 * math.cos(TAU * (t - MID) / 6.0))).warp(sway(1.6, 2.0))
    return scene(Layer(Gradient(col("sky"), col("paper"), 500, math.pi / 2), name="sky"),
                 Layer(tex(2, "leaf", contrast=0.9), far, NoiseMask(5, 22.0, 0.45), name="far-leaves"),
                 walker((CX - 20, 250.0), s=1.5, flat=False, name="walker"),
                 Layer(tex(3, "moss", contrast=0.9), near, NoiseMask(9, 34.0, 0.75), soft=1.5, name="near-leaves"), grain=0.01, seed=6)


def _night():
    c = camera(pos=lambda t: (5.0 * (t - MID), 0.0, 0.0))
    far = c.facing(2600.0)
    lamps = [Layer(Flat(tone("gold", 1.3)), far, Disc(7).at(x, 150.0), mode="add", soft=5.0, name="lamp%d" % i)
             for i, x in enumerate((90.0, 290.0, 490.0, 690.0))]
    car = c.facing(1300.0, Move(at((CX + 60, 300.0), (-26.0, 0.0))))
    beams = [Layer(Flat((1.6, 1.5, 1.2)), car, Disc(9).at(dx, 0.0), mode="add", soft=7.0, name="beam%d" % i) for i, dx in enumerate((-34.0, 34.0))]
    return scene(Layer(tex(1, "night", fmin=1.0 / 150), far, name="street"),
                 Layer(tex(2, "night", fmin=1.0 / 600, contrast=0.5), c.ground(GROUND), HalfPlane(0, 1, 2600), name="road"), lamps,
                 Layer(tone("night", 0.5), car, Rect(120, 44, 14).at(0, -8), name="car"), beams,
                 _person(c, 950.0, 250.0, fill=tone("night", 0.25), name="walker"), grain=0.045, seed=7, shutter=0.5)


def _water():
    c = camera(pitch=-0.10)
    rip = SmallWarp(waves((0.0, 5.0, 0.0, 0.035, 0.8, 0.0), (0.0, 3.0, 0.004, 0.06, 1.3, 2.0), (2.0, 0.0, 0.003, 0.02, 0.6, 4.0)))
    boat = Move(at((CX - 60, 150.0), (6.0, 0.0)))
    flip = np.array([[1.0, 0.0, 0.0], [0.0, -1.0, 2.0 * 185.0], [0.0, 0.0, 1.0]])
    refl = Projective(lambda t: flip @ boat.H(t)).warp(SmallWarp(waves((4.0, 0.0, 0.0, 0.16, 1.1, 0.0), (2.5, 0.0, 0.0, 0.07, 0.7, 1.0))),
                                                       "screen")
    hull = Polygon([(-80, 0), (80, 0), (60, 30), (-60, 30)]) | Rect(8, 90).at(0, -45) | Polygon([(6, -88), (62, -8), (6, -8)])
    return scene(Layer(Gradient(col("paper"), col("sky"), 300, math.pi / 2), name="sky"),
                 Layer(tex(2, "moss", fmin=1.0 / 300), None, Blob(420, 6, rough=0.05, squash=0.12).at(CX, 150), name="shore"),
                 Layer(tex(3, "denim", fmin=1.0 / 900, drift=0.05), c.ground(180.0).warp(rip), name="water"),
                 Layer(tex(4, "cream", fmin=1.0 / 60), refl, hull, opacity=0.4, clips=[HalfPlane(0, -1, -185)], name="reflection"),
                 Layer(tex(4, "cream", fmin=1.0 / 60), boat, hull, name="boat"), grain=0.008, seed=8)


def _titles():
    t = Text(["THE LONG", "WAY ROUND"], 7.0).at(CX, CY)
    w = smoothstep(0.5, 4.5, 0.0, 1.0)
    return scene(Layer(tex(1, "slate"), Move(at((0, 0), (5.0, 1.0)), 0.0, grow(0.012)), name="plate"),
                 Layer(col("ink"), None, t.grow(3.0), opacity=w, name="title-edge"), Layer(col("cream"), None, t, opacity=w, name="title"),
                 Layer((0.0, 0.0, 0.0), None, Rect(W + 40, 58).at(CX, 29), name="bar-top"),
                 Layer((0.0, 0.0, 0.0), None, Rect(W + 40, 58).at(CX, H - 29), name="bar-foot"), grain=0.015, seed=9)


def _action():
    sh = shake(7, 7.0, periods=(6.1, 3.3, 2.3))
    c = camera(yaw=lambda t: sh(t)[0] / 800.0, pitch=lambda t: sh(t)[1] / 800.0)
    rs = np.random.RandomState(12)
    bits = []
    for i in range(16):
        a, sp = rs.uniform(0, TAU), rs.uniform(10, 34)
        p = at((520.0 + 2.5 * sp * math.cos(a), 250.0 + 2.5 * sp * math.sin(a)), (sp * math.cos(a), sp * math.sin(a)), (0.0, 4.0))
        bits.append(Layer(tex(40 + i, "brick") if i % 2 else col("ink"), c.facing(900.0, Move(p, lin(rs.uniform(0, 6), rs.uniform(-0.6, 0.6)))),
                          Blob(rs.uniform(7, 20), 60 + i), name="bit%d" % i))
    return scene(Layer(tex(1, "stone"), c.facing(1600.0, Move(at((0, 0), (-6.0, 0.0)))), name="wall"),
                 Layer(tex(2, "slate", fmin=1.0 / 600), c.ground(GROUND), HalfPlane(0, 1, 1600), name="ground"),
                 _person(c, 1000.0, 230.0, run=True, period=12.0, name="runner"), bits,
                 Layer(col("paper"), c.facing(700.0, Move(at((0, 0), (9.0, -4.0)))), matte=cloud(3, 120, 0.2, 1.6), opacity=0.8, name="smoke"),
                 gain=lambda t: 2.4 if abs(t - 3.0) < 0.2 else 1.0, shutter=0.5, grain=0.02, seed=10)


def _snow():
    c = camera(pos=lambda t: (4.0 * (t - MID), 0.0, 0.0))
    rs = np.random.RandomState(4)
    flakes = []
    for i in range(80):
        near = i % 3 == 0
        p = (rs.uniform(0, W), rs.uniform(0, H))
        v = (rs.uniform(-3, 2) - (5 if near else 1), 19.0 if near else 9.0)
        flakes.append(Layer(col("white"), Move(at(p, v)), Disc(4.0 if near else 1.9), opacity=0.85, soft=2.2 if near else 0.6, name="f%d" % i))
    return scene(Layer(tex(1, "slate", fmin=1.0 / 150), c.facing(2800.0), soft=3.0, name="far"),
                 Layer(tex(2, "paper", fmin=1.0 / 600, contrast=0.4), c.ground(GROUND), HalfPlane(0, 1, 2800), name="snowfield"),
                 _person(c, 1000.0, 330.0, facing=-1, flat=False, shirt="plum", name="walker"), flakes, shutter=0.5, grain=0.012, seed=11)


def _car():
    sh = shake(9, 2.0)
    c = camera(yaw=lambda t: sh(t)[0] / 800.0, pitch=lambda t: sh(t)[1] / 800.0)
    out = Camera(SIZE, 800.0, pos=lambda t: (0.0, 0.0, 34.0 * (t - MID)), yaw=lambda t: sh(t)[0] / 800.0,
                 pitch=lambda t: -0.14 + sh(t)[1] / 800.0)
    side = dict(e1=(0.0, 0.0, 1.0), e2=(0.0, 1.0, 0.0))
    reach = Move(at((575.0, 330.0), (-9.0, -5.0)), -0.5)
    return scene(Layer(Gradient(col("sky"), col("paper"), 260, math.pi / 2), name="sky"),
                 Layer(tex(2, "slate", fmin=1.0 / 900), out.ground(150.0), name="road"),
                 Layer(col("paper"), out.ground(150.0), Stripes(260, 0.5, math.pi / 2) & Band(7, axis=0), name="line"),
                 Layer(col("wood"), out.plane((-520.0, 0.0, 0.0), **side), Stripes(700, 0.04) & HalfPlane(0, 1, 150) & HalfPlane(0, -1, 420),
                       name="poles-left"),
                 Layer(col("wood"), out.plane((520.0, 0.0, 0.0), **side), Stripes(700, 0.04, 0.0, 350.0) & HalfPlane(0, 1, 150) & HalfPlane(0, -1, 420),
                       name="poles-right"),
                 dash_parts(c, _swing(4.0), outside=None),
                 Layer(col("ink"), c.facing(700.0), Ring(150, 26).at(150, 420), name="wheel"),
                 hand(c.facing(650.0) @ reach, 0.6, 0.2, 0.75, flat=False, name="hand"), shutter=0.5, grain=0.015, seed=12)


add("film", "street", _street, "a tracking shot along a street: buildings, trees, a walker and a near pole, each at its own depth",
    "film parallax occlusion figure blur grain thin")
add("film", "dialogue", _dialogue, "a close-up, hand-held: a face speaks, glances and blinks before a soft, dark room with lights",
    "film figure defocus grain nonrigid")
add("film", "chase", _chase, "the camera runs with a runner: the wall streams by 42 px a frame, posts flash past in front",
    "film figure blur large occlusion grain")
add("film", "crowd", _crowd, "nine people at different depths walk both ways across a square, passing in front of one another",
    "film figure many occlusion parallax")
add("film", "foliage", _foliage, "a walker seen through swaying leaves, more leaves behind", "film figure thin nonrigid occlusion")
add("film", "night", _night, "a dark street: lamps, a car's headlights crossing, a figure in silhouette, heavy grain",
    "film grain lowcontrast photometric figure")
add("film", "water", _water, "a boat glides over rippling water, its reflection broken by the ripples", "film nonrigid transparent perspective")
add("film", "titles", _titles, "a title fades up over a slow push-in, between black bars", "film overlay text photometric grain")
add("film", "action", _action, "a hand-held camera, a runner, flying debris, drifting smoke and a flash on one frame",
    "film figure blur many photometric transparent accel large")
add("film", "snow", _snow, "a walker crosses a snowfield while the camera tracks and snow falls at two depths", "film figure many small parallax blur")
add("film", "car", _car, "the dash fold in its setting: a moving car, the road streaming up to the windscreen, a hand reaching, the panel dropping open",
    "film hard perspective periodic occlusion figure blur grain")
