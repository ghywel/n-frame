"""The two shots no interpolator has got right, each taken apart into a ladder of single changes.

head-pan    a wall carrying a grid pans one way while a head-and-shoulders silhouette in front of it goes the other.
            The grid repeats, so a search finds many matches; the silhouette is plain, so nothing inside it says how
            it moves; and the strip of wall that its edge uncovers has to be invented from one frame.
dash-fold   a panel of horizontal slats in a dashboard, hinged along its foot, swings open and down toward the
            camera in a few frames. The slats repeat, the panel foreshortens as it falls so the slats crowd together,
            each row moves a different distance (many times the slat spacing at the top, nothing at the hinge), the
            motion speeds up and slows down inside the move, and a cavity appears behind it."""
from .kit import *
from .people import bust, torso

GRID = 32.0


def _head_pan(vb=(8.0, 0.0), vh=(-6.0, 0.0), fill="ink", period=GRID, noise_=True, grid_=True, soft=0.0, head=None, ab=(0.0, 0.0),
              bob=0.0, **kw):
    m = Move(at((0, 0), vb, ab))
    back = [Layer(tex(1, "sand") if noise_ else col("sand"), m, soft=soft, name="wall")]
    if grid_:
        back.append(Layer(col("ink"), m, grid(period, period * 5.0 / 32.0), soft=soft, name="grid"))
    hm = Move(lambda t: (CX + 20.0 + vh[0] * (t - MID), 262.0 + vh[1] * (t - MID) + bob * math.sin(TAU * (t - MID) / 5.0)))
    if head == "face":
        front = torso(Move(lambda t: (CX + 20.0 + vh[0] * (t - MID), 275.0 + vh[1] * (t - MID))), 1.5, name="head")
    else:
        front = [Layer(tex(5, fill, fmin=1.0 / 60) if head == "textured" else col(fill), hm, bust(1.0, 7 if head == "gnarly" else None),
                       name="head")]
    return scene(back, front, **kw)


def _lattice(period=GRID):
    return (("lattice", ((period, 0.0), (0.0, period)), ("wall", "grid")),)


add("hard", "head-pan", lambda: _head_pan(),
    "the head pan: a gridded wall pans right 8 px a frame behind a black head and shoulders moving left 6",
    "hard occlusion periodic flat")
for v in (4, 12, 16, 24, 32):
    words = {16: " (half the grid's period)", 32: " (exactly the grid's period)"}.get(v, "")
    add("hard", "head-pan-bg%d" % v, lambda v=v: _head_pan((float(v), 0.0)),
        "the head pan with the wall moving %d px a frame%s" % (v, words), "hard occlusion periodic flat" + (" large" if v >= 24 else ""))
add("hard", "head-pan-fast", lambda: _head_pan((18.0, 0.0), (-18.0, 0.0)), "the head pan with wall and head each moving 18 px a frame",
    "hard occlusion periodic flat large")
add("hard", "head-pan-still-head", lambda: _head_pan((8.0, 0.0), (0.0, 0.0)), "the head pan with the head at rest",
    "hard occlusion periodic flat")
add("hard", "head-pan-grey", lambda: _head_pan(fill="stone"),
    "the head pan with a silhouette of the wall's own brightness: its edge is faint", "hard occlusion periodic flat lowcontrast")
add("hard", "head-pan-textured", lambda: _head_pan(fill="slate", head="textured"), "the head pan with a textured silhouette",
    "hard occlusion periodic")
add("hard", "head-pan-face", lambda: _head_pan(head="face"), "the head pan with a whole person: face, hair, clothes",
    "hard occlusion periodic figure")
add("hard", "head-pan-gnarly", lambda: _head_pan(head="gnarly"), "the head pan with a ragged, hair-like outline to the head",
    "hard occlusion periodic flat")
add("hard", "head-pan-grid-only", lambda: _head_pan(noise_=False),
    "the head pan with a plain wall under the grid: nothing but the repeating pattern to match", "hard occlusion periodic flat disagree",
    alts=_lattice())
