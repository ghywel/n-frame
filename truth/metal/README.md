# Metal passes

Compute kernels that a player on Apple hardware runs beside a network on the Neural Engine, each held against its
PyTorch reference in `truth/estimators/` on suite cases. Nothing here is a timing.

## The measured bend (`bend.metal`)

The four-frame bend of `truth/README.md` ("The bend with no training"): given the half-way fields of the pair and of
the pairs on either side (which a player that doubles the frame rate has already: the network runs once a pair),
the four frames, and the pair's own fields at w, it draws the in-between with each point moved off the straight
line by the acceleration measured over the four frames, as far as that measurement is trusted.

Passes, in order: `unwind` (the leads: half-way fields read on a frame's own pixels), `warp`, `box_trust`,
`row_sums` and `scale_by_mean` (the trust and its whole-frame scaling), `seed_bend` (the two accelerations, their
one weight, the bend), `final_pass` (the fields moved, the picture drawn). Fields are planar float32, as PyTorch
keeps them.

```bash
PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
$PY -I truth/metal/check_bend.py [cases] [--w 0.5] [--weights RUN/last.pt]
```

`check_bend.py` runs the network in PyTorch (on the CPU, so the same every time), hands its fields and the frames to
`bendcheck.swift` (built once into `<cache>/metal/` with `swiftc`; it compiles `bend.metal` when it runs), and
compares every stage with the reference and with `rife.py`'s `as_fn`, which the suite was scored with.

Checked on 2026-12-10, nine cases at w = 0.5 and 0.25 (accelerating, the head pan with acceleration, the six-frame
dash fold, a cel animation on twos, a repeating pattern, a dark film clip): every stage within 1e-3 px or 3e-4 of
trust, the picture within one 8-bit level of the reference (85 to 105 dB apart), and the same PSNR against the
exact in-between as the reference to the hundredth of a dB.

Still to do: run the passes at the resolution the Neural Engine form gives its fields (half size, before they are
scaled up for drawing), and take the fields from the Core ML models instead of PyTorch.
