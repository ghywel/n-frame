# truth: synthetic scenes with exact motion

A scene here is a function of time. Frames are photographs of it at whole times; the frame at 2.5 is not an estimate
but the scene at 2.5. Because every layer's motion is known as a formula, the suite also knows, for every pixel of
every frame, where that surface point is at any other time, whether it can be seen there, and its velocity,
acceleration and jerk.

It needs `python3` with numpy for everything except the learned estimators. `STATE.md` holds the working notes and
the plan.

## Use

```bash
python3 -I truth/__main__.py check                      # 14 self-tests of the renderer and the scorer
python3 -I truth/__main__.py list hard                  # the catalogue (a family, a glob, or tag:word)
python3 -I truth/__main__.py build -j 6                 # render into the cache (once; about 2.7 GB)
python3 -I truth/__main__.py sheet hard -o /tmp/sheets  # contact sheets to look at
python3 -I truth/__main__.py verify -j 6                # render again: the bytes must match the cache
python3 -I truth/__main__.py verify --warp -j 6         # the truth must carry frame 3 onto frame 2
python3 -I truth/__main__.py score blend -j 6           # repeat | blend | straight | quadratic | cubic | oracle | name=directory
python3 -I truth/__main__.py show rife425 --against oracle --by tag
python3 -I truth/__main__.py cases blend,straight,oracle,rife425 hard    # saved scores side by side, a row a case
python3 -I truth/__main__.py compare oracle,rife425 hard/dash-fold -o DIR    # pictures: truth, answers, error maps
python3 -I truth/__main__.py export hard/dash-fold -o DIR   # PNG frames and raw flow for a host that is not Python
```

The cache lives in `~/np-scratch-int/n-frame/truth/v1` (set `NFRAME_TRUTH_CACHE` to move it). Each case is one
`.npz`: `src` (the six frames at t = 0..5, with grain if the scene has any), `mid` (seven clean in-betweens at 0.5,
1.5, 2.5, 3.5, 4.5, 2.25 and 2.75), `alt0`... (the in-betweens of each alternative scene, see below) and `reg` (the
region map of each in-between). `manifest.json` holds a digest of every case. Motion fields are not cached: they are
computed from the scene on demand.

The canonical question is the in-between at 2.5 from frames 2 and 3, with frames 0, 1, 4 and 5 there for methods
that use more than two. Everything is 768 x 432.

## The camera

Light is linear inside and sRGB-encoded on the way out. A texture is a sum of plane waves, each weakened exactly by
the pixel's aperture (a Gaussian of 0.40 px, through the local Jacobian of the motion) and faded to nothing between
0.42 and 0.50 cycles a pixel, so a frame holds no aliasing at any scale, rotation or foreshortening. An outline is
a distance function blurred by 0.25 px and read at 3 x 3 points a pixel. A shutter averages instants across the
exposure. Grain is added after encoding and never to the in-betweens.

Two rules for whoever writes a scene:
- Never butt two outlines together; overlap them. Each is softened on its own, so the background shows in a seam.
- A feature under about half a pixel wide draws heavier than it should. Fine repeating structure that will be
  foreshortened belongs in a `bars()` texture, not in a shape.

## A case

```python
from .kit import *

add("occlude", "over-still-v16",
    lambda: scene(wall(1), body(Blob(85, 3), tex(2, "rust"), v=(16.0, 3.0))),
    "a textured object crosses a resting wall at 16 px a frame", "occlusion")
```

A `Layer` is a texture, a motion and a shape, with optional clips, opacity, mode (`over`, `add`, `gain`), defocus,
matte and shading. Layers are listed back to front. Motions: `Move` (position, angle, scale, shear, each a function
of t), `Camera` planes (`facing`, `ground`, `hinged`, `swung`), `Sphere`, `Cylinder`, and any of them `.warp()`ed by
a displacement field. `a @ b` chains joints. Paths are written around t = 2.5 with `at(p, v, a, j)`: position,
velocity, acceleration and jerk there. `cases/kit.py` has the common ingredients and `cases/people.py` the face,
torso, walker and hand.

Families (359 cases): `still` 4, `pan` 18, `kin` 72 (rectangle, disc and Fourier blob, textured and plain, moving,
turning, growing and swaying under constant velocity, acceleration and jerk), `affine` 15, `persp` 14, `body` 8,
`deform` 10, `accel` 16, `occlude` 26, `photo` 21, `transp` 9, `periodic` 19, `aperture` 11, `thin` 9, `toon` 8,
`edit` 16, `figure` 20, `hard` 40 (the head pan and the dash fold, each as a ladder of single changes), `film` 11,
`disagree` 12.

## Answers that are also right

Some pictures cannot say which of several motions happened. A case lists those in `alts`, and only those: where an
edge or the grain of a surface settles it, a slip of one period is an error.

