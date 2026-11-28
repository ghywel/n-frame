// =====================================================================
// GENERATED FILE -- DO NOT EDIT BY HAND.
//
// Made by interpolation/n-directional/generators/gen_quintdirectional.py,
// which generators/generate.py runs on the core (source/bidirectional.glsl
// with every switch off). Edit the source (the shared machinery) or the
// generator (everything [quint]-tagged) and run generators/generate.py.
//
// QUINTDIRECTIONAL -- five frames, for the FIELD. Binds the contiguous
// five-frame window around each output, computes all eight adjacent-slot
// flows, and at the exact N:N phase fits the exact quartic through the
// anchor's four displacements over a symmetric window (taus -2, -1, +1,
// +2; the far two composed from adjacent links, each round-trip checked),
// reading acceleration and jerk and ignoring the snap row. The wider
// symmetric stencil truncates fast oscillation less than the four-frame
// second difference, and its coefficients carry less flow noise into the
// jerk of slow motion. The PICTURE is the quad's: the warp is the quad's
// cubic on the four slots around the output. Diagnostic modes 8 and 9
// report the quad's cubic from the same anchor, for comparison.
//
// The slot 1 <-> 2 and 2 <-> 3 pairs carry the FORESIGHT seed from their
// later neighbour, so the later pairs' chains are emitted first. Passes
// that carry it say [foresight ...] in their description.
// =====================================================================
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_A_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 0 to 1/16 res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_B_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 1 to 1/16 res (luma)
vec4 hook() {
    return vec4(dot(FRAME1_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_C_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 2 to 1/16 res (luma)
vec4 hook() {
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_D_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 3 to 1/16 res (luma)
vec4 hook() {
    return vec4(dot(FRAME3_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_E_S
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 4 to 1/16 res (luma)
vec4 hook() {
    return vec4(dot(FRAME4_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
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
//!DESC [quint] scene-cut statistic, slots 0-1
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

//!HOOK FRAME_MIX
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!SAVE SCENE_DIFF_BC
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [quint] scene-cut statistic, slots 1-2
vec4 hook() {
    const int N = 24;
    float acc = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            acc += abs(LUMA_B_S_tex(uv).r - LUMA_C_S_tex(uv).r);
        }
    }
    return vec4(acc / float(N * N), 0.0, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND LUMA_C_S
//!BIND LUMA_D_S
//!SAVE SCENE_DIFF_CD
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [quint] scene-cut statistic, slots 2-3
vec4 hook() {
    const int N = 24;
    float acc = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            acc += abs(LUMA_C_S_tex(uv).r - LUMA_D_S_tex(uv).r);
        }
    }
    return vec4(acc / float(N * N), 0.0, 0.0, 0.0);
}

//!HOOK FRAME_MIX
//!BIND LUMA_D_S
//!BIND LUMA_E_S
//!SAVE SCENE_DIFF_DE
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 1
//!DESC [quint] scene-cut statistic, slots 3-4
vec4 hook() {
    const int N = 24;
    float acc = 0.0;
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / float(N);
            acc += abs(LUMA_D_S_tex(uv).r - LUMA_E_S_tex(uv).r);
        }
    }
    return vec4(acc / float(N * N), 0.0, 0.0, 0.0);
}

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

float sad5x5_s(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            s += abs(LUMA_A_S_tex(uv_a + o).r - LUMA_B_S_tex(uv_b + o).r);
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
            s += abs(LUMA_B_S_tex(uv_b + o).r - LUMA_A_S_tex(uv_a + o).r);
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
    imageStore(FLOW_S_BA_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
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
    imageStore(FLOW_S_AB_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_AB_CACHE, coord, result);
    return result;
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_A_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 0 to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_B_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 1 to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(FRAME1_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_C_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 2 to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_D_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 3 to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(FRAME3_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_E_E
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 4 to 1/8 res (luma)
vec4 hook() {
    return vec4(dot(FRAME4_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!TEXTURE FLOW_E_AB_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_AB_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_AB
//!BIND FLOW_S_AB_CACHE2
//!BIND LUMA_A_S
//!BIND FLOW_E_BA_CACHE
//!BIND LUMA_B_S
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

float sad5x5_e(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_A_E_tex(uv_a + o).r - LUMA_B_E_tex(uv_b + o).r);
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
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed. The temporal seed (c) and prior (tl) count only where the previous pair's vector here
    // round-trips through the previous B->A field to within SEED_RT_MAX.
    vec2 prev_e = imageLoad(FLOW_E_AB_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_a + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_BA_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_a, FLOW_S_AB_size) * FLOW_S_AB_size);
    vec2 base_off3 = imageLoad(FLOW_S_AB_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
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

float sad5x5_e2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_B_E_tex(uv_b + o).r - LUMA_A_E_tex(uv_a + o).r);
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
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed; the temporal seed and prior only where the previous flow round-trips (as in A->B).
    vec2 prev_e = imageLoad(FLOW_E_BA_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_b + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_AB_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size);
    vec2 base_off3 = imageLoad(FLOW_S_BA_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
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

void hook_ba() {
    vec2 uv = FLOW_E_BA_RAW_pos;
    vec2 own = FLOW_E_BA_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BA_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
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

void hook_ba() {
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = imageLoad(FLOW_E_BA_PROP_ST1, ivec2(floor((FLOW_E_AB_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_BA_PROP_ST1, ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o)))).xy;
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

void hook_ba() {
    vec2 uv = FLOW_E_AB_PROP_pos;
    vec2 own = imageLoad(FLOW_E_BA_PROP_ST2, ivec2(floor((FLOW_E_AB_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_AB_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_BA_PROP_ST2, ivec2(floor((FLOW_E_AB_PROP_size) * (uv + o)))).xy;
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

float sad5(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_A_E_tex(uv + o).r - LUMA_B_E_tex(uv + o + flow_uv).r);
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
            s += abs(LUMA_B_E_tex(uv + o).r - LUMA_A_E_tex(uv + o + flow_uv).r);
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
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_A_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 0 to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_B_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 1 to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(FRAME1_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_C_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 2 to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_D_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 3 to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(FRAME3_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_E_Q
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 4 to 1/4 res (luma)
vec4 hook() {
    return vec4(dot(FRAME4_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!TEXTURE FLOW_Q_AB_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_AB_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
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

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_AB_CACHE, coord);

    vec2 uv_a = LUMA_A_Q_pos;
    vec2 base_off = FLOW_E_AB_tex(snap_texel(uv_a, FLOW_E_AB_size)).xy * 2.0 * LUMA_A_Q_pt;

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

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_Q_pos * LUMA_B_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_BA_CACHE, coord);

    vec2 uv_b = LUMA_B_Q_pos;
    vec2 base_off = imageLoad(FLOW_E_BA_ST, ivec2(floor((FLOW_E_AB_size) * (snap_texel(uv_b, FLOW_E_AB_size))))).xy * 2.0 * LUMA_A_Q_pt;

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
        }
    }
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_BA_CACHE, coord, result);
    return result;
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_A_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 0 to half res (luma)
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_B_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 1 to half res (luma)
vec4 hook() {
    return vec4(dot(FRAME1_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_C_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 2 to 1/2 res (luma)
vec4 hook() {
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_D_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 3 to 1/2 res (luma)
vec4 hook() {
    return vec4(dot(FRAME3_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_E_H
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 1
//!DESC [quint] downsample slot 4 to 1/2 res (luma)
vec4 hook() {
    return vec4(dot(FRAME4_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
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
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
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
            v[n++] = imageLoad(FLOW_H_BA_M1_ST, ivec2(floor((FLOW_H_AB_size) * (FLOW_H_AB_pos + o)))).xy;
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
// =====================================================================
// SLOT 3 -> SLOT 4 flow chain ([quint], generated). The pair the fifth
// frame adds: the second link of the composed +2 displacement
// F24(x) = F23(x) + F34(x + F23(x)), the mirror of the quad's far flow.
// =====================================================================

// =====================================================================
// SLOT 4 -> SLOT 3 flow chain ([quint], generated). Reverse of the above,
// closing the round trip on the +2 displacement's second link.
// =====================================================================


// ---------------------------------------------------------------------
// Sixteenth-res coarse search, both directions in one dispatch: a 5-step descent with a 3x3 SAD window
// (COARSE_WINDOW_RADIUS) from several starts. Results in 1/16 texels: FLOW_S_*_CACHE .xy from zero, .zw from
// a second basin; FLOW_S_*_CACHE2 .xy from the previous pair's vector, .zw (PRODUCTION) from the global shift.
// Cached across repeated output frames sharing the same source pair: see CACHING at the top of this file.
// ---------------------------------------------------------------------
//!TEXTURE FLOW_S_DE_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_DE_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_ED_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_ED_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_S_DE_CACHE
//!BIND FLOW_S_DE_CACHE2
//!BIND FLOW_S_ED_CACHE
//!BIND FLOW_S_ED_CACHE2
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//!BIND LUMA_D_S
//!BIND LUMA_E_S
//!SAVE FLOW_S_DE
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 4
//!DESC [quint] coarse flow search slot3->slot4 and slot4->slot3 (1/16 res) [fused: one dispatch]

// Matching-window radius of the coarse SAD: 1 is a 3x3 window, a 48 px footprint at 1/16 res (the sad5x5 names
// predate it). A window that straddles a motion boundary spreads that motion into neighbouring static content;
// a narrower one spreads it less. Independent of local_contrast_5x5_s()'s fixed 5x5 window, which only decides
// whether there is enough texture to trust a match at all.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_s(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            s += abs(LUMA_D_S_tex(uv_a + o).r - LUMA_E_S_tex(uv_b + o).r);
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
            float v = LUMA_D_S_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
            s += abs(LUMA_E_S_tex(uv_b + o).r - LUMA_D_S_tex(uv_a + o).r);
        }
    }
    return s;
}
float local_contrast_5x5_s2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_E_S_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
// The B->A coarse search, run inside the A->B hook below (one dispatch); writes FLOW_S_ED_CACHE and _CACHE2.
void coarse_ba() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return;

    vec2 uv_b = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_ED_CACHE, coord).xy * LUMA_A_S_pt;

    if (local_contrast_5x5_s2(uv_b) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_ED_CACHE, coord, result);
        imageStore(FLOW_S_ED_CACHE2, coord, result);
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
    imageStore(FLOW_S_ED_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_ED_CACHE, coord, result);
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return imageLoad(FLOW_S_DE_CACHE, coord);
    coarse_ba();

    vec2 uv_a = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_DE_CACHE, coord).xy * LUMA_A_S_pt;

    if (local_contrast_5x5_s(uv_a) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_DE_CACHE, coord, result);
        imageStore(FLOW_S_DE_CACHE2, coord, result);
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
    imageStore(FLOW_S_DE_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_DE_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_DE_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DE_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_DE
//!BIND FLOW_S_DE_CACHE2
//!BIND LUMA_A_S
//!BIND FLOW_E_ED_CACHE
//!BIND LUMA_B_S
//!BIND LUMA_D_S
//!BIND LUMA_E_S
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_DE_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot4 (1/8 res)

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

float sad5x5_e(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_D_E_tex(uv_a + o).r - LUMA_E_E_tex(uv_b + o).r);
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
            float v = LUMA_D_E_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_D_S_tex(c).r;
            float b = 0.25 * (LUMA_D_E_tex(c + vec2(-0.25, -0.25) * LUMA_A_S_pt).r + LUMA_D_E_tex(c + vec2(0.25, -0.25) * LUMA_A_S_pt).r
                            + LUMA_D_E_tex(c + vec2(-0.25, 0.25) * LUMA_A_S_pt).r + LUMA_D_E_tex(c + vec2(0.25, 0.25) * LUMA_A_S_pt).r);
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
            float gx = LUMA_D_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_D_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_D_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_D_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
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
        return imageLoad(FLOW_E_DE_CACHE, coord);

    vec2 uv_a = LUMA_A_E_pos;
    vec4 seeds = FLOW_S_DE_tex(snap_texel(uv_a, FLOW_S_DE_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed. The temporal seed (c) and prior (tl) count only where the previous pair's vector here
    // round-trips through the previous B->A field to within SEED_RT_MAX.
    vec2 prev_e = imageLoad(FLOW_E_DE_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_a + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_ED_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_a, FLOW_S_DE_size) * FLOW_S_DE_size);
    vec2 base_off3 = imageLoad(FLOW_S_DE_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_DE_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_ED_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_ED_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_ED_CACHE
//!BIND FLOW_S_ED_CACHE2
//!BIND LUMA_B_S
//!BIND FLOW_E_DE_CACHE
//!BIND LUMA_A_S
//!BIND LUMA_D_S
//!BIND LUMA_E_S
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_ED_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot4->slot3 (1/8 res)

// The B->A twin of the A->B pass above: frame B's block is the reference, the seeds come from FLOW_S_ED_CACHE and
// FLOW_S_ED_CACHE2, and the frame shift enters negated.

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// See COARSE_WINDOW_RADIUS in the A->B pass above.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_e2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_E_E_tex(uv_b + o).r - LUMA_D_E_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_e() in the A->B pass above.
float local_contrast_5x5_e2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_E_E_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_E_S_tex(c).r;
            float b = 0.25 * (LUMA_E_E_tex(c + vec2(-0.25, -0.25) * LUMA_B_S_pt).r + LUMA_E_E_tex(c + vec2(0.25, -0.25) * LUMA_B_S_pt).r
                            + LUMA_E_E_tex(c + vec2(-0.25, 0.25) * LUMA_B_S_pt).r + LUMA_E_E_tex(c + vec2(0.25, 0.25) * LUMA_B_S_pt).r);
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
            float gx = LUMA_E_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_E_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_E_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_E_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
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
        return imageLoad(FLOW_E_ED_CACHE, coord);

    vec2 uv_b = LUMA_B_E_pos;
    vec4 seeds = imageLoad(FLOW_S_ED_CACHE, ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed; the temporal seed and prior only where the previous flow round-trips (as in A->B).
    vec2 prev_e = imageLoad(FLOW_E_ED_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_b + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_DE_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size);
    vec2 base_off3 = imageLoad(FLOW_S_ED_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : sad_c;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_ED_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_ED_PROP_ST1
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DE_RAW
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_ED_RAW
//!BIND FLOW_E_ED_PROP_ST1
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_DE_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot3->slot4 (pass 1 of 3) [fused with its B->A twin: one dispatch]

// Each texel's vector becomes a weighted mean of itself and its 5x5 neighbours. A neighbour weighs its confidence
// (local luma contrast, saturating at PROP_CONF_FULL) over 1 + 0.5 * its L1 distance; the texel's own vector weighs
// PROP_SELF_WEIGHT times its confidence squared. Vectors from textured texels thus spread into flat ones, while a
// confident texel mostly keeps its own. The B->A result goes to FLOW_E_ED_PROP_ST1.
const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_D_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_ED_RAW_pos;
    vec2 own = FLOW_E_ED_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_ED_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_ED_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_ED_PROP_ST1, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_ED_PROP_ST1, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_DE_RAW_pos;
    vec2 own = FLOW_E_DE_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DE_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_DE_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_ED_PROP_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DE_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_ED_PROP_ST1
//!BIND FLOW_E_ED_PROP_ST2
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_DE_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot3->slot4 (pass 2 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_D_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 own = imageLoad(FLOW_E_ED_PROP_ST1, ivec2(floor((FLOW_E_DE_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DE_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_ED_PROP_ST1, ivec2(floor((FLOW_E_DE_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_ED_PROP_ST2, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_ED_PROP_ST2, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 own = FLOW_E_DE_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DE_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_DE_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_ED_PROP_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DE_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_ED_PROP_ST2
//!BIND FLOW_E_ED_PROP_ST3
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_DE_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot3->slot4 (pass 3 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_D_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 own = imageLoad(FLOW_E_ED_PROP_ST2, ivec2(floor((FLOW_E_DE_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DE_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_ED_PROP_ST2, ivec2(floor((FLOW_E_DE_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_ED_PROP_ST3, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_ED_PROP_ST3, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 own = FLOW_E_DE_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DE_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_DE_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_ED_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DE_RAW
//!BIND FLOW_E_DE_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_ED_RAW
//!BIND FLOW_E_ED_PROP_ST3
//!BIND FLOW_E_ED_ST
//!BIND LUMA_D_E
//!BIND LUMA_E_E
//!SAVE FLOW_E_DE
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] three-way data check slot3->slot4: propagated vs raw vs zero, ties to consensus on texture only [fused with its B->A twin: one dispatch]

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
            float l = LUMA_D_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_D_E_tex(uv + o).r - LUMA_E_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

float prop_conf_ba(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_E_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5_ba(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_B_E_pt;
            s += abs(LUMA_E_E_tex(uv + o).r - LUMA_D_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

void hook_ba() {
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 raw = FLOW_E_ED_RAW_tex(uv).xy;
    vec2 prop = imageLoad(FLOW_E_ED_PROP_ST3, ivec2(floor((FLOW_E_DE_PROP_size) * (uv)))).xy;
    if (prop == raw)
        { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(raw, 0.0, 0.0)); return; }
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
            { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        // The disagreement threshold scales with the flow, so that a fast translation whose consensus is diluted
        // by background votes near its edges is not mistaken for an alias (aliases sit texels apart at speeds of a
        // texel or two).
        if (length(prop - raw) > max(PROP_DISAGREE, PROP_DISAGREE_REL * length(raw)))
            { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
        if (s_prop <= best * (1.0 + PROP_CHECK_MARGIN) + 1e-4)
            { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), s_raw <= s_zero ? vec4(raw, 0.0, 0.0) : vec4(0.0)); return; }
    }
    // Flat: the propagated flow only if it strictly beats both, else zero.
    if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
        { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_ED_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_DE_PROP_pos;
    vec2 raw = FLOW_E_DE_RAW_tex(uv).xy;
    vec2 prop = FLOW_E_DE_PROP_tex(uv).xy;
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


//!TEXTURE FLOW_Q_DE_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_DE_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_DE
//!BIND LUMA_D_Q
//!BIND LUMA_E_Q
//!SAVE FLOW_Q_DE
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot4 (1/4 res)

// The seed is read at the centre of its 1/8-level texel, as at the S->E handoff above: a FLOW_E_DE texel is 8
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
            s += abs(LUMA_D_Q_tex(uv_a + o).r - LUMA_E_Q_tex(uv_b + o).r);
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
            float v = LUMA_D_Q_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_DE_CACHE, coord);

    vec2 uv_a = LUMA_A_Q_pos;
    vec2 base_off = FLOW_E_DE_tex(snap_texel(uv_a, FLOW_E_DE_size)).xy * 2.0 * LUMA_A_Q_pt;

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
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_DE_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_Q_ED_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_ED_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_ED_ST
//!BIND FLOW_E_DE
//!BIND LUMA_D_Q
//!BIND LUMA_E_Q
//!SAVE FLOW_Q_ED
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot4->slot3 (1/4 res)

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
            s += abs(LUMA_E_Q_tex(uv_b + o).r - LUMA_D_Q_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_q() in the A->B pass above.
float local_contrast_5x5_q2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_E_Q_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_Q_pos * LUMA_B_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_ED_CACHE, coord);

    vec2 uv_b = LUMA_B_Q_pos;
    vec2 base_off = imageLoad(FLOW_E_ED_ST, ivec2(floor((FLOW_E_DE_size) * (snap_texel(uv_b, FLOW_E_DE_size))))).xy * 2.0 * LUMA_A_Q_pt;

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
        }
    }
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_ED_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_DE_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_DE_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_DE
//!BIND LUMA_D_H
//!BIND LUMA_E_H
//!SAVE FLOW_H_DE
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot4 (half res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_Q_DE texel (4 full-res px),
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
            s += abs(LUMA_D_H_tex(uv + d).r - LUMA_D_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_D_H_tex(uv_a + o).r - LUMA_E_H_tex(uv_b + o).r);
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
            float v = LUMA_D_H_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_H_pos * LUMA_A_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_DE_CACHE, coord);

    vec2 uv_a = LUMA_A_H_pos;
    vec2 base_off = FLOW_Q_DE_tex(snap_texel(uv_a, FLOW_Q_DE_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_DE_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_ED_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_ED_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_ED
//!BIND LUMA_D_H
//!BIND LUMA_E_H
//!SAVE FLOW_H_ED
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot4->slot3 (half res)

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
            s += abs(LUMA_E_H_tex(uv + d).r - LUMA_E_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_E_H_tex(uv_b + o).r - LUMA_D_H_tex(uv_a + o).r);
        }
    }
    return s;
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_h2() is not called.

float local_contrast_3x3_h2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_E_H_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_H_pos * LUMA_B_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_ED_CACHE, coord);

    vec2 uv_b = LUMA_B_H_pos;
    vec2 base_off = FLOW_Q_ED_tex(snap_texel(uv_b, FLOW_Q_ED_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_ED_CACHE, coord, result);
    return result;
}


// ---------------------------------------------------------------------
// Vector median filter on both flow fields: rejects outlier vectors that disagree with their neighbourhood
// (typical of ambiguous content such as smoke or particles) while keeping real motion boundaries, which a blur
// would smear.
// ---------------------------------------------------------------------
// Pass 1 (both directions, one dispatch) feeds only pass 2, so it keeps no cache: when the pair is unchanged it
// writes zeros, which pass 2 never reads, and skips the 9 x 9 distance sums.
//!TEXTURE FLOW_H_ED_M1_ST
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_DE
//!BIND FLOW_H_ED
//!BIND FLOW_H_ED_M1_ST
//!SAVE FLOW_H_DE
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot3->slot4 (pass 1) [fused with its B->A twin: one dispatch]
// B->A pass 1, run inside the A->B pass's dispatch; its result goes to FLOW_H_ED_M1_ST.
void hook_ba() {
    if (!pair_changed)
        { imageStore(FLOW_H_ED_M1_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_ED_pt;
            v[n++] = FLOW_H_ED_tex(FLOW_H_ED_pos + o).xy;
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

    { imageStore(FLOW_H_ED_M1_ST, ivec2(gl_FragCoord.xy), vec4(best, 0.0, 0.0)); return; }
}

// A->B pass 1, after hook_ba() has run the B->A pass 1; saved to FLOW_H_DE for pass 2.
vec4 hook() {
    hook_ba();
    if (!pair_changed)
        return vec4(0.0);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_DE_pt;
            v[n++] = FLOW_H_DE_tex(FLOW_H_DE_pos + o).xy;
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
//!TEXTURE FLOW_H_DE_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_DE_MEDIAN_CACHE
//!BIND FLOW_H_DE
//!SAVE FLOW_H_DE
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot3->slot4 (pass 2)
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_DE_pos * FLOW_H_DE_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_DE_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_DE_pt;
            v[n++] = FLOW_H_DE_tex(FLOW_H_DE_pos + o).xy;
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
    imageStore(FLOW_H_DE_MEDIAN_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_ED_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_ED_MEDIAN_CACHE
//!BIND FLOW_H_ED_M1_ST
//!BIND FLOW_H_DE
//!SAVE FLOW_H_ED
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot4->slot3 (pass 2)
// B->A pass 2 reads pass 1's B->A result from FLOW_H_ED_M1_ST (the same grid as FLOW_H_DE).
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_DE_pos * FLOW_H_DE_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_ED_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_DE_pt;
            v[n++] = imageLoad(FLOW_H_ED_M1_ST, ivec2(floor((FLOW_H_DE_size) * (FLOW_H_DE_pos + o)))).xy;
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
    imageStore(FLOW_H_ED_MEDIAN_CACHE, coord, result);
    return result;
}
// =====================================================================
// SLOT 2 -> SLOT 3 flow chain ([quint], generated). The pair the fourth
// frame adds. Also the second LINK of the composed two-interval flow
// F13(x) = F12(x) + F23(x + F12(x)) -- composition keeps every search
// inside its own one-interval reach, which a direct two-interval search
// would exit exactly on fast content.
// =====================================================================

// =====================================================================
// SLOT 3 -> SLOT 2 flow chain ([quint], generated). Reverse of the above,
// closing the round trip on the composed flow's second link. An unchecked
// link is indistinguishable from real jerk, as an unchecked flow is from
// real acceleration.
// =====================================================================


// ---------------------------------------------------------------------
// Sixteenth-res coarse search, both directions in one dispatch: a 5-step descent with a 3x3 SAD window
// (COARSE_WINDOW_RADIUS) from several starts. Results in 1/16 texels: FLOW_S_*_CACHE .xy from zero, .zw from
// a second basin; FLOW_S_*_CACHE2 .xy from the previous pair's vector, .zw (PRODUCTION) from the global shift.
// Cached across repeated output frames sharing the same source pair: see CACHING at the top of this file.
// ---------------------------------------------------------------------
//!TEXTURE FLOW_S_CD_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_CD_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_DC_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_DC_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_S_CD_CACHE
//!BIND FLOW_S_CD_CACHE2
//!BIND FLOW_S_DC_CACHE
//!BIND FLOW_S_DC_CACHE2
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!BIND LUMA_D_S
//!BIND FLOW_E_DE_CACHE
//!BIND FLOW_E_ED_CACHE
//!SAVE FLOW_S_CD
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 4
//!DESC [quint] coarse flow search slot2->slot3 and slot3->slot2 (1/16 res) [fused: one dispatch] [foresight: fourth descent from the DE/ED 1/8 flow]

// Matching-window radius of the coarse SAD: 1 is a 3x3 window, a 48 px footprint at 1/16 res (the sad5x5 names
// predate it). A window that straddles a motion boundary spreads that motion into neighbouring static content;
// a narrower one spreads it less. Independent of local_contrast_5x5_s()'s fixed 5x5 window, which only decides
// whether there is enough texture to trust a match at all.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_s(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            s += abs(LUMA_C_S_tex(uv_a + o).r - LUMA_D_S_tex(uv_b + o).r);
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
            float v = LUMA_C_S_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
            s += abs(LUMA_D_S_tex(uv_b + o).r - LUMA_C_S_tex(uv_a + o).r);
        }
    }
    return s;
}
float local_contrast_5x5_s2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_D_S_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
// The B->A coarse search, run inside the A->B hook below (one dispatch); writes FLOW_S_DC_CACHE and _CACHE2.
void coarse_ba() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return;

    vec2 uv_b = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_DC_CACHE, coord).xy * LUMA_A_S_pt;
    vec2 fut_s = imageLoad(FLOW_E_ED_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;

    if (local_contrast_5x5_s2(uv_b) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_DC_CACHE, coord, result);
        imageStore(FLOW_S_DC_CACHE2, coord, result);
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
    float cost_f;
    vec2 off_f = descend_s2(uv_b, fut_s, cost_f);
    imageStore(FLOW_S_DC_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_DC_CACHE, coord, result);
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return imageLoad(FLOW_S_CD_CACHE, coord);
    coarse_ba();

    vec2 uv_a = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_CD_CACHE, coord).xy * LUMA_A_S_pt;
    vec2 fut_s = imageLoad(FLOW_E_DE_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;

    if (local_contrast_5x5_s(uv_a) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_CD_CACHE, coord, result);
        imageStore(FLOW_S_CD_CACHE2, coord, result);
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
    float cost_f;
    vec2 off_f = descend_s(uv_a, fut_s, cost_f);
    imageStore(FLOW_S_CD_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_CD_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_CD_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CD_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_CD
//!BIND FLOW_S_CD_CACHE2
//!BIND LUMA_A_S
//!BIND FLOW_E_DC_CACHE
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!BIND LUMA_D_S
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!BIND FLOW_E_DE_CACHE
//!BIND FLOW_E_ED_CACHE
//!SAVE FLOW_E_CD_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot3 (1/8 res) [foresight: fifth candidate and prior from the DE 1/8 flow]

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

float sad5x5_e(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_C_E_tex(uv_a + o).r - LUMA_D_E_tex(uv_b + o).r);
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
            float v = LUMA_C_E_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_C_S_tex(c).r;
            float b = 0.25 * (LUMA_C_E_tex(c + vec2(-0.25, -0.25) * LUMA_A_S_pt).r + LUMA_C_E_tex(c + vec2(0.25, -0.25) * LUMA_A_S_pt).r
                            + LUMA_C_E_tex(c + vec2(-0.25, 0.25) * LUMA_A_S_pt).r + LUMA_C_E_tex(c + vec2(0.25, 0.25) * LUMA_A_S_pt).r);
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
            float gx = LUMA_C_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_C_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_C_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_C_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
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
const float SEED_FUT_LAMBDA = 0.0;   // the prior toward the NEXT pair's flow: SEED_TEMP_LAMBDA mirrored in time
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_CD_CACHE, coord);

    vec2 uv_a = LUMA_A_E_pos;
    vec4 seeds = FLOW_S_CD_tex(snap_texel(uv_a, FLOW_S_CD_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed. The temporal seed (c) and prior (tl) count only where the previous pair's vector here
    // round-trips through the previous B->A field to within SEED_RT_MAX.
    vec2 prev_e = imageLoad(FLOW_E_CD_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_a + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_DC_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    // ---- the foresight seed: the next pair's flow at this texel, trusted where IT round-trips ----
    vec2 fut_e = imageLoad(FLOW_E_DE_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 fcoord = clamp(ivec2((uv_a + fut_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 fut_rev = imageLoad(FLOW_E_ED_CACHE, fcoord).xy * LUMA_A_E_pt;
    float rt_f = length((fut_e + fut_rev) / LUMA_A_E_pt);
    bool trusted_f = rt_f < SEED_RT_MAX && length(fut_e) > 0.0;
    float fl = trusted_f ? SEED_FUT_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_a, FLOW_S_CD_size) * FLOW_S_CD_size);
    vec2 base_off3 = imageLoad(FLOW_S_CD_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off4 = imageLoad(FLOW_S_CD_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
    float sad_a, sad_b, sad_c, sad_f;
    vec2 ref_a = refine_e(uv_a, base_off, sad_a);
    vec2 ref_b = refine_e(uv_a, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_a, base_off3, sad_c);
    vec2 ref_f = refine_e(uv_a, base_off4, sad_f);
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt) + fl * length((ref_a - fut_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt) + fl * length((ref_b - fut_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) + fl * length((ref_c - fut_e) / LUMA_A_E_pt) : 1.0e30;
    float score_f = trusted_f ? sad_f + SEED_MAG_LAMBDA * length(ref_f / LUMA_A_E_pt) + tl * length((ref_f - prev_e) / LUMA_A_E_pt) + fl * length((ref_f - fut_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    if (score_f < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_f; best_score = score_f; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_f;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt) + fl * length((ref_d - fut_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_CD_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_DC_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_DC_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_DC_CACHE
//!BIND FLOW_S_DC_CACHE2
//!BIND LUMA_B_S
//!BIND FLOW_E_CD_CACHE
//!BIND LUMA_A_S
//!BIND LUMA_C_S
//!BIND LUMA_D_S
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!BIND FLOW_E_ED_CACHE
//!BIND FLOW_E_DE_CACHE
//!SAVE FLOW_E_DC_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot2 (1/8 res) [foresight: fifth candidate and prior from the ED 1/8 flow]

// The B->A twin of the A->B pass above: frame B's block is the reference, the seeds come from FLOW_S_DC_CACHE and
// FLOW_S_DC_CACHE2, and the frame shift enters negated.

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// See COARSE_WINDOW_RADIUS in the A->B pass above.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_e2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_D_E_tex(uv_b + o).r - LUMA_C_E_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_e() in the A->B pass above.
float local_contrast_5x5_e2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_D_E_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_D_S_tex(c).r;
            float b = 0.25 * (LUMA_D_E_tex(c + vec2(-0.25, -0.25) * LUMA_B_S_pt).r + LUMA_D_E_tex(c + vec2(0.25, -0.25) * LUMA_B_S_pt).r
                            + LUMA_D_E_tex(c + vec2(-0.25, 0.25) * LUMA_B_S_pt).r + LUMA_D_E_tex(c + vec2(0.25, 0.25) * LUMA_B_S_pt).r);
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
            float gx = LUMA_D_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_D_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_D_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_D_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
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
const float SEED_FUT_LAMBDA = 0.0;   // the prior toward the NEXT pair's flow: SEED_TEMP_LAMBDA mirrored in time
vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_E_pos * LUMA_B_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_DC_CACHE, coord);

    vec2 uv_b = LUMA_B_E_pos;
    vec4 seeds = imageLoad(FLOW_S_DC_CACHE, ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed; the temporal seed and prior only where the previous flow round-trips (as in A->B).
    vec2 prev_e = imageLoad(FLOW_E_DC_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_b + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_CD_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    // ---- the foresight seed: the next pair's flow at this texel, trusted where IT round-trips ----
    vec2 fut_e = imageLoad(FLOW_E_ED_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 fcoord = clamp(ivec2((uv_b + fut_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 fut_rev = imageLoad(FLOW_E_DE_CACHE, fcoord).xy * LUMA_A_E_pt;
    float rt_f = length((fut_e + fut_rev) / LUMA_A_E_pt);
    bool trusted_f = rt_f < SEED_RT_MAX && length(fut_e) > 0.0;
    float fl = trusted_f ? SEED_FUT_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size);
    vec2 base_off3 = imageLoad(FLOW_S_DC_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off4 = imageLoad(FLOW_S_DC_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
    float sad_a, sad_b, sad_c, sad_f;
    vec2 ref_a = refine_e(uv_b, base_off, sad_a);
    vec2 ref_b = refine_e(uv_b, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_b, base_off3, sad_c);
    vec2 ref_f = refine_e(uv_b, base_off4, sad_f);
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt) + fl * length((ref_a - fut_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt) + fl * length((ref_b - fut_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) + fl * length((ref_c - fut_e) / LUMA_A_E_pt) : 1.0e30;
    float score_f = trusted_f ? sad_f + SEED_MAG_LAMBDA * length(ref_f / LUMA_A_E_pt) + tl * length((ref_f - prev_e) / LUMA_A_E_pt) + fl * length((ref_f - fut_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    if (score_f < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_f; best_score = score_f; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_f;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt) + fl * length((ref_d - fut_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_DC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_DC_PROP_ST1
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CD_RAW
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_DC_RAW
//!BIND FLOW_E_DC_PROP_ST1
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!SAVE FLOW_E_CD_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot2->slot3 (pass 1 of 3) [fused with its B->A twin: one dispatch]

// Each texel's vector becomes a weighted mean of itself and its 5x5 neighbours. A neighbour weighs its confidence
// (local luma contrast, saturating at PROP_CONF_FULL) over 1 + 0.5 * its L1 distance; the texel's own vector weighs
// PROP_SELF_WEIGHT times its confidence squared. Vectors from textured texels thus spread into flat ones, while a
// confident texel mostly keeps its own. The B->A result goes to FLOW_E_DC_PROP_ST1.
const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_C_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_DC_RAW_pos;
    vec2 own = FLOW_E_DC_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_DC_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_DC_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_DC_PROP_ST1, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_DC_PROP_ST1, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_CD_RAW_pos;
    vec2 own = FLOW_E_CD_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CD_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_CD_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_DC_PROP_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CD_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_DC_PROP_ST1
//!BIND FLOW_E_DC_PROP_ST2
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!SAVE FLOW_E_CD_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot2->slot3 (pass 2 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_C_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 own = imageLoad(FLOW_E_DC_PROP_ST1, ivec2(floor((FLOW_E_CD_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CD_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_DC_PROP_ST1, ivec2(floor((FLOW_E_CD_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_DC_PROP_ST2, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_DC_PROP_ST2, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 own = FLOW_E_CD_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CD_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_CD_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_DC_PROP_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CD_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_DC_PROP_ST2
//!BIND FLOW_E_DC_PROP_ST3
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!SAVE FLOW_E_CD_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot2->slot3 (pass 3 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_C_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 own = imageLoad(FLOW_E_DC_PROP_ST2, ivec2(floor((FLOW_E_CD_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CD_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_DC_PROP_ST2, ivec2(floor((FLOW_E_CD_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_DC_PROP_ST3, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_DC_PROP_ST3, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 own = FLOW_E_CD_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CD_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_CD_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_DC_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CD_RAW
//!BIND FLOW_E_CD_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_DC_RAW
//!BIND FLOW_E_DC_PROP_ST3
//!BIND FLOW_E_DC_ST
//!BIND LUMA_C_E
//!BIND LUMA_D_E
//!SAVE FLOW_E_CD
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] three-way data check slot2->slot3: propagated vs raw vs zero, ties to consensus on texture only [fused with its B->A twin: one dispatch]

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
            float l = LUMA_C_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_C_E_tex(uv + o).r - LUMA_D_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

float prop_conf_ba(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_D_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5_ba(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_B_E_pt;
            s += abs(LUMA_D_E_tex(uv + o).r - LUMA_C_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

void hook_ba() {
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 raw = FLOW_E_DC_RAW_tex(uv).xy;
    vec2 prop = imageLoad(FLOW_E_DC_PROP_ST3, ivec2(floor((FLOW_E_CD_PROP_size) * (uv)))).xy;
    if (prop == raw)
        { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(raw, 0.0, 0.0)); return; }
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
            { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        // The disagreement threshold scales with the flow, so that a fast translation whose consensus is diluted
        // by background votes near its edges is not mistaken for an alias (aliases sit texels apart at speeds of a
        // texel or two).
        if (length(prop - raw) > max(PROP_DISAGREE, PROP_DISAGREE_REL * length(raw)))
            { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
        if (s_prop <= best * (1.0 + PROP_CHECK_MARGIN) + 1e-4)
            { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), s_raw <= s_zero ? vec4(raw, 0.0, 0.0) : vec4(0.0)); return; }
    }
    // Flat: the propagated flow only if it strictly beats both, else zero.
    if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
        { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_DC_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_CD_PROP_pos;
    vec2 raw = FLOW_E_CD_RAW_tex(uv).xy;
    vec2 prop = FLOW_E_CD_PROP_tex(uv).xy;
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


//!TEXTURE FLOW_Q_CD_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_CD_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_CD
//!BIND LUMA_C_Q
//!BIND LUMA_D_Q
//!SAVE FLOW_Q_CD
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot3 (1/4 res)

// The seed is read at the centre of its 1/8-level texel, as at the S->E handoff above: a FLOW_E_CD texel is 8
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
            s += abs(LUMA_C_Q_tex(uv_a + o).r - LUMA_D_Q_tex(uv_b + o).r);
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
            float v = LUMA_C_Q_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_CD_CACHE, coord);

    vec2 uv_a = LUMA_A_Q_pos;
    vec2 base_off = FLOW_E_CD_tex(snap_texel(uv_a, FLOW_E_CD_size)).xy * 2.0 * LUMA_A_Q_pt;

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
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_CD_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_Q_DC_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_DC_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_DC_ST
//!BIND FLOW_E_CD
//!BIND LUMA_C_Q
//!BIND LUMA_D_Q
//!SAVE FLOW_Q_DC
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot2 (1/4 res)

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
            s += abs(LUMA_D_Q_tex(uv_b + o).r - LUMA_C_Q_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_q() in the A->B pass above.
float local_contrast_5x5_q2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_D_Q_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_Q_pos * LUMA_B_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_DC_CACHE, coord);

    vec2 uv_b = LUMA_B_Q_pos;
    vec2 base_off = imageLoad(FLOW_E_DC_ST, ivec2(floor((FLOW_E_CD_size) * (snap_texel(uv_b, FLOW_E_CD_size))))).xy * 2.0 * LUMA_A_Q_pt;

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
        }
    }
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_DC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_CD_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_CD_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_CD
//!BIND LUMA_C_H
//!BIND LUMA_D_H
//!SAVE FLOW_H_CD
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot3 (half res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_Q_CD texel (4 full-res px),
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
            s += abs(LUMA_C_H_tex(uv + d).r - LUMA_C_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_C_H_tex(uv_a + o).r - LUMA_D_H_tex(uv_b + o).r);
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
            float v = LUMA_C_H_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_H_pos * LUMA_A_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_CD_CACHE, coord);

    vec2 uv_a = LUMA_A_H_pos;
    vec2 base_off = FLOW_Q_CD_tex(snap_texel(uv_a, FLOW_Q_CD_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_CD_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_DC_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_DC_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_DC
//!BIND LUMA_C_H
//!BIND LUMA_D_H
//!SAVE FLOW_H_DC
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot2 (half res)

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
            s += abs(LUMA_D_H_tex(uv + d).r - LUMA_D_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_D_H_tex(uv_b + o).r - LUMA_C_H_tex(uv_a + o).r);
        }
    }
    return s;
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_h2() is not called.

float local_contrast_3x3_h2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_D_H_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_H_pos * LUMA_B_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_DC_CACHE, coord);

    vec2 uv_b = LUMA_B_H_pos;
    vec2 base_off = FLOW_Q_DC_tex(snap_texel(uv_b, FLOW_Q_DC_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_DC_CACHE, coord, result);
    return result;
}


// ---------------------------------------------------------------------
// Vector median filter on both flow fields: rejects outlier vectors that disagree with their neighbourhood
// (typical of ambiguous content such as smoke or particles) while keeping real motion boundaries, which a blur
// would smear.
// ---------------------------------------------------------------------
// Pass 1 (both directions, one dispatch) feeds only pass 2, so it keeps no cache: when the pair is unchanged it
// writes zeros, which pass 2 never reads, and skips the 9 x 9 distance sums.
//!TEXTURE FLOW_H_DC_M1_ST
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_CD
//!BIND FLOW_H_DC
//!BIND FLOW_H_DC_M1_ST
//!SAVE FLOW_H_CD
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot2->slot3 (pass 1) [fused with its B->A twin: one dispatch]
// B->A pass 1, run inside the A->B pass's dispatch; its result goes to FLOW_H_DC_M1_ST.
void hook_ba() {
    if (!pair_changed)
        { imageStore(FLOW_H_DC_M1_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_DC_pt;
            v[n++] = FLOW_H_DC_tex(FLOW_H_DC_pos + o).xy;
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

    { imageStore(FLOW_H_DC_M1_ST, ivec2(gl_FragCoord.xy), vec4(best, 0.0, 0.0)); return; }
}

// A->B pass 1, after hook_ba() has run the B->A pass 1; saved to FLOW_H_CD for pass 2.
vec4 hook() {
    hook_ba();
    if (!pair_changed)
        return vec4(0.0);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_CD_pt;
            v[n++] = FLOW_H_CD_tex(FLOW_H_CD_pos + o).xy;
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
//!TEXTURE FLOW_H_CD_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_CD_MEDIAN_CACHE
//!BIND FLOW_H_CD
//!SAVE FLOW_H_CD
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot2->slot3 (pass 2)
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_CD_pos * FLOW_H_CD_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_CD_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_CD_pt;
            v[n++] = FLOW_H_CD_tex(FLOW_H_CD_pos + o).xy;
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
    imageStore(FLOW_H_CD_MEDIAN_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_DC_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_DC_MEDIAN_CACHE
//!BIND FLOW_H_DC_M1_ST
//!BIND FLOW_H_CD
//!SAVE FLOW_H_DC
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot3->slot2 (pass 2)
// B->A pass 2 reads pass 1's B->A result from FLOW_H_DC_M1_ST (the same grid as FLOW_H_CD).
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_CD_pos * FLOW_H_CD_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_DC_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_CD_pt;
            v[n++] = imageLoad(FLOW_H_DC_M1_ST, ivec2(floor((FLOW_H_CD_size) * (FLOW_H_CD_pos + o)))).xy;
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
    imageStore(FLOW_H_DC_MEDIAN_CACHE, coord, result);
    return result;
}
// =====================================================================
// SLOT 1 -> SLOT 2 flow chain ([quint], generated). The core's slot-0 ->
// slot-1 chain with the luma pair shifted along by one: the pair the
// tridirectional shader adds.
// =====================================================================

// =====================================================================
// SLOT 2 -> SLOT 1 flow chain ([quint], generated). Reverse of the above,
// for round-trip validation of the slot-1 anchor's forward flow and of
// slot 2's backward flow.
// =====================================================================


// ---------------------------------------------------------------------
// Sixteenth-res coarse search, both directions in one dispatch: a 5-step descent with a 3x3 SAD window
// (COARSE_WINDOW_RADIUS) from several starts. Results in 1/16 texels: FLOW_S_*_CACHE .xy from zero, .zw from
// a second basin; FLOW_S_*_CACHE2 .xy from the previous pair's vector, .zw (PRODUCTION) from the global shift.
// Cached across repeated output frames sharing the same source pair: see CACHING at the top of this file.
// ---------------------------------------------------------------------
//!TEXTURE FLOW_S_BC_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_BC_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_CB_CACHE
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!TEXTURE FLOW_S_CB_CACHE2
//!SIZE 240 135
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_S_BC_CACHE
//!BIND FLOW_S_BC_CACHE2
//!BIND FLOW_S_CB_CACHE
//!BIND FLOW_S_CB_CACHE2
//!BIND LUMA_A_S
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!BIND FLOW_E_CD_CACHE
//!BIND FLOW_E_DC_CACHE
//!SAVE FLOW_S_BC
//!WIDTH HOOKED.w 16 /
//!HEIGHT HOOKED.h 16 /
//!COMPONENTS 4
//!DESC [quint] coarse flow search slot1->slot2 and slot2->slot1 (1/16 res) [fused: one dispatch] [foresight: fourth descent from the CD/DC 1/8 flow]

// Matching-window radius of the coarse SAD: 1 is a 3x3 window, a 48 px footprint at 1/16 res (the sad5x5 names
// predate it). A window that straddles a motion boundary spreads that motion into neighbouring static content;
// a narrower one spreads it less. Independent of local_contrast_5x5_s()'s fixed 5x5 window, which only decides
// whether there is enough texture to trust a match at all.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_s(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_S_pt;
            s += abs(LUMA_B_S_tex(uv_a + o).r - LUMA_C_S_tex(uv_b + o).r);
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
            float v = LUMA_B_S_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
            s += abs(LUMA_C_S_tex(uv_b + o).r - LUMA_B_S_tex(uv_a + o).r);
        }
    }
    return s;
}
float local_contrast_5x5_s2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_C_S_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_S_pt).r;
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
// The B->A coarse search, run inside the A->B hook below (one dispatch); writes FLOW_S_CB_CACHE and _CACHE2.
void coarse_ba() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return;

    vec2 uv_b = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_CB_CACHE, coord).xy * LUMA_A_S_pt;
    vec2 fut_s = imageLoad(FLOW_E_DC_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;

    if (local_contrast_5x5_s2(uv_b) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_CB_CACHE, coord, result);
        imageStore(FLOW_S_CB_CACHE2, coord, result);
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
    float cost_f;
    vec2 off_f = descend_s2(uv_b, fut_s, cost_f);
    imageStore(FLOW_S_CB_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_CB_CACHE, coord, result);
}
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_S_pos * LUMA_A_S_size);
    if (!pair_changed)
        return imageLoad(FLOW_S_BC_CACHE, coord);
    coarse_ba();

    vec2 uv_a = LUMA_A_S_pos;
    vec2 prev_s = imageLoad(FLOW_S_BC_CACHE, coord).xy * LUMA_A_S_pt;
    vec2 fut_s = imageLoad(FLOW_E_CD_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;

    if (local_contrast_5x5_s(uv_a) < MIN_CONTRAST) {
        vec4 result = vec4(0.0);
        imageStore(FLOW_S_BC_CACHE, coord, result);
        imageStore(FLOW_S_BC_CACHE2, coord, result);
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
    float cost_f;
    vec2 off_f = descend_s(uv_a, fut_s, cost_f);
    imageStore(FLOW_S_BC_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));
    vec4 result = vec4(off_a / LUMA_A_S_pt, off_b / LUMA_A_S_pt);
    imageStore(FLOW_S_BC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_BC_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BC_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_BC
//!BIND FLOW_S_BC_CACHE2
//!BIND LUMA_A_S
//!BIND FLOW_E_CB_CACHE
//!BIND LUMA_B_S
//!BIND LUMA_C_S
//!BIND LUMA_C_E
//!BIND FLOW_E_CD_CACHE
//!BIND FLOW_E_DC_CACHE
//!SAVE FLOW_E_BC_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot1->slot2 (1/8 res) [foresight: fifth candidate and prior from the CD 1/8 flow]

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

float sad5x5_e(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_B_E_tex(uv_a + o).r - LUMA_C_E_tex(uv_b + o).r);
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
            float v = LUMA_B_E_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_B_S_tex(c).r;
            float b = 0.25 * (LUMA_B_E_tex(c + vec2(-0.25, -0.25) * LUMA_A_S_pt).r + LUMA_B_E_tex(c + vec2(0.25, -0.25) * LUMA_A_S_pt).r
                            + LUMA_B_E_tex(c + vec2(-0.25, 0.25) * LUMA_A_S_pt).r + LUMA_B_E_tex(c + vec2(0.25, 0.25) * LUMA_A_S_pt).r);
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
const float SEED_FUT_LAMBDA = 0.0;   // the prior toward the NEXT pair's flow: SEED_TEMP_LAMBDA mirrored in time
vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_E_pos * LUMA_A_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_BC_CACHE, coord);

    vec2 uv_a = LUMA_A_E_pos;
    vec4 seeds = FLOW_S_BC_tex(snap_texel(uv_a, FLOW_S_BC_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed. The temporal seed (c) and prior (tl) count only where the previous pair's vector here
    // round-trips through the previous B->A field to within SEED_RT_MAX.
    vec2 prev_e = imageLoad(FLOW_E_BC_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_a + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_CB_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    // ---- the foresight seed: the next pair's flow at this texel, trusted where IT round-trips ----
    vec2 fut_e = imageLoad(FLOW_E_CD_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 fcoord = clamp(ivec2((uv_a + fut_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 fut_rev = imageLoad(FLOW_E_DC_CACHE, fcoord).xy * LUMA_A_E_pt;
    float rt_f = length((fut_e + fut_rev) / LUMA_A_E_pt);
    bool trusted_f = rt_f < SEED_RT_MAX && length(fut_e) > 0.0;
    float fl = trusted_f ? SEED_FUT_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_a, FLOW_S_BC_size) * FLOW_S_BC_size);
    vec2 base_off3 = imageLoad(FLOW_S_BC_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off4 = imageLoad(FLOW_S_BC_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
    float sad_a, sad_b, sad_c, sad_f;
    vec2 ref_a = refine_e(uv_a, base_off, sad_a);
    vec2 ref_b = refine_e(uv_a, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_a, base_off3, sad_c);
    vec2 ref_f = refine_e(uv_a, base_off4, sad_f);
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt) + fl * length((ref_a - fut_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt) + fl * length((ref_b - fut_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) + fl * length((ref_c - fut_e) / LUMA_A_E_pt) : 1.0e30;
    float score_f = trusted_f ? sad_f + SEED_MAG_LAMBDA * length(ref_f / LUMA_A_E_pt) + tl * length((ref_f - prev_e) / LUMA_A_E_pt) + fl * length((ref_f - fut_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    if (score_f < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_f; best_score = score_f; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_f;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt) + fl * length((ref_d - fut_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_BC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_CB_CACHE
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_CB_CACHE
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_S_CB_CACHE
//!BIND FLOW_S_CB_CACHE2
//!BIND LUMA_B_S
//!BIND FLOW_E_BC_CACHE
//!BIND LUMA_A_S
//!BIND LUMA_C_S
//!BIND LUMA_C_E
//!BIND FLOW_E_DC_CACHE
//!BIND FLOW_E_CD_CACHE
//!SAVE FLOW_E_CB_RAW
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot1 (1/8 res) [foresight: fifth candidate and prior from the DC 1/8 flow]

// The B->A twin of the A->B pass above: frame B's block is the reference, the seeds come from FLOW_S_CB_CACHE and
// FLOW_S_CB_CACHE2, and the frame shift enters negated.

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// See COARSE_WINDOW_RADIUS in the A->B pass above.
const int COARSE_WINDOW_RADIUS = 1;

float sad5x5_e2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -COARSE_WINDOW_RADIUS; y <= COARSE_WINDOW_RADIUS; y++) {
        for (int x = -COARSE_WINDOW_RADIUS; x <= COARSE_WINDOW_RADIUS; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_C_E_tex(uv_b + o).r - LUMA_B_E_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_e() in the A->B pass above.
float local_contrast_5x5_e2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_C_E_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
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
            float p = LUMA_C_S_tex(c).r;
            float b = 0.25 * (LUMA_C_E_tex(c + vec2(-0.25, -0.25) * LUMA_B_S_pt).r + LUMA_C_E_tex(c + vec2(0.25, -0.25) * LUMA_B_S_pt).r
                            + LUMA_C_E_tex(c + vec2(-0.25, 0.25) * LUMA_B_S_pt).r + LUMA_C_E_tex(c + vec2(0.25, 0.25) * LUMA_B_S_pt).r);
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
            float gx = LUMA_C_E_tex(c + vec2(LUMA_A_E_pt.x, 0.0)).r - LUMA_C_E_tex(c - vec2(LUMA_A_E_pt.x, 0.0)).r;
            float gy = LUMA_C_E_tex(c + vec2(0.0, LUMA_A_E_pt.y)).r - LUMA_C_E_tex(c - vec2(0.0, LUMA_A_E_pt.y)).r;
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
const float SEED_FUT_LAMBDA = 0.0;   // the prior toward the NEXT pair's flow: SEED_TEMP_LAMBDA mirrored in time
vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_E_pos * LUMA_B_E_size);
    if (!pair_changed)
        return imageLoad(FLOW_E_CB_CACHE, coord);

    vec2 uv_b = LUMA_B_E_pos;
    vec4 seeds = imageLoad(FLOW_S_CB_CACHE, ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size));
    vec2 base_off = seeds.xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off2 = seeds.zw * 2.0 * LUMA_A_E_pt;

    // Refine each coarse seed; the temporal seed and prior only where the previous flow round-trips (as in A->B).
    vec2 prev_e = imageLoad(FLOW_E_CB_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 rcoord = clamp(ivec2((uv_b + prev_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 prev_rev = imageLoad(FLOW_E_BC_CACHE, rcoord).xy * LUMA_A_E_pt;
    float rt = length((prev_e + prev_rev) / LUMA_A_E_pt);
    bool trusted = rt < SEED_RT_MAX && length(prev_e) > 0.0;
    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;
    // ---- the foresight seed: the next pair's flow at this texel, trusted where IT round-trips ----
    vec2 fut_e = imageLoad(FLOW_E_DC_CACHE, coord).xy * LUMA_A_E_pt;
    ivec2 fcoord = clamp(ivec2((uv_b + fut_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);
    vec2 fut_rev = imageLoad(FLOW_E_CD_CACHE, fcoord).xy * LUMA_A_E_pt;
    float rt_f = length((fut_e + fut_rev) / LUMA_A_E_pt);
    bool trusted_f = rt_f < SEED_RT_MAX && length(fut_e) > 0.0;
    float fl = trusted_f ? SEED_FUT_LAMBDA : 0.0;
    ivec2 scoord = ivec2(snap_texel(uv_b, LUMA_B_S_size) * LUMA_B_S_size);
    vec2 base_off3 = imageLoad(FLOW_S_CB_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;
    vec2 base_off4 = imageLoad(FLOW_S_CB_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;
    float sad_a, sad_b, sad_c, sad_f;
    vec2 ref_a = refine_e(uv_b, base_off, sad_a);
    vec2 ref_b = refine_e(uv_b, base_off2, sad_b);
    vec2 ref_c = refine_e(uv_b, base_off3, sad_c);
    vec2 ref_f = refine_e(uv_b, base_off4, sad_f);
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
    float score_a = sad_a + SEED_MAG_LAMBDA * length(ref_a / LUMA_A_E_pt) + tl * length((ref_a - prev_e) / LUMA_A_E_pt) + fl * length((ref_a - fut_e) / LUMA_A_E_pt);
    float score_b = sad_b + SEED_MAG_LAMBDA * length(ref_b / LUMA_A_E_pt) + tl * length((ref_b - prev_e) / LUMA_A_E_pt) + fl * length((ref_b - fut_e) / LUMA_A_E_pt);
    float score_c = trusted ? sad_c + SEED_MAG_LAMBDA * length(ref_c / LUMA_A_E_pt) + tl * length((ref_c - prev_e) / LUMA_A_E_pt) + fl * length((ref_c - fut_e) / LUMA_A_E_pt) : 1.0e30;
    float score_f = trusted_f ? sad_f + SEED_MAG_LAMBDA * length(ref_f / LUMA_A_E_pt) + tl * length((ref_f - prev_e) / LUMA_A_E_pt) + fl * length((ref_f - fut_e) / LUMA_A_E_pt) : 1.0e30;
    const float TIE_MARGIN = 1.0e-4;
    vec2 best_off = ref_a;
    float best_score = score_a;
    if (score_b < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_b; best_score = score_b; }
    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }
    if (score_f < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_f; best_score = score_f; }
    float best_sad = (best_off == ref_a) ? sad_a : (best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_f;
    if (d_ok) {
        if (moire > MOIRE_MIN) {
            float score_d = sad_d + SEED_MAG_LAMBDA * length(ref_d / LUMA_A_E_pt) + tl * length((ref_d - prev_e) / LUMA_A_E_pt) + fl * length((ref_d - fut_e) / LUMA_A_E_pt);
            if (score_d < best_score * (1.0 - TIE_MARGIN)) best_off = ref_d;
        } else if (sad_d < best_sad * (1.0 - ZERO_SEED_MARGIN)) {
            best_off = ref_d;
        }
    }
    vec4 result = vec4(best_off / LUMA_A_E_pt, 0.0, 0.0);
    imageStore(FLOW_E_CB_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_E_CB_PROP_ST1
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BC_RAW
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_CB_RAW
//!BIND FLOW_E_CB_PROP_ST1
//!BIND LUMA_C_E
//!SAVE FLOW_E_BC_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot1->slot2 (pass 1 of 3) [fused with its B->A twin: one dispatch]

// Each texel's vector becomes a weighted mean of itself and its 5x5 neighbours. A neighbour weighs its confidence
// (local luma contrast, saturating at PROP_CONF_FULL) over 1 + 0.5 * its L1 distance; the texel's own vector weighs
// PROP_SELF_WEIGHT times its confidence squared. Vectors from textured texels thus spread into flat ones, while a
// confident texel mostly keeps its own. The B->A result goes to FLOW_E_CB_PROP_ST1.
const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_CB_RAW_pos;
    vec2 own = FLOW_E_CB_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_CB_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_CB_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_CB_PROP_ST1, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_CB_PROP_ST1, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_BC_RAW_pos;
    vec2 own = FLOW_E_BC_RAW_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BC_RAW_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_BC_RAW_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_CB_PROP_ST2
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BC_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_CB_PROP_ST1
//!BIND FLOW_E_CB_PROP_ST2
//!BIND LUMA_C_E
//!SAVE FLOW_E_BC_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot1->slot2 (pass 2 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 own = imageLoad(FLOW_E_CB_PROP_ST1, ivec2(floor((FLOW_E_BC_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BC_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_CB_PROP_ST1, ivec2(floor((FLOW_E_BC_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_CB_PROP_ST2, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_CB_PROP_ST2, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 own = FLOW_E_BC_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BC_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_BC_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_CB_PROP_ST3
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BC_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_CB_PROP_ST2
//!BIND FLOW_E_CB_PROP_ST3
//!BIND LUMA_C_E
//!SAVE FLOW_E_BC_PROP
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] contrast-weighted flow propagation slot1->slot2 (pass 3 of 3) [fused with its B->A twin: one dispatch]

const float PROP_SELF_WEIGHT = 8.0;
const float PROP_CONF_FULL   = 0.08;

float prop_conf(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

void hook_ba() {
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 own = imageLoad(FLOW_E_CB_PROP_ST2, ivec2(floor((FLOW_E_BC_PROP_size) * (uv)))).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BC_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * imageLoad(FLOW_E_CB_PROP_ST2, ivec2(floor((FLOW_E_BC_PROP_size) * (uv + o)))).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        { imageStore(FLOW_E_CB_PROP_ST3, ivec2(gl_FragCoord.xy), vec4(own, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_CB_PROP_ST3, ivec2(gl_FragCoord.xy), vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 own = FLOW_E_BC_PROP_tex(uv).xy;
    float c_own = prop_conf(uv);
    vec2 acc = vec2(0.0);
    float wsum = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(float(x), float(y)) * FLOW_E_BC_PROP_pt;
            float w = prop_conf(uv + o) / (1.0 + 0.5 * float(abs(x) + abs(y)));
            acc += w * FLOW_E_BC_PROP_tex(uv + o).xy;
            wsum += w;
        }
    float w_own = PROP_SELF_WEIGHT * c_own * c_own;
    if (wsum + w_own <= 0.0)
        return vec4(own, 0.0, 0.0);
    return vec4((w_own * own + acc) / (w_own + wsum), 0.0, 0.0);
}


//!TEXTURE FLOW_E_CB_ST
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_E_BC_RAW
//!BIND FLOW_E_BC_PROP
//!BIND LUMA_A_E
//!BIND LUMA_B_E
//!BIND FLOW_E_CB_RAW
//!BIND FLOW_E_CB_PROP_ST3
//!BIND FLOW_E_CB_ST
//!BIND LUMA_C_E
//!SAVE FLOW_E_BC
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!COMPONENTS 2
//!DESC [prop12] three-way data check slot1->slot2: propagated vs raw vs zero, ties to consensus on texture only [fused with its B->A twin: one dispatch]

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
            float l = LUMA_B_E_tex(uv + vec2(float(x), float(y)) * LUMA_A_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_E_pt;
            s += abs(LUMA_B_E_tex(uv + o).r - LUMA_C_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

float prop_conf_ba(vec2 uv) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float l = LUMA_C_E_tex(uv + vec2(float(x), float(y)) * LUMA_B_E_pt).r;
            lo = min(lo, l); hi = max(hi, l);
        }
    return clamp((hi - lo) / PROP_CONF_FULL, 0.0, 1.0);
}

float sad5_ba(vec2 uv, vec2 flow_uv) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_B_E_pt;
            s += abs(LUMA_C_E_tex(uv + o).r - LUMA_B_E_tex(uv + o + flow_uv).r);
        }
    return s;
}

void hook_ba() {
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 raw = FLOW_E_CB_RAW_tex(uv).xy;
    vec2 prop = imageLoad(FLOW_E_CB_PROP_ST3, ivec2(floor((FLOW_E_BC_PROP_size) * (uv)))).xy;
    if (prop == raw)
        { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(raw, 0.0, 0.0)); return; }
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
            { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        // The disagreement threshold scales with the flow, so that a fast translation whose consensus is diluted
        // by background votes near its edges is not mistaken for an alias (aliases sit texels apart at speeds of a
        // texel or two).
        if (length(prop - raw) > max(PROP_DISAGREE, PROP_DISAGREE_REL * length(raw)))
            { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
        if (s_prop <= best * (1.0 + PROP_CHECK_MARGIN) + 1e-4)
            { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
        { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), s_raw <= s_zero ? vec4(raw, 0.0, 0.0) : vec4(0.0)); return; }
    }
    // Flat: the propagated flow only if it strictly beats both, else zero.
    if (s_prop < best * (1.0 - PROP_CHECK_MARGIN) - 1e-4)
        { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(prop, 0.0, 0.0)); return; }
    { imageStore(FLOW_E_CB_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }
}
vec4 hook() {
    hook_ba();
    vec2 uv = FLOW_E_BC_PROP_pos;
    vec2 raw = FLOW_E_BC_RAW_tex(uv).xy;
    vec2 prop = FLOW_E_BC_PROP_tex(uv).xy;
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


//!TEXTURE FLOW_Q_BC_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_BC_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_BC
//!BIND LUMA_C_Q
//!SAVE FLOW_Q_BC
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot1->slot2 (1/4 res)

// The seed is read at the centre of its 1/8-level texel, as at the S->E handoff above: a FLOW_E_BC texel is 8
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
            s += abs(LUMA_B_Q_tex(uv_a + o).r - LUMA_C_Q_tex(uv_b + o).r);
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
            float v = LUMA_B_Q_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_Q_pos * LUMA_A_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_BC_CACHE, coord);

    vec2 uv_a = LUMA_A_Q_pos;
    vec2 base_off = FLOW_E_BC_tex(snap_texel(uv_a, FLOW_E_BC_size)).xy * 2.0 * LUMA_A_Q_pt;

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
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_BC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_Q_CB_CACHE
//!SIZE 960 540
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_Q_CB_CACHE
//!BIND LUMA_A_Q
//!BIND LUMA_B_Q
//!BIND FLOW_E_CB_ST
//!BIND FLOW_E_BC
//!BIND LUMA_C_Q
//!SAVE FLOW_Q_CB
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot1 (1/4 res)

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
            s += abs(LUMA_C_Q_tex(uv_b + o).r - LUMA_B_Q_tex(uv_a + o).r);
        }
    }
    return s;
}

// See local_contrast_5x5_q() in the A->B pass above.
float local_contrast_5x5_q2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            float v = LUMA_C_Q_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_Q_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_Q_pos * LUMA_B_Q_size);
    if (!pair_changed)
        return imageLoad(FLOW_Q_CB_CACHE, coord);

    vec2 uv_b = LUMA_B_Q_pos;
    vec2 base_off = imageLoad(FLOW_E_CB_ST, ivec2(floor((FLOW_E_BC_size) * (snap_texel(uv_b, FLOW_E_BC_size))))).xy * 2.0 * LUMA_A_Q_pt;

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
        }
    }
    vec4 result = vec4(best_off / LUMA_A_Q_pt, 0.0, 0.0);
    imageStore(FLOW_Q_CB_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_BC_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_BC_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_BC
//!BIND LUMA_C_H
//!SAVE FLOW_H_BC
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot1->slot2 (half res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_Q_BC texel (4 full-res px),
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
            s += abs(LUMA_B_H_tex(uv + d).r - LUMA_B_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_B_H_tex(uv_a + o).r - LUMA_C_H_tex(uv_b + o).r);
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
            float v = LUMA_B_H_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_H_pos * LUMA_A_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_BC_CACHE, coord);

    vec2 uv_a = LUMA_A_H_pos;
    vec2 base_off = FLOW_Q_BC_tex(snap_texel(uv_a, FLOW_Q_BC_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_BC_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_CB_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_CB_CACHE
//!BIND LUMA_A_H
//!BIND LUMA_B_H
//!BIND FLOW_Q_CB
//!BIND LUMA_C_H
//!SAVE FLOW_H_CB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot1 (half res)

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
            s += abs(LUMA_C_H_tex(uv + d).r - LUMA_C_H_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad3x3_h2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_H_pt;
            s += abs(LUMA_C_H_tex(uv_b + o).r - LUMA_B_H_tex(uv_a + o).r);
        }
    }
    return s;
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_h2() is not called.

float local_contrast_3x3_h2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_C_H_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_H_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_H_pos * LUMA_B_H_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_CB_CACHE, coord);

    vec2 uv_b = LUMA_B_H_pos;
    vec2 base_off = FLOW_Q_CB_tex(snap_texel(uv_b, FLOW_Q_CB_size)).xy * 2.0 * LUMA_A_H_pt;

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
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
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
    imageStore(FLOW_H_CB_CACHE, coord, result);
    return result;
}


// ---------------------------------------------------------------------
// Vector median filter on both flow fields: rejects outlier vectors that disagree with their neighbourhood
// (typical of ambiguous content such as smoke or particles) while keeping real motion boundaries, which a blur
// would smear.
// ---------------------------------------------------------------------
// Pass 1 (both directions, one dispatch) feeds only pass 2, so it keeps no cache: when the pair is unchanged it
// writes zeros, which pass 2 never reads, and skips the 9 x 9 distance sums.
//!TEXTURE FLOW_H_CB_M1_ST
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_BC
//!BIND FLOW_H_CB
//!BIND FLOW_H_CB_M1_ST
//!SAVE FLOW_H_BC
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot1->slot2 (pass 1) [fused with its B->A twin: one dispatch]
// B->A pass 1, run inside the A->B pass's dispatch; its result goes to FLOW_H_CB_M1_ST.
void hook_ba() {
    if (!pair_changed)
        { imageStore(FLOW_H_CB_M1_ST, ivec2(gl_FragCoord.xy), vec4(0.0)); return; }

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_CB_pt;
            v[n++] = FLOW_H_CB_tex(FLOW_H_CB_pos + o).xy;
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

    { imageStore(FLOW_H_CB_M1_ST, ivec2(gl_FragCoord.xy), vec4(best, 0.0, 0.0)); return; }
}

// A->B pass 1, after hook_ba() has run the B->A pass 1; saved to FLOW_H_BC for pass 2.
vec4 hook() {
    hook_ba();
    if (!pair_changed)
        return vec4(0.0);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_BC_pt;
            v[n++] = FLOW_H_BC_tex(FLOW_H_BC_pos + o).xy;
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
//!TEXTURE FLOW_H_BC_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_BC_MEDIAN_CACHE
//!BIND FLOW_H_BC
//!SAVE FLOW_H_BC
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot1->slot2 (pass 2)
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_BC_pos * FLOW_H_BC_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_BC_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_BC_pt;
            v[n++] = FLOW_H_BC_tex(FLOW_H_BC_pos + o).xy;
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
    imageStore(FLOW_H_BC_MEDIAN_CACHE, coord, result);
    return result;
}


//!TEXTURE FLOW_H_CB_MEDIAN_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_H_CB_MEDIAN_CACHE
//!BIND FLOW_H_CB_M1_ST
//!BIND FLOW_H_BC
//!SAVE FLOW_H_CB
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!COMPONENTS 2
//!DESC [quint] vector median filter on flow slot2->slot1 (pass 2)
// B->A pass 2 reads pass 1's B->A result from FLOW_H_CB_M1_ST (the same grid as FLOW_H_BC).
vec4 hook() {
    ivec2 coord = ivec2(FLOW_H_BC_pos * FLOW_H_BC_size);
    if (!pair_changed)
        return imageLoad(FLOW_H_CB_MEDIAN_CACHE, coord);

    vec2 v[9];
    int n = 0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)) * FLOW_H_BC_pt;
            v[n++] = imageLoad(FLOW_H_CB_M1_ST, ivec2(floor((FLOW_H_BC_size) * (FLOW_H_BC_pos + o)))).xy;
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
    imageStore(FLOW_H_CB_MEDIAN_CACHE, coord, result);
    return result;
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_A_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [quint] slot 0 luma at full res
vec4 hook() {
    return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_B_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [quint] slot 1 luma at full res
vec4 hook() {
    return vec4(dot(FRAME1_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_C_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [quint] slot 2 luma at full res
vec4 hook() {
    return vec4(dot(FRAME2_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_D_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [quint] slot 3 luma at full res
vec4 hook() {
    return vec4(dot(FRAME3_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!SAVE LUMA_E_F
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 1
//!DESC [quint] slot 4 luma at full res
vec4 hook() {
    return vec4(dot(FRAME4_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0, 0, 0);
}

//!TEXTURE FLOW_F_AB_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_AB_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_AB
//!SAVE FLOW_F_AB
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow A->B (full res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_H_AB texel (4 full-res px),
// since a bilinear read would smear a motion boundary by about 4 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// 3x3 SADs at half res: A against A itself shifted by o (SUBPEL_SELFREF), and A against B.
float sad5x5_f_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_A_F_tex(uv + d).r - LUMA_A_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_A_F_tex(uv_a + o).r - LUMA_B_F_tex(uv_b + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// This level has no low-contrast gate (the 1/16 level keeps its MIN_CONTRAST gate, 0.02, and explains it), so
// local_contrast_3x3_f() is not called.

float local_contrast_3x3_f(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_A_F_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_F_pos * LUMA_A_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_AB_CACHE, coord);

    vec2 uv_a = LUMA_A_F_pos;
    vec2 base_off = FLOW_H_AB_tex(snap_texel(uv_a, FLOW_H_AB_size)).xy * 2.0 * LUMA_A_F_pt;

    // Search radius (half-res texels) and step-length penalty, as at the 1/8 and 1/4 levels: the penalty favours
    // the seed on near-ties.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f(uv_a, uv_a + off)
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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f(uv_a, uv_a + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f(uv_a, uv_a + best_off - ex);
        float cxp = sad5x5_f(uv_a, uv_a + best_off + ex);
        float cym = sad5x5_f(uv_a, uv_a + best_off - ey);
        float cyp = sad5x5_f(uv_a, uv_a + best_off + ey);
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
            float sxm = sad5x5_f_self(uv_a, -ex), sxp = sad5x5_f_self(uv_a, ex);
            float sym = sad5x5_f_self(uv_a, -ey), syp = sad5x5_f_self(uv_a, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_AB_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_BA_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_BA_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_BA
//!SAVE FLOW_F_BA
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow B->A (full res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// As in the A->B pass with the frames swapped: B against B shifted (SUBPEL_SELFREF), and B against A.
float sad5x5_f2_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_B_F_tex(uv + d).r - LUMA_B_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_B_F_tex(uv_b + o).r - LUMA_A_F_tex(uv_a + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_f2() is not called.

float local_contrast_3x3_f2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_B_F_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_F_pos * LUMA_B_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_BA_CACHE, coord);

    vec2 uv_b = LUMA_B_F_pos;
    vec2 base_off = FLOW_H_BA_tex(snap_texel(uv_b, FLOW_H_BA_size)).xy * 2.0 * LUMA_A_F_pt;

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT, SUBPEL_FIT and SUBPEL_SELFREF: as in the A->B pass above.
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f2(uv_b, uv_b + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f2(uv_b, uv_b + best_off - ex);
        float cxp = sad5x5_f2(uv_b, uv_b + best_off + ex);
        float cym = sad5x5_f2(uv_b, uv_b + best_off - ey);
        float cyp = sad5x5_f2(uv_b, uv_b + best_off + ey);
        // See TWO FITS in the A->B pass above. SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad5x5_f2_self(uv_b, -ex), sxp = sad5x5_f2_self(uv_b, ex);
            float sym = sad5x5_f2_self(uv_b, -ey), syp = sad5x5_f2_self(uv_b, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_BA_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_BC_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_BC_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_BC
//!BIND LUMA_C_F
//!SAVE FLOW_F_BC
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot1->slot2 (full res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_H_BC texel (4 full-res px),
// since a bilinear read would smear a motion boundary by about 4 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// 3x3 SADs at half res: A against A itself shifted by o (SUBPEL_SELFREF), and A against B.
float sad5x5_f_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_B_F_tex(uv + d).r - LUMA_B_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_B_F_tex(uv_a + o).r - LUMA_C_F_tex(uv_b + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// This level has no low-contrast gate (the 1/16 level keeps its MIN_CONTRAST gate, 0.02, and explains it), so
// local_contrast_3x3_f() is not called.

float local_contrast_3x3_f(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_B_F_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_F_pos * LUMA_A_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_BC_CACHE, coord);

    vec2 uv_a = LUMA_A_F_pos;
    vec2 base_off = FLOW_H_BC_tex(snap_texel(uv_a, FLOW_H_BC_size)).xy * 2.0 * LUMA_A_F_pt;

    // Search radius (half-res texels) and step-length penalty, as at the 1/8 and 1/4 levels: the penalty favours
    // the seed on near-ties.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f(uv_a, uv_a + off)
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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f(uv_a, uv_a + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f(uv_a, uv_a + best_off - ex);
        float cxp = sad5x5_f(uv_a, uv_a + best_off + ex);
        float cym = sad5x5_f(uv_a, uv_a + best_off - ey);
        float cyp = sad5x5_f(uv_a, uv_a + best_off + ey);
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
            float sxm = sad5x5_f_self(uv_a, -ex), sxp = sad5x5_f_self(uv_a, ex);
            float sym = sad5x5_f_self(uv_a, -ey), syp = sad5x5_f_self(uv_a, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_BC_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_CB_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_CB_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_CB
//!BIND LUMA_C_F
//!SAVE FLOW_F_CB
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot1 (full res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// As in the A->B pass with the frames swapped: B against B shifted (SUBPEL_SELFREF), and B against A.
float sad5x5_f2_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_C_F_tex(uv + d).r - LUMA_C_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_C_F_tex(uv_b + o).r - LUMA_B_F_tex(uv_a + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_f2() is not called.

float local_contrast_3x3_f2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_C_F_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_F_pos * LUMA_B_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_CB_CACHE, coord);

    vec2 uv_b = LUMA_B_F_pos;
    vec2 base_off = FLOW_H_CB_tex(snap_texel(uv_b, FLOW_H_CB_size)).xy * 2.0 * LUMA_A_F_pt;

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT, SUBPEL_FIT and SUBPEL_SELFREF: as in the A->B pass above.
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f2(uv_b, uv_b + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f2(uv_b, uv_b + best_off - ex);
        float cxp = sad5x5_f2(uv_b, uv_b + best_off + ex);
        float cym = sad5x5_f2(uv_b, uv_b + best_off - ey);
        float cyp = sad5x5_f2(uv_b, uv_b + best_off + ey);
        // See TWO FITS in the A->B pass above. SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad5x5_f2_self(uv_b, -ex), sxp = sad5x5_f2_self(uv_b, ex);
            float sym = sad5x5_f2_self(uv_b, -ey), syp = sad5x5_f2_self(uv_b, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_CB_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_CD_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_CD_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_CD
//!BIND LUMA_C_F
//!BIND LUMA_D_F
//!SAVE FLOW_F_CD
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot2->slot3 (full res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_H_CD texel (4 full-res px),
// since a bilinear read would smear a motion boundary by about 4 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// 3x3 SADs at half res: A against A itself shifted by o (SUBPEL_SELFREF), and A against B.
float sad5x5_f_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_C_F_tex(uv + d).r - LUMA_C_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_C_F_tex(uv_a + o).r - LUMA_D_F_tex(uv_b + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// This level has no low-contrast gate (the 1/16 level keeps its MIN_CONTRAST gate, 0.02, and explains it), so
// local_contrast_3x3_f() is not called.

float local_contrast_3x3_f(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_C_F_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_F_pos * LUMA_A_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_CD_CACHE, coord);

    vec2 uv_a = LUMA_A_F_pos;
    vec2 base_off = FLOW_H_CD_tex(snap_texel(uv_a, FLOW_H_CD_size)).xy * 2.0 * LUMA_A_F_pt;

    // Search radius (half-res texels) and step-length penalty, as at the 1/8 and 1/4 levels: the penalty favours
    // the seed on near-ties.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f(uv_a, uv_a + off)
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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f(uv_a, uv_a + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f(uv_a, uv_a + best_off - ex);
        float cxp = sad5x5_f(uv_a, uv_a + best_off + ex);
        float cym = sad5x5_f(uv_a, uv_a + best_off - ey);
        float cyp = sad5x5_f(uv_a, uv_a + best_off + ey);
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
            float sxm = sad5x5_f_self(uv_a, -ex), sxp = sad5x5_f_self(uv_a, ex);
            float sym = sad5x5_f_self(uv_a, -ey), syp = sad5x5_f_self(uv_a, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_CD_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_DC_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_DC_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_DC
//!BIND LUMA_C_F
//!BIND LUMA_D_F
//!SAVE FLOW_F_DC
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot2 (full res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// As in the A->B pass with the frames swapped: B against B shifted (SUBPEL_SELFREF), and B against A.
float sad5x5_f2_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_D_F_tex(uv + d).r - LUMA_D_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_D_F_tex(uv_b + o).r - LUMA_C_F_tex(uv_a + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_f2() is not called.

float local_contrast_3x3_f2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_D_F_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_F_pos * LUMA_B_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_DC_CACHE, coord);

    vec2 uv_b = LUMA_B_F_pos;
    vec2 base_off = FLOW_H_DC_tex(snap_texel(uv_b, FLOW_H_DC_size)).xy * 2.0 * LUMA_A_F_pt;

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT, SUBPEL_FIT and SUBPEL_SELFREF: as in the A->B pass above.
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f2(uv_b, uv_b + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f2(uv_b, uv_b + best_off - ex);
        float cxp = sad5x5_f2(uv_b, uv_b + best_off + ex);
        float cym = sad5x5_f2(uv_b, uv_b + best_off - ey);
        float cyp = sad5x5_f2(uv_b, uv_b + best_off + ey);
        // See TWO FITS in the A->B pass above. SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad5x5_f2_self(uv_b, -ex), sxp = sad5x5_f2_self(uv_b, ex);
            float sym = sad5x5_f2_self(uv_b, -ey), syp = sad5x5_f2_self(uv_b, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_DC_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_DE_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_DE_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_DE
//!BIND LUMA_D_F
//!BIND LUMA_E_F
//!SAVE FLOW_F_DE
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot3->slot4 (full res)

// Seed snapping, as at the coarser handoffs: the seed is read at the centre of its FLOW_H_DE texel (4 full-res px),
// since a bilinear read would smear a motion boundary by about 4 px each way when seeding this level.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// 3x3 SADs at half res: A against A itself shifted by o (SUBPEL_SELFREF), and A against B.
float sad5x5_f_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_D_F_tex(uv + d).r - LUMA_D_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f(vec2 uv_a, vec2 uv_b) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_D_F_tex(uv_a + o).r - LUMA_E_F_tex(uv_b + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// This level has no low-contrast gate (the 1/16 level keeps its MIN_CONTRAST gate, 0.02, and explains it), so
// local_contrast_3x3_f() is not called.

float local_contrast_3x3_f(vec2 uv_a) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_D_F_tex(uv_a + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_A_F_pos * LUMA_A_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_DE_CACHE, coord);

    vec2 uv_a = LUMA_A_F_pos;
    vec2 base_off = FLOW_H_DE_tex(snap_texel(uv_a, FLOW_H_DE_size)).xy * 2.0 * LUMA_A_F_pt;

    // Search radius (half-res texels) and step-length penalty, as at the 1/8 and 1/4 levels: the penalty favours
    // the seed on near-ties.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f(uv_a, uv_a + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f(uv_a, uv_a + off)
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
    const int SUBPEL_REFINE = 1;

    // SUBPEL_FIT = 1, equiangular: an SAD valley is piecewise linear, which the V fit matches and the parabola does
    // not (peak locking). It improved 15 of 18 cases of the acceleration calibration, at a small interpolation cost
    // on the sharpest content. Inert while SUBPEL_REFINE is 0; the generated field shaders use it.
    const int SUBPEL_FIT = 1;

    // SUBPEL_SELFREF: subtract the fit's own bias. Even for a perfect integer match the fit's vertex is not zero:
    // the 3x3 costs at -1 and +1 texel differ whenever the block spans a fraction of a texture period, so the vertex
    // moves with the block's phase, a quarter-pixel floor locked to the texture at every speed. That bias is the fit
    // of the reference block against itself shifted, computable from one frame; subtracting it makes the fit exact
    // at integer shifts. Off here like SUBPEL_REFINE, for the same reason; the generated field shaders turn both on.
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f(uv_a, uv_a + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f(uv_a, uv_a + best_off - ex);
        float cxp = sad5x5_f(uv_a, uv_a + best_off + ex);
        float cym = sad5x5_f(uv_a, uv_a + best_off - ey);
        float cyp = sad5x5_f(uv_a, uv_a + best_off + ey);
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
            float sxm = sad5x5_f_self(uv_a, -ex), sxp = sad5x5_f_self(uv_a, ex);
            float sym = sad5x5_f_self(uv_a, -ey), syp = sad5x5_f_self(uv_a, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_DE_CACHE, coord, result);
    return result;
}

//!TEXTURE FLOW_F_ED_CACHE
//!SIZE 1920 1080
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND FLOW_F_ED_CACHE
//!BIND LUMA_A_F
//!BIND LUMA_B_F
//!BIND FLOW_H_ED
//!BIND LUMA_D_F
//!BIND LUMA_E_F
//!SAVE FLOW_F_ED
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!COMPONENTS 2
//!DESC [quint] refine flow slot4->slot3 (full res)

// See snap_texel() in the A->B pass above.
vec2 snap_texel(vec2 uv, vec2 size) {
    return (floor(uv * size) + 0.5) / size;
}

// As in the A->B pass with the frames swapped: B against B shifted (SUBPEL_SELFREF), and B against A.
float sad5x5_f2_self(vec2 uv, vec2 o) {
    float s = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 d = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_E_F_tex(uv + d).r - LUMA_E_F_tex(uv + o + d).r);
        }
    }
    return s;
}
float sad5x5_f2(vec2 uv_b, vec2 uv_a) {
    float s = 0.0;
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 o = vec2(float(x), float(y)) * LUMA_A_F_pt;
            s += abs(LUMA_E_F_tex(uv_b + o).r - LUMA_D_F_tex(uv_a + o).r);
        }
    }
    return s * (9.0 / 25.0);
}

// No low-contrast gate here either (see the A->B pass): local_contrast_3x3_f2() is not called.

float local_contrast_3x3_f2(vec2 uv_b) {
    float lo = 1.0, hi = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float v = LUMA_E_F_tex(uv_b + vec2(float(x), float(y)) * LUMA_A_F_pt).r;
            lo = min(lo, v);
            hi = max(hi, v);
        }
    }
    return hi - lo;
}

vec4 hook() {
    ivec2 coord = ivec2(LUMA_B_F_pos * LUMA_B_F_size);
    if (!pair_changed)
        return imageLoad(FLOW_F_ED_CACHE, coord);

    vec2 uv_b = LUMA_B_F_pos;
    vec2 base_off = FLOW_H_ED_tex(snap_texel(uv_b, FLOW_H_ED_size)).xy * 2.0 * LUMA_A_F_pt;

    // See REFINE_SEARCH_RADIUS/REFINE_REG_LAMBDA in the A->B pass above.
    const int REFINE_SEARCH_RADIUS = 2;
    const float REFINE_REG_LAMBDA = 0.05;

    vec2 best_off = base_off;
    // See TIE_MARGIN in the coarse A->B search above.
    const float TIE_MARGIN = 1.0e-4;
    float best_cost = sad5x5_f2(uv_b, uv_b + base_off);

    for (int y = -REFINE_SEARCH_RADIUS; y <= REFINE_SEARCH_RADIUS; y++) {
        for (int x = -REFINE_SEARCH_RADIUS; x <= REFINE_SEARCH_RADIUS; x++) {
            if (x == 0 && y == 0)
                continue;
            vec2 off = base_off + vec2(float(x), float(y)) * LUMA_A_F_pt;
            float cost = sad5x5_f2(uv_b, uv_b + off)
                       + REFINE_REG_LAMBDA * length(vec2(float(x), float(y)));
            if (cost < best_cost * (1.0 - TIE_MARGIN)) {
                best_cost = cost;
                best_off = off;
            }
        }
    }

    // SUB-PIXEL REFINEMENT, SUBPEL_FIT and SUBPEL_SELFREF: as in the A->B pass above.
    const int SUBPEL_REFINE = 1;
    const int SUBPEL_FIT = 1;
    const int SUBPEL_SELFREF = 1;
    if (SUBPEL_REFINE != 0) {
        float c0  = sad5x5_f2(uv_b, uv_b + best_off);
        vec2  ex  = vec2(LUMA_A_F_pt.x, 0.0);
        vec2  ey  = vec2(0.0, LUMA_A_F_pt.y);
        float cxm = sad5x5_f2(uv_b, uv_b + best_off - ex);
        float cxp = sad5x5_f2(uv_b, uv_b + best_off + ex);
        float cym = sad5x5_f2(uv_b, uv_b + best_off - ey);
        float cyp = sad5x5_f2(uv_b, uv_b + best_off + ey);
        // See TWO FITS in the A->B pass above. SUBPEL_FIT: 0 = parabola, 1 = equiangular.
        float dx = SUBPEL_FIT != 0 ? max(cxm, cxp) - c0 : cxm - 2.0 * c0 + cxp;
        float dy = SUBPEL_FIT != 0 ? max(cym, cyp) - c0 : cym - 2.0 * c0 + cyp;
        vec2  sub = vec2(dx > 1.0e-6 ? clamp(0.5 * (cxm - cxp) / dx, -0.5, 0.5) : 0.0,
                         dy > 1.0e-6 ? clamp(0.5 * (cym - cyp) / dy, -0.5, 0.5) : 0.0);
        if (SUBPEL_SELFREF != 0) {
            float sxm = sad5x5_f2_self(uv_b, -ex), sxp = sad5x5_f2_self(uv_b, ex);
            float sym = sad5x5_f2_self(uv_b, -ey), syp = sad5x5_f2_self(uv_b, ey);
            float ddx = SUBPEL_FIT != 0 ? max(sxm, sxp) : sxm + sxp;
            float ddy = SUBPEL_FIT != 0 ? max(sym, syp) : sym + syp;
            vec2  bias0 = vec2(ddx > 1.0e-6 ? 0.5 * (sxm - sxp) / ddx : 0.0,
                               ddy > 1.0e-6 ? 0.5 * (sym - syp) / ddy : 0.0);
            sub = clamp(sub - bias0, -0.5, 0.5);
        }
        best_off += sub * LUMA_A_F_pt;
    }
    vec4 result = vec4(best_off / LUMA_A_F_pt, 0.0, 0.0);
    imageStore(FLOW_F_ED_CACHE, coord, result);
    return result;
}
// ---------------------------------------------------------------------
// PACKING for the bind ceiling ([quint], generated). libplacebo binds at
// most sixteen textures per pass and the quad's final pass uses all
// sixteen; a fifth slot adds five. Three kinds of copy pass bring the
// final pass to twelve: the four 1x1 cut statistics into one RGBA texel,
// the four half-res straddle flows into two RGBA textures (two flows
// each), the eight full-res stencil flows into four. Copies only; nothing
// the field reads changes.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND SCENE_DIFF
//!BIND SCENE_DIFF_BC
//!BIND SCENE_DIFF_CD
//!BIND SCENE_DIFF_DE
//!SAVE CUTS
//!WIDTH 1
//!HEIGHT 1
//!DESC [quint] pack the four cut statistics into one texel (r: 0-1, g: 1-2, b: 2-3, a: 3-4)
vec4 hook() {
    return vec4(SCENE_DIFF_tex(vec2(0.5)).r, SCENE_DIFF_BC_tex(vec2(0.5)).r,
                SCENE_DIFF_CD_tex(vec2(0.5)).r, SCENE_DIFF_DE_tex(vec2(0.5)).r);
}

//!HOOK FRAME_MIX
//!BIND FLOW_H_AB
//!BIND FLOW_H_BC
//!SAVE FLOW_HP0
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!DESC [quint] pack the half-res straddle flows 0->1 (rg) and 1->2 (ba)
vec4 hook() {
    return vec4(FLOW_H_AB_tex(FLOW_H_AB_pos).xy, FLOW_H_BC_tex(FLOW_H_BC_pos).xy);
}

//!HOOK FRAME_MIX
//!BIND FLOW_H_CD
//!BIND FLOW_H_DE
//!SAVE FLOW_HP1
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!DESC [quint] pack the half-res straddle flows 2->3 (rg) and 3->4 (ba)
vec4 hook() {
    return vec4(FLOW_H_CD_tex(FLOW_H_CD_pos).xy, FLOW_H_DE_tex(FLOW_H_DE_pos).xy);
}


//!HOOK FRAME_MIX
//!BIND FLOW_F_AB
//!BIND FLOW_F_BA
//!SAVE FLOW_FP0
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [quint] pack the full-res flows slot0->slot1 (rg) and slot1->slot0 (ba)
vec4 hook() {
    return vec4(FLOW_F_AB_tex(FLOW_F_AB_pos).xy, FLOW_F_BA_tex(FLOW_F_BA_pos).xy);
}

//!HOOK FRAME_MIX
//!BIND FLOW_F_BC
//!BIND FLOW_F_CB
//!SAVE FLOW_FP1
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [quint] pack the full-res flows slot1->slot2 (rg) and slot2->slot1 (ba)
vec4 hook() {
    return vec4(FLOW_F_BC_tex(FLOW_F_BC_pos).xy, FLOW_F_CB_tex(FLOW_F_CB_pos).xy);
}

//!HOOK FRAME_MIX
//!BIND FLOW_F_CD
//!BIND FLOW_F_DC
//!SAVE FLOW_FP2
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [quint] pack the full-res flows slot2->slot3 (rg) and slot3->slot2 (ba)
vec4 hook() {
    return vec4(FLOW_F_CD_tex(FLOW_F_CD_pos).xy, FLOW_F_DC_tex(FLOW_F_DC_pos).xy);
}

//!HOOK FRAME_MIX
//!BIND FLOW_F_DE
//!BIND FLOW_F_ED
//!SAVE FLOW_FP3
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [quint] pack the full-res flows slot3->slot4 (rg) and slot4->slot3 (ba)
vec4 hook() {
    return vec4(FLOW_F_DE_tex(FLOW_F_DE_pos).xy, FLOW_F_ED_tex(FLOW_F_ED_pos).xy);
}
// ---------------------------------------------------------------------
// Final pass: QUINTDIRECTIONAL -- the picture is the quad's cubic
// placement on the four slots around the output; the FIELD, at the exact
// N:N phase, is the exact quartic through the anchor's four displacements
// over a symmetric window (taus -2, -1, +1, +2).
//
// EVERYTHING READ HERE IS SLOT-KEYED, through the packed textures: CUTS
// holds the four cut statistics, FLOW_HP0/1 the four half-res straddle
// flows, FLOW_FP0..3 the eight full-res flows (forward in rg, backward in
// ba). Composed two-interval displacements are built from adjacent links,
// never searched directly.
// ---------------------------------------------------------------------
//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!BIND CUTS
//!BIND FLOW_HP0
//!BIND FLOW_HP1
//!BIND FLOW_FP0
//!BIND FLOW_FP1
//!BIND FLOW_FP2
//!BIND FLOW_FP3
//!SAVE FRAME_MIX
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h
//!DESC [quint] motion-compensated warp (cubic placement) and the symmetric-window field
// Same values and reasoning as the quad's final pass (see it for the reasons).
const float SCENE_CUT_DIFF = 0.125;
const float ACCEL_MAX_PX = 16.0;
const float ACCEL_TRUST_LO = 2.0;
const float ACCEL_TRUST_HI = 5.0;
const float JERK_MAX_PX = 8.0;
const float ACCEL_DEADBAND_LO = 0.5;
const float ACCEL_DEADBAND_HI = 1.5;
const float JERK_DEADBAND_LO = 3.0;
const float JERK_DEADBAND_HI = 6.0;
// TRI_DIAG -- the quad's modes, unchanged in meaning, plus two that report
// the quad's estimate from the same anchor, so the two estimators can be
// compared region by region:
//
//   0 = normal output          1 = correction (px)   2 = acceleration
//   3 = |a| heat map           4 = |a| linear luma   5 = jerk
//   6 = (unused here; 0)       7 = velocity, the straddle flow
//   8 = the QUAD's cubic acceleration from the same anchor (the compact
//       stencil);   9 = the quad's cubic jerk likewise.
//
// Modes 2 and 5 report the symmetric quartic wherever all four links are
// trusted and unsevered, and degrade to the cubic (three links), the
// quadratic (two) or zero as links fall away. The WARP always uses the
// cubic, so the picture equals the quad's.
const int TRI_DIAG = 0;
const float ACCEL_DIAG_FS = 2.0;
const float CORR_DIAG_FS  = 0.25;
const float JERK_DIAG_FS  = 2.0;
const float RESID_DIAG_FS = 2.0;
const float VEL_DIAG_FS   = 2.0;
// DIAG_HOLD_ANCHOR = 1 pins the diag modes' anchor to slot 2 (the window's
// centre, the only slot with two links on each side), so a displayed field
// updates once per window advance; see the quad for the strobe it avoids.
const int DIAG_HOLD_ANCHOR = 0;
vec4 tri_diag_marker() {
    if (TRI_DIAG == 1) return vec4(1.0, 0.2, 0.2, 1.0);
    if (TRI_DIAG == 2 || TRI_DIAG == 8) return vec4(0.2, 0.6, 1.0, 1.0);
    if (TRI_DIAG == 5 || TRI_DIAG == 9) return vec4(1.0, 0.2, 1.0, 1.0);
    if (TRI_DIAG == 7) return vec4(1.0, 0.6, 0.1, 1.0);
    return vec4(0.2, 1.0, 0.3, 1.0);
}
vec4 slot_tex(int i, vec2 uv) {
    if (i == 0) return HOOKED_tex(uv);
    if (i == 1) return FRAME1_tex(uv);
    if (i == 2) return FRAME2_tex(uv);
    if (i == 3) return FRAME3_tex(uv);
    return FRAME4_tex(uv);
}
// half-res straddle flow of pair k (slot k -> k+1), in uv
vec2 flow_h(int k, vec2 uv) {
    vec4 t = (k < 2) ? FLOW_HP0_tex(uv) : FLOW_HP1_tex(uv);
    return ((k % 2 == 0) ? t.xy : t.zw) * 2.0 * HOOKED_pt;
}
// full-res flow slot k -> k+1 (fwd) or k+1 -> k (bwd), in uv
vec2 flow_f(int k, bool fwd, vec2 uv) {
    vec4 t = (k == 0) ? FLOW_FP0_tex(uv) : (k == 1) ? FLOW_FP1_tex(uv) : (k == 2) ? FLOW_FP2_tex(uv) : FLOW_FP3_tex(uv);
    return (fwd ? t.xy : t.zw) * HOOKED_pt;
}
float cut(int k) {
    vec4 c = CUTS_tex(vec2(0.5));
    return (k == 0) ? c.r : (k == 1) ? c.g : (k == 2) ? c.b : c.a;
}
float round_trip(vec2 d, vec2 back) { return length(d + back) / length(HOOKED_pt); }
vec4 hook() {
    // ---- roles: straddle pair (p, p+1) is the last slot at or before the output ----
    int p = 0;
    if (rts_mix[1] <= 0.0) p = 1;
    if (rts_mix[2] <= 0.0) p = 2;
    if (rts_mix[3] <= 0.0) p = 3;
    float tA = rts_mix[p];
    float tB = rts_mix[p + 1];
    float L  = tB - tA;
    float s  = clamp((0.0 - tA) / L, 0.0, 1.0);
    vec2 f_fwd = flow_h(p, HOOKED_pos);
    if (cut(p) > SCENE_CUT_DIFF)
        return s < 0.5 ? slot_tex(p, HOOKED_pos) : slot_tex(p + 1, HOOKED_pos);
    // ---- anchor: the straddling frame nearer the output, clamped to the interior slots {1, 2, 3} ----
    int anchor = clamp(s <= 0.5 ? p : p + 1, 1, 3);
    if (TRI_DIAG != 0 && DIAG_HOLD_ANCHOR == 1) anchor = 2;
    bool anchor_is_A = (anchor == p);
    // adjacent displacements of the anchor and their round trips
    vec2 f_prev = flow_f(anchor - 1, false, HOOKED_pos);              // anchor -> anchor-1
    vec2 f_next = flow_f(anchor, true, HOOKED_pos);                   // anchor -> anchor+1
    float rt_prev = round_trip(f_prev, flow_f(anchor - 1, true, HOOKED_pos + f_prev));
    float rt_next = round_trip(f_next, flow_f(anchor, false, HOOKED_pos + f_next));
    float tau_p = (rts_mix[anchor - 1] - rts_mix[anchor]) / L;
    float tau_n = (rts_mix[anchor + 1] - rts_mix[anchor]) / L;
    float cut_adj = max(cut(anchor - 1), cut(anchor));
    // composed +2 / -2 displacements where the window has the links
    bool has_far_n = (anchor + 2 <= 4);
    bool has_far_p = (anchor - 2 >= 0);
    vec2 f_far_n = vec2(0.0), f_far_p = vec2(0.0);
    float rt_far_n = 1.0e9, rt_far_p = 1.0e9;
    float tau_fn = 0.0, tau_fp = 0.0;
    float cut_far_n = 1.0, cut_far_p = 1.0;
    if (has_far_n) {
        vec2 link = flow_f(anchor + 1, true, HOOKED_pos + f_next);    // anchor+1 -> anchor+2 at the landing point
        f_far_n = f_next + link;
        rt_far_n = max(rt_next, round_trip(link, flow_f(anchor + 1, false, HOOKED_pos + f_far_n)));
        tau_fn = (rts_mix[anchor + 2] - rts_mix[anchor]) / L;
        cut_far_n = cut(anchor + 1);
    }
    if (has_far_p) {
        vec2 link = flow_f(anchor - 2, false, HOOKED_pos + f_prev);   // anchor-1 -> anchor-2 at the landing point
        f_far_p = f_prev + link;
        rt_far_p = max(rt_prev, round_trip(link, flow_f(anchor - 2, true, HOOKED_pos + f_far_p)));
        tau_fp = (rts_mix[anchor - 2] - rts_mix[anchor]) / L;
        cut_far_p = cut(anchor - 2);
    }
    // ---- the quad's cubic, the picture's estimator: three displacements, the far one THROUGH the straddle ----
    // The quad's rule, kept exactly: the earlier straddler (anchor == p) composes its far flow forward
    // (anchor -> anchor+1 -> anchor+2), the later one backward. Only when that side has no second link
    // (an outer anchor) does the other side serve.
    bool far_is_next = anchor_is_A ? has_far_n : !has_far_p;
    vec2 f_far = far_is_next ? f_far_n : f_far_p;
    float rt_far = far_is_next ? rt_far_n : rt_far_p;
    float tau_f = far_is_next ? tau_fn : tau_fp;
    float cut_link = far_is_next ? cut_far_n : cut_far_p;
    vec2 accel_c = vec2(0.0), jerk_c = vec2(0.0);
    {
        mat3 M = mat3(vec3(tau_p, tau_n, tau_f),
                      vec3(tau_p * tau_p, tau_n * tau_n, tau_f * tau_f) * 0.5,
                      vec3(tau_p * tau_p * tau_p, tau_n * tau_n * tau_n, tau_f * tau_f * tau_f) / 6.0);
        if (abs(determinant(M)) > 1.0e-4) {
            mat3 Mi = inverse(M);
            vec3 sx = Mi * vec3(f_prev.x, f_next.x, f_far.x);
            vec3 sy = Mi * vec3(f_prev.y, f_next.y, f_far.y);
            accel_c = vec2(sx.y, sy.y);
            jerk_c  = vec2(sx.z, sy.z);
        }
    }
    float g2 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(rt_prev, rt_next));
    float g3 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(max(rt_prev, rt_next), rt_far));
    accel_c *= g2;
    jerk_c  *= g3;
    if (cut_adj > SCENE_CUT_DIFF) { accel_c = vec2(0.0); jerk_c = vec2(0.0); }
    else if (cut_link > SCENE_CUT_DIFF) { jerk_c = vec2(0.0); }
    vec2 amax = ACCEL_MAX_PX * HOOKED_pt;
    vec2 jmax = JERK_MAX_PX * HOOKED_pt;
    accel_c = clamp(accel_c, -amax, amax);
    jerk_c  = clamp(jerk_c, -jmax, jmax);
    // ---- the symmetric quartic (the field's estimator) where all four links hold ----
    vec2 accel = accel_c, jerk = jerk_c;
    bool four = has_far_n && has_far_p
             && max(rt_far_n, rt_far_p) < ACCEL_TRUST_HI
             && cut_adj <= SCENE_CUT_DIFF && cut_far_n <= SCENE_CUT_DIFF && cut_far_p <= SCENE_CUT_DIFF;
    if (four) {
        // d(tau) = v tau + a/2 tau^2 + j/6 tau^3 + s/24 tau^4 through the four displacements;
        // a and j are read, the snap row is solved and ignored.
        mat4 M = mat4(vec4(tau_fp, tau_p, tau_n, tau_fn),
                      vec4(tau_fp * tau_fp, tau_p * tau_p, tau_n * tau_n, tau_fn * tau_fn) * 0.5,
                      vec4(tau_fp * tau_fp * tau_fp, tau_p * tau_p * tau_p, tau_n * tau_n * tau_n, tau_fn * tau_fn * tau_fn) / 6.0,
                      vec4(tau_fp * tau_fp * tau_fp * tau_fp, tau_p * tau_p * tau_p * tau_p,
                           tau_n * tau_n * tau_n * tau_n, tau_fn * tau_fn * tau_fn * tau_fn) / 24.0);
        if (abs(determinant(M)) > 1.0e-6) {
            mat4 Mi = inverse(M);
            vec4 sx = Mi * vec4(f_far_p.x, f_prev.x, f_next.x, f_far_n.x);
            vec4 sy = Mi * vec4(f_far_p.y, f_prev.y, f_next.y, f_far_n.y);
            // The snap row is the fourth difference of the five positions: a few px at most on any
            // motion the window can represent, lattice-sized when a composed far link has jumped to a
            // texture-period copy. Ignored as a signal, kept as the alarm: past SNAP_MAX_PX the far
            // links are not believed and the estimate stays the quad's cubic (mode 8).
            const float SNAP_MAX_PX = 8.0;
            float snap_px = length(vec2(sx.w, sy.w) / HOOKED_pt);
            // Trust per coefficient by the links that carry it. The near links' trust is already in the
            // cubic (g2, g3); the far links' round trips decide only how far the estimate moves from the
            // cubic toward the quartic -- never toward zero. Where the far links are not believed the
            // field is the quad's.
            float g4 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(rt_far_n, rt_far_p));
            if (snap_px > SNAP_MAX_PX) g4 = 0.0;
            accel = mix(accel_c, clamp(vec2(sx.y, sy.y) * g2, -amax, amax), g4);
            jerk  = mix(jerk_c,  clamp(vec2(sx.z, sy.z) * g2, -jmax, jmax), g4);
        }
    }
    // ---- cubic placement: the quad's warp, unchanged ----
    vec2 accel_w = accel_c;
    if (ACCEL_DEADBAND_HI > 0.0)
        accel_w *= smoothstep(ACCEL_DEADBAND_LO, ACCEL_DEADBAND_HI, length(accel_c / HOOKED_pt));
    vec2 jerk_w = jerk_c;
    if (JERK_DEADBAND_HI > 0.0)
        jerk_w *= smoothstep(JERK_DEADBAND_LO, JERK_DEADBAND_HI, length(jerk_c / HOOKED_pt));
    float jgeom = anchor_is_A ? (1.0 + s) : -(2.0 - s);
    vec2 corr = s * (1.0 - s) * (0.5 * accel_w + jerk_w * (jgeom / 6.0));
    if (TRI_DIAG != 0) {
        if (TRI_DIAG == 4)
            return vec4(vec3(clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS, 0.0, 1.0)), 1.0);
        if (TRI_DIAG == 6)
            return vec4(vec3(0.0), 1.0);
        if (HOOKED_pos.x < 24.0 * HOOKED_pt.x && HOOKED_pos.y < 24.0 * HOOKED_pt.y)
            return tri_diag_marker();
        if (TRI_DIAG == 1)
            return vec4(0.5 + (corr / HOOKED_pt) * (0.5 / CORR_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 2)
            return vec4(0.5 + (accel / HOOKED_pt) * (0.5 / ACCEL_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 5)
            return vec4(0.5 + (jerk / HOOKED_pt) * (0.5 / JERK_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 7)
            return vec4(0.5 + (f_fwd / HOOKED_pt) * (0.5 / VEL_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 8)
            return vec4(0.5 + (accel_c / HOOKED_pt) * (0.5 / ACCEL_DIAG_FS), 0.5, 1.0);
        if (TRI_DIAG == 9)
            return vec4(0.5 + (jerk_c / HOOKED_pt) * (0.5 / JERK_DIAG_FS), 0.5, 1.0);
        float m = clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS, 0.0, 1.0);
        vec3 c = m < 0.5 ? mix(vec3(0.0, 0.0, 0.25), vec3(0.0, 0.9, 0.9), m * 2.0)
                         : mix(vec3(0.0, 0.9, 0.9), vec3(1.0, 0.1, 0.0), (m - 0.5) * 2.0);
        return vec4(c, 1.0);
    }
    vec2 uv_a = HOOKED_pos - f_fwd * s + corr;
    vec2 uv_b = HOOKED_pos + f_fwd * (1.0 - s) + corr;
    vec4 sa = slot_tex(p, uv_a);
    vec4 sb = slot_tex(p + 1, uv_b);
    return mix(sa, sb, s);
}

// ==== human-reading tail (generated by interpolation/n-directional/generators/add_human_reading.py; do not edit) ====
//!PARAM read_view
//!DESC 0 = normal output; 1/2/3 = velocity/acceleration/jerk painted over the picture; 4/5/6 = the same fields raw, for a machine; 7 = the pooled reading raw; 8 = the per-cell mode memory raw; 9 = divergence, curl, shear raw
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 9
0

//!PARAM read_alpha
//!DESC the painting's opacity. 0 = auto (the default): full at the frame's running maximum, so the fastest thing in view is opaque and the rest in proportion; above 0 = manual: full at this many px per source frame for velocity, a tenth of it for acceleration and jerk; below 0 = flat, full just above the gate
//!TYPE float
//!MINIMUM -1.0
//!MAXIMUM 256.0
0.0

//!PARAM read_plate
//!DESC the brightness of the picture under the painting: 1 = the picture as it is (the default), 0 = the field on black
//!TYPE float
//!MINIMUM 0.0
//!MAXIMUM 1.0
1.0

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND FRAME1
//!BIND FRAME2
//!BIND FRAME3
//!BIND FRAME4
//!BIND CUTS
//!BIND FLOW_HP0
//!BIND FLOW_HP1
//!BIND FLOW_FP0
//!BIND FLOW_FP1
//!BIND FLOW_FP2
//!BIND FLOW_FP3
//!SAVE READ_FIELD
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN read_view 0 >
//!DESC [reading] the chosen field in px at 1/8 res: this shader's own final pass in its diagnostic mode
// Same values and reasoning as the quad's final pass (see it for the reasons).
const float SCENE_CUT_DIFF = 0.125;
const float ACCEL_MAX_PX = 16.0;
const float ACCEL_TRUST_LO = 2.0;
const float ACCEL_TRUST_HI = 5.0;
const float JERK_MAX_PX = 8.0;
const float ACCEL_DEADBAND_LO = 0.5;
const float ACCEL_DEADBAND_HI = 1.5;
const float JERK_DEADBAND_LO = 3.0;
const float JERK_DEADBAND_HI = 6.0;
// TRI_DIAG -- the quad's modes, unchanged in meaning, plus two that report
// the quad's estimate from the same anchor, so the two estimators can be
// compared region by region:
//
//   0 = normal output          1 = correction (px)   2 = acceleration
//   3 = |a| heat map           4 = |a| linear luma   5 = jerk
//   6 = (unused here; 0)       7 = velocity, the straddle flow
//   8 = the QUAD's cubic acceleration from the same anchor (the compact
//       stencil);   9 = the quad's cubic jerk likewise.
//
// Modes 2 and 5 report the symmetric quartic wherever all four links are
// trusted and unsevered, and degrade to the cubic (three links), the
// quadratic (two) or zero as links fall away. The WARP always uses the
// cubic, so the picture equals the quad's.
int TRI_DIAG = (read_view == 1 || read_view == 4 || read_view >= 7) ? 7 : (read_view == 2 || read_view == 5) ? 2 : 5;
const float ACCEL_DIAG_FS = 2.0;
const float CORR_DIAG_FS  = 0.25;
const float JERK_DIAG_FS  = 2.0;
const float RESID_DIAG_FS = 2.0;
const float VEL_DIAG_FS   = 2.0;
// DIAG_HOLD_ANCHOR = 1 pins the diag modes' anchor to slot 2 (the window's
// centre, the only slot with two links on each side), so a displayed field
// updates once per window advance; see the quad for the strobe it avoids.
const int DIAG_HOLD_ANCHOR = 1;
vec4 tri_diag_marker() {
    if (TRI_DIAG == 1) return vec4(1.0, 0.2, 0.2, 1.0);
    if (TRI_DIAG == 2 || TRI_DIAG == 8) return vec4(0.2, 0.6, 1.0, 1.0);
    if (TRI_DIAG == 5 || TRI_DIAG == 9) return vec4(1.0, 0.2, 1.0, 1.0);
    if (TRI_DIAG == 7) return vec4(1.0, 0.6, 0.1, 1.0);
    return vec4(0.2, 1.0, 0.3, 1.0);
}
vec4 slot_tex(int i, vec2 uv) {
    if (i == 0) return HOOKED_tex(uv);
    if (i == 1) return FRAME1_tex(uv);
    if (i == 2) return FRAME2_tex(uv);
    if (i == 3) return FRAME3_tex(uv);
    return FRAME4_tex(uv);
}
// half-res straddle flow of pair k (slot k -> k+1), in uv
vec2 flow_h(int k, vec2 uv) {
    vec4 t = (k < 2) ? FLOW_HP0_tex(uv) : FLOW_HP1_tex(uv);
    return ((k % 2 == 0) ? t.xy : t.zw) * 2.0 * HOOKED_pt;
}
// full-res flow slot k -> k+1 (fwd) or k+1 -> k (bwd), in uv
vec2 flow_f(int k, bool fwd, vec2 uv) {
    vec4 t = (k == 0) ? FLOW_FP0_tex(uv) : (k == 1) ? FLOW_FP1_tex(uv) : (k == 2) ? FLOW_FP2_tex(uv) : FLOW_FP3_tex(uv);
    return (fwd ? t.xy : t.zw) * HOOKED_pt;
}
float cut(int k) {
    vec4 c = CUTS_tex(vec2(0.5));
    return (k == 0) ? c.r : (k == 1) ? c.g : (k == 2) ? c.b : c.a;
}
float round_trip(vec2 d, vec2 back) { return length(d + back) / length(HOOKED_pt); }
vec4 hook() {
    // ---- roles: straddle pair (p, p+1) is the last slot at or before the output ----
    int p = 0;
    if (rts_mix[1] <= 0.0) p = 1;
    if (rts_mix[2] <= 0.0) p = 2;
    if (rts_mix[3] <= 0.0) p = 3;
    float tA = rts_mix[p];
    float tB = rts_mix[p + 1];
    float L  = tB - tA;
    float s  = clamp((0.0 - tA) / L, 0.0, 1.0);
    vec2 f_fwd = flow_h(p, HOOKED_pos);
    if (cut(p) > SCENE_CUT_DIFF)
        return s < 0.5 ? slot_tex(p, HOOKED_pos) : slot_tex(p + 1, HOOKED_pos);
    // ---- anchor: the straddling frame nearer the output, clamped to the interior slots {1, 2, 3} ----
    int anchor = clamp(s <= 0.5 ? p : p + 1, 1, 3);
    if (TRI_DIAG != 0 && DIAG_HOLD_ANCHOR == 1) anchor = 2;
    bool anchor_is_A = (anchor == p);
    // adjacent displacements of the anchor and their round trips
    vec2 f_prev = flow_f(anchor - 1, false, HOOKED_pos);              // anchor -> anchor-1
    vec2 f_next = flow_f(anchor, true, HOOKED_pos);                   // anchor -> anchor+1
    float rt_prev = round_trip(f_prev, flow_f(anchor - 1, true, HOOKED_pos + f_prev));
    float rt_next = round_trip(f_next, flow_f(anchor, false, HOOKED_pos + f_next));
    float tau_p = (rts_mix[anchor - 1] - rts_mix[anchor]) / L;
    float tau_n = (rts_mix[anchor + 1] - rts_mix[anchor]) / L;
    float cut_adj = max(cut(anchor - 1), cut(anchor));
    // composed +2 / -2 displacements where the window has the links
    bool has_far_n = (anchor + 2 <= 4);
    bool has_far_p = (anchor - 2 >= 0);
    vec2 f_far_n = vec2(0.0), f_far_p = vec2(0.0);
    float rt_far_n = 1.0e9, rt_far_p = 1.0e9;
    float tau_fn = 0.0, tau_fp = 0.0;
    float cut_far_n = 1.0, cut_far_p = 1.0;
    if (has_far_n) {
        vec2 link = flow_f(anchor + 1, true, HOOKED_pos + f_next);    // anchor+1 -> anchor+2 at the landing point
        f_far_n = f_next + link;
        rt_far_n = max(rt_next, round_trip(link, flow_f(anchor + 1, false, HOOKED_pos + f_far_n)));
        tau_fn = (rts_mix[anchor + 2] - rts_mix[anchor]) / L;
        cut_far_n = cut(anchor + 1);
    }
    if (has_far_p) {
        vec2 link = flow_f(anchor - 2, false, HOOKED_pos + f_prev);   // anchor-1 -> anchor-2 at the landing point
        f_far_p = f_prev + link;
        rt_far_p = max(rt_prev, round_trip(link, flow_f(anchor - 2, true, HOOKED_pos + f_far_p)));
        tau_fp = (rts_mix[anchor - 2] - rts_mix[anchor]) / L;
        cut_far_p = cut(anchor - 2);
    }
    // ---- the quad's cubic, the picture's estimator: three displacements, the far one THROUGH the straddle ----
    // The quad's rule, kept exactly: the earlier straddler (anchor == p) composes its far flow forward
    // (anchor -> anchor+1 -> anchor+2), the later one backward. Only when that side has no second link
    // (an outer anchor) does the other side serve.
    bool far_is_next = anchor_is_A ? has_far_n : !has_far_p;
    vec2 f_far = far_is_next ? f_far_n : f_far_p;
    float rt_far = far_is_next ? rt_far_n : rt_far_p;
    float tau_f = far_is_next ? tau_fn : tau_fp;
    float cut_link = far_is_next ? cut_far_n : cut_far_p;
    vec2 accel_c = vec2(0.0), jerk_c = vec2(0.0);
    {
        mat3 M = mat3(vec3(tau_p, tau_n, tau_f),
                      vec3(tau_p * tau_p, tau_n * tau_n, tau_f * tau_f) * 0.5,
                      vec3(tau_p * tau_p * tau_p, tau_n * tau_n * tau_n, tau_f * tau_f * tau_f) / 6.0);
        if (abs(determinant(M)) > 1.0e-4) {
            mat3 Mi = inverse(M);
            vec3 sx = Mi * vec3(f_prev.x, f_next.x, f_far.x);
            vec3 sy = Mi * vec3(f_prev.y, f_next.y, f_far.y);
            accel_c = vec2(sx.y, sy.y);
            jerk_c  = vec2(sx.z, sy.z);
        }
    }
    float g2 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(rt_prev, rt_next));
    float g3 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(max(rt_prev, rt_next), rt_far));
    accel_c *= g2;
    jerk_c  *= g3;
    if (cut_adj > SCENE_CUT_DIFF) { accel_c = vec2(0.0); jerk_c = vec2(0.0); }
    else if (cut_link > SCENE_CUT_DIFF) { jerk_c = vec2(0.0); }
    vec2 amax = ACCEL_MAX_PX * HOOKED_pt;
    vec2 jmax = JERK_MAX_PX * HOOKED_pt;
    accel_c = clamp(accel_c, -amax, amax);
    jerk_c  = clamp(jerk_c, -jmax, jmax);
    // ---- the symmetric quartic (the field's estimator) where all four links hold ----
    vec2 accel = accel_c, jerk = jerk_c;
    bool four = has_far_n && has_far_p
             && max(rt_far_n, rt_far_p) < ACCEL_TRUST_HI
             && cut_adj <= SCENE_CUT_DIFF && cut_far_n <= SCENE_CUT_DIFF && cut_far_p <= SCENE_CUT_DIFF;
    if (four) {
        // d(tau) = v tau + a/2 tau^2 + j/6 tau^3 + s/24 tau^4 through the four displacements;
        // a and j are read, the snap row is solved and ignored.
        mat4 M = mat4(vec4(tau_fp, tau_p, tau_n, tau_fn),
                      vec4(tau_fp * tau_fp, tau_p * tau_p, tau_n * tau_n, tau_fn * tau_fn) * 0.5,
                      vec4(tau_fp * tau_fp * tau_fp, tau_p * tau_p * tau_p, tau_n * tau_n * tau_n, tau_fn * tau_fn * tau_fn) / 6.0,
                      vec4(tau_fp * tau_fp * tau_fp * tau_fp, tau_p * tau_p * tau_p * tau_p,
                           tau_n * tau_n * tau_n * tau_n, tau_fn * tau_fn * tau_fn * tau_fn) / 24.0);
        if (abs(determinant(M)) > 1.0e-6) {
            mat4 Mi = inverse(M);
            vec4 sx = Mi * vec4(f_far_p.x, f_prev.x, f_next.x, f_far_n.x);
            vec4 sy = Mi * vec4(f_far_p.y, f_prev.y, f_next.y, f_far_n.y);
            // The snap row is the fourth difference of the five positions: a few px at most on any
            // motion the window can represent, lattice-sized when a composed far link has jumped to a
            // texture-period copy. Ignored as a signal, kept as the alarm: past SNAP_MAX_PX the far
            // links are not believed and the estimate stays the quad's cubic (mode 8).
            const float SNAP_MAX_PX = 8.0;
            float snap_px = length(vec2(sx.w, sy.w) / HOOKED_pt);
            // Trust per coefficient by the links that carry it. The near links' trust is already in the
            // cubic (g2, g3); the far links' round trips decide only how far the estimate moves from the
            // cubic toward the quartic -- never toward zero. Where the far links are not believed the
            // field is the quad's.
            float g4 = 1.0 - smoothstep(ACCEL_TRUST_LO, ACCEL_TRUST_HI, max(rt_far_n, rt_far_p));
            if (snap_px > SNAP_MAX_PX) g4 = 0.0;
            accel = mix(accel_c, clamp(vec2(sx.y, sy.y) * g2, -amax, amax), g4);
            jerk  = mix(jerk_c,  clamp(vec2(sx.z, sy.z) * g2, -jmax, jmax), g4);
        }
    }
    // ---- cubic placement: the quad's warp, unchanged ----
    vec2 accel_w = accel_c;
    if (ACCEL_DEADBAND_HI > 0.0)
        accel_w *= smoothstep(ACCEL_DEADBAND_LO, ACCEL_DEADBAND_HI, length(accel_c / HOOKED_pt));
    vec2 jerk_w = jerk_c;
    if (JERK_DEADBAND_HI > 0.0)
        jerk_w *= smoothstep(JERK_DEADBAND_LO, JERK_DEADBAND_HI, length(jerk_c / HOOKED_pt));
    float jgeom = anchor_is_A ? (1.0 + s) : -(2.0 - s);
    vec2 corr = s * (1.0 - s) * (0.5 * accel_w + jerk_w * (jgeom / 6.0));
    if (TRI_DIAG != 0) {
        if (TRI_DIAG == 4)
            return vec4(vec3(clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS, 0.0, 1.0)), 1.0);
        if (TRI_DIAG == 6)
            return vec4(vec3(0.0), 1.0);
        if (TRI_DIAG == 1)
            return vec4(corr / HOOKED_pt, 0.0, 1.0);
        if (TRI_DIAG == 2)
            return vec4(accel / HOOKED_pt, 0.0, 1.0);
        if (TRI_DIAG == 5)
            return vec4(jerk / HOOKED_pt, 0.0, 1.0);
        if (TRI_DIAG == 7)
            return vec4(f_fwd / HOOKED_pt, 0.0, 1.0);
        if (TRI_DIAG == 8)
            return vec4(accel_c / HOOKED_pt, 0.0, 1.0);
        if (TRI_DIAG == 9)
            return vec4(jerk_c / HOOKED_pt, 0.0, 1.0);
        float m = clamp(length(accel / HOOKED_pt) / ACCEL_DIAG_FS, 0.0, 1.0);
        vec3 c = m < 0.5 ? mix(vec3(0.0, 0.0, 0.25), vec3(0.0, 0.9, 0.9), m * 2.0)
                         : mix(vec3(0.0, 0.9, 0.9), vec3(1.0, 0.1, 0.0), (m - 0.5) * 2.0);
        return vec4(c, 1.0);
    }
    vec2 uv_a = HOOKED_pos - f_fwd * s + corr;
    vec2 uv_b = HOOKED_pos + f_fwd * (1.0 - s) + corr;
    vec4 sa = slot_tex(p, uv_a);
    vec4 sb = slot_tex(p + 1, uv_b);
    return mix(sa, sb, s);
}

//!TEXTURE MODE_MEM
//!SIZE 1440 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND READ_FIELD
//!BIND MODE_MEM
//!SAVE READ_MODE
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN read_view 0 >
//!DESC [reading] the per-cell mode memory: K candidate readings across frames, the heaviest reported with its support

// On a field the tracker aliases, the mean of its readings across frames shrinks toward zero and their mode does not.
// Each cell keeps MODE_K candidates (mean vx, vy, weight): the frame's raw reading joins the nearest within MODE_R px
// (mean <- mix(mean, r, MODE_ALPHA), weight += 1) or replaces the weakest. Weights decay by MODE_DECAY per frame, so
// the horizon is about 1 / (1 - MODE_DECAY) frames: 33 at 0.97, which a steady field needs to keep its consensus and
// which holds stale readings on transient motion.
// MODE_MISS / MODE_FAST, the adaptive horizon: a cell counts consecutive frames whose reading joined no candidate, and
// past MODE_MISS of them every weight also decays by MODE_FAST, so what the cell learned while still fades within a
// few frames of new motion, while a cell whose readings keep agreeing keeps the long horizon. Off (MODE_MISS huge) by
// default; MODE_MISS 2 with MODE_FAST 0.5 paints a walking figure on live action.
// MODE_MEM is 480 * MODE_K texels wide: a 4K frame's cells at MODE_K = 3.
const int   MODE_K = 3;
const float MODE_R = 1.5, MODE_DECAY = 0.97, MODE_ALPHA = 0.3;
const float MODE_MISS = 1.0e9, MODE_FAST = 0.5;

vec4 hook() {
    ivec2 coord = ivec2(READ_FIELD_pos * READ_FIELD_size);
    vec2 r = READ_FIELD_tex(READ_FIELD_pos).xy;
    vec4 cand[3];
    int best = 0, weakest = 0, hit = -1; float dbest = 1.0e9;
    for (int k = 0; k < MODE_K; k++) {
        cand[k] = imageLoad(MODE_MEM, ivec2(coord.x * MODE_K + k, coord.y));
        cand[k].z *= MODE_DECAY;
        float d = length(cand[k].xy - r);
        if (cand[k].z > 0.0 && d < MODE_R && d < dbest) { dbest = d; hit = k; }
        if (cand[k].z < cand[weakest].z) weakest = k;
    }
    float miss = (hit >= 0) ? 0.0 : cand[0].w + 1.0;        // consecutive misses, kept in candidate 0's spare component
    if (miss > MODE_MISS) for (int k = 0; k < MODE_K; k++) cand[k].z *= MODE_FAST;
    if (hit >= 0) { cand[hit].xy = mix(cand[hit].xy, r, MODE_ALPHA); cand[hit].z += 1.0; }
    else { cand[weakest] = vec4(r, 1.0, 0.0); }
    cand[0].w = miss;
    for (int k = 0; k < MODE_K; k++) {
        imageStore(MODE_MEM, ivec2(coord.x * MODE_K + k, coord.y), cand[k]);
        if (cand[k].z > cand[best].z) best = k;
    }
    return vec4(cand[best].xy, cand[best].z, 1.0);
}

//!TEXTURE READ_ACC
//!SIZE 480 270
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND READ_FIELD
//!BIND READ_ACC
//!BIND READ_MODE
//!SAVE READ_POOL
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN read_view 0 >
//!DESC [reading] the reading's memory: 13x13 pool then an exponential mean (READ_MEMORY 0), or the per-cell mode with a support-weighted pool (1)

// The pool (+/-48 px at READ_POOL_R 6) quiets the static background's speckle, and the memory steadies a mover's
// direction. READ_EMA_ALPHA is per output frame; 1.0 = no memory, which fast oscillators need: any memory averages
// them toward zero.
const float READ_EMA_ALPHA = 0.12;
// Jerk reads with no memory: a jerk is an impulse, which the memory flattens to near the noise floor.
const float READ_EMA_ALPHA_JERK = 1.0;
const int   READ_POOL_R    = 6;
// READ_MEMORY 1: the per-cell mode (the pass above) pooled over MODE_POOL_R cells, each weighted by its support, with
// no exponential mean (the mode is the memory). Radius 1 quiets the backdrop's speckle without shrinking the reading;
// a wide pool over aliasing cells shrinks it as the mean over frames does.
const int   READ_MEMORY    = 0;
const int   MODE_POOL_R    = 1;

vec4 hook() {
    ivec2 coord = ivec2(READ_FIELD_pos * READ_FIELD_size);
    if (READ_MEMORY == 1) {
        vec2 fpx = vec2(0.0); float wsum = 0.0;
        for (int j = -MODE_POOL_R; j <= MODE_POOL_R; j++)
            for (int i = -MODE_POOL_R; i <= MODE_POOL_R; i++) {
                vec3 c = READ_MODE_tex(READ_FIELD_pos + vec2(float(i), float(j)) * READ_FIELD_pt).xyz;
                fpx += c.xy * c.z; wsum += c.z;
            }
        return vec4(fpx / max(wsum, 1.0e-6), 0.0, 1.0);
    }
    vec2 fpx = vec2(0.0);
    for (int j = -READ_POOL_R; j <= READ_POOL_R; j++)
        for (int i = -READ_POOL_R; i <= READ_POOL_R; i++)
            fpx += READ_FIELD_tex(READ_FIELD_pos + vec2(float(i), float(j)) * READ_FIELD_pt).xy;
    fpx /= float((2 * READ_POOL_R + 1) * (2 * READ_POOL_R + 1));
    vec2 prev = imageLoad(READ_ACC, coord).xy;
    float alpha = (read_view == 3 || read_view == 6) ? READ_EMA_ALPHA_JERK : READ_EMA_ALPHA;
    vec2 acc = mix(prev, fpx, alpha);
    imageStore(READ_ACC, coord, vec4(acc, 0.0, 1.0));
    return vec4(acc, 0.0, 1.0);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND READ_FIELD
//!SAVE READ_DERIV
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!WHEN read_view 0 >
//!DESC [reading] the velocity gradient tensor by central differences over neighbouring cells: divergence, curl, the two shears (1/interval)

// Cells are 8 px apart, so a central difference spans 16 px; units are 1/interval. It reads the raw field because the
// pool's window damps the curl.
vec4 hook() {
    vec2 uv = READ_FIELD_pos; vec2 pt = READ_FIELD_pt;
    vec2 dfdx = (READ_FIELD_tex(uv + vec2(pt.x, 0.0)).xy - READ_FIELD_tex(uv - vec2(pt.x, 0.0)).xy) / 16.0;
    vec2 dfdy = (READ_FIELD_tex(uv + vec2(0.0, pt.y)).xy - READ_FIELD_tex(uv - vec2(0.0, pt.y)).xy) / 16.0;
    return vec4(dfdx.x + dfdy.y, dfdx.y - dfdy.x, dfdx.x - dfdy.y, dfdy.x + dfdx.y);
}

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND READ_POOL
//!SAVE READ_MAX1
//!WIDTH HOOKED.w 64 /
//!HEIGHT HOOKED.h 64 /
//!WHEN read_view 0 >
//!DESC [reading] the pooled field's largest magnitude in each 8x8 block of cells: the first stage of the frame's maximum

vec4 hook() {
    ivec2 base = ivec2(floor(HOOKED_pos * READ_POOL_size / 8.0)) * 8;
    float m = 0.0;
    for (int j = 0; j < 8; j++)
        for (int i = 0; i < 8; i++)
            m = max(m, length(READ_POOL_tex((vec2(base + ivec2(i, j)) + 0.5) * READ_POOL_pt).xy));
    return vec4(m, 0.0, 0.0, 1.0);
}

//!TEXTURE READ_SCALE
//!SIZE 1 1
//!FORMAT rgba32f
//!STORAGE

//!HOOK FRAME_MIX
//!BIND HOOKED
//!BIND READ_MAX1
//!BIND READ_SCALE
//!SAVE READ_MAX
//!WIDTH HOOKED.w HOOKED.w /
//!HEIGHT HOOKED.h HOOKED.h /
//!WHEN read_view 0 >
//!DESC [reading] the frame's maximum of the pooled field with a memory: the auto scale of the painting's opacity (read_alpha 0). One texel.

// The auto scale is an exposure: a rising maximum is followed at READ_AUTO_ATTACK per output frame and a falling one
// decays by READ_AUTO_DECAY (half-life 69 output frames), so a slowing scene fades rather than staying opaque. It never
// drops below the HI gate of the field it reads, so a still scene amplifies nothing. The manual scale (read_alpha > 0)
// bypasses all of this.
const float READ_AUTO_ATTACK    = 0.3;
const float READ_AUTO_DECAY     = 0.99;
const float READ_AUTO_FLOOR_VEL = 2.0;     // = READ_VEL_HI
const float READ_AUTO_FLOOR_ACC = 0.22;    // = READ_ACC_HI
const float READ_AUTO_FLOOR_JERK = 0.9;    // = READ_JERK_HI

vec4 hook() {
    ivec2 n = ivec2(READ_MAX1_size);
    float m = 0.0;
    for (int j = 0; j < n.y; j++)
        for (int i = 0; i < n.x; i++)
            m = max(m, READ_MAX1_tex((vec2(i, j) + 0.5) * READ_MAX1_pt).x);
    bool vel = (read_view == 1 || read_view == 4 || read_view >= 7);
    float fl = vel ? READ_AUTO_FLOOR_VEL : (read_view == 3 ? READ_AUTO_FLOOR_JERK : READ_AUTO_FLOOR_ACC);
    float prev = imageLoad(READ_SCALE, ivec2(0)).x;
    float s = (m > prev) ? mix(prev, m, READ_AUTO_ATTACK) : max(m, prev * READ_AUTO_DECAY);
    s = max(s, fl);
    imageStore(READ_SCALE, ivec2(0), vec4(s, m, 0.0, 1.0));
    return vec4(s, m, 0.0, 1.0);
}

//!HOOK FRAME_MIX
//!BIND FRAME_MIX
//!BIND READ_FIELD
//!BIND READ_POOL
//!BIND READ_MODE
//!BIND READ_DERIV
//!BIND READ_MAX
//!SAVE FRAME_MIX
//!WIDTH FRAME_MIX.w
//!HEIGHT FRAME_MIX.h
//!WHEN read_view 0 >
//!DESC [reading] paint the field over the picture (modes 1-3) or emit it raw for a machine (modes 4-9)

// velocity, acceleration and jerk from this shader's own stencil
// Gates in px per interval (velocity) or per interval^2 / ^3 (acceleration, jerk): below _LO nothing is drawn;
// visibility ramps from _LO to _HI and colour from _LO to _SAT. Set at 1280 wide: at 1920 the acceleration and jerk
// gates admit some speckle in foliage (doubling them clears most).
const float READ_VEL_LO  = 1.0,  READ_VEL_HI  = 2.0,  READ_VEL_SAT  = 3.0;
const float READ_ACC_LO  = 0.12, READ_ACC_HI  = 0.22, READ_ACC_SAT  = 0.30;
// Jerk, read without memory, has its own gates: its pooled floor is 0.32 px/interval^3 and an impulse reads 1.8-2.1,
// so the gates sit at about 1.5x, 3x and 4.5x the floor.
const float READ_JERK_LO = 0.5,  READ_JERK_HI = 0.9,  READ_JERK_SAT = 1.4;
// READ_GATE 1: visibility needs the UNPOOLED field to move within READ_GATE_R texels of 1/8 res (2 = 16 px, the
// tracker's own reach), so the pool cannot paint further than the tracker itself moved.
const int   READ_GATE     = 1;
const int   READ_GATE_R   = 2;
const float READ_PICTURE_LUMA = 0.35;   // unused: read_plate sets the brightness of the picture under the painting
// machine modes: 0.5 + px / (2 * FS), one full scale per field
const float READ_MACHINE_FS_VEL = 32.0;
const float READ_MACHINE_FS_ACC = 2.0;
const float READ_MACHINE_FS_JERK = 2.0;
const float READ_MACHINE_FS_DERIV = 0.5;    // 1/interval: divergence, curl, shear

vec3 read_hsv2rgb(vec3 c) {
    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

vec4 hook() {
    bool vel = (read_view == 1 || read_view == 4 || read_view >= 7);
    if (read_view == 7)      // the pooled reading, raw: what the painting shows, whichever memory
        return vec4(0.5 + READ_POOL_tex(FRAME_MIX_pos).xy * (0.5 / READ_MACHINE_FS_VEL), 0.5, 1.0);
    if (read_view == 9)      // the velocity gradient tensor, raw: divergence (R), curl (G), the first shear (B)
        return vec4(0.5 + READ_DERIV_tex(FRAME_MIX_pos).xyz * (0.5 / READ_MACHINE_FS_DERIV), 1.0);
    if (read_view == 8)      // the per-cell mode memory, raw
        return vec4(0.5 + READ_MODE_tex(FRAME_MIX_pos).xy * (0.5 / READ_MACHINE_FS_VEL), 0.5, 1.0);
    if (read_view >= 4) {
        float fs = (read_view == 4) ? READ_MACHINE_FS_VEL : (read_view == 5) ? READ_MACHINE_FS_ACC : READ_MACHINE_FS_JERK;
        vec2 f = READ_FIELD_tex(FRAME_MIX_pos).xy;
        return vec4(0.5 + f * (0.5 / fs), 0.5, 1.0);
    }
    bool jerk = (read_view == 3);
    float lo  = vel ? READ_VEL_LO  : (jerk ? READ_JERK_LO  : READ_ACC_LO);
    float hi  = vel ? READ_VEL_HI  : (jerk ? READ_JERK_HI  : READ_ACC_HI);
    float sat_full = vel ? READ_VEL_SAT : (jerk ? READ_JERK_SAT : READ_ACC_SAT);
    vec2 uv = FRAME_MIX_pos;
    // 4-tap soften: the pooled field keeps a faint per-texel checker that would dither the gate
    vec2 fpx = vec2(0.0);
    fpx += READ_POOL_tex(uv + vec2( 2.0,  2.0) * FRAME_MIX_pt).xy;
    fpx += READ_POOL_tex(uv + vec2(-2.0,  2.0) * FRAME_MIX_pt).xy;
    fpx += READ_POOL_tex(uv + vec2( 2.0, -2.0) * FRAME_MIX_pt).xy;
    fpx += READ_POOL_tex(uv + vec2(-2.0, -2.0) * FRAME_MIX_pt).xy;
    fpx *= 0.25;
    float mag = length(fpx);
    float vis = smoothstep(lo, hi, mag) * 0.9;
    if (read_alpha >= 0.0) {
        // The gate above decides WHETHER a texel is painted; this decides HOW MUCH, so a rotating disc (v = omega r)
        // shows as a wheel fading to its axis rather than saturated everywhere past the gate. read_alpha > 0: a manual
        // full scale in px per interval (a tenth of it per interval^2 or ^3); 0, the default: the frame's running
        // maximum of the pooled field, from the READ_MAX pass.
        float afs = (read_alpha > 0.0) ? (vel ? read_alpha : read_alpha * (READ_ACC_SAT / READ_VEL_SAT))
                                       : READ_MAX_tex(vec2(0.5)).x;
        vis *= clamp(mag / afs, 0.0, 1.0);
    }
    if (READ_GATE == 1) {
        float rawmag = 0.0;
        for (int j = -READ_GATE_R; j <= READ_GATE_R; j++)
            for (int i = -READ_GATE_R; i <= READ_GATE_R; i++)
                rawmag = max(rawmag, length(READ_FIELD_tex(uv + vec2(float(i), float(j)) * READ_FIELD_pt).xy));
        vis *= smoothstep(0.5 * lo, lo, rawmag);
    }
    vec2 bpx = min(uv, 1.0 - uv) * FRAME_MIX_size;
    vis *= smoothstep(4.0, 28.0, min(bpx.x, bpx.y));
    float sat = 0.95 * smoothstep(lo, sat_full, mag);
    // screen space, +y down: red = moving right, cyan = left, purple/blue = down, yellow-green = up
    float hue = fract(atan(fpx.y, fpx.x) / (2.0 * 3.14159265) + 1.0);
    vec4 pic = FRAME_MIX_tex(FRAME_MIX_pos);
    float lum = dot(pic.rgb, vec3(0.2126, 0.7152, 0.0722));
    // the picture keeps its colour under the painting, at read_plate of its brightness; the default is 1 because a
    // dimmed plate of a dark film shows no colour to the eye
    vec3 reading = mix(pic.rgb * read_plate, read_hsv2rgb(vec3(hue, sat, 1.0)), vis);
    return vec4(reading, pic.a);
}
