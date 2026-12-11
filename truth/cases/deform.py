"""Surfaces that change shape: cloth, liquid, breath, vortex, haze. No part of the picture moves rigidly."""
from .kit import *


def _flag(v=(0.0, 0.0)):
    w = SmallWarp(waves((7, 12, 0.028, 0.008, 0.9, 0.0), (0, 6, 0.05, -0.02, 1.4, 1.0)))
    return Layer(tex(2, "red", contrast=0.6), Move(at((CX, CY), v)).warp(w), Rect(400, 240), name="flag")


def _ripple():
    w = SmallWarp(waves((2.5, 2.5, 0.06, 0.03, 0.8, 0.0), (1.5, -2.0, -0.04, 0.07, 1.1, 2.0), (1.0, 1.0, 0.11, 0.02, 1.6, 4.0)))
    return scene(Layer(tex(3, "teal"), Move(at((0, 0), (3.0, 1.0))).warp(w, side="screen")))


def _bulge():
    w = SmallWarp(bump(at((CX, CY), (22.0, 6.0)), 70.0, (0.0, -26.0)))
    return scene(Layer(tex(4, "sand"), still().warp(w)))


def _breathe():
    w = SmallWarp(pulse((CX, CY), 120.0, lambda t: 0.22 * math.sin(TAU * (t - MID) / 7.0)))
    return scene(Layer(tex(5, "skin", contrast=0.5), still().warp(w)))


def _vortex(rate):
    return scene(Layer(tex(6, "slate"), still().warp(Twist((CX, CY), lambda r, t, xp: rate * (t - MID) * xp.exp(-(r / 150.0) ** 2)))))


def _rows():
    return scene(Layer(tex(7, "moss"), still().warp(RowShift(lambda y, t, xp: 9.0 * (t - MID) * xp.sin(y / 55.0)))))


def _shimmer():
    w = SmallWarp(waves((0.7, 0.3, 0.21, 0.09, 2.1, 0.0), (0.2, 0.8, -0.13, 0.24, 2.9, 1.0), (0.5, 0.5, 0.05, 0.31, 1.7, 3.0)))
    return scene(Layer(tex(8, "sand"), Move(at((0, 0), (2.0, 0.0))).warp(w, side="screen")))


def _jelly():
    w = SmallWarp(waves((9, 3, 0.035, 0.012, 1.2, 0.0), (2, 8, -0.02, 0.04, 0.9, 2.0)))
    return scene(wall(1), Layer(col("plum"), Move(at((CX, CY), (9.0, -2.0))).warp(w), Blob(110, 9), name="jelly"))


add("deform", "flag", lambda: scene(wall(1), _flag()), "a cloth rippling in place over a resting wall", "nonrigid occlusion")
add("deform", "flag-moving", lambda: scene(wall(1, (-5.0, 0.0)), _flag((8.0, 3.0))),
    "a rippling cloth carried across a wall that moves the other way", "nonrigid occlusion")
add("deform", "ripple", _ripple, "a surface seen through moving water: the whole picture wobbles as it drifts", "nonrigid")
add("deform", "bulge", _bulge, "a bulge travels through a resting surface", "nonrigid")
add("deform", "breathe", _breathe, "a surface swells and relaxes about a point", "nonrigid scale accel")
add("deform", "vortex-slow", lambda: _vortex(0.06), "a slow whirl: rotation that dies away with distance", "nonrigid rotation")
add("deform", "vortex-fast", lambda: _vortex(0.3), "a fast whirl winding the surface up", "nonrigid rotation large")
add("deform", "rows", _rows, "bands of the surface slide sideways at different speeds, with no edge between them",
    "nonrigid shear")
add("deform", "shimmer", _shimmer, "heat haze: sub-pixel wobble over a slow drift", "nonrigid subpixel")
add("deform", "jelly", _jelly, "a flat-coloured blob wobbling as it travels: only its outline shows it", "nonrigid flat")
