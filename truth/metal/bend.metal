// The measured bend (truth/estimators/ifnet.py: leads, trust, measured, agreement, seed, bend; rife.py --curve
// cubic) as Metal compute kernels, for a player that already has each pair's half-way fields from a two-frame
// network on the Neural Engine.
//
// Every field is a planar float32 buffer: channel c of a (C, H, W) field at (c * H + y) * W + x, as PyTorch keeps
// it. Motions are in pixels, from the pixel they sit on. Frames are 0-1, sRGB-encoded, three planes.
//
// The passes, in order (truth/metal/check_bend.py drives them against the PyTorch reference):
//   unwind     a pair's half-way fields read on one of its frames' own pixels: the lead to the outer frame
//   warp       a field pulled along a motion (bilinear, coordinates clamped to the frame: grid_sample's border mode)
//   box_trust  how far two pictures of the same points bear each other out, before the whole-frame scaling
//   row_sums, scale_by_mean   that scaling: the map times clamp((its mean - 0.5) / 0.3, 0, 1)
//   seed_bend  the two accelerations at the in-between, their one weight, and the bend they imply
//   final_pass the pair's fields moved by the bend, and the in-between drawn from them

#include <metal_stdlib>
using namespace metal;

struct Size { uint W; uint H; };

// Bilinear at (x, y) in pixel-centre coordinates, the coordinates clamped to the frame first.
inline float tap(device const float *p, Size s, float x, float y) {
    x = clamp(x, 0.0f, float(s.W - 1));
    y = clamp(y, 0.0f, float(s.H - 1));
    float fx = floor(x), fy = floor(y);
    uint x0 = uint(fx), y0 = uint(fy);
    uint x1 = min(x0 + 1, s.W - 1), y1 = min(y0 + 1, s.H - 1);
    float ax = x - fx, ay = y - fy;
    float top = p[y0 * s.W + x0] * (1.0f - ax) + p[y0 * s.W + x1] * ax;
    float bot = p[y1 * s.W + x0] * (1.0f - ax) + p[y1 * s.W + x1] * ax;
    return top * (1.0f - ay) + bot * ay;
}

// g: a pair's half-way fields (4 planes: to its first frame dx, dy, to its second dx, dy). `to` is 0 to read them on
// the first frame's pixels (the motion first -> second), 2 for the second's (second -> first). For each pixel P of
// that frame, the in-between pixel q with q + g_to(q) = P is found by `rounds` rounds of q = P - g_to(q); the answer
// is the point's place in the other frame, less P. Out: 2 planes.
kernel void unwind(device const float *g [[buffer(0)]], device float *out [[buffer(1)]],
                   constant Size &s [[buffer(2)]], constant uint &to [[buffer(3)]], constant uint &rounds [[buffer(4)]],
                   uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    uint n = s.W * s.H, i = p.y * s.W + p.x, other = 2 - to;
    device const float *tx = g + to * n, *ty = g + (to + 1) * n, *ox = g + other * n, *oy = g + (other + 1) * n;
    float ux = -tx[i], uy = -ty[i];
    for (uint r = 0; r < rounds; r++) {
        float qx = float(p.x) + ux, qy = float(p.y) + uy;
        float nx = -tap(tx, s, qx, qy), ny = -tap(ty, s, qx, qy);
        ux = nx; uy = ny;
    }
    float qx = float(p.x) + ux, qy = float(p.y) + uy;
    out[i] = tap(ox, s, qx, qy) - tap(tx, s, qx, qy);
    out[n + i] = tap(oy, s, qx, qy) - tap(ty, s, qx, qy);
}

// out(p) = src(p + flow(p)) for each of src's `channels` planes; the motion is planes `at` and `at + 1` of `flow`.
kernel void warp(device const float *src [[buffer(0)]], device const float *flow [[buffer(1)]], device float *out [[buffer(2)]],
                 constant Size &s [[buffer(3)]], constant uint &channels [[buffer(4)]], constant uint &at [[buffer(5)]],
                 uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    uint n = s.W * s.H, i = p.y * s.W + p.x;
    float qx = float(p.x) + flow[at * n + i], qy = float(p.y) + flow[(at + 1) * n + i];
    for (uint c = 0; c < channels; c++)
        out[c * n + i] = tap(src + c * n, s, qx, qy);
}

// exp(-(d / scale)^2), d the mean over the three colours of |the 5 x 5 mean of x - y| (edges repeated).
kernel void box_trust(device const float *x [[buffer(0)]], device const float *y [[buffer(1)]], device float *t [[buffer(2)]],
                      constant Size &s [[buffer(3)]], constant float &scale [[buffer(4)]],
                      uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    uint n = s.W * s.H;
    float d = 0.0f;
    for (uint c = 0; c < 3; c++) {
        float sum = 0.0f;
        for (int dy = -2; dy <= 2; dy++) {
            uint yy = uint(clamp(int(p.y) + dy, 0, int(s.H) - 1));
            for (int dx = -2; dx <= 2; dx++) {
                uint j = c * n + yy * s.W + uint(clamp(int(p.x) + dx, 0, int(s.W) - 1));
                sum += x[j] - y[j];
            }
        }
        d += fabs(sum / 25.0f);
    }
    d /= 3.0f;
    float r = d / scale;
    t[p.y * s.W + p.x] = exp(-r * r);
}

