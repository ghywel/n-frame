"""The suite: named cases, what each is for, and the cache of their rendered frames.

A case is a scene plus the times it is photographed at. Source frames are at t = 0 .. 5; the true in-between frames
(rendered clean, at the same instants an interpolator is asked for) are at every half frame and at 2.25 and 2.75.
The pair (2, 3) with its middle at 2.5 is the canonical one: paths in the catalogue are centred on t = 2.5.

Frames are cached as 8-bit arrays; motion truth is not cached, because it is cheap to recompute exactly from the
scene (Clip.flow and friends).
"""
import fnmatch
import hashlib
import importlib
import json
import math
import os
import time

import numpy as np

VERSION = "v1"
SRC = (0.0, 1.0, 2.0, 3.0, 4.0, 5.0)
MID = (0.5, 1.5, 2.5, 3.5, 4.5, 2.25, 2.75)
FAMILIES = ("still", "pan", "kin", "affine", "persp", "body", "deform", "accel", "occlude", "photo", "transp",
            "periodic", "aperture", "thin", "toon", "edit", "figure", "hard", "film", "disagree")


class Case:
    """family/name, a scene builder, and how to read the result.

    notes   one line: what the case isolates
    tags    words to select and group by
    alts    other answers that are also defensible here, each a tuple. List only what the pictures cannot settle:
            where an edge, a rim or the grain of a surface pins the motion down, a slip of one period is an error
            and is not listed. `layer` is a layer's name, a tuple of names, or None for every layer.
            The first group names a symmetry of a surface: a motion that lands on a point that looks the same is as
            right as the true one.
              ("slide", (dx, dy), layer[, period])   the surface looks the same along the material direction
                                     (dx, dy), so only motion across it can be seen (bars; the aperture problem);
                                     with a period, moving across by whole periods cannot be seen either
              ("lattice", (a1, a2), layer)   the surface repeats on the lattice spanned by material vectors a1, a2
              ("turn", step, layer[, centre])   the surface looks the same turned by `step` radians about its
                                     material centre (a wheel's spokes); step 0 means any angle (a plain disc)
            and the second group names another field outright:
              ("zero",[ layer])      nothing moved (the two frames show no change there)
              ("layer", name)        the motion of another layer present at the same pixels (a reflection, a
                                     shadow, the other side of a dissolve)
              ("flow", (vx, vy), layer)   this constant motion, where that layer shows (the motion of its outline
                                     when its material goes another way)
              ("scene", builder)     the truth of another scene (the smooth path behind a held cadence; the
                                     picture on the other side of a cut)
    flow    "owner" (score against the surface in front), or "free" (motion cannot be judged here: interpolation
            only)
    """

    def __init__(self, family, name, build, notes, tags="", alts=(), flow="owner", src=SRC, mid=MID):
        assert family in FAMILIES, family
        self.family, self.name, self.id = family, name, family + "/" + name
        self._build, self.notes = build, notes
        self.tags = tuple(tags.split()) if isinstance(tags, str) else tuple(tags)
        self.alts, self.flow_rule = tuple(alts), flow
        self.src, self.mid = tuple(src), tuple(mid)
        self._scene = None

    @property
    def scene(self):
        if self._scene is None:
            self._scene = self._build()
        return self._scene

    def drop(self):
        self._scene = None


CASES = {}
_loaded = False


def add(family, name, build, notes, tags="", **meta):
    c = Case(family, name, build, notes, tags, **meta)
    assert c.id not in CASES, "duplicate case " + c.id
    CASES[c.id] = c
    return c


def load_all():
    """Import every family's module, which registers its cases."""
    global _loaded
    if not _loaded:
        for fam in FAMILIES:
            importlib.import_module("truth.cases." + fam)
        _loaded = True
    return CASES


def select(patterns=None):
    """Cases matching any pattern: a glob on family/name ("kin/*", "*blob*"), a family name, or "tag:word"."""
    cases = list(load_all().values())
    if not patterns:
        return cases
    out = []
    for c in cases:
        for p in patterns:
            if p.startswith("tag:"):
                hit = p[4:] in c.tags
            else:
                hit = fnmatch.fnmatch(c.id, p) or c.family == p or fnmatch.fnmatch(c.id, p + "/*")
            if hit:
                out.append(c)
                break
    return out


