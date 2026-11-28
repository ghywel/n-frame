#!/usr/bin/env python3
"""Tears on a wall of vertical bars: the midpoints' vertical-gradient energy over their two source frames'.

    tear.py <source.mkv> <x0:x1:y0:y1> --pairs a:b[:s] label=render.mkv ...

Bars are vertical, so a clean picture of the wall (moved by the truth OR by a coherent alias) has the sources' own
vertical gradient; a mix of vectors cuts the bars and adds horizontal edges. Reported: the share of wall pixels whose
|d/dy| exceeds the larger source frame's 99.5th percentile over the same region, as a ratio to the sources' own share.
1 = no tears; it cannot see a wrong but coherent motion (that is the point of it).
"""
import argparse, json, os, subprocess
from pathlib import Path
import numpy as np
from stagescore import luma, FF
ap = argparse.ArgumentParser(); ap.add_argument('src'); ap.add_argument('roi'); ap.add_argument('--pairs'); ap.add_argument('--per-pair', action='store_true'); ap.add_argument('renders', nargs='+')
a = ap.parse_args()
p = json.loads(subprocess.run([os.environ.get('FFPROBE', str(Path(FF).with_name('ffprobe'))), '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height', '-of', 'json', a.src], capture_output=True, text=True).stdout)['streams'][0]
w, h = p['width'], p['height']; x0, x1, y0, y1 = map(int, a.roi.split(':')); rng = list(map(int, a.pairs.split(':')))
def part(path, lo, hi):      # only the frames and the region needed: a 1080p clip in float is 5 GB a render
    raw = subprocess.run([FF, '-v', 'error', '-i', path, '-vf', f"select='between(n\\,{lo}\\,{hi})',format=gray,crop={x1-x0}:{y1-y0}:{x0}:{y0}", '-fps_mode', 'passthrough', '-f', 'rawvideo', '-'], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, y1 - y0, x1 - x0)
L = part(a.src, rng[0], rng[1]); R = {s.split('=', 1)[0]: part(s.split('=', 1)[1], 2 * rng[0], 2 * rng[1]) for s in a.renders}
g = lambda f: np.abs(np.diff(f.astype(np.float32), axis=0))
res = {l: [] for l in R}; kept = []
for q in range(*rng):
    i = q - rng[0]; ga, gb = g(L[i]), g(L[i + 1]); th = max(np.percentile(ga, 99.5), np.percentile(gb, 99.5)); base = max((ga > th).mean(), (gb > th).mean())
    row = []
    for l in R:
        v = (g(R[l][2 * i + 1]) > th).mean() / base; res[l].append(v); row.append(v)
    kept.append(q)
    if a.per_pair: print(q, ' '.join(f'{l} {v:.2f}' for l, v in zip(R, row)))
print(f'{len(kept)} pairs, tear ratio mean / worst:  ' + '   '.join(f'{l} {np.mean(v):.2f} / {np.max(v):.2f} (pair {kept[int(np.argmax(v))]})' for l, v in res.items()))
