"""Planes in depth and a camera that moves among them: perspective, parallax, hinges."""
from .kit import *


def _dolly_wall():
    c = camera(pos=lambda t: (0.0, 0.0, 14.0 * (t - MID)))
    return scene(Layer(tex(1), c.facing(800.0)))


def _layers(pos):
    c = camera(pos=pos)
    return scene(Layer(tex(2), c.facing(2400.0), name="far"),
                 Layer(tex(3, "rust"), c.facing(1300.0), Blob(95, 4).at(250, 230), name="mid"),
                 Layer(tex(5, "moss"), c.facing(1300.0), Rect(150, 110, 12).at(470, 150), name="mid2"),
                 Layer(col("navy"), c.facing(800.0), Rect(110, 300, 10).at(590, 260), name="near"))


def _ground(yaw=0.0, roll=0.0, speed=18.0):
    c = camera(pos=lambda t: (0.0, 0.0, speed * (t - MID)), yaw=lin(0.0, yaw), roll=lin(0.0, roll), pitch=-0.04)
    return scene(Layer(Gradient(col("sky"), col("paper"), 500, math.pi / 2)),
                 Layer(tex(6, "moss", fmin=1.0 / 500), c.ground(130.0), name="ground"))


def _yaw_wall():
    c = camera(yaw=lin(0.0, 0.012))
    a = math.radians(35.0)
    return scene(Layer(tex(7, "sand"), c.plane((-300.0, -216.0, 900.0), (math.cos(a), 0.0, math.sin(a)), (0.0, 1.0, 0.0))))


def _door(phi):
    c = camera()
    m = c.swung(250.0, 800.0, phi)
    return scene(wall(8, c="sand"), Layer(tex(9, "wood", fmin=1.0 / 80), m, Rect(230, 330).at(115, 216), name="door"),
                 Layer(col("gold"), m, Disc(11).at(200, 226), name="knob"))


def _fold(phi):
    c = camera()
    return scene(wall(10, c="slate"), Layer(tex(11, "cream"), c.hinged(330.0, 800.0, phi), Rect(420, 240).at(384, -120),
                                            name="panel"))


def _corridor():
    c = camera(pos=lambda t: (0.0, 0.0, 26.0 * (t - MID)))
    side = dict(e1=(0.0, 0.0, 1.0), e2=(0.0, 1.0, 0.0))
    return scene(Layer(tex(12, "night"), c.facing(9000.0), name="end"),
                 Layer(tex(13, "wood", fmin=1.0 / 400), c.ground(150.0), Band(275.0, axis=0), name="floor"),
                 Layer(tex(14, "cream", fmin=1.0 / 400), c.ground(-150.0), Band(275.0, axis=0), name="ceiling"),
                 Layer(tex(15, "brick", fmin=1.0 / 400), c.plane((-260.0, 0.0, 0.0), **side), Band(150.0, axis=1),
                       name="left"),
                 Layer(tex(16, "slate", fmin=1.0 / 400), c.plane((260.0, 0.0, 0.0), **side), Band(150.0, axis=1),
                       name="right"))


def _roll():
    c = camera(pos=lambda t: (0.0, 0.0, 14.0 * (t - MID)), roll=lin(0.0, 0.03))
    return scene(Layer(tex(17), c.facing(800.0)))


def _vertigo():
    c = camera(pos=lambda t: (0.0, 0.0, -40.0 * (t - MID)), f=lambda t: 800.0 + 40.0 * (t - MID))
    return scene(Layer(tex(18), c.facing(3200.0), name="far"),
                 Layer(tex(19, "plum"), c.facing(800.0), Blob(120, 6, squash=1.3).at(384, 240), name="subject"))


add("persp", "dolly-wall", _dolly_wall, "the camera moves toward a wall: growth without parallax", "scale")
add("persp", "dolly-layers", lambda: _layers(lambda t: (0.0, 0.0, 30.0 * (t - MID))),
    "the camera moves forward through three depths: each grows at its own rate and covers the next", "scale occlusion parallax")
add("persp", "truck-layers", lambda: _layers(lambda t: (12.0 * (t - MID), 0.0, 0.0)),
    "the camera moves sideways past three depths: parallax", "occlusion parallax")
add("persp", "crane-layers", lambda: _layers(lambda t: (5.0 * (t - MID), -9.0 * (t - MID), 12.0 * (t - MID))),
    "the camera moves up, across and in at once past three depths", "occlusion parallax scale")
add("persp", "ground-forward", lambda: _ground(), "over a ground plane toward the horizon: speed falls with distance",
    "perspective")
add("persp", "ground-turn", lambda: _ground(yaw=0.012), "over a ground plane while turning", "perspective rotation")
add("persp", "ground-bank", lambda: _ground(yaw=0.006, roll=0.02), "over a ground plane while banking: the horizon tilts",
    "perspective rotation")
add("persp", "yaw-wall", _yaw_wall, "the camera pans across a wall that recedes at an angle", "perspective")
add("persp", "door-slow", lambda: _door(lin(0.5, 0.06)), "a door swings toward the camera slowly",
    "perspective occlusion")
add("persp", "door-fast", lambda: _door(smoothstep(1.0, 4.0, 0.0, 1.25)), "a door swings open in three frames",
    "perspective occlusion large accel")
add("persp", "fold-slow", lambda: _fold(lin(-0.6, -0.08)), "a textured flap hinged along its foot tips toward the camera",
    "perspective occlusion")
add("persp", "corridor", _corridor, "down a corridor: floor, ceiling and both walls stream outward from the far end",
    "perspective")
add("persp", "roll-forward", _roll, "the camera rolls while it moves toward a wall", "rotation scale")
add("persp", "vertigo", _vertigo, "a dolly zoom: the subject holds its size while the wall behind it swells",
    "scale occlusion parallax")