| alt | meaning |
|---|---|
| `("slide", dir, layer[, period])` | the surface looks the same along `dir` (and across it, every `period`) |
| `("lattice", (a1, a2), layer)` | the surface repeats on a lattice |
| `("turn", step, layer)` | the surface looks the same turned by `step` (0: by any angle) |
| `("zero"[, layer])`, `("flow", v, layer)`, `("layer", name)` | another field: none, a constant, another layer's |
| `("scene", builder)` | another scene altogether: the twin of half-period bars, the other side of a cut |

A motion estimate is scored strictly (`epe`) and against the nearest allowed answer (`best`). An in-between is scored
against the truth (`mid`) and against the nearest `scene` alternative (`best`).

## Scores

In-between frames, PSNR in dB: `mid` whole frame at 2.5; `inter` where the point is seen in both source frames, away
from motion boundaries; `edge` within 3 px of a boundary; `only0`, `only1` seen in one source frame only; `neith` in
neither; `worst` the worst 16 x 16 tile (interpolation fails locally); `others` the half-way frames of the other four
pairs; `quart` the quarter-way frames.

Motion from frame 2 to frame 3, in px: `epe` everywhere, `inter`, `edge`, `hidden` (points that cannot be seen in
frame 3), `>3px` the share of pixels more than 3 px out, `best` as above.

Change of motion at frame 2, for an estimator that also gives the motion from frame 2 to frame 1 (and to frame 4):
`accel` is the error of the acceleration its motions imply, the second difference f(2→3) + f(2→1), in px a frame²;
`jerk` the error of the third difference f(2→4) − 3 f(2→3) − f(2→1), in px a frame³; `back` the error of the motion
2→1 itself; `seen` each where every frame used shows the point; `size` how large the true quantity is. They are
compared with the same differences of the exact motions (for a steady acceleration, the acceleration itself), so a
field can be seen to be wrong about the motion yet right about its change, or the reverse. Judged only where the
motion is not in doubt (not on a surface for which the case allows another answer).

`oracle` uses the true motion and the true visibility the way a flow-and-warp interpolator uses its estimates. What
it loses is what no two-frame method of that kind can have: places seen in neither frame, light that changes, blur,
transparency, and the softening of resampling. It is the ceiling to read every other number against.

Three more oracles are blind only about time. Each knows exactly where every point is in the source frames it may
use and where it can be seen, and differs from `oracle` only in where it believes the point is at the in-between's
time:

| | frames it uses | where it puts the point |
|---|---|---|
| `straight` | the pair | on the straight line between its two places, at a steady speed: the most any linear two-frame method can know |
| `quadratic` | the pair and one frame either side | on the parabola of a steady acceleration, as *Quadratic Video Interpolation* (Xu et al. 2019, arXiv 1911.00627, eq. 3) places it: from the earlier frame with the frame before it, from the later frame with the frame after |
| `cubic` | the same four | on the one cubic through all four places |

What `straight` loses to `oracle` is what two frames cannot hold; what `quadratic` and `cubic` win back is what the
frames outside the pair are for. `score.Path.miss` gives the same thing in pixels.

For a network that writes its own fields (`tflow`, `tmask`), "its own fields at 2.5" judges them where they can be
judged: the error of each field where its destination can be seen (`inter`, `edge`, and `best` with allowed answers
counted as right), `only0` and `only1` in places seen in one frame, and `mask0`, `mask1`: the share of the picture
it takes from the wrong frame there.

## Estimators in PyTorch

These need the training environment, not the plain `python3`:

```bash
PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
$PY -I truth/estimators/rife.py                       # RIFE 4.25 as released, over the whole suite
python3 -I truth/__main__.py score rife425=$HOME/np-scratch-int/n-frame/truth/v1/answers/rife425 --against oracle
$PY -I truth/estimators/rife.py --weights RUN/last.pt --name pilot    # a network trained here
$PY -I truth/estimators/rife.py --curve cubic --name rife425-cubic    # four frames, no training: the measured bend
$PY -I truth/estimators/rife.py --flows --name rife425-flows          # also its frame-to-frame motions, for the motion scores
$PY -I truth/estimators/footage.py CLIP.mkv ... --nets released released+cubic pilot=RUN/last.pt   # real clips, every second frame withheld
$PY -I truth/estimators/stills.py CLIP.mkv --frames 63 65 --nets released pilot=RUN/last.pt --out SHEET.png   # crops of withheld frames
$PY -I truth/estimators/rife.py --blocks 4 --curve half:0.6:0.2 --name rife425-b4-half-0.6-0.2   # the bend as Cadence runs it (halfbend.py)
$PY -I truth/metal/check_halfbend.py                 # its Metal kernels (halfbend.metal, Cadence's layouts) against it
$PY -I truth/estimators/double.py CLIP.mkv --nets released released+cubic --out DIR   # the clip at twice its rate, stacked to watch
$PY -I truth/estimators/selftest.py                   # the four-frame pieces on exact fields (no network run; seconds)
```

