"""The whole frame translates: the simplest motion, from a quarter of a pixel to an eighth of the frame."""
from .kit import *

for v in (0.25, 0.5, 1, 2, 4, 8, 16, 32, 64, 96):
    add("pan", "x" + num(v), lambda v=v: scene(wall(1, (v, 0))),
        "the frame moves right %g px a frame" % v,
        "subpixel" if v < 1 else ("large" if v >= 32 else ""))
add("pan", "y8", lambda: scene(wall(2, (0, 8))), "the frame moves down 8 px a frame")
add("pan", "diag", lambda: scene(wall(3, (7.3, 4.1))), "the frame moves by (7.3, 4.1) px a frame: no whole pixels")
add("pan", "diag-fast", lambda: scene(wall(4, (-27.7, 19.2))), "the frame moves by (-27.7, 19.2) px a frame", "large")
add("pan", "smooth", lambda: scene(wall(5, (8, 0), fmax=0.03)),
    "a pan of a surface with no fine detail: only slow undulation to follow", "lowtexture")
add("pan", "fine", lambda: scene(wall(6, (8, 0), fmin=0.12)),
    "a pan of a surface with only fine detail: nothing coarse to find the big displacement with", "finetexture")
add("pan", "faint", lambda: scene(wall(7, (8, 0), contrast=0.08, chroma=0.0)),
    "a pan of a very low-contrast surface", "lowcontrast")
add("pan", "dark", lambda: scene(wall(8, (8, 0), "night")), "a pan of a dark surface", "lowcontrast")
add("pan", "clipped", lambda: scene(wall(9, (8, 0), "paper", contrast=1.2), gain=1.6),
    "a pan with the highlights clipped: detail vanishes into white and comes back", "photometric")