# --- the cache ------------------------------------------------------------------------------------------------------
def cache_dir():
    root = os.environ.get("NFRAME_TRUTH_CACHE") or os.path.expanduser("~/np-scratch-int/n-frame/truth")
    return os.path.join(root, VERSION)


def _path(case):
    return os.path.join(cache_dir(), case.family, case.name + ".npz")


def alt_scenes(case):
    """The scenes named as alternative answers by the case, in order."""
    return [a[1]() for a in case.alts if a[0] == "scene"]


def render(case):
    """The case's frames, as a dict: src (n, H, W, 3) as photographed (with grain if the scene has any), mid
    (m, H, W, 3) clean, and alt0, alt1, ... (m, H, W, 3), the clean in-betweens of each alternative scene."""
    sc = case.scene
    out = {"src": np.stack([sc.frame_u8(t) for t in case.src]),
           "mid": np.stack([sc.frame_u8(t, clean=True) for t in case.mid])}
    for k, alt in enumerate(alt_scenes(case)):
        out["alt%d" % k] = np.stack([alt.frame_u8(t, clean=True) for t in case.mid])
    out["reg"] = np.stack([pack_regions(regions(sc, t, *pair_of(t))) for t in case.mid])
    return out


def digest(frames):
    h = hashlib.sha256()
    for k in sorted(frames):
        h.update(k.encode())
        h.update(np.ascontiguousarray(frames[k]).tobytes())
    return h.hexdigest()[:20]


def _build_one(cid):
    load_all()
    case = CASES[cid]
    t0 = time.time()
    frames = render(case)
    p = _path(case)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = p + ".tmp.npz"
    np.savez_compressed(tmp, src_t=np.array(case.src), mid_t=np.array(case.mid), **frames)
    os.replace(tmp, p)
    case.drop()
    return cid, digest(frames), list(frames["src"].shape[1:3]), time.time() - t0


def manifest_path():
    return os.path.join(cache_dir(), "manifest.json")


def read_manifest():
    try:
        with open(manifest_path()) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def build(cases, jobs=1, force=False, out=print):
    """Render the cases that are not cached yet (all of them with force). Returns how many were rendered."""
    man = read_manifest()
    todo = [c.id for c in cases if force or c.id not in man or not os.path.exists(_path(c))]
    if not todo:
        return 0
    os.makedirs(cache_dir(), exist_ok=True)
    done = 0

    def note(res):
        nonlocal done
        cid, dg, hw, secs = res
        man[cid] = {"digest": dg, "height": hw[0], "width": hw[1]}
        done += 1
        out("%4d/%d  %-34s %s" % (done, len(todo), cid, dg))

    if jobs > 1 and len(todo) > 1:
        import multiprocessing as mp
        with mp.get_context("spawn").Pool(jobs) as pool:
            for res in pool.imap_unordered(_build_one, todo):
                note(res)
    else:
        for cid in todo:
            note(_build_one(cid))
    ordered = {k: man[k] for k in sorted(man)}
    with open(manifest_path() + ".tmp", "w") as f:
        json.dump(ordered, f, indent=1)
    os.replace(manifest_path() + ".tmp", manifest_path())
    return done


class Clip:
    """A case with its frames in hand."""

    def __init__(self, case, src, mid, alts=(), reg=None):
        self.case, self.src, self.mid, self.alts, self.reg = case, src, mid, list(alts), reg
        self.size = (src.shape[2], src.shape[1])

    def regions(self, t):
        """The masks of regions() on the in-between at t, from the cache (without the two flow fields)."""
        return unpack_regions(self.reg[self.index(t)])

    @property
    def scene(self):
        return self.case.scene

    def index(self, t):
        """Where the in-between time t sits in `mid` (and in each of `alts`)."""
        for i, s in enumerate(self.case.mid):
            if abs(s - t) < 1e-9:
                return i
        raise KeyError("no in-between at t = %r" % (t,))

    def frame(self, t):
        """The cached frame at time t (a source time, or one of the in-between times)."""
        for times, arr in ((self.case.src, self.src), (self.case.mid, self.mid)):
            for i, s in enumerate(times):
                if abs(s - t) < 1e-9:
                    return arr[i]
        raise KeyError("no cached frame at t = %r" % (t,))

    def flow(self, t0, t1):
        return self.scene.flow(t0, t1)

    def flows(self, t0, times):
        return self.scene.flows(t0, times)


