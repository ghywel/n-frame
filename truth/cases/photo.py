"""What the camera and the light do: exposure, shadow, focus, shutter, grain. The surfaces move as before; the
picture of them changes for other reasons."""
from .kit import *


def _plain(v=(6.0, 0.0), **kw):
    return scene(wall(1, v), body(Blob(80, 3), tex(2, "rust"), (CX, CY), (-5.0, 2.0)), **kw)


def _dissolve():
    w = smoothstep(1.0, 4.0, 0.0, 1.0)
    return scene(wall(1, (8.0, 0.0), name="a"), Layer(tex(2, "teal"), Move(at((0, 0), (0.0, -6.0))), opacity=w, name="b"))


def _spot():
    return scene(wall(1), Layer(Flat(2.6), Move(at((CX, CY), (15.0, 3.0))), Disc(90), mode="gain", soft=18.0, name="light"))


def _shadow():
    return scene(wall(1, (6.0, 0.0)), Layer(Flat(0.3), Move(at((CX, CY), (-10.0, 2.0))), Blob(110, 4), mode="gain", soft=6.0,
                                            name="shadow"))


def _glint():
    return scene(wall(1, c="slate"), body(Rect(300, 200, 20), tex(2, "navy"), name="obj"),
                 Layer(Flat(0.9), Move(at((CX, CY), (14.0, 5.0))), Disc(26), mode="add", soft=9.0, name="glint"))


def _focus(bg_soft, fg_soft, vb=(10.0, 0.0), vf=(0.0, 0.0)):
    return scene(Layer(tex(1), Move(at((0, 0), vb)), soft=bg_soft, name="wall"),
                 Layer(tex(2, "gold"), Move(at((CX, CY), vf)), Blob(100, 5), soft=fg_soft, name="obj"))


def _wheel(shutter):
    return scene(wall(1), Layer(col("ink"), Move((CX, CY), lin(0.0, 0.2)), Spokes(10, 5, 20, 150) | Ring(155, 14) | Disc(24),
                                name="wheel"), shutter=shutter)


add("photo", "flicker", lambda: _plain(gain=keyed([1.0, 0.8, 1.15, 0.85, 1.2, 0.9])),
    "the exposure jumps by a fifth from frame to frame while the scene moves", "photometric")
add("photo", "fade-out", lambda: _plain(gain=smoothstep(1.0, 4.0, 1.0, 0.0)), "the picture fades to black as it moves", "photometric")
add("photo", "fade-in", lambda: _plain(gain=smoothstep(1.0, 4.0, 0.0, 1.0)), "the picture fades up from black as it moves", "photometric")
add("photo", "dissolve", _dissolve, "one moving scene dissolves into another moving a different way", "photometric transparent disagree",
    alts=(("layer", "a"), ("layer", "b")))
add("photo", "spotlight", _spot, "a pool of light glides over a resting wall: the light moves, the surface does not",
    "photometric disagree", alts=(("layer", "light"),))
add("photo", "shadow", _shadow, "a soft shadow crosses a moving wall the other way", "photometric disagree", alts=(("layer", "shadow"),))
add("photo", "glint", _glint, "a highlight slides across a resting object", "photometric disagree", alts=(("layer", "glint"),))
add("photo", "defocus-back", lambda: _focus(3.0, 0.0), "a sharp resting object before a moving, out-of-focus wall", "defocus occlusion")
add("photo", "defocus-front", lambda: _focus(0.0, 5.0, (0.0, 0.0), (14.0, 2.0)),
    "an out-of-focus object crosses a sharp wall: its edge is a wide soft band", "defocus occlusion")
add("photo", "focus-pull",
    lambda: _focus(smoothstep(0.5, 4.5, 4.0, 0.0), smoothstep(0.5, 4.5, 0.0, 4.0), (4.0, 0.0), (-3.0, 0.0)),
    "focus moves from the object to the wall while both drift", "defocus photometric")
for v in (8, 24, 48):
    add("photo", "blur-pan-%d" % v, lambda v=v: scene(wall(1, (v, 0.0)), shutter=0.5),
        "a pan of %d px a frame under a half-open shutter" % v, "blur" + (" large" if v >= 24 else ""))
add("photo", "blur-object", lambda: scene(wall(1), body(Blob(85, 3), tex(2, "rust"), v=(30.0, 4.0)), shutter=0.5),
    "an object crosses a resting wall at 30 px a frame under a half-open shutter", "blur occlusion large")
add("photo", "blur-wheel", lambda: _wheel(0.5), "a spoked wheel turning under a half-open shutter", "blur rotation periodic")
add("photo", "blur-full", lambda: scene(wall(1, (16.0, 0.0)), body(Blob(85, 3), tex(2, "rust"), v=(-12.0, 3.0)), shutter=1.0),
    "a fully open shutter: every frame smears into the next", "blur occlusion")
add("photo", "grain-weak", lambda: _plain((8.0, 0.0), grain=0.015, seed=3), "a moving scene under light grain", "grain")
add("photo", "grain-strong", lambda: _plain((8.0, 0.0), grain=0.05, seed=4), "a moving scene under heavy grain", "grain")
add("photo", "low-light", lambda: _plain((6.0, 0.0), gain=0.07, grain=0.03, seed=5), "a dim, grainy moving scene", "grain lowcontrast")
add("photo", "blown", lambda: _plain((8.0, 0.0), gain=2.4), "an over-exposed moving scene: much of it clipped to white",
    "photometric lowcontrast")
add("photo", "veil", lambda: _plain((8.0, 0.0), gain=0.6, lift=0.2), "a moving scene behind a veil of flare", "photometric lowcontrast")
