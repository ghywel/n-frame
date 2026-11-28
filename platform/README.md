# Platform: the frame-mix hook, and an ffmpeg that has it

## The patches

| patch | applies to | what it does |
|---|---|---|
| [frame-mix-hook.patch](frame-mix-hook.patch) | libplacebo | adds the `PL_HOOK_FRAME_MIX` hook stage: a custom shader is handed the window of source frames around each output instant (1 to 8) with their exact timing, and a `pair_changed` flag so a shader can cache work per source pair. A window that cannot be filled is logged (and, with `PL_FRAME_MIX_STRICT` set, painted magenta instead of silently falling back to the built-in mixer). |
| [frame-mix-nn-threshold.patch](frame-mix-nn-threshold.patch) | ffmpeg | lets the window fire when the output rate equals the input rate (N:N, the field shaders' reading mode), and makes room in the frame queue for windows of five frames or more |
| [hw-base-encode-eof-nullcheck.patch](hw-base-encode-eof-nullcheck.patch) | ffmpeg | an upstream NULL dereference on seek with an `fps=`-scaled output |

`fps=`, frame pacing, `custom_shader_path` and `frame_mixer=` already exist in ffmpeg's `vf_libplacebo.c`; for rate
conversion with a window of up to four frames, libplacebo is the only thing that needs patching. Conversion runs
downward too: `fps=` below the source rate synthesises the output instants that fall between source frames.

## Building

Each script clones ffmpeg and libplacebo, applies the patches, builds, and runs `evaluation/smoke.sh`:

| host | script |
|---|---|
| macOS (Apple silicon or Intel, MoltenVK) | [build-macos.sh](build-macos.sh) |
| Linux, by hand or in a container ([Dockerfile](Dockerfile)) | [build-linux.sh](build-linux.sh) |
| Windows, MSYS2 / mingw-w64 | [build-windows.ps1](build-windows.ps1), which drives [build-windows.sh](build-windows.sh) |

By default each script builds upstream's master of the day. For results comparable with the recorded ones, build the
pinned commits:

```bash
FFMPEG_REF=3a5eb948e76dc6390e4b3cff7becf84bc492b7af \
PLACEBO_REF=285d1cc8af2ab79b72ac662eb09736de8c12392b platform/build-macos.sh
```

The same variables work for the Linux and Windows scripts. A pin applies to a fresh clone; a reused clone must
already be at the pin.

## Where it has run

Apple M5 (macOS 27, MoltenVK 1.4.2; the main host, at the pins above), Intel Mac with a Radeon RX 6600 eGPU (macOS
15.8), Intel Arc A310 (Debian trixie, Mesa; exactly reproducible run to run), Radeon RX 6600 and Radeon Pro 560X
(Windows, MSYS2). NVIDIA is untested.

On macOS, renders wander slightly from run to run unless two MoltenVK switches are set
(`MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS=0`, `MVK_CONFIG_MAX_ACTIVE_METAL_COMMAND_BUFFERS_PER_QUEUE=1`);
[evaluation/synthetic/mvk-env.sh](../evaluation/synthetic/mvk-env.sh) sets them.
