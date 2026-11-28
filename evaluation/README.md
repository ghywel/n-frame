# Evaluation

How an interpolation method is judged. **Real footage watched side by side decides**; the numbers below say where to
look, catch regressions and keep a change honest, but they do not overrule what the pictures show.

All of it needs an ffmpeg built with the patches in [platform/](../platform/README.md); point `FFMPEG` and `FFPROBE` at
it. On macOS, [synthetic/mvk-env.sh](synthetic/mvk-env.sh) sets the two MoltenVK switches without which renders do not
repeat exactly (the scripts here source it).

```bash
evaluation/smoke.sh        # every shader is what the source makes; every switch set compiles; a ladder case runs
```

## Synthetic: scenes with an exact answer

Every scene in [synthetic/scenes.sh](synthetic/scenes.sh) is an analytic function of time, so the same scene rendered
at 60 fps is the exact correct output of a 24 -> 60 interpolation of its 24 fps render. The ladder runs from plain
translation through occlusion, rotation, acceleration, apertures and periodic textures to the cases that defeat a
two-frame estimator.

| tool | what it does |
|---|---|
| `scenes.sh` | the scenes (sourced, not run) |
| `scenecheck.sh [case...]` | proves the 60 fps render is ground truth for the 24 fps one; run after any scene edit |
| `bench.sh <case\|all> [shader] [label]` | one shader against hold and libplacebo's linear blend, PSNR per frame |
| `analyze.py [--variants]` | the summary; it excludes passthrough frames and the start-up hold, and caps each case before averaging so a gain nobody can see does not outvote a visible loss |
| `regions.sh` | each case's moving region, scored separately (a whole-frame number dilutes the mover) |
| `visuals.sh <case> [shader]` | shader, truth and amplified difference for one case, as pictures |
| `ladder_sets.py` | the frozen and current case lists |
| `exact.py` | textured scenes with exactly known motion (a pan, an accelerating pan, a textured square over texture and over flat grey): the shader's field after each stage, A->B and B->A separately, against the truth; and each midpoint against the exact frame, with the band round a moving edge scored apart |

## Real footage

| tool | what it does |
|---|---|
| `footage/clip.sh` | cuts a frame-exact lossless clip by time |
| `footage/render.py` | renders a clip at exactly twice its rate with each shader, at exact input timestamps; refuses a render that fell back or lost frames |
| `footage/withheld.py` | every second frame withheld, drawn by each shader, scored against the original: a ground truth from the footage itself (motion is doubled, so it is harder than playback) |
| `footage/fielddump.py` | reads what the production shader's final pass decided at every pixel (its motion field, the vote, the coherence gate), through a 16-bit path that is checked not to round |
| `footage/stagedump.py` | the same field after every stage of the pyramid, to find which stage put a texel on the wrong vector |
| `footage/reversal.py` | the clip forward and time-reversed through each shader: a symmetric interpolator draws the same in-between frame both ways, so the difference measures directional bias without any ground truth |
| `footage/stagescore.py`, `wallref.py`, `tear.py` | a wall's share of texels off its own motion per stage; what shows against the wall's exact midpoint; bars cut by mixed vectors |
| `footage/metal_check.py` | confirms the Metal translation (Cadence's engine) changes the picture as libplacebo does |

A field read from a shader is believed only after a calibration (a still reads zero, a known translation its speed),
and a shader that fails to compile makes libplacebo fall back to its own blend silently: the tools refuse a render
whose log shows either.

## The shader's own code

| tool | what it does |
|---|---|
| `mirror.py <unpruned shader>` | every A->B pass diffed against its B->A twin with A and B swapped, and every helper a fused B->A twin calls listed with the frame it reads: where the two directions are not the same computation |
