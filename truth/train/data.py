"""A training set: random scenes, photographed, with the exact fields a loss can ask for.

    python3 -I truth/__main__.py dataset DIR --count 6000 [--start 0] [--size 448x256] [--seed 0] [-j 6]

Sample i is the scene truth.sample.draw(i, mix) (`--mix any`, the default, is sample.sample; `--mix front` its
narrower draw of the head pan's kind of shot): frames at t = 1, 2, 3 and 4 as the camera gives them (blur, grain), the
clean in-between at tau (2.5 for half the samples, anywhere from 2.1 to 2.9 for the rest), the exact motion of every
point of the in-between to frames 2 and 3, and whether it can be seen there. A set is a range of indices, written in
shards that are skipped when they are already there, so a run that stops carries on where it was.

    img-<k>.npy    (n, 5, H, W, 3) uint8   frames 1, 2, 3, 4 and the in-between
    flow-<k>.npy   (n, 4, H, W) int16      from the in-between to frame 2 (dx, dy) and to frame 3 (dx, dy), in 1/64 px
    vis-<k>.npy    (n, H, W) uint8         bit 0: the motion is defined; bit 1: seen in frame 2; bit 2: seen in frame 3
    meta-<k>.npy   (n, 4) float32          tau, index, attempt, and how well the truth explains the picture (dB)

`dataset DIR --far` adds, for the same samples, where each point of the in-between is in the two frames outside the
pair. With the motions above that is its place in all four frames: its whole path, and so its acceleration.

    far-<k>.npy    (n, 4, H, W) int16      from the in-between to frame 1 (dx, dy) and to frame 4 (dx, dy), in 1/64 px
    fvis-<k>.npy   (n, H, W) uint8         bit 0: both are defined; bit 1: seen in frame 1; bit 2: seen in frame 4

The scenes are built again from their indices for this, so it must be run with the sample.py the set was drawn
with; it checks (the motions to frames 2 and 3 are worked out again and compared with the ones on disk).

Needs numpy only. Reading (`Set`) maps the files, so a set far larger than memory costs nothing to open.
"""
import glob
import json
import multiprocessing as mp
import os

import numpy as np

from .. import sample, viz

SHARD = 64
STEP = 64.0                                          # flow is stored in 1 / STEP px
REACH = 500.0                                        # px; beyond this a motion is marked undefined
TIMES = (1.0, 2.0, 3.0, 4.0)


def tau_of(index, seed=0):
    rs = np.random.RandomState([seed & 0x7fffffff, index & 0x7fffffff, 77])
    return 2.5 if rs.uniform() < 0.5 else 2.0 + float(np.round(rs.uniform(0.1, 0.9), 3))


def make(index, size=(448, 256), seed=0, mix="any"):
    """One sample: (img, flow, vis, meta)."""
    tau, err = tau_of(index, seed), None
    for attempt in range(4):
        try:
            sc = sample.draw(index, size, seed, attempt, mix)
            img = np.stack([sc.frame_u8(t) for t in TIMES] + [sc.frame_u8(tau, clean=True)])
            f = sc.flows(tau, [2.0, 3.0])
            fl = np.concatenate(f["flow"]).astype(np.float64)
            ok = f["valid"] & np.isfinite(fl).all(axis=0) & (np.abs(np.nan_to_num(fl)).max(axis=0) < REACH)
            fl = np.where(ok[None], np.nan_to_num(fl), 0.0)
            vis = ok.astype(np.uint8) | ((f["vis"][0] & ok).astype(np.uint8) << 1) | ((f["vis"][1] & ok).astype(np.uint8) << 2)
            if not np.isfinite(img.astype(np.float64)).all() or ok.mean() < 0.5:
                raise ValueError("no usable truth")
            w = tau - 2.0                                                            # how well the truth explains the picture
            a, b = viz.warp(img[1] / 255.0, fl[:2]), viz.warp(img[2] / 255.0, fl[2:])
            both = (vis == 7)
            e = ((1 - w) * a + w * b - img[4] / 255.0)[both]
            db = -10.0 * np.log10(max(float((e * e).mean()), 1e-10)) if both.sum() > 64 else 0.0
            return img, np.rint(fl * STEP).astype(np.int16), vis, np.array([tau, index, attempt, db], dtype=np.float32)
        except Exception as e:                                                       # draw the scene again, differently
            err = e
    raise RuntimeError("sample %d could not be drawn: %r" % (index, err))


