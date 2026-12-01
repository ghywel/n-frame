# Handover (2026-12-01)

For the assistant taking over the interpolation shader and the Apple optical-flow experiments.

## The project

**n-frame** is a motion-compensated frame interpolator: a libplacebo `PL_HOOK_FRAME_MIX` user shader (GLSL) that draws
in-between frames, for example 24 -> 48 or 60 fps.

- **One source:** `interpolation/n-directional/source/bidirectional.glsl`. It uses `//#if SWITCH` fences;
  `generators/generate.py` renders the shipped shaders into `shaders/`. `bidirectional.glsl` is production (102
  passes); `bidirectional-4k.glsl` is the 4K twin, without FAR_ADOPT, ONE_SIDED and SYM_WARP.
- **Never edit `shaders/` by hand.** Run `generate.py`; `generate.py --check` verifies they match the source.
- **The pipeline:** a coarse-to-fine flow pyramid. Stages run 1/16 search, 1/8 refine, propagation, 1/4 refine,
  alias carry, adopt, print lattice, FAR_ADOPT, variational and medians, half-res refine, then the final field. A
  warp then draws the output: SYM_WARP plus ONE_SIDED for occlusion bands.
- **Cadence:** the owner's video player (`~/Developer/Cadence`) runs the same shader on Metal.
  `generators/gen_metal.py` translates the GLSL into per-pass compute shaders plus a `graph.json`, executed by
  `Cadence/Engine/Sources/QuadEngine/QuadEngine.swift`. Cadence also has a third backend, Apple's VideoToolbox
  frame-rate conversion (`AppleFRCEngine.swift`).
- **The owner's rule:** real footage watched side by side decides; metrics only guide.

## Where each interpolator fails

Clips from *The Spy Who Loved Me* (1977). The comparison stacks are in `~/np-scratch-int/n-frame/vt/compare-occ/`:
production on top, production + OCC_REPAIR in the middle, Apple FRC Quality at the bottom; `*-halfspeed.mp4` versions
sit beside them.

| clip | what happens | verdict |
|---|---|---|
| `head-pan.mp4` | head in front of a lattice wall under a fast pan | **Apple far better**: n-frame halos |
| `spy-car.mp4` (72:34) | cuts, and a fast hand over dashboard switches | n-frame better at the cuts (Apple blends across them); Apple better on the hand (n-frame fragments it) |
| `spy-plate.mp4` (77:27) | underwater car, licence plate | **n-frame far better**: Apple smears it into streaks and breaks a cut |
| `spy-dash.mp4` (75:02) | horizontal-bar grid revealed | both alias; Apple waves, n-frame breaks into specks |

**The n-frame head halo, mechanism (measured).** The wall moves about +72 px a frame and the head is nearly still.

- **In front of the face:** a strip of wall is visible in frame A but hidden by the face in frame B. Its true A->B
  vector finds nothing to match in B. The search gives it the face's vector or a lattice alias one period off, and
  the warp draws white fragments.
- **Behind the hair:** the mirror case. Wall frame B shows was hidden in A, and its B->A field is wrong. No earlier
  frame saw it, so it can only be inferred.
- **Apple's flow:** correct up to the profile in both directions.

## Test material

- **The head-pan halo clip:** `~/np-scratch-int/n-frame/yolt-20261124/pan.mkv` (1920x816, 216 frames; the head at
  about x 1050-1650; worst pairs about 92-124). `grid.mkv` beside it is the lattice-wall clip.
- **Truth field dumps:** `t-grid/`.
- **The barn** (corrugated wall, 1080p): `~/np-scratch-int/n-frame/barn-20261118/barn-source.mkv` (also `barn-4k.mkv`).
- **The Spy clips:** `~/np-scratch-int/n-frame/spy/` (car.mkv, dash.mkv, plate.mkv).
- **The 19 withheld-frame clips:** `~/np-scratch-int/n-frame/guards-20261124/` (barn, ext, g00-g14, y1, y2). They are
  scored with `evaluation/footage/withheld.py`: every second frame is dropped, redrawn and scored.
  - g00 is an action clip with a blown-out light; it catches over-eager repairs.
