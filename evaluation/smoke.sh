#!/bin/bash
# Does the toolchain work here, and is every shader what the source makes?
#
#   export FFMPEG=/path/to/ffmpeg FFPROBE=/path/to/ffprobe     (an ffmpeg built with platform/'s patches)
#   evaluation/smoke.sh
#
# Needs no media: the synthetic scenes are generated. Exits non-zero if anything fails.

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
ND="$ROOT/interpolation/n-directional"
FFMPEG="${FFMPEG:-ffmpeg}"
FFPROBE="${FFPROBE:-ffprobe}"
PY="${PY:-python3}"
W="${W:-${TMPDIR:-/tmp}/nframe-smoke}"
export PYTHONDONTWRITEBYTECODE=1
. "$HERE/synthetic/mvk-env.sh"

pass=0; fail=0
ok()   { printf '  \033[32mPASS\033[0m  %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; fail=$((fail+1)); }
head2() { printf '\n\033[1m-- %s\033[0m\n' "$*"; }
rm -rf "$W"; mkdir -p "$W"

head2 "1. every shader in interpolation/n-directional/shaders is what the source makes"
if "$PY" "$ND/generators/generate.py" --check >"$W/gen.log" 2>&1; then ok "$(tail -1 "$W/gen.log")"
else bad "$(tail -1 "$W/gen.log")"; fi

head2 "2. every switch combination renders and compiles here"
. "$HERE/synthetic/scenes.sh"
"$FFMPEG" -v error -y -f lavfi -i "$(scene L1_trans_8px 24)" -frames:v 12 -c:v ffv1 "$W/src.mkv" 2>/dev/null \
  || "$FFMPEG" -v error -y -f lavfi -i "testsrc2=size=640x360:rate=24,format=yuv420p" -frames:v 12 -c:v ffv1 "$W/src.mkv"
for sw in "" PRODUCTION PRODUCTION,WARP_VOTE PRODUCTION,BRANCH_MEMORY PRODUCTION,WARP_VOTE,BRANCH_MEMORY \
          PRODUCTION,BRANCH_MEMORY,FAR_ADOPT PRODUCTION,WARP_VOTE,BRANCH_MEMORY,FAR_ADOPT \
          PRODUCTION,WARP_VOTE,BRANCH_MEMORY,FAR_ADOPT,ONE_SIDED \
          PROP_SYM,SEED_SYM,SUBPEL,SYM_WARP,EDGE_CLAMP \
          PRODUCTION,WARP_VOTE,BRANCH_MEMORY,FAR_ADOPT,ONE_SIDED,PROP_SYM,SEED_SYM,SUBPEL,SYM_WARP,EDGE_CLAMP; do
  "$PY" "$ND/generators/generate.py" --switches "$sw" --out "$W/sw.glsl" >/dev/null
  if "$FFMPEG" -nostdin -v warning -init_hw_device vulkan=vk -filter_hw_device vk -i "$W/src.mkv" \
       -vf "libplacebo=fps=48:frame_mixer=custom_n:custom_shader_path=$W/sw.glsl" -f null - 2>"$W/sw.err" \
     && ! grep -qiE "compile status|failed to|disabling" "$W/sw.err"; then ok "switches: ${sw:-(none: the core)}"
  else bad "switches: ${sw:-(none)}: $(grep -iE 'error|failed' "$W/sw.err" | head -1)"; fi
done

head2 "3. the multi-frame shaders render"
for s in tridirectional quaddirectional quintdirectional bidirectional-4k; do
  if "$FFMPEG" -nostdin -v warning -init_hw_device vulkan=vk -filter_hw_device vk -i "$W/src.mkv" \
       -vf "libplacebo=fps=48:frame_mixer=custom_n:custom_shader_path=$ND/shaders/$s.glsl" -f null - 2>"$W/$s.err" \
     && ! grep -qiE "compile status|failed to|disabling" "$W/$s.err"; then ok "$s"
  else bad "$s: $(grep -iE 'error|failed' "$W/$s.err" | head -1)"; fi
done

head2 "4. the synthetic ladder: production beats a plain blend on a known motion"
if ( cd "$HERE/synthetic" && OUTROOT="$W/bench" FFMPEG="$FFMPEG" FFPROBE="$FFPROBE" bash ./bench.sh L1_trans_8px >"$W/bench.log" 2>&1 \
     && OUTROOT="$W/bench" "$PY" ./analyze.py L1_trans_8px >"$W/analyze.log" 2>&1 ); then ok "bench.sh and analyze.py ran ($(grep -m1 L1_trans "$W/analyze.log" | tr -s ' ' | cut -c1-80))"
else bad "bench.sh: $(tail -2 "$W/bench.log")"; fi
if ( cd "$HERE/synthetic" && FFMPEG="$FFMPEG" FFPROBE="$FFPROBE" bash ./scenecheck.sh L1_trans_8px >"$W/scenecheck.log" 2>&1 ); then ok "scenecheck.sh: the 60 fps render is ground truth for the 24 fps one"
else bad "scenecheck.sh: $(tail -1 "$W/scenecheck.log")"; fi

printf '\n\033[1m== %d passed, %d failed\033[0m\n' "$pass" "$fail"
[ "$fail" = 0 ]
