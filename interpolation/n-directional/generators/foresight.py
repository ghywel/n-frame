"""The FORESIGHT SEED: the temporal seed mirrored in time.

In the core a pair's coarse search starts one of its descents from the PREVIOUS window's flow for that pair -- the
past-adjacent pair's motion at this texel -- and its 1/8 arbitration adds a prior toward it where that flow
round-trips (SEED_TEMP_LAMBDA). The next pair's flow is computed in the same window, so it can serve the same way.
This transform gives a generated pair that has a later neighbour (BC from CD in the quad; CD from DE and BC from CD
in the quint):

  - a fourth coarse descent from the neighbour's arbitrated 1/8 flow at the same texel, its result kept in the
    spare .zw half of the coarse cache that holds the temporal descent;
  - a fifth 1/8 candidate refined from that descent;
  - a prior toward the neighbour's flow under the same round-trip trust the temporal prior uses: SEED_FUT_LAMBDA,
    the mirror of SEED_TEMP_LAMBDA.

Forward flows take the neighbour's forward flow, backward flows its backward flow. For the neighbour's caches to
hold this window's values the generators emit the later pair first.

SEED_FUT_LAMBDA is 0, so the candidate is offered alone. A prior toward the next pair's flow breaks sub-texel ties
between refinements of one basin in favour of the one nearest that flow, which draws a flat object's leading edge a
fraction of a pixel too far along. The prior's terms stay in the shader at zero weight.

Every substitution is asserted to match exactly once: one that silently matched nothing would leave a shader that
loads and runs without the seed.
"""
import re

import gen_tridirectional as T3

SEED_FUT_LAMBDA = "0.0"   # the foresight prior per 1/8 texel, toward the next pair's flow; "0.0" = candidate only


def _sub1(nb, old, new, what):
    n = nb.count(old)
    assert n == 1, f"foresight {what}: expected 1 match, found {n}"
    return nb.replace(old, new)


def _desc(nb, note):
    m = re.search(r"^//!DESC (.+)$", nb, re.M)
    assert m, "foresight: no DESC line"
    return nb[:m.start()] + "//!DESC " + m.group(1) + " " + note + nb[m.end():]


def applies(core_text):
    """The core carries the temporal seed, so the foresight seed has something to mirror."""
    return "SEED_TEMP_LAMBDA" in core_text


def foresight(nb, own_fwd, own_bwd, fut_fwd, fut_bwd):
    """Patch one shifted block of pair (own_fwd/own_bwd) to read pair (fut_fwd/fut_bwd); other blocks pass through.

    The fused coarse search (both directions in one pass, saving FLOW_S_<fwd>) takes the fourth descent; the two
    1/8 refines that arbitrate the seeds before propagation (FLOW_E_<own>_RAW) take the fifth candidate and the
    prior.
    """
    save, _ = T3.block_id(nb)
    if save == f"FLOW_S_{own_fwd}":
        return _coarse(nb, own_fwd, own_bwd, fut_fwd, fut_bwd)
    if save == f"FLOW_E_{own_fwd}_RAW":
        return _refine(nb, own_fwd, fut_fwd, fut_bwd, "uv_a")
    if save == f"FLOW_E_{own_bwd}_RAW":
        return _refine(nb, own_bwd, fut_bwd, fut_fwd, "uv_b")
    return nb


def _coarse(nb, own_fwd, own_bwd, fut_fwd, fut_bwd):
    # the backward twin (coarse_ba): descend_s2 / uv_b / the backward caches
    nb = _sub1(nb,
               f"    vec2 prev_s = imageLoad(FLOW_S_{own_bwd}_CACHE, coord).xy * LUMA_A_S_pt;\n",
               f"    vec2 prev_s = imageLoad(FLOW_S_{own_bwd}_CACHE, coord).xy * LUMA_A_S_pt;\n"
               f"    vec2 fut_s = imageLoad(FLOW_E_{fut_bwd}_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;\n",
               "coarse bwd prev_s")
    nb = _sub1(nb,
               f"    vec2 off_c = descend_s2(uv_b, prev_s, cost_c);\n"
               f"    imageStore(FLOW_S_{own_bwd}_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));\n",
               f"    vec2 off_c = descend_s2(uv_b, prev_s, cost_c);\n"
               f"    float cost_f;\n"
               f"    vec2 off_f = descend_s2(uv_b, fut_s, cost_f);\n"
               f"    imageStore(FLOW_S_{own_bwd}_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));\n",
               "coarse bwd descent")
    # the forward direction (hook): descend_s / uv_a / the forward caches
    nb = _sub1(nb,
               f"    vec2 prev_s = imageLoad(FLOW_S_{own_fwd}_CACHE, coord).xy * LUMA_A_S_pt;\n",
               f"    vec2 prev_s = imageLoad(FLOW_S_{own_fwd}_CACHE, coord).xy * LUMA_A_S_pt;\n"
               f"    vec2 fut_s = imageLoad(FLOW_E_{fut_fwd}_CACHE, coord * 2).xy * 0.5 * LUMA_A_S_pt;\n",
               "coarse fwd prev_s")
    nb = _sub1(nb,
               f"    vec2 off_c = descend_s(uv_a, prev_s, cost_c);\n"
               f"    imageStore(FLOW_S_{own_fwd}_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, 0.0, 0.0));\n",
               f"    vec2 off_c = descend_s(uv_a, prev_s, cost_c);\n"
               f"    float cost_f;\n"
               f"    vec2 off_f = descend_s(uv_a, fut_s, cost_f);\n"
               f"    imageStore(FLOW_S_{own_fwd}_CACHE2, coord, vec4(off_c / LUMA_A_S_pt, off_f / LUMA_A_S_pt));\n",
               "coarse fwd descent")
    nb = T3.add_binds(nb, [f"FLOW_E_{fut_fwd}_CACHE", f"FLOW_E_{fut_bwd}_CACHE"])
    return _desc(nb, f"[foresight: fourth descent from the {fut_fwd}/{fut_bwd} 1/8 flow]")


