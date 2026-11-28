#!/usr/bin/env python3
"""Which stage puts a texel on the wrong vector: the shader's A->B field after every stage, in full-res px.

    stagedump.py <shader.glsl> <source.mkv> <out-dir> [--keep a:b] [--sub S]

Copy passes (no change to the field) save the field after each stage under its own name; two diagnostic outputs then
read them at the output position, both components: each output packs (x of one stage, y of it, x of another) per
channel, through fielddump.py's 16-bit path (rgb48le inside the graph, +-128 px, its refusals). Stages, in order:
  S     the 1/16 search's winner            ER    the 1/8 refine (with the branch memory)   EP  after the propagation
  QR    the 1/4 refine    QC  the carry     QA    adopt          QP  the print lattice      QV  variational + medians
  HR    the 1/2 refine    HF  the final field
Saved as <stage>.npy, float16 (pairs, H/sub, W/sub, 2). The final field read here must equal fielddump.py's flow
(checked by the caller) or the taps changed something.
"""
import argparse, json, os, subprocess, sys
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent))
import fielddump as fd

F_FIN = fd.FINAL
STAGES = [  # name, texture, px factor, DESC of the pass after which it is copied
    ('S', 'FLOW_S_AB', 16.0, '[bi] coarse flow search A->B and B->A (1/16 res)'),
    ('ER', 'FLOW_E_AB_RAW', 8.0, '[bi] refine flow A->B (1/8 res)'),
    ('EP', 'FLOW_E_AB', 8.0, '[prop12] three-way data check AB'),
    ('QR', 'FLOW_Q_AB', 4.0, '[bi] refine flow A->B (1/4 res)'),
    ('QC', 'FLOW_Q_AB', 4.0, '[alias] each quarter-level cell takes its cheaper hypothesis over the four scans (AB)'),
    ('QA', 'FLOW_Q_AB', 4.0, '[adopt] a locked print adopts its outline\'s motion (AB)'),
    ('QP', 'FLOW_Q_AB', 4.0, '[print] apply (AB)'),
    ('QV', 'FLOW_Q_AB', 4.0, '[bi] vector median Q A->B (pass 2)'),
    ('QF', 'FLOW_Q_AB', 4.0, '[far] a badly matched quarter texel takes a far texel\'s vector that matches better (AB, pass 1)'),
    ('HR', 'FLOW_H_AB', 2.0, '[bi] refine flow A->B (half res)'),
    ('HF', 'FLOW_H_AB', 2.0, '[bi] vector median filter on flow A->B (pass 2)'),
]

OPTIONAL = {'QF'}      # stages only some variants have


def passes(text):
    """Block starts: every line that opens a block (//!HOOK, //!TEXTURE, //!BUFFER, //!PARAM)."""
    lines = text.splitlines(keepends=True)
    starts = []
    prev_dir = False
    for i, l in enumerate(lines):
        isd = l.startswith('//!')
        if isd and not prev_dir:
            starts.append(i)
        prev_dir = isd
    return lines, starts


def tapped(text):
    for name, tex, _, desc in STAGES:
        lines, starts = passes(text)
        hit = [i for i, l in enumerate(lines) if l.startswith('//!DESC ' + desc)]
        if not hit and name in OPTIONAL:
            continue
        if len(hit) != 1:
            sys.exit(f'stage {name}: DESC {desc!r} found {len(hit)} times')
        nxt = min(s for s in starts if s > hit[0])
        cp = (f'//!HOOK FRAME_MIX\n//!BIND {tex}\n//!SAVE TAP_{name}\n//!WIDTH {tex}.w\n//!HEIGHT {tex}.h\n//!COMPONENTS 2\n'
              f'//!DESC [tap] {name}\n\nvec4 hook() {{ return vec4({tex}_texOff(vec2(0.0)).xy, 0.0, 1.0); }}\n\n')
        text = ''.join(lines[:nxt]) + cp + ''.join(lines[nxt:])
    return text