def _shard(job):
    root, k, start, n, size, seed, mix = job
    name = lambda what: os.path.join(root, "%s-%06d.npy" % (what, k))               # noqa: E731
    if all(os.path.exists(name(w)) for w in ("img", "flow", "vis", "meta")):
        return k, 0
    parts = [make(start + i, size, seed, mix) for i in range(n)]
    for j, what in enumerate(("img", "flow", "vis", "meta")):
        tmp = name(what) + ".tmp.npy"
        np.save(tmp, np.stack([p[j] for p in parts]))
        os.replace(tmp, name(what))
    return k, n


def build(root, count, start=0, size=(448, 256), seed=0, jobs=1, out=print, mix="any"):
    os.makedirs(root, exist_ok=True)
    info = {"start": start, "count": count, "size": list(size), "seed": seed, "shard": SHARD, "times": list(TIMES), "step": STEP}
    if mix != "any":
        info["mix"] = mix
    p = os.path.join(root, "set.json")
    if os.path.exists(p):
        old = json.load(open(p))
        if any(old.get(k, "any" if k == "mix" else None) != info.get(k, "any" if k == "mix" else None) for k in ("start", "size", "seed", "shard", "mix")):
            raise SystemExit("%s holds a different set: %s" % (root, old))
        info["count"] = max(count, old["count"])
    json.dump(info, open(p, "w"), indent=1)
    work = [(root, k, start + k * SHARD, min(SHARD, count - k * SHARD), size, seed, mix) for k in range((count + SHARD - 1) // SHARD)]
    done = made = 0
    with mp.get_context("spawn").Pool(jobs) as pool:
        for k, n in pool.imap_unordered(_shard, work):
            done, made = done + 1, made + n
            if out and (done % 8 == 0 or done == len(work)):
                out("  %d of %d shards (%d samples drawn this run)" % (done, len(work), made))
    return info


def _far(job):
    root, k, size, seed, mix = job
    name = lambda what: os.path.join(root, "%s-%s.npy" % (what, k))                  # noqa: E731
    if os.path.exists(name("far")) and os.path.exists(name("fvis")):
        return k, 0
    meta, near = np.load(name("meta")), np.load(name("flow"), mmap_mode="r")
    far, fvis = [], []
    for j, (_, index, attempt, _) in enumerate(meta):
        index, attempt = int(round(float(index))), int(round(float(attempt)))
        f = sample.draw(index, size, seed, attempt, mix).flows(tau_of(index, seed), [1.0, 2.0, 3.0, 4.0])
        fl = np.concatenate(f["flow"]).astype(np.float64)
        ok = f["valid"] & np.isfinite(fl).all(axis=0) & (np.abs(np.nan_to_num(fl)).max(axis=0) < REACH)
        fl = np.where(ok[None], np.nan_to_num(fl), 0.0)
        was = (np.asarray(near[j]) != 0).any(axis=0)                                # the same scene as the one on disk?
        again = np.rint(fl[2:6] * STEP)
        if np.abs(again - near[j])[:, ok & was].max(initial=0.0) > 1.0:
            raise RuntimeError("sample %d is not the scene this set was drawn from: sample.py has changed" % index)
        far.append(np.rint(fl[[0, 1, 6, 7]] * STEP).astype(np.int16))
        fvis.append(ok.astype(np.uint8) | ((f["vis"][0] & ok).astype(np.uint8) << 1) | ((f["vis"][3] & ok).astype(np.uint8) << 2))
    for what, arr in (("far", far), ("fvis", fvis)):
        tmp = name(what) + ".tmp.npy"
        np.save(tmp, np.stack(arr))
        os.replace(tmp, name(what))
    return k, len(far)


def add_far(root, jobs=1, out=print):
    """Write far-<k>.npy and fvis-<k>.npy for every shard of the set that is there."""
    info = json.load(open(os.path.join(root, "set.json")))
    work = [(root, os.path.basename(p)[5:-4], tuple(info["size"]), info["seed"], info.get("mix", "any"))
            for p in sorted(glob.glob(os.path.join(root, "meta-*.npy")))]
    done = made = 0
    with mp.get_context("spawn").Pool(jobs) as pool:
        for k, n in pool.imap_unordered(_far, work):
            done, made = done + 1, made + n
            if out and (done % 16 == 0 or done == len(work)):
                out("  %d of %d shards (%d samples added this run)" % (done, len(work), made))
    return len(work)


class Set:
    """A set on disk, read in place. set[i] is (img (5, H, W, 3) uint8, flow (4, H, W) int16, vis (H, W) uint8, meta);
    set.outer(i) is (far (4, H, W) int16, fvis (H, W) uint8) where `dataset --far` has been run (set.has_far)."""

    def __init__(self, root):
        self.root = root
        self.info = json.load(open(os.path.join(root, "set.json")))
        self.parts, self.fars = [], []
        for p in sorted(glob.glob(os.path.join(root, "meta-*.npy"))):
            k = os.path.basename(p)[5:-4]
            arrs = [np.load(os.path.join(root, "%s-%s.npy" % (w, k)), mmap_mode="r") for w in ("img", "flow", "vis", "meta")]
            self.parts.append(arrs)
            more = [os.path.join(root, "%s-%s.npy" % (w, k)) for w in ("far", "fvis")]
            self.fars.append([np.load(q, mmap_mode="r") for q in more] if all(os.path.exists(q) for q in more) else None)
        self.has_far = bool(self.fars) and all(f is not None for f in self.fars)
        self.sizes = [len(a[3]) for a in self.parts]
        self.ends = np.cumsum(self.sizes) if self.parts else np.zeros(0, dtype=np.int64)

    def __len__(self):
        return int(self.ends[-1]) if len(self.ends) else 0

    def __getitem__(self, i):
        k = int(np.searchsorted(self.ends, i, side="right"))
        j = i - (int(self.ends[k - 1]) if k else 0)
        img, flow, vis, meta = self.parts[k]
        return img[j], flow[j], vis[j], meta[j]

    def outer(self, i):
        k = int(np.searchsorted(self.ends, i, side="right"))
        j = i - (int(self.ends[k - 1]) if k else 0)
        return self.fars[k][0][j], self.fars[k][1][j]

    def meta(self):
        return np.concatenate([np.asarray(a[3]) for a in self.parts]) if self.parts else np.zeros((0, 4), np.float32)

    @staticmethod
    def open(roots):
        """One set, or several read as one (`Sets`)."""
        roots = [roots] if isinstance(roots, str) else list(roots)
        return Set(roots[0]) if len(roots) == 1 else Sets(roots)

    def grains(self):
        """Each sample's grain (the camera's sigma on the 0 to 1 scale; 0 where its frames are clean), read from its
        scene, which is built again from its index; kept in grain.npy beside the shards."""
        p = os.path.join(self.root, "grain.npy")
        if os.path.exists(p):
            g = np.load(p)
            if len(g) == len(self):
                return g
        size, seed, mix = tuple(self.info["size"]), self.info["seed"], self.info.get("mix", "any")
        g = np.array([sample.draw(int(round(float(i))), size, seed, int(round(float(a))), mix).grain for _, i, a, _ in self.meta()], dtype=np.float32)
        np.save(p + ".tmp.npy", g)
        os.replace(p + ".tmp.npy", p)
        return g


class Sets:
    """Several sets read as one, in the order given (the same reading as `Set`)."""

    def __init__(self, roots):
        self.sets = [Set(r) for r in roots]
        self.ends = np.cumsum([len(s) for s in self.sets])
        self.has_far = all(s.has_far for s in self.sets)

    def __len__(self):
        return int(self.ends[-1])

    def _at(self, i):
        k = int(np.searchsorted(self.ends, i, side="right"))
        return self.sets[k], i - (int(self.ends[k - 1]) if k else 0)

    def __getitem__(self, i):
        s, j = self._at(i)
        return s[j]

    def outer(self, i):
        s, j = self._at(i)
        return s.outer(j)

    def meta(self):
        return np.concatenate([s.meta() for s in self.sets])

    def grains(self):
        return np.concatenate([s.grains() for s in self.sets])
