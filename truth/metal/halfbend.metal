// The measured bend in Cadence's form (truth/estimators/halfbend.py), as Metal compute kernels in Cadence's own
// layouts. RIFEEngine.swift carries a copy of this text in its MSL; truth/metal/check_halfbend.py compares these
// kernels with the PyTorch reference.
//
// Layouts (Cadence's): a field is a one-channel texture w2 wide and C x h2 high, channel c in rows c * h2 to
// (c + 1) * h2 - 1. The core's output (`fm`, float16) holds the two motions from the in-between (to frame 0: dx, dy;
// to frame 1: dx, dy) in half-size pixels and the mask logit. A lead (float32) holds a motion from a frame to its
// neighbour on that frame's half-size pixels (dx, dy) and its trust before the whole-frame scaling. Source frames
// are Cadence's textures of the picture's own size (Wc x Hc), read bilinear and clamped to the picture.
//
// Per lead (twice per source pair, from a field the core already made for an in-between):
//   hbUnwind  the field read on one of its frames' own pixels: the motion to the pair's other frame
//   hbDiff, hbBox   how far the other frame, pulled along that motion, bears the frame out (3 x 3 mean of the
//             colour difference, exp(-(d / 0.05)^2))
//   hbRows, hbTotal   the trust map's mean over the picture -> the scale clamp((mean - 0.5) / 0.3, 0, 1)
// Per in-between:
//   hbDiff, hbBox, hbRows, hbTotal   the same for the pair's own two frames pulled to the in-between
//   hbBend    the two accelerations, their one weight and the bend at phase t; the pair's motions and logit moved by
//             it, written as a new field that Cadence's blend reads in place of the core's.

#include <metal_stdlib>
using namespace metal;

struct HB { uint w2; uint h2; uint Wc; uint Hc; uint pw; uint ph; float t; uint to; };

static inline float hbBil(texture2d<float, access::read> t, float x, float y, uint Wc, uint Hc, uint c) {
    x = clamp(x, 0.0f, float(Wc - 1u)); y = clamp(y, 0.0f, float(Hc - 1u));
    float fx = floor(x), fy = floor(y), ax = x - fx, ay = y - fy;
    uint x0 = uint(fx), y0 = uint(fy), x1 = min(x0 + 1u, Wc - 1u), y1 = min(y0 + 1u, Hc - 1u);
    float a = t.read(uint2(x0, y0))[c], b = t.read(uint2(x1, y0))[c], d = t.read(uint2(x0, y1))[c], e = t.read(uint2(x1, y1))[c];
    return mix(mix(a, b, ax), mix(d, e, ax), ay);
}
// A source frame at half-size pixel (hx, hy): the full-size frame at (2 hx + 0.5, 2 hy + 0.5).
static inline float3 hbPic(texture2d<float, access::read> t, float2 h, uint Wc, uint Hc) {
    float x = h.x * 2.0f + 0.5f, y = h.y * 2.0f + 0.5f;
    return float3(hbBil(t, x, y, Wc, Hc, 0), hbBil(t, x, y, Wc, Hc, 1), hbBil(t, x, y, Wc, Hc, 2));
}
static inline float hbAt(texture2d<float, access::read> f, uint c, uint2 g, uint h2) { return f.read(uint2(g.x, g.y + c * h2)).r; }
// Channel c of a field, bilinear at (x, y), the coordinates clamped to the half-size grid.
static inline float hbTap(texture2d<float, access::read> f, uint c, float2 q, uint w2, uint h2) {
    float x = clamp(q.x, 0.0f, float(w2 - 1u)), y = clamp(q.y, 0.0f, float(h2 - 1u));
    float fx = floor(x), fy = floor(y), ax = x - fx, ay = y - fy;
    uint x0 = uint(fx), y0 = uint(fy), x1 = min(x0 + 1u, w2 - 1u), y1 = min(y0 + 1u, h2 - 1u), o = c * h2;
    float a = f.read(uint2(x0, y0 + o)).r, b = f.read(uint2(x1, y0 + o)).r;
    float d = f.read(uint2(x0, y1 + o)).r, e = f.read(uint2(x1, y1 + o)).r;
    return mix(mix(a, b, ax), mix(d, e, ax), ay);
}
static inline float2 hbTame(float2 v, float top) { return v * min(top / max(length(v), 1e-6f), 1.0f); }