def variant(text, group):
    """One output carrying up to three scalars: [(stage, comp), ...]."""
    i = text.index(F_FIN)
    head, tail = text[:i], text[i:]
    fac = {n: f for n, _, f, _ in STAGES}
    terms = [f'0.5 + TAP_{n}_tex(tq_{n}).{c} * {fac[n]:.1f} / 256.0' for n, c in group]
    while len(terms) < 3:
        terms.append('0.5')
    snap = ''.join(f'    vec2 tq_{n} = (floor(HOOKED_pos * TAP_{n}_size) + 0.5) / TAP_{n}_size;\n' for n in dict.fromkeys(n for n, _ in group))
    at = fd.AT_HOOK
    assert tail.count(at) == 1
    tail = tail.replace(at, 'vec4 hook() {\n' + snap + f'    return vec4({", ".join(terms)}, 1.0);\n    // Too different to blend', 1)
    j = head.rindex('//!SAVE FRAME_MIX\n')
    head = head[:j] + ''.join(f'//!BIND TAP_{n}\n' for n in dict.fromkeys(n for n, _ in group)) + head[j:]
    return head + tail


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('shader'); ap.add_argument('source', type=Path); ap.add_argument('out', type=Path)
    ap.add_argument('--keep', default=None); ap.add_argument('--sub', type=int, default=4)
    ap.add_argument('--ffmpeg', default=os.environ.get('FFMPEG', 'ffmpeg'))   # ffprobe is taken from beside it
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    m = fd.probe(str(Path(a.ffmpeg).with_name('ffprobe')), a.source)
    w, h, n = int(m['width']), int(m['height']), int(m['nb_read_frames'])
    num, den = map(int, m['r_frame_rate'].split('/'))
    k0, k1 = map(int, a.keep.split(':')) if a.keep else (0, n - 2)
    text = tapped(Path(a.shader).read_text())
    have = [s for s in STAGES if f'//!SAVE TAP_{s[0]}\n' in text]
    scal = [(s[0], c) for s in have for c in 'xy']
    groups = [scal[i:i + 3] for i in range(0, len(scal), 3)]
    got = {}
    for gi, g in enumerate(groups):
        p = a.out / f'tap-{gi}.glsl'
        p.write_text(variant(text, g))
        vf = (f'settb=expr=1/{2 * num},setpts=N*{2 * den},libplacebo=fps={2 * num}/{den}:frame_mixer=custom_n:'
              f'custom_shader_path={p.resolve()}:dithering=none:format=rgb48le,format=rgb48le')
        pr = subprocess.Popen([a.ffmpeg, '-nostdin', '-y', '-v', 'warning', '-init_hw_device', 'vulkan=vk', '-filter_hw_device', 'vk',
                               '-i', str(a.source), '-vf', vf, '-f', 'rawvideo', '-'], stdout=subprocess.PIPE,
                              stderr=open(a.out / f'tap-{gi}.log', 'wb'), env=fd.ENV)
        fb = w * h * 6; j = 0; keep = []
        while True:
            b = pr.stdout.read(fb)
            if len(b) < fb: break
            if j % 2 == 1 and k0 <= j // 2 <= k1:
                f = np.frombuffer(b, '<u2').reshape(h, w, 3)[::a.sub, ::a.sub].astype(np.float32) / 65535
                keep.append(((f - 0.5) * 256).astype(np.float16))
            j += 1
        pr.wait()
        err = (a.out / f'tap-{gi}.log').read_text(errors='replace').lower()
        if pr.returncode or any(x in err for x in ('compile status', 'disabling', 'failed to')) or err.count('hook skipped') > 8:
            sys.exit(f'REFUSED group {gi}: {err[-1500:]}')
        if j != 2 * n or len(keep) != k1 - k0 + 1:
            sys.exit(f'REFUSED group {gi}: {j} frames of {2 * n}, {len(keep)} kept')
        k = np.stack(keep)
        for ci, sc in enumerate(g):
            got[sc] = k[..., ci]
    for s in have:
        np.save(a.out / f'{s[0]}.npy', np.stack([got[(s[0], 'x')], got[(s[0], 'y')]], -1))
    (a.out / 'pairs.json').write_text(json.dumps(dict(pairs=list(range(k0, k1 + 1)), sub=a.sub, width=w, height=h,
                                                      shader=str(a.shader), source=str(a.source))) + '\n')
    print(f'{len(have)} stages, {k1 - k0 + 1} pairs -> {a.out}')


if __name__ == '__main__':
    main()