def _refine(nb, own, fut, fut_rev, uv):
    # after the SEED_RT_MAX line, whatever its comment says
    nb, n = re.subn(r"(?m)^(const float SEED_RT_MAX = 1\.0;.*\n)",
                    lambda m: m.group(1) + f"const float SEED_FUT_LAMBDA = {SEED_FUT_LAMBDA};"
                    "   // the prior toward the NEXT pair's flow: SEED_TEMP_LAMBDA mirrored in time\n", nb)
    assert n == 1, f"foresight: SEED_FUT_LAMBDA: the SEED_RT_MAX line matched {n} times, not once"
    nb = _sub1(nb,
               "    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;\n",
               "    float tl = trusted ? SEED_TEMP_LAMBDA : 0.0;\n"
               f"    // ---- the foresight seed: the next pair's flow at this texel, trusted where IT round-trips ----\n"
               f"    vec2 fut_e = imageLoad(FLOW_E_{fut}_CACHE, coord).xy * LUMA_A_E_pt;\n"
               f"    ivec2 fcoord = clamp(ivec2(({uv} + fut_e) * LUMA_A_E_size), ivec2(0), ivec2(LUMA_A_E_size) - 1);\n"
               f"    vec2 fut_rev = imageLoad(FLOW_E_{fut_rev}_CACHE, fcoord).xy * LUMA_A_E_pt;\n"
               f"    float rt_f = length((fut_e + fut_rev) / LUMA_A_E_pt);\n"
               f"    bool trusted_f = rt_f < SEED_RT_MAX && length(fut_e) > 0.0;\n"
               f"    float fl = trusted_f ? SEED_FUT_LAMBDA : 0.0;\n",
               "tl line")
    nb = _sub1(nb,
               f"    vec2 base_off3 = imageLoad(FLOW_S_{own}_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;\n"
               f"    float sad_a, sad_b, sad_c;\n",
               f"    vec2 base_off3 = imageLoad(FLOW_S_{own}_CACHE2, scoord).xy * 2.0 * LUMA_A_E_pt;\n"
               f"    vec2 base_off4 = imageLoad(FLOW_S_{own}_CACHE2, scoord).zw * 2.0 * LUMA_A_E_pt;\n"
               f"    float sad_a, sad_b, sad_c, sad_f;\n",
               "base_off3")
    nb = _sub1(nb,
               f"    vec2 ref_c = refine_e({uv}, base_off3, sad_c);\n",
               f"    vec2 ref_c = refine_e({uv}, base_off3, sad_c);\n"
               f"    vec2 ref_f = refine_e({uv}, base_off4, sad_f);\n",
               "ref_c")
    for s in ("a", "b"):
        nb = _sub1(nb,
                   f" + tl * length((ref_{s} - prev_e) / LUMA_A_E_pt);\n",
                   f" + tl * length((ref_{s} - prev_e) / LUMA_A_E_pt) + fl * length((ref_{s} - fut_e) / LUMA_A_E_pt);\n",
                   f"score_{s}")
    nb = _sub1(nb,
               " + tl * length((ref_c - prev_e) / LUMA_A_E_pt) : 1.0e30;\n",
               " + tl * length((ref_c - prev_e) / LUMA_A_E_pt) + fl * length((ref_c - fut_e) / LUMA_A_E_pt) : 1.0e30;\n"
               "    float score_f = trusted_f ? sad_f + SEED_MAG_LAMBDA * length(ref_f / LUMA_A_E_pt) + tl * length((ref_f - prev_e) / LUMA_A_E_pt) + fl * length((ref_f - fut_e) / LUMA_A_E_pt) : 1.0e30;\n",
               "score_c")
    nb = _sub1(nb,
               " + tl * length((ref_d - prev_e) / LUMA_A_E_pt);\n",
               " + tl * length((ref_d - prev_e) / LUMA_A_E_pt) + fl * length((ref_d - fut_e) / LUMA_A_E_pt);\n",
               "score_d")
    nb = _sub1(nb,
               "    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }\n",
               "    if (score_c < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_c; best_score = score_c; }\n"
               "    if (score_f < best_score * (1.0 - TIE_MARGIN)) { best_off = ref_f; best_score = score_f; }\n",
               "arbitration")
    nb = _sub1(nb,
               "(best_off == ref_b) ? sad_b : sad_c;\n",
               "(best_off == ref_b) ? sad_b : (best_off == ref_c) ? sad_c : sad_f;\n",
               "best_sad")
    nb = T3.add_binds(nb, [f"FLOW_E_{fut}_CACHE", f"FLOW_E_{fut_rev}_CACHE"])
    return _desc(nb, f"[foresight: fifth candidate and prior from the {fut} 1/8 flow]")
