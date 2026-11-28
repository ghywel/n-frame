# MCI: FFmpeg's motion-compensated interpolator, exact and faster

FFmpeg's `minterpolate` filter in its MCI mode (`mi_mode=mci:mc_mode=obmc:me_mode=bidir:me=epzs`) estimates block
motion in both directions with an EPZS search and draws the in-between frame by overlapped-block motion compensation.
It is an independent method from the [n-directional](../n-directional/README.md) shaders: on some footage its pictures
were judged calmer, and stock it runs far below real time. The work here makes it run in real time on a CPU **without
changing a single output byte**.

## The production patch

[mci-9.0.2.patch](mci-9.0.2.patch) applies to the FFmpeg 9.0.2 release (Cadence's media stack builds it):
[apply-mci.py](apply-mci.py) checks every affected file's hash before and after, accepts a fully patched tree and refuses
anything else; [mci-provenance.json](mci-provenance.json) names the inputs, outputs and the patch.

The filter option `mci_accel` is a bit mask; the default, **51 = 1 + 16 + 32**, is everything exact:

| bit | what it does |
|---|---|
| 1 | SIMD SAD (FFmpeg's pixelutils) for the block search |
| 16 | the fused overlap stage: each accepted (vector, weight) pair is summed straight into the output instead of being listed per pixel and summed later (7 bytes a pixel against 304); blocks walk in the stock order and threads own bands of rows, so the 16-pair cap falls on the same pair |
| 32 | the wavefront search: block x of row y starts once row y-1 has finished block x+1, the only neighbours EPZS reads |

Mask 0 is the stock scalar code, kept as the control. The original hypothesis order, integer accumulation, chroma
representative and final quantisation are preserved; four-plane YUVA takes the stock renderer. Fast and reciprocal
float maths are disabled in the build, because a reciprocal is not equivalent at every integer threshold.

**Measured** (1080p, 24 -> 48, Apple M5, four threads): 4.5 ms of filter work per source pair, 41 times stock, 8.6
times real time; 4K about twice real time. Memory 631 MiB -> 73 MiB. On a six-core i5, 60 to 75 times stock.

## Research builds

[research/](research/) holds the same work against the research FFmpeg pin (commit `3a5eb948e76d`, the pin
[platform/](../../platform/README.md) builds) and the gates that prove exactness:

- `accelerate.py --source <ffmpeg> --out <dir>` generates the SIMD patch from a stock tree and refuses a tree it does not
  recognise; `accel.patch` is its output, `fused.patch` adds bits 16 and 32 on top.
- `gate.py check|bench ...` prepares immutable inputs, requires every plane of every output frame to equal the stock
  build's, then times serial interleaved runs; `gate_fused.py` is the same gate with the mask range widened and the
  colour fixtures of `colour_fixtures.py`. A benchmark is refused unless the exactness check passed.
- `profile.py` adds optional timers to the pinned stock file; `controls.py` builds the gate's deliberate failures; `summarize.py` verifies a run's exactness and timing records and writes them as compact JSON and Markdown.

## GPU renderer experiment

[gpu/](gpu/) is a first hybrid: CPU motion estimation, a Vulkan compute shader (`gather.comp`) building the picture
from the same vectors. Driven by `replay.c` on captured renderer invocations (`readback.patch` captures them), it
matched the CPU byte for byte on all 22 captured invocations (16.9 million sample positions) on an Apple M5 and an
Intel Arc A310. It is not yet a playback filter.
