// bidirectional.glsl -- the source of every n-directional shader
//
// Motion-compensated frame interpolation for libplacebo's PL_HOOK_FRAME_MIX stage: for each output instant between
// two source frames it estimates optical flow in both directions and draws the in-between frame from both.
// This file is not loaded as it stands. interpolation/n-directional/generators/generate.py renders it with a set of
// switches (the fences below), prunes the passes nothing reads, and writes the shaders in ../shaders/:
//
//   //#if SWITCH ... //#endif        lines present when SWITCH is on
//   //#if !SWITCH ... //#endif       lines present when SWITCH is off (what the feature replaces)
//   //#repeat N ... //#endrepeat     the block N times, {iter} numbered from 1
//
//   PRODUCTION      what production adds over the CORE: the variational cascade and its medians, the global-motion
//                   seed, the zero-descent Moire guard, the coherence gate, the coarse texture energy, the alias prior
//                   and carry, the outline adoption, the print lattice, the motion-aware cut gate, the fade
//                   compensation. With every switch off the file is the core, which the tri-, quad- and
//                   quintdirectional generators build on.
//   WARP_VOTE       the final warp's vector voted among four candidates by how well the two frames agree
//   BRANCH_MEMORY   the previous pair's final field offered again to the 1/8 level, taken only on a tie
//   FAR_ADOPT       a badly matched quarter texel takes a far or near texel's vector that matches better; on a
//                   lattice a tie goes to what most far texels and the previous pair hold
//   ONE_SIDED       the band a moving object covers or uncovers drawn from the one frame that shows it
//
// THE PIPELINE (every switch on). A 4-level coarse-to-fine block-matching pyramid (1/16 -> 1/8 -> 1/4 -> 1/2
// resolution, 3x3 SAD windows) runs independently A->B and B->A. The 1/16 search starts from three seeds (its own,
// last pair's, the frame's dominant shift); the 1/8 level refines four candidates plus a zero seed and propagates
// confident flow into flat neighbours (three contrast-weighted passes and a data check); the quarter level resolves
// periodic textures (alias carry, print lattice, outline adoption, FAR_ADOPT); variational (Horn-Schunck) iterations
// and vector medians at 1/4 and 1/2 resolution make the field coherent. The final pass warps both frames along the
// half-resolution A->B field and blends them, with the coherence gate, the vote and ONE_SIDED deciding where a plain
// warp would ghost, and a scene-cut gate that shows the nearer frame across a cut.
//
// REQUIRES a libplacebo built with platform/frame-mix-hook.patch: stock libplacebo has no PL_HOOK_FRAME_MIX stage and
// no `pair_changed` field.
//
// CACHING. Every flow search and median, and every per-pair pass of the later layers, is gated on `pair_changed`:
// output frames between the same two source frames differ only in `mix_t`, and the flow never depends on `mix_t`, so
// a repeated pair reads back its stored result. Storage textures take literal sizes only, so each is sized for a
// 3840x2160 source at its level's divisor; a larger source would read and write outside them. The cache has no
// explicit invalidation at a discontinuity (a seek): the next pair's `pair_changed` recomputes it, and what the
// later layers keep across pairs (the branch memory, the previous pair's B->A field) is offered, never trusted.
//
// Bound by the FRAME_MIX stage:
//   HOOKED  = the source frame before the output instant      NEXT  = the source frame after it
//   mix_t   = 0.0 (at HOOKED) .. 1.0 (at NEXT)                 pair_changed = HOOKED/NEXT differ from the last call
// ---------------------------------------------------------------------
// Sixteenth-res luma (coarsest search level)
//
// In PRODUCTION the 1/16 and 1/8 luma textures carry a second channel, .g: the texture energy (each 4x4 block's
// 2-px gradient magnitude, Gaussian-smoothed with sigma 12 px), which the coarse and 1/8 SADs match alongside luma
// (ENERGY_W_S, ENERGY_W_E).
// ---------------------------------------------------------------------
//#if PRODUCTION
// ---------------------------------------------------------------------
// GLOBAL_GAIN: the pair's luma gain and offset, so that a fade or a change of lighting is not read as motion.
// Frame B's luma is compensated wherever the matcher reads it; the picture is not. GLOBAL_GAIN.rg = (g, b) with
// B = g A + b; (1, 0) is the identity.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!SAVE GAIN_GRID
//!WIDTH 32
//!HEIGHT 18
//!COMPONENTS 2
//!DESC [gain] frames A and B: mean luma over each cell of a 32 x 18 grid
vec4 hook() {
    vec2 c = floor(gl_FragCoord.xy);
    float sa = 0.0, sb = 0.0;
    for (int j = 0; j < 8; j++) {
        for (int i = 0; i < 8; i++) {
            vec2 uv = (c + (vec2(float(i), float(j)) + 0.5) / 8.0) / vec2(32.0, 18.0);
            sa += dot(HOOKED_tex(uv).rgb, vec3(0.299, 0.587, 0.114));
            sb += dot(NEXT_tex(uv).rgb, vec3(0.299, 0.587, 0.114));
        }
    }
    return vec4(sa / 64.0, sb / 64.0, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND GAIN_GRID
//!SAVE GAIN_FIT
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 2
//!DESC [gain] the pair's luma gain and offset, B = g A + b, a trimmed fit (identity inside the dead band)
const float GG_DEAD = 0.00980392;   // 2.5/255: a fit that moves no luma level by more than this is left as identity
// Four rounds of a least-squares line fit over the 32 x 18 cells, each round keeping only the cells within 2.5 sigma
// of the previous fit. Identity if fewer than half the cells are kept.
vec4 hook() {
    float g = 1.0, b = 0.0, s = 1.0e9, kept = 0.0;
    for (int it = 0; it < 4; it++) {
        float sw = 0.0, sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
        for (int y = 0; y < 18; y++) {
            for (int x = 0; x < 32; x++) {
                vec2 m = texelFetch(GAIN_GRID_raw, ivec2(x, y), 0).rg;
                float w = abs(m.y - (g * m.x + b)) <= 2.5 * s ? 1.0 : 0.0;
                sw += w; sx += w * m.x; sy += w * m.y; sxx += w * m.x * m.x; sxy += w * m.x * m.y;
            }
        }
        kept = sw;
        if (sw < 1.0) break;
        float mx = sx / sw, my = sy / sw, vx = sxx / sw - mx * mx;
        g = vx > 1.0e-4 ? clamp((sxy / sw - mx * my) / vx, 0.5, 2.0) : 1.0;
        b = my - g * mx;
        float ss = 0.0, n = 0.0;
        for (int y = 0; y < 18; y++) {
            for (int x = 0; x < 32; x++) {
                vec2 m = texelFetch(GAIN_GRID_raw, ivec2(x, y), 0).rg;
                float r = m.y - (g * m.x + b);
                float w = it == 0 || abs(r) <= 2.5 * s ? 1.0 : 0.0;
                ss += w * r * r; n += w;
            }
        }
        s = max(sqrt(ss / max(n, 1.0)), 0.5 / 255.0);
    }
    float effect = max(abs(b), abs(g - 1.0 + b));
    if (effect < GG_DEAD || kept < 0.5 * 576.0)
        return vec4(1.0, 0.0, 0.0, 0.0);
    return vec4(g, b, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND GAIN_FIT
//!SAVE GAIN_CHECK
//!WIDTH 32
//!HEIGHT 18
//!COMPONENTS 2
//!DESC [gain] the frames' zero-motion difference over each cell's taps, raw and with the fitted gain taken out
vec4 hook() {
    vec2 c = floor(gl_FragCoord.xy);
    vec2 gg = texelFetch(GAIN_FIT_raw, ivec2(0), 0).rg;
    float raw = 0.0, comp = 0.0;
    for (int j = 0; j < 8; j++) {
        for (int i = 0; i < 8; i++) {
            vec2 uv = (c + (vec2(float(i), float(j)) + 0.5) / 8.0) / vec2(32.0, 18.0);
            float a = dot(HOOKED_tex(uv).rgb, vec3(0.299, 0.587, 0.114));
            float b = dot(NEXT_tex(uv).rgb, vec3(0.299, 0.587, 0.114));
            raw += abs(a - b); comp += abs(a - (b - gg.y) / gg.x);
        }
    }
    return vec4(raw, comp, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND GAIN_FIT
//!BIND GAIN_CHECK
//!SAVE GLOBAL_GAIN
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 2
//!DESC [gain] the fit accepted only if it explains the frames: compensated difference under GG_ACCEPT of the raw
const float GG_ACCEPT = 0.7;
vec4 hook() {
    vec2 gg = texelFetch(GAIN_FIT_raw, ivec2(0), 0).rg;
    float raw = 0.0, comp = 0.0;
    for (int y = 0; y < 18; y++) {
        for (int x = 0; x < 32; x++) {
            vec2 s = texelFetch(GAIN_CHECK_raw, ivec2(x, y), 0).rg;
            raw += s.x; comp += s.y;
        }
    }
    return comp < GG_ACCEPT * raw ? vec4(gg, 0.0, 0.0) : vec4(1.0, 0.0, 0.0, 0.0);
}

//#endif
//!HOOK FRAME_MIX
//!BIND HOOKED
//#if !PRODUCTION
//!SAVE LUMA_A_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//#else
//!SAVE ENERGY_A_Q0
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//#endif
//!COMPONENTS 1
//#if !PRODUCTION
//!DESC [bi] downsample frame A to 1/16 res (luma)
//#else
//!DESC [energy] frame A: each 4x4 block's 2-px gradient magnitude, dense 2x2 taps (1/4 res)
float lum_q(vec2 p) { return dot(HOOKED_tex(p).rgb, vec3(0.299, 0.587, 0.114)); }
//#endif
vec4 hook() {
//#if !PRODUCTION
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
//#else
    float e = 0.0;
    for (int j = 0; j < 2; j++) {
        for (int i = 0; i < 2; i++) {
            vec2 p = HOOKED_pos + (vec2(float(i), float(j)) * 2.0 - 1.0) * HOOKED_pt;
            float c = lum_q(p);
            e += abs(lum_q(p + vec2(2.0, 0.0) * HOOKED_pt) - c) + abs(lum_q(p + vec2(0.0, 2.0) * HOOKED_pt) - c);
        }
    }
    return vec4(e / 4.0, 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND ENERGY_A_Q0
//!SAVE ENERGY_A_Q1
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [energy] frame A: horizontal Gaussian, sigma 12 px
vec4 hook() {
    float e = 0.0, w = 0.0;
    for (int i = -6; i <= 6; i++) {
        float g = exp(-float(i * i) / 18.0);
        e += g * ENERGY_A_Q0_tex(ENERGY_A_Q0_pos + vec2(float(i), 0.0) * ENERGY_A_Q0_pt).r;
        w += g;
    }
    return vec4(e / w, 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND ENERGY_A_Q1
//!SAVE ENERGY_A
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [energy] frame A: vertical Gaussian, sigma 12 px -> the smoothed texture energy
vec4 hook() {
    float e = 0.0, w = 0.0;
    for (int i = -6; i <= 6; i++) {
        float g = exp(-float(i * i) / 18.0);
        e += g * ENERGY_A_Q1_tex(ENERGY_A_Q1_pos + vec2(0.0, float(i)) * ENERGY_A_Q1_pt).r;
        w += g;
    }
    return vec4(e / w, 0, 0, 0);
//#endif
}

//!HOOK FRAME_MIX
//!BIND NEXT
//#if PRODUCTION
//!BIND GLOBAL_GAIN
//!SAVE ENERGY_B_Q0
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [energy] frame B: each 4x4 block's 2-px gradient magnitude, dense 2x2 taps (1/4 res)
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
float lum_q(vec2 p) { return gg_b(dot(NEXT_tex(p).rgb, vec3(0.299, 0.587, 0.114))); }
vec4 hook() {
    float e = 0.0;
    for (int j = 0; j < 2; j++) {
        for (int i = 0; i < 2; i++) {
            vec2 p = NEXT_pos + (vec2(float(i), float(j)) * 2.0 - 1.0) * NEXT_pt;
            float c = lum_q(p);
            e += abs(lum_q(p + vec2(2.0, 0.0) * NEXT_pt) - c) + abs(lum_q(p + vec2(0.0, 2.0) * NEXT_pt) - c);
        }
    }
    return vec4(e / 4.0, 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND ENERGY_B_Q0
//!SAVE ENERGY_B_Q1
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [energy] frame B: horizontal Gaussian, sigma 12 px
vec4 hook() {
    float e = 0.0, w = 0.0;
    for (int i = -6; i <= 6; i++) {
        float g = exp(-float(i * i) / 18.0);
        e += g * ENERGY_B_Q0_tex(ENERGY_B_Q0_pos + vec2(float(i), 0.0) * ENERGY_B_Q0_pt).r;
        w += g;
    }
    return vec4(e / w, 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND ENERGY_B_Q1
//!SAVE ENERGY_B
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [energy] frame B: vertical Gaussian, sigma 12 px -> the smoothed texture energy
vec4 hook() {
    float e = 0.0, w = 0.0;
    for (int i = -6; i <= 6; i++) {
        float g = exp(-float(i * i) / 18.0);
        e += g * ENERGY_B_Q1_tex(ENERGY_B_Q1_pos + vec2(0.0, float(i)) * ENERGY_B_Q1_pt).r;
        w += g;
    }
    return vec4(e / w, 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND ENERGY_A
//!SAVE LUMA_A_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 2
//!DESC [bi] downsample frame A to 1/16 res (luma; .g the smoothed texture energy, one sample)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), ENERGY_A_tex(HOOKED_pos).r, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND ENERGY_B
//#endif
//!SAVE LUMA_B_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//#if !PRODUCTION
//!COMPONENTS 1
//!DESC [bi] downsample frame B to 1/16 res (luma)
//#else
//!COMPONENTS 2
//!DESC [bi] downsample frame B to 1/16 res (luma; .g the smoothed texture energy, one sample)
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
//#endif
vec4 hook() {
//#if !PRODUCTION
    return vec4(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
//#else
    return vec4(gg_b(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114))), ENERGY_B_tex(NEXT_pos).r, 0, 0);
//#endif
}


// ---------------------------------------------------------------------
// SCENE-CUT GATE: mean |A - B| of the 1/16 luma over the whole frame, as a single number.
//
// Across a hard cut the two source frames are unrelated: there is no correspondence to find, and interpolating
// superimposes two shots as a ghosted double exposure. A hard switch is right here, unlike at an occlusion
// boundary (where most of the frame still corresponds): at a cut nothing corresponds, and the edit itself is a
// hard switch, so reproducing it is the correct output.
//
// The statistic answers "are these two frames too different to blend", not "is there a cut". A cut between
// visually similar shots scores like ordinary fast motion, and interpolating across it does no visible harm, so
// the gate fires on the cases that look wrong. Mean difference is preferred to the fraction of pixels changed
// beyond a threshold (diluted by grain in dark material) and to the ratio of post-warp residual to raw
// difference (the 1/16 flow explains too little motion for that ratio to separate cuts).
//
// Sampled on a fixed 24 x 24 grid: a global statistic needs only a few hundred samples, and the sample count is
// the whole cost of a pass that runs as a single invocation.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//!SAVE SCENE_DIFF
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [bi] scene-cut statistic (whole-frame luma difference)
vec4 hook() {
    const int N = 24;
    float acc = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            acc += abs(LUMA_A_S_tex(uv).r - LUMA_B_S_tex(uv).r);
        }
    }
    return vec4(acc / float(N * N), 0.0, 0.0, 0.0);
}

//#if PRODUCTION
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND ENERGY_A
//!SAVE LUMA_A_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [bi] downsample frame A to 1/8 res (luma; .g the smoothed texture energy, one sample)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), ENERGY_A_tex(HOOKED_pos).r, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND ENERGY_B
//!SAVE LUMA_B_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [bi] downsample frame B to 1/8 res (luma; .g the smoothed texture energy, one sample)
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec4 hook() {
    return vec4(gg_b(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114))), ENERGY_B_tex(NEXT_pos).r, 0, 0);
}

//!TEXTURE ALIAS_E_AB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_E_BA_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_E_M_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND ALIAS_E_AB_ST
//!BIND ALIAS_E_BA_ST
//!BIND ALIAS_E_M_ST
//!SAVE ALIAS_E_AB
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [alias] the 1/8 level's two basins per cell, A->B and B->A: the best shift, the best rival behind a ridge, the margin
// An exhaustive +-3 texel SAD search (5x5 window) per cell, each direction. Output and ALIAS_E_AB_ST (B->A in
// ALIAS_E_BA_ST): .xy the best shift, .zw the best rival 2+ texels away behind a cost ridge, in 1/8 texels.
// ALIAS_E_M_ST.xy (A->B, B->A): the margin, rival minus best in units of the curve's typical rise (mean cost
// minus minimum). No rival: the best twice and a margin of 1e6. A flat cell (luma range under 0.02) gives zero
// shifts. The 1/8 refine passes read this for ALIAS_PRIOR. Cached per source pair.
const float ALIAS_LAMBDA = 0.001;   // small cost per 1/8 texel of shift (L1), breaking exact ties toward zero
float alias_sad(vec2 uv, vec2 d, bool ba) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            vec2 w = uv + o + d * LUMA_A_E_pt;
            s += ba ? abs(LUMA_B_E_tex(uv + o).r - LUMA_A_E_tex(w).r) : abs(LUMA_A_E_tex(uv + o).r - LUMA_B_E_tex(w).r);
        }
    return s + ALIAS_LAMBDA * (abs(d.x) + abs(d.y));
}
float alias_range(vec2 uv, bool ba) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            float l = ba ? LUMA_B_E_tex(uv + o).r : LUMA_A_E_tex(uv + o).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return hi - lo;
}
vec4 alias_basins(vec2 uv, bool ba, out float margin) {
    margin = 1000000.0;
    if (alias_range(uv, ba) < 0.02) return vec4(0.0);
    // The 49 shifts' 5 x 5 windows read the cell's own frame at 25 places and the other on one 11 x 11 grid: each once.
    float own[25], oth[121];
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            own[(y + 2) * 5 + x + 2] = ba ? LUMA_B_E_tex(uv + o).r : LUMA_A_E_tex(uv + o).r;
        }
    for (int y = -5; y <= 5; y++)
        for (int x = -5; x <= 5; x++) {
            vec2 w = uv + vec2(float(x), float(y)) * LUMA_A_E_pt;
            oth[(y + 5) * 11 + x + 5] = ba ? LUMA_A_E_tex(w).r : LUMA_B_E_tex(w).r;
        }
    float c[49];
    float cmin = 1.0e30, csum = 0.0;
    int i1 = 24;
    for (int j = 0; j < 49; j++) {
        int dx = j % 7 - 3, dy = j / 7 - 3;
        float s = 0.0;
        for (int v = -2; v <= 2; v++)
            for (int u = -2; u <= 2; u++)
                s += abs(own[(v + 2) * 5 + u + 2] - oth[(dy + v + 5) * 11 + dx + u + 5]);
        s += ALIAS_LAMBDA * (abs(float(dx)) + abs(float(dy)));
        c[j] = s; csum += s;
        if (s < cmin) { cmin = s; i1 = j; }
    }
    float S = max(csum / 49.0 - cmin, 1.0e-4);
    ivec2 a = ivec2(i1 % 7 - 3, i1 / 7 - 3);
    int i2 = i1;
    for (int j = 0; j < 49; j++) {
        ivec2 b = ivec2(j % 7 - 3, j / 7 - 3);
        int n = max(abs(b.x - a.x), abs(b.y - a.y));
        if (n < 2) continue;
        float ridge = 0.0;
        for (int k = 1; k < n; k++) {
            ivec2 p = ivec2(floor(vec2(a) + vec2(b - a) * float(k) / float(n) + 0.5));
            ridge = max(ridge, c[(p.y + 3) * 7 + p.x + 3]);
        }
        if (ridge - max(cmin, c[j]) < 0.25 * S) continue;
        float m = (c[j] - cmin) / S;
        if (m < margin) { margin = m; i2 = j; }
    }
    return vec4(vec2(a), vec2(float(i2 % 7 - 3), float(i2 / 7 - 3)));
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(ALIAS_E_AB_ST, coord);
    float m_ab, m_ba;
    vec4 ab = alias_basins(LUMA_A_E_pos, false, m_ab);
    vec4 ba = alias_basins(LUMA_A_E_pos, true, m_ba);
    imageStore(ALIAS_E_AB_ST, coord, ab);
    imageStore(ALIAS_E_BA_ST, coord, ba);
    imageStore(ALIAS_E_M_ST, coord, vec4(m_ab, m_ba, 0.0, 0.0));
    return ab;
}

// ---------------------------------------------------------------------
// The global-motion seed: the frame's dominant shift at the coarse level, A -> B, in half-texel steps over
// +-4 x +-2 texels. One texel of GLOBAL_COST per candidate shift, each the SAD of A against B shifted, on a
// 16 x 16 sparse grid over the central 60% of the frame; then GLOBAL_SHIFT, one texel, the argmin in 1/16
// texels. A per-texel search cannot resolve a shift that aliases the texture's own period at this level; the
// frame as a whole can, because the coarser structure breaks the tie.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//!BIND LUMA_A_E
//!SAVE GLOBAL_COST
//!WIDTH 17
//!HEIGHT 9
//!COMPONENTS 2
//!DESC [global] the cost of every candidate frame shift; at the zero shift, the frame's Moire evidence too
vec4 hook() {
    ivec2 c = ivec2(LUMA_A_S_pos * vec2(17.0, 9.0));
    vec2 shift = (vec2(c) * 0.5 - vec2(4.0, 2.0)) * LUMA_A_S_pt;
    const int N = 16;
    float acc = 0.0, moire = 0.0;
    bool zero = (c == ivec2(17 / 2, 9 / 2));
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = vec2(0.2, 0.2) + (vec2(float(x), float(y)) + 0.5) / float(N) * 0.6;
            acc += abs(LUMA_A_S_tex(uv).r - LUMA_B_S_tex(uv + shift).r);
            if (zero) {
                // the coarse level's Moire evidence here, as moire_s() reads it per texel: point contrast at
                // 1/16 against the same footprint box-averaged from 1/8; texture above the coarse level's
                // Nyquist survives point sampling at full contrast and the box takes it out
                float plo = 1.0, phi = 0.0, blo = 1.0, bhi = 0.0;
                for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
                    vec2 q = uv + vec2(float(i), float(j)) * LUMA_A_S_pt;
                    float pv = LUMA_A_S_tex(q).r;
                    float bv = 0.25 * (LUMA_A_E_tex(q + vec2(-0.25, -0.25) * LUMA_A_S_pt).r + LUMA_A_E_tex(q + vec2(0.25, -0.25) * LUMA_A_S_pt).r
                                     + LUMA_A_E_tex(q + vec2(-0.25, 0.25) * LUMA_A_S_pt).r + LUMA_A_E_tex(q + vec2(0.25, 0.25) * LUMA_A_S_pt).r);
                    plo = min(plo, pv); phi = max(phi, pv); blo = min(blo, bv); bhi = max(bhi, bv);
                }
                float cp = phi - plo, cb = bhi - blo;
                moire += cp > 0.02 ? clamp(1.0 - cb / cp, 0.0, 1.0) : 0.0;
            }
        }
    }
    return vec4(acc / float(N * N), moire / float(N * N), 0.0, 0.0);
}

//!TEXTURE GLOBAL_PREV
//!SIZE 1 1
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND GLOBAL_COST
//!BIND GLOBAL_PREV
//!SAVE GLOBAL_SHIFT
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 2
//!DESC [global] the frame's dominant shift, in coarse texels
vec4 hook() {
    float best = 1.0e30; vec2 bestShift = vec2(0.0);
    for (int y = 0; y < 9; y++) {
        for (int x = 0; x < 17; x++) {
            float cst = GLOBAL_COST_tex((vec2(float(x), float(y)) + 0.5) / GLOBAL_COST_size).r;
            // a small pull toward zero: a flat cost surface (a blank frame) must not pick a large shift
            vec2 s = vec2(float(x), float(y)) * 0.5 - vec2(4.0, 2.0);
            cst += 0.002 * length(s);
            if (cst < best) { best = cst; bestShift = s; }
        }
    }
    // Three gates zero the shift; there is deliberately no margin test against the runner-up, since on a
    // tracking shot the still subject makes every cost surface two-valued and such a test makes the prior flicker.
    // Temporal: a pan persists, so a raw best that jumps by more than a texel from the previous pair's is the cost
    // surface's noise (on aliased periodic texture the minimum moves every pair). The raw best is stored once per
    // pair, not per output frame, so a pan that starts is accepted from its second pair.
    vec2 prev = imageLoad(GLOBAL_PREV, ivec2(0)).xy;
    vec2 raw = bestShift;
    // Moire: where the frame's texture lies above the coarse level's Nyquist (a fine periodic print), what moves
    // at 1/16 is a Moire at its own speed, and the shift found is the Moire's, not the frame's. A frame whose mean
    // Moire evidence (GLOBAL_COST.g at the zero shift, as moire_s() reads it per texel) exceeds this keeps no shift.
    const float GLOBAL_MOIRE_MAX = 0.25;
    if (GLOBAL_COST_tex((vec2(17 / 2, 9 / 2) + 0.5) / GLOBAL_COST_size).g > GLOBAL_MOIRE_MAX) bestShift = vec2(0.0);
    if (max(abs(raw.x - prev.x), abs(raw.y - prev.y)) > 1.0) bestShift = vec2(0.0);
    if (pair_changed) imageStore(GLOBAL_PREV, ivec2(0), vec4(raw, 0.0, 0.0));
    // Speed: only a fast pan keeps the seed. Within a texel and a half (24 px) the per-texel search reaches the
    // motion on its own and the seed adds only its mistakes: small periodic motions can read a wrong shift of
    // about a texel that passes every gate above, since consecutive wrong picks can agree. Faded in between one
    // and two texels of raw shift, so nothing switches.
    bestShift *= smoothstep(1.0, 2.0, length(raw));
    return vec4(bestShift, 0.0, 0.0);
}

//#endif
// ---------------------------------------------------------------------
// Sixteenth-res coarse search, both directions in one dispatch: a 5-step descent with a 3x3 SAD window
// (COARSE_WINDOW_RADIUS) from several starts. Results in 1/16 texels: FLOW_S_*_CACHE .xy from zero, .zw from
// a second basin; FLOW_S_*_CACHE2 .xy from the previous pair's vector, .zw (PRODUCTION) from the global shift.
// Cached across repeated output frames sharing the same source pair: see CACHING at the top of this file.
// ---------------------------------------------------------------------
//!TEXTURE FLOW_S_AB_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_AB_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_BA_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_BA_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_S_AB_CACHE
//!BIND FLOW_S_AB_CACHE2
//!BIND FLOW_S_BA_CACHE
//!BIND FLOW_S_BA_CACHE2
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//#if PRODUCTION
//!BIND GLOBAL_SHIFT
//#endif
//!SAVE FLOW_S_AB
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 4
//!DESC [bi] coarse flow search A->B and B->A (1/16 res) [fused: one dispatch]

// Matching-window radius of the coarse SAD: 1 is a 3x3 window, a 48 px footprint at 1/16 res (the sad5x5 names
// predate it). A window that straddles a motion boundary spreads that motion into neighbouring static content;
// a narrower one spreads it less. Independent of local_contrast_5x5_s()'s fixed 5x5 window, which only decides
// whether there is enough texture to trust a match at all.
const int COARSE_WINDOW_RADIUS = 1;

//#if PRODUCTION
const float ENERGY_W_S = 8;   // the texture-energy term's weight (COARSE_ENERGY)
//#endif
float sad5x5_s(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
//#if !PRODUCTION
            s += abs(LUMA_A_S_tex(uv_a + o).r - LUMA_B_S_tex(uv_b + o).r);
//#else
            vec2 la = LUMA_A_S_tex(uv_a + o).rg, lb = LUMA_B_S_tex(uv_b + o).rg;
            s += abs(la.r - lb.r) + ENERGY_W_S * abs(la.g - lb.g);
//#endif
        }
    }
    return s;
}

// Low-signal gate. local_contrast_5x5_s() is the max - min luma of the reference block over a fixed 5x5 window.
// Below MIN_CONTRAST there is no real texture to match (shadow sensor noise, or a flat surface), and whatever the
// search finds is a noise correlation, not motion; the block gets zero flow from every start. REG_LAMBDA does not
// cover this: it breaks near-ties on a flat cost surface, but noise makes a jagged one, where a wrong offset can
// beat zero by more than a small bias. Without the gate, dark backgrounds fire as large, incoherent motion.
// Applied only at this level: the finer levels search near the seeds they inherit, so a zero here propagates.
//
// Lower it if real low-contrast motion is missed; raise it if dark noise still fires. If raising it stops
// helping, the noise has real local contrast (e.g. lifted shadows) and the gate needs mean luma as well.
const float MIN_CONTRAST = 0.02;

float local_contrast_5x5_s(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_A_S_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

// Small-magnitude bias, a cost per 1/16 texel of offset: breaks near-ties in flat or low-texture regions toward
// small or zero motion instead of letting the search wander onto an arbitrary large offset (which produces
// coherent local "fisheye" bulges rather than noise). Small enough that any genuinely stronger match wins.
const float REG_LAMBDA = 0.06;

// Five-step descent from `start` (an offset in uv units) for the A->B match; cost = SAD + REG_LAMBDA per 1/16 texel
// of offset. Returns the best offset in uv units and, in best_cost, its cost.
vec2 descend_s(vec2 uv, vec2 start, out float best_cost) {
    // Tie-breaking margin. A strict `<` in a fixed scan order already settles an exact tie (the incumbent wins);
    // the risk is the near-tie on a flat cost surface, where two candidates differ by less than the arithmetic
    // noise of the evaluation, so the pick flips on a rounding difference and the whole warp for the pair is
    // built on it. GPU paths that are not bit-reproducible run to run (MoltenVK on macOS) expose this.
    //
    // A candidate must beat the incumbent by a relative TIE_MARGIN, which moves the decision off the plateau where
    // the ambiguity lives (a flat surface sits at a cost ratio of ~1.0). Relative, because floating-point error
    // is relative. Preferring the incumbent is also the conservative bias REG_LAMBDA argues for: it is the
    // previous iteration's estimate, seeded at the start offset (at the refine levels, the inherited seed).
    //
    // 1e-4 absorbs a one-ULP (1e-7 relative) perturbation of every cost. A larger margin starts refusing genuine
    // improvements where the cost surface is legitimately shallow (motion near the search's reach, period-ambiguous
    // texture).
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = start;
    best_cost = sad5x5_s(uv, uv + start) + REG_LAMBDA * length(start / LUMA_A_S_pt);
    // Starting step in 1/16 texels, halved over the 5 iterations: the reach from the start is step_px * 1.9375
    // texels, ~23 px of source at 0.75. A longer reach locks onto spurious matches on semi-repetitive texture
    // (a backlit hair edge against bokeh). If fast motion is under-tracked, raise it gradually; if long-reach
    // false matches persist, lower it or raise REG_LAMBDA, which biases against distant offsets without a hard cap.
    float step_px = 0.75;
    for (int iter = 0; iter < 5; iter++) {
        vec2 cand_best = best_off;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                if (x == 0 && y == 0)
                    continue;
                vec2 off = best_off + vec2(float(x), float(y)) * step_px * LUMA_A_S_pt;
                float cost = sad5x5_s(uv, uv + off)
                           + REG_LAMBDA * length(off / LUMA_A_S_pt);
                if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                    best_cost = cost;
                    cand_best = off;
                }
            }
        }
        best_off = cand_best;
        step_px *= 0.5;
    }
    return best_off;
}
// The B->A twins of sad5x5_s(), local_contrast_5x5_s() and descend_s(): frame B is the reference.
float sad5x5_s2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
//#if !PRODUCTION
            s += abs(LUMA_B_S_tex(uv_b + o).r - LUMA_A_S_tex(uv_a + o).r);
//#else
            vec2 lb2 = LUMA_B_S_tex(uv_b + o).rg, la2 = LUMA_A_S_tex(uv_a + o).rg;
            s += abs(lb2.r - la2.r) + ENERGY_W_S * abs(lb2.g - la2.g);
//#endif
        }
    }
    return s;
}
float local_contrast_5x5_s2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_B_S_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}
vec2 descend_s2(vec2 uv, vec2 start, out float best_cost) {
    // TIE_MARGIN and step_px: see descend_s() above.
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = start;
    best_cost = sad5x5_s2(uv, uv + start) + REG_LAMBDA * length(start / LUMA_A_S_pt);
    float step_px = 0.75;
    for (int iter = 0; iter < 5; iter++) {
        vec2 cand_best = best_off;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                if (x == 0 && y == 0)
                    continue;
                vec2 off = best_off + vec2(float(x), float(y)) * step_px * LUMA_A_S_pt;
                float cost = sad5x5_s2(uv, uv + off)
                           + REG_LAMBDA * length(off / LUMA_A_S_pt);
                if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                    best_cost = cost;
                    cand_best = off;
                }
            }
        }
        best_off = cand_best;
        step_px *= 0.5;
    }
    return best_off;
}
// The B->A coarse search, run inside the A->B hook below (one dispatch); writes FLOW_S_BA_CACHE and _CACHE2.
void coarse_ba() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return;

    vec2 uv_b = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_BA_CACHE, coord).xy * LUMA_A_S_pt;

    if (local_contrast_5x5_s2(uv_b) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_BA_CACHE, coord, result);
        imageStore(FLOW_S_BA_CACHE2, coord, result);
        return;
    }

    // Descents from zero (a); from the cheapest neighbour on the 1-texel ring around zero other than a's result,
    // to find a second basin (b); from the previous pair's .xy result (c); in PRODUCTION from the negated global
    // shift (g).
    float cost_a, cost_b, cost_c;
    vec2 off_a = descend_s2(uv_b, vec2(0.0), cost_a);
    vec2 start_b = vec2(0.0);
    float best_ring = 1.0e30;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            if (length((o - off_a) / LUMA_A_S_pt) < 0.75)
                continue;
            float c = sad5x5_s2(uv_b, uv_b + o) + REG_LAMBDA * length(o / LUMA_A_S_pt);
            if (c < best_ring) {
                best_ring = c;
                start_b = o;
            }
        }
    }
    vec2 off_b = descend_s2(uv_b, start_b, cost_b);
    vec2 off_c = descend_s2(uv_b, prev_s, cost_c);
//#if !PRODUCTION
    imageStore(FLOW_S_BA_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
//#else
    float cost_g;
    vec2 off_g = descend_s2(uv_b, -GLOBAL_SHIFT_tex(vec2(0.5)).xy * LUMA_A_S_pt, cost_g);
    imageStore(FLOW_S_BA_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_g / LUMA_A_S_pt));
//#endif
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_BA_CACHE, coord, result);
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return imageLoad(FLOW_S_AB_CACHE, coord);
    coarse_ba();

    vec2 uv_a = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_AB_CACHE, coord).xy * LUMA_A_S_pt;

    if (local_contrast_5x5_s(uv_a) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_AB_CACHE, coord, result);
        imageStore(FLOW_S_AB_CACHE2, coord, result);
        return result;
    }

    // Descents as in coarse_ba(), with the global shift (g) not negated.
    float cost_a, cost_b, cost_c;
    vec2 off_a = descend_s(uv_a, vec2(0.0), cost_a);
    vec2 start_b = vec2(0.0);
    float best_ring = 1.0e30;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            if (length((o - off_a) / LUMA_A_S_pt) < 0.75)
                continue;
            float c = sad5x5_s(uv_a, uv_a + o) + REG_LAMBDA * length(o / LUMA_A_S_pt);
            if (c < best_ring) {
                best_ring = c;
                start_b = o;
            }
        }
    }
    vec2 off_b = descend_s(uv_a, start_b, cost_b);
    vec2 off_c = descend_s(uv_a, prev_s, cost_c);
//#if !PRODUCTION
    imageStore(FLOW_S_AB_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
//#else
    float cost_g;
    vec2 off_g = descend_s(uv_a, GLOBAL_SHIFT_tex(vec2(0.5)).xy * LUMA_A_S_pt, cost_g);
    imageStore(FLOW_S_AB_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_g / LUMA_A_S_pt));
//#endif
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_AB_CACHE, coord, result);
    return result;
//#if !PRODUCTION
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!SAVE LUMA_A_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [bi] downsample frame A to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//!SAVE LUMA_B_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [bi] downsample frame B to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
//#endif
}

//#if BRANCH_MEMORY
//!TEXTURE BM_AB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//#endif
//!TEXTURE FLOW_E_AB_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE
//#if SEED_SYM

//!TEXTURE FLOW_E_AB_PREV
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE
//#endif

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_AB
//!BIND FLOW_S_AB_CACHE2
//!BIND LUMA_A_S
//!BIND FLOW_E_BA_CACHE
//!BIND LUMA_B_S
//#if SEED_SYM
//!BIND FLOW_E_AB_PREV
//#endif
//#if PRODUCTION
//!BIND GLOBAL_SHIFT
//!BIND ALIAS_E_AB_ST
//!BIND ALIAS_E_M_ST
//#if BRANCH_MEMORY
//!BIND BM_AB_ST
//#endif
//#endif
//!SAVE FLOW_E_AB_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [bi] refine flow A->B (1/8 res)

// Snaps to the centre of the coarse texel this position falls in, so a coarse vector is read as a seed unblended.
// A bilinear read would blend neighbouring coarse vectors at most positions (this level is 2x finer): at a motion
// boundary, where one coarse texel holds the object's motion and its neighbour ~zero, that smears a gradient of
// in-between seeds about one coarse texel (16 px here) each way into static content, however correct the coarse
// values are. Used at every coarse-to-fine handoff (S->E, E->Q, Q->H).
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// This level's matching-window radius: 3x3, a 24 px footprint at 1/8 res, kept narrow for the same reason as the
// coarse level's (a window straddling a motion boundary spreads that motion into static content).
const int COARSE_WINDOW_RADIUS = 1;

//#if PRODUCTION
const float ENERGY_W_E = 1;   // the texture-energy term's weight (COARSE_ENERGY)
//#endif
float sad5x5_e(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
//#if !PRODUCTION
            s += abs(LUMA_A_E_tex(uv_a + o).r - LUMA_B_E_tex(uv_b + o).r);
//#else
            vec2 la = LUMA_A_E_tex(uv_a + o).rg, lb = LUMA_B_E_tex(uv_b + o).rg;
            s += abs(la.r - lb.r) + ENERGY_W_E * abs(la.g - lb.g);
//#endif
        }
    }
    return s;
}

// Local contrast (max - min luma) of the reference block over a 5x5 window at this level. There is no low-signal
// early exit at 1/8; only the 1/16 level gates on MIN_CONTRAST. Here it is BRANCH_MEMORY's texture test.
float local_contrast_5x5_e(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_A_E_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

// How far this level's search may move from each seed, in 1/8 texels, and its cost per texel moved. A radius of 2
// lets the refine levels correct the coarse decision rather than only nudge it by a texel; coarse-to-fine stays
// the search order because the coarse level is what finds large motion cheaply.
const int REFINE_SEARCH_RADIUS = 2;
const float REFINE_REG_LAMBDA = 0.05;
// MOIRE EVIDENCE for the coarse level at this texel. The 1/16 level is point-sampled, so texture above its
// Nyquist survives there as a Moire at full contrast; the same footprint box-averaged from this level (2x2) keeps
// only what the coarse grid can represent. Point contrast far above box contrast means the coarse seeds here were
// matched on a Moire. 0 to 1: flat edges score near zero, textured diagonals high.
float moire_s(vec2 uv) {
    float plo = 1.0, phi = 0.0, blo = 1.0, bhi = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_A_S_pt;
            float p = LUMA_A_S_tex(c).r;
            float b = 0.25 * (LUMA_A_E_tex(c + vec2(-0.25, -0.25) * LUMA_A_S_pt).r + LUMA_A_E_tex(c + vec2(0.25, -0.25) * LUMA_A_S_pt).r
                            + LUMA_A_E_tex(c + vec2(-0.25, 0.25) * LUMA_A_S_pt).r + LUMA_A_E_tex(c + vec2(0.25, 0.25) * LUMA_A_S_pt).r);
            plo = min(plo, p); phi = max(phi, p); blo = min(blo, b); bhi = max(bhi, b);
        }
    }
    float cp = phi - plo, cb = bhi - blo;
    return cp > 0.02 ? clamp(1.0 - cb / cp, 0.0, 1.0) : 0.0;
}
// APERTURE TEST for a candidate offset: the 3x3 structure tensor of the reference block at this level.
// An edge-like block (smaller eigenvalue far below the larger) constrains motion only across the edge;
// a candidate whose offset lies mostly along the edge was matched on nothing. Returns true when the
// offset is trustworthy: the block is two-dimensional, or the offset is mostly across the edge.
const float EDGE_RATIO = 0.1;
bool aperture_ok(vec2 uv, vec2 off) {
    float jxx = 0.0, jyy = 0.0, jxy = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_A_E_pt;
            float gx = LUMA_A_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_A_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_A_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_A_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
            jxx += gx * gx; jyy += gy * gy; jxy += gx * gy;
        }
    }
    float tr = jxx + jyy, det = jxx * jyy - jxy * jxy;
    float disc = sqrt(max(0.25 * tr * tr - det, 0.0));
    float lmax = 0.5 * tr + disc, lmin = 0.5 * tr - disc;
    if (lmax <= 1.0e-8) return false;                       // flat: nothing to match on
    if (lmin > EDGE_RATIO * lmax) return true;               // two-dimensional structure
    // the across-edge direction is the eigenvector of lmax (the gradient direction); measure the offset's share of it
    vec2 e_across = normalize(abs(jxy) > 1.0e-8 ? vec2(lmax - jyy, jxy) : (jxx >= jyy ? vec2(1.0, 0.0) : vec2(0.0, 1.0)));
    float len = length(off);
    if (len <= 1.0e-8) return true;
    float across = abs(dot(off / len, e_across));
    return across > 0.5;                                     // mostly across the edge: constrained
}
// Exhaustive search within +-REFINE_SEARCH_RADIUS texels of `seed` (uv units), cost = SAD + REFINE_REG_LAMBDA per
// texel moved from the seed; TIE_MARGIN as in descend_s(). Returns the best offset; sad_out is its plain SAD.
vec2 refine_e(vec2 uv, vec2 seed, out float sad_out) {
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = seed;
    float best_cost = sad5x5_e(uv, uv + seed);
    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = seed + vec2(float(x), float(y)) * LUMA_A_E_pt;
            float cost = sad5x5_e(uv, uv + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }
    sad_out = sad5x5_e(uv, uv + best_off);
    return best_off;
}
// Seed scoring, per 1/8 texel: a refined seed scores SAD + SEED_MAG_LAMBDA * |vector| (in PRODUCTION measured from
// the frame's shift) + SEED_TEMP_LAMBDA * |vector - previous pair's vector| where that vector is trusted.
const float SEED_MAG_LAMBDA = 0.3;
const float SEED_TEMP_LAMBDA = 0.5;
const float SEED_RT_MAX = 1.0;   // E-texels; the previous flow must round-trip within this to be trusted
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_AB_CACHE, coord);

    vec2 uv_a = LUMA_A_E_pos;
    vec4 seeds = FLOW_S_AB_tex(snap_texel(uv_a, FLOW_S_AB_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
//#if PRODUCTION
    // The frame's shift (uv units); the small-motion prior is measured from it, not from zero.
    vec2 g_e = GLOBAL_SHIFT_tex(vec2(0.5)).xy * 2.0 * LUMA_A_E_pt;
    // ALIAS_PRIOR: where this cell's two basins tie (margin under 0.05), the frame's shift may break the tie only if
    // it IS one of them (within a texel); a shift that is neither (e.g. a background's Moire) would decide every tie
    // its own way, so the prior is measured from zero instead.
    {
        ivec2 ac = ivec2(uv_a * LUMA_A_E_size);
        vec4 bas = imageLoad(ALIAS_E_AB_ST, ac);
        float am = imageLoad(ALIAS_E_M_ST, ac).x;
        vec2 gt = g_e / LUMA_A_E_pt;
        vec2 e1 = abs(gt - bas.xy), e2 = abs(gt - bas.zw);
        if (am < 0.05 && min(max(e1.x, e1.y), max(e2.x, e2.y)) > 1.0) g_e = vec2(0.0);
    }
//#endif
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed. The temporal seed (c) and prior (tl) count only where the previous pair's vector here
    // round-trips through the previous B->A field to within SEED_RT_MAX.
    vec2 prev_e = imageLoad(FLOW_E_AB_CACHE, coord).xy * LUMA_A_E_pt;
//#if SEED_SYM
    // SEED_SYM: keep the previous pair's A->B vector before this pass overwrites it, so the B->A pass checks its
    // temporal seed against the previous pair's round trip, as this pass does (it reads the previous B->A field).
    imageStore(FLOW_E_AB_PREV, coord, imageLoad(FLOW_E_AB_CACHE, coord));
//#endif
    ivec2 rcoord = clamp(ivec2((uv_a + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_BA_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_a, FLOW_S_AB_size) * FLOW_S_AB_size);
    vec2 base_off3 = imageLoad(FLOW_S_AB_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
//#if PRODUCTION
    vec2 base_off4 = imageLoad(FLOW_S_AB_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
//#endif
    float sad_a, sad_b, sad_c;
    vec2 ref_a = refine_e(uv_a, base_off, sad_a);
    vec2 ref_b = refine_e(uv_a, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_a, base_off3, sad_c);
    // ZERO SEED. The 1/16 level is point-sampled: on texture above its Nyquist it matches a Moire that is right only
    // at integer coarse-texel shifts. This level resolves that texture and reaches +-REFINE_SEARCH_RADIUS of its
    // texels from any seed, so a seed at zero finds the true match wherever the coarse seeds are Moire and the
    // motion is within reach. Guards:
    //  - where the Moire evidence exceeds MOIRE_MIN it competes like the other seeds, prior included;
    //  - elsewhere it replaces the pick only when its SAD is ZERO_SEED_MARGIN (10%) lower, because with the prior
    //    in play a converged zero seed on an edge would beat correct large motions;
    //  - a zero seed that ends on the edge of its search window did not converge and is ignored;
    //  - one that slid along an edge-like block's edge (aperture_ok) was matched on nothing and is ignored.
    // It cannot recover a fractional shift of a perfectly periodic texture at this level, whose exact integer copy
    // inside the search window matches better than any integer neighbour of the truth (period locking).
    // ZERO_SEED = 1 (on): without it, periodic texture panning along its period is badly mis-tracked.
    const int ZERO_SEED = 1;
    const float ZERO_SEED_MARGIN = 0.1;
    const float MOIRE_MIN = 0.25;
    float sad_d = 1.0e30, moire = 0.0;
    vec2 ref_d = vec2(0.0);
    bool d_ok = false;
    if (ZERO_SEED != 0) {
        ref_d = refine_e(uv_a, vec2(0.0), sad_d);
        vec2 ref_d_t = abs(ref_d / LUMA_A_E_pt);
        d_ok = max(ref_d_t.x, ref_d_t.y) < float(REFINE_SEARCH_RADIUS) - 0.5;
        moire = moire_s(uv_a);
        d_ok = d_ok && aperture_ok(uv_a, ref_d);
    }
//#if !PRODUCTION
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
//#else
    float score_a = sad_a + SEED_MAG_LAMBDA * length((ref_a - g_e) / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length((ref_b - g_e) / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length((ref_c - g_e) / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    float sad_g;
    vec2 ref_g = refine_e(uv_a, base_off4, sad_g);
    float score_g = sad_g + SEED_MAG_LAMBDA * length((ref_g - g_e) / LUMA_A_E_pt) + tl * length((ref_g - prev_e) / LUMA_A_E_pt);
//#endif
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
//#if !PRODUCTION
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
//#else
    if (score_g < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_g; best_score = score_g; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_g;
//#endif
    if (d_ok) {
        if (moire > MOIRE_MIN) {
//#if !PRODUCTION
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
//#else
            float score_d = sad_d + SEED_MAG_LAMBDA * length((ref_d - g_e) / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
//#endif
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
//#if BRANCH_MEMORY
    // BRANCH_MEMORY: the previous pair's final A->B field (BM_AB_ST: .xy in 1/8 texels, .z valid), read at the
    // point this cell came from and refined here, takes the cell only on a tie with the pick (SAD within 25% + 0.01),
    // on a different branch (over 1.5 texels away), on texture (local contrast over 0.02).
    {
        vec4 bm0 = imageLoad(BM_AB_ST, coord);
        if (bm0.z > 0.5) {
            ivec2 bmc = clamp(coord - 1 * ivec2(floor(bm0.xy + 0.5)), ivec2(0), ivec2(LUMA_A_E_size) - 1);
            vec4 bm1 = imageLoad(BM_AB_ST, bmc);
            vec2 bm = (bm1.z > 0.5 ? bm1.xy : bm0.xy) * LUMA_A_E_pt;
            {   // local majority: of 3 x 3 memory samples 2 cells apart, the one with most within 1.5 texels, if 5+
                vec2 mv[9]; float mz[9];
                for (int j = 0; j < 9; j++) {
                    vec4 q = imageLoad(BM_AB_ST, clamp(bmc + 2 * ivec2(j % 3 - 1, j / 3 - 1), ivec2(0), ivec2(LUMA_A_E_size) - 1));
                    mv[j] = q.xy; mz[j] = q.z;
                }
                int jb = -1, nb = 0;
                for (int j = 0; j < 9; j++) {
                    if (mz[j] < 0.5) continue;
                    int n = 0;
                    for (int i = 0; i < 9; i++) if (mz[i] > 0.5 && length(mv[i] - mv[j]) <= 1.5) n++;
                    if (n > nb) { nb = n; jb = j; }
                }
                if (nb >= 5) bm = mv[jb] * LUMA_A_E_pt;
            }
            float sad_m;
            vec2 ref_m = refine_e(uv_a, bm, sad_m);
            float sad_p = sad5x5_e(uv_a, uv_a + best_off);
            if (length((ref_m - best_off) / LUMA_A_E_pt) > 1.5 && sad_m <= sad_p * (1.0 + 0.25) + 0.01
                && local_contrast_5x5_e(uv_a) > 0.02)
                best_off = ref_m;
        }
    }
//#endif
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_AB_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_E_BA_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BA_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_BA_CACHE
//!BIND FLOW_S_BA_CACHE2
//!BIND LUMA_B_S
//!BIND FLOW_E_AB_CACHE
//!BIND LUMA_A_S
//#if SEED_SYM
//!BIND FLOW_E_AB_PREV
//#endif
//#if PRODUCTION
//!BIND GLOBAL_SHIFT
//!BIND ALIAS_E_BA_ST
//!BIND ALIAS_E_M_ST
//#if BRANCH_MEMORY
//!BIND BM_AB_ST
//#endif
//#endif
//!SAVE FLOW_E_BA_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [bi] refine flow B->A (1/8 res)

// The B->A twin of the A->B pass above: frame B's block is the reference, the seeds come from FLOW_S_BA_CACHE and
// FLOW_S_BA_CACHE2, and the frame shift enters negated.

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// See COARSE_WINDOW_RADIUS in the A->B pass above.
const int COARSE_WINDOW_RADIUS = 1;

//#if PRODUCTION
const float ENERGY_W_E = 1;   // the texture-energy term's weight (COARSE_ENERGY)
//#endif
float sad5x5_e2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
//#if !PRODUCTION
            s += abs(LUMA_B_E_tex(uv_b + o).r - LUMA_A_E_tex(uv_a + o).r);
//#else
            vec2 lb2 = LUMA_B_E_tex(uv_b + o).rg, la2 = LUMA_A_E_tex(uv_a + o).rg;
            s += abs(lb2.r - la2.r) + ENERGY_W_E * abs(lb2.g - la2.g);
//#endif
        }
    }
    return s;
}

// See local_contrast_5x5_e() in the A->B pass above.
float local_contrast_5x5_e2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_B_E_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

// See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
const int REFINE_SEARCH_RADIUS = 2;
const float REFINE_REG_LAMBDA = 0.05;
// MOIRE EVIDENCE: see moire_s() in the A->B pass above; here from frame B's pyramid.
float moire_s(vec2 uv) {
    float plo = 1.0, phi = 0.0, blo = 1.0, bhi = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_B_S_pt;
            float p = LUMA_B_S_tex(c).r;
            float b = 0.25 * (LUMA_B_E_tex(c + vec2(-0.25, -0.25) * LUMA_B_S_pt).r + LUMA_B_E_tex(c + vec2(0.25, -0.25) * LUMA_B_S_pt).r
                            + LUMA_B_E_tex(c + vec2(-0.25, 0.25) * LUMA_B_S_pt).r + LUMA_B_E_tex(c + vec2(0.25, 0.25) * LUMA_B_S_pt).r);
            plo = min(plo, p); phi = max(phi, p); blo = min(blo, b); bhi = max(bhi, b);
        }
    }
    float cp = phi - plo, cb = bhi - blo;
    return cp > 0.02 ? clamp(1.0 - cb / cp, 0.0, 1.0) : 0.0;
}
// APERTURE TEST: see aperture_ok() in the A->B pass above; here on frame B's block.
const float EDGE_RATIO = 0.1;
bool aperture_ok(vec2 uv, vec2 off) {
    float jxx = 0.0, jyy = 0.0, jxy = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_A_E_pt;
            float gx = LUMA_B_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_B_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_B_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_B_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
            jxx += gx * gx; jyy += gy * gy; jxy += gx * gy;
        }
    }
    float tr = jxx + jyy, det = jxx * jyy - jxy * jxy;
    float disc = sqrt(max(0.25 * tr * tr - det, 0.0));
    float lmax = 0.5 * tr + disc, lmin = 0.5 * tr - disc;
    if (lmax <= 1.0e-8) return false;                       // flat: nothing to match on
    if (lmin > EDGE_RATIO * lmax) return true;               // two-dimensional structure
    // the across-edge direction is the eigenvector of lmax (the gradient direction); measure the offset's share of it
    vec2 e_across = normalize(abs(jxy) > 1.0e-8 ? vec2(lmax - jyy, jxy) : (jxx >= jyy ? vec2(1.0, 0.0) : vec2(0.0, 1.0)));
    float len = length(off);
    if (len <= 1.0e-8) return true;
    float across = abs(dot(off / len, e_across));
    return across > 0.5;                                     // mostly across the edge: constrained
}
vec2 refine_e(vec2 uv, vec2 seed, out float sad_out) {
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = seed;
    float best_cost = sad5x5_e2(uv, uv + seed);
    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = seed + vec2(float(x), float(y)) * LUMA_A_E_pt;
            float cost = sad5x5_e2(uv, uv + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }
    sad_out = sad5x5_e2(uv, uv + best_off);
    return best_off;
}
const float SEED_MAG_LAMBDA = 0.3;
const float SEED_TEMP_LAMBDA = 0.5;
const float SEED_RT_MAX = 1.0;   // E-texels; the previous flow must round-trip within this to be trusted
vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_E_pos * LUMA_B_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_BA_CACHE, coord);

    vec2 uv_b = LUMA_B_E_pos;
    vec4 seeds = imageLoad(FLOW_S_BA_CACHE, ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
//#if PRODUCTION
    vec2 g_e = GLOBAL_SHIFT_tex(vec2(0.5)).xy * 2.0 * LUMA_A_E_pt;
    // ALIAS_PRIOR as in the A->B pass, against this cell's B->A basins and the negated frame shift.
    {
        ivec2 ac = ivec2(uv_b * LUMA_A_E_size);
        vec4 bas = imageLoad(ALIAS_E_BA_ST, ac);
        float am = imageLoad(ALIAS_E_M_ST, ac).y;
        vec2 gt = -g_e / LUMA_A_E_pt;
        vec2 e1 = abs(gt - bas.xy), e2 = abs(gt - bas.zw);
        if (am < 0.05 && min(max(e1.x, e1.y), max(e2.x, e2.y)) > 1.0) g_e = vec2(0.0);
    }
//#endif
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed; the temporal seed and prior only where the previous flow round-trips (as in A->B).
    vec2 prev_e = imageLoad(FLOW_E_BA_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_b + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
//#if SEED_SYM
    vec2 prev_rev = imageLoad(FLOW_E_AB_PREV, rcoord).xy * LUMA_A_E_pt;
//#else
    vec2 prev_rev = imageLoad(FLOW_E_AB_CACHE, rcoord).xy * LUMA_A_E_pt;
//#endif
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size);
    vec2 base_off3 = imageLoad(FLOW_S_BA_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
//#if PRODUCTION
    vec2 base_off4 = imageLoad(FLOW_S_BA_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
//#endif
    float sad_a, sad_b, sad_c;
    vec2 ref_a = refine_e(uv_b, base_off, sad_a);
    vec2 ref_b = refine_e(uv_b, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_b, base_off3, sad_c);
    // ZERO SEED: see the A->B pass above.
    const int ZERO_SEED = 1;
    const float ZERO_SEED_MARGIN = 0.1;
    const float MOIRE_MIN = 0.25;
    float sad_d = 1.0e30, moire = 0.0;
    vec2 ref_d = vec2(0.0);
    bool d_ok = false;
    if (ZERO_SEED != 0) {
        ref_d = refine_e(uv_b, vec2(0.0), sad_d);
        vec2 ref_d_t = abs(ref_d / LUMA_A_E_pt);
        d_ok = max(ref_d_t.x, ref_d_t.y) < float(REFINE_SEARCH_RADIUS) - 0.5;
        moire = moire_s(uv_b);
        d_ok = d_ok && aperture_ok(uv_b, ref_d);
    }
//#if !PRODUCTION
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
//#else
    float score_a = sad_a + SEED_MAG_LAMBDA * length((ref_a + g_e) / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length((ref_b + g_e) / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length((ref_c + g_e) / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    float sad_g;
    vec2 ref_g = refine_e(uv_b, base_off4, sad_g);
    float score_g = sad_g + SEED_MAG_LAMBDA * length((ref_g + g_e) / LUMA_A_E_pt) + tl * length((ref_g - prev_e) / LUMA_A_E_pt);
//#endif
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
//#if !PRODUCTION
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
//#else
    if (score_g < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_g; best_score = score_g; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_g;
//#endif
    if (d_ok) {
        if (moire > MOIRE_MIN) {
//#if !PRODUCTION
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
//#else
            float score_d = sad_d + SEED_MAG_LAMBDA * length((ref_d + g_e) / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
//#endif
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
//#if BRANCH_MEMORY
        }
    }
    // BRANCH_MEMORY as in the A->B pass, from the same A->B memory: this cell in B is traced back by twice the stored
    // vector, and the vector is negated.
    {
        vec4 bm0 = imageLoad(BM_AB_ST, coord);
        if (bm0.z > 0.5) {
            ivec2 bmc = clamp(coord - 2 * ivec2(floor(bm0.xy + 0.5)), ivec2(0), ivec2(LUMA_A_E_size) - 1);
            vec4 bm1 = imageLoad(BM_AB_ST, bmc);
            vec2 bm = -(bm1.z > 0.5 ? bm1.xy : bm0.xy) * LUMA_A_E_pt;
            {   // local majority: of 3 x 3 memory samples 2 cells apart, the one with most within 1.5 texels, if 5+
                vec2 mv[9]; float mz[9];
                for (int j = 0; j < 9; j++) {
                    vec4 q = imageLoad(BM_AB_ST, clamp(bmc + 2 * ivec2(j % 3 - 1, j / 3 - 1), ivec2(0), ivec2(LUMA_A_E_size) - 1));
                    mv[j] = q.xy; mz[j] = q.z;
                }
                int jb = -1, nb = 0;
                for (int j = 0; j < 9; j++) {
                    if (mz[j] < 0.5) continue;
                    int n = 0;
                    for (int i = 0; i < 9; i++) if (mz[i] > 0.5 && length(mv[i] - mv[j]) <= 1.5) n++;
                    if (n > nb) { nb = n; jb = j; }
                }
                if (nb >= 5) bm = -mv[jb] * LUMA_A_E_pt;
            }
            float sad_m;
            vec2 ref_m = refine_e(uv_b, bm, sad_m);
            float sad_p = sad5x5_e2(uv_b, uv_b + best_off);
            if (length((ref_m - best_off) / LUMA_A_E_pt) > 1.5 && sad_m <= sad_p * (1.0 + 0.25) + 0.01
                && local_contrast_5x5_e2(uv_b) > 0.02)
                best_off = ref_m;
//#endif
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_BA_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_E_BA_PROP_ST1
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_RAW
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_BA_RAW
//!BIND FLOW_E_BA_PROP_ST1
//!SAVE FLOW_E_AB_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation AB (pass 1 of 3) [fused with its B->A twin: one dispatch]

// Each texel's vector becomes a weighted mean of itself and its 5x5 neighbours. A neighbour weighs its confidence
// (local luma contrast, saturating at PROP_CONF_FULL) over 1 + 0.5 * its L1 distance; the texel's own vector weighs
// PROP_SELF_WEIGHT times its confidence squared. Vectors from textured texels thus spread into flat ones, while a
// confident texel mostly keeps its own. The B->A result goes to FLOW_E_BA_PROP_ST1.
const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_A_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#if PROP_SYM
// PROP_SYM: the B->A field lives on frame B's texels, so its confidence is frame B's contrast.
float prop_conf_b(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#endif

void hook_ba() {
    vec2 uv = FLOW_E_BA_RAW_pos;
    vec2 own = FLOW_E_BA_RAW_tex(uv).xy;
//#if PROP_SYM
    float c_own = prop_conf_b(uv);
//#else
    float c_own = prop_conf(uv);
//#endif
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BA_RAW_pt;
//#if PROP_SYM
            float w = prop_conf_b(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#else
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#endif
            acc += w * FLOW_E_BA_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_BA_PROP_ST1, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_BA_PROP_ST1, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_AB_RAW_pos;
    vec2 own = FLOW_E_AB_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_AB_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}

//!TEXTURE FLOW_E_BA_PROP_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_BA_PROP_ST1
//!BIND FLOW_E_BA_PROP_ST2
//!SAVE FLOW_E_AB_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation AB (pass 2 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_A_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#if PROP_SYM
// PROP_SYM: the B->A field lives on frame B's texels, so its confidence is frame B's contrast.
float prop_conf_b(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#endif

void hook_ba() {
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = imageLoad(FLOW_E_BA_PROP_ST1, ivec2(floor((FLOW_E_AB_PROP_size) * (uv)))).xy;
//#if PROP_SYM
    float c_own = prop_conf_b(uv);
//#else
    float c_own = prop_conf(uv);
//#endif
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
//#if PROP_SYM
            float w = prop_conf_b(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#else
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#endif
//#if EDGE_CLAMP
            acc += w * imageLoad(FLOW_E_BA_PROP_ST1, clamp(ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o))), ivec2(0), ivec2(FLOW_E_AB_PROP_size) - 1)).xy;
//#else
            acc += w * imageLoad(FLOW_E_BA_PROP_ST1, ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o)))).xy;
//#endif
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_BA_PROP_ST2, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_BA_PROP_ST2, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = FLOW_E_AB_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_AB_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}

//!TEXTURE FLOW_E_BA_PROP_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_BA_PROP_ST2
//!BIND FLOW_E_BA_PROP_ST3
//!SAVE FLOW_E_AB_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation AB (pass 3 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_A_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#if PROP_SYM
// PROP_SYM: the B->A field lives on frame B's texels, so its confidence is frame B's contrast.
float prop_conf_b(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}
//#endif

void hook_ba() {
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = imageLoad(FLOW_E_BA_PROP_ST2, ivec2(floor((FLOW_E_AB_PROP_size) * (uv)))).xy;
//#if PROP_SYM
    float c_own = prop_conf_b(uv);
//#else
    float c_own = prop_conf(uv);
//#endif
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
//#if PROP_SYM
            float w = prop_conf_b(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#else
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
//#endif
//#if EDGE_CLAMP
            acc += w * imageLoad(FLOW_E_BA_PROP_ST2, clamp(ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o))), ivec2(0), ivec2(FLOW_E_AB_PROP_size) - 1)).xy;
//#else
            acc += w * imageLoad(FLOW_E_BA_PROP_ST2, ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o)))).xy;
//#endif
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_BA_PROP_ST3, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_BA_PROP_ST3, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = FLOW_E_AB_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_AB_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}

//!TEXTURE FLOW_E_BA_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_RAW
//!BIND FLOW_E_AB_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_BA_RAW
//!BIND FLOW_E_BA_PROP_ST3
//!BIND FLOW_E_BA_ST
//!SAVE FLOW_E_AB
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] three-way data check AB: propagated vs raw vs zero, ties to consensus on texture only [fused with its B->A twin: one dispatch]

// Scores three candidates on the 1/8-level luma over a 5x5 window: the propagated flow, the refine's own (raw) and
// zero. PROP_CHECK_MARGIN is relative to the better of raw and zero; a texel whose prop_conf() is under PROP_FLAT_CONF
// counts as flat.
const float PROP_CHECK_MARGIN = 0.1;
const float PROP_FLAT_CONF    = 0.25;
const float PROP_DISAGREE     = 1.5;   // 1/8-level texels
const float PROP_DISAGREE_REL = 0.5;   // times the raw flow's length; the larger of the two thresholds applies
const float PROP_CONF_FULL    = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_A_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

//#if PRODUCTION
const float ENERGY_W_E = 1;   // the texture-energy term's weight: the check scores as the 1/8-level search does
//#endif
float sad5(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
//#if !PRODUCTION
            s += abs(LUMA_A_E_tex(uv + o).r - LUMA_B_E_tex(uv + o + flow_uv).r);
//#else
            vec2 ca = LUMA_A_E_tex(uv + o).rg, cb = LUMA_B_E_tex(uv + o + flow_uv).rg;
            s += abs(ca.r - cb.r) + ENERGY_W_E * abs(ca.g - cb.g);
//#endif
        }
    return s;
}

float prop_conf_ba(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5_ba(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_B_E_pt;
//#if !PRODUCTION
            s += abs(LUMA_B_E_tex(uv + o).r - LUMA_A_E_tex(uv + o + flow_uv).r);
//#else
            vec2 cb2 = LUMA_B_E_tex(uv + o).rg, ca2 = LUMA_A_E_tex(uv + o + flow_uv).rg;
            s += abs(cb2.r - ca2.r) + ENERGY_W_E * abs(cb2.g - ca2.g);
//#endif
        }
    return s;
}

void hook_ba() {
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 raw = FLOW_E_BA_RAW_tex(uv).xy;
    vec2 prop = imageLoad(FLOW_E_BA_PROP_ST3, ivec2(floor((FLOW_E_AB_PROP_size) * (uv)))).xy;
    if (prop == raw)
        { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(raw, 0.0, 0.0)); return; }
    float s_prop = sad5_ba(uv, prop * LUMA_B_E_pt);
    float s_raw  = sad5_ba(uv, raw * LUMA_B_E_pt);
    float s_zero = sad5_ba(uv, vec2(0.0));
    float best = min(s_raw, s_zero);
    bool textured = prop_conf_ba(uv) >= PROP_FLAT_CONF;
    if (textured) {
        // A proven consensus wins outright. Where the neighbourhood disagrees with the raw flow and neither is
        // proven, the raw flow is an alias suspect and a blend (zero) beats trusting it. Otherwise the propagated
        // flow if within the margin of the best, else the better of raw and zero.
        if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
            { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        // The disagreement threshold scales with the flow, so that a fast translation whose consensus is diluted
        // by background votes near its edges is not mistaken for an alias (aliases sit texels apart at speeds of a
        // texel or two).
        if (length(prop - raw) > max(PROP_DISAGREE, PROP_DISAGREE_REL * length(raw)))
            { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
        if (s_prop <= best * (1.0 + PROP_CHECK_MARGIN) + 1e-4)
            { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), s_raw <= s_zero ? vec4(raw, 0.0, 0.0) : vec4(0.0)); return; }
    }
    // Flat: the propagated flow only if it strictly beats both, else zero.
    if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
        { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_BA_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 raw = FLOW_E_AB_RAW_tex(uv).xy;
    vec2 prop = FLOW_E_AB_PROP_tex(uv).xy;
    if (prop == raw)
        return vec4(raw, 0.0, 0.0);
    float s_prop = sad5(uv, prop * LUMA_A_E_pt);
    float s_raw  = sad5(uv, raw * LUMA_A_E_pt);
    float s_zero = sad5(uv, vec2(0.0));
    float best = min(s_raw, s_zero);
    bool textured = prop_conf(uv) >= PROP_FLAT_CONF;
    if (textured) {
        // A proven consensus wins outright. Where the neighbourhood disagrees with the raw flow and neither is
        // proven, the raw flow is an alias suspect and a blend (zero) beats trusting it. Otherwise the propagated
        // flow if within the margin of the best, else the better of raw and zero.
        if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
            return vec4(prop, 0.0, 0.0);
        // The disagreement threshold scales with the flow, so that a fast translation whose consensus is diluted
        // by background votes near its edges is not mistaken for an alias (aliases sit texels apart at speeds of a
        // texel or two).
        if (length(prop - raw) > max(PROP_DISAGREE, PROP_DISAGREE_REL * length(raw)))
            return vec4(0.0);
        if (s_prop <= best * (1.0 + PROP_CHECK_MARGIN) + 1e-4)
            return vec4(prop, 0.0, 0.0);
        return s_raw <= s_zero ? vec4(raw, 0.0, 0.0) : vec4(0.0);
    }
    // Flat: the propagated flow only if it strictly beats both, else zero.
    if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
        return vec4(prop, 0.0, 0.0);
    return vec4(0.0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!SAVE LUMA_A_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [bi] downsample frame A to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//#if PRODUCTION
//!BIND GLOBAL_GAIN
//#endif
//!SAVE LUMA_B_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [bi] downsample frame B to 1/4 res (luma)
//#if PRODUCTION
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
//#endif
vec4 hook() {
//#if !PRODUCTION
    return vec4(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
//#else
    return vec4(gg_b(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114))), 0, 0, 0);
//#endif
}

//!TEXTURE FLOW_Q_AB_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//#if PRODUCTION
//!BIND LUMA_A_E
//#endif
//!BIND FLOW_E_AB
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [bi] refine flow A->B (1/4 res)

// The seed is read at the centre of its 1/8-level texel, as at the S->E handoff above: a FLOW_E_AB texel is 8
// full-res px, and a bilinear read would smear a motion boundary across ~8 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// Matching-window radius, as COARSE_WINDOW_RADIUS at the 1/16 and 1/8 levels: a 3x3 window (12 px at this level,
// against 20 px for 5x5) straddles fewer motion boundaries, so less motion bleeds into static neighbours.
// sad5x5_q() sums over this window despite its name.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_q(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            s += abs(LUMA_A_Q_tex(uv_a + o).r - LUMA_B_Q_tex(uv_b + o).r);
        }
    }
    return s;
}

// The luma range over a 5x5 window, as local_contrast_5x5_e() at 1/8. Only the 1/16 level gates its search on
// contrast (MIN_CONTRAST); here every texel is searched, and the range sets the "good match" level of the Moire
// check below.
float local_contrast_5x5_q(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_A_Q_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

//#if PRODUCTION

// Moire evidence for the 1/8 level at this texel, read as moire_s() reads it for the 1/16 level: the point contrast
// at 1/8 against the same footprint box-averaged from this level's texels (0 where the point contrast is under 0.02).
// Structure between this level's Nyquist and the 1/8 level's survives at 1/8 as a Moire whose motion is its own
// (bars nine pixels apart under eight-pixel sampling), and a flow read from it is not the frame's.
float moire_e_A(vec2 uv) {
    float plo = 1.0, phi = 0.0, blo = 1.0, bhi = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_A_E_pt;
            float p = LUMA_A_E_tex(c).r;
            float b = 0.25 * (LUMA_A_Q_tex(c + vec2(-0.25, -0.25) * LUMA_A_E_pt).r + LUMA_A_Q_tex(c + vec2(0.25, -0.25) * LUMA_A_E_pt).r
                            + LUMA_A_Q_tex(c + vec2(-0.25, 0.25) * LUMA_A_E_pt).r + LUMA_A_Q_tex(c + vec2(0.25, 0.25) * LUMA_A_E_pt).r);
            plo = min(plo, p); phi = max(phi, p); blo = min(blo, b); bhi = max(bhi, b);
        }
    }
    float cp = phi - plo, cb = bhi - blo;
    return cp > 0.02 ? clamp(1.0 - cb / cp, 0.0, 1.0) : 0.0;
}
const float MOIRE_E_MIN = 0.25;   // the Moire evidence above which the zero descent competes
//#endif
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_AB_CACHE, coord);

    vec2 uv_a = LUMA_A_Q_pos;
    vec2 base_off = FLOW_E_AB_tex(snap_texel(uv_a, FLOW_E_AB_size)).xy * 2.0 * LUMA_A_Q_pt;
//#if PRODUCTION
    bool moire_here = moire_e_A(uv_a) > MOIRE_E_MIN;
//#endif

    // As at the 1/8 level: search +-2 texels around the seed, charging REFINE_REG_LAMBDA per texel of departure.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_q(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_Q_pt;
            float cost = sad5x5_q(uv_a, uv_a + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }
//#if PRODUCTION
    if (moire_here) {
        // The 1/8 level's picture here was a Moire, so its flow may be the Moire's: a second descent from zero
        // competes with the seeded one. The zero descent wins only when both matches are good (0.30 of the local
        // luma range per window sample), a ridge above 1.5 x good lies between them (half way between two minima of
        // a periodic print the match is at its worst; a flat interior matches everywhere and has no ridge, and there
        // the seed stands) and it is the smaller motion by over half a texel: only the prior can tell which of two
        // good matches is the frame's.
        vec2 z_off = vec2(0.0);
        float z_cost = sad5x5_q(uv_a, uv_a);
        for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
            for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
                if (x == 0 && y == 0) continue;
                vec2 off = vec2(float(x), float(y)) * LUMA_A_Q_pt;
                float cost = sad5x5_q(uv_a, uv_a + off) + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
                if (cost < z_cost * (1.0 - TIE_MARGIN)) { z_cost = cost; z_off = off; }
            }
        }
        float good = 0.30 * 9.0 * max(local_contrast_5x5_q(uv_a), 0.02);
        float z_mag = length(z_off / LUMA_A_Q_pt), b_mag = length(best_off / LUMA_A_Q_pt);
        float ridge = sad5x5_q(uv_a, uv_a + 0.5 * (z_off + best_off));
        if (z_cost <= good && best_cost <= good && ridge > 1.5 * good && z_mag < b_mag - 0.5) {
            best_off = z_off; best_cost = z_cost;
        }
    }
//#endif
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_AB_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_Q_BA_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//#if PRODUCTION
//!BIND LUMA_B_E
//#endif
//!BIND FLOW_E_BA_ST
//!BIND FLOW_E_AB
//!SAVE FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [bi] refine flow B->A (1/4 res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// See COARSE_WINDOW_RADIUS in the A->B pass above.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_q2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            s += abs(LUMA_B_Q_tex(uv_b + o).r - LUMA_A_Q_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_q() in the A->B pass above.
float local_contrast_5x5_q2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_B_Q_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

//#if PRODUCTION

// See moire_e_A() in the A->B pass above; here on frame B.
float moire_e_B(vec2 uv) {
    float plo = 1.0, phi = 0.0, blo = 1.0, bhi = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 c = uv + vec2(float(i), float(j)) * LUMA_B_E_pt;
            float p = LUMA_B_E_tex(c).r;
            float b = 0.25 * (LUMA_B_Q_tex(c + vec2(-0.25, -0.25) * LUMA_B_E_pt).r + LUMA_B_Q_tex(c + vec2(0.25, -0.25) * LUMA_B_E_pt).r
                            + LUMA_B_Q_tex(c + vec2(-0.25, 0.25) * LUMA_B_E_pt).r + LUMA_B_Q_tex(c + vec2(0.25, 0.25) * LUMA_B_E_pt).r);
            plo = min(plo, p); phi = max(phi, p); blo = min(blo, b); bhi = max(bhi, b);
        }
    }
    float cp = phi - plo, cb = bhi - blo;
    return cp > 0.02 ? clamp(1.0 - cb / cp, 0.0, 1.0) : 0.0;
}
const float MOIRE_E_MIN = 0.25;   // the Moire evidence above which the zero descent competes
//#endif
vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_Q_pos * LUMA_B_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_BA_CACHE, coord);

    vec2 uv_b = LUMA_B_Q_pos;
    vec2 base_off = imageLoad(FLOW_E_BA_ST, ivec2(floor((FLOW_E_AB_size) * (snap_texel(uv_b, FLOW_E_AB_size))))).xy * 2.0 * LUMA_A_Q_pt;
//#if PRODUCTION
    bool moire_here = moire_e_B(uv_b) > MOIRE_E_MIN;
//#endif

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_q2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_Q_pt;
            float cost = sad5x5_q2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
//#if PRODUCTION
        }
    }
    if (moire_here) {
        // The 1/8 level's picture here was a Moire, so its flow may be the Moire's: a second descent from zero
        // competes with the seeded one. The zero descent wins only when both matches are good (0.30 of the local
        // luma range per window sample), a ridge above 1.5 x good lies between them (half way between two minima of
        // a periodic print the match is at its worst; a flat interior matches everywhere and has no ridge, and there
        // the seed stands) and it is the smaller motion by over half a texel: only the prior can tell which of two
        // good matches is the frame's.
        vec2 z_off = vec2(0.0);
        float z_cost = sad5x5_q2(uv_b, uv_b);
        for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
            for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
                if (x == 0 && y == 0) continue;
                vec2 off = vec2(float(x), float(y)) * LUMA_A_Q_pt;
                float cost = sad5x5_q2(uv_b, uv_b + off) + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
                if (cost < z_cost * (1.0 - TIE_MARGIN)) { z_cost = cost; z_off = off; }
            }
        }
        float good = 0.30 * 9.0 * max(local_contrast_5x5_q2(uv_b), 0.02);
        float z_mag = length(z_off / LUMA_A_Q_pt), b_mag = length(best_off / LUMA_A_Q_pt);
        float ridge = sad5x5_q2(uv_b, uv_b + 0.5 * (z_off + best_off));
        if (z_cost <= good && best_cost <= good && ridge > 1.5 * good && z_mag < b_mag - 0.5) {
            best_off = z_off; best_cost = z_cost;
//#endif
        }
    }
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_BA_CACHE, coord, result);
    return result;
}

//#if PRODUCTION
//!TEXTURE ALIAS_Q_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_Q_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_Q1_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_Q1_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND ALIAS_E_AB
//!BIND ALIAS_E_AB_ST
//!BIND ALIAS_E_BA_ST
//!BIND ALIAS_E_M_ST
//!BIND ALIAS_Q_AB_ST
//!BIND ALIAS_Q_BA_ST
//!BIND ALIAS_Q1_AB_ST
//!BIND ALIAS_Q1_BA_ST
//!SAVE ALIAS_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [alias] each quarter-level cell's two hypotheses, A->B and B->A: the two basins the 1/8 level found, refined here, and their data costs
// The cell's own basins, not the level's flow: b1 (the 1/8 curve's best) in ALIAS_Q1_*_ST.xy; b2 (its rival) in
// ALIAS_Q_*_ST.xy with the data costs in .zw, in units of the cost curve's rise: 0 for the better, the margin for
// the worse, both exactly 0 on a tie; .w = 1e6 where there is one basin; .z = -1 on a flat cell (it breaks the scans).
// ALIAS_Q1_*_ST.zw hold the aperture (aperture_w() below). Shifts are in this level's texels. The level's own flow
// is not a hypothesis: at a pattern's sides and ends, the very cells that hold the evidence, it is often junk, and
// the carry would either anchor on it or, ignoring those cells, lose their evidence.
const float ALIAS_LAMBDA = 0.001;   // cost per texel of |d.x| + |d.y|: of two equal matches the smaller shift wins
float qsad(vec2 uv, vec2 d, bool ba) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            vec2 w = uv + o + d * LUMA_A_Q_pt;
            s += ba ? abs(LUMA_B_Q_tex(uv + o).r - LUMA_A_Q_tex(w).r) : abs(LUMA_A_Q_tex(uv + o).r - LUMA_B_Q_tex(w).r);
        }
    return s + ALIAS_LAMBDA * (abs(d.x) + abs(d.y));
}
float qrange(vec2 uv, bool ba) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            float l = ba ? LUMA_B_Q_tex(uv + o).r : LUMA_A_Q_tex(uv + o).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return hi - lo;
}
float cheb(vec2 v) { return max(abs(v.x), abs(v.y)); }
// THE APERTURE: the cell's stripe direction -- the structure tensor's minor eigenvector -- times
// sqrt(smoothstep(0.5, 0.9, coherence)); zero on isotropic texture. The scans and the pick ignore the component of a
// step along it: inside horizontal stripes x is unmeasurable, and at a pattern's end the background in the window
// pulls the right alias's x to junk while the wrong alias (the background mapped onto x-free bars) keeps x = 0, so
// compared as whole vectors the right chain would pay the full step penalty at every junk step. The tensor is read
// over the 1/8 level's 5 x 5 window (40 px), not this level's (20 px): on a 2-D print of period 40 (sin x sin y) a
// 20-px window reads stripes near the zero lines and would discard a component those cells can measure, while a
// 40-px window spans that period and still sees a bar pattern as stripes.
vec2 aperture_w(vec2 uv, bool ba) {
    float l[49];
    for (int j = 0; j < 49; j++) {
        vec2 o = vec2(float(j % 7 - 3), float(j / 7 - 3)) * LUMA_A_E_pt;
        l[j] = ba ? LUMA_B_E_tex(uv + o).r : LUMA_A_E_tex(uv + o).r;
    }
    float jxx = 0.0, jyy = 0.0, jxy = 0.0;
    for (int y = 1; y <= 5; y++)
        for (int x = 1; x <= 5; x++) {
            float gx = 0.5 * (l[y * 7 + x + 1] - l[y * 7 + x - 1]);
            float gy = 0.5 * (l[(y + 1) * 7 + x] - l[(y - 1) * 7 + x]);
            jxx += gx * gx; jyy += gy * gy; jxy += gx * gy;
        }
    float tr = jxx + jyy;
    if (tr < 1.0e-8) return vec2(0.0);
    float coh = sqrt((jxx - jyy) * (jxx - jyy) + 4.0 * jxy * jxy) / tr;
    float th = 0.5 * atan(2.0 * jxy, jxx - jyy);
    return vec2(-sin(th), cos(th)) * sqrt(smoothstep(0.5, 0.9, coh)) * 1.0;
}
// The best whole-texel shift within +-2 of a 1/8-level basin doubled into this level's texels. The 25 shifts' 5 x 5
// windows read the cell's own frame at the same 25 places and the other frame on one 9 x 9 grid: each is read once.
vec2 refine(vec2 uv, vec2 s, bool ba, out float cbest) {
    float own[25], oth[81];
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            own[(y + 2) * 5 + x + 2] = ba ? LUMA_B_Q_tex(uv + o).r : LUMA_A_Q_tex(uv + o).r;
        }
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++) {
            vec2 w = uv + (s + vec2(float(x), float(y))) * LUMA_A_Q_pt;
            oth[(y + 4) * 9 + x + 4] = ba ? LUMA_A_Q_tex(w).r : LUMA_B_Q_tex(w).r;
        }
    vec2 best = s;
    cbest = 1.0e30;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float c = 0.0;
            for (int v = -2; v <= 2; v++)
                for (int u = -2; u <= 2; u++)
                    c += abs(own[(v + 2) * 5 + u + 2] - oth[(y + v + 4) * 9 + x + u + 4]);
            vec2 d = s + vec2(float(x), float(y));
            c += ALIAS_LAMBDA * (abs(d.x) + abs(d.y));
            if (c < cbest) { cbest = c; best = d; }
        }
    return best;
}
// Returns (b2, D1, D2), b1 out (the layout above). One basin when the 1/8 margin me is >= 1, the refined basins lie
// within 1.5 texels, or the ridge between them rises less than 0.25 S above the worse of the two; S, the curve's
// rise, is the mean cost 2 texels around the better basin less its own cost. Costs within 0.05 S are a tie.
vec4 hypotheses(vec2 uv, vec4 bas, float me, bool ba, out vec2 b1) {
    b1 = 2.0 * bas.xy;
    if (qrange(uv, ba) < 0.02) return vec4(b1, -1.0, 1000000.0);
    float c1, c2;
    b1 = refine(uv, 2.0 * bas.xy, ba, c1);
    if (me >= 1.00) return vec4(b1, 0.0, 1000000.0);
    vec2 b2 = refine(uv, 2.0 * bas.zw, ba, c2);
    if (cheb(b2 - b1) < 1.5) return vec4(b1, 0.0, 1000000.0);
    float rise = 0.0;
    for (int k = 0; k < 8; k++) {
        vec2 o = vec2(k == 0 || k == 4 || k == 5 ? 2.0 : k == 1 || k == 6 || k == 7 ? -2.0 : 0.0,
                      k == 2 || k == 4 || k == 6 ? 2.0 : k == 3 || k == 5 || k == 7 ? -2.0 : 0.0);
        rise += qsad(uv, (c1 <= c2 ? b1 : b2) + o, ba);
    }
    float cm = min(c1, c2);
    float S = max(rise / 8.0 - cm, 1.0e-4);
    float ridge = max(qsad(uv, mix(b1, b2, 0.5), ba), max(qsad(uv, mix(b1, b2, 0.25), ba), qsad(uv, mix(b1, b2, 0.75), ba)));
    if (ridge - max(c1, c2) < 0.25 * S) return vec4(c1 <= c2 ? b1 : b2, 0.0, 1000000.0);
    float d1 = (c1 - cm) / S, d2 = (c2 - cm) / S;
    if (abs(c1 - c2) / S < 0.05) { d1 = 0.0; d2 = 0.0; }
    return vec4(b2, d1, d2);
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(ALIAS_Q_AB_ST, coord);
    vec2 uv = LUMA_A_Q_pos;
    ivec2 ec = ivec2(uv * ALIAS_E_AB_size);
    vec2 me = imageLoad(ALIAS_E_M_ST, ec).xy;
    vec2 b1ab, b1ba;
    vec4 ab = hypotheses(uv, imageLoad(ALIAS_E_AB_ST, ec), me.x, false, b1ab);
    vec4 ba = hypotheses(uv, imageLoad(ALIAS_E_BA_ST, ec), me.y, true, b1ba);
    // one basin: b1 is the anchor (a "no ridge" pair keeps the better of the two, in .xy)
    if (ab.w >= 500000.0) b1ab = ab.xy;
    if (ba.w >= 500000.0) b1ba = ba.xy;
    imageStore(ALIAS_Q_AB_ST, coord, ab);
    imageStore(ALIAS_Q_BA_ST, coord, ba);
    imageStore(ALIAS_Q1_AB_ST, coord, vec4(b1ab, aperture_w(uv, false)));
    imageStore(ALIAS_Q1_BA_ST, coord, vec4(b1ba, aperture_w(uv, true)));
    return ab;
}

//!TEXTURE ALIAS_HF_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_HB_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_HF_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_HB_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND ALIAS_Q1_AB_ST
//!BIND ALIAS_Q1_BA_ST
//!BIND ALIAS_Q_AB_ST
//!BIND ALIAS_Q_BA_ST
//!BIND ALIAS_HF_AB_ST
//!BIND ALIAS_HB_AB_ST
//!BIND ALIAS_HF_BA_ST
//!BIND ALIAS_HB_BA_ST
//!BIND LUMA_A_Q
//!SAVE ALIAS_H_DONE
//!WIDTH 4
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [alias] semi-global min-sum over each cell's hypotheses, along the rows: four invocations per row (forward and back, A->B and B->A)
// L(p, v) = D(p, v) + min_u [L(p - r, u) + pen(v, u)] - min_u L(p - r, u), in .xy for h1 and h2; each scan writes its
// own storage once and reads only the hypotheses, so no invocation reads what it wrote. A flat cell (.z = -1 in the
// hypotheses) passes nothing on. The penalty ignores a step's component along the stripes of the more coherent of
// the two cells (the aperture, ALIAS_Q1_*_ST.zw); across them it is 0 under 0.75 texel, 0.1 under 1.75, else 1.
float pen(vec2 v, vec2 u, vec2 w) {
    vec2 m = v - u;
    m -= dot(m, w) * w;
    float d = max(abs(m.x), abs(m.y));
    return d < 0.75 ? 0.0 : d < 1.75 ? 0.1 : 1.0;
}
void scan(bool ba, int line, int n, bool back) {
    vec2 Lp = vec2(0.0), hp1 = vec2(0.0), hp2 = vec2(0.0), wp = vec2(0.0);
    bool ok = false;
    for (int s = 0; s < n; s++) {
        int i = back ? n - 1 - s : s;
        ivec2 c = ivec2(i, line);
        vec4 q1 = ba ? imageLoad(ALIAS_Q1_BA_ST, c) : imageLoad(ALIAS_Q1_AB_ST, c);
        vec2 h1 = q1.xy, wc = q1.zw, w = dot(wc, wc) >= dot(wp, wp) ? wc : wp;
        vec4 hy = ba ? imageLoad(ALIAS_Q_BA_ST, c) : imageLoad(ALIAS_Q_AB_ST, c);
        vec2 L;
        if (hy.z < 0.0) {
            L = vec2(0.0, 1000000.0);
            ok = false;
        } else {
            L = hy.zw;
            if (ok) {
                float mp = min(Lp.x, Lp.y);
                L.x += min(Lp.x + pen(h1, hp1, w), Lp.y + pen(h1, hp2, w)) - mp;
                L.y += min(Lp.x + pen(hy.xy, hp1, w), Lp.y + pen(hy.xy, hp2, w)) - mp;
            }
            ok = true;
        }
        L = min(L, vec2(1000000.0));
        vec4 outv = vec4(L, 0.0, 0.0);
        if (ba) { if (back) imageStore(ALIAS_HB_BA_ST, c, outv); else imageStore(ALIAS_HF_BA_ST, c, outv); }
        else    { if (back) imageStore(ALIAS_HB_AB_ST, c, outv); else imageStore(ALIAS_HF_AB_ST, c, outv); }
        Lp = L; hp1 = h1; hp2 = hy.xy; wp = wc;
    }
}
vec4 hook() {
    if (!pair_changed)
        return vec4(0.0);
    int line = int(gl_FragCoord.y);
    int which = int(gl_FragCoord.x);
    scan(which >= 2, line, int(LUMA_A_Q_size.x), (which & 1) == 1);
    return vec4(0.0);
}

//!TEXTURE ALIAS_VF_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_VB_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_VF_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE ALIAS_VB_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND ALIAS_Q1_AB_ST
//!BIND ALIAS_Q1_BA_ST
//!BIND ALIAS_Q_AB_ST
//!BIND ALIAS_Q_BA_ST
//!BIND ALIAS_VF_AB_ST
//!BIND ALIAS_VB_AB_ST
//!BIND ALIAS_VF_BA_ST
//!BIND ALIAS_VB_BA_ST
//!BIND LUMA_A_Q
//!SAVE ALIAS_V_DONE
//!WIDTH HOOKED.w 4 /
//!HEIGHT 4
//!COMPONENTS 1
//!DESC [alias] semi-global min-sum over each cell's hypotheses, along the columns: four invocations per column (forward and back, A->B and B->A)
// As the row pass above, along the columns.
float pen(vec2 v, vec2 u, vec2 w) {
    vec2 m = v - u;
    m -= dot(m, w) * w;
    float d = max(abs(m.x), abs(m.y));
    return d < 0.75 ? 0.0 : d < 1.75 ? 0.1 : 1.0;
}
void scan(bool ba, int line, int n, bool back) {
    vec2 Lp = vec2(0.0), hp1 = vec2(0.0), hp2 = vec2(0.0), wp = vec2(0.0);
    bool ok = false;
    for (int s = 0; s < n; s++) {
        int i = back ? n - 1 - s : s;
        ivec2 c = ivec2(line, i);
        vec4 q1 = ba ? imageLoad(ALIAS_Q1_BA_ST, c) : imageLoad(ALIAS_Q1_AB_ST, c);
        vec2 h1 = q1.xy, wc = q1.zw, w = dot(wc, wc) >= dot(wp, wp) ? wc : wp;
        vec4 hy = ba ? imageLoad(ALIAS_Q_BA_ST, c) : imageLoad(ALIAS_Q_AB_ST, c);
        vec2 L;
        if (hy.z < 0.0) {
            L = vec2(0.0, 1000000.0);
            ok = false;
        } else {
            L = hy.zw;
            if (ok) {
                float mp = min(Lp.x, Lp.y);
                L.x += min(Lp.x + pen(h1, hp1, w), Lp.y + pen(h1, hp2, w)) - mp;
                L.y += min(Lp.x + pen(hy.xy, hp1, w), Lp.y + pen(hy.xy, hp2, w)) - mp;
            }
            ok = true;
        }
        L = min(L, vec2(1000000.0));
        vec4 outv = vec4(L, 0.0, 0.0);
        if (ba) { if (back) imageStore(ALIAS_VB_BA_ST, c, outv); else imageStore(ALIAS_VF_BA_ST, c, outv); }
        else    { if (back) imageStore(ALIAS_VB_AB_ST, c, outv); else imageStore(ALIAS_VF_AB_ST, c, outv); }
        Lp = L; hp1 = h1; hp2 = hy.xy; wp = wc;
    }
}
vec4 hook() {
    if (!pair_changed)
        return vec4(0.0);
    int line = int(gl_FragCoord.x);
    int which = int(gl_FragCoord.y);
    scan(which >= 2, line, int(LUMA_A_Q_size.y), (which & 1) == 1);
    return vec4(0.0);
}

//!TEXTURE ALIAS_OUT_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND ALIAS_Q_AB_ST
//!BIND ALIAS_Q1_AB_ST
//!BIND ALIAS_HF_AB_ST
//!BIND ALIAS_HB_AB_ST
//!BIND ALIAS_VF_AB_ST
//!BIND ALIAS_VB_AB_ST
//!BIND ALIAS_H_DONE
//!BIND ALIAS_V_DONE
//!BIND ALIAS_OUT_AB_ST
//!BIND LUMA_A_Q
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [alias] each quarter-level cell takes its cheaper hypothesis over the four scans (AB)
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(ALIAS_OUT_AB_ST, coord);
    vec2 h = FLOW_Q_AB_tex(LUMA_A_Q_pos).xy;
    vec4 hy = imageLoad(ALIAS_Q_AB_ST, coord);
    vec4 q1 = imageLoad(ALIAS_Q1_AB_ST, coord);
    vec2 b1 = q1.xy, w = q1.zw;
    vec4 result = vec4(h, 0.0, 0.0);
    if (hy.z >= 0.0 && hy.w < 500000.0) {
        vec2 tot = imageLoad(ALIAS_HF_AB_ST, coord).xy + imageLoad(ALIAS_HB_AB_ST, coord).xy
                 + imageLoad(ALIAS_VF_AB_ST, coord).xy + imageLoad(ALIAS_VB_AB_ST, coord).xy - 3.0 * hy.zw;
        // tot: the four scans' sums, the cell's data cost counted once. The carry only SWITCHES ALIASES: in a TIED
        // cell (both data costs exactly 0) whose own flow lies within 1.5 texels of one of its two basins, it may move
        // the flow to the other. A flow in neither basin, or an untied cell's flow, stays: near a pattern's ends both
        // of a cell's 1/8-level basins can be wrong while the level's flow is right. Membership and the switch are
        // measured across the cell's stripes only (the aperture w), and a switched flow keeps the level's own
        // component along them (w = 0 on isotropic texture).
        vec2 pick = tot.y < tot.x - 1.0e-4 ? hy.xy : b1;
        vec2 e1 = b1 - h, e2 = hy.xy - h, mv = pick - h;
        e1 -= dot(e1, w) * w; e2 -= dot(e2, w) * w; mv -= dot(mv, w) * w;
        float in1 = max(abs(e1.x), abs(e1.y)), in2 = max(abs(e2.x), abs(e2.y));
        bool tied = hy.z == 0.0 && hy.w == 0.0;
        if (tied && min(in1, in2) < 1.5 && max(abs(mv.x), abs(mv.y)) >= 1.5) result = vec4(pick + dot(h - pick, w) * w, 0.0, 0.0);
    }
    imageStore(ALIAS_OUT_AB_ST, coord, result);
    return result;
}

//!TEXTURE ALIAS_OUT_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!BIND ALIAS_Q_BA_ST
//!BIND ALIAS_Q1_BA_ST
//!BIND ALIAS_HF_BA_ST
//!BIND ALIAS_HB_BA_ST
//!BIND ALIAS_VF_BA_ST
//!BIND ALIAS_VB_BA_ST
//!BIND ALIAS_H_DONE
//!BIND ALIAS_V_DONE
//!BIND ALIAS_OUT_BA_ST
//!BIND LUMA_A_Q
//!SAVE FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [alias] each quarter-level cell takes its cheaper hypothesis over the four scans (BA)
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(ALIAS_OUT_BA_ST, coord);
    vec2 h = FLOW_Q_BA_tex(LUMA_A_Q_pos).xy;
    vec4 hy = imageLoad(ALIAS_Q_BA_ST, coord);
    vec4 q1 = imageLoad(ALIAS_Q1_BA_ST, coord);
    vec2 b1 = q1.xy, w = q1.zw;
    vec4 result = vec4(h, 0.0, 0.0);
    if (hy.z >= 0.0 && hy.w < 500000.0) {
        vec2 tot = imageLoad(ALIAS_HF_BA_ST, coord).xy + imageLoad(ALIAS_HB_BA_ST, coord).xy
                 + imageLoad(ALIAS_VF_BA_ST, coord).xy + imageLoad(ALIAS_VB_BA_ST, coord).xy - 3.0 * hy.zw;
        // tot: the four scans' sums, the cell's data cost counted once. The carry only SWITCHES ALIASES: in a TIED
        // cell (both data costs exactly 0) whose own flow lies within 1.5 texels of one of its two basins, it may move
        // the flow to the other. A flow in neither basin, or an untied cell's flow, stays: near a pattern's ends both
        // of a cell's 1/8-level basins can be wrong while the level's flow is right. Membership and the switch are
        // measured across the cell's stripes only (the aperture w), and a switched flow keeps the level's own
        // component along them (w = 0 on isotropic texture).
        vec2 pick = tot.y < tot.x - 1.0e-4 ? hy.xy : b1;
        vec2 e1 = b1 - h, e2 = hy.xy - h, mv = pick - h;
        e1 -= dot(e1, w) * w; e2 -= dot(e2, w) * w; mv -= dot(mv, w) * w;
        float in1 = max(abs(e1.x), abs(e1.y)), in2 = max(abs(e2.x), abs(e2.y));
        bool tied = hy.z == 0.0 && hy.w == 0.0;
        if (tied && min(in1, in2) < 1.5 && max(abs(mv.x), abs(mv.y)) >= 1.5) result = vec4(pick + dot(h - pick, w) * w, 0.0, 0.0);
    }
    imageStore(ALIAS_OUT_BA_ST, coord, result);
    return result;
}

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!SAVE ADOPT_ANCH_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [adopt] anchors (AB): a moving quarter texel with a still one within 16 px
// OUTLINE ADOPTION. Where the 1/8 level shows a print's signature (a rival basin within margin), a moving quarter
// texel may take the motion of the print's outline. Anchors are moving texels (over 0.5 px) with a still one within
// 16 px. Each 32-px cell counts its anchors' flow components in one-pixel bins (+-32 px); the counts are summed over
// +-8 cells (+-256 px), and with 8 anchors or more their per-component median is the cell's reference. A gated
// texel takes the reference, refined +-1 px, when that differs from its own flow by over 2 px and matches no worse.
vec4 hook() {
    if (!pair_changed) return vec4(0.0);                  // unused: the adopt pass reuses its cached result
    vec2 uv = FLOW_Q_AB_pos;
    float m = length(FLOW_Q_AB_tex(uv).xy * 4.0);
    if (m <= 0.50) return vec4(0.0);
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++) {
            vec2 p = uv + vec2(float(x), float(y)) * FLOW_Q_AB_pt;
            if (length(FLOW_Q_AB_tex(p).xy * 4.0) <= 0.50) return vec4(1.0);
        }
    return vec4(0.0);
}

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND ADOPT_ANCH_AB
//!SAVE ADOPT_HIST_AB
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] histograms (AB): each 32-px cell's anchors' flow components in one-pixel bins
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);                        // this pass's own texel (its output has no _pos)
    int cx = t.x / 65, b = t.x - cx * 65;
    float cntx = 0.0, cnty = 0.0;
    for (int y = 0; y < 8; y++)
        for (int x = 0; x < 8; x++) {
            vec2 p = (vec2(float(cx * 8 + x), float(t.y * 8 + y)) + 0.5) * FLOW_Q_AB_pt;
            if (p.x >= 1.0 || p.y >= 1.0 || ADOPT_ANCH_AB_tex(p).r < 0.5) continue;
            vec2 f = clamp(round(FLOW_Q_AB_tex(p).xy * 4.0), -32.0, 32.0) + 32.0;
            if (int(f.x) == b) cntx += 1.0;
            if (int(f.y) == b) cnty += 1.0;
        }
    return vec4(cntx, cnty, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_HIST_AB
//!SAVE ADOPT_HSUM_AB
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] the wide sum along the rows (AB): each bin over +-8 coarse cells (separable: the same sums)
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);
    ivec2 n = ivec2(ADOPT_HIST_AB_size) / ivec2(65, 1);
    int cx = t.x / 65, b = t.x - cx * 65;
    vec2 s = vec2(0.0);
    for (int i = max(cx - 8, 0); i <= min(cx + 8, n.x - 1); i++)
        s += ADOPT_HIST_AB_tex((vec2(float(i * 65 + b), float(t.y)) + 0.5) * ADOPT_HIST_AB_pt).xy;
    return vec4(s, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_HSUM_AB
//!SAVE ADOPT_VSUM_AB
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] the wide sum along the columns (AB)
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);
    ivec2 n = ivec2(ADOPT_HSUM_AB_size) / ivec2(65, 1);
    vec2 s = vec2(0.0);
    for (int j = max(t.y - 8, 0); j <= min(t.y + 8, n.y - 1); j++)
        s += ADOPT_HSUM_AB_tex((vec2(float(t.x), float(j)) + 0.5) * ADOPT_HSUM_AB_pt).xy;
    return vec4(s, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_VSUM_AB
//!SAVE ADOPT_REF_AB
//!WIDTH HOOKED.w 31 + 32 /
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 4
//!DESC [adopt] the reference (AB): the anchors' median within +-256 px of each 32-px cell
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 c = ivec2(gl_FragCoord.xy);                        // this pass's own coarse cell
    float hx[65], hy[65];
    float tot = 0.0;
    for (int b = 0; b < 65; b++) {                       // the window's sums, already summed by the two passes above
        vec2 h = ADOPT_VSUM_AB_tex((vec2(float(c.x * 65 + b), float(c.y)) + 0.5) * ADOPT_VSUM_AB_pt).xy;
        hx[b] = h.x; hy[b] = h.y;
    }
    for (int b = 0; b < 65; b++) tot += hx[b];
    if (tot < 8.0) return vec4(0.0, 0.0, tot, 0.0);
    float mx = 0.0, my = 0.0, sx = 0.0, sy = 0.0;
    bool dx = false, dy = false;
    for (int b = 0; b < 65; b++) {
        sx += hx[b]; sy += hy[b];
        if (!dx && sx >= 0.5 * tot) { mx = float(b) - 32.0; dx = true; }
        if (!dy && sy >= 0.5 * tot) { my = float(b) - 32.0; dy = true; }
    }
    return vec4(mx, my, tot, 1.0);
}

//!TEXTURE ADOPT_OUT_AB_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND ADOPT_REF_AB
//!BIND ALIAS_E_M_ST
//!BIND ADOPT_OUT_AB_ST
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [adopt] a locked print adopts its outline's motion (AB)
float adopt_sad(vec2 uv, vec2 d) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            s += abs(LUMA_A_Q_tex(uv + o).r - LUMA_B_Q_tex(uv + o + d * LUMA_A_Q_pt).r);
        }
    return s;
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(ADOPT_OUT_AB_ST, coord);
    vec2 uv = LUMA_A_Q_pos;
    vec2 h = FLOW_Q_AB_tex(uv).xy;                          // quarter texels
    vec4 result = vec4(h, 0.0, 0.0);
    // THE GATE: a rival basin within margin (under 0.30) at the 1/8 level, in this cell or a neighbour (the print's
    // signature), on a moving texel
    bool gate = false;
    ivec2 ec = coord / 2, en = ivec2(LUMA_A_Q_size) / 2;       // the 1/8 grid actually in use (the storage is 4K-sized)
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            ivec2 e = clamp(ec + ivec2(x, y), ivec2(0), en - 1);
            if (imageLoad(ALIAS_E_M_ST, e).x < 0.30) gate = true;
        }
    if (gate && length(h * 4.0) > 0.50) {
        vec4 ref = ADOPT_REF_AB_tex((vec2(coord / 8) + 0.5) * ADOPT_REF_AB_pt);   // this texel's 32-px cell, exactly
        if (ref.w > 0.5) {
            vec2 best = ref.xy * 0.25;                          // px -> quarter texels
            float bc = adopt_sad(uv, best);
            for (int j = -2; j <= 2; j++)
                for (int i = -2; i <= 2; i++) {
                    vec2 d = ref.xy * 0.25 + vec2(float(i), float(j)) * 0.125;   // +-1 px in half-pixel steps
                    float c = adopt_sad(uv, d);
                    if (c < bc) { bc = c; best = d; }
                }
            if (length((best - h) * 4.0) > 2.0 && bc <= adopt_sad(uv, h))
                result = vec4(best, 0.0, 0.0);
        }
    }
    imageStore(ADOPT_OUT_AB_ST, coord, result);
    return result;
}

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!SAVE ADOPT_ANCH_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [adopt] anchors (BA): a moving quarter texel with a still one within 16 px
vec4 hook() {
    if (!pair_changed) return vec4(0.0);                  // unused: the adopt pass reuses its cached result
    vec2 uv = FLOW_Q_BA_pos;
    float m = length(FLOW_Q_BA_tex(uv).xy * 4.0);
    if (m <= 0.50) return vec4(0.0);
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++) {
            vec2 p = uv + vec2(float(x), float(y)) * FLOW_Q_BA_pt;
            if (length(FLOW_Q_BA_tex(p).xy * 4.0) <= 0.50) return vec4(1.0);
        }
    return vec4(0.0);
}

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!BIND ADOPT_ANCH_BA
//!SAVE ADOPT_HIST_BA
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] histograms (BA): each 32-px cell's anchors' flow components in one-pixel bins
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);                        // this pass's own texel (its output has no _pos)
    int cx = t.x / 65, b = t.x - cx * 65;
    float cntx = 0.0, cnty = 0.0;
    for (int y = 0; y < 8; y++)
        for (int x = 0; x < 8; x++) {
            vec2 p = (vec2(float(cx * 8 + x), float(t.y * 8 + y)) + 0.5) * FLOW_Q_BA_pt;
            if (p.x >= 1.0 || p.y >= 1.0 || ADOPT_ANCH_BA_tex(p).r < 0.5) continue;
            vec2 f = clamp(round(FLOW_Q_BA_tex(p).xy * 4.0), -32.0, 32.0) + 32.0;
            if (int(f.x) == b) cntx += 1.0;
            if (int(f.y) == b) cnty += 1.0;
        }
    return vec4(cntx, cnty, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_HIST_BA
//!SAVE ADOPT_HSUM_BA
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] the wide sum along the rows (BA): each bin over +-8 coarse cells (separable: the same sums)
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);
    ivec2 n = ivec2(ADOPT_HIST_BA_size) / ivec2(65, 1);
    int cx = t.x / 65, b = t.x - cx * 65;
    vec2 s = vec2(0.0);
    for (int i = max(cx - 8, 0); i <= min(cx + 8, n.x - 1); i++)
        s += ADOPT_HIST_BA_tex((vec2(float(i * 65 + b), float(t.y)) + 0.5) * ADOPT_HIST_BA_pt).xy;
    return vec4(s, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_HSUM_BA
//!SAVE ADOPT_VSUM_BA
//!WIDTH HOOKED.w 31 + 32 / 65 *
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 2
//!DESC [adopt] the wide sum along the columns (BA)
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(gl_FragCoord.xy);
    ivec2 n = ivec2(ADOPT_HSUM_BA_size) / ivec2(65, 1);
    vec2 s = vec2(0.0);
    for (int j = max(t.y - 8, 0); j <= min(t.y + 8, n.y - 1); j++)
        s += ADOPT_HSUM_BA_tex((vec2(float(t.x), float(j)) + 0.5) * ADOPT_HSUM_BA_pt).xy;
    return vec4(s, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND ADOPT_VSUM_BA
//!SAVE ADOPT_REF_BA
//!WIDTH HOOKED.w 31 + 32 /
//!HEIGHT HOOKED.h 31 + 32 /
//!COMPONENTS 4
//!DESC [adopt] the reference (BA): the anchors' median within +-256 px of each 32-px cell
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 c = ivec2(gl_FragCoord.xy);                        // this pass's own coarse cell
    float hx[65], hy[65];
    float tot = 0.0;
    for (int b = 0; b < 65; b++) {                       // the window's sums, already summed by the two passes above
        vec2 h = ADOPT_VSUM_BA_tex((vec2(float(c.x * 65 + b), float(c.y)) + 0.5) * ADOPT_VSUM_BA_pt).xy;
        hx[b] = h.x; hy[b] = h.y;
    }
    for (int b = 0; b < 65; b++) tot += hx[b];
    if (tot < 8.0) return vec4(0.0, 0.0, tot, 0.0);
    float mx = 0.0, my = 0.0, sx = 0.0, sy = 0.0;
    bool dx = false, dy = false;
    for (int b = 0; b < 65; b++) {
        sx += hx[b]; sy += hy[b];
        if (!dx && sx >= 0.5 * tot) { mx = float(b) - 32.0; dx = true; }
        if (!dy && sy >= 0.5 * tot) { my = float(b) - 32.0; dy = true; }
    }
    return vec4(mx, my, tot, 1.0);
}

//!TEXTURE ADOPT_OUT_BA_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!BIND ADOPT_REF_BA
//!BIND ALIAS_E_M_ST
//!BIND ADOPT_OUT_BA_ST
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!SAVE FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [adopt] a locked print adopts its outline's motion (BA)
float adopt_sad(vec2 uv, vec2 d) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_Q_pt;
            s += abs(LUMA_B_Q_tex(uv + o).r - LUMA_A_Q_tex(uv + o + d * LUMA_A_Q_pt).r);
        }
    return s;
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(ADOPT_OUT_BA_ST, coord);
    vec2 uv = LUMA_A_Q_pos;
    vec2 h = FLOW_Q_BA_tex(uv).xy;                          // quarter texels
    vec4 result = vec4(h, 0.0, 0.0);
    // THE GATE: a rival basin within margin (under 0.30) at the 1/8 level, in this cell or a neighbour (the print's
    // signature), on a moving texel
    bool gate = false;
    ivec2 ec = coord / 2, en = ivec2(LUMA_A_Q_size) / 2;       // the 1/8 grid actually in use (the storage is 4K-sized)
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            ivec2 e = clamp(ec + ivec2(x, y), ivec2(0), en - 1);
            if (imageLoad(ALIAS_E_M_ST, e).y < 0.30) gate = true;
        }
    if (gate && length(h * 4.0) > 0.50) {
        vec4 ref = ADOPT_REF_BA_tex((vec2(coord / 8) + 0.5) * ADOPT_REF_BA_pt);   // this texel's 32-px cell, exactly
        if (ref.w > 0.5) {
            vec2 best = ref.xy * 0.25;                          // px -> quarter texels
            float bc = adopt_sad(uv, best);
            for (int j = -2; j <= 2; j++)
                for (int i = -2; i <= 2; i++) {
                    vec2 d = ref.xy * 0.25 + vec2(float(i), float(j)) * 0.125;   // +-1 px in half-pixel steps
                    float c = adopt_sad(uv, d);
                    if (c < bc) { bc = c; best = d; }
                }
            if (length((best - h) * 4.0) > 2.0 && bc <= adopt_sad(uv, h))
                result = vec4(best, 0.0, 0.0);
        }
    }
    imageStore(ADOPT_OUT_BA_ST, coord, result);
    return result;
}
//!TEXTURE PLAT_T_AB_ST
//!SIZE 1920 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_K_AB_ST
//!SIZE 1920 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_F_AB_ST
//!SIZE 7200 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_R_AB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_P_AB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_T_BA_ST
//!SIZE 1920 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_K_BA_ST
//!SIZE 1920 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_F_BA_ST
//!SIZE 7200 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_R_BA_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE PLAT_P_BA_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND LUMA_A_E
//!BIND ALIAS_E_AB_ST
//!BIND ALIAS_E_M_ST
//!BIND FLOW_Q_BA
//!BIND ALIAS_E_BA_ST
//!SAVE PLAT_G
//!WIDTH HOOKED.w 8 / 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [print] the gate (AB and BA, fused): the cells the print gate opens, flagged for the cost cap's count
// PRINT LATTICE. Finds a periodic print's lattice and offers its steps as candidate flows. Each fused pass runs A->B
// in the left half of its output and B->A in the right. The gate opens a 1/8 cell whose quarter-level flow moves
// (over 0.5 px) when at least 5 of the 5 x 5 cells around it have a rival basin within margin (under 0.30) and at
// least one of them a nonzero basin offset. The open cells are counted per row, then for the frame: over a budget of
// 4000, only a stride grid of cells, stride ceil(sqrt(count / 4000)), runs the lattice.
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec2 pl_fold_ab(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    ivec2 cell = ivec2(pl_frag);
    vec2 w = FLOW_Q_AB_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    if (length(w) <= 0.50) return vec4(0.0);
    // the offsets in full-res px: 8 x (rival - best) of the 5 x 5 cells whose margin is under 0.30, folded so that
    // v and -v coincide, at most 8 that differ by 4 px or more
    vec2 offs[8];
    int no = 0, nlow = 0;
    ivec2 en = ivec2(LUMA_A_E_size);
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            ivec2 e = cell + ivec2(x, y);
            if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
            if (imageLoad(ALIAS_E_M_ST, e).x >= 0.30) continue;
            nlow++;
            vec4 bas = imageLoad(ALIAS_E_AB_ST, e);
            vec2 o = pl_fold_ab(8.0 * (bas.zw - bas.xy));
            if (dot(o, o) == 0.0) continue;
            bool dup = false;
            for (int k = 0; k < no; k++) if (length(o - offs[k]) < 4.0) dup = true;
            if (!dup && no < 8) { offs[no] = o; no++; }
        }
    return vec4((no > 0 && nlow >= 5) ? 1.0 : 0.0, 0.0, 0.0, 0.0);
}
vec2 pl_fold_ba(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    ivec2 cell = ivec2(pl_frag);
    vec2 w = FLOW_Q_BA_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    if (length(w) <= 0.50) return vec4(0.0);
    // the offsets in full-res px: 8 x (rival - best) of the 5 x 5 cells whose margin is under 0.30, folded so that
    // v and -v coincide, at most 8 that differ by 4 px or more
    vec2 offs[8];
    int no = 0, nlow = 0;
    ivec2 en = ivec2(LUMA_A_E_size);
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            ivec2 e = cell + ivec2(x, y);
            if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
            if (imageLoad(ALIAS_E_M_ST, e).y >= 0.30) continue;
            nlow++;
            vec4 bas = imageLoad(ALIAS_E_BA_ST, e);
            vec2 o = pl_fold_ba(8.0 * (bas.zw - bas.xy));
            if (dot(o, o) == 0.0) continue;
            bool dup = false;
            for (int k = 0; k < no; k++) if (length(o - offs[k]) < 4.0) dup = true;
            if (!dup && no < 8) { offs[no] = o; no++; }
        }
    return vec4((no > 0 && nlow >= 5) ? 1.0 : 0.0, 0.0, 0.0, 0.0);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x);
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND LUMA_A_E
//!BIND PLAT_G
//!SAVE PLAT_SR
//!WIDTH 1 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [print] the count (AB and BA, fused), per row of cells
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_g_ab(vec2 uv) { return PLAT_G_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_g_ba(vec2 uv) { return PLAT_G_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    float s = 0.0;
    for (int i = 0; i < int(LUMA_A_E_size.x); i++) s += plat_g_ab((vec2(float(i), float(t.y)) + 0.5) / LUMA_A_E_size).x;
    return vec4(s, 0.0, 0.0, 0.0);
}
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    float s = 0.0;
    for (int i = 0; i < int(LUMA_A_E_size.x); i++) s += plat_g_ba((vec2(float(i), float(t.y)) + 0.5) / LUMA_A_E_size).x;
    return vec4(s, 0.0, 0.0, 0.0);
}
vec4 hook() {
    int w1 = 1;
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND LUMA_A_E
//!BIND PLAT_SR
//!SAVE PLAT_SN
//!WIDTH 1 2 *
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [print] the count (AB and BA, fused), the frame's: over the budget, only a stride grid of cells runs the lattice
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_sr_ab(vec2 uv) { return PLAT_SR_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sr_ba(vec2 uv) { return PLAT_SR_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    float s = 0.0;
    for (int j = 0; j < int(LUMA_A_E_size.y); j++) s += plat_sr_ab(vec2(0.5, (float(j) + 0.5) / LUMA_A_E_size.y)).x;
    return vec4(s, 0.0, 0.0, 0.0);
}
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    float s = 0.0;
    for (int j = 0; j < int(LUMA_A_E_size.y); j++) s += plat_sr_ba(vec2(0.5, (float(j) + 0.5) / LUMA_A_E_size.y)).x;
    return vec4(s, 0.0, 0.0, 0.0);
}
vec4 hook() {
    int w1 = 1;
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FLOW_Q_AB
//!BIND LUMA_A_E
//!BIND ALIAS_E_AB_ST
//!BIND ALIAS_E_M_ST
//!BIND PLAT_SN
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND FLOW_Q_BA
//!BIND ALIAS_E_BA_ST
//!SAVE PLAT_O
//!WIDTH HOOKED.w 8 / 8 * 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [print] the lattice's offsets (AB and BA, fused): one thread per offset, refined by a self-match
// One thread per (cell, slot), 8 slots per cell; over the budget the cells are the stride grid's, packed. Each of
// the cell's distinct basin offsets is refined by matching the full-resolution frame against itself (A's luma for
// A->B; B's, with GLOBAL_GAIN taken out, for B->A). Offsets and lattice vectors are in full-res px.
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pl_lum_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec2 pl_fold_ab(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
// a lattice vector is an ISOLATED minimum of the self-match: its 8 neighbours at +-2 px all cost at least
// max(2 c, c + 0.15 MAD) -- along a stripe the cost does not rise, so a one-dimensional print yields no such vector
bool pl_isolated_ab(float c, vec2 v, float smp[64], vec2 b0, float mad) {
    float nb = 1.0e30;
    for (int dy = -2; dy <= 2; dy += 2)
        for (int dx = -2; dx <= 2; dx += 2) {
            if (dx == 0 && dy == 0) continue;
            float s = 0.0;
            for (int q = 0; q < 64; q++) s += abs(smp[q] - pl_lum_ab(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + v + vec2(float(dx), float(dy))));
            nb = min(nb, s);
        }
    return nb / 64.0 >= max(2.0 * c / 64.0, c / 64.0 + 0.15 * mad);
}
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);                  // unused: the re-score reuses its cached result
    ivec2 t = ivec2(pl_frag);                        // this pass's own texel: (cell, slot)
    ivec2 tc = ivec2(t.x / 8, t.y);                     // the COMPACT cell index (the cost cap's stride grid, packed)
    int slot = t.x - tc.x * 8;
    int stride = int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));   // 1 under the budget
    // the cell itself: over the budget only the grid's cells run, packed, so the GPU's lanes stay full
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 w = FLOW_Q_AB_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    if (length(w) <= 0.50) return vec4(0.0);
    // the offsets in full-res px: 8 x (rival - best) of the 5 x 5 cells whose margin is under 0.30, folded so that
    // v and -v coincide, at most 8 that differ by 4 px or more
    vec2 offs[8];
    int no = 0, nlow = 0;
    ivec2 en = ivec2(LUMA_A_E_size);
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            ivec2 e = cell + ivec2(x, y);
            if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
            if (imageLoad(ALIAS_E_M_ST, e).x >= 0.30) continue;
            nlow++;
            vec4 bas = imageLoad(ALIAS_E_AB_ST, e);
            vec2 o = pl_fold_ab(8.0 * (bas.zw - bas.xy));
            if (dot(o, o) == 0.0) continue;
            bool dup = false;
            for (int k = 0; k < no; k++) if (length(o - offs[k]) < 4.0) dup = true;
            if (!dup && no < 8) { offs[no] = o; no++; }
        }
    if (slot >= no || nlow < 5) return vec4(0.0);      // a print is extended: at least 5 of the 25 cells low
    int slot0 = slot;
    // the self-match: 8 x 8 samples at 4 px over the cell's 32 x 32 neighbourhood (the cell's centre is pixel corner
    // 8 cell + 4); mad is their mean absolute deviation, the scale of the acceptance tests below
    vec2 b0 = vec2(cell * 8 - 12);
    float smp[64];
    float mean = 0.0;
    for (int k = 0; k < 64; k++) { smp[k] = pl_lum_ab(b0 + 4.0 * vec2(float(k % 8), float(k / 8))); mean += smp[k]; }
    mean /= 64.0;
    float mad = 0.0;
    for (int k = 0; k < 64; k++) mad += abs(smp[k] - mean);
    mad /= 64.0;
    if (mad < 1.0e-3) return vec4(0.0);
    // around the offset: +-4 px on a 2-px grid on 4 x 4 samples at 8 px, then +-1 px on the 8 x 8
    vec2 best = vec2(0.0); float bc4 = 1.0e30;
    for (int sy = -4; sy <= 4; sy += 2)
        for (int sx = -4; sx <= 4; sx += 2) {
            vec2 s = floor(offs[slot0] + 0.5) + vec2(float(sx), float(sy));
            if (dot(s, s) == 0.0) continue;
            float c = 0.0;
            for (int q = 0; q < 16; q++) {
                int qq = (q / 4) * 16 + (q % 4) * 2;             // the 8 x 8's (2 qx, 2 qy): 8-px spacing
                c += abs(smp[qq] - pl_lum_ab(b0 + 4.0 * vec2(float(qq % 8), float(qq / 8)) + s));
            }
            if (c < bc4) { bc4 = c; best = s; }
        }
    float bc = 1.0e30;
    vec2 c0 = best;
    for (int sy = -1; sy <= 1; sy++)
        for (int sx = -1; sx <= 1; sx++) {
            vec2 s = c0 + vec2(float(sx), float(sy));
            if (dot(s, s) == 0.0) continue;
            float c = 0.0;
            for (int q = 0; q < 64; q++) c += abs(smp[q] - pl_lum_ab(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + s));
            if (c < bc) { bc = c; best = s; }
        }
    // accepted when the match is close (under 0.30 MAD per sample) and an isolated minimum: .xy the folded vector, .z 1
    if (bc / 64.0 < 0.30 * mad && pl_isolated_ab(bc, best, smp, b0, mad)) return vec4(pl_fold_ab(best), 1.0, 0.0);
    return vec4(0.0);
}
float pl_lum_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec2 pl_fold_ba(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
// a lattice vector is an ISOLATED minimum of the self-match: its 8 neighbours at +-2 px all cost at least
// max(2 c, c + 0.15 MAD) -- along a stripe the cost does not rise, so a one-dimensional print yields no such vector
bool pl_isolated_ba(float c, vec2 v, float smp[64], vec2 b0, float mad) {
    float nb = 1.0e30;
    for (int dy = -2; dy <= 2; dy += 2)
        for (int dx = -2; dx <= 2; dx += 2) {
            if (dx == 0 && dy == 0) continue;
            float s = 0.0;
            for (int q = 0; q < 64; q++) s += abs(smp[q] - pl_lum_ba(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + v + vec2(float(dx), float(dy))));
            nb = min(nb, s);
        }
    return nb / 64.0 >= max(2.0 * c / 64.0, c / 64.0 + 0.15 * mad);
}
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);                  // unused: the re-score reuses its cached result
    ivec2 t = ivec2(pl_frag);                        // this pass's own texel: (cell, slot)
    ivec2 tc = ivec2(t.x / 8, t.y);                     // the COMPACT cell index (the cost cap's stride grid, packed)
    int slot = t.x - tc.x * 8;
    int stride = int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));   // 1 under the budget
    // the cell itself: over the budget only the grid's cells run, packed, so the GPU's lanes stay full
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 w = FLOW_Q_BA_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    if (length(w) <= 0.50) return vec4(0.0);
    // the offsets in full-res px: 8 x (rival - best) of the 5 x 5 cells whose margin is under 0.30, folded so that
    // v and -v coincide, at most 8 that differ by 4 px or more
    vec2 offs[8];
    int no = 0, nlow = 0;
    ivec2 en = ivec2(LUMA_A_E_size);
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            ivec2 e = cell + ivec2(x, y);
            if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
            if (imageLoad(ALIAS_E_M_ST, e).y >= 0.30) continue;
            nlow++;
            vec4 bas = imageLoad(ALIAS_E_BA_ST, e);
            vec2 o = pl_fold_ba(8.0 * (bas.zw - bas.xy));
            if (dot(o, o) == 0.0) continue;
            bool dup = false;
            for (int k = 0; k < no; k++) if (length(o - offs[k]) < 4.0) dup = true;
            if (!dup && no < 8) { offs[no] = o; no++; }
        }
    if (slot >= no || nlow < 5) return vec4(0.0);      // a print is extended: at least 5 of the 25 cells low
    int slot0 = slot;
    // the self-match: 8 x 8 samples at 4 px over the cell's 32 x 32 neighbourhood (the cell's centre is pixel corner
    // 8 cell + 4); mad is their mean absolute deviation, the scale of the acceptance tests below
    vec2 b0 = vec2(cell * 8 - 12);
    float smp[64];
    float mean = 0.0;
    for (int k = 0; k < 64; k++) { smp[k] = pl_lum_ba(b0 + 4.0 * vec2(float(k % 8), float(k / 8))); mean += smp[k]; }
    mean /= 64.0;
    float mad = 0.0;
    for (int k = 0; k < 64; k++) mad += abs(smp[k] - mean);
    mad /= 64.0;
    if (mad < 1.0e-3) return vec4(0.0);
    // around the offset: +-4 px on a 2-px grid on 4 x 4 samples at 8 px, then +-1 px on the 8 x 8
    vec2 best = vec2(0.0); float bc4 = 1.0e30;
    for (int sy = -4; sy <= 4; sy += 2)
        for (int sx = -4; sx <= 4; sx += 2) {
            vec2 s = floor(offs[slot0] + 0.5) + vec2(float(sx), float(sy));
            if (dot(s, s) == 0.0) continue;
            float c = 0.0;
            for (int q = 0; q < 16; q++) {
                int qq = (q / 4) * 16 + (q % 4) * 2;             // the 8 x 8's (2 qx, 2 qy): 8-px spacing
                c += abs(smp[qq] - pl_lum_ba(b0 + 4.0 * vec2(float(qq % 8), float(qq / 8)) + s));
            }
            if (c < bc4) { bc4 = c; best = s; }
        }
    float bc = 1.0e30;
    vec2 c0 = best;
    for (int sy = -1; sy <= 1; sy++)
        for (int sx = -1; sx <= 1; sx++) {
            vec2 s = c0 + vec2(float(sx), float(sy));
            if (dot(s, s) == 0.0) continue;
            float c = 0.0;
            for (int q = 0; q < 64; q++) c += abs(smp[q] - pl_lum_ba(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + s));
            if (c < bc) { bc = c; best = s; }
        }
    // accepted when the match is close (under 0.30 MAD per sample) and an isolated minimum: .xy the folded vector, .z 1
    if (bc / 64.0 < 0.30 * mad && pl_isolated_ba(bc, best, smp, b0, mad)) return vec4(pl_fold_ba(best), 1.0, 0.0);
    return vec4(0.0);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x) * 8;
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND LUMA_A_E
//!BIND PLAT_O
//!BIND PLAT_SN
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!SAVE PLAT_L
//!WIDTH HOOKED.w 8 / 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [print] the lattice (AB and BA, fused): the refined offsets gathered, completed, reduced to a basis
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_o_ab(vec2 uv) { return PLAT_O_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_o_ba(vec2 uv) { return PLAT_O_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pl_lum_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec2 pl_fold_ab(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
// A lattice vector v is an ISOLATED minimum of the self-match (the frame against itself shifted by v, over the
// cell's 8 x 8 samples): its 8 neighbours at +-2 px all cost at least max(2 c, c + 0.15 MAD). Along a stripe the
// cost does not rise, so a one-dimensional print yields no such vector.
bool pl_isolated_ab(float c, vec2 v, float smp[64], vec2 b0, float mad) {
    float nb = 1.0e30;
    for (int dy = -2; dy <= 2; dy += 2)
        for (int dx = -2; dx <= 2; dx += 2) {
            if (dx == 0 && dy == 0) continue;
            float s = 0.0;
            for (int q = 0; q < 64; q++) s += abs(smp[q] - pl_lum_ab(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + v + vec2(float(dx), float(dy))));
            nb = min(nb, s);
        }
    return nb / 64.0 >= max(2.0 * c / 64.0, c / 64.0 + 0.15 * mad);
}
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    ivec2 tc = ivec2(pl_frag);                        // the compact cell index (see the offsets pass)
    int stride = int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 vec[24];
    int nv = 0;
    for (int s = 0; s < 8; s++) {                       // in slot order: of near-duplicates the first is kept
        vec4 r = plat_o_ab((vec2(float(tc.x * 8 + s), float(tc.y)) + 0.5) * (PLAT_O_pt * vec2(2.0, 1.0)));
        if (r.z < 0.5 || nv >= 24) continue;
        bool dup = false;
        for (int j = 0; j < nv; j++) if (length(r.xy - vec[j]) < 0.5) dup = true;
        if (!dup) { vec[nv] = r.xy; nv++; }
    }
    if (nv == 0) return vec4(0.0);
    // the self-match's samples: 8 x 8 at 4 px over the 32 x 32 px around the cell (centred on pixel corner 8 cell + 4)
    vec2 b0 = vec2(cell * 8 - 12);
    float smp[64];
    float mean = 0.0;
    for (int k = 0; k < 64; k++) { smp[k] = pl_lum_ab(b0 + 4.0 * vec2(float(k % 8), float(k / 8))); mean += smp[k]; }
    mean /= 64.0;
    float mad = 0.0;
    for (int k = 0; k < 64; k++) mad += abs(smp[k] - mean);
    mad /= 64.0;
    if (mad < 1.0e-3) return vec4(0.0);
    // completion: probe a/2, a/3 and, for each non-collinear pair, the shortest equivalents of (a +- b)/2, (a +- b)/3
    // and a +- b; a probe 8..40 px long joins the list if it self-matches well (mean SAD < 0.30 MAD) and is isolated
    vec2 probed[96];
    int np = 0;
    for (int round = 0; round < 3; round++) {
        vec2 cand[96];
        int nc = 0;
        for (int a = 0; a < nv && nc < 96; a++) {
            cand[nc] = vec[a] / 2.0; nc++;
            if (nc < 96) { cand[nc] = vec[a] / 3.0; nc++; }
        }
        for (int a = 0; a < nv; a++)
            for (int b = a + 1; b < nv; b++) {
                vec2 A = vec[a], B = vec[b];
                if (abs(A.x * B.y - A.y * B.x) < 1.0e-6) continue;
                for (int f = 0; f < 6 && nc < 96; f++) {
                    vec2 c = f == 0 ? (A + B) / 2.0 : f == 1 ? (A - B) / 2.0 : f == 2 ? (A + B) / 3.0
                           : f == 3 ? (A - B) / 3.0 : f == 4 ? A - B : A + B;
                    vec2 r = c; float rl = length(c);
                    for (int n = -1; n <= 1; n++)
                        for (int m = -1; m <= 1; m++) {
                            vec2 z = c + float(n) * A + float(m) * B;
                            if (length(z) < rl) { rl = length(z); r = z; }
                        }
                    cand[nc] = r; nc++;
                }
            }
        int added = 0;
        for (int k = 0; k < nc; k++) {
            vec2 q = pl_fold_ab(floor(cand[k] + 0.5));
            float ql = length(q);
            if (ql < 8.0 || ql > 40.0) continue;
            bool seen = false;
            for (int j = 0; j < nv; j++) if (length(q - vec[j]) < 2.0) seen = true;
            for (int j = 0; j < np; j++) if (length(q - probed[j]) < 2.0) seen = true;
            if (seen || np >= 96) continue;
            probed[np] = q; np++;
            vec2 best = q; float bc = 1.0e30;
            for (int sy = -1; sy <= 1; sy++)
                for (int sx = -1; sx <= 1; sx++) {
                    vec2 s = q + vec2(float(sx), float(sy));
                    float c = 0.0;
                    for (int t = 0; t < 64; t++) c += abs(smp[t] - pl_lum_ab(b0 + 4.0 * vec2(float(t % 8), float(t / 8)) + s));
                    if (c < bc) { bc = c; best = s; }
                }
            if (bc / 64.0 < 0.30 * mad && nv < 24 && pl_isolated_ab(bc, best, smp, b0, mad)) { vec[nv] = pl_fold_ab(best); nv++; added++; }
        }
        if (added == 0) break;
    }
    // the basis (px): the shortest vector, and the shortest one not collinear with it (zw = 0 if there is none)
    int i1 = 0;
    for (int k = 1; k < nv; k++) if (length(vec[k]) < length(vec[i1])) i1 = k;
    vec2 p1 = vec[i1], p2 = vec2(0.0);
    float l2 = 1.0e30;
    for (int k = 0; k < nv; k++) {
        if (abs(p1.x * vec[k].y - p1.y * vec[k].x) <= 1.0e-6) continue;
        if (length(vec[k]) < l2) { l2 = length(vec[k]); p2 = vec[k]; }
    }
    return vec4(p1, p2);
}
float pl_lum_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec2 pl_fold_ba(vec2 q) { return (q.x < 0.0 || (q.x == 0.0 && q.y < 0.0)) ? -q : q; }
// A lattice vector v is an ISOLATED minimum of the self-match (the frame against itself shifted by v, over the
// cell's 8 x 8 samples): its 8 neighbours at +-2 px all cost at least max(2 c, c + 0.15 MAD). Along a stripe the
// cost does not rise, so a one-dimensional print yields no such vector.
bool pl_isolated_ba(float c, vec2 v, float smp[64], vec2 b0, float mad) {
    float nb = 1.0e30;
    for (int dy = -2; dy <= 2; dy += 2)
        for (int dx = -2; dx <= 2; dx += 2) {
            if (dx == 0 && dy == 0) continue;
            float s = 0.0;
            for (int q = 0; q < 64; q++) s += abs(smp[q] - pl_lum_ba(b0 + 4.0 * vec2(float(q % 8), float(q / 8)) + v + vec2(float(dx), float(dy))));
            nb = min(nb, s);
        }
    return nb / 64.0 >= max(2.0 * c / 64.0, c / 64.0 + 0.15 * mad);
}
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    ivec2 tc = ivec2(pl_frag);                        // the compact cell index (see the offsets pass)
    int stride = int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 vec[24];
    int nv = 0;
    for (int s = 0; s < 8; s++) {                       // in slot order: of near-duplicates the first is kept
        vec4 r = plat_o_ba((vec2(float(tc.x * 8 + s), float(tc.y)) + 0.5) * (PLAT_O_pt * vec2(2.0, 1.0)));
        if (r.z < 0.5 || nv >= 24) continue;
        bool dup = false;
        for (int j = 0; j < nv; j++) if (length(r.xy - vec[j]) < 0.5) dup = true;
        if (!dup) { vec[nv] = r.xy; nv++; }
    }
    if (nv == 0) return vec4(0.0);
    // the self-match's samples: 8 x 8 at 4 px over the 32 x 32 px around the cell (centred on pixel corner 8 cell + 4)
    vec2 b0 = vec2(cell * 8 - 12);
    float smp[64];
    float mean = 0.0;
    for (int k = 0; k < 64; k++) { smp[k] = pl_lum_ba(b0 + 4.0 * vec2(float(k % 8), float(k / 8))); mean += smp[k]; }
    mean /= 64.0;
    float mad = 0.0;
    for (int k = 0; k < 64; k++) mad += abs(smp[k] - mean);
    mad /= 64.0;
    if (mad < 1.0e-3) return vec4(0.0);
    // completion: probe a/2, a/3 and, for each non-collinear pair, the shortest equivalents of (a +- b)/2, (a +- b)/3
    // and a +- b; a probe 8..40 px long joins the list if it self-matches well (mean SAD < 0.30 MAD) and is isolated
    vec2 probed[96];
    int np = 0;
    for (int round = 0; round < 3; round++) {
        vec2 cand[96];
        int nc = 0;
        for (int a = 0; a < nv && nc < 96; a++) {
            cand[nc] = vec[a] / 2.0; nc++;
            if (nc < 96) { cand[nc] = vec[a] / 3.0; nc++; }
        }
        for (int a = 0; a < nv; a++)
            for (int b = a + 1; b < nv; b++) {
                vec2 A = vec[a], B = vec[b];
                if (abs(A.x * B.y - A.y * B.x) < 1.0e-6) continue;
                for (int f = 0; f < 6 && nc < 96; f++) {
                    vec2 c = f == 0 ? (A + B) / 2.0 : f == 1 ? (A - B) / 2.0 : f == 2 ? (A + B) / 3.0
                           : f == 3 ? (A - B) / 3.0 : f == 4 ? A - B : A + B;
                    vec2 r = c; float rl = length(c);
                    for (int n = -1; n <= 1; n++)
                        for (int m = -1; m <= 1; m++) {
                            vec2 z = c + float(n) * A + float(m) * B;
                            if (length(z) < rl) { rl = length(z); r = z; }
                        }
                    cand[nc] = r; nc++;
                }
            }
        int added = 0;
        for (int k = 0; k < nc; k++) {
            vec2 q = pl_fold_ba(floor(cand[k] + 0.5));
            float ql = length(q);
            if (ql < 8.0 || ql > 40.0) continue;
            bool seen = false;
            for (int j = 0; j < nv; j++) if (length(q - vec[j]) < 2.0) seen = true;
            for (int j = 0; j < np; j++) if (length(q - probed[j]) < 2.0) seen = true;
            if (seen || np >= 96) continue;
            probed[np] = q; np++;
            vec2 best = q; float bc = 1.0e30;
            for (int sy = -1; sy <= 1; sy++)
                for (int sx = -1; sx <= 1; sx++) {
                    vec2 s = q + vec2(float(sx), float(sy));
                    float c = 0.0;
                    for (int t = 0; t < 64; t++) c += abs(smp[t] - pl_lum_ba(b0 + 4.0 * vec2(float(t % 8), float(t / 8)) + s));
                    if (c < bc) { bc = c; best = s; }
                }
            if (bc / 64.0 < 0.30 * mad && nv < 24 && pl_isolated_ba(bc, best, smp, b0, mad)) { vec[nv] = pl_fold_ba(best); nv++; added++; }
        }
        if (added == 0) break;
    }
    // the basis (px): the shortest vector, and the shortest one not collinear with it (zw = 0 if there is none)
    int i1 = 0;
    for (int k = 1; k < nv; k++) if (length(vec[k]) < length(vec[i1])) i1 = k;
    vec2 p1 = vec[i1], p2 = vec2(0.0);
    float l2 = 1.0e30;
    for (int k = 0; k < nv; k++) {
        if (abs(p1.x * vec[k].y - p1.y * vec[k].x) <= 1.0e-6) continue;
        if (length(vec[k]) < l2) { l2 = length(vec[k]); p2 = vec[k]; }
    }
    return vec4(p1, p2);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x);
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND FLOW_Q_AB
//!BIND LUMA_A_E
//!BIND PLAT_L
//!BIND PLAT_SN
//!BIND PLAT_T_AB_ST
//!BIND FLOW_Q_BA
//!BIND PLAT_T_BA_ST
//!SAVE PLAT_M
//!WIDTH HOOKED.w 8 / 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [print] the menu (AB and BA, fused): the 3 x 3 cells' distinct flows plus the nearest lattice steps, its best four by a cheap SAD
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_l_ab(vec2 uv) { return PLAT_L_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_l_ba(vec2 uv) { return PLAT_L_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pr_lum_a_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
float pr_lum_b_ab(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);                  // unused: the decision reuses its cached result
    ivec2 tc = ivec2(pl_frag);                        // the compact cell index (see the offsets pass)
    int stride = int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 w = FLOW_Q_AB_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    vec4 lat = plat_l_ab((vec2(tc) + 0.5) / LUMA_A_E_size);
    if (!(length(w) > 0.50 && dot(lat.xy, lat.xy) > 0.0)) return vec4(0.0);   // inactive: no slot is read
    for (int s = 0; s < 4; s++) imageStore(PLAT_T_AB_ST, ivec2(tc.x * 4 + s, tc.y), vec4(0.0, 0.0, -1.0, 0.0));
    vec2 b0 = vec2(cell * 8 - 4);                            // the 16 x 16 px block centred on pixel corner 8 cell + 4
    float blk16[16];                                          // its 4 x 4 samples at 4 px, for the cheap stage
    for (int k = 0; k < 16; k++) {
        int kk = (k / 4) * 64 + (k % 4) * 4;
        blk16[k] = pr_lum_a_ab(b0 + vec2(float(kk % 16), float(kk / 16)));
    }
        // the menu (px): each distinct moving flow of the 3 x 3 cells plus each lattice step n a + m b (n, m in -1..1,
        // up to 45 px); entries within 1.5 px of the cell's own flow w are left out
        vec2 seeds[9];
        int ns = 0;
        ivec2 en = ivec2(LUMA_A_E_size);
        for (int y = -1; y <= 1; y++)
            for (int x = -1; x <= 1; x++) {
                ivec2 e = cell + ivec2(x, y);
                if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
                vec2 s = FLOW_Q_AB_tex((vec2(e) + 0.5) / LUMA_A_E_size).xy * 4.0;
                if (length(s) <= 0.50) continue;
                bool dup = false;
                for (int k = 0; k < ns; k++) if (length(s - seeds[k]) < 1.0) dup = true;
                if (!dup) { seeds[ns] = s; ns++; }
            }
        vec2 alts[48];
        int na = 0;
        for (int k = 0; k < ns; k++)
            for (int n = -1; n <= 1; n++)
                for (int m = -1; m <= 1; m++) {
                    vec2 q = float(n) * lat.xy + float(m) * lat.zw;
                    if (length(q) > 45.0) continue;
                    vec2 c = seeds[k] + q;
                    if (length(c - w) <= 1.5) continue;
                    bool dup = false;
                    for (int j = 0; j < na; j++) if (length(c - alts[j]) < 1.0) dup = true;
                    if (!dup && na < 48) { alts[na] = c; na++; }
                }
        // the cheap first stage over the menu (16 samples, +-0.5 px); the best four, in rank order, to the rank pass
        int top[4];
        float topc[4];
        for (int s = 0; s < 4; s++) { top[s] = -1; topc[s] = 1.0e30; }
        for (int j = 0; j < na; j++) {
            float bc = 1.0e30;
            for (int dy = -1; dy <= 1; dy++)
                for (int dx = -1; dx <= 1; dx++) {
                    vec2 d = alts[j] + 0.5 * vec2(float(dx), float(dy));
                    float c = 0.0;
                    for (int k = 0; k < 16; k++) {
                        int kk = (k / 4) * 64 + (k % 4) * 4;
                        c += abs(blk16[k] - pr_lum_b_ab(b0 + vec2(float(kk % 16), float(kk / 16)) + d));
                    }
                    bc = min(bc, c);
                }
            for (int s = 0; s < 4; s++)
                if (bc < topc[s]) {
                    for (int u = 3; u > s; u--) { top[u] = top[u - 1]; topc[u] = topc[u - 1]; }
                    top[s] = j; topc[s] = bc;
                    break;
                }
        }
        for (int s = 0; s < 4; s++)
            if (top[s] >= 0) imageStore(PLAT_T_AB_ST, ivec2(tc.x * 4 + s, tc.y), vec4(alts[top[s]], float(top[s]), 1.0));
    return vec4(w, 1.0, 0.0);
}
float pr_lum_a_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
float pr_lum_b_ba(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);                  // unused: the decision reuses its cached result
    ivec2 tc = ivec2(pl_frag);                        // the compact cell index (see the offsets pass)
    int stride = int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));
    ivec2 cell = tc * stride;
    if (cell.x >= int(LUMA_A_E_size.x) || cell.y >= int(LUMA_A_E_size.y)) return vec4(0.0);
    vec2 w = FLOW_Q_BA_tex((vec2(cell) + 0.5) / LUMA_A_E_size).xy * 4.0;
    vec4 lat = plat_l_ba((vec2(tc) + 0.5) / LUMA_A_E_size);
    if (!(length(w) > 0.50 && dot(lat.xy, lat.xy) > 0.0)) return vec4(0.0);   // inactive: no slot is read
    for (int s = 0; s < 4; s++) imageStore(PLAT_T_BA_ST, ivec2(tc.x * 4 + s, tc.y), vec4(0.0, 0.0, -1.0, 0.0));
    vec2 b0 = vec2(cell * 8 - 4);                            // the 16 x 16 px block centred on pixel corner 8 cell + 4
    float blk16[16];                                          // its 4 x 4 samples at 4 px, for the cheap stage
    for (int k = 0; k < 16; k++) {
        int kk = (k / 4) * 64 + (k % 4) * 4;
        blk16[k] = pr_lum_a_ba(b0 + vec2(float(kk % 16), float(kk / 16)));
    }
        // the menu (px): each distinct moving flow of the 3 x 3 cells plus each lattice step n a + m b (n, m in -1..1,
        // up to 45 px); entries within 1.5 px of the cell's own flow w are left out
        vec2 seeds[9];
        int ns = 0;
        ivec2 en = ivec2(LUMA_A_E_size);
        for (int y = -1; y <= 1; y++)
            for (int x = -1; x <= 1; x++) {
                ivec2 e = cell + ivec2(x, y);
                if (e.x < 0 || e.y < 0 || e.x >= en.x || e.y >= en.y) continue;
                vec2 s = FLOW_Q_BA_tex((vec2(e) + 0.5) / LUMA_A_E_size).xy * 4.0;
                if (length(s) <= 0.50) continue;
                bool dup = false;
                for (int k = 0; k < ns; k++) if (length(s - seeds[k]) < 1.0) dup = true;
                if (!dup) { seeds[ns] = s; ns++; }
            }
        vec2 alts[48];
        int na = 0;
        for (int k = 0; k < ns; k++)
            for (int n = -1; n <= 1; n++)
                for (int m = -1; m <= 1; m++) {
                    vec2 q = float(n) * lat.xy + float(m) * lat.zw;
                    if (length(q) > 45.0) continue;
                    vec2 c = seeds[k] + q;
                    if (length(c - w) <= 1.5) continue;
                    bool dup = false;
                    for (int j = 0; j < na; j++) if (length(c - alts[j]) < 1.0) dup = true;
                    if (!dup && na < 48) { alts[na] = c; na++; }
                }
        // the cheap first stage over the menu (16 samples, +-0.5 px); the best four, in rank order, to the rank pass
        int top[4];
        float topc[4];
        for (int s = 0; s < 4; s++) { top[s] = -1; topc[s] = 1.0e30; }
        for (int j = 0; j < na; j++) {
            float bc = 1.0e30;
            for (int dy = -1; dy <= 1; dy++)
                for (int dx = -1; dx <= 1; dx++) {
                    vec2 d = alts[j] + 0.5 * vec2(float(dx), float(dy));
                    float c = 0.0;
                    for (int k = 0; k < 16; k++) {
                        int kk = (k / 4) * 64 + (k % 4) * 4;
                        c += abs(blk16[k] - pr_lum_b_ba(b0 + vec2(float(kk % 16), float(kk / 16)) + d));
                    }
                    bc = min(bc, c);
                }
            for (int s = 0; s < 4; s++)
                if (bc < topc[s]) {
                    for (int u = 3; u > s; u--) { top[u] = top[u - 1]; topc[u] = topc[u - 1]; }
                    top[s] = j; topc[s] = bc;
                    break;
                }
        }
        for (int s = 0; s < 4; s++)
            if (top[s] >= 0) imageStore(PLAT_T_BA_ST, ivec2(tc.x * 4 + s, tc.y), vec4(alts[top[s]], float(top[s]), 1.0));
    return vec4(w, 1.0, 0.0);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x);
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND LUMA_A_E
//!BIND PLAT_M
//!BIND PLAT_SN
//!BIND PLAT_T_AB_ST
//!BIND PLAT_K_AB_ST
//!BIND PLAT_T_BA_ST
//!BIND PLAT_K_BA_ST
//!SAVE PLAT_KD
//!WIDTH HOOKED.w 8 / 4 * 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [print] the rank (AB and BA, fused): one thread per offered candidate, the best full SAD within +-0.5 px
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_m_ab(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_m_ba(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pr_lum_a_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
float pr_lum_b_ab(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    if (t.x / 4 >= int(LUMA_A_E_size.x)) return vec4(0.0);
    if (plat_m_ab((vec2(float(t.x / 4), float(t.y)) + 0.5) / LUMA_A_E_size).z < 0.5) return vec4(0.0);   // inactive
    vec4 cd = imageLoad(PLAT_T_AB_ST, t);
    if (cd.w < 0.5) { imageStore(PLAT_K_AB_ST, t, vec4(0.0, 0.0, 1.0e30, -1.0)); return vec4(0.0); }
    // the cell itself (this thread's index is compact)
    ivec2 cell = ivec2(t.x / 4, t.y) * int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));
    vec2 b0 = vec2(cell * 8 - 4);
    float blk[256];
    for (int k = 0; k < 256; k++) blk[k] = pr_lum_a_ab(b0 + vec2(float(k % 16), float(k / 16)));
    float bc = 1.0e30;
    for (int dy = -1; dy <= 1; dy++)
        for (int dx = -1; dx <= 1; dx++) {
            vec2 d = cd.xy + 0.5 * vec2(float(dx), float(dy));
            float c = 0.0;
            for (int k = 0; k < 256; k++) c += abs(blk[k] - pr_lum_b_ab(b0 + vec2(float(k % 16), float(k / 16)) + d));
            bc = min(bc, c);
        }
    imageStore(PLAT_K_AB_ST, t, vec4(cd.xy, bc, cd.z));
    return vec4(0.0);
}
float pr_lum_a_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
float pr_lum_b_ba(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    if (t.x / 4 >= int(LUMA_A_E_size.x)) return vec4(0.0);
    if (plat_m_ba((vec2(float(t.x / 4), float(t.y)) + 0.5) / LUMA_A_E_size).z < 0.5) return vec4(0.0);   // inactive
    vec4 cd = imageLoad(PLAT_T_BA_ST, t);
    if (cd.w < 0.5) { imageStore(PLAT_K_BA_ST, t, vec4(0.0, 0.0, 1.0e30, -1.0)); return vec4(0.0); }
    // the cell itself (this thread's index is compact)
    ivec2 cell = ivec2(t.x / 4, t.y) * int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));
    vec2 b0 = vec2(cell * 8 - 4);
    float blk[256];
    for (int k = 0; k < 256; k++) blk[k] = pr_lum_a_ba(b0 + vec2(float(k % 16), float(k / 16)));
    float bc = 1.0e30;
    for (int dy = -1; dy <= 1; dy++)
        for (int dx = -1; dx <= 1; dx++) {
            vec2 d = cd.xy + 0.5 * vec2(float(dx), float(dy));
            float c = 0.0;
            for (int k = 0; k < 256; k++) c += abs(blk[k] - pr_lum_b_ba(b0 + vec2(float(k % 16), float(k / 16)) + d));
            bc = min(bc, c);
        }
    imageStore(PLAT_K_BA_ST, t, vec4(cd.xy, bc, cd.z));
    return vec4(0.0);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x) * 4;
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND LUMA_A_E
//!BIND PLAT_M
//!BIND PLAT_KD
//!BIND PLAT_SN
//!BIND PLAT_K_AB_ST
//!BIND PLAT_F_AB_ST
//!BIND PLAT_K_BA_ST
//!BIND PLAT_F_BA_ST
//!SAVE PLAT_FD
//!WIDTH HOOKED.w 8 / 15 * 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [print] the refine (AB and BA, fused): one thread per (candidate, row), +-1 px in half-pixel steps
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_m_ab(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_m_ba(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_kd_ab(vec2 uv) { return PLAT_KD_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_kd_ba(vec2 uv) { return PLAT_KD_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pr_lum_a_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
float pr_lum_b_ab(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec4 hook_ab() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    ivec2 cell = ivec2(t.x / 15, t.y);                        // compact: the decision pass reads it by this index
    if (cell.x >= int(LUMA_A_E_size.x)) return vec4(0.0);
    int r = t.x - cell.x * 15, which = r / 5, dy = r - which * 5 - 2;
    // the cell itself (not compact), for the frames' samples
    ivec2 real = cell * int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));
    // the two offered, chosen alike in the refine and decision passes: the best by the rank pass's SAD (the earlier
    // slot wins ties), and the best of a different basin, more than 2 px away (the lower menu index wins ties)
    vec4 m = plat_m_ab((vec2(cell) + 0.5) / LUMA_A_E_size);
    float r1 = 1.0e30; int s1 = -1; vec4 k1 = vec4(0.0);
    if (m.z > 0.5)
        for (int s = 0; s < 4; s++) {
            vec4 k = imageLoad(PLAT_K_AB_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0) continue;
            if (k.z < r1) { r1 = k.z; s1 = s; k1 = k; }
        }
    float r2 = 1.0e30, j2 = 1.0e30; int s2 = -1; vec4 k2 = vec4(0.0);
    if (s1 >= 0)
        for (int s = 0; s < 4; s++) {
            if (s == s1) continue;
            vec4 k = imageLoad(PLAT_K_AB_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0 || length(k.xy - k1.xy) <= 2.0) continue;
            if (k.z < r2 || (k.z == r2 && k.w < j2)) { r2 = k.z; j2 = k.w; s2 = s; k2 = k; }
        }
    vec4 n = vec4(m.xy, s1 >= 0 ? 1.0 : 0.0, s2 >= 0 ? 1.0 : 0.0);
    vec4 a = vec4(k1.xy, k2.xy);
    if (n.z < 0.5 || (which == 2 && n.w < 0.5)) return vec4(0.0);   // inactive, or no second candidate: never read
    vec2 d0 = which == 0 ? n.xy : which == 1 ? a.xy : a.zw;
    vec2 b0 = vec2(real * 8 - 4);
    float blk[256];
    for (int k = 0; k < 256; k++) blk[k] = pr_lum_a_ab(b0 + vec2(float(k % 16), float(k / 16)));
    vec2 best = d0; float bc = 1.0e30;
    for (int dx = -2; dx <= 2; dx++) {
        vec2 d = d0 + 0.5 * vec2(float(dx), float(dy));
        float c = 0.0;
        for (int k = 0; k < 256; k++) c += abs(blk[k] - pr_lum_b_ab(b0 + vec2(float(k % 16), float(k / 16)) + d));
        if (c < bc) { bc = c; best = d; }
    }
    imageStore(PLAT_F_AB_ST, t, vec4(best, bc, 1.0));
    return vec4(0.0);
}
float pr_lum_a_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
float pr_lum_b_ba(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec4 hook_ba() {
    if (!pair_changed) return vec4(0.0);
    ivec2 t = ivec2(pl_frag);
    ivec2 cell = ivec2(t.x / 15, t.y);                        // compact: the decision pass reads it by this index
    if (cell.x >= int(LUMA_A_E_size.x)) return vec4(0.0);
    int r = t.x - cell.x * 15, which = r / 5, dy = r - which * 5 - 2;
    // the cell itself (not compact), for the frames' samples
    ivec2 real = cell * int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));
    // the two offered, chosen alike in the refine and decision passes: the best by the rank pass's SAD (the earlier
    // slot wins ties), and the best of a different basin, more than 2 px away (the lower menu index wins ties)
    vec4 m = plat_m_ba((vec2(cell) + 0.5) / LUMA_A_E_size);
    float r1 = 1.0e30; int s1 = -1; vec4 k1 = vec4(0.0);
    if (m.z > 0.5)
        for (int s = 0; s < 4; s++) {
            vec4 k = imageLoad(PLAT_K_BA_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0) continue;
            if (k.z < r1) { r1 = k.z; s1 = s; k1 = k; }
        }
    float r2 = 1.0e30, j2 = 1.0e30; int s2 = -1; vec4 k2 = vec4(0.0);
    if (s1 >= 0)
        for (int s = 0; s < 4; s++) {
            if (s == s1) continue;
            vec4 k = imageLoad(PLAT_K_BA_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0 || length(k.xy - k1.xy) <= 2.0) continue;
            if (k.z < r2 || (k.z == r2 && k.w < j2)) { r2 = k.z; j2 = k.w; s2 = s; k2 = k; }
        }
    vec4 n = vec4(m.xy, s1 >= 0 ? 1.0 : 0.0, s2 >= 0 ? 1.0 : 0.0);
    vec4 a = vec4(k1.xy, k2.xy);
    if (n.z < 0.5 || (which == 2 && n.w < 0.5)) return vec4(0.0);   // inactive, or no second candidate: never read
    vec2 d0 = which == 0 ? n.xy : which == 1 ? a.xy : a.zw;
    vec2 b0 = vec2(real * 8 - 4);
    float blk[256];
    for (int k = 0; k < 256; k++) blk[k] = pr_lum_a_ba(b0 + vec2(float(k % 16), float(k / 16)));
    vec2 best = d0; float bc = 1.0e30;
    for (int dx = -2; dx <= 2; dx++) {
        vec2 d = d0 + 0.5 * vec2(float(dx), float(dy));
        float c = 0.0;
        for (int k = 0; k < 256; k++) c += abs(blk[k] - pr_lum_b_ba(b0 + vec2(float(k % 16), float(k / 16)) + d));
        if (c < bc) { bc = c; best = d; }
    }
    imageStore(PLAT_F_BA_ST, t, vec4(best, bc, 1.0));
    return vec4(0.0);
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x) * 15;
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND LUMA_A_E
//!BIND PLAT_M
//!BIND PLAT_K_AB_ST
//!BIND PLAT_FD
//!BIND PLAT_F_AB_ST
//!BIND PLAT_R_AB_ST
//!BIND PLAT_K_BA_ST
//!BIND PLAT_F_BA_ST
//!BIND PLAT_R_BA_ST
//!SAVE PLAT_R
//!WIDTH HOOKED.w 8 / 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [print] the decision (AB and BA, fused): the pick only if it beats the flow and the best of a different basin by 1/255
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_m_ab(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_m_ba(vec2 uv) { return PLAT_M_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_fd_ab(vec2 uv) { return PLAT_FD_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_fd_ba(vec2 uv) { return PLAT_FD_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 hook_ab() {
    ivec2 cell = ivec2(pl_frag);
    if (!pair_changed) return imageLoad(PLAT_R_AB_ST, cell);
    vec4 result = vec4(0.0);
    // the two offered, chosen alike in the refine and decision passes: the best by the rank pass's SAD (the earlier
    // slot wins ties), and the best of a different basin, more than 2 px away (the lower menu index wins ties)
    vec4 m = plat_m_ab((vec2(cell) + 0.5) / LUMA_A_E_size);
    float r1 = 1.0e30; int s1 = -1; vec4 k1 = vec4(0.0);
    if (m.z > 0.5)
        for (int s = 0; s < 4; s++) {
            vec4 k = imageLoad(PLAT_K_AB_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0) continue;
            if (k.z < r1) { r1 = k.z; s1 = s; k1 = k; }
        }
    float r2 = 1.0e30, j2 = 1.0e30; int s2 = -1; vec4 k2 = vec4(0.0);
    if (s1 >= 0)
        for (int s = 0; s < 4; s++) {
            if (s == s1) continue;
            vec4 k = imageLoad(PLAT_K_AB_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0 || length(k.xy - k1.xy) <= 2.0) continue;
            if (k.z < r2 || (k.z == r2 && k.w < j2)) { r2 = k.z; j2 = k.w; s2 = s; k2 = k; }
        }
    vec4 n = vec4(m.xy, s1 >= 0 ? 1.0 : 0.0, s2 >= 0 ? 1.0 : 0.0);
    vec4 a = vec4(k1.xy, k2.xy);
    if (n.z > 0.5) {
        vec2 sc_v[3];
        float sc_c[3];
        int nsc = 0;
        for (int which = 0; which < 3; which++) {
            if (which == 2 && n.w < 0.5) continue;
            vec2 best = vec2(0.0); float bc = 1.0e30;
            for (int r = 0; r < 5; r++) {                      // rows in order: the first minimum wins ties
                vec4 f = imageLoad(PLAT_F_AB_ST, ivec2(cell.x * 15 + which * 5 + r, cell.y));
                if (f.z < bc) { bc = f.z; best = f.xy; }
            }
            sc_v[nsc] = best; sc_c[nsc] = bc / 256.0; nsc++;
        }
        int ib = 0;
        for (int k = 1; k < nsc; k++) if (sc_c[k] < sc_c[ib]) ib = k;
        bool ok = sc_c[ib] <= sc_c[0] - 0.0040;
        float rival = 1.0e30;
        for (int k = 0; k < nsc; k++)
            if (k != ib && length(sc_v[k] - sc_v[ib]) > 2.0) rival = min(rival, sc_c[k]);
        ok = ok && sc_c[ib] <= rival - 0.0040;
        if (ok) result = vec4(sc_v[ib], 1.0, 0.0);
    }
    imageStore(PLAT_R_AB_ST, cell, result);
    return result;
}
vec4 hook_ba() {
    ivec2 cell = ivec2(pl_frag);
    if (!pair_changed) return imageLoad(PLAT_R_BA_ST, cell);
    vec4 result = vec4(0.0);
    // the two offered, chosen alike in the refine and decision passes: the best by the rank pass's SAD (the earlier
    // slot wins ties), and the best of a different basin, more than 2 px away (the lower menu index wins ties)
    vec4 m = plat_m_ba((vec2(cell) + 0.5) / LUMA_A_E_size);
    float r1 = 1.0e30; int s1 = -1; vec4 k1 = vec4(0.0);
    if (m.z > 0.5)
        for (int s = 0; s < 4; s++) {
            vec4 k = imageLoad(PLAT_K_BA_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0) continue;
            if (k.z < r1) { r1 = k.z; s1 = s; k1 = k; }
        }
    float r2 = 1.0e30, j2 = 1.0e30; int s2 = -1; vec4 k2 = vec4(0.0);
    if (s1 >= 0)
        for (int s = 0; s < 4; s++) {
            if (s == s1) continue;
            vec4 k = imageLoad(PLAT_K_BA_ST, ivec2(cell.x * 4 + s, cell.y));
            if (k.w < 0.0 || length(k.xy - k1.xy) <= 2.0) continue;
            if (k.z < r2 || (k.z == r2 && k.w < j2)) { r2 = k.z; j2 = k.w; s2 = s; k2 = k; }
        }
    vec4 n = vec4(m.xy, s1 >= 0 ? 1.0 : 0.0, s2 >= 0 ? 1.0 : 0.0);
    vec4 a = vec4(k1.xy, k2.xy);
    if (n.z > 0.5) {
        vec2 sc_v[3];
        float sc_c[3];
        int nsc = 0;
        for (int which = 0; which < 3; which++) {
            if (which == 2 && n.w < 0.5) continue;
            vec2 best = vec2(0.0); float bc = 1.0e30;
            for (int r = 0; r < 5; r++) {                      // rows in order: the first minimum wins ties
                vec4 f = imageLoad(PLAT_F_BA_ST, ivec2(cell.x * 15 + which * 5 + r, cell.y));
                if (f.z < bc) { bc = f.z; best = f.xy; }
            }
            sc_v[nsc] = best; sc_c[nsc] = bc / 256.0; nsc++;
        }
        int ib = 0;
        for (int k = 1; k < nsc; k++) if (sc_c[k] < sc_c[ib]) ib = k;
        bool ok = sc_c[ib] <= sc_c[0] - 0.0040;
        float rival = 1.0e30;
        for (int k = 0; k < nsc; k++)
            if (k != ib && length(sc_v[k] - sc_v[ib]) > 2.0) rival = min(rival, sc_c[k]);
        ok = ok && sc_c[ib] <= rival - 0.0040;
        if (ok) result = vec4(sc_v[ib], 1.0, 0.0);
    }
    imageStore(PLAT_R_BA_ST, cell, result);
    return result;
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x);
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!BIND FLOW_Q_AB
//!BIND LUMA_A_E
//!BIND PLAT_G
//!BIND PLAT_SN
//!BIND PLAT_R
//!BIND PLAT_P_AB_ST
//!BIND FLOW_Q_BA
//!BIND PLAT_P_BA_ST
//!SAVE PLAT_P
//!WIDTH HOOKED.w 8 / 2 *
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [print] the borrowing (AB and BA, fused): over the budget, an opened cell off the grid tries its grid neighbours' lattice steps
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec2 pl_frag;                                              // this direction's own texel (the half's coordinate)
vec4 plat_g_ab(vec2 uv) { return PLAT_G_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_g_ba(vec2 uv) { return PLAT_G_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_sn_ab(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_sn_ba(vec2 uv) { return PLAT_SN_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 plat_r_ab(vec2 uv) { return PLAT_R_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 plat_r_ba(vec2 uv) { return PLAT_R_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
float pp_lum_a_ab(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
float pp_lum_b_ab(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
vec4 hook_ab() {
    ivec2 cell = ivec2(pl_frag);
    if (!pair_changed) return imageLoad(PLAT_P_AB_ST, cell);
    vec2 uv = (vec2(cell) + 0.5) / LUMA_A_E_size;
    int stride = int(ceil(sqrt(max(plat_sn_ab(vec2(0.5)).x / 4000.0, 1.0))));
    bool ongrid = cell.x % stride == 0 && cell.y % stride == 0;
    vec4 result = ongrid ? plat_r_ab((vec2(cell / stride) + 0.5) / LUMA_A_E_size) : vec4(0.0);   // compact index
    if (stride > 1 && (cell.x % stride != 0 || cell.y % stride != 0) && plat_g_ab(uv).x > 0.5) {
        vec2 w = FLOW_Q_AB_tex(uv).xy * 4.0;
        vec2 b0 = vec2(cell * 8 - 4);
        float blk[256];
        for (int k = 0; k < 256; k++) blk[k] = pp_lum_a_ab(b0 + vec2(float(k % 16), float(k / 16)));
        // the candidates: w plus the lattice step of each corner of this cell's stride block that made a pick
        ivec2 a0 = (cell / stride) * stride;
        ivec2 en = ivec2(LUMA_A_E_size);
        vec2 cand[4];
        float cheap[4];
        int nc = 0;
        for (int q = 0; q < 4; q++) {
            ivec2 a = a0 + stride * ivec2(q % 2, q / 2);
            if (a.x >= en.x || a.y >= en.y) continue;
            vec2 ua = (vec2(a) + 0.5) / LUMA_A_E_size;
            vec4 ra = plat_r_ab((vec2(a / stride) + 0.5) / LUMA_A_E_size);   // its decision, by compact index
            if (ra.z < 0.5) continue;
            vec2 c = w + (ra.xy - FLOW_Q_AB_tex(ua).xy * 4.0);
            if (length(c - w) <= 1.5) continue;
            bool dup = false;
            for (int j = 0; j < nc; j++) if (length(c - cand[j]) < 1.0) dup = true;
            if (dup) continue;
            float cc = 0.0;                                   // ranked cheaply: 4 x 4 samples, at the candidate itself
            for (int k = 0; k < 16; k++) {
                int kk = (k / 4) * 64 + (k % 4) * 4;
                cc += abs(blk[kk] - pp_lum_b_ab(b0 + vec2(float(kk % 16), float(kk / 16)) + c));
            }
            cand[nc] = c; cheap[nc] = cc; nc++;
        }
        if (nc > 0) {
            int i1 = 0;
            for (int j = 1; j < nc; j++) if (cheap[j] < cheap[i1]) i1 = j;
            int i2 = -1;
            for (int j = 0; j < nc; j++) if (j != i1 && length(cand[j] - cand[i1]) > 2.0 && (i2 < 0 || cheap[j] < cheap[i2])) i2 = j;
            // the full SAD within +-0.5 px for the flow, the best borrowed step and a different basin's best
            vec2 bv[3]; float bcst[3];
            for (int which = 0; which < 3; which++) {
                if (which == 2 && i2 < 0) { bcst[2] = 1.0e30; bv[2] = w; continue; }
                vec2 d0 = which == 0 ? w : which == 1 ? cand[i1] : cand[i2];
                float bc = 1.0e30; vec2 best = d0;
                for (int dy = -1; dy <= 1; dy++)
                    for (int dx = -1; dx <= 1; dx++) {
                        vec2 d = d0 + 0.5 * vec2(float(dx), float(dy));
                        float c = 0.0;
                        for (int k = 0; k < 256; k++) c += abs(blk[k] - pp_lum_b_ab(b0 + vec2(float(k % 16), float(k / 16)) + d));
                        if (c < bc) { bc = c; best = d; }
                    }
                bv[which] = best; bcst[which] = bc / 256.0;
            }
            if (bcst[1] <= bcst[0] - 0.0040 && bcst[1] <= bcst[2] - 0.0040) result = vec4(bv[1], 1.0, 0.0);
        }
    }
    imageStore(PLAT_P_AB_ST, cell, result);
    return result;
}
float pp_lum_a_ba(vec2 p) { return gg_b(dot(NEXT_tex((p + 0.5) * NEXT_pt).rgb, vec3(0.299, 0.587, 0.114))); }
float pp_lum_b_ba(vec2 p) { return dot(HOOKED_tex((p + 0.5) * HOOKED_pt).rgb, vec3(0.299, 0.587, 0.114)); }
vec4 hook_ba() {
    ivec2 cell = ivec2(pl_frag);
    if (!pair_changed) return imageLoad(PLAT_P_BA_ST, cell);
    vec2 uv = (vec2(cell) + 0.5) / LUMA_A_E_size;
    int stride = int(ceil(sqrt(max(plat_sn_ba(vec2(0.5)).x / 4000.0, 1.0))));
    bool ongrid = cell.x % stride == 0 && cell.y % stride == 0;
    vec4 result = ongrid ? plat_r_ba((vec2(cell / stride) + 0.5) / LUMA_A_E_size) : vec4(0.0);   // compact index
    if (stride > 1 && (cell.x % stride != 0 || cell.y % stride != 0) && plat_g_ba(uv).x > 0.5) {
        vec2 w = FLOW_Q_BA_tex(uv).xy * 4.0;
        vec2 b0 = vec2(cell * 8 - 4);
        float blk[256];
        for (int k = 0; k < 256; k++) blk[k] = pp_lum_a_ba(b0 + vec2(float(k % 16), float(k / 16)));
        // the candidates: w plus the lattice step of each corner of this cell's stride block that made a pick
        ivec2 a0 = (cell / stride) * stride;
        ivec2 en = ivec2(LUMA_A_E_size);
        vec2 cand[4];
        float cheap[4];
        int nc = 0;
        for (int q = 0; q < 4; q++) {
            ivec2 a = a0 + stride * ivec2(q % 2, q / 2);
            if (a.x >= en.x || a.y >= en.y) continue;
            vec2 ua = (vec2(a) + 0.5) / LUMA_A_E_size;
            vec4 ra = plat_r_ba((vec2(a / stride) + 0.5) / LUMA_A_E_size);   // its decision, by compact index
            if (ra.z < 0.5) continue;
            vec2 c = w + (ra.xy - FLOW_Q_BA_tex(ua).xy * 4.0);
            if (length(c - w) <= 1.5) continue;
            bool dup = false;
            for (int j = 0; j < nc; j++) if (length(c - cand[j]) < 1.0) dup = true;
            if (dup) continue;
            float cc = 0.0;                                   // ranked cheaply: 4 x 4 samples, at the candidate itself
            for (int k = 0; k < 16; k++) {
                int kk = (k / 4) * 64 + (k % 4) * 4;
                cc += abs(blk[kk] - pp_lum_b_ba(b0 + vec2(float(kk % 16), float(kk / 16)) + c));
            }
            cand[nc] = c; cheap[nc] = cc; nc++;
        }
        if (nc > 0) {
            int i1 = 0;
            for (int j = 1; j < nc; j++) if (cheap[j] < cheap[i1]) i1 = j;
            int i2 = -1;
            for (int j = 0; j < nc; j++) if (j != i1 && length(cand[j] - cand[i1]) > 2.0 && (i2 < 0 || cheap[j] < cheap[i2])) i2 = j;
            // the full SAD within +-0.5 px for the flow, the best borrowed step and a different basin's best
            vec2 bv[3]; float bcst[3];
            for (int which = 0; which < 3; which++) {
                if (which == 2 && i2 < 0) { bcst[2] = 1.0e30; bv[2] = w; continue; }
                vec2 d0 = which == 0 ? w : which == 1 ? cand[i1] : cand[i2];
                float bc = 1.0e30; vec2 best = d0;
                for (int dy = -1; dy <= 1; dy++)
                    for (int dx = -1; dx <= 1; dx++) {
                        vec2 d = d0 + 0.5 * vec2(float(dx), float(dy));
                        float c = 0.0;
                        for (int k = 0; k < 256; k++) c += abs(blk[k] - pp_lum_b_ba(b0 + vec2(float(k % 16), float(k / 16)) + d));
                        if (c < bc) { bc = c; best = d; }
                    }
                bv[which] = best; bcst[which] = bc / 256.0;
            }
            if (bcst[1] <= bcst[0] - 0.0040 && bcst[1] <= bcst[2] - 0.0040) result = vec4(bv[1], 1.0, 0.0);
        }
    }
    imageStore(PLAT_P_BA_ST, cell, result);
    return result;
}
vec4 hook() {
    int w1 = int(LUMA_A_E_size.x);
    if (gl_FragCoord.x < float(w1)) { pl_frag = gl_FragCoord.xy; return hook_ab(); }
    pl_frag = gl_FragCoord.xy - vec2(float(w1), 0.0);
    return hook_ba();
}

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND LUMA_A_E
//!BIND PLAT_P
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [print] apply (AB): each cell's two by two quarter texels take its re-scored vector
vec4 plat_p_ab(vec2 uv) { return PLAT_P_tex(vec2(uv.x * 0.5, uv.y)); }
vec4 hook() {
    vec2 h = FLOW_Q_AB_tex(FLOW_Q_AB_pos).xy;
    ivec2 cell = ivec2(gl_FragCoord.xy) / 2;
    vec4 r = plat_p_ab((vec2(cell) + 0.5) / LUMA_A_E_size);
    return vec4(r.z > 0.5 ? r.xy * 0.25 : h, 0.0, 0.0);
}
//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!BIND LUMA_A_E
//!BIND PLAT_P
//!SAVE FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [print] apply (BA): each cell's two by two quarter texels take its re-scored vector
vec4 plat_p_ba(vec2 uv) { return PLAT_P_tex(vec2(uv.x * 0.5 + 0.5, uv.y)); }
vec4 hook() {
    vec2 h = FLOW_Q_BA_tex(FLOW_Q_BA_pos).xy;
    ivec2 cell = ivec2(gl_FragCoord.xy) / 2;
    vec4 r = plat_p_ba((vec2(cell) + 0.5) / LUMA_A_E_size);
    return vec4(r.z > 0.5 ? r.xy * 0.25 : h, 0.0, 0.0);
}
//#if FAR_ADOPT
//!HOOK FRAME_MIX
//!BIND HOOKED
//!SAVE LUMA_A_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [bi] downsample frame A to half res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//!BIND GLOBAL_GAIN
//!SAVE LUMA_B_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [bi] downsample frame B to half res (luma)
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }  // GLOBAL_GAIN
vec4 hook() {
    return vec4(gg_b(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114))), 0, 0, 0);
}

//!TEXTURE FAV_AB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_AB_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_AB_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FAV_AB_ST
//!BIND FAV_AB_ST2
//!BIND FAV_AB_ST3
//!BIND BM_AB_ST
//!BIND LUMA_A_E
//!BIND FLOW_Q_AB
//!SAVE FAV_AB
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [far] the vectors most far texels hold around each 1/8 cell (AB)
// FAR_ADOPT. Polls the quarter-res field at 32 far offsets (6 to 96 quarter texels, 8 directions), one vote each,
// plus two votes for the previous pair's final field there; vectors within 1.5 quarter texels pool.
// Out: the four most voted vectors (quarter texels; two here, two in ST2) and their votes (ST3).
const float FA_E2Q = 2.0;      // quarter texels per 1/8 texel (the levels keep this ratio at every scale)
const int FA_NO = 32;
const ivec2 FA_O[FA_NO] = ivec2[FA_NO](ivec2(6, 0), ivec2(-6, 0), ivec2(0, 6), ivec2(0, -6), ivec2(6, 6), ivec2(-6, -6), ivec2(6, -6), ivec2(-6, 6), ivec2(16, 0), ivec2(-16, 0), ivec2(0, 16), ivec2(0, -16), ivec2(16, 16), ivec2(-16, -16), ivec2(16, -16), ivec2(-16, 16), ivec2(40, 0), ivec2(-40, 0), ivec2(0, 40), ivec2(0, -40), ivec2(40, 40), ivec2(-40, -40), ivec2(40, -40), ivec2(-40, 40), ivec2(96, 0), ivec2(-96, 0), ivec2(0, 96), ivec2(0, -96), ivec2(96, 96), ivec2(-96, -96), ivec2(96, -96), ivec2(-96, 96));
vec2 cv[8]; float cn[8]; int nc = 0;
void fa_add(vec2 v, float w) {
    for (int m = 0; m < nc; m++) if (length(v - cv[m]) < 1.5) { cn[m] += w; return; }
    if (nc < 8) { cv[nc] = v; cn[nc] = w; nc++; }
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FAV_AB_ST, coord);
    vec2 uv = (floor(LUMA_A_E_pos * FLOW_Q_AB_size) + 0.5) / FLOW_Q_AB_size;
    for (int k = 0; k < FA_NO; k++) {
        vec2 q = uv + vec2(FA_O[k]) * FLOW_Q_AB_pt;
        if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
        fa_add(FLOW_Q_AB_tex(q).xy, 1.0);
        // the previous pair's final A -> B field at q (BRANCH_MEMORY's store, 1/8 texels): 2 votes
        vec4 mm = imageLoad(BM_AB_ST, ivec2(q * LUMA_A_E_size));
        if (mm.z > 0.5) fa_add(mm.xy * FA_E2Q, 2.0);
    }
    vec2 b[4]; float n[4];
    for (int r = 0; r < 4; r++) {
        int m1 = 0;
        for (int m = 1; m < nc; m++) if (cn[m] > cn[m1]) m1 = m;
        b[r] = cv[m1]; n[r] = nc > 0 ? max(cn[m1], 0.0) : 0.0; cn[m1] = -1.0;
    }
    vec4 a = vec4(b[0], b[1]);
    imageStore(FAV_AB_ST, coord, a);
    imageStore(FAV_AB_ST2, coord, vec4(b[2], b[3]));
    imageStore(FAV_AB_ST3, coord, vec4(n[0], n[1], n[2], n[3]));
    return a;
}

//!TEXTURE FA_AB_0_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FA_AB_0_ST
//!BIND FAV_AB_ST2
//!BIND FAV_AB_ST3
//!BIND FAV_AB
//!BIND FLOW_Q_AB
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [far] a badly matched quarter texel takes a far texel's vector that matches better (AB, pass 1)
// FAR_ADOPT. v in quarter texels. The cost: mean absolute luma difference of 25 taps on a 24 px square at half res.
const float FA_Q2H = 2.0;      // half-res texels per quarter texel (the levels keep this ratio at every scale)
const float FA_TAP = 2.0;      // half-res texels between taps
const int FA_NT = 25;
const ivec2 FA_T[FA_NT] = ivec2[FA_NT](ivec2(-3, -3), ivec2(-1, -3), ivec2(1, -3), ivec2(3, -3), ivec2(-2, -2), ivec2(0, -2), ivec2(2, -2), ivec2(-3, -1), ivec2(-1, -1), ivec2(1, -1), ivec2(3, -1), ivec2(-2, 0), ivec2(0, 0), ivec2(2, 0), ivec2(-3, 1), ivec2(-1, 1), ivec2(1, 1), ivec2(3, 1), ivec2(-2, 2), ivec2(0, 2), ivec2(2, 2), ivec2(-3, 3), ivec2(-1, 3), ivec2(1, 3), ivec2(3, 3));
// The texel's own 25 taps are the same for every candidate (every call passes this texel's uv): fa_load() reads
// them once at the top of the pass and the cost takes them as an argument. A re-rounding of the old cost (the
// compiler rounds the two forms' sample positions alike or not): withheld real frames level (+0.002 dB, 19 clips).
void fa_load(vec2 uv, out float own[FA_NT]) {
    for (int k = 0; k < FA_NT; k++) own[k] = LUMA_A_H_tex(uv + vec2(FA_T[k]) * FA_TAP * LUMA_A_H_pt).r;
}
float fa_cost(vec2 uv, vec2 v, float own[FA_NT]) {
    vec2 d = v * FA_Q2H * LUMA_A_H_pt;
    float s = 0.0;
    for (int k = 0; k < FA_NT; k++) {
        vec2 o = vec2(FA_T[k]) * FA_TAP * LUMA_A_H_pt;
        s += abs(own[k] - LUMA_B_H_tex(uv + d + o).r);
    }
    return s / float(FA_NT);
}
const ivec2 FA_DIR[8] = ivec2[8](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1), ivec2(1, 1), ivec2(-1, -1), ivec2(1, -1), ivec2(-1, 1));
vec2 fa_refine(vec2 uv, vec2 v, inout float c, float own[FA_NT]) {      // 4-neighbour steps of 1, 1/2, 1/4 quarter texel (4, 2, 1 px)
    for (int st = 0; st < 3; st++) {
        vec2 b0 = v; float s = st == 0 ? 1.0 : st == 1 ? 0.5 : 0.25;
        for (int k = 0; k < 4; k++) {
            vec2 w = b0 + vec2(FA_DIR[k]) * s;
            float cw = fa_cost(uv, w, own);
            if (cw < c) { c = cw; v = w; }
        }
    }
    return v;
}
vec4 hook() {
    ivec2 coord = ivec2(FLOW_Q_AB_pos * FLOW_Q_AB_size);
    if (!pair_changed)
        return imageLoad(FA_AB_0_ST, coord);
    vec2 uv = FLOW_Q_AB_pos;
    float own[FA_NT]; fa_load(uv, own);
    vec2 v0 = FLOW_Q_AB_tex(uv).xy;
    vec2 outv = v0;
    vec2 ec = (floor(uv * FAV_AB_size) + 0.5) / FAV_AB_size;
    ivec2 ei = ivec2(uv * FAV_AB_size);
    vec4 f1 = FAV_AB_tex(ec), f2 = imageLoad(FAV_AB_ST2, ei), fn = imageLoad(FAV_AB_ST3, ei);
    vec2 rawv[4] = vec2[4](f1.xy, f1.zw, f2.xy, f2.zw);
    vec2 cv[8]; float cn[8]; int nc = 0; float n0 = 0.0;
    for (int m = 0; m < 4; m++) {
        if (fn[m] <= 0.0) continue;
        if (length(rawv[m] - v0) < 1.5) { n0 += fn[m]; continue; }
        cv[nc] = rawv[m]; cn[nc] = fn[m]; nc++;
    }
    float c0 = fa_cost(uv, v0, own);
    bool want = c0 >= 4.0 / 255.0;                       // badly matched
    bool lat = nc > 0 && cn[0] >= 8.0 && cn[0] > n0;    // or the far majority holds another vector
    if (want)                            // its near neighbours' vectors too (a small object's motion has few far votes)
        for (int r = 0; r < 2 && nc < 8; r++)
            for (int k = 0; k < 8 && nc < 8; k++) {
                vec2 q = uv + vec2(FA_DIR[k] * (r == 0 ? 6 : 16)) * FLOW_Q_AB_pt;
                if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
                vec2 v = FLOW_Q_AB_tex(q).xy;
                bool fresh = length(v - v0) >= 1.5;
                for (int m = 0; m < nc && fresh; m++) fresh = length(v - cv[m]) >= 1.5;
                if (fresh) { cv[nc] = v; cn[nc] = 1.0; nc++; }
            }
    if (nc > 0 && (want || lat)) {
        float rc[8]; float lo = c0, hi = c0;
        bool done = false;
        rc[0] = fa_cost(uv, cv[0], own);
        if (want) {
            for (int m = 0; m < nc; m++) { if (m > 0) rc[m] = fa_cost(uv, cv[m], own); lo = min(lo, rc[m]); hi = max(hi, rc[m]); }
            want = hi > 1.0 * lo + 1.0 / 255.0;            // a flat patch matches everything alike: nothing to choose
        }
        float c0r = c0; vec2 v0r = v0;
        if (want) {
            int k1 = 0, k2 = -1;                   // the best two raw matches, and the far majority (the first)
            for (int m = 1; m < nc; m++) { if (rc[m] < rc[k1]) { k2 = k1; k1 = m; } else if (k2 < 0 || rc[m] < rc[k2]) k2 = m; }
            // the texel's own vector, refined the same way, is what the others must beat
            v0r = fa_refine(uv, v0, c0r, own);
            float cb = 1.0e9; int kb = -1; vec2 rv[8];
            for (int m = 0; m < nc; m++) {
                rv[m] = cv[m];
                if (m == 0 || m == k1 || m == k2) rv[m] = fa_refine(uv, cv[m], rc[m], own);
                if (rc[m] < cb) { cb = rc[m]; kb = m; }
            }
            if (c0r < 0.5 * c0) outv = v0r;
            // among the near-best, the vector most of the far texels hold
            float nb = cn[kb]; int kk = kb;
            for (int m = 0; m < nc; m++)
                if (rc[m] <= cb * (1.0 + 0.5) + 1.0 / 255.0 && cn[m] > nb) { nb = cn[m]; kk = m; }
            cb = rc[kk];
            bool maj = nb >= 8.0;           // held by most of the far texels: a smaller margin is enough
            if (cb < (maj ? 0.95 : 0.5) * c0r && c0r - cb > (maj ? 0.5 : 1.0) * 0.5 / 255.0) { outv = rv[kk]; done = true; }
        }
        // a lattice: two separate basins (the midpoint matches worse) that match alike; take the most voted, cv[0]
        if (!done && lat && length(cv[0] - outv) >= 1.5) {
            float co = want ? c0r : c0, cm = rc[0];
            vec2 vo = want ? v0r : v0, vm = cv[0];
            // above 4 x + 8/255, plainly no match (an ordinary moving object): nothing to refine
            if (cm <= co * 4.0 + 8.0 / 255.0) {
                if (!want) vm = fa_refine(uv, vm, cm, own);
                if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0) {
                    if (!want) vo = fa_refine(uv, vo, co, own);
                    if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0 && length(vm - vo) >= 1.5
                        && fa_cost(uv, 0.5 * (vo + vm), own) > 1.5 * max(co, cm) + 1.0 / 255.0) outv = vm;
                }
            }
        }
    }
    vec4 result = vec4(outv, 0.0, 0.0);
    imageStore(FA_AB_0_ST, coord, result);
    return result;
}

//!TEXTURE FAV_BA_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_BA_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_BA_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FAV_BA_ST
//!BIND FAV_BA_ST2
//!BIND FAV_BA_ST3
//!BIND BM_AB_ST
//!BIND LUMA_A_E
//!BIND FLOW_Q_BA
//!SAVE FAV_BA
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [far] the vectors most far texels hold around each 1/8 cell (BA)
// FAR_ADOPT. Polls the quarter-res field at 32 far offsets (6 to 96 quarter texels, 8 directions), one vote each,
// plus two votes for the previous pair's final field there; vectors within 1.5 quarter texels pool.
// Out: the four most voted vectors (quarter texels; two here, two in ST2) and their votes (ST3).
const float FA_E2Q = 2.0;      // quarter texels per 1/8 texel (the levels keep this ratio at every scale)
const int FA_NO = 32;
const ivec2 FA_O[FA_NO] = ivec2[FA_NO](ivec2(6, 0), ivec2(-6, 0), ivec2(0, 6), ivec2(0, -6), ivec2(6, 6), ivec2(-6, -6), ivec2(6, -6), ivec2(-6, 6), ivec2(16, 0), ivec2(-16, 0), ivec2(0, 16), ivec2(0, -16), ivec2(16, 16), ivec2(-16, -16), ivec2(16, -16), ivec2(-16, 16), ivec2(40, 0), ivec2(-40, 0), ivec2(0, 40), ivec2(0, -40), ivec2(40, 40), ivec2(-40, -40), ivec2(40, -40), ivec2(-40, 40), ivec2(96, 0), ivec2(-96, 0), ivec2(0, 96), ivec2(0, -96), ivec2(96, 96), ivec2(-96, -96), ivec2(96, -96), ivec2(-96, 96));
vec2 cv[8]; float cn[8]; int nc = 0;
void fa_add(vec2 v, float w) {
    for (int m = 0; m < nc; m++) if (length(v - cv[m]) < 1.5) { cn[m] += w; return; }
    if (nc < 8) { cv[nc] = v; cn[nc] = w; nc++; }
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FAV_BA_ST, coord);
    vec2 uv = (floor(LUMA_A_E_pos * FLOW_Q_BA_size) + 0.5) / FLOW_Q_BA_size;
    for (int k = 0; k < FA_NO; k++) {
        vec2 q = uv + vec2(FA_O[k]) * FLOW_Q_BA_pt;
        if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
        fa_add(FLOW_Q_BA_tex(q).xy, 1.0);
        // the previous pair's final A -> B field at q, negated for B -> A (BRANCH_MEMORY's store, 1/8 texels): 2 votes
        vec4 mm = imageLoad(BM_AB_ST, ivec2(q * LUMA_A_E_size));
        if (mm.z > 0.5) fa_add(-mm.xy * FA_E2Q, 2.0);
    }
    vec2 b[4]; float n[4];
    for (int r = 0; r < 4; r++) {
        int m1 = 0;
        for (int m = 1; m < nc; m++) if (cn[m] > cn[m1]) m1 = m;
        b[r] = cv[m1]; n[r] = nc > 0 ? max(cn[m1], 0.0) : 0.0; cn[m1] = -1.0;
    }
    vec4 a = vec4(b[0], b[1]);
    imageStore(FAV_BA_ST, coord, a);
    imageStore(FAV_BA_ST2, coord, vec4(b[2], b[3]));
    imageStore(FAV_BA_ST3, coord, vec4(n[0], n[1], n[2], n[3]));
    return a;
}

//!TEXTURE FA_BA_0_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FA_BA_0_ST
//!BIND FAV_BA_ST2
//!BIND FAV_BA_ST3
//!BIND FAV_BA
//!BIND FLOW_Q_BA
//!BIND LUMA_B_H
//!BIND LUMA_A_H
//!SAVE FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [far] a badly matched quarter texel takes a far texel's vector that matches better (BA, pass 1)
// FAR_ADOPT. v in quarter texels. The cost: mean absolute luma difference of 25 taps on a 24 px square at half res.
const float FA_Q2H = 2.0;      // half-res texels per quarter texel (the levels keep this ratio at every scale)
const float FA_TAP = 2.0;      // half-res texels between taps
const int FA_NT = 25;
const ivec2 FA_T[FA_NT] = ivec2[FA_NT](ivec2(-3, -3), ivec2(-1, -3), ivec2(1, -3), ivec2(3, -3), ivec2(-2, -2), ivec2(0, -2), ivec2(2, -2), ivec2(-3, -1), ivec2(-1, -1), ivec2(1, -1), ivec2(3, -1), ivec2(-2, 0), ivec2(0, 0), ivec2(2, 0), ivec2(-3, 1), ivec2(-1, 1), ivec2(1, 1), ivec2(3, 1), ivec2(-2, 2), ivec2(0, 2), ivec2(2, 2), ivec2(-3, 3), ivec2(-1, 3), ivec2(1, 3), ivec2(3, 3));
// The texel's own 25 taps are the same for every candidate (every call passes this texel's uv): fa_load() reads
// them once at the top of the pass and the cost takes them as an argument. A re-rounding of the old cost (the
// compiler rounds the two forms' sample positions alike or not): withheld real frames level (+0.002 dB, 19 clips).
void fa_load(vec2 uv, out float own[FA_NT]) {
    for (int k = 0; k < FA_NT; k++) own[k] = LUMA_B_H_tex(uv + vec2(FA_T[k]) * FA_TAP * LUMA_B_H_pt).r;
}
float fa_cost(vec2 uv, vec2 v, float own[FA_NT]) {
    vec2 d = v * FA_Q2H * LUMA_B_H_pt;
    float s = 0.0;
    for (int k = 0; k < FA_NT; k++) {
        vec2 o = vec2(FA_T[k]) * FA_TAP * LUMA_B_H_pt;
        s += abs(own[k] - LUMA_A_H_tex(uv + d + o).r);
    }
    return s / float(FA_NT);
}
const ivec2 FA_DIR[8] = ivec2[8](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1), ivec2(1, 1), ivec2(-1, -1), ivec2(1, -1), ivec2(-1, 1));
vec2 fa_refine(vec2 uv, vec2 v, inout float c, float own[FA_NT]) {      // 4-neighbour steps of 1, 1/2, 1/4 quarter texel (4, 2, 1 px)
    for (int st = 0; st < 3; st++) {
        vec2 b0 = v; float s = st == 0 ? 1.0 : st == 1 ? 0.5 : 0.25;
        for (int k = 0; k < 4; k++) {
            vec2 w = b0 + vec2(FA_DIR[k]) * s;
            float cw = fa_cost(uv, w, own);
            if (cw < c) { c = cw; v = w; }
        }
    }
    return v;
}
vec4 hook() {
    ivec2 coord = ivec2(FLOW_Q_BA_pos * FLOW_Q_BA_size);
    if (!pair_changed)
        return imageLoad(FA_BA_0_ST, coord);
    vec2 uv = FLOW_Q_BA_pos;
    float own[FA_NT]; fa_load(uv, own);
    vec2 v0 = FLOW_Q_BA_tex(uv).xy;
    vec2 outv = v0;
    vec2 ec = (floor(uv * FAV_BA_size) + 0.5) / FAV_BA_size;
    ivec2 ei = ivec2(uv * FAV_BA_size);
    vec4 f1 = FAV_BA_tex(ec), f2 = imageLoad(FAV_BA_ST2, ei), fn = imageLoad(FAV_BA_ST3, ei);
    vec2 rawv[4] = vec2[4](f1.xy, f1.zw, f2.xy, f2.zw);
    vec2 cv[8]; float cn[8]; int nc = 0; float n0 = 0.0;
    for (int m = 0; m < 4; m++) {
        if (fn[m] <= 0.0) continue;
        if (length(rawv[m] - v0) < 1.5) { n0 += fn[m]; continue; }
        cv[nc] = rawv[m]; cn[nc] = fn[m]; nc++;
    }
    float c0 = fa_cost(uv, v0, own);
    bool want = c0 >= 4.0 / 255.0;                       // badly matched
    bool lat = nc > 0 && cn[0] >= 8.0 && cn[0] > n0;    // or the far majority holds another vector
    if (want)                            // its near neighbours' vectors too (a small object's motion has few far votes)
        for (int r = 0; r < 2 && nc < 8; r++)
            for (int k = 0; k < 8 && nc < 8; k++) {
                vec2 q = uv + vec2(FA_DIR[k] * (r == 0 ? 6 : 16)) * FLOW_Q_BA_pt;
                if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
                vec2 v = FLOW_Q_BA_tex(q).xy;
                bool fresh = length(v - v0) >= 1.5;
                for (int m = 0; m < nc && fresh; m++) fresh = length(v - cv[m]) >= 1.5;
                if (fresh) { cv[nc] = v; cn[nc] = 1.0; nc++; }
            }
    if (nc > 0 && (want || lat)) {
        float rc[8]; float lo = c0, hi = c0;
        bool done = false;
        rc[0] = fa_cost(uv, cv[0], own);
        if (want) {
            for (int m = 0; m < nc; m++) { if (m > 0) rc[m] = fa_cost(uv, cv[m], own); lo = min(lo, rc[m]); hi = max(hi, rc[m]); }
            want = hi > 1.0 * lo + 1.0 / 255.0;            // a flat patch matches everything alike: nothing to choose
        }
        float c0r = c0; vec2 v0r = v0;
        if (want) {
            int k1 = 0, k2 = -1;                   // the best two raw matches, and the far majority (the first)
            for (int m = 1; m < nc; m++) { if (rc[m] < rc[k1]) { k2 = k1; k1 = m; } else if (k2 < 0 || rc[m] < rc[k2]) k2 = m; }
            // the texel's own vector, refined the same way, is what the others must beat
            v0r = fa_refine(uv, v0, c0r, own);
            float cb = 1.0e9; int kb = -1; vec2 rv[8];
            for (int m = 0; m < nc; m++) {
                rv[m] = cv[m];
                if (m == 0 || m == k1 || m == k2) rv[m] = fa_refine(uv, cv[m], rc[m], own);
                if (rc[m] < cb) { cb = rc[m]; kb = m; }
            }
            if (c0r < 0.5 * c0) outv = v0r;
            // among the near-best, the vector most of the far texels hold
            float nb = cn[kb]; int kk = kb;
            for (int m = 0; m < nc; m++)
                if (rc[m] <= cb * (1.0 + 0.5) + 1.0 / 255.0 && cn[m] > nb) { nb = cn[m]; kk = m; }
            cb = rc[kk];
            bool maj = nb >= 8.0;           // held by most of the far texels: a smaller margin is enough
            if (cb < (maj ? 0.95 : 0.5) * c0r && c0r - cb > (maj ? 0.5 : 1.0) * 0.5 / 255.0) { outv = rv[kk]; done = true; }
        }
        // a lattice: two separate basins (the midpoint matches worse) that match alike; take the most voted, cv[0]
        if (!done && lat && length(cv[0] - outv) >= 1.5) {
            float co = want ? c0r : c0, cm = rc[0];
            vec2 vo = want ? v0r : v0, vm = cv[0];
            // above 4 x + 8/255, plainly no match (an ordinary moving object): nothing to refine
            if (cm <= co * 4.0 + 8.0 / 255.0) {
                if (!want) vm = fa_refine(uv, vm, cm, own);
                if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0) {
                    if (!want) vo = fa_refine(uv, vo, co, own);
                    if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0 && length(vm - vo) >= 1.5
                        && fa_cost(uv, 0.5 * (vo + vm), own) > 1.5 * max(co, cm) + 1.0 / 255.0) outv = vm;
                }
            }
        }
    }
    vec4 result = vec4(outv, 0.0, 0.0);
    imageStore(FA_BA_0_ST, coord, result);
    return result;
}

//#endif
//#if WARP_VOTE
//!HOOK FRAME_MIX
//!BIND FLOW_Q_BA
//!SAVE WV_FLOW_Q_BA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [vote] frame B's opinion for the final warp: the quarter-resolution B -> A field before the variational passes
vec4 hook() {
    return vec4(FLOW_Q_BA_tex(FLOW_Q_BA_pos).xy, 0.0, 0.0);
}

//#if ONE_SIDED
//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!SAVE OS_QA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [one] the A -> B field before the variational passes
vec4 hook() { return vec4(FLOW_Q_AB_tex(FLOW_Q_AB_pos).xy, 0.0, 0.0); }

//!HOOK FRAME_MIX
//!BIND HOOKED
//!SAVE OS_CA
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [one] frame A's colour at quarter res (4 x 4 box)
const float OS_BOX_PX = 1.0;
vec4 hook() {
    vec2 uv = HOOKED_pos; vec2 d = OS_BOX_PX * HOOKED_pt;
    return 0.25 * (HOOKED_tex(uv + vec2(-d.x, -d.y)) + HOOKED_tex(uv + vec2(d.x, -d.y)) + HOOKED_tex(uv + vec2(-d.x, d.y)) + HOOKED_tex(uv + vec2(d.x, d.y)));
}

//!HOOK FRAME_MIX
//!BIND NEXT
//!SAVE OS_CB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [one] frame B's colour at quarter res (4 x 4 box)
const float OS_BOX_PX = 1.0;
vec4 hook() {
    vec2 uv = NEXT_pos; vec2 d = OS_BOX_PX * NEXT_pt;
    return 0.25 * (NEXT_tex(uv + vec2(-d.x, -d.y)) + NEXT_tex(uv + vec2(d.x, -d.y)) + NEXT_tex(uv + vec2(-d.x, d.y)) + NEXT_tex(uv + vec2(d.x, d.y)));
}

//!TEXTURE OS_U_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND OS_U_ST
//!BIND OS_QA
//!BIND WV_FLOW_Q_BA
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!SAVE OS_U
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [one] the quarter texels of each frame the other does not answer (AB in .r, BA in .g)
// ONE_SIDED. Vectors in quarter texels. A texel is unanswered when the other field, read where its vector lands,
// does not point back (to within max(1, 8 % of the vector's larger component)), when its vector leaves the frame,
// or when it matches badly (13-tap mean difference > 10/255).
const float OS_Q2H = 2.0;      // half-res texels per quarter texel (the levels keep this ratio at every scale)
float os_cost_ab(vec2 uv, vec2 v) {
    vec2 d = v * OS_Q2H * LUMA_A_H_pt; float s = 0.0;
    for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
        if ((i + j) % 2 != 0) continue;
        vec2 o = vec2(float(i), float(j)) * OS_Q2H * LUMA_A_H_pt;
        s += abs(LUMA_A_H_tex(uv + o).r - LUMA_B_H_tex(uv + d + o).r);
    }
    return s / 13.0;
}
float os_cost_ba(vec2 uv, vec2 v) {
    vec2 d = v * OS_Q2H * LUMA_A_H_pt; float s = 0.0;
    for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
        if ((i + j) % 2 != 0) continue;
        vec2 o = vec2(float(i), float(j)) * OS_Q2H * LUMA_A_H_pt;
        s += abs(LUMA_B_H_tex(uv + o).r - LUMA_A_H_tex(uv + d + o).r);
    }
    return s / 13.0;
}
vec2 os_near(vec2 uv, vec2 size) { return (floor(clamp(uv, vec2(0.0), vec2(0.99999)) * size) + 0.5) / size; }
vec4 hook() {
    ivec2 coord = ivec2(OS_QA_pos * OS_QA_size);
    if (!pair_changed)
        return imageLoad(OS_U_ST, coord);
    vec2 uv = OS_QA_pos;
    vec2 f = OS_QA_tex(uv).xy, g = WV_FLOW_Q_BA_tex(uv).xy;
    vec2 ta = uv + f * OS_QA_pt, tb = uv + g * OS_QA_pt;
    vec2 ea = abs(f + WV_FLOW_Q_BA_tex(os_near(ta, OS_QA_size)).xy), eb = abs(g + OS_QA_tex(os_near(tb, OS_QA_size)).xy);
    bool ua = max(ea.x, ea.y) > max(1.0, 0.08 * max(abs(f.x), abs(f.y))) || any(lessThan(ta, vec2(0.0))) || any(greaterThan(ta, vec2(1.0)));
    bool ub = max(eb.x, eb.y) > max(1.0, 0.08 * max(abs(g.x), abs(g.y))) || any(lessThan(tb, vec2(0.0))) || any(greaterThan(tb, vec2(1.0)));
    if (!ua) ua = os_cost_ab(uv, f) > 10.0 / 255.0;
    if (!ub) ub = os_cost_ba(uv, g) > 10.0 / 255.0;
    vec4 r = vec4(ua ? 1.0 : 0.0, ub ? 1.0 : 0.0, 0.0, 0.0);
    imageStore(OS_U_ST, coord, r);
    return r;
}

//!TEXTURE OS_H_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE OS_A_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND OS_A_ST
//!BIND OS_H_ST
//!BIND OS_QA
//!BIND OS_U
//!BIND OS_CA
//!SAVE OS_A
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [one] frame A's unanswered texels filled (by the previous pair)
// ONE_SIDED: an unanswered texel takes the vector the answered texels around it (56 offsets out to 32 quarter
// texels, weight exp(-distance / 16)) mostly hold; votes within 1 quarter texel pool. Each vote is weighted by its
// agreement with the previous pair's B -> A field at this texel, sign flipped (OS_H_ST: this frame A was that
// pair's frame B), or by colour likeness where that field is missing.
const int OS_N = 56;
const ivec3 OS_O[OS_N] = ivec3[OS_N](ivec3(2, 0, 2), ivec3(1, 1, 2), ivec3(0, 2, 2), ivec3(-1, 1, 2), ivec3(-2, 0, 2), ivec3(-1, -1, 2), ivec3(0, -2, 2), ivec3(1, -1, 2), ivec3(4, 2, 4), ivec3(2, 4, 4), ivec3(-2, 4, 4), ivec3(-4, 2, 4), ivec3(-4, -2, 4), ivec3(-2, -4, 4), ivec3(2, -4, 4), ivec3(4, -2, 4), ivec3(7, 0, 7), ivec3(5, 5, 7), ivec3(0, 7, 7), ivec3(-5, 5, 7), ivec3(-7, 0, 7), ivec3(-5, -5, 7), ivec3(0, -7, 7), ivec3(5, -5, 7), ivec3(10, 4, 11), ivec3(4, 10, 11), ivec3(-4, 10, 11), ivec3(-10, 4, 11), ivec3(-10, -4, 11), ivec3(-4, -10, 11), ivec3(4, -10, 11), ivec3(10, -4, 11), ivec3(16, 0, 16), ivec3(11, 11, 16), ivec3(0, 16, 16), ivec3(-11, 11, 16), ivec3(-16, 0, 16), ivec3(-11, -11, 16), ivec3(0, -16, 16), ivec3(11, -11, 16), ivec3(21, 9, 23), ivec3(9, 21, 23), ivec3(-9, 21, 23), ivec3(-21, 9, 23), ivec3(-21, -9, 23), ivec3(-9, -21, 23), ivec3(9, -21, 23), ivec3(21, -9, 23), ivec3(32, 0, 32), ivec3(23, 23, 32), ivec3(0, 32, 32), ivec3(-23, 23, 32), ivec3(-32, 0, 32), ivec3(-23, -23, 32), ivec3(0, -32, 32), ivec3(23, -23, 32));
vec4 hook() {
    ivec2 coord = ivec2(OS_QA_pos * OS_QA_size);
    if (!pair_changed)
        return imageLoad(OS_A_ST, coord);
    vec2 uv = OS_QA_pos;
    vec2 f = OS_QA_tex(uv).xy;
    vec4 res = vec4(f, 0.0, 0.0);
    if (OS_U_tex(uv).r > 0.5) {
        res.z = 1.0;
        vec3 c0 = OS_CA_tex(uv).rgb;
        vec4 h = imageLoad(OS_H_ST, coord);
        vec2 cv[10]; float cw[10], cm[10]; int nc = 0;
        for (int k = 0; k < OS_N; k++) {
            vec2 q = uv + vec2(OS_O[k].xy) * OS_QA_pt;
            if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
            if (OS_U_tex(q).r > 0.5) continue;
            vec2 v = OS_QA_tex(q).xy;
            vec3 dc = abs(OS_CA_tex(q).rgb - c0);
            float w = exp(-(dc.r + dc.g + dc.b) / 3.0 * 25.5);
            if (h.z > 0.5) { vec2 dh = abs(v + h.xy); w = exp(-max(dh.x, dh.y) / 1.5) + 1.0e-4 * w; }
            w *= exp(-float(OS_O[k].z) / 16.0);
            int m = 0;
            for (; m < nc; m++) if (length(v - cv[m]) < 1.0) break;
            if (m < nc) { cw[m] += w; if (w > cm[m]) { cm[m] = w; cv[m] = v; } }
            else if (nc < 10) { cv[nc] = v; cw[nc] = w; cm[nc] = w; nc++; }
        }
        float bw = 0.0;
        for (int m = 0; m < nc; m++) if (cw[m] > bw) { bw = cw[m]; res.xy = cv[m]; }
    }
    imageStore(OS_A_ST, coord, res);
    return res;
}

//!TEXTURE OS_B_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND OS_B_ST
//!BIND WV_FLOW_Q_BA
//!BIND OS_U
//!BIND OS_CB
//!SAVE OS_B
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [one] frame B's unanswered texels filled (by colour)
// ONE_SIDED: frame B's unanswered texels, by the same vote as frame A's, weighted by colour likeness only.
const int OS_N = 56;
const ivec3 OS_O[OS_N] = ivec3[OS_N](ivec3(2, 0, 2), ivec3(1, 1, 2), ivec3(0, 2, 2), ivec3(-1, 1, 2), ivec3(-2, 0, 2), ivec3(-1, -1, 2), ivec3(0, -2, 2), ivec3(1, -1, 2), ivec3(4, 2, 4), ivec3(2, 4, 4), ivec3(-2, 4, 4), ivec3(-4, 2, 4), ivec3(-4, -2, 4), ivec3(-2, -4, 4), ivec3(2, -4, 4), ivec3(4, -2, 4), ivec3(7, 0, 7), ivec3(5, 5, 7), ivec3(0, 7, 7), ivec3(-5, 5, 7), ivec3(-7, 0, 7), ivec3(-5, -5, 7), ivec3(0, -7, 7), ivec3(5, -5, 7), ivec3(10, 4, 11), ivec3(4, 10, 11), ivec3(-4, 10, 11), ivec3(-10, 4, 11), ivec3(-10, -4, 11), ivec3(-4, -10, 11), ivec3(4, -10, 11), ivec3(10, -4, 11), ivec3(16, 0, 16), ivec3(11, 11, 16), ivec3(0, 16, 16), ivec3(-11, 11, 16), ivec3(-16, 0, 16), ivec3(-11, -11, 16), ivec3(0, -16, 16), ivec3(11, -11, 16), ivec3(21, 9, 23), ivec3(9, 21, 23), ivec3(-9, 21, 23), ivec3(-21, 9, 23), ivec3(-21, -9, 23), ivec3(-9, -21, 23), ivec3(9, -21, 23), ivec3(21, -9, 23), ivec3(32, 0, 32), ivec3(23, 23, 32), ivec3(0, 32, 32), ivec3(-23, 23, 32), ivec3(-32, 0, 32), ivec3(-23, -23, 32), ivec3(0, -32, 32), ivec3(23, -23, 32));
vec4 hook() {
    ivec2 coord = ivec2(WV_FLOW_Q_BA_pos * WV_FLOW_Q_BA_size);
    if (!pair_changed)
        return imageLoad(OS_B_ST, coord);
    vec2 uv = WV_FLOW_Q_BA_pos;
    vec2 f = WV_FLOW_Q_BA_tex(uv).xy;
    vec4 res = vec4(f, 0.0, 0.0);
    if (OS_U_tex(uv).g > 0.5) {
        res.z = 1.0;
        vec3 c0 = OS_CB_tex(uv).rgb;

        vec2 cv[10]; float cw[10], cm[10]; int nc = 0;
        for (int k = 0; k < OS_N; k++) {
            vec2 q = uv + vec2(OS_O[k].xy) * WV_FLOW_Q_BA_pt;
            if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
            if (OS_U_tex(q).g > 0.5) continue;
            vec2 v = WV_FLOW_Q_BA_tex(q).xy;
            vec3 dc = abs(OS_CB_tex(q).rgb - c0);
            float w = exp(-(dc.r + dc.g + dc.b) / 3.0 * 25.5);

            w *= exp(-float(OS_O[k].z) / 16.0);
            int m = 0;
            for (; m < nc; m++) if (length(v - cv[m]) < 1.0) break;
            if (m < nc) { cw[m] += w; if (w > cm[m]) { cm[m] = w; cv[m] = v; } }
            else if (nc < 10) { cv[nc] = v; cw[nc] = w; cm[nc] = w; nc++; }
        }
        float bw = 0.0;
        for (int m = 0; m < nc; m++) if (cw[m] > bw) { bw = cw[m]; res.xy = cv[m]; }
    }
    imageStore(OS_B_ST, coord, res);
    return res;
}

//#endif
//#endif
// ---------------------------------------------------------------------
// VARIATIONAL REFINEMENT at Q (4x downsampled), 8 iterations per direction: warped Horn-Schunck with edge-aware
// smoothness.
//
// Coherence enters the OBJECTIVE here rather than being imposed afterwards: each iteration jointly minimises
// brightness-constancy residual and deviation from the neighbourhood, so neighbouring texels constrain each other
// instead of each deciding alone. Linearising around the current flow (i.e. warping first) is what lets this handle
// motion larger than a pixel.
//
//   It    = B(x + f0) - A(x)
//   Ix,Iy = gradient of B at x + f0
//   favg  = edge-aware weighted mean of neighbouring flow
//   g     = favg - f0
//   rho   = Ix*g.x + Iy*g.y + It
//   f_new = favg - (Ix,Iy) * rho / (alpha^2 + Ix^2 + Iy^2)
//
// One texel of propagation per iteration means 32px of reach at this level, which is why the iterations are spread
// across the pyramid rather than concentrated at the finest level.
// ---------------------------------------------------------------------
//#repeat 8
//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [bi] variational Q A->B (iter {iter})
// One Horn-Schunck-style step (quarter texels): the luma-weighted mean of the 8 neighbours' flow (Gaussian in luma
// difference, sigma VAR_SIGMA_LUMA), corrected along B's gradient at the warped point; VAR_ALPHA weights smoothness.
const float VAR_ALPHA = 0.3;
const float VAR_SIGMA_LUMA = 0.08;
vec4 hook() {
    vec2 uv = FLOW_Q_AB_pos;
    vec2 f0 = FLOW_Q_AB_tex(uv).xy;
    vec2 pt = LUMA_A_Q_pt;

    float cl = LUMA_A_Q_tex(uv).r;
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * pt;
            float dl = LUMA_A_Q_tex(uv + o).r - cl;
            float ws = (x == 0 || y == 0) ? 1.0 : 0.70710678;
            float w = ws * exp(-(dl * dl) / (2.0 * VAR_SIGMA_LUMA * VAR_SIGMA_LUMA));
            vec2 nf = FLOW_Q_AB_tex(uv + o).xy;
            acc += nf * w;
            wsum += w;
        }
    }
    vec2 favg = wsum > 0.0001 ? acc / wsum : f0;

    vec2 wuv = uv + f0 * pt;
    float It = LUMA_B_Q_tex(wuv).r - LUMA_A_Q_tex(uv).r;
    float Ix = (LUMA_B_Q_tex(wuv + vec2(pt.x, 0.0)).r - LUMA_B_Q_tex(wuv - vec2(pt.x, 0.0)).r) * 0.5;
    float Iy = (LUMA_B_Q_tex(wuv + vec2(0.0, pt.y)).r - LUMA_B_Q_tex(wuv - vec2(0.0, pt.y)).r) * 0.5;

    vec2 g = favg - f0;
    float rho = Ix * g.x + Iy * g.y + It;
    float denom = VAR_ALPHA * VAR_ALPHA + Ix * Ix + Iy * Iy;
    return vec4(favg - vec2(Ix, Iy) * (rho / denom), 0.0, 0.0);
}
//#endrepeat
// ---------------------------------------------------------------------
// VECTOR MEDIAN at Q (4x downsampled), 2 passes per direction.
//
// The flow is medianed again at H later in this shader, but only 3x3 twice (about 5x5 of reach). That removes a stray
// texel, not the typical failure on flat-shaded animation: a small high-contrast feature (an eye, a mouth) is REDRAWN
// between source frames rather than moved, block matching finds a confident match to the wrong shape, and the result
// is a compact ISLAND of flow pointing somewhere the surrounding surface disagrees with.
//
// A 22 px island is 11 texels at H, so it out-votes a 5x5 kernel everywhere inside itself. The same island is 5.5
// texels at Q, 2.8 at E and 1.4 at S, where a 3x3 kernel removes it outright. Hence the reach principle: filter at
// the level where the kernel is large relative to the defect, which is also where it is cheapest.
//
// A median, not a blur: a genuine motion boundary is a CONTIGUOUS region, so most of its neighbours share its value
// and it survives the vote, while a false match is a local minority and does not. A blur would smear the boundary.
//
// A rejected vector is replaced by the neighbourhood consensus, so a redrawn feature travels with the surface it sits
// on and its change of shape resolves as a cross-fade in the right place: the right answer for content that has no
// correspondence to find.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [bi] vector median Q A->B (pass 1)
vec4 hook() {
    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_Q_AB_pt;
            v[n++] = FLOW_Q_AB_tex(FLOW_Q_AB_pos + o).xy;
        }
    }

    // Vector median: the candidate with the least total distance to the other eight. It is a joint choice over
    // (x,y), so unlike two scalar medians it never invents a vector no neighbour holds.
    //
    // TIE_MARGIN breaks near-ties deterministically, as in the coarse A->B search: where several candidates agree,
    // their totals are near-tied, and without a margin rounding would decide between two equal clusters that
    // disagree. The incumbent is the first candidate in scan order.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    return vec4(best, 0.0, 0.0);
}
//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [bi] vector median Q A->B (pass 2)
vec4 hook() {
    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_Q_AB_pt;
            v[n++] = FLOW_Q_AB_tex(FLOW_Q_AB_pos + o).xy;
        }
    }

    // The same vector median as pass 1 (TIE_MARGIN as there). A second pass extends its reach: one 3x3 median can be
    // out-voted by a small cluster of neighbours that agree on the same wrong vector.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    return vec4(best, 0.0, 0.0);
}
//#if FAR_ADOPT
//!TEXTURE FAV_AB2_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_AB2_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FAV_AB2_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FAV_AB2_ST
//!BIND FAV_AB2_ST2
//!BIND FAV_AB2_ST3
//!BIND BM_AB_ST
//!BIND LUMA_A_E
//!BIND FLOW_Q_AB
//!SAVE FAV_AB2
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [far] the vectors most far texels hold around each 1/8 cell (AB2)
// FAR_ADOPT, pass 1: around each 1/8 cell, a vote over the quarter-level A->B vectors at 32 far taps (8 directions
// at 6, 16, 40 and 96 quarter texels) and, at double weight, the previous pair's final field at those taps where
// BRANCH_MEMORY's store marks it valid. Vectors within 1.5 quarter texels share a bin (at most 8 bins).
// Out: the four most voted vectors (quarter texels; two here, two in ST2) and their votes (ST3).
const float FA_E2Q = 2.0;      // quarter texels per 1/8 texel (the levels keep this ratio at every scale)
const int FA_NO = 32;
const ivec2 FA_O[FA_NO] = ivec2[FA_NO](ivec2(6, 0), ivec2(-6, 0), ivec2(0, 6), ivec2(0, -6), ivec2(6, 6), ivec2(-6, -6), ivec2(6, -6), ivec2(-6, 6), ivec2(16, 0), ivec2(-16, 0), ivec2(0, 16), ivec2(0, -16), ivec2(16, 16), ivec2(-16, -16), ivec2(16, -16), ivec2(-16, 16), ivec2(40, 0), ivec2(-40, 0), ivec2(0, 40), ivec2(0, -40), ivec2(40, 40), ivec2(-40, -40), ivec2(40, -40), ivec2(-40, 40), ivec2(96, 0), ivec2(-96, 0), ivec2(0, 96), ivec2(0, -96), ivec2(96, 96), ivec2(-96, -96), ivec2(96, -96), ivec2(-96, 96));
vec2 cv[8]; float cn[8]; int nc = 0;
void fa_add(vec2 v, float w) {
    for (int m = 0; m < nc; m++) if (length(v - cv[m]) < 1.5) { cn[m] += w; return; }
    if (nc < 8) { cv[nc] = v; cn[nc] = w; nc++; }
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FAV_AB2_ST, coord);
    vec2 uv = (floor(LUMA_A_E_pos * FLOW_Q_AB_size) + 0.5) / FLOW_Q_AB_size;
    for (int k = 0; k < FA_NO; k++) {
        vec2 q = uv + vec2(FA_O[k]) * FLOW_Q_AB_pt;
        if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
        fa_add(FLOW_Q_AB_tex(q).xy, 1.0);
        // The previous pair's final field there (BRANCH_MEMORY's store, 1/8 texels; .z = 0 after a cut).
        vec4 mm = imageLoad(BM_AB_ST, ivec2(q * LUMA_A_E_size));
        if (mm.z > 0.5) fa_add(mm.xy * FA_E2Q, 2.0);
    }
    vec2 b[4]; float n[4];
    for (int r = 0; r < 4; r++) {
        int m1 = 0;
        for (int m = 1; m < nc; m++) if (cn[m] > cn[m1]) m1 = m;
        b[r] = cv[m1]; n[r] = nc > 0 ? max(cn[m1], 0.0) : 0.0; cn[m1] = -1.0;
    }
    vec4 a = vec4(b[0], b[1]);
    imageStore(FAV_AB2_ST, coord, a);
    imageStore(FAV_AB2_ST2, coord, vec4(b[2], b[3]));
    imageStore(FAV_AB2_ST3, coord, vec4(n[0], n[1], n[2], n[3]));
    return a;
}

//!TEXTURE FA_AB_1_ST
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FA_AB_1_ST
//!BIND FAV_AB2_ST2
//!BIND FAV_AB2_ST3
//!BIND FAV_AB2
//!BIND FLOW_Q_AB
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!SAVE FLOW_Q_AB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [far] a badly matched quarter texel takes a far texel's vector that matches better (AB, pass 2)
// FAR_ADOPT, pass 2: a quarter texel that matches badly, or whose far majority holds another vector, may take a
// candidate that matches better: pass 1's far vectors and, when it matches badly, its near neighbours' vectors.
// v in quarter texels. The cost: mean |A - B| over 25 taps on a 24 px square of the half-resolution lumas.
// A candidate must beat the texel's own vector after both are refined. On a lattice (two separate basins that
// match alike, with a worse match between them) the far majority's vector is taken.
const float FA_Q2H = 2.0;      // half-res texels per quarter texel (the levels keep this ratio at every scale)
const float FA_TAP = 2.0;      // half-res texels between taps
const int FA_NT = 25;
const ivec2 FA_T[FA_NT] = ivec2[FA_NT](ivec2(-3, -3), ivec2(-1, -3), ivec2(1, -3), ivec2(3, -3), ivec2(-2, -2), ivec2(0, -2), ivec2(2, -2), ivec2(-3, -1), ivec2(-1, -1), ivec2(1, -1), ivec2(3, -1), ivec2(-2, 0), ivec2(0, 0), ivec2(2, 0), ivec2(-3, 1), ivec2(-1, 1), ivec2(1, 1), ivec2(3, 1), ivec2(-2, 2), ivec2(0, 2), ivec2(2, 2), ivec2(-3, 3), ivec2(-1, 3), ivec2(1, 3), ivec2(3, 3));
// The texel's own 25 taps are the same for every candidate (every call passes this texel's uv): fa_load() reads
// them once at the top of the pass and the cost takes them as an argument. A re-rounding of the old cost (the
// compiler rounds the two forms' sample positions alike or not): withheld real frames level (+0.002 dB, 19 clips).
void fa_load(vec2 uv, out float own[FA_NT]) {
    for (int k = 0; k < FA_NT; k++) own[k] = LUMA_A_H_tex(uv + vec2(FA_T[k]) * FA_TAP * LUMA_A_H_pt).r;
}
float fa_cost(vec2 uv, vec2 v, float own[FA_NT]) {
    vec2 d = v * FA_Q2H * LUMA_A_H_pt;
    float s = 0.0;
    for (int k = 0; k < FA_NT; k++) {
        vec2 o = vec2(FA_T[k]) * FA_TAP * LUMA_A_H_pt;
        s += abs(own[k] - LUMA_B_H_tex(uv + d + o).r);
    }
    return s / float(FA_NT);
}
const ivec2 FA_DIR[8] = ivec2[8](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1), ivec2(1, 1), ivec2(-1, -1), ivec2(1, -1), ivec2(-1, 1));
vec2 fa_refine(vec2 uv, vec2 v, inout float c, float own[FA_NT]) {      // axis steps of 1, 1/2, 1/4 quarter texel (4, 2, 1 px)
    for (int st = 0; st < 3; st++) {
        vec2 b0 = v; float s = st == 0 ? 1.0 : st == 1 ? 0.5 : 0.25;
        for (int k = 0; k < 4; k++) {
            vec2 w = b0 + vec2(FA_DIR[k]) * s;
            float cw = fa_cost(uv, w, own);
            if (cw < c) { c = cw; v = w; }
        }
    }
    return v;
}
vec4 hook() {
    ivec2 coord = ivec2(FLOW_Q_AB_pos * FLOW_Q_AB_size);
    if (!pair_changed)
        return imageLoad(FA_AB_1_ST, coord);
    vec2 uv = FLOW_Q_AB_pos;
    float own[FA_NT]; fa_load(uv, own);
    vec2 v0 = FLOW_Q_AB_tex(uv).xy;
    vec2 outv = v0;
    vec2 ec = (floor(uv * FAV_AB2_size) + 0.5) / FAV_AB2_size;
    ivec2 ei = ivec2(uv * FAV_AB2_size);
    vec4 f1 = FAV_AB2_tex(ec), f2 = imageLoad(FAV_AB2_ST2, ei), fn = imageLoad(FAV_AB2_ST3, ei);
    vec2 rawv[4] = vec2[4](f1.xy, f1.zw, f2.xy, f2.zw);
    vec2 cv[8]; float cn[8]; int nc = 0; float n0 = 0.0;
    for (int m = 0; m < 4; m++) {
        if (fn[m] <= 0.0) continue;
        if (length(rawv[m] - v0) < 1.5) { n0 += fn[m]; continue; }
        cv[nc] = rawv[m]; cn[nc] = fn[m]; nc++;
    }
    float c0 = fa_cost(uv, v0, own);
    bool want = c0 >= 4.0 / 255.0;                       // badly matched
    bool lat = nc > 0 && cn[0] >= 8.0 && cn[0] > n0;    // or the far majority holds another vector
    if (want)  // a bad match also tries its near neighbours' vectors (a small object's motion has few far votes)
        for (int r = 0; r < 2 && nc < 8; r++)
            for (int k = 0; k < 8 && nc < 8; k++) {
                vec2 q = uv + vec2(FA_DIR[k] * (r == 0 ? 6 : 16)) * FLOW_Q_AB_pt;
                if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
                vec2 v = FLOW_Q_AB_tex(q).xy;
                bool fresh = length(v - v0) >= 1.5;
                for (int m = 0; m < nc && fresh; m++) fresh = length(v - cv[m]) >= 1.5;
                if (fresh) { cv[nc] = v; cn[nc] = 1.0; nc++; }
            }
    if (nc > 0 && (want || lat)) {
        float rc[8]; float lo = c0, hi = c0;
        bool done = false;
        rc[0] = fa_cost(uv, cv[0], own);
        if (want) {
            for (int m = 0; m < nc; m++) { if (m > 0) rc[m] = fa_cost(uv, cv[m], own); lo = min(lo, rc[m]); hi = max(hi, rc[m]); }
            want = hi > 1.0 * lo + 1.0 / 255.0;            // a flat patch matches everything alike: nothing to choose
        }
        float c0r = c0; vec2 v0r = v0;
        if (want) {
            int k1 = 0, k2 = -1;                   // the best two raw matches, and the far majority (the first)
            for (int m = 1; m < nc; m++) { if (rc[m] < rc[k1]) { k2 = k1; k1 = m; } else if (k2 < 0 || rc[m] < rc[k2]) k2 = m; }
            v0r = fa_refine(uv, v0, c0r, own);  // the texel's own vector, refined alike, is what the others must beat
            float cb = 1.0e9; int kb = -1; vec2 rv[8];
            for (int m = 0; m < nc; m++) {
                rv[m] = cv[m];
                if (m == 0 || m == k1 || m == k2) rv[m] = fa_refine(uv, cv[m], rc[m], own);
                if (rc[m] < cb) { cb = rc[m]; kb = m; }
            }
            if (c0r < 0.5 * c0) outv = v0r;
            // among the near-best, the vector most of the far texels hold
            float nb = cn[kb]; int kk = kb;
            for (int m = 0; m < nc; m++)
                if (rc[m] <= cb * (1.0 + 0.5) + 1.0 / 255.0 && cn[m] > nb) { nb = cn[m]; kk = m; }
            cb = rc[kk];
            bool maj = nb >= 8.0;           // held by most of the far texels: a smaller margin is enough
            if (cb < (maj ? 0.95 : 0.5) * c0r && c0r - cb > (maj ? 0.5 : 1.0) * 0.5 / 255.0) { outv = rv[kk]; done = true; }
        }
        // a lattice: two separate basins that match alike: the one most of the far texels hold (cv[0], the most voted)
        if (!done && lat && length(cv[0] - outv) >= 1.5) {
            float co = want ? c0r : c0, cm = rc[0];
            vec2 vo = want ? v0r : v0, vm = cv[0];
            if (cm <= co * 4.0 + 8.0 / 255.0) {                  // else plainly no match (an ordinary moving object)
                if (!want) vm = fa_refine(uv, vm, cm, own);
                if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0) {
                    if (!want) vo = fa_refine(uv, vo, co, own);
                    if (cm <= co * (1.0 + 0.5) + 1.0 / 255.0 && length(vm - vo) >= 1.5
                        && fa_cost(uv, 0.5 * (vo + vm), own) > 1.5 * max(co, cm) + 1.0 / 255.0) outv = vm;
                }
            }
        }
    }
    vec4 result = vec4(outv, 0.0, 0.0);
    imageStore(FA_AB_1_ST, coord, result);
    return result;
}

//#endif
//#endif
//#if !FAR_ADOPT
//!HOOK FRAME_MIX
//!BIND HOOKED
//!SAVE LUMA_A_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [bi] downsample frame A to half res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND NEXT
//#if PRODUCTION
//!BIND GLOBAL_GAIN
//#endif
//!SAVE LUMA_B_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [bi] downsample frame B to half res (luma)
//#if PRODUCTION
// B's luma mapped to A's: GLOBAL_GAIN holds the pair's fitted gain and offset (B = g A + b).
float gg_b(float l) { vec2 gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg; return (l - gg.y) / gg.x; }
//#endif
vec4 hook() {
//#if !PRODUCTION
    return vec4(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
//#else
    return vec4(gg_b(dot(NEXT_tex(NEXT_pos).rgb, vec3(0.299, 0.587, 0.114))), 0, 0, 0);
//#endif
}

//#endif
//!TEXTURE FLOW_H_AB_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_AB_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_AB
//!SAVE FLOW_H_AB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] refine flow A->B (half res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_Q_AB texel (4 full-res px),
// since a bilinear read would smear a motion boundary by about 4 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// 3x3 SADs at half res: A against A itself shifted by o (SUBPEL_SELFREF), and A against B.
float sad3x3_h_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_A_H_tex(uv + d).r - LUMA_A_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_A_H_tex(uv_a + o).r - LUMA_B_H_tex(uv_b + o).r);
        }
    }
    return s;
}

// This level has no low-contrast gate (the 1/16 level keeps its MIN_CONTRAST gate, 0.02, and explains it), so
// local_contrast_3x3_h() is not called.

float local_contrast_3x3_h(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_A_H_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_H_pos * LUMA_A_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_AB_CACHE, coord);

    vec2 uv_a = LUMA_A_H_pos;
    vec2 base_off = FLOW_Q_AB_tex(snap_texel(uv_a, FLOW_Q_AB_size)).xy * 2.0 * LUMA_A_H_pt;

    // Search radius (half-res texels) and step-length penalty, as at the 1/8 and 1/4 levels: the penalty favours
    // the seed on near-ties.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad3x3_h(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_H_pt;
            float cost = sad3x3_h(uv_a, uv_a + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT (SUBPEL_REFINE). The refine levels step whole texels of their own level around the seed
    // they are handed, so no search after the coarse one moves the flow by less than one texel of its level (2
    // full-res px here). The coarse search is fractional (it steps 0.75, 0.375, ..., 0.046875 of its texels), and the
    // refine levels pass that fraction down uncorrected. Nothing finer is measured: the sampled field between texels
    // is bilinear interpolation, smooth but carrying no information.
    //
    // That floor does not show in interpolation of fast motion but decides an acceleration field, a small residual
    // of two such flows that inherits it twice: below |a| ~ 0.5 px/interval^2 the readings lock to the resampling
    // lattice instead of tracking the truth.
    //
    // A fit through the SAD minimum and its two neighbours per axis recovers the sub-texel minimum, for four extra
    // SAD evaluations beside the search's 25 (see TWO FITS below). The shift is clamped to half a texel, the bracket
    // the fit was made in. Only at this, the finest level: the levels below a coarser one search whole texels around
    // its result, so a fraction fitted there would pass down uncorrected.
    //
    // Off in this shader: fractional flow makes the warp resample bilinearly where an integer half-res flow lands on
    // pixel centres, which costs up to ~0.7 dB on synthetic tests and buys nothing in a shader with no acceleration
    // field. The generated field shaders turn it on: there it makes the acceleration field about 5x more accurate.
//#if SUBPEL
    const int SUBPEL_REFINE = 1;
//#else
    const int SUBPEL_REFINE = 0;
//#endif

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
//#if SUBPEL
    const int SUBPEL_SELFREF = 1;
//#else
    const int SUBPEL_SELFREF = 0;
//#endif
    if (SUBPEL_REFINE != 0) {
        float c0  = sad3x3_h(uv_a, uv_a + best_off);
        vec2  ex  = vec2(LUMA_A_H_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_H_pt.y);
        float cxm = sad3x3_h(uv_a, uv_a + best_off - ex);
        float cxp = sad3x3_h(uv_a, uv_a + best_off + ex);
        float cym = sad3x3_h(uv_a, uv_a + best_off - ey);
        float cyp = sad3x3_h(uv_a, uv_a + best_off + ey);
        // TWO FITS, for two valley shapes. A parabola is the matched estimator for an SSD valley (quadratic near its
        // minimum); a well-matched SAD valley is piecewise linear, for which the matched estimator is the equiangular
        // fit, two lines of equal slope meeting at the vertex (Shimizu & Okutomi). The parabola's mismatch, called
        // peak locking in stereo and PIV, biases toward integer positions, worst at small fractions. The numerator is
        // shared; only the denominator differs:
        //
        //   parabola:    x0 = (c_m - c_p) / (2*(c_m - 2*c_0 + c_p))
        //   equiangular: x0 = (c_m - c_p) / (2*(max(c_m, c_p) - c_0))
        //
        // A non-positive denominator means a flat or non-convex neighbourhood: the integer result is kept.
        // SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad3x3_h_self(uv_a, -ex), sxp = sad3x3_h_self(uv_a, ex);
            float sym = sad3x3_h_self(uv_a, -ey), syp = sad3x3_h_self(uv_a, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_H_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_H_pt, 0.0, 0.0);
    imageStore(FLOW_H_AB_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_H_BA_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_BA_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_BA
//!SAVE FLOW_H_BA
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] refine flow B->A (half res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// As in the A->B pass with the frames swapped: B against B shifted (SUBPEL_SELFREF), and B against A.
float sad3x3_h2_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_B_H_tex(uv + d).r - LUMA_B_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_B_H_tex(uv_b + o).r - LUMA_A_H_tex(uv_a + o).r);
        }
    }
    return s;
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_h2() is not called.

float local_contrast_3x3_h2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_B_H_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_H_pos * LUMA_B_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_BA_CACHE, coord);

    vec2 uv_b = LUMA_B_H_pos;
    vec2 base_off = FLOW_Q_BA_tex(snap_texel(uv_b, FLOW_Q_BA_size)).xy * 2.0 * LUMA_A_H_pt;

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad3x3_h2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_H_pt;
            float cost = sad3x3_h2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT, SUBPEL_FIT and SUBPEL_SELFREF: as in the A->B pass above.
//#if SUBPEL
    const int SUBPEL_REFINE = 1;
//#else
    const int SUBPEL_REFINE = 0;
//#endif
    const int SUBPEL_FIT = 1;
//#if SUBPEL
    const int SUBPEL_SELFREF = 1;
//#else
    const int SUBPEL_SELFREF = 0;
//#endif
    if (SUBPEL_REFINE != 0) {
        float c0  = sad3x3_h2(uv_b, uv_b + best_off);
        vec2  ex  = vec2(LUMA_A_H_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_H_pt.y);
        float cxm = sad3x3_h2(uv_b, uv_b + best_off - ex);
        float cxp = sad3x3_h2(uv_b, uv_b + best_off + ex);
        float cym = sad3x3_h2(uv_b, uv_b + best_off - ey);
        float cyp = sad3x3_h2(uv_b, uv_b + best_off + ey);
        // See TWO FITS in the A->B pass above. SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad3x3_h2_self(uv_b, -ex), sxp = sad3x3_h2_self(uv_b, ex);
            float sym = sad3x3_h2_self(uv_b, -ey), syp = sad3x3_h2_self(uv_b, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_H_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_H_pt, 0.0, 0.0);
    imageStore(FLOW_H_BA_CACHE, coord, result);
    return result;
}

// ---------------------------------------------------------------------
//#if PRODUCTION
// VARIATIONAL REFINEMENT at half resolution, 4 iterations per direction: warped Horn-Schunck with edge-aware
// smoothness.
//
// Coherence is part of the objective, not imposed afterwards: each iteration jointly minimises the brightness-
// constancy residual and the deviation from the neighbourhood, so neighbouring texels constrain each other.
// Linearising around the current flow (warping first) lets it handle motion larger than a pixel.
//
//   It    = B(x + f0) - A(x)
//   Ix,Iy = gradient of B at x + f0
//   favg  = edge-aware weighted mean of neighbouring flow
//   g     = favg - f0
//   rho   = Ix*g.x + Iy*g.y + It
//   f_new = favg - (Ix,Iy) * rho / (alpha^2 + Ix^2 + Iy^2)
//
// VAR_ALPHA is alpha: the larger, the more the flow follows its neighbours rather than the data. VAR_SIGMA_LUMA
// is the luma difference over which a neighbour's weight falls off (Gaussian), so flow is not averaged across
// edges; diagonal neighbours weigh 1/sqrt(2).
//
// Each iteration propagates flow one texel, so this level's four reach 8 px; that is why the iterations are
// spread across the pyramid rather than concentrated at the finest level.
// ---------------------------------------------------------------------
//#repeat 4
//!HOOK FRAME_MIX
//!BIND FLOW_H_AB
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!SAVE FLOW_H_AB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] variational H A->B (iter {iter})
const float VAR_ALPHA = 0.3;
const float VAR_SIGMA_LUMA = 0.08;
vec4 hook() {
    vec2 uv = FLOW_H_AB_pos;
    vec2 f0 = FLOW_H_AB_tex(uv).xy;
    vec2 pt = LUMA_A_H_pt;

    float cl = LUMA_A_H_tex(uv).r;
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * pt;
            float dl = LUMA_A_H_tex(uv + o).r - cl;
            float ws = (x == 0 || y == 0) ? 1.0 : 0.70710678;
            float w = ws * exp(-(dl * dl) / (2.0 * VAR_SIGMA_LUMA * VAR_SIGMA_LUMA));
            vec2 nf = FLOW_H_AB_tex(uv + o).xy;
            acc += nf * w;
            wsum += w;
        }
    }
    vec2 favg = wsum > 0.0001 ? acc / wsum : f0;

    vec2 wuv = uv + f0 * pt;
    float It = LUMA_B_H_tex(wuv).r - LUMA_A_H_tex(uv).r;
    float Ix = (LUMA_B_H_tex(wuv + vec2(pt.x, 0.0)).r - LUMA_B_H_tex(wuv - vec2(pt.x, 0.0)).r) * 0.5;
    float Iy = (LUMA_B_H_tex(wuv + vec2(0.0, pt.y)).r - LUMA_B_H_tex(wuv - vec2(0.0, pt.y)).r) * 0.5;

    vec2 g = favg - f0;
    float rho = Ix * g.x + Iy * g.y + It;
    float denom = VAR_ALPHA * VAR_ALPHA + Ix * Ix + Iy * Iy;
    return vec4(favg - vec2(Ix, Iy) * (rho / denom), 0.0, 0.0);
}
//#endrepeat
// ---------------------------------------------------------------------
//#endif
// Vector median filter on both flow fields: rejects outlier vectors that disagree with their neighbourhood
// (typical of ambiguous content such as smoke or particles) while keeping real motion boundaries, which a blur
// would smear.
// ---------------------------------------------------------------------
// Pass 1 (both directions, one dispatch) feeds only pass 2, so it keeps no cache: when the pair is unchanged it
// writes zeros, which pass 2 never reads, and skips the 9 x 9 distance sums.
//!TEXTURE FLOW_H_BA_M1_ST
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!BIND FLOW_H_BA_M1_ST
//!SAVE FLOW_H_AB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] vector median filter on flow A->B (pass 1) [fused with its B->A twin: one dispatch]
// B->A pass 1, run inside the A->B pass's dispatch; its result goes to FLOW_H_BA_M1_ST.
void hook_ba() {
    if (!pair_changed)
        { imageStore(FLOW_H_BA_M1_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_BA_pt;
            v[n++] = FLOW_H_BA_tex(FLOW_H_BA_pos + o).xy;
        }
    }

    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    { imageStore(FLOW_H_BA_M1_ST, ivec2(gl_FragCoord.xy), vec4(best, 0.0, 0.0)); return; }
}

// A->B pass 1, after hook_ba() has run the B->A pass 1; saved to FLOW_H_AB for pass 2.
vec4 hook() {
    hook_ba();
    if (!pair_changed)
        return vec4(0.0);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_AB_pt;
            v[n++] = FLOW_H_AB_tex(FLOW_H_AB_pos + o).xy;
        }
    }

    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    return vec4(best, 0.0, 0.0);
}

// Pass 2: one 3x3 vector median can be out-voted by a small cluster of neighbours that agree with each other on
// the same wrong (but locally self-consistent) vector; a second pass extends its reach. Pass 2's result is what
// the final warp reads, so unlike pass 1 it keeps a persistent cache.
//!TEXTURE FLOW_H_AB_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_AB_MEDIAN_CACHE
//!BIND FLOW_H_AB
//!SAVE FLOW_H_AB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] vector median filter on flow A->B (pass 2)
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_AB_pos * FLOW_H_AB_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_AB_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_AB_pt;
            v[n++] = FLOW_H_AB_tex(FLOW_H_AB_pos + o).xy;
        }
    }

    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    vec4 result = vec4(best, 0.0, 0.0);
    imageStore(FLOW_H_AB_MEDIAN_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_H_BA_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_BA_MEDIAN_CACHE
//!BIND FLOW_H_BA_M1_ST
//!BIND FLOW_H_AB
//!SAVE FLOW_H_BA
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [bi] vector median filter on flow B->A (pass 2)
// B->A pass 2 reads pass 1's B->A result from FLOW_H_BA_M1_ST (the same grid as FLOW_H_AB).
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_AB_pos * FLOW_H_AB_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_BA_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_AB_pt;
//#if EDGE_CLAMP
            v[n++] = imageLoad(FLOW_H_BA_M1_ST, clamp(ivec2(floor((FLOW_H_AB_size) * (FLOW_H_AB_pos + o))), ivec2(0), ivec2(FLOW_H_AB_size) - 1)).xy;
//#else
            v[n++] = imageLoad(FLOW_H_BA_M1_ST, ivec2(floor((FLOW_H_AB_size) * (FLOW_H_AB_pos + o)))).xy;
//#endif
        }
    }

    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = 1e30;
    vec2 best = v[4];
    for (int i = 0; i < 9; i++) {
        float cost = 0.0;
        for (int j = 0; j < 9; j++)
            cost += length(v[i] - v[j]);
        if (cost < best_cost * (1.0 - TIE_MARGIN)) {
            best_cost = cost;
            best = v[i];
        }
    }

    vec4 result = vec4(best, 0.0, 0.0);
    imageStore(FLOW_H_BA_MEDIAN_CACHE, coord, result);
    return result;
}

// ---------------------------------------------------------------------
//#if PRODUCTION
// SUPPORT, the field's coherence: the share of each texel's 9 x 9 neighbours (half-res texels) whose final flow
// agrees with its own within 0.75 px. A periodic print matched a period out gives patches of wrong flow whose
// neighbours disagree; a moving texture's right flows agree. The final warp's coherence gate reads it.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND FLOW_H_AB
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!SAVE SUPPORT
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 3
//!DESC [bi] the field's support, and the frames' agreement unmoved (absolute, and relative to the flow's own match)
vec4 hook() {
    vec2 uv = FLOW_H_AB_pos;
    vec2 f0 = FLOW_H_AB_tex(uv).xy;
    const float tol = 0.750 * 0.5;          // px -> half-res texels
    float n = 0.0;
    for (int y = -4; y <= 4; y++) {
        for (int x = -4; x <= 4; x++) {
            vec2 f = FLOW_H_AB_tex(uv + vec2(float(x), float(y)) * FLOW_H_AB_pt).xy;
            n += (length(f - f0) < tol) ? 1.0 : 0.0;
        }
    }
    // The frames' agreement at zero offset, as a share of the local contrast: a fine print under a sub-pixel drift
    // agrees with itself unmoved (a tenth to a quarter of the contrast); an object edge that moved eight pixels does
    // not (the whole contrast across the band). Blending unwarped is only right where they agree. It is also taken
    // relative to the flow's own match: a periodic print a period out matches at zero as well as at its flow (the
    // two are the same match), while a random texture in motion matches at zero to a third of its contrast and at
    // its flow almost exactly. The absolute test alone cannot tell those two apart.
    float sad0 = 0.0, sadf = 0.0, lo = 1.0, hi = 0.0;
    vec2 fuv = f0 * LUMA_A_H_pt;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            float a = LUMA_A_H_tex(uv + o).r;
            sad0 += abs(a - LUMA_B_H_tex(uv + o).r);
            sadf += abs(a - LUMA_B_H_tex(uv + fuv + o).r);
            lo = min(lo, a); hi = max(hi, a);
        }
    }
    float c25 = 25.0 * max(hi - lo, 0.02);
    float ratio = sad0 / c25;                                   // the absolute agreement, a share of the contrast
    float rel = sad0 / (sadf + 0.10 * c25);           // and the relative one: under 1, zero matches as well as the flow
    return vec4(n / 81.0, ratio, rel, 0.0);
}

// ---------------------------------------------------------------------
//#endif
// Final passes: the scene-cut residual, WARP_VOTE, BRANCH_MEMORY and ONE_SIDED, then the motion-compensated warp
// and blend at full resolution. There is no occlusion fallback: see NO OCCLUSION FALLBACK below.
// ---------------------------------------------------------------------
//#if PRODUCTION
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND FLOW_H_AB
//!SAVE SCENE_RES
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 2
//!DESC [cut] the scene-cut statistic, motion-compensated: what the final flow leaves of the frames' difference (.r), and the difference unmoved (.g)
// Mean |A - B| luma over a 24 x 24 grid, along the final A->B flow (.r) and unmoved (.g). A pair whose difference
// the flow explains is motion, not a cut: the cut test needs .r over 0.3 of .g.
vec4 hook() {
    const int N = 24;
    float r = 0.0, d0 = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            float a = dot(HOOKED_tex(uv).rgb, vec3(0.299, 0.587, 0.114));
            vec2 f = FLOW_H_AB_tex(uv).xy * 2.0 * HOOKED_pt;          // half-level texels -> px -> uv
            r += abs(a - dot(NEXT_tex(uv + f).rgb, vec3(0.299, 0.587, 0.114)));
            d0 += abs(a - dot(NEXT_tex(uv).rgb, vec3(0.299, 0.587, 0.114)));
        }
    }
    return vec4(r / float(N * N), d0 / float(N * N), 0.0, 0.0);
}

//#if WARP_VOTE
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND NEXT
//!BIND FLOW_H_AB
//!BIND WV_FLOW_Q_BA
//!BIND GLOBAL_GAIN
//!SAVE WV_FLOW_F_AB_PICK
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 3
//!DESC [vote] the final warp's vote, scored at half resolution: the winning vector in px (.xy) and its weight (.z)
// WARP_VOTE: four candidate vectors per pixel: High's own (FLOW_H_AB), the quarter-level B->A vector reversed,
// High's vector re-read where it samples A, and the reversed vector re-read where it samples B. A candidate's
// bilateral cost compares the two endpoints it implies over 3 x 3 taps WV_STEP_PX apart; B's luma has the adopted
// global gain taken out (for matching only; the picture keeps B). The cheapest wins, weighted by how clearly it
// beats High's vector (WV_KAPPA, WV_EPS) and by whether frame A owns it.
const float WV_KAPPA = 0.5;         // a candidate must explain the frames at least twice as well as High's vector
const float WV_EPS = 2.0 / 255.0;   // and by more than this (the noise floor of a 3 x 3 mean absolute difference)
const float WV_SAME_PX = 0.5;         // px: a candidate this close to High's vector is High's vector
const float WV_STEP_PX = 3.0;         // px between the patch's taps: a 7 px footprint
float wv_cost(vec2 c, vec2 gg) {
    float acc = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 o = vec2(float(i), float(j)) * (WV_STEP_PX * HOOKED_pt);
            float a = dot(HOOKED_tex(HOOKED_pos + o - c * mix_t).rgb, vec3(0.299, 0.587, 0.114));
            float b = dot(NEXT_tex(NEXT_pos + o + c * (1.0 - mix_t)).rgb, vec3(0.299, 0.587, 0.114));
            acc += abs(a - (b - gg.y) / gg.x);
        }
    }
    return acc / 9.0;
}
vec4 hook() {
    // High's own vector, in uv. Named wv_c0, not flow_ab: tools anchor on flow_ab appearing only in the final pass.
    vec2 wv_c0 = FLOW_H_AB_tex(HOOKED_pos).xy * 2.0 * HOOKED_pt;
    if (mix_t < 0.01 || mix_t > 0.99) return vec4(wv_c0 / HOOKED_pt, 0.0, 0.0);   // on a source frame: nothing to draw
    vec2 wv_c1 = -WV_FLOW_Q_BA_tex(HOOKED_pos).xy * 4.0 * HOOKED_pt;
    vec2 wv_c2 = FLOW_H_AB_tex(HOOKED_pos - wv_c0 * mix_t).xy * 2.0 * HOOKED_pt;
    vec2 wv_c3 = -WV_FLOW_Q_BA_tex(HOOKED_pos + wv_c1 * (1.0 - mix_t)).xy * 4.0 * HOOKED_pt;
    float wv_d1 = length((wv_c1 - wv_c0) / HOOKED_pt), wv_d2 = length((wv_c2 - wv_c0) / HOOKED_pt),
          wv_d3 = length((wv_c3 - wv_c0) / HOOKED_pt);
    if (max(wv_d1, max(wv_d2, wv_d3)) <= WV_SAME_PX) return vec4(wv_c0 / HOOKED_pt, 0.0, 0.0);
    vec2 wv_gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg;
    float wv_k0 = wv_cost(wv_c0, wv_gg);
    float wv_best = wv_k0; vec2 wv_v = wv_c0;
    if (wv_d1 > WV_SAME_PX) { float k = wv_cost(wv_c1, wv_gg); if (k < wv_best) { wv_best = k; wv_v = wv_c1; } }
    if (wv_d2 > WV_SAME_PX) { float k = wv_cost(wv_c2, wv_gg); if (k < wv_best) { wv_best = k; wv_v = wv_c2; } }
    if (wv_d3 > WV_SAME_PX) { float k = wv_cost(wv_c3, wv_gg); if (k < wv_best) { wv_best = k; wv_v = wv_c3; } }
    float wv_w = (1.0 - smoothstep(0.5 * WV_KAPPA, WV_KAPPA, wv_best / max(wv_k0, 1.0e-6)))
               * smoothstep(WV_EPS, 2.0 * WV_EPS, wv_k0 - wv_best);
    // The winner must be owned by frame A: A's own flow where the winner samples A must lie nearer the winner than
    // halfway to High's vector.
    if (wv_w > 0.0) {
        vec2 wv_fa = FLOW_H_AB_tex(HOOKED_pos - wv_v * mix_t).xy * 2.0 * HOOKED_pt;
        float wv_tol = max(0.5 * length((wv_v - wv_c0) / HOOKED_pt), 1.0);
        wv_w *= 1.0 - smoothstep(0.5, 1.0, length((wv_fa - wv_v) / HOOKED_pt) / wv_tol);
    }
    return vec4(wv_v / HOOKED_pt, wv_w, 0.0);
}

//#endif
//#if BRANCH_MEMORY
//!HOOK FRAME_MIX
//!BIND FLOW_H_AB
//!BIND LUMA_A_E
//!BIND SCENE_DIFF
//!BIND SCENE_RES
//!BIND BM_AB_ST
//!SAVE BM_W
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [memory] the final A->B field at 1/8 res, kept for the next pair's 1/8 refines (BRANCH_MEMORY); cleared at a cut
// Stored with .z = 0 at a cut (the final warp's cut test), so the next pair ignores it.
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    vec2 cut_res = SCENE_RES_tex(vec2(0.5)).rg;
    bool cut = SCENE_DIFF_tex(vec2(0.5)).r > 0.125 && cut_res.r > 0.300 * cut_res.g;
    vec2 f = FLOW_H_AB_tex(LUMA_A_E_pos).xy * 0.25;      // half-res texels -> 1/8 texels
    imageStore(BM_AB_ST, coord, vec4(f, cut ? 0.0 : 1.0, 0.0));
    return vec4(0.0);
}

//#if ONE_SIDED
//!HOOK FRAME_MIX
//!BIND WV_FLOW_Q_BA
//!BIND OS_U
//!BIND SCENE_DIFF
//!BIND SCENE_RES
//!BIND OS_H_ST
//!SAVE OS_HW
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [one] the B -> A field kept for the next pair, whose frame A is this frame B; cleared at a cut
// Stored with .z = 1 only where it is usable: not at a cut (the final warp's cut test), and the B texel is one
// that A answers (OS_U .g).
vec4 hook() {
    if (!pair_changed) return vec4(0.0);
    ivec2 coord = ivec2(WV_FLOW_Q_BA_pos * WV_FLOW_Q_BA_size);
    vec2 cut_res = SCENE_RES_tex(vec2(0.5)).rg;
    bool cut = SCENE_DIFF_tex(vec2(0.5)).r > 0.125 && cut_res.r > 0.300 * cut_res.g;
    bool ok = !cut && OS_U_tex(WV_FLOW_Q_BA_pos).g < 0.5;
    imageStore(OS_H_ST, coord, vec4(WV_FLOW_Q_BA_tex(WV_FLOW_Q_BA_pos).xy, ok ? 1.0 : 0.0, 0.0));
    return vec4(0.0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND OS_CA
//!BIND OS_CB
//!BIND OS_A
//!BIND OS_B
//!BIND FLOW_H_AB
//!BIND WV_FLOW_F_AB_PICK
//!BIND GLOBAL_GAIN
//!BIND SCENE_RES
//!SAVE OS_D
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 4
//!DESC [one] each half-res pixel's vector and the frames that show it
// ONE_SIDED: per half-res pixel, the vector whose ends the filled fields (OS_A, OS_B) confirm, and which frames
// draw it. A field's .z > 0.5 marks a texel the other frame does not answer. Out: .xy the vector (px), .z frame A's
// weight, .w 1 = one frame alone, 0 = both, -1 = nothing confirmed.
const float OS_TOL_PX = 2.5;     // px: a field confirms a candidate within this (or 8% of its larger component)
const float OS_REL_PX = 8.0;     // px: an occluder moving less differently than this leaves no visible halo
const float OS_R1_PX = 16.0;     // px: the two rings of far candidates (4 directions each)
const float OS_R2_PX = 40.0;
const float OS_Q_PX = 4.0;      // px per quarter texel
const float OS_H_PX = 2.0;      // px per half-res texel
vec2 os_uv(vec2 px) { return px / HOOKED_size; }
vec2 os_near(vec2 uv, vec2 size) { return (floor(clamp(uv, vec2(0.0), vec2(0.99999)) * size) + 0.5) / size; }
vec3 os_fa(vec2 uv) { vec4 r = OS_A_tex(os_near(uv, OS_A_size)); return vec3(r.xy * OS_Q_PX, r.z); }      // px
vec3 os_fb(vec2 uv) { vec4 r = OS_B_tex(os_near(uv, OS_B_size)); return vec3(r.xy * OS_Q_PX, r.z); }
vec2 os_gg;
float os_d(vec2 a, vec2 b) {  // the two ends' quarter-res colours compared over 3 x 3 texels, B's global gain taken out
    float s = 0.0;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 o = vec2(float(i), float(j)) * OS_CA_pt;
        vec3 d = abs(OS_CA_tex(a + o).rgb - (OS_CB_tex(b + o).rgb - os_gg.y) / os_gg.x);
        s += dot(d, vec3(1.0 / 3.0));
    }
    return s / 9.0;
}
float bc; vec2 bv; float bw;  // the best candidate so far: cost, vector (px), frame A's weight
// Score candidate c (px) and keep the cheapest. Where both ends' fields confirm it, both frames draw it, at the
// cost of the ends' colour difference. Otherwise one frame draws it alone when its own end confirms it and is
// unanswered and the other end is hidden; that cost grows with the confirming field's error. Repeats of the best
// are skipped.
void os_try(vec2 c) {
    if (bc < 1.0e8 && length(c - bv) < 0.25) return;
    vec2 a = HOOKED_pos - os_uv(c * mix_t), b = HOOKED_pos + os_uv(c * (1.0 - mix_t));
    bool ia = all(greaterThanEqual(a, vec2(0.0))) && all(lessThanEqual(a, vec2(1.0)));
    bool ib = all(greaterThanEqual(b, vec2(0.0))) && all(lessThanEqual(b, vec2(1.0)));
    float tol = max(OS_TOL_PX, 0.08 * max(abs(c.x), abs(c.y)));
    vec3 oa = os_fa(a), ob = os_fb(b);
    vec2 xa = abs(oa.xy - c), xb = abs(ob.xy + c);
    float ea = max(xa.x, xa.y), eb = max(xb.x, xb.y);
    bool ua = oa.z > 0.5, ub = ob.z > 0.5;
    bool va = ia && ea < tol, vb = ib && eb < tol;
    float k = 1.0e9, w = 1.0 - mix_t;
    if (va && vb) k = os_d(a, b);
    else {
        // Hidden, not merely changed: at the other end, a surface the fields are sure of moving another way, or the
        // frame's edge.
        bool hb = !ib || (!ub && eb > max(2.0 * tol, OS_REL_PX)), ha = !ia || (!ua && ea > max(2.0 * tol, OS_REL_PX));
        if (va && ua && hb) { k = (5.0 + ea / tol) / 255.0; w = 1.0; }
        else if (vb && ub && ha) { k = (5.0 + eb / tol) / 255.0; w = 0.0; }
    }
    if (k < bc) { bc = k; bv = c; bw = w; }
}
vec4 hook() {
    if (mix_t < 0.01 || mix_t > 0.99) return vec4(0.0);
    // A pair the motion does not explain (a cut, caught or not): no occlusion can be read from it.
    if (SCENE_RES_tex(vec2(0.5)).r > 0.04) return vec4(0.0);
    vec2 p = HOOKED_pos;
    vec3 f0 = os_fa(p), g0 = os_fb(p);
    vec2 q0 = f0.xy, q1 = -g0.xy;
    bc = 1.0e9; bv = q0; bw = 1.0 - mix_t;
    os_gg = texelFetch(GLOBAL_GAIN_raw, ivec2(0), 0).rg;
    // what the final pass will draw here: if its own two samples agree there is no ghost, whatever the fields say
    vec2 base = FLOW_H_AB_tex(p).xy * OS_H_PX;
    { vec3 pk = WV_FLOW_F_AB_PICK_tex((floor(p * WV_FLOW_F_AB_PICK_size) + 0.5) / WV_FLOW_F_AB_PICK_size).xyz; if (pk.z > 0.5) base = pk.xy; }
    float kb = os_d(p - os_uv(base * mix_t), p + os_uv(base * (1.0 - mix_t)));
    if (kb < 14.0 / 255.0) return vec4(base, bw, 0.0);
    // the ordinary pixel: both frames name the same vector and neither end is unanswered
    {
        vec2 d = abs(q0 - q1);
        if (max(d.x, d.y) < max(OS_TOL_PX, 0.08 * max(abs(q0.x), abs(q0.y)))) {
            vec3 a = os_fa(p - os_uv(q0 * mix_t)), b = os_fb(p + os_uv(q0 * (1.0 - mix_t)));
            if (a.z < 0.5 && b.z < 0.5 && f0.z < 0.5 && g0.z < 0.5) return vec4(q0, bw, 0.0);
        }
    }
    os_try(q0); os_try(q1);
    vec2 c = q0;
    for (int k = 0; k < 2; k++) { c = os_fa(p - os_uv(c * mix_t)).xy; os_try(c); }
    c = q1;
    for (int k = 0; k < 2; k++) { c = -os_fb(p + os_uv(c * (1.0 - mix_t))).xy; os_try(c); }
    const vec2 DIR[4] = vec2[4](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));
    for (int r = 0; r < 2; r++)
        for (int k = 0; k < 4; k++) {
            vec2 q = p + os_uv(DIR[k] * (r == 0 ? OS_R1_PX : OS_R2_PX));
            os_try(os_fa(q).xy); os_try(-os_fb(q).xy);
        }
    if (bc > 1.0e8) return vec4(q0, 1.0 - mix_t, -1.0);                 // nothing confirmed
    return vec4(bv, bw, abs(bw - (1.0 - mix_t)) > 0.001 ? 1.0 : 0.0);    // .w: 1 = one frame alone
}

//!HOOK FRAME_MIX
//!BIND OS_D
//!BIND LUMA_A_E
//!SAVE OS_T
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [one] the 1/8 tiles that hold a one-sided decision
vec4 hook() {
    // ONE_SIDED: whether any of this 1/8 tile's 4 x 4 half-res decisions draws from one frame alone.
    float f = 0.0; vec2 b = (floor(LUMA_A_E_pos * LUMA_A_E_size)) / LUMA_A_E_size;
    for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++)
        f = max(f, OS_D_tex(b + (vec2(float(i), float(j)) + 0.5) * OS_D_pt).w);
    return vec4(f, 0.0, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND OS_T
//!SAVE OS_TD
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [one] and their neighbours
// A 3 x 3 dilation of OS_T: the passes after this skip pixels with no one-sided decision in reach.
vec4 hook() {
    float f = 0.0;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) f = max(f, OS_T_tex(OS_T_pos + vec2(float(i), float(j)) * OS_T_pt).r);
    return vec4(f, 0.0, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND OS_D
//!BIND OS_TD
//!SAVE OS_M
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 4
//!DESC [one] the local majority of the decisions, and the opening
// ONE_SIDED: the local majority over 7 x 7 half-res decisions, and the opening (.w), how far the one-sided drawing
// is opened. The majority is the most agreed-with of nine probes (the centre, edge midpoints and corners); a
// decision that confirmed nothing neither votes nor wins. The opening rises with the share of one-sided decisions
// (8% to 25%).
const float OS_SAME_PX = 4.0;  // px: decisions this close, with the same frame weights, agree
vec4 hook() {
    vec4 c = OS_D_tex(OS_D_pos);
    // No one-sided decision in reach: the pixel's own decision, opening 0.
    if (OS_TD_tex((floor(OS_D_pos * OS_TD_size) + 0.5) / OS_TD_size).r < 0.5) return vec4(c.xyz, 0.0);
    vec4 w[49]; int n1 = 0;
    for (int j = 0; j < 7; j++) for (int i = 0; i < 7; i++) {
        vec4 s = OS_D_tex(OS_D_pos + vec2(float(i - 3), float(j - 3)) * OS_D_pt);
        w[j * 7 + i] = s; if (s.w > 0.5) n1++;
    }
    if (n1 == 0) return vec4(c.xyz, 0.0);
    const int K[9] = int[9](24, 21, 27, 3, 45, 0, 6, 42, 48);
    vec4 best = c; int bn = -1;
    for (int k = 0; k < 9; k++) {
        vec4 m = w[K[k]];
        if (m.w < -0.5) continue;
        int n = 0;
        for (int i = 0; i < 49; i++) {
            vec2 d = abs(w[i].xy - m.xy);
            if (w[i].w > -0.5 && max(d.x, d.y) < OS_SAME_PX && abs(w[i].z - m.z) < 0.1) n++;
        }
        if (n > bn) { bn = n; best = m; }
    }
    return vec4(best.xyz, smoothstep(0.08, 0.25, float(n1) / 49.0));
}

//#endif
//#endif
//#endif
//#if HALO_MASK
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!BIND GLOBAL_SHIFT
//#if NATIVE_PAN_TRACK
//!SAVE CAMERA_SEED
//#else
//!SAVE OCC_SCENE_PAN
//#endif
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 3
//!DESC [halo] dominant fast motion supported by both directions
// Sample the flow in both directions to verify a fast pan. The mode of the finer vectors supplies the pan
// direction. When the coarse search drops its estimate, require more agreeing samples. .z is the confidence.
float occ_span(vec2 v) { return max(abs(v.x), abs(v.y)); }
vec4 hook() {
    vec2 prior = GLOBAL_SHIFT_tex(vec2(0.5)).xy * 16.0;
    bool coarse_pan = occ_span(prior) >= 17.0;
    vec2 v[96];
    int count = 0;
    for (int j = 0; j < 8; j++) for (int i = 0; i < 12; i++) {
        vec2 p = vec2(0.09) + ((vec2(float(i), float(j)) + 0.5) / vec2(12.0, 8.0)) * 0.82;
        vec2 f = FLOW_H_AB_tex(p).xy * 2.0;
        vec2 q = p + f * HOOKED_pt;
        if (occ_span(f) < 26.0 || (coarse_pan && occ_span(f - prior) > 110.0)) continue;
        if (occ_span(f + FLOW_H_BA_tex(q).xy * 2.0) < 4.0) v[count++] = f;
    }
    vec2 best = prior;
    int support = 0;
    for (int i = 0; i < count; i++) {
        vec2 sum = vec2(0.0);
        int n = 0;
        for (int j = 0; j < count; j++) {
            if (occ_span(v[i] - v[j]) > 8.0) continue;
            sum += v[j];
            n++;
        }
        if (n > support) {
            support = n;
            best = sum / float(n);
        }
    }
    float confidence = smoothstep(coarse_pan ? 9.0 : 17.0, coarse_pan ? 20.0 : 29.0, float(support));
    return vec4(best, confidence, 0.0);
}

//#if NATIVE_PAN_TRACK
//!TEXTURE PAN_TRACK_HISTORY
//!SIZE 1 1
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_H_AB
//!BIND CAMERA_SEED
//!BIND PAN_TRACK_HISTORY
//!SAVE PAN_TRACK_TILES
//!WIDTH 16
//!HEIGHT 10
//!COMPONENTS 4
//!DESC [layers] verify the preceding camera motion against distributed image patches
// Each textured cell of a 16 x 10 grid verifies the previous A-to-B pan against this pair. The 13-tap
// luma error is expressed in 8-bit codes; displacements and the search step are
// full-resolution source pixels. Valid tiles store (.xy = displacement, .z = 1).
float pan_patch_error(float sourcePatch[13], vec2 tileCenter, vec2 motionPixels) {
    float absoluteError = 0.0;
    int tap = 0;
    for (int j = -2; j <= 2; j++)
        for (int i = -2; i <= 2; i++) {
            if ((i + j) % 2 != 0)
                continue;
            vec2 sampleUV = tileCenter + (motionPixels + vec2(i, j) * 8.0) * HOOKED_pt;
            absoluteError += abs(sourcePatch[tap++] - LUMA_B_Q_tex(sampleUV).r);
        }
    return absoluteError * (255.0 / 13.0);
}
vec4 hook() {
    vec4 previousPan = imageLoad(PAN_TRACK_HISTORY, ivec2(0));
    if (previousPan.z < 0.08 || length(previousPan.xy) < 34.0)
        return vec4(0);
    vec3 currentSeed = CAMERA_SEED_tex(vec2(0.5)).xyz;
    if (currentSeed.z > 0.85 && length(currentSeed.xy - previousPan.xy) < 16.0)
        return vec4(0);
    vec2 tileCenter = vec2(0.04) + 0.92 * HOOKED_pos;
    vec2 projectedCenter = tileCenter + previousPan.xy * HOOKED_pt;
    if (any(lessThan(projectedCenter, 0.025 * vec2(1))) || any(greaterThan(projectedCenter, 0.975 * vec2(1))))
        return vec4(0);
    float sourcePatch[13];
    int tap = 0;
    float minLuma = 1.0, maxLuma = 0.0;
    for (int j = -2; j <= 2; j++)
        for (int i = -2; i <= 2; i++) {
            if ((i + j) % 2 != 0)
                continue;
            float value = LUMA_A_Q_tex(tileCenter + vec2(i, j) * 8.0 * HOOKED_pt).r;
            sourcePatch[tap++] = value;
            minLuma = min(minLuma, value);
            maxLuma = max(maxLuma, value);
        }
    if (maxLuma - minLuma < 0.05)
        return vec4(0);
    // Compare the tracked patch with the native flow and zero-motion alternatives.
    float flowError = pan_patch_error(sourcePatch, tileCenter, FLOW_H_AB_tex(tileCenter).xy * 2.0);
    float stationaryError = pan_patch_error(sourcePatch, tileCenter, vec2(0));
    float bestCost = 1.e5;
    vec2 motionPixels = previousPan.xy;
    for (int j = -3; j <= 3; j++)
        for (int i = -3; i <= 3; i++) {
            vec2 offsetPixels = vec2(i, j) * 4.0;
            vec2 candidateMotion = previousPan.xy + offsetPixels;
            float cost =
                pan_patch_error(sourcePatch, tileCenter, candidateMotion) + 0.045 * length(offsetPixels);
            if (cost < bestCost) {
                bestCost = cost;
                motionPixels = candidateMotion;
            }
        }
    if (bestCost > 16.0 || bestCost > flowError + 7.0 || stationaryError < bestCost + 1.5)
        return vec4(0);
    return vec4(motionPixels, 1.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND CAMERA_SEED
//!BIND PAN_TRACK_TILES
//!BIND PAN_TRACK_HISTORY
//!BIND SCENE_DIFF
//!BIND SCENE_RES
//!SAVE OCC_SCENE_PAN
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 3
//!DESC [layers] retain a fast camera layer only while both images corroborate it
// The history stores motion in full-resolution pixels (.xy), confidence in [0,1]
// (.z), and an initialization flag (.w). Repeated draws of a source pair reuse it.
// A cut clears the motion and confidence; a new shot must supply a fresh seed.
vec4 hook() {
    vec4 previousPan = imageLoad(PAN_TRACK_HISTORY, ivec2(0));
    if (!pair_changed && previousPan.w > 0.5)
        return previousPan;
    vec3 cameraPan = CAMERA_SEED_tex(vec2(.5)).xyz;
    vec2 sceneResidual = SCENE_RES_tex(vec2(.5)).rg;
    if (SCENE_DIFF_tex(vec2(.5)).r > .125 && sceneResidual.r > .30 * sceneResidual.g) {
        cameraPan = vec3(0.0);
    } else if (previousPan.z > .08 && length(previousPan.xy) > 34.0 &&
               (cameraPan.z < .85 || length(cameraPan.xy - previousPan.xy) > 16.0)) {
        vec2 tileMotions[160];
        int validTileCount = 0;
        for (int j = 0; j < 10; j++)
            for (int i = 0; i < 16; i++) {
                vec3 tile = texelFetch(PAN_TRACK_TILES_raw, ivec2(i, j), 0).xyz;
                if (tile.z > 0.5)
                    tileMotions[validTileCount++] = tile.xy;
            }
        // Find the most-supported displacement within a six-pixel radius.
        int mostVotes = 0;
        vec2 consensusMotion = previousPan.xy;
        for (int k = 0; k < validTileCount; k++) {
            vec2 motionSum = vec2(0);
            int clusterVotes = 0;
            for (int j = 0; j < validTileCount; j++) {
                if (length(tileMotions[k] - tileMotions[j]) > 6.0)
                    continue;
                motionSum += tileMotions[j];
                clusterVotes++;
            }
            if (clusterVotes > mostVotes) {
                mostVotes = clusterVotes;
                consensusMotion = motionSum / float(clusterVotes);
            }
        }
        // Accept a cluster with at least seven tiles and one third of the eligible tiles.
        if (mostVotes >= 7 && mostVotes * 3 >= validTileCount) {
            if (length(cameraPan.xy - consensusMotion) > 14.0 || cameraPan.z < 0.55)
                cameraPan = vec3(consensusMotion, mix(0.55, 1.0, smoothstep(7.0, 18.0, float(mostVotes))));
        }
    }
    vec4 history = vec4(cameraPan, 1.0);
    imageStore(PAN_TRACK_HISTORY, ivec2(0), history);
    return history;
}
//#endif
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND OCC_SCENE_PAN
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!BIND SCENE_DIFF
//!BIND SCENE_RES
//!SAVE OCC_MASK
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [halo] neighbourhoods with competing round-tripping motions during a fast pan
// Each output texel needs evidence for two different motions nearby: dominant pan motion and independently
// moving foreground. The search reaches further along the pan, where a covered or revealed surface can land.
// A playback host may use this mask to blend in an alternate reconstruction around the motion boundary.
float occ_span(vec2 v) { return max(abs(v.x), abs(v.y)); }
vec4 hook() {
    vec3 scene = OCC_SCENE_PAN_tex(vec2(0.5)).xyz;
    vec2 cut = SCENE_RES_tex(vec2(0.5)).rg;
    if (scene.z < 0.25 || cut.r > 0.055 || (SCENE_DIFF_tex(vec2(0.5)).r > 0.125 && cut.r > 0.3 * cut.g)) return vec4(0);
    vec2 p = HOOKED_pos;
    float speed = length(scene.xy);
    vec2 axis = scene.xy / speed, normal = vec2(-axis.y, axis.x);
    float reach = min(128.0, 28.0 + speed);
    // The alternate warp can pull a matte or a frame edge into the picture. Fade out where the pan's
    // neighbourhood crosses those edges. A horizontal pan can still repair a silhouette at the top or bottom.
    vec2 edge_distance = min(p, 1.0 - p) * HOOKED_size;
    vec2 relative_edge = edge_distance / max(vec2(1.0), abs(axis) * reach);
    float interior = smoothstep(0.8, 1.6, min(relative_edge.x, relative_edge.y));
    if (interior <= 0.0) return vec4(0);
    float bg = 0.0, fg = 0.0;
    for (int j = -2; j <= 2; j++) for (int i = -4; i <= 4; i++) {
        vec2 offset = vec2(float(i), float(j) * 1.15) * reach * 0.25;
        vec2 q = p + (axis * offset.x + normal * offset.y) * HOOKED_pt;
        if (any(lessThanEqual(q, vec2(0))) || any(greaterThanEqual(q, vec2(1)))) continue;
        float w = 1.0 - smoothstep(reach * 0.69, reach * 1.25, length(offset));
        vec2 fa = FLOW_H_AB_tex(q).xy * 2.0, fb = -FLOW_H_BA_tex(q).xy * 2.0;
        vec2 ta = q + fa * HOOKED_pt, tb = q - fb * HOOKED_pt;
        if (occ_span(fa - scene.xy) < 12.0 && occ_span(fa + FLOW_H_BA_tex(ta).xy * 2.0) < 7.0)
            bg = max(bg, w);
        if (occ_span(fb - scene.xy) < 12.0 && occ_span(fb - FLOW_H_AB_tex(tb).xy * 2.0) < 7.0)
            bg = max(bg, w);
        if (occ_span(fa - scene.xy) > 24.0 && length(fa) < speed * 0.92 && occ_span(fa + FLOW_H_BA_tex(ta).xy * 2.0) < 8.0)
            fg = max(fg, w);
        if (occ_span(fb - scene.xy) > 24.0 && length(fb) < speed * 0.92 && occ_span(fb - FLOW_H_AB_tex(tb).xy * 2.0) < 8.0)
            fg = max(fg, w);
    }
    return vec4(interior * smoothstep(0.12, 0.70, min(bg, fg)));
}
//#endif
//#if NATIVE_SILHOUETTE
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!BIND OCC_SCENE_PAN
//!SAVE LAYER_MODELS
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 4
//!DESC [layers] local foreground and background motion proposals
// Read the two flows at corresponding source points. Among round-tripping samples,
// the coarse tile fits the panning background and the slower foreground independently.
// Store both A-to-B velocities in full-resolution pixels, foreground in .xy and background in .zw.
// If no foreground sample qualifies, identical vectors disable the later silhouette draw.
vec4 hook() {
    vec3 pan = OCC_SCENE_PAN_tex(vec2(0.5)).xyz;
    if (pan.z < 0.25)
        return vec4(0);
    vec2 uv = HOOKED_pos;
    vec2 backgroundSum = vec2(0), foregroundSum = vec2(0);
    float backgroundWeight = 0.0, foregroundWeight = 0.0;
    vec2 panDirection = normalize(pan.xy);
    vec2 perpendicular = vec2(-panDirection.y, panDirection.x);
    float reach = clamp(length(pan.xy), 42.0, 125.0);
    vec2 foregroundSeed = vec2(0);
    float bestSeedCost = 1e6;
    for (int j = -2; j <= 2; j++)
        for (int i = -3; i <= 3; i++) {
            vec2 offset = (float(i) * panDirection + float(j) * perpendicular) * reach / 3.0;
            vec2 neighbor = clamp(uv + offset * HOOKED_pt, vec2(0), vec2(1));
            vec2 forwardPixels = FLOW_H_AB_tex(neighbor).xy * 2.0;
            vec2 reversePixels = FLOW_H_BA_tex(neighbor + forwardPixels * HOOKED_pt).xy * 2.0;
            if (length(forwardPixels + reversePixels) > 5.0)
                continue;
            float weight = 1.0 / (1.0 + dot(offset, offset) / 900.0);
            if (length(forwardPixels - pan.xy) < max(12.0, 0.18 * length(pan.xy))) {
                backgroundSum += weight * forwardPixels;
                backgroundWeight += weight;
            } else if (length(forwardPixels) < 0.8 * length(pan.xy) &&
                       length(forwardPixels - pan.xy) > 25.0) {
                float seedCost = length(offset) + 0.3 * length(forwardPixels);
                if (seedCost < bestSeedCost) {
                    bestSeedCost = seedCost;
                    foregroundSeed = forwardPixels;
                }
                foregroundSum += forwardPixels * weight;
                foregroundWeight += weight;
            }
        }
    vec2 background = backgroundWeight > 0.03 ? backgroundSum / backgroundWeight : pan.xy;
    if (foregroundWeight < 0.03)
        return vec4(background, background);
    foregroundSum /= foregroundWeight;
    if (length(foregroundSum - foregroundSeed) > 5.0)
        foregroundSum = foregroundSeed;
    return vec4(foregroundSum, background);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND LAYER_MODELS
//!BIND OS_CA
//!BIND OS_CB
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!SAVE LAYER_EVIDENCE
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [layers] paired silhouette evidence in the foreground coordinate system
// Estimate foreground coverage at an A-frame point. Compare a 3 x 3 patch
// projected with the foreground vector to both possible background matches.
// The error is the average absolute RGB difference in 8-bit code values.
float sourceColorError(vec2 sourceA, vec2 sourceB) {
    vec3 diff = abs(OS_CA_tex(sourceA).rgb - OS_CB_tex(sourceB).rgb);
    return dot(diff, vec3(85.0));
}
vec4 hook() {
    vec2 position = HOOKED_pos;
    vec4 motions = LAYER_MODELS_tex(position);
    if (length(motions.zw) < 17.0 || length(motions.xy - motions.zw) < 20.0)
        return vec4(0);
    vec2 foregroundUV = motions.xy * HOOKED_pt, backgroundUV = motions.zw * HOOKED_pt;
    vec2 sourceB = position + foregroundUV;
    float foregroundError = 0.0, backgroundErrorA = 0.0, backgroundErrorB = 0.0;
    for (int j = -1; j <= 1; j++)
        for (int i = -1; i <= 1; i++) {
            vec2 sourceA = position + vec2(float(i), float(j)) * HOOKED_pt * 2.0;
            foregroundError += sourceColorError(sourceA, sourceA + foregroundUV);
            backgroundErrorA += sourceColorError(sourceA, sourceA + backgroundUV);
            backgroundErrorB +=
                sourceColorError(sourceA + foregroundUV - backgroundUV, sourceA + foregroundUV);
        }
    foregroundError /= 9.0;
    backgroundErrorA /= 9.0;
    backgroundErrorB /= 9.0;
    vec2 forwardPixels = FLOW_H_AB_tex(position).xy * 2.0, reversePixels = -FLOW_H_BA_tex(sourceB).xy * 2.0;
    float foregroundSupport =
        (1.0 -
         smoothstep(3.0, 10.0, max(length(forwardPixels - motions.xy), length(reversePixels - motions.xy))));
    float backgroundSupport =
        1.0 -
        smoothstep(4.0, 12.0, min(length(forwardPixels - motions.zw), length(reversePixels - motions.zw)));
    // A foreground point stays visible in both frames. Background points can lose either match.
    float advantage = min(backgroundErrorA, backgroundErrorB) - foregroundError;
    float foregroundProbability =
        smoothstep(-4.0, 4.0, advantage + 4.0 * foregroundSupport - 4.0 * backgroundSupport - 1.0);
    return vec4(foregroundProbability);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND LAYER_MODELS
//!BIND LAYER_EVIDENCE
//!SAVE LAYER_OWNER
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [layers] resolve a continuous silhouette across a local motion boundary
// Fit one boundary across a 73-pixel line in A-frame coordinates. Each sample votes
// for foreground or background. The prefix extrema score both possible foreground
// directions and every split point, including a line with no transition.
vec4 hook() {
    vec2 position = HOOKED_pos;
    vec4 motions = LAYER_MODELS_tex(position);
    vec2 relativeMotion = motions.zw - motions.xy;
    if (length(relativeMotion) < 18.0)
        return vec4(0);
    vec2 alongMotion = normalize(relativeMotion) * HOOKED_pt;
    vec2 acrossMotion = normalize(vec2(-relativeMotion.y, relativeMotion.x)) * HOOKED_pt;
    float prefix = 0.0, leftMaximum = 0.0, leftMinimum = 0.0;
    float rightMaximum = -1000.0, rightMinimum = 1000.0;
    for (int i = -12; i <= 12; i++) {
        vec2 samplePosition = position + alongMotion * (float(i) * 3.0);
        float evidence = (LAYER_EVIDENCE_tex(samplePosition).r * 2.0 +
                          LAYER_EVIDENCE_tex(samplePosition + acrossMotion * 3.0).r +
                          LAYER_EVIDENCE_tex(samplePosition - acrossMotion * 3.0).r) *
                         0.25;
        prefix += 2.0 * evidence - 1.0;
        // Score both possible edge orientations, keeping the best split on each side of the centre.
        if (i < 0) {
            leftMaximum = max(prefix, leftMaximum);
            leftMinimum = min(prefix, leftMinimum);
        } else {
            rightMaximum = max(prefix, rightMaximum);
            rightMinimum = min(prefix, rightMinimum);
        }
    }
    float foregroundScore = max(2.0 * rightMaximum - prefix, prefix - 2.0 * leftMinimum);
    float backgroundScore = max(2.0 * leftMaximum - prefix, prefix - 2.0 * rightMinimum);
    return vec4(smoothstep(-0.8, 0.8, foregroundScore - backgroundScore));
}
//#endif
//#if NATIVE_LAYER_OWNERSHIP
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND OS_CA
//!BIND OS_CB
//!BIND LAYER_MODELS
//!BIND OCC_SCENE_PAN
//!BIND SCENE_RES
//!BIND FLOW_H_AB
//!BIND FLOW_H_BA
//!SAVE CAMERA_REVEAL
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
//!DESC [layers] identify background visible at only one source endpoint
float colour_error(vec3 sourceA, vec3 sourceB) {
    return min(35.0, dot(abs(sourceA - sourceB), vec3(85.0)));
}
float surface_distance(vec3 x, vec3 y) {
    vec3 d = x - y;
    float lum = dot(d, vec3(.25, .5, .25));
    return 255.0 * (abs(lum) * 0.38 + length(d - vec3(lum)) * 1.2);
}
vec4 sample_a(bool reverse, vec2 position) {
    return reverse ? OS_CB_tex(position) : OS_CA_tex(position);
}
vec4 sample_b(bool reverse, vec2 position) {
    return reverse ? OS_CA_tex(position) : OS_CB_tex(position);
}
float visible_background(vec2 position, vec2 camera, vec2 foregroundPixels, bool reverse) {
    float phase = reverse ? 1.0 - mix_t : mix_t;
    vec2 motionDifference = camera - foregroundPixels;
    float separation = length(motionDifference);
    float swept = min(phase, 1.0 - phase) * separation;
    if (swept < 38.0 || separation > 280.0)
        return 0.0;
    vec2 backgroundUV = camera * HOOKED_pt, foregroundUV = foregroundPixels * HOOKED_pt;
    vec2 foregroundA = position - phase * foregroundUV;
    vec2 transverseUV = normalize(vec2(-motionDifference.y, motionDifference.x)) * HOOKED_pt;
    vec3 candidateA = sample_a(reverse, position - phase * backgroundUV).rgb,
         candidateB = sample_b(reverse, position + (1.0 - phase) * backgroundUV).rgb;
    vec3 midpointA = sample_a(reverse, foregroundA).rgb,
         midpointB = sample_b(reverse, foregroundA + foregroundUV).rgb;
    // Collect separate palettes for the moving foreground and panning background.
    // Each colour must match a patch in the other frame on that surface's trajectory.
    // The four distances correspond to the two background and two foreground endpoints.
    vec4 foregroundDistances = vec4(120.), backgroundDistances = vec4(120.);
    float foregroundCount = 0.0, backgroundCount = 0.0, foregroundVotes = 0.0, backgroundVotes = 0.0;
    for (int i = 1; i <= 9; i++)
        for (int j = -1; j <= 1; j++) {
            float distancePixels = separation * (0.21 + float(i) * 0.16);
            vec2 offsetUV = distancePixels * normalize(motionDifference) * HOOKED_pt;
            vec2 samplePosition = foregroundA - offsetUV + transverseUV * float(j) * 8.;
            vec3 sampleA = sample_a(reverse, samplePosition).rgb,
                 sampleB = sample_b(reverse, samplePosition + foregroundUV).rgb;
            float patchError = colour_error(sampleA, sampleB);
            if (patchError < 12.) {
                vec3 sampleColour = .5 * (sampleA + sampleB);
                foregroundDistances =
                    min(foregroundDistances, vec4(surface_distance(candidateA, sampleColour),
                                                  surface_distance(candidateB, sampleColour),
                                                  surface_distance(midpointA, sampleColour),
                                                  surface_distance(midpointB, sampleColour)));
                foregroundCount += 1.0;
                foregroundVotes += smoothstep(
                    2.0, 10.0,
                    colour_error(sampleA, sample_b(reverse, samplePosition + backgroundUV).rgb) - patchError);
            }
            samplePosition = foregroundA + offsetUV + transverseUV * float(j) * 8.;
            sampleA = sample_a(reverse, samplePosition).rgb;
            sampleB = sample_b(reverse, samplePosition + backgroundUV).rgb;
            patchError = colour_error(sampleA, sampleB);
            if (patchError < 12.) {
                vec3 sampleColour = .5 * (sampleA + sampleB);
                backgroundDistances =
                    min(backgroundDistances, vec4(surface_distance(candidateA, sampleColour),
                                                  surface_distance(candidateB, sampleColour),
                                                  surface_distance(midpointA, sampleColour),
                                                  surface_distance(midpointB, sampleColour)));
                backgroundCount += 1.;
                backgroundVotes += smoothstep(
                    2.0, 10.0,
                    colour_error(sampleA, sample_b(reverse, samplePosition + foregroundUV).rgb) - patchError);
            }
        }
    // A valid reveal has foreground at the hidden endpoint, background at the visible
    // endpoint, and background at this midpoint under both foreground projections.
    float support = smoothstep(2.0, 6.0, min(foregroundCount, backgroundCount)) *
                    smoothstep(1.0, 4.5, min(foregroundVotes, backgroundVotes));
    float endpointMatch = smoothstep(0.0, 5.0, backgroundDistances.x - foregroundDistances.x) *
                          smoothstep(0.0, 5.0, foregroundDistances.y - backgroundDistances.y);
    vec2 backgroundAdvantage = foregroundDistances.zw - backgroundDistances.zw;
    float midpointMatch = smoothstep(-3.0, 3.0, min(backgroundAdvantage.x, backgroundAdvantage.y)) *
                          smoothstep(0., 6., max(backgroundAdvantage.x, backgroundAdvantage.y));
    return support * endpointMatch * midpointMatch * smoothstep(38.0, 48.0, swept);
}
// If any slow trajectory aligns the actual two source patches, the shorter foreground
// motion can explain this midpoint. It is unsafe to replace it with a distant wall.
float foreground_patch_error(vec2 position, vec2 motionPixels) {
    vec2 foregroundUV = motionPixels * HOOKED_pt;
    vec2 sourceA = position - mix_t * foregroundUV, sourceB = position + (1.0 - mix_t) * foregroundUV;
    float total = 0.;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            vec2 samplePosition = vec2(x, y) * HOOKED_pt * 4.;
            vec3 colourA = OS_CA_tex(sourceA + samplePosition).rgb,
                 colourB = OS_CB_tex(sourceB + samplePosition).rgb;
            total += min(45., dot(abs(colourA - colourB), vec3(85.)));
        }
    return total / 9.;
}
float foreground_mismatch(vec2 position, vec2 pan, vec2 initial) {
    vec2 candidateA = FLOW_H_AB_tex(position).xy * 2., candidateB = -FLOW_H_BA_tex(position).xy * 2.;
    candidateA = FLOW_H_AB_tex(position - mix_t * candidateA * HOOKED_pt).xy * 2.;
    candidateB = -FLOW_H_BA_tex(position + (1. - mix_t) * candidateB * HOOKED_pt).xy * 2.;
    vec2 foregroundSeed = vec2(0);
    float bestError = foreground_patch_error(position, foregroundSeed);
    for (int i = 0; i < 3; i++) {
        vec2 motionPixels = i == 0 ? initial : (i == 1 ? candidateA : candidateB);
        if (length(motionPixels - pan) < 40.)
            continue;
        float cost = foreground_patch_error(position, motionPixels);
        if (cost < bestError) {
            bestError = cost;
            foregroundSeed = motionPixels;
        }
    }
    if (bestError < 3.)
        return 0.;
    vec2 panDirection = normalize(pan), perpendicular = vec2(-panDirection.y, panDirection.x);
    for (int j = -1; j <= 1; j++)
        for (int i = -4; i <= 4; i++) {
            vec2 motionPixels = foregroundSeed + panDirection * float(i) * 4. + perpendicular * float(j) * 4.;
            if (length(motionPixels - pan) < 36.)
                continue;
            bestError = min(bestError, foreground_patch_error(position, motionPixels));
        }
    return smoothstep(3., 10., bestError);
}
// Confirm the proposed background colour is locally consistent in both source images.
vec2 colour_chroma(vec3 sampleA) {
    return 255. * vec2(sampleA.r - sampleA.g, sampleA.b - sampleA.g);
}
float background_chroma_agreement(vec2 position, vec2 foregroundPixels, vec3 wall) {
    vec2 wallChroma = colour_chroma(wall), motion = foregroundPixels * HOOKED_pt;
    vec2 sourceA = position - mix_t * motion, sourceB = position + (1.0 - mix_t) * motion;
    float errorA = 0., errorB = 0.;
    for (int j = -1; j <= 1; j++)
        for (int i = -1; i <= 1; i++) {
            vec2 stepv = vec2(i, j) * HOOKED_pt * 5.;
            errorA += min(45., length(colour_chroma(OS_CA_tex(sourceA + stepv).rgb) - wallChroma));
            errorB += min(45., length(colour_chroma(OS_CB_tex(sourceB + stepv).rgb) - wallChroma));
        }
    return 1.0 - smoothstep(5., 13., max(errorA, errorB) / 9.);
}
vec4 hook() {
    vec3 scene = OCC_SCENE_PAN_tex(vec2(0.5)).xyz;
    float phase = min(mix_t, 1.0 - mix_t);
    // In narrow sweeps, a pair of endpoint samples cannot isolate two surfaces.
    float confidence = smoothstep(36.0, 45.0, phase * length(scene.xy)) * smoothstep(.60, .82, scene.z);
    float residual = SCENE_RES_tex(vec2(.5)).r;
    confidence *= 1.0 - smoothstep(.050, .075, residual);
    if (confidence < .001)
        return vec4(0.0);
    vec2 position = HOOKED_pos, motion = scene.xy * HOOKED_pt;
    if (any(lessThan(position, vec2(0.02))) || any(greaterThan(position, vec2(0.98))))
        return vec4(0.0);
    float colourGap = colour_error(OS_CA_tex(position - mix_t * motion).rgb,
                                   OS_CB_tex(position + (1.0 - mix_t) * motion).rgb);
    if (colourGap < 2.2)
        return vec4(0.0);
    vec2 foregroundWhenBVisible = LAYER_MODELS_tex(position - .70 * motion).xy;
    vec2 foregroundWhenAVisible = LAYER_MODELS_tex(position + .70 * motion).xy;
    if (length(foregroundWhenBVisible - scene.xy) < 24.0)
        foregroundWhenBVisible = vec2(0);
    if (length(foregroundWhenAVisible - scene.xy) < 24.0)
        foregroundWhenAVisible = vec2(0);
    // Reverse time to test the other silhouette edge. Accept only the excess
    // evidence for one endpoint. Save the physical foreground velocity in .zw.
    float visibleInB = visible_background(position, scene.xy, foregroundWhenBVisible, false);
    float visibleInA = visible_background(position, -scene.xy, -foregroundWhenAVisible, true);
    float weight = (visibleInB - visibleInA) * smoothstep(2., 7., colourGap) * confidence;
    if (abs(weight) > .001) {
        vec2 foregroundPixels = weight >= 0. ? foregroundWhenBVisible : foregroundWhenAVisible;
        vec3 wall = weight > 0. ? OS_CB_tex(position + (1. - mix_t) * motion).rgb
                                : OS_CA_tex(position - mix_t * motion).rgb;
        float supportsColour = background_chroma_agreement(position, foregroundPixels, wall);
        // A similar slow-motion patch is relevant when it also carries foreground chroma.
        float unmatched = foreground_mismatch(position, scene.xy, foregroundPixels);
        weight *= max(unmatched, supportsColour);
    }
    return vec4(max(0., weight), max(0., -weight),
                weight >= 0. ? foregroundWhenBVisible : foregroundWhenAVisible);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND OS_CA
//!BIND OS_CB
//!BIND LAYER_MODELS
//!BIND OCC_SCENE_PAN
//!BIND SCENE_RES
//!BIND SCENE_DIFF
//!SAVE CAMERA_MATCH
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC compare a camera-aligned patch in both sources before redrawing a shared surface
float shared_patch_error(vec3 colorA, vec3 colorB) { return min(55., dot(abs(colorA - colorB), vec3(85.))); }
vec4 hook() {
    vec2 position = HOOKED_pos;
    vec3 camera = OCC_SCENE_PAN_tex(vec2(.5)).xyz;
    vec2 sceneResidual = SCENE_RES_tex(vec2(.5)).rg;
    float sweptPixels = min(mix_t, 1. - mix_t) * length(camera.xy);
    if (camera.z < .60 || sweptPixels < 30. || sceneResidual.r > .055 ||
        (SCENE_DIFF_tex(vec2(.5)).r > .125 && sceneResidual.r > .30 * sceneResidual.g))
        return vec4(0.);
    // Keep the camera-shifted 3 x 3 patch inside both frames.
    vec2 clearance =
        min(position, 1. - position) * HOOKED_size - abs(camera.xy) * max(mix_t, 1. - mix_t) - vec2(12.);
    if (min(clearance.x, clearance.y) < 0.)
        return vec4(0.);
    vec2 cameraUV = camera.xy * HOOKED_pt, foregroundUV = LAYER_MODELS_tex(position).xy * HOOKED_pt;
    if (length((foregroundUV - cameraUV) / HOOKED_pt) < 20.)
        foregroundUV = vec2(0.);
    float cameraError = 0., unwarpedError = 0., foregroundError = 0.;
    for (int j = -1; j <= 1; j++)
        for (int i = -1; i <= 1; i++) {
            vec2 patchPosition = position + vec2(i, j) * 5. * HOOKED_pt;
            cameraError += shared_patch_error(OS_CA_tex(patchPosition - mix_t * cameraUV).rgb,
                                              OS_CB_tex(patchPosition + (1. - mix_t) * cameraUV).rgb);
            foregroundError += shared_patch_error(OS_CA_tex(patchPosition - mix_t * foregroundUV).rgb,
                                                  OS_CB_tex(patchPosition + (1. - mix_t) * foregroundUV).rgb);
            unwarpedError += shared_patch_error(OS_CA_tex(patchPosition).rgb, OS_CB_tex(patchPosition).rgb);
        }
    cameraError /= 9.;
    foregroundError /= 9.;
    unwarpedError /= 9.;
    // A shared background patch must match in both frames along the camera displacement
    // and must match better than either the local foreground or an unwarped patch.
    float confidence = (1. - smoothstep(4., 12., cameraError)) *
                       smoothstep(2., 9., min(foregroundError, unwarpedError) - cameraError);
    return vec4(confidence * smoothstep(30., 45., sweptPixels) * smoothstep(.60, .85, camera.z));
}
//#endif
//!HOOK FRAME_MIX
//!BIND HOOKED
//#if NATIVE_LAYER_OWNERSHIP
//!BIND CAMERA_MATCH
//!BIND CAMERA_REVEAL
//!BIND OCC_SCENE_PAN
//#endif
//#if NATIVE_SILHOUETTE
//!BIND LAYER_MODELS
//!BIND LAYER_OWNER
//#endif
//#if !HALO_MASK_VIEW
//!BIND SCENE_DIFF
//#if PRODUCTION
//!BIND SCENE_RES
//#endif
//!BIND NEXT
//!BIND FLOW_H_AB
//#if SYM_WARP
//!BIND FLOW_H_BA
//#endif
//#if WARP_VOTE
//!BIND WV_FLOW_F_AB_PICK
//#endif
//#if PRODUCTION
//!BIND SUPPORT
//#if ONE_SIDED
//!BIND OS_M
//!BIND OS_TD
//#endif
//#endif
//#endif
//#if HALO_MASK
//!BIND OCC_MASK
//#endif
//!SAVE FRAME_MIX
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [bi] motion-compensated warp

//#if !HALO_MASK_VIEW
// The final warp: each output pixel samples A at p - flow*t and B at p + flow*(1-t) along the half-res A->B flow,
// and blends them by mix_t; at a scene cut it shows the nearer source frame instead. In PRODUCTION the coherence
// gate, WARP_VOTE's winner and ONE_SIDED's decisions adjust that blend.
//
// snap_texel(): a UV moved to the centre of its source texel, so a linear sample returns that one texel
// (nearest-neighbour sampling without a second sampler). Not called in this pass.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// warp_sample_a/b read their frame directly, with no texel snap: an edge-gated snap also snaps ordinary content,
// and measures worse.

vec4 warp_sample_a(vec2 uv) {
    return HOOKED_tex(uv);
}

vec4 warp_sample_b(vec2 uv) {
    return NEXT_tex(uv);
}

// NO OCCLUSION FALLBACK, deliberately. Substituting an unwarped frame where forward/backward consistency marks the
// flow unreliable is worse than no fallback, in every form tried: a hard switch between unwarped A and B jumps by
// the whole displacement as mix_t crosses 0.5, a periodic snap; a continuous blend of the two unwarped frames
// draws a translucent doubled contour along every moving edge, since the edge sits in a different place in each;
// weighting toward the more self-consistent side's warped sample avoids the ghost but is still worse than none.
// This was judged by eye on footage cut around the artefact (a head moving faster than its surroundings);
// whole-frame SSIM is blind to this defect, so it does not decide.
//
// Without a fallback the warp degrades gracefully: both samples use the same flow, so where that flow is wrong
// they are wrong together and in the same direction, which stays spatially coherent, and as mix_t approaches 0 or
// 1 the blend converges continuously on the nearest frame. An unwarped frame mid-interval buys nothing and costs
// an edge. Forward/backward consistency is therefore not computed.
//
// SCENE_CUT_DIFF: the whole-frame mean |A - B| above which a pair is treated as a cut (see SCENE-CUT GATE), a
// compromise between recall and false fires. On three test clips (dark night, bright action, flat animation) the
// bright-action clip's highest non-cut pair reads 0.1224, so any lower value snaps frames there that should be
// blended; 0.125 sits just above it. It catches about 72% of cuts: those it misses are between visually similar
// shots, which also do the least visible harm when blended. It is a partial fix, not cut detection. In PRODUCTION
// a cut must also be one the motion does not explain (SCENE_RES).
const float SCENE_CUT_DIFF = 0.125;

//#if SYM_WARP
// SYM_WARP: the base warp from both fields. Each field is inverted at the output instant. FLOW_H_AB is defined at
// frame A's points, so the point at x at time t is the a with a + t * fab(a) = x, found by fixed-point iteration from
// fab(x) (the vector the plain warp uses); likewise the b with b + (1 - t) * fba(b) = x on frame B's side. Reading
// fab at x instead, as the plain warp does, takes the vector of whatever was at x in frame A, which near a moving
// edge is the wrong surface. A side whose iteration does not settle has no point at x; a settled point whose vector
// round-trips through the other field is visible in both frames and is drawn from both. So where one side finds the
// background a moving object is about to cover and the other finds the object, the object is drawn.
// FLOW_H_BA has no variational passes: its half-res refine starts from the quarter-res field as the vote copies it,
// and only the refine (sub-pixel with SUBPEL) and the median follow. With the B->A variational chain the warp cost
// 1.6 ms at 1080p on an M5 and missed 60 fps in Cadence; without it 0.65 ms, for the same withheld-frame accuracy.
vec2 sw_fab(vec2 uv) { return FLOW_H_AB_tex(uv).xy * 2.0 * HOOKED_pt; }
vec2 sw_fba(vec2 uv) { return FLOW_H_BA_tex(uv).xy * 2.0 * HOOKED_pt; }
const int SW_ITERS = 3;
vec4 sym_warp(vec2 x, vec4 plain) {
    float t = mix_t;
    // frame A's side: fa is the A->B vector of the point at x
    vec2 fa = sw_fab(x);
    for (int i = 0; i < SW_ITERS; i++) fa = sw_fab(x - t * fa);
    vec2 a = x - t * fa;
    float res_a = length(t * (sw_fab(a) - fa) * HOOKED_size);              // px off the fixed point
    float cons_a = length((fa + sw_fba(a + fa)) * HOOKED_size);            // px off the round trip
    // frame B's side: g is the B->A vector of the point at x
    vec2 g = sw_fba(x);
    for (int i = 0; i < SW_ITERS; i++) g = sw_fba(x - (1.0 - t) * g);
    vec2 b = x - (1.0 - t) * g;
    float res_b = length((1.0 - t) * (sw_fba(b) - g) * HOOKED_size);
    float cons_b = length((g + sw_fab(b + g)) * HOOKED_size);
    // settled (r) and round-tripping (c), softly; the round trip tolerates more on faster motion
    float r_a = 1.0 - smoothstep(0.5, 1.5, res_a), r_b = 1.0 - smoothstep(0.5, 1.5, res_b);
    float tol_a = 1.0 + 0.05 * length(fa * HOOKED_size), tol_b = 1.0 + 0.05 * length(g * HOOKED_size);
    float c_a = 1.0 - smoothstep(tol_a, 2.0 * tol_a + 1.0, cons_a);
    float c_b = 1.0 - smoothstep(tol_b, 2.0 * tol_b + 1.0, cons_b);
    vec4 aa = HOOKED_tex(a), ab = NEXT_tex(x + (1.0 - t) * fa);            // A's side: its point in A and in B
    vec4 bb = NEXT_tex(b), ba = HOOKED_tex(b + g);                         // B's side: its point in B and in A
    // Both frames along each side whose point round-trips; the plain warp's picture where neither does. A band
    // shown by one frame only is ONE_SIDED's decision, made over tiles: decided here per pixel, a one-frame draw
    // turned a field that fails on a fast object into a crisp double image (-0.14 dB on withheld real frames,
    // against +0.06 dB without it).
    float two_a = r_a * c_a, two_b = r_b * c_b;
    float w_p = max(0.0, 1.0 - two_a - two_b);
    return (two_a * mix(aa, ab, t) + two_b * mix(ba, bb, t) + w_p * plain) / (two_a + two_b + w_p);
}
//#endif
//#endif
//#if NATIVE_SILHOUETTE
vec4 native_output() {
//#else
vec4 hook() {
//#endif
//#if HALO_MASK_VIEW
    float mask = mix_t > 0.01 && mix_t < 0.99 ? OCC_MASK_tex(HOOKED_pos).r : 0.0;
    return vec4(vec3(mask), 1.0);
//#else
    // Too different to blend: reproduce the cut instead of averaging across
    // it. See the SCENE-CUT GATE note above for why a hard switch is correct
    // here and was not for occlusion.
//#if !PRODUCTION
    if (SCENE_DIFF_tex(vec2(0.5)).r > SCENE_CUT_DIFF)
//#else
    vec2 cut_res = SCENE_RES_tex(vec2(0.5)).rg;     // a cut: different, and the flow leaves over 0.3 of the difference
    if (SCENE_DIFF_tex(vec2(0.5)).r > SCENE_CUT_DIFF && cut_res.r > 0.300 * cut_res.g)
//#endif
        return mix_t < 0.5 ? HOOKED_tex(HOOKED_pos) : NEXT_tex(NEXT_pos);

    // flow_ab = displacement from A's position to the matching position in B,
    // i.e. A(x) ~= B(x + flow_ab(x)). For output pixel p at time t, the
    // source position in A is p - flow_ab*t; in B it's p + flow_ab*(1-t).
    vec2 flow_ab = FLOW_H_AB_tex(HOOKED_pos).xy * 2.0 * HOOKED_pt;

    vec4 warped_a = warp_sample_a(HOOKED_pos - flow_ab * mix_t);
    vec4 warped_b = warp_sample_b(NEXT_pos + flow_ab * (1.0 - mix_t));

//#if !PRODUCTION
//#if SYM_WARP
    return sym_warp(HOOKED_pos, mix(warped_a, warped_b, mix_t));
//#else
    return mix(warped_a, warped_b, mix_t);
//#endif
//#else
    // The coherence gate: where the flow's neighbours disagree with it (SUPPORT .x low) and the frames already agree
    // unmoved (.y and .z low), the two frames are blended unwarped, so a periodic print matched a period out stays
    // where it was instead of moving a bar's width.
    vec3 sup = SUPPORT_tex(HOOKED_pos).rgb;
    float unwarped = (1.0 - smoothstep(0.50, 0.70, sup.x)) * (1.0 - smoothstep(0.40, 0.40 + 0.15, sup.y))
                   * (1.0 - smoothstep(0.50, 0.50 + 0.5, sup.z));
//#if SYM_WARP
    vec4 warped = sym_warp(HOOKED_pos, mix(warped_a, warped_b, mix_t));
//#else
    vec4 warped = mix(warped_a, warped_b, mix_t);
//#endif
//#if WARP_VOTE
    {   // WARP_VOTE: the winner scored at half resolution, its weight read bilinearly and its vector from
        // the nearest texel, so no in-between vector is ever sampled
        float wv_w = WV_FLOW_F_AB_PICK_tex(HOOKED_pos).z;
        if (wv_w > 0.0) {
            vec2 wv_uv = (floor(HOOKED_pos * WV_FLOW_F_AB_PICK_size) + 0.5) / WV_FLOW_F_AB_PICK_size;
            vec2 wv_v = WV_FLOW_F_AB_PICK_tex(wv_uv).xy * HOOKED_pt;
            vec4 wv_new = mix(warp_sample_a(HOOKED_pos - wv_v * mix_t), warp_sample_b(NEXT_pos + wv_v * (1.0 - mix_t)), mix_t);
            warped = mix(warped, wv_new, wv_w);
        }
    }
//#endif
//#if !ONE_SIDED
    if (unwarped <= 0.0) return warped;
    return mix(warped, mix(HOOKED_tex(HOOKED_pos), NEXT_tex(NEXT_pos), mix_t), unwarped);
//#else
    vec4 os_base = unwarped <= 0.0 ? warped : mix(warped, mix(HOOKED_tex(HOOKED_pos), NEXT_tex(NEXT_pos), mix_t), unwarped);
    {   // ONE_SIDED: the four nearest half-res decisions, each drawn whole, then blended bilinearly
        if (OS_TD_tex((floor(HOOKED_pos * OS_TD_size) + 0.5) / OS_TD_size).r < 0.5) return os_base;
        vec2 os_g = HOOKED_pos * OS_M_size - 0.5; vec2 os_i = floor(os_g); vec2 os_f = os_g - os_i;
        vec4 os_m[4]; float os_o = 0.0;
        for (int k = 0; k < 4; k++) {
            os_m[k] = OS_M_tex((os_i + vec2(float(k % 2), float(k / 2)) + 0.5) / OS_M_size);
            os_o = max(os_o, os_m[k].w);
        }
        if (os_o > 0.0) {
            vec4 os_s = vec4(0.0);
            for (int k = 0; k < 4; k++) {
                vec2 v = os_m[k].xy / HOOKED_size;
                vec4 pic = os_base;
                if (os_m[k].w > 0.0) {
                    vec4 pa = HOOKED_tex(HOOKED_pos - v * mix_t), pb = NEXT_tex(NEXT_pos + v * (1.0 - mix_t));
                    pic = mix(os_base, mix(pb, pa, os_m[k].z), os_m[k].w);
                }
                os_s += pic * (k % 2 == 0 ? 1.0 - os_f.x : os_f.x) * (k / 2 == 0 ? 1.0 - os_f.y : os_f.y);
            }
            return os_s;
        }
        return os_base;
    }
//#endif
//#endif
//#endif
}
//#if NATIVE_SILHOUETTE
vec4 silhouette_draw(vec2 position, vec4 original) {
    // The native cut gate chooses the nearer source. OCC_MASK is zero across the
    // whole pair at that cut, including both displaced mask samples below.
    float mask = OCC_MASK_tex(position).r;
    if (mix_t <= 0.001 || mix_t >= 0.999)
        return original;
    vec4 motions = LAYER_MODELS_tex(position);
    if (length(motions.zw) < 18.0 || length(motions.zw - motions.xy) < 23.0)
        return original;
    vec2 foregroundUV = motions.xy * HOOKED_pt, backgroundUV = motions.zw * HOOKED_pt;
    vec2 halfSeparation = (backgroundUV - foregroundUV) * 0.50;
    mask = max(mask, 0.95 * max(OCC_MASK_tex(position + halfSeparation).r,
                                OCC_MASK_tex(position - halfSeparation).r));
    if (mask < 0.01)
        return original;
    vec2 backgroundA = position - mix_t * backgroundUV, backgroundB = position + (1.0 - mix_t) * backgroundUV;
    float foregroundCoverage = LAYER_OWNER_tex(position - mix_t * foregroundUV).r;
    vec4 foregroundColor = mix(HOOKED_tex(position - mix_t * foregroundUV),
                               NEXT_tex(position + (1.0 - mix_t) * foregroundUV), mix_t);
    vec2 foregroundA = position - mix_t * foregroundUV;
    vec2 layerSeparation = (motions.zw - motions.xy) * HOOKED_pt;
    float positiveCoverage = 0.0, negativeCoverage = 0.0;
    for (int k = 1; k <= 3; k++) {
        positiveCoverage += LAYER_OWNER_tex(foregroundA + float(k) * 0.45 * layerSeparation).r;
        negativeCoverage += LAYER_OWNER_tex(foregroundA - float(k) * 0.45 * layerSeparation).r;
    }
    // A single silhouette must persist on one side at several distances. A thin object with
    // two edges inside this window cannot support the half-plane assumption.
    float interiorSupport = smoothstep(1.0, 2.4, max(positiveCoverage, negativeCoverage));
    float exteriorSupport = 1.0 - smoothstep(0.40, 1.40, min(positiveCoverage, negativeCoverage));
    // At short displacements the newly exposed strip is narrower than the evidence window.
    // Use the ordinary warp near the source instants and on these narrow strips.
    float sweptWidth = min(mix_t, 1.0 - mix_t) * length(motions.zw - motions.xy);
    mask *= interiorSupport * exteriorSupport * smoothstep(18.0, 30.0, sweptWidth);
    if (mask < 0.01)
        return original;
    // The sign identifies which source shows the background behind this edge.
    // Choose the colour from that endpoint. Blend both frames for foreground.
    float orientation = positiveCoverage - negativeCoverage;
    float sourceAWeight = smoothstep(-0.5, 0.5, orientation);
    vec4 backgroundColor = mix(NEXT_tex(backgroundB), HOOKED_tex(backgroundA), sourceAWeight);
    mask *= smoothstep(0.15, 0.75, abs(orientation));
    // Thin foreground structures may already have a consistent two-frame match in the native warp.
    // Retain that output where both source patches support its motion and its colour.
    for (int side = 0; side < 2; side++) {
        vec2 motionPixels = side == 0 ? FLOW_H_AB_tex(position).xy * 2.0 : -FLOW_H_BA_tex(position).xy * 2.0;
        vec2 sourceGuess = side == 0 ? position - mix_t * motionPixels * HOOKED_pt
                                     : position + (1.0 - mix_t) * motionPixels * HOOKED_pt;
        motionPixels = side == 0 ? FLOW_H_AB_tex(sourceGuess).xy * 2.0 : -FLOW_H_BA_tex(sourceGuess).xy * 2.0;
        vec2 motionA = position - mix_t * motionPixels * HOOKED_pt,
             motionB = position + (1.0 - mix_t) * motionPixels * HOOKED_pt;
        float roundTripError = max(length(FLOW_H_AB_tex(motionA).xy * 2.0 - motionPixels),
                                   length(FLOW_H_BA_tex(motionB).xy * 2.0 + motionPixels));
        if (roundTripError > 6.0)
            continue;
        vec3 colorA = HOOKED_tex(motionA).rgb, colorB = NEXT_tex(motionB).rgb;
        float colorError = dot(max(abs(colorA - original.rgb), abs(colorB - original.rgb)), vec3(85.0));
        float colorAgreement = 1.0 - smoothstep(3.0, 10.0, colorError);
        mask *= 1.0 - colorAgreement * (1.0 - smoothstep(2.0, 6.0, roundTripError));
    }
    return mix(original, mix(backgroundColor, foregroundColor, foregroundCoverage), mask);
}

//#if NATIVE_LAYER_OWNERSHIP
vec4 draw_owned_background() {
    vec2 position = HOOKED_pos;
    vec4 silhouette = silhouette_draw(position, native_output());
    if (mix_t <= 0.01 || mix_t >= 0.99)
        return silhouette;
    vec4 ownership = CAMERA_REVEAL_tex(position);
    float signedWeight = ownership.x - ownership.y;
    float weight = abs(signedWeight);
    if (weight < 0.002)
        return silhouette;
    vec2 backgroundUV = OCC_SCENE_PAN_tex(vec2(0.5)).xy * HOOKED_pt;
    vec2 foregroundUV = ownership.zw * HOOKED_pt;
    vec3 colourA = HOOKED_tex(position - mix_t * foregroundUV).rgb,
         colourB = NEXT_tex(position + (1.0 - mix_t) * foregroundUV).rgb;
    // Keep the existing reconstruction where both foreground-warped images support it.
    float foregroundError =
        dot(max(abs(colourA - silhouette.rgb), abs(colourB - silhouette.rgb)), vec3(85.0));
    weight *= smoothstep(2., 8., foregroundError);
    vec4 background = signedWeight > 0. ? NEXT_tex(position + (1. - mix_t) * backgroundUV)
                                        : HOOKED_tex(position - mix_t * backgroundUV);
    return mix(silhouette, background, weight);
}

vec4 hook() {
    vec2 position = HOOKED_pos;
    vec4 ownedBackground = draw_owned_background();
    float weight = CAMERA_MATCH_tex(position).r;
    if (weight < .002)
        return ownedBackground;
    vec2 cameraUV = OCC_SCENE_PAN_tex(vec2(.5)).xy * HOOKED_pt;
    vec4 sourceA = HOOKED_tex(position - mix_t * cameraUV),
         sourceB = NEXT_tex(position + (1. - mix_t) * cameraUV);
    // Recheck colours at full resolution before blending the two aligned sources.
    float colorDifference = dot(abs(sourceA.rgb - sourceB.rgb), vec3(85.));
    return mix(ownedBackground, mix(sourceA, sourceB, mix_t),
               weight * (1. - smoothstep(7., 18., colorDifference)));
}
//#else
vec4 hook() { return silhouette_draw(HOOKED_pos, native_output()); }
//#endif
//#endif
