# Sourced, not run: MoltenVK DETERMINISM for every macOS harness that runs ffmpeg + libplacebo.
#
# With MoltenVK's defaults the ladder does not repeat from run to run on macOS: only 2-4 of 42 cases identical on an
# M5, 3 on an RX 6600, up to 6 dB apart. Two of MoltenVK's own switches fix it:
#   - Metal argument buffers OFF: the Apple GPU's random gross dropouts (none in 12 runs, against 5.6 a run);
#   - ONE active command buffer per queue: the race across buffers in flight on the AMD GPU and the Intel UHD 630.
# Together, the M5 repeats itself on 40 of 42 cases, all within 0.01 dB, and the RX 6600 on 41 of 42. The cost is
# 1-2 percent of a ladder run.
#
# Set by default. MVK_DETERMINISTIC=0 keeps MoltenVK's own defaults, for example for a timing run or a sweep of the
# switches themselves. A value already in the environment wins. Linux and Windows are untouched.
# The python tools in evaluation/footage/ that run libplacebo directly set the same two variables.
if [ "$(uname -s)" = "Darwin" ] && [ "${MVK_DETERMINISTIC:-1}" != 0 ]; then
  export MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS="${MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS:-0}"
  export MVK_CONFIG_MAX_ACTIVE_METAL_COMMAND_BUFFERS_PER_QUEUE="${MVK_CONFIG_MAX_ACTIVE_METAL_COMMAND_BUFFERS_PER_QUEUE:-1}"
fi
