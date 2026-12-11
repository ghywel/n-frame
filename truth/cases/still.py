"""Nothing moves. Whatever an estimator reports here is false."""
from .kit import *

add("still", "wall", lambda: scene(wall(1)),
    "a textured wall at rest", "static")
add("still", "objects", lambda: scene(wall(2), body(Blob(70, 3), tex(4, "rust"), (250, 200)),
                                      body(Rect(150, 100, 10), "navy", (520, 250))),
    "a resting scene with a textured and a flat object", "static flat")
add("still", "grain", lambda: scene(wall(3), body(Disc(60), "cream"), grain=0.04, seed=11),
    "at rest under strong grain: the grain is the only thing that changes", "static grain")
add("still", "gradient", lambda: scene(Layer(Gradient(col("slate"), col("sand"), 900, 0.4))),
    "a smooth gradient at rest, with nothing to lock on to", "static flat")