def load(case, make=True):
    """The case's clip, from the cache; rendered (and cached) first when it is not there and make is set."""
    p = _path(case)
    if not os.path.exists(p):
        if not make:
            raise FileNotFoundError(p)
        build([case], out=lambda *_: None)
    with np.load(p) as z:
        alts = [z[k] for k in sorted((k for k in z.files if k.startswith("alt")), key=lambda k: int(k[3:]))]
        return Clip(case, z["src"], z["mid"], alts, z["reg"])


# --- regions of a frame, for scoring ----------------------------------------------------------------------------------
def pair_of(tau):
    """The two source frames an in-between at tau lies between."""
    t0 = math.floor(tau + 1e-9)
    assert abs(tau - t0) > 1e-9, "t = %r is a source frame, not an in-between" % (tau,)
    return float(t0), float(t0 + 1)


_CLASS = ("none", "both", "only0", "only1", "neither")


def pack_regions(reg):
    """regions() as one byte a pixel: the class in the low bits, 8 added along motion boundaries."""
    code = np.zeros(reg["valid"].shape, dtype=np.uint8)
    for k, name in enumerate(_CLASS[1:], 1):
        code[reg[name]] = k
    return code | (reg["edge"].astype(np.uint8) << 3)


def unpack_regions(code):
    cls, edge = code & 7, (code & 8) != 0
    out = {name: cls == k for k, name in enumerate(_CLASS) if k}
    out.update(valid=cls != 0, edge=edge, interior=(cls == 1) & ~edge)
    return out



def dilate(mask, r):
    """Grow a mask by r pixels (a square neighbourhood)."""
    out = mask.copy()
    for axis in (0, 1):
        acc = out.copy()
        for d in range(1, r + 1):
            a = np.roll(out, d, axis)
            b = np.roll(out, -d, axis)
            if axis == 0:
                a[:d], b[-d:] = False, False
            else:
                a[:, :d], b[:, -d:] = False, False
            acc |= a | b
        out = acc
    return out


def motion_edges(owner, flow, r=3, jump=1.0):
    """Pixels within r of a place where the surface in front changes or the motion jumps by more than `jump`
    pixels between neighbours."""
    e = np.zeros(owner.shape, dtype=bool)
    for axis in (0, 1):
        d = np.diff(owner, axis=axis) != 0
        d |= np.hypot(np.diff(flow[0], axis=axis), np.diff(flow[1], axis=axis)) > jump
        if axis == 0:
            e[:-1] |= d
            e[1:] |= d
        else:
            e[:, :-1] |= d
            e[:, 1:] |= d
    return dilate(e, r)


def regions(scene, tau, t0, t1, r=3):
    """Masks on the frame at tau, for judging an in-between of the frames at t0 and t1:
        valid    a surface is there
        both     the point is seen in both source frames
        only0    seen in the frame at t0 only (it is about to be covered, or leaves)
        only1    seen in the frame at t1 only (it has just been uncovered, or enters)
        neither  seen in neither (only more frames, or invention, can fill it)
        edge     within r pixels of a motion boundary
        interior both, and not edge
    plus the two fields flow0 (tau -> t0) and flow1 (tau -> t1)."""
    f = scene.flows(tau, [t0, t1])
    v0, v1, valid = f["vis"][0], f["vis"][1], f["valid"]
    edge = motion_edges(f["owner"], f["flow"][0], r) | motion_edges(f["owner"], f["flow"][1], r)
    return {"valid": valid, "both": valid & v0 & v1, "only0": valid & v0 & ~v1, "only1": valid & ~v0 & v1,
            "neither": valid & ~v0 & ~v1, "edge": edge, "interior": valid & v0 & v1 & ~edge,
            "flow0": f["flow"][0], "flow1": f["flow"][1], "owner": f["owner"]}
