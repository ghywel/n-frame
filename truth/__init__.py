"""Ground truth for motion: synthetic scenes whose every pixel's motion is known exactly.

    from truth import *            # the scene language: Scene, Layer, motions, shapes, textures, paths
    python3 -m truth --help        # build, check, list, view and score the suite

See README.md for the tour and STATE.md for where the work stands.
"""
from .core import (NP, PI, TAU, Backend, R, S, Sh, T, add, fn, gray, hold, piecewise, poly, rgb, rot3, shake, sine,
                   smoothstep, srgb_decode, srgb_encode, vec)
from .motion import (Camera, Cylinder, Motion, Move, Projective, RowShift, SmallWarp, Sphere, Twist, Warped, bump,
                     pulse, spin, still, sum_fields, waves)
from .scene import Layer, Scene
from .shape import (Band, Blob, Capsule, Disc, Dots, Ellipse, HalfPlane, NoiseMask, Polygon, Rect, Ring, Shape, Spokes,
                    Stripes, Text, checker, grid)
from .texture import (Cloud, Fade, Flat, Gradient, Product, Spectrum, Sum, Texture, Waves, bars, cloud, flat, noise)
