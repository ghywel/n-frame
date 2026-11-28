# n-frame

A study of real-time, high-quality video frame interpolation.

**This is an AI project.** Its shaders, code, tests and documents are written by AI models (Anthropic's Claude and
OpenAI's GPT) working under the direction of Gareth Herbert.

## The question

Can motion between two frames of film be estimated well enough, and fast enough, to draw the frames in between on a
consumer GPU in real time, without the ghosts, tears and judder that make motion smoothing unwatchable? n-frame
develops interpolation methods against that bar and measures them against a ground truth rather than by eye alone.
Cadence, a separate video player in its own repository, ships the best of them.

## What is here

| | |
|---|---|
| [interpolation/](interpolation/README.md) | The methods under study, each in its own folder with its own README. |
| [interpolation/n-directional/](interpolation/n-directional/README.md) | GPU shaders that estimate optical flow and warp between frames: the production bidirectional shader (what Cadence plays) and its three-, four- and five-frame relatives, all made from one source with switches. |
| [interpolation/mci/](interpolation/mci/README.md) | FFmpeg's motion-compensated interpolator (`minterpolate`, MCI mode), made exact-and-faster: a different method kept as a comparison and an alternative. |
| [evaluation/](evaluation/README.md) | How a method is judged: synthetic scenes with an exact answer, real footage scored against itself, and the tools that read a shader's motion field. |
| [platform/](platform/README.md) | The patch to libplacebo (and two to ffmpeg) that lets a shader see a window of frames at once, and the scripts that build an ffmpeg with them on macOS, Linux and Windows. |

## The idea that makes it possible

Stock libplacebo hands a custom shader one already-blended frame. [platform/frame-mix-hook.patch](platform/frame-mix-hook.patch)
adds a hook stage, `PL_HOOK_FRAME_MIX`, that hands the shader the source frames either side of each output instant
(up to eight) with the exact timing between them. Interpolation then becomes a shader in an ordinary command:

```bash
ffmpeg -init_hw_device vulkan=vk -filter_hw_device vk -i input.mkv \
  -vf "libplacebo=fps=48000/1001:frame_mixer=custom_n:custom_shader_path=interpolation/n-directional/shaders/bidirectional.glsl,format=yuv420p" \
  -c:v libx264 -crf 16 output.mkv
```

## How a change is judged

Real footage watched side by side decides. The synthetic ladder and the withheld-frame scores say where to look and
catch regressions; they do not overrule what the pictures show. A change to the production shader is made in
[interpolation/n-directional/source/bidirectional.glsl](interpolation/n-directional/source/bidirectional.glsl), behind a
switch while it is an experiment, and `evaluation/smoke.sh` must pass.

## History

The full research history (three months of documents, ledgers, probes and some forty earlier shaders) is not in this
repository. It is kept, with its git history, in a separate archive.
