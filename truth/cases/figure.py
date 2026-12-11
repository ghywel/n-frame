"""Composite things made of many parts that move together and against each other: faces, torsos, walkers, a hand."""
from .kit import *
from .people import face, torso, walker, hand, bust


def _back(v=(0.0, 0.0), soft=2.0, seed=1, c="slate"):
    return Layer(tex(seed, c), Move(at((0, 0), v)), soft=soft, name="wall")


def _closeup(flat=False, v=(1.5, 0.5), **kw):
    m = Move(at((CX, CY - 10), v), lin(0.0, 0.004))
    return scene(_back((-2.0, 0.0)), Layer(tex(9, "navy", fmin=1.0 / 40) if not flat else col("navy"), m,
                                           Rect(70, 200, 14).at(0, 190) | Ellipse(290, 120).at(0, 330), name="shoulders"),
                 Layer(tone_skin(), m, Rect(74, 90, 16).at(0, 150), name="neck"), face(m, 1.7, flat=flat, **kw))


def tone_skin():
    return tuple(0.85 * v for v in col("skin"))


_talk = lambda t: 0.30 + 0.28 * math.sin(TAU * (t - MID) / 3.3 + 0.4)                 # noqa: E731
_blink = lambda t: max(0.0, 1.0 - abs(t - MID) / 0.45)                                # noqa: E731  shut at 2.5 only


def _torso(left, right, flat=False, fill=None, vb=(0.0, 0.0), sway=6.0, **kw):
    root = Move(lambda t: (CX + sway * math.sin(TAU * (t - MID) / 14.0), 150.0), lambda t: 0.03 * math.sin(TAU * (t - MID) / 14.0))
    return scene(_back(vb, 0.0, 2, "sand"), torso(root, 1.0, flat=flat, fill=fill, left=left, right=right,
                                                  breathe=lambda t: 0.012 * math.sin(TAU * (t - MID) / 9.0), **kw))


_wave = (lambda t: 2.25 + 0.12 * math.sin(TAU * (t - MID) / 8.0), lambda t: 0.25 + 0.75 * math.sin(TAU * (t - MID) / 8.0))
_hang = (lambda t: 0.14 + 0.05 * math.sin(TAU * (t - MID) / 11.0), 0.12)
_fold_l = (lambda t: 0.25 + 0.2 * math.sin(TAU * (t - MID) / 8.0), lambda t: -1.9 - 0.5 * math.sin(TAU * (t - MID) / 8.0))
_fold_r = (lambda t: 0.25 - 0.2 * math.sin(TAU * (t - MID) / 8.0), lambda t: -1.7 + 0.6 * math.sin(TAU * (t - MID) / 8.0 + 1.0))


def _walk(vb=(0.0, 0.0), track=False, **kw):
    """A walker over a wall; with track the camera follows, so the walker stays put and the wall streams by."""
    w = walker((CX, 235.0), s=1.5, **kw)
    if track:
        v = 90.0 * 1.5 * (0.80 if kw.get("run") else 0.46) * TAU / kw.get("period", 20.0)
        w = walker((CX, 235.0), v=0.0, s=1.5, **kw)
        vb = (-v, 0.0)
    return scene(wall(1, vb), Layer(tex(3, "moss", fmin=1.0 / 300), Move(at((0, 0), vb)), HalfPlane(0, -1, -375), name="ground"), w)


def _cross():
    return scene(wall(1), Layer(tex(3, "moss", fmin=1.0 / 300), None, HalfPlane(0, -1, -375), name="ground"),
                 walker((CX + 30, 238.0), s=1.45, facing=-1, shirt="teal", legs="wood", phase=1.3, name="far"),
                 walker((CX - 30, 242.0), s=1.5, name="near"))


def _hand(flat=True):
    root = Move(at((CX, 250.0), (3.0, -1.0)), lambda t: 0.08 * math.sin(TAU * (t - MID) / 10.0))
    sp = lambda t: 0.5 + 0.5 * math.sin(TAU * (t - MID) / 7.0)                        # noqa: E731
    return scene(_back((0.0, 0.0), 2.5, 4, "teal"), hand(root, sp, lambda t: 0.25 * (1.0 - sp(t)), 1.5, flat=flat))


