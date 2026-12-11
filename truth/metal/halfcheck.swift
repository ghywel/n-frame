// halfcheck DIR SOURCE.metal: the bend in Cadence's form (halfbend.metal) on the GPU, for check_halfbend.py.
//
// DIR holds meta.json ({"w2", "h2", "Wc", "Hc", "t"}) and raw little-endian files:
//   fa.f16, fm.f16, fb.f16   5-channel half-size fields as Cadence's core writes them (float16, w2 x 5 h2): the pair
//                            before at its phase tb, the pair itself at t, the pair after at its phase tf
//   prev.f32, f0.f32, f1.f32, next.f32   the four source frames, Wc x Hc x 4 (RGBA float32, interleaved)
// The passes run as RIFEEngine runs them, into Cadence's texture layouts. Written back into DIR: metal-la.f32 and
// metal-lb.f32 (the two leads, 3 channels, w2 x 3 h2), metal-tp.f32 (the pair's trust, w2 x h2), metal-scales.f32
// (the lead into frame 0's scale, the lead out of frame 1's, the pair's), metal-bent.f32 (the moved field, 5
// channels). No timing is taken.

import Foundation
import Metal

struct Meta: Decodable { let w2: Int; let h2: Int; let Wc: Int; let Hc: Int; let t: Float }
struct HB { var w2: UInt32; var h2: UInt32; var Wc: UInt32; var Hc: UInt32; var pw: UInt32; var ph: UInt32; var t: Float; var to: UInt32 }
struct HT { var ca: UInt32; var cb: UInt32; var bMoves: UInt32; var tc: UInt32 }

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("usage: halfcheck DIR SOURCE.metal") }
let dir = URL(fileURLWithPath: args[1])
let meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: dir.appendingPathComponent("meta.json")))
guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else { fatalError("no Metal device") }
let lib = try dev.makeLibrary(source: String(contentsOfFile: args[2], encoding: .utf8), options: nil)
let w2 = meta.w2, h2 = meta.h2, Wc = meta.Wc, Hc = meta.Hc

func texture(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
    d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .shared
    return dev.makeTexture(descriptor: d)!
}
func load(_ name: String, _ fmt: MTLPixelFormat, _ w: Int, _ h: Int, _ bytesPerPixel: Int) throws -> MTLTexture {
    let data = try Data(contentsOf: dir.appendingPathComponent(name))
    guard data.count == w * h * bytesPerPixel else { fatalError("\(name): \(data.count) bytes, expected \(w * h * bytesPerPixel)") }
    let t = texture(fmt, w, h)
    data.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * bytesPerPixel) }
    return t
}
func save(_ t: MTLTexture, _ name: String) throws {
    var out = [Float](repeating: 0, count: t.width * t.height)
    out.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
    try out.withUnsafeBytes { try Data($0).write(to: dir.appendingPathComponent("metal-" + name + ".f32")) }
}

let fa = try load("fa.f16", .r16Float, w2, 5 * h2, 2), fm = try load("fm.f16", .r16Float, w2, 5 * h2, 2), fb = try load("fb.f16", .r16Float, w2, 5 * h2, 2)
let prev = try load("prev.f32", .rgba32Float, Wc, Hc, 16), f0 = try load("f0.f32", .rgba32Float, Wc, Hc, 16)
let f1 = try load("f1.f32", .rgba32Float, Wc, Hc, 16), next = try load("next.f32", .rgba32Float, Wc, Hc, 16)
let la = texture(.r32Float, w2, 3 * h2), lb = texture(.r32Float, w2, 3 * h2), tp = texture(.r32Float, w2, h2)
let bent = texture(.r32Float, w2, 5 * h2), diff = texture(.rgba16Float, w2, h2)   // as RIFEEngine keeps it
let rows = dev.makeBuffer(length: h2 * 4, options: .storageModeShared)!
let scales = dev.makeBuffer(length: 3 * 4, options: .storageModeShared)!
var hb = HB(w2: UInt32(w2), h2: UInt32(h2), Wc: UInt32(Wc), Hc: UInt32(Hc), pw: UInt32((Wc + 1) / 2), ph: UInt32((Hc + 1) / 2), t: meta.t, to: 0)

