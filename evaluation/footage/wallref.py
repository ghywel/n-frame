#!/usr/bin/env python3
"""What shows: share of a wall's pixels whose rendered midpoint differs from the wall's own midpoint by over 16 and 32 codes.

    wallref.py <truth-stagedump-dir> <source.mkv> <x0:x1:y0:y1> --pairs a:b[:s] label=render.mkv ... [--per-pair]

The reference midpoint is the two source frames warped half way along the wall's own robust affine motion (stagescore's
truth) and averaged; a pixel counts only where the two warped sources agree within 12 codes (so a wrong affine, an
occluder or the frame's edge is left out rather than scored). A pair whose agreement covers under half the region is
skipped. This is a region with known motion, not a general score.
"""
import argparse, json, subprocess
from pathlib import Path
import numpy as np
from stagescore import truth, bil, luma, FF
ap = argparse.ArgumentParser(); ap.add_argument('dir', type=Path); ap.add_argument('src'); ap.add_argument('roi'); ap.add_argument('--pairs')
ap.add_argument('--per-pair', action='store_true'); ap.add_argument('renders', nargs='+')
a = ap.parse_args()
meta = json.loads((a.dir / 'pairs.json').read_text()); P = meta['pairs']; s = meta['sub']; w, h = meta['width'], meta['height']
x0, x1, y0, y1 = map(int, a.roi.split(':')); L = luma(a.src, w, h); HF = np.load(a.dir / 'HF.npy', mmap_mode='r')
R = {}
for spec in a.renders:
    lab, path = spec.split('=', 1); R[lab] = luma(path, w, h)
iy, ix = np.meshgrid(np.arange(-(-y0 // s), y1 // s), np.arange(-(-x0 // s), x1 // s), indexing='ij'); iy, ix = iy.ravel(), ix.ravel()
Y, X = np.meshgrid(np.arange(y0, y1), np.arange(x0, x1), indexing='ij')
res = {l: [] for l in R}; kept = []
for p in range(*map(int, a.pairs.split(':'))):
    t = truth(np.asarray(HF[P.index(p)], np.float32)[iy, ix], ix * s, iy * s)
    M = np.stack([np.ones(len(ix)), ix * s / 1000, iy * s / 1000], 1); c = np.linalg.lstsq(M, t, rcond=None)[0]
    tx = c[0, 0] + c[1, 0] * X / 1000 + c[2, 0] * Y / 1000; ty = c[0, 1] + c[1, 1] * X / 1000 + c[2, 1] * Y / 1000
    wa = bil(L[p], X - tx / 2, Y - ty / 2); wb = bil(L[p + 1], X + tx / 2, Y + ty / 2)
    ok = (np.abs(wa - wb) < 12) & (X - tx / 2 > 1) & (X + tx / 2 > 1) & (Y - ty / 2 > 1) & (Y + ty / 2 > 1)
    if ok.mean() < 0.5: continue
    kept.append(p); ref = (wa + wb) / 2; row = []
    for l in R:
        e = np.abs(R[l][2 * p + 1][y0:y1, x0:x1].astype(np.float32) - ref)[ok]; v = ((e > 16).mean() * 100, (e > 32).mean() * 100, np.sqrt((e ** 2).mean())); res[l].append(v); row.append(v)
    if a.per_pair: print(p, f'ok {ok.mean():.2f} ' + ' | '.join(f'{l} {v[0]:.2f}/{v[1]:.2f}' for l, v in zip(R, row)))
print(f'{len(kept)} pairs; % of wall pixels off by >16 codes / >32 codes / rms codes')
for l in R:
    m = np.array(res[l]); print(f'  {l:10s} {m[:,0].mean():.3f} / {m[:,1].mean():.3f} / {m[:,2].mean():.2f}   worst pair >32: {m[:,1].max():.2f} (pair {kept[int(m[:,1].argmax())]})   pairs over 1% >32: {(m[:,1]>1).sum()}')