- **Other tools in `evaluation/footage/`:** `render.py` (exact doubling), `stagedump.py` (the A->B field after every
  stage), `reversal.py`, `wallref.py` and `tear.py`.
  - Grid wall: region `8:560:8:150`, pairs `51:120`.
  - Barn tears: `64:1856:0:200` pairs `76:205`, and `64:1856:0:140` pairs `205:262`.
- **The toolchain:** ffmpeg with the patched libplacebo at `~/np-scratch-int/n-frame/np-build/ffmpeg/ffmpeg`;
  Python at `np-build/venv`.

## Apple's tools (for the optical-flow experiments)

All in `~/np-scratch-int/n-frame/vt/`:

- **`vtflow.m`:** VTOpticalFlow on raw frames. Its output grid is fixed (240x135 for 1080p), in px/8, forward A->B
  and backward B->A, accurate to about 0.04 px on an exact pan.
  - `flow/headpan-fwd.f32` and `flow/headpan-bwd.f32` already hold Apple's flow for every pair of `pan.mkv`.
  - `flow/headpan-nframe-AB.npy` and `flow/headpan-nframe-BA.npy` hold n-frame's final fields (half res, px).
- **`vtinterp.m`:** Apple FRC (Normal / Quality / low-latency) on raw frames.
- **`corewarp.py`:** n-frame's warp in numpy, driven by either n-frame's or Apple's flow, to separate field errors
  from drawing errors. Apple's flow with one-frame draws is nearly clean on the head.
- **Not yet tried:** Apple FRC with n-frame's flow (`usePrecomputedFlow`), or n-frame's drawing with Apple's flow
  inside the shader.

## OCC_REPAIR (proposed, not adopted)

- **Where:** branch `claude/occ-repair`, uncommitted, in the worktree `~/np-scratch-int/n-frame/nframe-symmetry`. It
  is a switch in `source/bidirectional.glsl`; `generate.py` keeps it out of production. The built shader is
  `~/np-scratch-int/n-frame/vt/occ-repair.glsl`.
- **What it does:** after the half-res medians, a texel whose A->B vector fails the round trip through B->A (by
  8 px or more) takes the vector its answered neighbours vote for. The vote is weighted by the previous pair's B->A
  field, reversed, because the strip of wall in front of the face was visible in frame k-1. Guards:
  - a frame k-1 match check, which needs the previous frame's luma, kept in storage;
  - a vote-share rule;
  - a consensus filter;
  - no repair beside clipped highlights.

  The coherence gate is also held off near repairs.
- **Measured:**
  - wrong texels on the wall in front of the face, against Apple's flow: 56,889 -> about 14,000-20,000;
  - withheld +0.041 dB over 19 clips;
  - grid wall better (0.024% -> 0.007% of pixels off).
- **Not satisfactory to the eye:** the owner judged it "some improvement, but not much"; Apple still wins the head
  pan clearly.
  - The unguarded version repaired more of the face but scattered specks on g00's blown-out light.
  - The behind-the-hair (uncovered) side is not solved: tried a B->A repair with a same-place prior and a frame-wide
    background prior; both lost elsewhere.
- **Notes:** full history and the variants (`vt/or-*.glsl`) in `~/np-scratch-int/n-frame/vt/HALO-STATE.md`. Debug
  shaders there paint ONE_SIDED's decisions and the warp's weights.

## Speed (just merged)

`main`:

- **Read-once searches:** in the alias carry, FAR_ADOPT and the 1/8 alias. They are re-roundings, quality-neutral.
- **per_pair marks** in `gen_metal.py`.

Cadence's engine change (skip per-pair passes on a repeated pair; concurrent dispatch) is on Cadence branch
`claude/engine-speed`, uncommitted, not installed.

- **1080p 24 -> 60:** 72 -> 115 fps; in the player, 1080p60 late frames 89-95 -> 0.
- **Cadence tests:** run with `FFMPEG=~/np-scratch-int/n-frame/np-build/ffmpeg/ffmpeg` and
  `CADENCE_TEST_PY=~/np-scratch-int/n-frame/cadence-venv/bin/python3` (54/54).
- **Notes:** `~/np-scratch-int/n-frame/speed/SPEED-STATE.md`.

## House rules

- Commit or push only when the owner asks.
- Ask before installing Cadence.
- Keep n-frame files in the repo or under `~/np-scratch-int/n-frame/`.
- Do not query keychains.
- Benchmark only when the machine is quiet.
- Real footage side by side decides.