// p.to = 0: read the field on its first frame's pixels (the motion to its second frame); 2: on its second frame's
// (the motion to its first). For each pixel P, the in-between pixel q with q + f_to(q) = P is found by three rounds
// of q = P - f_to(q); the answer is f_other(q) - f_to(q). Out: lead channels 0 and 1.
kernel void hbUnwind(texture2d<float, access::read> fm [[texture(0)]], texture2d<float, access::write> lead [[texture(1)]],
                     constant HB& p [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    if (g.x >= p.w2 || g.y >= p.h2) return;
    uint to = p.to, other = 2u - p.to;
    float2 u = -float2(hbAt(fm, to, g, p.h2), hbAt(fm, to + 1u, g, p.h2));
    for (uint r = 0u; r < 3u; r++) {
        float2 q = float2(g) + u;
        u = -float2(hbTap(fm, to, q, p.w2, p.h2), hbTap(fm, to + 1u, q, p.w2, p.h2));
    }
    float2 q = float2(g) + u;
    float2 m = float2(hbTap(fm, other, q, p.w2, p.h2) - hbTap(fm, to, q, p.w2, p.h2),
                      hbTap(fm, other + 1u, q, p.w2, p.h2) - hbTap(fm, to + 1u, q, p.w2, p.h2));
    lead.write(float4(m.x), uint2(g.x, g.y));
    lead.write(float4(m.y), uint2(g.x, g.y + p.h2));
}

// Trust, in two passes. hbDiff: frame a pulled along field fa's channels (ca, ca + 1) less frame b pulled along fb's
// (cb, cb + 1), or not moved when bMoves is 0, at each half-size pixel (RGB into `diff`, w2 x h2). hbBox: from that,
// exp(-(d / 0.05)^2), d the mean over the colours of |the 3 x 3 mean of the difference| (neighbours clamped to the
// grid), written to channel `tc` of `out`.
struct HT { uint ca; uint cb; uint bMoves; uint tc; };
kernel void hbDiff(texture2d<float, access::read> a [[texture(0)]], texture2d<float, access::read> b [[texture(1)]],
                   texture2d<float, access::read> fa [[texture(2)]], texture2d<float, access::read> fb [[texture(3)]],
                   texture2d<float, access::write> diff [[texture(4)]],
                   constant HB& p [[buffer(0)]], constant HT& h [[buffer(1)]], uint2 g [[thread_position_in_grid]]) {
    if (g.x >= p.w2 || g.y >= p.h2) return;
    float2 qa = float2(g) + float2(hbAt(fa, h.ca, g, p.h2), hbAt(fa, h.ca + 1u, g, p.h2));
    float2 qb = float2(g) + (h.bMoves ? float2(hbAt(fb, h.cb, g, p.h2), hbAt(fb, h.cb + 1u, g, p.h2)) : float2(0.0f));
    diff.write(float4(hbPic(a, qa, p.Wc, p.Hc) - hbPic(b, qb, p.Wc, p.Hc), 0.0f), g);
}
kernel void hbBox(texture2d<float, access::read> diff [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                  constant HB& p [[buffer(0)]], constant HT& h [[buffer(1)]], uint2 g [[thread_position_in_grid]]) {
    if (g.x >= p.w2 || g.y >= p.h2) return;
    float3 sum = 0.0f;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            uint2 n = uint2(uint(clamp(int(g.x) + dx, 0, int(p.w2) - 1)), uint(clamp(int(g.y) + dy, 0, int(p.h2) - 1)));
            sum += diff.read(n).rgb;
        }
    }
    float3 m = fabs(sum / 9.0f);
    float r = (m.x + m.y + m.z) / 3.0f / 0.05f;
    out.write(float4(exp(-r * r)), uint2(g.x, g.y + h.tc * p.h2));
}

// One thread a row of the picture: the sum of channel `tc` of t over the picture's columns.
kernel void hbRows(texture2d<float, access::read> t [[texture(0)]], device float* rows [[buffer(1)]],
                   constant HB& p [[buffer(0)]], constant uint& tc [[buffer(2)]], uint y [[thread_position_in_grid]]) {
    if (y >= p.ph) return;
    float s = 0.0f;
    for (uint x = 0u; x < p.pw; x++) s += t.read(uint2(x, y + tc * p.h2)).r;
    rows[y] = s;
}

