#!/usr/bin/env python3
"""Percent of a wall region's texels more than TOL px off the region's own affine motion, after each stage.

    stagescore.py <stagedump-dir> <source.mkv> <x0:x1:y0:y1> [--tol 4] [--pairs a:b:step] [--per-pair]

The truth is a robust affine fit to the final field's majority over the region, and is CHECKED, not trusted: a pair
counts only if the truth's own full-res match over the region (median |A(x) - B(x + t)|) is under --max-match levels.
It is a wall seen by a panning camera, so affine is the right model; a region with a second motion in it is not.
"""
import argparse, json, os, subprocess
from pathlib import Path
import numpy as np
FF = os.environ.get('FFMPEG', 'ffmpeg')   # an ffmpeg built with platform/'s patches


def luma(src, w, h):
    raw = subprocess.run([FF, '-v', 'error', '-i', str(src), '-vf', 'format=gray', '-f', 'rawvideo', '-'], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w)


def bil(img, x, y):
    img = img.astype(np.float32) if img.dtype == np.uint8 else img
    x = np.clip(x, 0, img.shape[1] - 1.01); y = np.clip(y, 0, img.shape[0] - 1.01)
    xi = x.astype(int); yi = y.astype(int); fx = x - xi; fy = y - yi
    return (img[yi, xi] * (1 - fx) + img[yi, xi + 1] * fx) * (1 - fy) + (img[yi + 1, xi] * (1 - fx) + img[yi + 1, xi + 1] * fx) * fy


def truth(f, cx, cy, iters=8):
    """Robust affine fit (n, 2) of the samples f at (cx, cy); started from the 2-D mode, not the median."""
    b = np.round(f / 2).astype(int)
    u, c = np.unique(b, axis=0, return_counts=True)
    m0 = u[np.argmax(c)] * 2.0
    M = np.stack([np.ones_like(cx, float), cx / 1000.0, cy / 1000.0], 1)
    ok = np.abs(f - m0).max(1) < 4
    t = np.tile(m0, (len(f), 1))
    for _ in range(iters):
        if ok.sum() < 20: break
        s = np.linalg.lstsq(M[ok], f[ok], rcond=None)[0]; t = M @ s; ok = np.abs(f - t).max(1) < 1.5
    return t


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('dir', type=Path); ap.add_argument('src'); ap.add_argument('roi')
    ap.add_argument('--tol', type=float, default=4); ap.add_argument('--pairs', default=None)
    ap.add_argument('--max-match', type=float, default=8); ap.add_argument('--per-pair', action='store_true')
    ap.add_argument('--truth-dir', type=Path, default=None, help='take the truth from this dump\'s HF instead')
    a = ap.parse_args()
    meta = json.loads((a.dir / 'pairs.json').read_text()); P = meta['pairs']; s = meta['sub']; w, h = meta['width'], meta['height']
    x0, x1, y0, y1 = map(int, a.roi.split(':'))
    names = [n for n in ('S', 'ER', 'EP', 'QR', 'QC', 'QA', 'QP', 'QV', 'QF', 'HR', 'HF') if (a.dir / f'{n}.npy').exists()]
    fld = {n: np.load(a.dir / f'{n}.npy', mmap_mode='r') for n in names}
    tdir = a.truth_dir or a.dir; thf = np.load(tdir / 'HF.npy', mmap_mode='r'); tP = json.loads((tdir / 'pairs.json').read_text())['pairs']
    L = luma(a.src, w, h)
    pr = range(*map(int, a.pairs.split(':'))) if a.pairs else P
    iy, ix = np.meshgrid(np.arange(-(-y0 // s), y1 // s), np.arange(-(-x0 // s), x1 // s), indexing='ij')
    iy, ix = iy.ravel(), ix.ravel(); cx, cy = ix * s, iy * s
    acc = {n: [] for n in names}; kept = []; skipped = []
    for p in pr:
        t = truth(np.asarray(thf[tP.index(p)], np.float32)[iy, ix], cx, cy)
        r = np.median(np.abs(L[p][cy, cx].astype(np.float32) - bil(L[p + 1], cx + t[:, 0], cy + t[:, 1])))
        if r > a.max_match: skipped.append((p, round(float(r), 1))); continue
        kept.append(p)
        row = []
        for n in names:
            e = np.abs(np.asarray(fld[n][P.index(p)], np.float32)[iy, ix] - t).max(1) > a.tol
            acc[n].append(e.mean() * 100); row.append(e.mean() * 100)
        if a.per_pair: print(f'{p:4d} t=({t[:,0].mean():+.1f},{t[:,1].mean():+.1f}) match {r:.1f} | ' + ' '.join(f'{n} {v:5.1f}' for n, v in zip(names, row)))
    print(f'{len(kept)} pairs, {len(skipped)} skipped {skipped[:6]}')
    print('mean % off: ' + '  '.join(f'{n} {np.mean(acc[n]):.1f}' for n in names))