add("hard", "head-pan-noise-only", lambda: _head_pan(grid_=False), "the head pan without the grid: the wall's grain alone",
    "hard occlusion flat")
add("hard", "head-pan-fine", lambda: _head_pan(period=16.0), "the head pan with a grid of half the pitch (16 px): the wall moves half a period",
    "hard occlusion periodic flat")
add("hard", "head-pan-coarse", lambda: _head_pan(period=64.0), "the head pan with a grid of twice the pitch (64 px)",
    "hard occlusion periodic flat")
add("hard", "head-pan-blur", lambda: _head_pan(shutter=0.5), "the head pan under a half-open shutter", "hard occlusion periodic flat blur")
add("hard", "head-pan-grain", lambda: _head_pan(grain=0.03, seed=11), "the head pan under grain", "hard occlusion periodic flat grain")
add("hard", "head-pan-bob", lambda: _head_pan(bob=7.0), "the head pan with the head bobbing as it goes", "hard occlusion periodic flat accel")
add("hard", "head-pan-defocus", lambda: _head_pan(soft=2.5), "the head pan with the wall out of focus", "hard occlusion periodic flat defocus")
add("hard", "head-pan-reverse", lambda: _head_pan((-8.0, 0.0), (6.0, 0.0)), "the head pan mirrored: wall left, head right",
    "hard occlusion periodic flat")
add("hard", "head-pan-vertical", lambda: _head_pan((0.0, 8.0), (0.0, -3.0)), "the head pan turned: the wall moves down, the head up",
    "hard occlusion periodic flat")
add("hard", "head-pan-accel", lambda: _head_pan(ab=(3.0, 0.0)), "the head pan with the wall speeding up 3 px a frame each frame",
    "hard occlusion periodic flat accel nframe")


# --- the dash fold ---------------------------------------------------------------------------------------------------
PW, PH, PX, PY = 360.0, 150.0, 384.0, 290.0             # the panel: width, height, centre
OPEN = 1.25                                             # how far it swings, radians


def _swing(frames, steady=False):
    if steady:
        return lambda t: OPEN * min(max(0.5 + (t - MID) / frames, 0.0), 1.0)
    return smoothstep(MID - frames / 2.0, MID + frames / 2.0, 0.0, OPEN)


def dash_parts(c, ang, period=14.0, rim=True, face="bars", lit=False, hinge="foot", outside=(0.0, 0.0)):
    """The dashboard as layers in front of the camera c, its panel swung open by ang(t) radians. `outside` is the
    velocity of the view above the dash, or None to leave that layer out."""
    lo, hi = (0.02, 0.02, 0.025), (0.36, 0.36, 0.38)
    if face == "bars":
        fill = bars(period, 0.0 if hinge == "side" else math.pi / 2, 0.5, lo, hi)
    elif face == "grille":
        fill = Product(bars(period, math.pi / 2, 0.5, (0.15, 0.15, 0.16), (1.0, 1.0, 1.0)), bars(period, 0.0, 0.5, lo, hi))
    else:
        fill = tex(33, "steel", fmin=1.0 / 80)
    if hinge == "foot":                                                              # falls open toward the camera
        m, at_ = c.hinged(PY + PH / 2, 800.0, lambda t: -ang(t)), (PX, -PH / 2)
    elif hinge == "head":                                                            # lifts like a visor
        m, at_ = c.hinged(PY - PH / 2, 800.0, ang), (PX, PH / 2)
    else:                                                                            # a door on a vertical hinge
        m, at_ = c.swung(PX - PW / 2, 800.0, ang), (PW / 2, PY)
    shade = (lambda t, x, y, u, xp: (0.55 + 0.75 * math.sin(ang(t))) + 0.0 * x) if lit else None
    body_ = Rect(PW, PH).at(*at_)
    parts = []
    if outside is not None:
        parts.append(Layer(tex(32, "sky", contrast=0.5), c.facing(800.0, Move(at((0, 0), outside))), name="outside"))
    parts += [Layer(tex(31, "night", contrast=0.6), c.facing(860.0), Rect(PW + 30, PH + 30).at(PX, PY), name="cavity"),
              Layer(col("gold"), c.facing(860.0), Disc(13).at(PX - 110, PY + 20), name="dial-a"),
              Layer(col("red"), c.facing(860.0), Disc(13).at(PX, PY + 20), name="dial-b"),
              Layer(col("teal"), c.facing(860.0), Disc(13).at(PX + 110, PY + 20), name="dial-c"),
              Layer(col("white"), c.facing(860.0), Text("EJECT", 3.0).at(PX, PY - 30), name="label"),
              Layer(tex(21, "slate", contrast=0.5, fmin=1.0 / 120), c.facing(800.0),
                    HalfPlane(0, -1, -200) - Rect(PW - 6, PH - 6).at(PX, PY), name="dash"),
              Layer(fill, m, body_, shade=shade, name="panel")]
    if rim:
        parts.append(Layer(col("steel"), m, body_ - Rect(PW - 16, PH - 16).at(*at_), shade=shade, name="rim"))
    return parts


