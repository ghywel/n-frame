#!/usr/bin/env python3
"""Real footage scored against itself: every second frame withheld, drawn by each shader, compared with the original.

    withheld.py <work-dir> <clip.mkv> [<clip.mkv> ...] --shaders label=shader.glsl [label=...] [--ffmpeg PATH]

Each clip (23.976 fps, a lossless cut: footage/clip.sh) is halved to 11.988 fps by keeping its even frames; render.py
doubles that back with each shader at the exact input timestamps; the drawn odd frames are scored by luma PSNR against
the withheld originals. The first label is the reference the others are compared with, pair by pair. Motion is twice
what the same shot has at its own rate, so this is harder than playback, and it measures only what a pixel metric can:
a sharp but slightly misplaced picture scores below a blur. Look at the worst pairs before believing a mean.
Renders are kept in <work-dir> and reused.
"""
import argparse
import json
import pathlib
import subprocess
import sys

import numpy as np

HERE = pathlib.Path(__file__).resolve().parent


def size(ffprobe, path):
    s = json.loads(subprocess.run([ffprobe, '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height',
                                   '-of', 'json', str(path)], capture_output=True, text=True, check=True).stdout)['streams'][0]
    return s['width'], s['height']


def luma(ffmpeg, path, w, h):
    raw = subprocess.run([ffmpeg, '-v', 'error', '-i', str(path), '-vf', 'format=gray', '-f', 'rawvideo', '-'],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w).astype(np.float32)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('work', type=pathlib.Path)
    ap.add_argument('clips', nargs='+', type=pathlib.Path)
    ap.add_argument('--shaders', nargs='+', required=True)
    ap.add_argument('--ffmpeg', default='ffmpeg')
    a = ap.parse_args()
    ffprobe = str(pathlib.Path(a.ffmpeg).with_name('ffprobe')) if '/' in a.ffmpeg else 'ffprobe'
    labels = [s.split('=', 1)[0] for s in a.shaders]
    means = {l: [] for l in labels}
    for clip in a.clips:
        w, h = size(ffprobe, clip)
        out = a.work / clip.stem
        out.mkdir(parents=True, exist_ok=True)
        half = out / 'half.mkv'
        if not half.exists():
            subprocess.run([a.ffmpeg, '-nostdin', '-v', 'error', '-y', '-i', str(clip), '-vf',
                            "select='not(mod(n,2))',setpts=N/(12000/1001)/TB", '-r', '12000/1001', '-c:v', 'ffv1',
                            '-level', '3', '-pix_fmt', 'yuv420p', str(half)], check=True)
        need = [s for s in a.shaders if not (out / (s.split('=', 1)[0] + '.mkv')).exists()]
        if need:
            subprocess.run([sys.executable, str(HERE / 'render.py'), str(out), str(half), '--ffmpeg', a.ffmpeg,
                            '--ffprobe', ffprobe, '--shaders', *need], check=True, capture_output=True)
        truth = luma(a.ffmpeg, clip, w, h)
        scores = []
        for l in labels:
            o = luma(a.ffmpeg, out / f'{l}.mkv', w, h)
            n = min((len(truth) - 1) // 2, len(o) // 2)
            s = np.array([10 * np.log10(255 ** 2 / max(((o[2 * k + 1] - truth[2 * k + 1]) ** 2).mean(), 0.01)) for k in range(n)])
            scores.append(s)
            means[l].append(s.mean())
        ref = scores[0]
        print(f'{clip.stem:12s} ' + '  '.join(f'{l} {s.mean():.2f}' + ('' if i == 0 else f' ({(s - ref).mean():+.3f}, worst pair {(s - ref).min():+.2f})')
                                            for i, (l, s) in enumerate(zip(labels, scores))), flush=True)
    print('mean ' + '  '.join(f'{l} {np.mean(v):.3f}' for l, v in means.items()))


if __name__ == '__main__':
    main()