// One thread a row: the row's sum.
kernel void row_sums(device const float *t [[buffer(0)]], device float *rows [[buffer(1)]], constant Size &s [[buffer(2)]],
                     uint y [[thread_position_in_grid]]) {
    if (y >= s.H) return;
    float sum = 0.0f;
    for (uint x = 0; x < s.W; x++)
        sum += t[y * s.W + x];
    rows[y] = sum;
}

// t times clamp((mean - 0.5) / 0.3, 0, 1), the mean from the row sums. (Every thread adds the rows up again: a few
// hundred reads, cheap beside the warps.)
kernel void scale_by_mean(device float *t [[buffer(0)]], device const float *rows [[buffer(1)]], constant Size &s [[buffer(2)]],
                          uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    float sum = 0.0f;
    for (uint y = 0; y < s.H; y++)
        sum += rows[y];
    float mean = sum / float(s.W * s.H);
    t[p.y * s.W + p.x] *= clamp((mean - 0.5f) / 0.3f, 0.0f, 1.0f);
}

inline float2 tame(float2 v, float top) {
    return v * min(top / max(length(v), 1e-6f), 1.0f);
}

// At each in-between pixel: the leads (ma: the motion from frame 0 to A on frame 0's pixels and its trust, 3
// planes; mb: frame 1 to B on frame 1's pixels) carried along the pair's two motions (flow, 4 planes) give the
// mean acceleration and the jerk; one weight (both leads' trust x the pair's trust tp x the two accelerations'
// agreement); and the bend at w, exact for a cubic path. Out: 2 planes.
kernel void seed_bend(device const float *flow [[buffer(0)]], device const float *ma [[buffer(1)]], device const float *mb [[buffer(2)]],
                      device const float *tp [[buffer(3)]], device float *by [[buffer(4)]],
                      constant Size &s [[buffer(5)]], constant float &w [[buffer(6)]],
                      uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    uint n = s.W * s.H, i = p.y * s.W + p.x;
    float2 f0 = float2(flow[i], flow[n + i]), f1 = float2(flow[2 * n + i], flow[3 * n + i]);
    float2 q0 = float2(p) + f0, q1 = float2(p) + f1;
    float3 la = float3(tap(ma, s, q0.x, q0.y), tap(ma + n, s, q0.x, q0.y), tap(ma + 2 * n, s, q0.x, q0.y));
    float3 lb = float3(tap(mb, s, q1.x, q1.y), tap(mb + n, s, q1.x, q1.y), tap(mb + 2 * n, s, q1.x, q1.y));
    float2 d = f1 - f0;
    float2 mean = (la.xy + lb.xy) / 2.0f, jerk = lb.xy - la.xy - 2.0f * d;
    float sure = la.z * lb.z * tp[i];
    mean = tame(mean, 16.0f);
    jerk = tame(jerk, 32.0f);
    float r = length(jerk) / (length(mean - jerk / 2.0f) + length(mean + jerk / 2.0f) + 1.0f);
    sure *= 1.0f - r * r;
    float2 a0 = (mean - jerk / 2.0f) * sure, a1 = (mean + jerk / 2.0f) * sure;
    float2 b = w * (1.0f - w) / 2.0f * (a0 * (2.0f - w) / 3.0f + a1 * (1.0f + w) / 3.0f);
    by[i] = b.x;
    by[n + i] = b.y;
}

// The pair's motions and mask logit pulled along the bend, the motions moved by it, and the in-between drawn: frame 0
// and frame 1 pulled along their motions and mixed by the mask. Out: the picture (3 planes) and the motions (4).
kernel void final_pass(device const float *flow [[buffer(0)]], device const float *logit [[buffer(1)]], device const float *by [[buffer(2)]],
                       device const float *img0 [[buffer(3)]], device const float *img1 [[buffer(4)]],
                       device float *out [[buffer(5)]], device float *moved [[buffer(6)]],
                       constant Size &s [[buffer(7)]], uint2 p [[thread_position_in_grid]]) {
    if (p.x >= s.W || p.y >= s.H) return;
    uint n = s.W * s.H, i = p.y * s.W + p.x;
    float2 b = float2(by[i], by[n + i]);
    float2 q = float2(p) + b;
    float4 f = float4(tap(flow, s, q.x, q.y), tap(flow + n, s, q.x, q.y), tap(flow + 2 * n, s, q.x, q.y), tap(flow + 3 * n, s, q.x, q.y));
    f += float4(b, b);
    float share = 1.0f / (1.0f + exp(-tap(logit, s, q.x, q.y)));
    float2 q0 = float2(p) + f.xy, q1 = float2(p) + f.zw;
    for (uint c = 0; c < 3; c++)
        out[c * n + i] = tap(img0 + c * n, s, q0.x, q0.y) * share + tap(img1 + c * n, s, q1.x, q1.y) * (1.0f - share);
    for (uint c = 0; c < 4; c++)
        moved[c * n + i] = f[c];
}