add("figure", "face-talk", lambda: _closeup(talk=_talk, brow=lambda t: 0.5 * _talk(t)),
    "a face in close-up, speaking: the mouth opens and shuts in three frames while the head drifts", "figure nonrigid")
add("figure", "face-blink", lambda: _closeup(blink=smoothstep(1.4, 3.6, 0.0, 1.0)),
    "a face in close-up, the eyes closing over two frames", "figure nonrigid occlusion")
add("figure", "face-blink-missed", lambda: _closeup(blink=_blink),
    "a blink that falls between two frames: open in both, shut in the middle. No pair of frames can know",
    "figure nonrigid unknowable disagree", alts=(("scene", lambda: _closeup()),))
add("figure", "face-glance", lambda: _closeup(gaze=smoothstep(2.0, 3.0, (-1.0, 0.0), (1.0, 0.2))),
    "the eyes dart from one side to the other in a single frame", "figure small large")
add("figure", "face-turn", lambda: _closeup(turn=lin(0.0, 0.22), talk=0.1),
    "the head turns: the features slide across it and narrow while its outline hardly moves", "figure nonrigid")
add("figure", "face-flat", lambda: _closeup(flat=True, talk=_talk, v=(4.0, 1.0)),
    "a drawn face in plain colours, speaking, drifting 4 px a frame", "figure flat toon nonrigid")
add("figure", "face-nod-pan",
    lambda: scene(_back((10.0, 0.0), 1.5), torso(Move(at((CX, 215.0), (-2.0, 0.0))), 1.25,
                                                 tilt=lambda t: 0.16 * math.sin(TAU * (t - MID) / 6.0), talk=_talk)),
    "a figure nods and speaks while the background pans the other way", "figure occlusion nonrigid")
add("figure", "face-far",
    lambda: scene(wall(1, (-3.0, 0.0)), torso(Move(at((CX, 190.0), (14.0, 0.5))), 0.55, talk=_talk)),
    "a small figure crosses at 14 px a frame: its features are a few pixels each", "figure small occlusion")
add("figure", "torso-wave", lambda: _torso(_hang, _wave),
    "a person seen from the front, textured, breathing and swaying, one arm raised and waving", "figure articulated nonrigid")
add("figure", "torso-wave-flat", lambda: _torso(_hang, _wave, flat=True),
    "the same waving person in plain colours", "figure articulated flat")
add("figure", "torso-silhouette", lambda: _torso(_hang, _wave, fill="ink", vb=(7.0, 0.0)),
    "the same waving person as a black silhouette before a panning wall", "figure articulated flat occlusion")
add("figure", "torso-gesture", lambda: _torso(_fold_l, _fold_r),
    "both forearms move across the chest, one passing over the other", "figure articulated occlusion")
add("figure", "torso-breathe", lambda: _torso((0.14, 0.12), (0.14, 0.12), sway=2.0),
    "a person standing nearly still: breathing and a slow sway, motions of a pixel or less", "figure subpixel nonrigid")
add("figure", "walk", lambda: _walk(), "a person in plain colours walks across a resting wall: limbs swing past each other",
    "figure articulated flat occlusion")
add("figure", "walk-textured", lambda: _walk(flat=False), "the same walker in textured clothes", "figure articulated occlusion")
add("figure", "walk-tracked", lambda: _walk(track=True, fill="ink"),
    "the camera follows a walking silhouette: the body stays put, the limbs swing, the wall streams past",
    "figure articulated flat occlusion")
add("figure", "run", lambda: _walk(run=True, period=13.0), "a runner crosses the frame: wide, fast swings of every limb",
    "figure articulated flat occlusion large")
add("figure", "walkers-cross", _cross, "two walkers pass, one in front of the other, going opposite ways",
    "figure articulated flat occlusion many")
add("figure", "hand-spread", lambda: _hand(), "a hand opens and closes its fingers", "figure articulated flat thin")
add("figure", "hand-textured", lambda: _hand(False), "the same hand with the texture of skin", "figure articulated lowcontrast")