let cmd = queue.makeCommandBuffer()!
func pso(_ name: String) -> MTLComputePipelineState { try! dev.makeComputePipelineState(function: lib.makeFunction(name: name)!) }
func grid(_ e: MTLComputeCommandEncoder, _ w: Int, _ h: Int) {
    e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
}
func trustPasses(a: MTLTexture, b: MTLTexture, fa: MTLTexture, fb: MTLTexture, h: HT, out: MTLTexture, scaleAt: Int) {
    var h = h, tc = h.tc
    var e = cmd.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso("hbDiff"))
    e.setTextures([a, b, fa, fb, diff], range: 0..<5)
    e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0); e.setBytes(&h, length: MemoryLayout<HT>.stride, index: 1)
    grid(e, w2, h2); e.endEncoding()
    e = cmd.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso("hbBox"))
    e.setTextures([diff, out], range: 0..<2)
    e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0); e.setBytes(&h, length: MemoryLayout<HT>.stride, index: 1)
    grid(e, w2, h2); e.endEncoding()
    e = cmd.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso("hbRows"))
    e.setTexture(out, index: 0); e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0)
    e.setBuffer(rows, offset: 0, index: 1); e.setBytes(&tc, length: 4, index: 2)
    e.dispatchThreads(MTLSize(width: h2, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1)); e.endEncoding()
    e = cmd.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso("hbTotal"))
    e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0)
    e.setBuffer(rows, offset: 0, index: 1); e.setBuffer(scales, offset: scaleAt * 4, index: 2)
    e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)); e.endEncoding()
}
func unwind(_ field: MTLTexture, to: UInt32, into lead: MTLTexture) {
    hb.to = to
    let e = cmd.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso("hbUnwind"))
    e.setTexture(field, index: 0); e.setTexture(lead, index: 1)
    e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0)
    grid(e, w2, h2); e.endEncoding()
}
// The lead into f0 from the pair (prev, f0): its field read on f0's (second frame's) pixels, prev pulled along it.
unwind(fa, to: 2, into: la)
trustPasses(a: prev, b: f0, fa: la, fb: la, h: HT(ca: 0, cb: 0, bMoves: 0, tc: 2), out: la, scaleAt: 0)
// The lead out of f1 from the pair (f1, next): read on f1's (first frame's) pixels, next pulled along it.
unwind(fb, to: 0, into: lb)
trustPasses(a: next, b: f1, fa: lb, fb: lb, h: HT(ca: 0, cb: 0, bMoves: 0, tc: 2), out: lb, scaleAt: 1)
// The pair's own trust at the in-between, then the bend.
trustPasses(a: f0, b: f1, fa: fm, fb: fm, h: HT(ca: 0, cb: 2, bMoves: 1, tc: 0), out: tp, scaleAt: 2)
let e = cmd.makeComputeCommandEncoder()!
e.setComputePipelineState(pso("hbBend"))
e.setTextures([fm, la, lb, tp, bent], range: 0..<5)
e.setBytes(&hb, length: MemoryLayout<HB>.stride, index: 0)
e.setBuffer(scales, offset: 0, index: 1); e.setBuffer(scales, offset: 4, index: 2); e.setBuffer(scales, offset: 8, index: 3)
grid(e, w2, h2); e.endEncoding()
cmd.commit(); cmd.waitUntilCompleted()
if let err = cmd.error { fatalError("the passes failed: \(err)") }
try save(la, "la"); try save(lb, "lb"); try save(tp, "tp"); try save(bent, "bent")
try Data(bytes: scales.contents(), count: 12).write(to: dir.appendingPathComponent("metal-scales.f32"))
print("halfcheck: done")
