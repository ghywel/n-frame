# Interpolation methods

Each folder is one method. A method earns its place by drawing better in-between frames, at real-time speed, on
footage people watch.

| method | what it is | runs on | status |
|---|---|---|---|
| [n-directional](n-directional/README.md) | Coarse-to-fine optical flow in both directions, made coherent, then a motion-compensated warp; GLSL hook shaders for libplacebo, also translated to Metal for Cadence | any Vulkan GPU through the patched libplacebo; Metal in Cadence | production: Cadence's interpolator |
| [mci](mci/README.md) | FFmpeg's `minterpolate` in its bidirectional MCI mode (EPZS block search, overlapped-block rendering), with an acceleration patch that leaves every output byte unchanged | CPU (SIMD and threads); a GPU renderer experiment | an alternative and a comparison: selectable in Cadence |

The two are independent: they share no code, so where they disagree on a shot, each is a check on the other.

New methods go in a new folder here with a README that says what the method is, how to run it, and what it was
measured against.
