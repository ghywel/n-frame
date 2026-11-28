# n-directional shaders

Motion-compensated interpolation as libplacebo hook shaders. A shader is handed the source frames around each output
instant (`PL_HOOK_FRAME_MIX`, from [platform/](../../platform/README.md)), estimates where each point moved, and draws
the output from the frames warped along that motion.

## The shaders

| file | frames it reads | what it is for |
|---|---|---|
| [shaders/bidirectional.glsl](shaders/bidirectional.glsl) | 2 | **The production shader.** What Cadence plays. Every switch on. |
| [shaders/bidirectional-4k.glsl](shaders/bidirectional-4k.glsl) | 2 | The same tuned for frames above 1080p: FAR_ADOPT, ONE_SIDED and SYM_WARP off (each takes it past real time at 4K on an M5; with SYM_WARP it makes 59 fps of 60), then scaled so every level sees the texel count the shader was tuned on. |
| [shaders/tridirectional.glsl](shaders/tridirectional.glsl) | 3 | Adds the next outer frame and places content on a quadratic trajectory: acceleration. |
| [shaders/quaddirectional.glsl](shaders/quaddirectional.glsl) | 4 | Four frames: a cubic trajectory (acceleration and jerk). |
| [shaders/quintdirectional.glsl](shaders/quintdirectional.glsl) | 5 | Five frames: a quartic fit; mostly a motion-field instrument. |

Every file in `shaders/` is generated. Do not edit one; edit the source and regenerate.

## One source

[source/bidirectional.glsl](source/bidirectional.glsl) holds all of it: the production shader with its switchable parts
fenced, and with every switch off, the core the multi-frame shaders are built on.

```
//#if FAR_ADOPT          lines present when the switch is on
//#else                  lines present when it is off (what the feature replaces)
//#endif
//#if !FAR_ADOPT         a fence on the switch being off
//#repeat 8 ... //#endrepeat     the block 8 times, {iter} numbered from 1
```

A fence holds whole statements or whole passes, and every branch of one balances its braces.

| switch | what it adds | needs |
|---|---|---|
| PRODUCTION | everything production adds over the core: the variational cascade and medians, the global-motion seed, the zero-descent Moire guard, the coherence gate, the coarse texture energy, the alias prior and carry, the outline adoption, the print lattice, the motion-aware cut gate, the fade compensation | |
| WARP_VOTE | the final warp's vector voted among four candidates by how well the two frames agree: fast-moving edges without a ghost | PRODUCTION |
| BRANCH_MEMORY | the previous pair's field offered to the 1/8 level and taken only on a tie: a periodic surface under a pan keeps its true motion | PRODUCTION |
| FAR_ADOPT | a badly matched quarter texel takes a far or near texel's vector that matches better; on a lattice a tie goes to what most far texels and the previous pair hold: walls of bars and grids stop tearing | BRANCH_MEMORY |
| ONE_SIDED | the band a moving object covers or uncovers drawn from the one frame that shows it, the frame-A band from the previous pair's field: no halo round a moving head | FAR_ADOPT, WARP_VOTE |
| PROP_SYM | the B->A propagation weights frame B's contrast (it read frame A's, though the B->A field lives on frame B's texels) | |
| SEED_SYM | the B->A temporal seed is trusted by the previous pair's round trip, as the A->B seed is (it read the current pair's A->B field) | |
| SUBPEL | sub-pixel refinement at half resolution: without it the final field moves in whole half-res texels (2 px) | |
| SYM_WARP | the warp from both fields, each inverted at the output instant (the point actually at the pixel at that instant, not the vector of whatever was there in frame A), drawn from both frames where the point round-trips | |
| EDGE_CLAMP | the fused B->A twins clamp their neighbour reads at the frame's edge, as their A->B partners' texture reads do | |

The last five are the base's corrections (PROP_SYM, SEED_SYM, EDGE_CLAMP: the two directions computed alike;
SUBPEL: the field's precision; SYM_WARP: the warp uses both fields), each confirmed to fix what it targets with
`evaluation/synthetic/exact.py`, `evaluation/footage/reversal.py` and withheld real frames. With all five, the
production shader runs at 69 fps where it ran at 72 (1080p, 24 -> 60, an M5): SYM_WARP's B->A field skips the
variational passes, which cost a further 1 ms for the same accuracy.

## Making the shaders

```bash
python3 generators/generate.py            # write shaders/
python3 generators/generate.py --check    # change nothing; fail if shaders/ is not what the source makes
python3 generators/generate.py --switches PRODUCTION,WARP_VOTE --out /tmp/experiment.glsl
```

`generate.py` renders the source with the switches, prunes passes nothing reads (`prune_passes.py`), scales the 4K twin
(`scale_shader.py`) and runs the multi-frame generators (`gen_tridirectional.py`, `gen_quaddirectional.py`,
`gen_quintdirectional.py`, with `foresight.py` and `add_human_reading.py`) on the core. `gen_metal.py` translates a
shader into per-pass Metal compute shaders for a native host such as Cadence:

```bash
python3 generators/gen_metal.py shaders/bidirectional.glsl <out-dir> --compile
```

## Reading the source

The passes run in file order, coarse to fine. Each pass's `//!DESC` starts with a tag naming the layer it belongs to.

| stage | passes | tags |
|---|---|---|
| frame statistics | the pair's luma gain and offset (fades); each frame's smoothed texture energy | `[gain]` `[energy]` |
| pyramid | luma at 1/16, 1/8, 1/4 and 1/2 resolution; the whole-frame scene-cut statistic | `[bi]` |
| coarse motion | the frame's dominant shift; a block search at 1/16 in both directions, refined at 1/8; each cell's two best basins | `[global]` `[bi]` `[alias]` |
| propagation | contrast-weighted propagation of the 1/8 field, then a three-way data check | `[prop12]` |
| quarter level | the 1/4 refine; each cell's two hypotheses settled by a semi-global min-sum; a still print adopting its outline's motion; the print lattice for periodic surfaces; badly matched texels adopting a far vector | `[bi]` `[alias]` `[adopt]` `[print]` `[far]` |
| variational | 8 Horn-Schunck iterations at 1/4, a vector median, the half-res refine, 4 iterations at 1/2, a vector median | `[bi]` `[far]` |
| final warp | the field's support; the motion-compensated cut statistic; the vote among four vectors; the field kept for the next pair; the one-sided bands; the warp | `[cut]` `[vote]` `[memory]` `[one]` `[bi]` |

`[bi]` passes are in every shader; `[vote]` comes with WARP_VOTE, `[memory]` with BRANCH_MEMORY, `[far]` with
FAR_ADOPT, `[one]` with ONE_SIDED, and the other tags with PRODUCTION. The multi-frame generators retag the passes they
rewrite (`[tri]`, `[quad]`, `[quint]`).

## Adding an experiment

Put new code behind a new switch: fence it, add the switch to `SWITCHES` and `NEEDS` in `generate.py` and to the table
above, and judge it on real footage side by side ([evaluation/](../../evaluation/README.md)). When it is adopted the
production shader is regenerated with it on; when it is dropped, its fenced lines are deleted.
