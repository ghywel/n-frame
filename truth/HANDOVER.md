# Handover: the truth suite, RIFE with the bend, and the road to a method of our own (2026-12-11)

Read this, then `truth/README.md` (how to run everything) and `truth/STATE.md` (the full record, checkpoints 1–11).
Nothing in `truth/` is committed yet.

## What the project is now

Since 2026-12-10, n-frame works on Apple hardware only: Metal for shaders, the Neural Engine for networks. Vulkan and
libplacebo are out. The aim is motion fields usable as a "sense organ" in other projects, extensible to n frames
(acceleration, jerk), and an interpolator better than RIFE 4.25, which Cadence (the owner's player) ships today.

- **The truth suite** (`truth/`): 359 deterministic synthetic cases in 20 families at 768x432, six frames each,
  with exact in-betweens, exact motion fields and occlusion masks. They cover the motions, interactions, film effects
  and the owner's two hard cases (`hard/head-pan*`, `hard/dash-fold*`). The cache is `~/np-scratch-int/n-frame/truth/v1`.
  `python3 -I truth/__main__.py verify` and `check` run in seconds.
- **Real clips:** 15 guard clips in `~/np-scratch-int/n-frame/guards-20261124/g00–g14.mkv`. The two hardest are
  in `~/np-scratch-int/n-frame/hard-20261210/` (`pan.mkv` from *You Only Live Twice*, `dash.mkv` from *The Spy Who
  Loved Me*; `manifest.json` gives the source times).
- **The owner's rule:** real footage watched side by side decides; metrics only guide.

## The improved RIFE: RIFE 4.25 plus the measured bend (no training)

RIFE assumes straight-line motion between two frames. The bend reads each point's acceleration from RIFE's own
fields for the pairs either side: from (A,0) and from (1,B). It then moves the in-between along the curve
`bend = w(1−w)/2 · (A0(2−w)/3 + A1(1+w)/3)`.

Guards switch it off:
- next to cuts: the trust of each lead, from how well it warps, scaled down when the whole frame fits badly;
- on repeating patterns, where the two leads disagree: the agreement term;
- wherever either outer frame is missing.

- **Code:** `truth/estimators/ifnet.py` (`leads`, `leads_from`, `measured`, `trust`, `agreement`, `seed`, `bend`)
  and `truth/estimators/rife.py` (`as_fn(..., curve="cubic")`, `bent`). `selftest.py` checks it on exact fields.
- **On Metal:** `truth/metal/bend.metal` has seven compute kernels; `bendcheck.swift` and `check_bend.py` check them
  against the PyTorch version. Every stage agrees within 1e-3 px, and the picture within one 8-bit level.

Results, in dB:

| test | RIFE | RIFE + bend |
|---|---|---|
| suite, in-between at 2.5 | 42.32 | +0.31 (accel family +1.7) |
| suite, 4-block (Cadence's) form | — | +0.22 |
| 15 guard clips | 41.61 | 41.85 |
| 15 guard clips, 4-block form | 41.81 | 42.06 |
| pan clip, every frame | 32.68 | 32.95 (best frame +4.2) |
| dash clip, every frame | 29.62 | 29.64 |

- **Fine detail:** 1.078 → 1.058 of the photographed frame's. It is not bought by blurring.
- **Its one bad frame, dash 77:** 42.6 → 38.6 dB (`hard-20261210/look/dash-77.png`). On a near-still display (3.7 px
  of motion), the leads report 6.3 px/frame² of acceleration with trust 0.99, and the bend moves the text about
  0.6 px. It is not visible in the still. A plausibility guard (acceleration against the local speed and against
  what the jerk implies) may catch it. Check that such a guard keeps the pan-start gains.
- **To watch:** `hard-20261210/watch/*-released-over-released-cubic*.mp4`, RIFE on top, at full and half speed.

### In Cadence: done on a branch, timed real time (2026-12-11)

The owner said: "if RIFE + bend is still real time performant it should go into Cadence."

- **The form Cadence can afford:** `truth/estimators/halfbend.py` (PyTorch reference) and
  `truth/metal/halfbend.metal` (kernels).
  - The leads come from fields the core already makes: the previous pair's last in-between and the next pair's
    first. The next pair's first core runs one job early and its field is kept, so each job still runs one core.
  - Everything is at the core's half size, before Cadence's own blend.
  - `rife.py --blocks 4 --curve half:TB:TF` and `footage.py --nets released+half:0.6:0.2` run it.
  - Quality:
    - suite +0.17 to +0.24 dB against Cadence's straight form (accelerating cases +2.0);
    - guard clips 41.82 → 42.06;
    - pan +0.25, dash 0;
    - detail unchanged.
  - `truth/metal/check_halfbend.py`: Metal against the reference, every stage within 5e-4, pictures within one
    8-bit level.
- **Cadence:** branch `claude/rife-bend`, worktree `~/Developer/Cadence/.claude/worktrees/rife-bend`, made from
  `main`. Not committed, not installed.
  - `Player/Sources/Cadence/RIFEEngine.swift` carries halfbend.metal verbatim. `--no-bend` turns the bend off.
  - CADENCE.md's last section records everything.
  - In the player, Cadence's own in-betweens of a half-rate pan clip gain +1.0 dB on average against the
    photographed frames: +4.3 and +4.0 dB where the camera starts to pan.
- **Timed** on a quiet machine, 23.976 → 60, three alternating runs each. Every run: late 0, left out 0.
  - 1080p sample (1152-row model): job 14.7 → 16.4 ms of a 16.7 ms budget.
  - 1920x816 pan clip (896-row model): job 12.0 → 12.8 ms.
  - The log is `~/np-scratch-int/n-frame/hard-20261210/timing-bend-20261211.log`.
- **Margin at 1152 rows is now about 0.3 ms.** The extra 1.6 ms of job time is not explained by the core or the
  encoder, which are unchanged. Measure it first: the likely suspects are a dozen compute encoders a job (one encoder
  with memory barriers would do) and the pack timing.
- **To finish:**
  - Cadence's `mac-tests.sh rife` group. The script asks the keychain for a signing identity, which this session
    must not do; the owner can run it, or a session allowed to.
  - The owner's look at the bent player.
  - Commit and install, at the owner's word.

## The goal: an independent method that isn't RIFE

The bend, trust and agreement code is method-independent: it takes any pair of frame-anchored motion fields. What
is missing is a field estimator and in-between renderer of our own that beats RIFE on the suite and on the clips,
and that runs in real time (Neural Engine network and/or Metal passes).

What three fine-tuning pilots of RIFE taught (`STATE.md`, checkpoints 8–11):
- **Mixing:** trained naively, a network learns to blend its two frames half and half. That averages away grain and
  blurs. Fixed by training the picture loss on grain-free samples only and holding the mask to the released
  network's (`fit.py --keep`). The `detail` measure in `footage.py` catches it.
- **Tearing:** all three pilots gain about 0.4 dB on the guard-clip mean. But they tear repeating structure that
  RIFE draws cleanly: the glass-block wall in the pan, and the dash bars (`look/pan-a3.png`, `dash-a3.png`). They
  also lose 0.75–1.9 dB on the 23 synthetic head pans. Adding head-pan-like training scenes (`--mix front`,
  pilot-a3) closed only a third of that gap. It also makes the suite's head-pan cases less independent of the
  training, so hold them out.
- **Learning the curve did not work:** a four-frame network learning its own curve (pilot-s) did little better
  than the measured bend alone.
- **Training runs on the GPU** (PyTorch on Metal); there is no public way to train on the Neural Engine. Networks
  convert to Core ML and run entirely on the Neural Engine, matching PyTorch to 57–58 dB (`estimators/coreml.py`).

Measuring sticks to beat:
- **Suite:** RIFE 42.32; the exact-path ceilings are straight 48.99, quadratic 50.29 and cubic 50.52; the full
  oracle is 51.76.
- **Motion:** RIFE's frame-to-frame motion is 2.16 px out, and its acceleration 0.96 px/frame² against a true 0.55
  (`score-rife425-flows.txt`). A sense organ should beat that.
- **Clips:** the tables above.

Ideas not tried:
- Supervise motion fields directly with the suite's exact fields; RIFE was trained on pictures (with a distillation teacher), never on exact fields.
- A loss that punishes tearing of repeating structure, with the periodic and head-pan families held out as checks.
- A multi-frame estimator: n-frame's original idea, with acceleration and jerk estimated jointly over four or more
  frames rather than read off pairs.

## House rules

- **Commit or push only when the owner asks.**
- **Ask before installing Cadence.**
- **Keep files in the repo or under `~/np-scratch-int/n-frame/`.** Training sets, runs and logs are in
  `~/np-scratch-int/n-frame/truth/{sets,runs,logs}`.
- **Do not query keychains.**
- **`~/np-scratch-int/n-frame/LOAD.md`:** add a row before any heavy job and remove it after. Run one heavy job at
  a time, under `nice`.
- **No timing or benchmarking** until the owner says the machine is quiet.
- **GPU memory:** every GPU tool goes through `host.device()`, which takes a lock (one GPU job at a time) and caps
  the process at 7.1 GB. On 2026-12-10 two 1080p jobs at once wired 14.7 of 16 GB and panicked the machine. Don't
  raise the cap; free memory in the job.
- **Leave the other uncommitted files alone:** `HANDOVER.md`, `interpolation/n-directional/` (generator, shader,
  OPTIMISATIONS.md) are from other work.