def _dash(frames=4.0, steady=False, wander=0.0, period=14.0, rim=True, face="bars", lit=False, hinge="foot", outside=(0.0, 0.0),
          **kw):
    if wander:
        sh = shake(5, wander)
        c = camera(yaw=lambda t: sh(t)[0] / 800.0, pitch=lambda t: sh(t)[1] / 800.0)
    else:
        c = camera()
    return scene(dash_parts(c, _swing(frames, steady), period, rim, face, lit, hinge, outside), **kw)


_along = {"foot": (1.0, 0.0), "head": (1.0, 0.0), "side": (0.0, 1.0)}


def _dash_case(name, notes, tags="", **kw):
    hinge = kw.get("hinge", "foot")
    alts = (("slide", _along[hinge], "panel"),) if kw.get("face", "bars") == "bars" else ()
    add("hard", name, lambda: _dash(**kw), notes, "hard perspective periodic occlusion accel nframe " + tags, alts=alts)


_dash_case("dash-fold", "the dash fold: a slatted panel hinged at its foot swings open and down in four frames")
_dash_case("dash-fold-12f", "the dash fold taking twelve frames", frames=12.0)
_dash_case("dash-fold-6f", "the dash fold taking six frames", frames=6.0)
_dash_case("dash-fold-2p5f", "the dash fold taking two and a half frames", "large", frames=2.5)
_dash_case("dash-fold-p8", "the dash fold with slats 8 px apart", period=8.0)
_dash_case("dash-fold-p24", "the dash fold with slats 24 px apart", period=24.0)
_dash_case("dash-fold-bare", "the dash fold without the panel's rim: slats to the very edge", rim=False)
_dash_case("dash-fold-plain", "the dash fold with a textured panel instead of slats: the same motion without the repeat", face="plain")
_dash_case("dash-fold-grille", "the dash fold with a grille of slats both ways", face="grille")
_dash_case("dash-fold-lit", "the dash fold with the panel brightening as it tips toward the light", "photometric", lit=True)
_dash_case("dash-fold-blur", "the dash fold under a half-open shutter", "blur", shutter=0.5)
_dash_case("dash-fold-grain", "the dash fold under grain", "grain", grain=0.03, seed=12)
_dash_case("dash-fold-steady", "the dash fold at a steady rate of turn, with no easing in or out", steady=True)
_dash_case("dash-fold-head", "the same panel hinged along its head, lifting like a visor", hinge="head")
_dash_case("dash-fold-door", "the same panel with upright slats, hinged at its side like a door", hinge="side")
_dash_case("dash-fold-moving", "the dash fold while the view outside streams past", outside=(14.0, 0.0))
_dash_case("dash-fold-shake", "the dash fold from a hand-held camera", wander=3.0)