Every one of these that uses the GPU goes through `host.device()`, which takes a lock file
(`~/np-scratch-int/n-frame/truth/gpu.lock`) for the life of the process, so a second GPU job waits for the first, and
caps the process at 0.6 of Metal's recommended working set (7.1 GB here; env `NFRAME_MPS_FRACTION`). A job that
needs more stops with an out-of-memory error. Why: GPU memory is wired (it cannot be compressed or swapped), and on
2026-12-10 two 1080p jobs at once wired 14.7 of 16 GB and the kernel's watchdog panicked. Do not raise the cap to
get round an error; free memory in the job instead (the real-clip tools empty the GPU cache after every net).

`estimators/ifnet.py` holds RIFE's network with its forward pass written out stage by stage (it gives the published
forward pass's answers exactly) and a wide form that also sees the frame before the pair and the frame after it.
`estimators/host.py` runs any two-frame (or four-frame) network over the suite and writes its answers, including its
own motion fields and mask at 2.5, which `score` then judges under "its own fields".

### The bend with no training

A two-frame network already measures acceleration, if it is asked about three pairs instead of one. Its half-way
fields for a pair, read on a frame's own pixels (`ifnet.from_first`, `from_second`), are frame-to-frame motion (on
RIFE 4.25: about half a pixel of error on a 15 px pan). From the pair before and the pair after come the `leads`:
the motion from frame 0 to the frame before it, and from frame 1 to the frame after it. Carried to the in-between
along its own two motions they give each point's two accelerations (`ifnet.seed`), and the bend law of the next
section moves the straight-line answer to where the point really is. `--curve cubic` applies that law; `--curve
paper` gives each motion its own parabola, as Quadratic Video Interpolation does (a little better where the
network's own error looks like jerk, wrong where the jerk is real: 35 dB against 60 on `toon/on-twos` before the
guards below). A player that doubles the frame rate has the neighbouring
pairs' fields already: the bend costs it a few warps and one frame of look-ahead, and no further run of the network.