// One thread: the rows added up, and the whole map's scale clamp((mean - 0.5) / 0.3, 0, 1) into scale[0].
kernel void hbTotal(device const float* rows [[buffer(1)]], device float* scale [[buffer(2)]],
                    constant HB& p [[buffer(0)]], uint i [[thread_position_in_grid]]) {
    if (i > 0u) return;
    float s = 0.0f;
    for (uint y = 0u; y < p.ph; y++) s += rows[y];
    scale[0] = clamp((s / float(p.pw * p.ph) - 0.5f) / 0.3f, 0.0f, 1.0f);
}

// At each half-size in-between pixel: the leads (la into frame 0 from the pair before, lb out of frame 1 to the pair
// after) carried along the pair's two motions give the mean acceleration and the jerk; one weight (both leads' trust,
// the pair's own trust tp, each times its scale, and the two accelerations' agreement); the bend at phase p.t; and
// the pair's field pulled along the bend, its motions moved by it. Out: a 5-channel field like the core's.
kernel void hbBend(texture2d<float, access::read> fm [[texture(0)]], texture2d<float, access::read> la [[texture(1)]],
                   texture2d<float, access::read> lb [[texture(2)]], texture2d<float, access::read> tp [[texture(3)]],
                   texture2d<float, access::write> bent [[texture(4)]],
                   constant HB& p [[buffer(0)]], device const float* sa [[buffer(1)]], device const float* sb [[buffer(2)]],
                   device const float* sp [[buffer(3)]], uint2 g [[thread_position_in_grid]]) {
    if (g.x >= p.w2 || g.y >= p.h2) return;
    float2 f0 = float2(hbAt(fm, 0u, g, p.h2), hbAt(fm, 1u, g, p.h2)), f1 = float2(hbAt(fm, 2u, g, p.h2), hbAt(fm, 3u, g, p.h2));
    float2 q0 = float2(g) + f0, q1 = float2(g) + f1;
    float3 A = float3(hbTap(la, 0u, q0, p.w2, p.h2), hbTap(la, 1u, q0, p.w2, p.h2), hbTap(la, 2u, q0, p.w2, p.h2) * sa[0]);
    float3 B = float3(hbTap(lb, 0u, q1, p.w2, p.h2), hbTap(lb, 1u, q1, p.w2, p.h2), hbTap(lb, 2u, q1, p.w2, p.h2) * sb[0]);
    float2 d = f1 - f0;
    float2 mean = (A.xy + B.xy) / 2.0f, jerk = B.xy - A.xy - 2.0f * d;
    float sure = A.z * B.z * tp.read(g).r * sp[0];
    mean = hbTame(mean, 8.0f);
    jerk = hbTame(jerk, 16.0f);
    float r = length(jerk) / (length(mean - jerk / 2.0f) + length(mean + jerk / 2.0f) + 0.5f);
    sure *= 1.0f - r * r;
    float w = p.t;
    float2 a0 = (mean - jerk / 2.0f) * sure, a1 = (mean + jerk / 2.0f) * sure;
    float2 by = w * (1.0f - w) / 2.0f * (a0 * (2.0f - w) / 3.0f + a1 * (1.0f + w) / 3.0f);
    float2 q = float2(g) + by;
    bent.write(float4(hbTap(fm, 0u, q, p.w2, p.h2) + by.x), uint2(g.x, g.y));
    bent.write(float4(hbTap(fm, 1u, q, p.w2, p.h2) + by.y), uint2(g.x, g.y + p.h2));
    bent.write(float4(hbTap(fm, 2u, q, p.w2, p.h2) + by.x), uint2(g.x, g.y + 2u * p.h2));
    bent.write(float4(hbTap(fm, 3u, q, p.w2, p.h2) + by.y), uint2(g.x, g.y + 3u * p.h2));
    bent.write(float4(hbTap(fm, 4u, q, p.w2, p.h2)), uint2(g.x, g.y + 4u * p.h2));
}
