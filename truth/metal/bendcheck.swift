// bendcheck DIR SOURCE.metal: the measured bend on the GPU, for check_bend.py.
//
// DIR holds meta.json ({"W", "H", "w", "rounds", "scale"}) and raw float32 planar fields: a.f32, img0.f32, img1.f32,
// b.f32 (3 planes each: the frame before the pair, the pair, the frame after), ga.f32 and gb.f32 (4 planes: the
// half-way fields of the pairs a-0 and 1-b), flow.f32 (4) and logit.f32 (1): the pair's own fields at w. The
// kernels are compiled from SOURCE at run time. Written back into DIR: metal-ma.f32 (the lead to a and its trust,
// 3 planes), metal-mb.f32, metal-tp.f32 (the pair's trust), metal-by.f32 (the bend, 2), metal-flow.f32 (the moved
// motions, 4), metal-out.f32 (the in-between, 3). No timing is taken.

import Foundation
import Metal

struct Meta: Decodable { let W: Int; let H: Int; let w: Float; let rounds: Int; let scale: Float }
struct Size { var W: UInt32; var H: UInt32 }

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("usage: bendcheck DIR SOURCE.metal") }
let dir = URL(fileURLWithPath: args[1])
let meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: dir.appendingPathComponent("meta.json")))
guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else { fatalError("no Metal device") }
let lib = try dev.makeLibrary(source: String(contentsOfFile: args[2], encoding: .utf8), options: nil)
let n = meta.W * meta.H
var size = Size(W: UInt32(meta.W), H: UInt32(meta.H))

func load(_ name: String, _ planes: Int) throws -> MTLBuffer {
    let data = try Data(contentsOf: dir.appendingPathComponent(name + ".f32"))
    guard data.count == planes * n * 4 else { fatalError("\(name): \(data.count) bytes, expected \(planes * n * 4)") }
    return data.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: data.count, options: .storageModeShared)! }
}
func make(_ planes: Int) -> MTLBuffer { dev.makeBuffer(length: max(planes, 1) * n * 4, options: .storageModeShared)! }
func save(_ buf: MTLBuffer, _ planes: Int, _ name: String) throws {
    try Data(bytes: buf.contents(), count: planes * n * 4).write(to: dir.appendingPathComponent("metal-" + name + ".f32"))
}

enum Arg { case buf(MTLBuffer), u(UInt32), f(Float), size }
let cmd = queue.makeCommandBuffer()!
func run(_ name: String, _ argv: [Arg], rows: Bool = false) {
    let pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: name)!)
    let enc = cmd.makeComputeCommandEncoder()!
    enc.setComputePipelineState(pipe)
    for (k, a) in argv.enumerated() {
        switch a {
        case .buf(let b): enc.setBuffer(b, offset: 0, index: k)
        case .u(var v): enc.setBytes(&v, length: 4, index: k)
        case .f(var v): enc.setBytes(&v, length: 4, index: k)
        case .size: enc.setBytes(&size, length: MemoryLayout<Size>.stride, index: k)
        }
    }
    if rows {
        enc.dispatchThreads(MTLSize(width: meta.H, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
    } else {
        enc.dispatchThreads(MTLSize(width: meta.W, height: meta.H, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }
    enc.endEncoding()
}

let a = try load("a", 3), img0 = try load("img0", 3), img1 = try load("img1", 3), b = try load("b", 3)
let ga = try load("ga", 4), gb = try load("gb", 4), flow = try load("flow", 4), logit = try load("logit", 1)
let ma = make(3), mb = make(3), xa = make(3), xb = make(3), w0 = make(3), w1 = make(3), tp = make(1)
let rows = dev.makeBuffer(length: meta.H * 4, options: .storageModeShared)!
let by = make(2), out = make(3), moved = make(4)
let rounds = UInt32(meta.rounds)

// The leads: frame 0 -> a on frame 0's pixels (the second frame of the pair a-0), frame 1 -> b on frame 1's (the
// first of 1-b). Each written into the first two planes of its 3-plane buffer; the trust goes in the third.
run("unwind", [.buf(ga), .buf(ma), .size, .u(2), .u(rounds)])
run("unwind", [.buf(gb), .buf(mb), .size, .u(0), .u(rounds)])
run("warp", [.buf(a), .buf(ma), .buf(xa), .size, .u(3), .u(0)])
run("warp", [.buf(b), .buf(mb), .buf(xb), .size, .u(3), .u(0)])
// the trust of each lead, then of the pair's own motions, each scaled by its whole-frame mean
func trust(_ x: MTLBuffer, _ y: MTLBuffer, into t: MTLBuffer, plane: Int) {
    let view = dev.makeBuffer(length: n * 4, options: .storageModeShared)!
    run("box_trust", [.buf(x), .buf(y), .buf(view), .size, .f(meta.scale)])
    run("row_sums", [.buf(view), .buf(rows), .size], rows: true)
    run("scale_by_mean", [.buf(view), .buf(rows), .size])
    let blit = cmd.makeBlitCommandEncoder()!
    blit.copy(from: view, sourceOffset: 0, to: t, destinationOffset: plane * n * 4, size: n * 4)
    blit.endEncoding()
}
trust(xa, img0, into: ma, plane: 2)
trust(xb, img1, into: mb, plane: 2)
run("warp", [.buf(img0), .buf(flow), .buf(w0), .size, .u(3), .u(0)])
run("warp", [.buf(img1), .buf(flow), .buf(w1), .size, .u(3), .u(2)])
trust(w0, w1, into: tp, plane: 0)
run("seed_bend", [.buf(flow), .buf(ma), .buf(mb), .buf(tp), .buf(by), .size, .f(meta.w)])
run("final_pass", [.buf(flow), .buf(logit), .buf(by), .buf(img0), .buf(img1), .buf(out), .buf(moved), .size])
cmd.commit()
cmd.waitUntilCompleted()
if let e = cmd.error { fatalError("GPU: \(e)") }

try save(ma, 3, "ma"); try save(mb, 3, "mb"); try save(tp, 1, "tp"); try save(by, 2, "by")
try save(moved, 4, "flow"); try save(out, 3, "out")
print("done: \(meta.W)x\(meta.H)")