A measured acceleration is nonsense across a cut and wherever a point is hidden in one of the frames, and the
bend is often the little that is left when two large accelerations cancel. So the two are held as their mean (which
bends the path, and does not contain the pair's own motion) and their difference (the jerk), and both carry one
weight, in `ifnet.seed`:

- `trust`: each outer frame pulled back along its lead must look like the frame it leads from, and the pair's two
  frames pulled to the in-between must look like each other; a frame that mostly fails is not believed where it
  happens to pass. Without it the bend gains on most real pairs and loses 8 to 19 dB on every pair next to a cut.
- `agreement`: the two accelerations must bear each other out. One standing alone is what a motion that has slipped
  a period of a repeating pattern looks like (the pictures cannot catch that), and what a sudden start or stop
  looks like, where no smooth law holds.
- Both outer frames or nothing: at a clip's end and beside a cut the answer is the plain network's. (One lead alone
  gains on smooth real shots and loses on jerky ones.)

`estimators/selftest.py` holds these pieces against exact fields from the suite: reading half-way fields on a
frame's own pixels, the accelerations from exact leads, the law's bend against the true one (exact to rounding on a
quadratic or cubic path; under pure jerk the paper's two parabolas miss by half a pixel where the law misses by
none), the trust of a true lead against a lead across a cut, and the agreement of two accelerations.

## Training

```bash
nice python3 -I truth/__main__.py dataset SETS/a --count 6000 -j 6                  # numpy only
nice python3 -I truth/__main__.py dataset SETS/a-val --start 1000000 --count 256 -j 6
nice python3 -I truth/__main__.py dataset SETS/a --far -j 6                         # each point's place in frames 1 and 4 too
nice python3 -I truth/__main__.py dataset SETS/front --count 1536 --start 2000000 --mix front -j 6   # the head pan's kind of shot
$PY -I truth/train/fit.py --data SETS/a [SETS/front ...] --val SETS/a-val --out RUNS/name [--steps 3000] [--frames 4 | --curved]
```

`sample.py` turns a whole number into a random scene in the same language as the catalogue (it never draws a
catalogue case). `train/data.py` photographs each scene: frames 1 to 4 as the camera gives them, the clean in-between
at tau, the exact motion from the in-between to frames 2 and 3, and where each point can be seen. A sample is a
function of its index, so anything else the truth knows (2 to 3 flow, velocity, acceleration, jerk, layer ownership)
can be added later for the same samples. A fifth of the scenes are shot from the hand (the camera's path has two
slow to-and-fro terms added), because in real footage almost nothing moves evenly.

`--mix front` draws from `sample.front` instead: something big in front of a wall with a regular pattern under a
fast pan, usually moving against it (the head pan's kind of shot, from its ingredients; not the catalogue's scene).
In the general draw 8% of scenes have the big thing in front and 2% have it before a patterned wall (fewer still
under a fast pan), and a fine-tune on that draw alone made the head pans worse. A set records its mix in set.json; `fit.py --data` takes several sets and reads them as one. Use a start
index far from the general set's, so that no index is shared.

`train/fit.py` fine-tunes RIFE 4.25 from the released weights with losses that are each asked only where the truth
can answer: the picture, the two motion fields at every stage where their destination can be seen, and the mask
where the point is seen in one frame only. Training runs on the GPU through PyTorch; the Neural Engine only runs
finished networks.

The network makes its picture by mixing the two frames it has pulled into place, and a pixel loss rewards mixing
them half and half wherever they disagree, and wherever they carry grain that the clean target does not. A first
pilot trained that way mixed nearly everywhere: its in-betweens were softer on clean pictures (every head pan lost
3 dB) and would carry less grain than their neighbours on film, while both the suite's PSNR on noisy cases and the
real clips' PSNR went up for it. So the picture is asked only of samples whose frames are clean, the picture loss
does not reach the mask, and a `keep` loss holds the mask to the released network's wherever both frames show the
point (`--grainy-picture`, `--free-mask`, `--keep 0` undo each). What the truth then teaches is the motion, and the
mask where a point is hidden. Validation reports `mix` (the share of points mixed about half and half) and
`psnr_clean` and `psnr_grainy` apart; `estimators/footage.py` reports `detail` beside PSNR for the same reason.
Whether to mix or to pick where both frames show a point is a choice about the look, to be made on real footage.

`--frames 4` trains the wide form, which also sees the frame before the pair and the frame after. In blocks 1 to 4
those two frames arrive pulled to the in-between along the motion found so far, carried on in a straight line; where
the path bends, they arrive out of place by the acceleration, which is the signal. Its added input weights start at
zero (so it starts as RIFE exactly) and move `--boost` times faster than the rest (10 by default).

`--curved` trains the curved form: the wide one with the path's bend made explicit. Every block carries two
accelerations a pixel, A0 (the second difference of the point's places in frames 1, 2, 3) and A1 (in frames 2, 3,
4). With the two motions those are the point's place in all four frames, so the outer frames are pulled to the
in-between exactly, and the two motions are moved by the bend the accelerations imply:

    bend = w (1 − w) / 2 · (A0 (2 − w) / 3 + A1 (1 + w) / 3)

With A0 = A1 that is the paper's parabola; kept apart it is exact for a cubic path, where the paper's two one-sided
parabolas disagree. The law is applied, not learned; the network has only to find the accelerations, and a fourth
loss (`--accel`) asks for them against the exact ones (`dataset --far` writes what that needs: each point's place in
frames 1 and 4). Given the exact accelerations, the law removes about four fifths of the bend on the validation
set (0.66 px to 0.14 px on the bent points; the paper's form leaves 0.22). Validation reports `acc_error` against
`acc_size` (px a frame², what answering zero would score).

The accelerations do not start from nothing (a first try that way learned none in 400 steps). At every stage they
are the measured ones of "The bend with no training" (the leads come from the released RIFE, frozen, and nothing is
learned through them), plus what the network's own head adds. So before any training a curved network gives the
plain network's answer moved by the measured, trusted bend, and training has only the correction to find.

Do not change `sample.py` under a set that still needs `--far`: the scenes are built again from their indices (the
pass checks, and stops if a scene is not the one on disk).

Validation reports the curved paths apart: `bent` are the points whose true place in the in-between is 0.25 px or
more off the straight line between their places in the two frames (and the samples where that is so on average),
`even` the rest: `psnr_bent`, `psnr_even`, `epe_bent`, `epe_even`. A two-frame network cannot know the bend; a
four-frame one can, so this is where the two are to be compared.

## Estimators outside Python

Write `<dir>/<family>/<name>.npz` with `mid` (k, H, W, 3) uint8 and `mid_t` (k,), optionally `flow` (2, H, W) from
frame 2 to frame 3, optionally `flow_2_1` and `flow_2_4` (the same from frame 2 to frames 1 and 4, for the
acceleration and jerk scores), and optionally `tflow` (4, H, W) and `tmask` (H, W) uint8, the estimator's own fields
at 2.5.
Then `score name=<dir>`. A flow is in pixels, dx then dy; a pixel's centre is at (column + 0.5, row + 0.5).
`truth/estimators/host.py` does this for any PyTorch two-frame network, and `truth/estimators/rife.py` for RIFE
4.25. `export` writes the inputs as PNG and raw float32 with a `meta.json` for hosts that cannot read `.npz`.
