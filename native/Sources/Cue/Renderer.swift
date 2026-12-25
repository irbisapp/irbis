import AppKit
import CueCore
import IOSurface
import Metal

private let shader = """
#include <metal_stdlib>
using namespace metal;
struct Inst { short2 pos; short2 size; ushort2 uv; ushort kind; ushort col; uchar4 color; };
struct V { float4 at [[position]]; float2 uv; float4 color [[flat]]; ushort kind [[flat]]; };
vertex V vs(uint v [[vertex_id]], uint i [[instance_id]], const device Inst* q [[buffer(0)]], constant float2& view [[buffer(1)]]) {
  Inst n = q[i]; float2 c = float2(v & 1, v >> 1), p = float2(n.pos) + c * float2(n.size);
  return { float4(p.x / view.x * 2 - 1, 1 - p.y / view.y * 2, 0, 1), float2(n.uv) + c * float2(n.size), float4(n.color) / 255, n.kind };
}
fragment float4 fs(V in [[stage_in]], texture2d<float> mask [[texture(0)]], texture2d<float> color [[texture(1)]]) {
  if (in.kind == 0) return float4(in.color.rgb * in.color.a, in.color.a);
  uint2 p = uint2(in.uv);
  if (in.kind == 2) return color.read(p) * in.color.a;
  float a = mask.read(p).r * in.color.a; return float4(in.color.rgb * a, a);
}
"""
struct Inst { var x, y, w, h: Int16; var u: UInt16 = 0, v: UInt16 = 0, kind: UInt16 = 0, col: UInt16 = 0; var color: UInt32 }

/// Draws a session into a surface that Core Animation shows as is. Draws only when asked.
final class Renderer {
  private struct Row { var back: [Inst] = [], front: [Inst] = [] }
  private final class Target { let surface: IOSurfaceRef, texture: MTLTexture; var busy = false; init(_ s: IOSurfaceRef, _ t: MTLTexture) { surface = s; texture = t } }
  let device: MTLDevice, queue: MTLCommandQueue, pipe: MTLRenderPipelineState
  var glyphs: Glyphs
  private var rows: [Row] = [], targets: [Target] = [], front: Target?, buffers: [MTLBuffer?] = [nil, nil, nil], turn = 0, last = Frame(), generation = 0, trim: DispatchWorkItem?
  var focused = true, padding = 0, marked = ""
  private(set) var frames = 0
  var cursor: Cursor { last.cursor }
  var busyNow: Bool { targets.contains { $0.busy } }

  init?(scale: CGFloat, size: CGFloat) {
    guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(maxCommandBufferCount: 3) else { return nil }; device = d; queue = q
    guard let lib = try? d.makeLibrary(source: shader, options: nil) else { return nil }
    let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: "vs"); p.fragmentFunction = lib.makeFunction(name: "fs"); let c = p.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    guard let s = try? d.makeRenderPipelineState(descriptor: p) else { return nil }; pipe = s; glyphs = Glyphs(device: d, family: "Geist Mono", size: size, scale: scale)
  }
  private static func pack(_ c: RGB, _ a: UInt8 = 255) -> UInt32 { UInt32(c.r) | UInt32(c.g) << 8 | UInt32(c.b) << 16 | UInt32(a) << 24 }

  private func build(_ y: Int, _ cells: [Cell], _ sel: ClosedRange<Int>?, _ f: Frame) {
    var r = Row(); r.back.reserveCapacity(8); r.front.reserveCapacity(cells.count); let w = glyphs.cellW, h = glyphs.cellH, top = padding + y * h
    func rect(_ out: inout [Inst], _ x: Int, _ yy: Int, _ ww: Int, _ hh: Int, _ c: UInt32, col: Int = 0) { out.append(Inst(x: Int16(x), y: Int16(yy), w: Int16(ww), h: Int16(hh), col: UInt16(col), color: c)) }
    var runStart = 0, runColor: UInt32 = 0
    func flush(_ x: Int) { if runColor != 0 { rect(&r.back, padding + runStart * w, top, (x - runStart) * w, h, runColor) }; runStart = x }
    for (x, c) in cells.enumerated() {
      var fg = c.fg ?? f.foreground, bg = c.bg; if c.inverse { let b = bg ?? f.background; bg = fg; fg = b }
      if sel?.contains(x) == true { bg = RGB(0x3A4A66) }
      let b = bg.map { Self.pack($0) } ?? 0; if b != runColor { flush(x); runColor = b }
      if c.hidden { continue }; let ink = Self.pack(fg, c.faint ? 140 : 255), px = padding + x * w, span = c.wide ? 2 : 1
      if c.code > 32 || c.cluster != nil, let s = glyphs.slot(.init(code: c.code, cluster: c.cluster, style: (c.bold ? 1 : 0) | (c.italic ? 2 : 0), wide: c.wide)) { r.front.append(Inst(x: Int16(px - glyphs.pad), y: Int16(top), w: Int16(s.w), h: Int16(h), u: s.x, v: s.y, kind: s.color ? 2 : 1, col: UInt16(x), color: ink)) }
      if c.flags & 0x7C0 != 0 { let l = glyphs.line; if c.underline > 0 { rect(&r.front, px, top + glyphs.underlineY, w * span, l, ink, col: x); if c.underline == 2 { rect(&r.front, px, top + max(0, glyphs.underlineY - l * 2), w * span, l, ink, col: x) } }; if c.strike { rect(&r.front, px, top + h / 2, w * span, l, ink, col: x) }; if c.overline { rect(&r.front, px, top, w * span, l, ink, col: x) } }
    }
    flush(cells.count); rows[y] = r
  }

  /// Returns false when nothing changed and nothing was drawn.
  @discardableResult func draw(_ s: Session, into layer: CALayer, size: CGSize, force: Bool = false, wait: Bool = false, shown: (() -> Void)? = nil) -> Bool {
    let W = Int(size.width), H = Int(size.height); guard W > 0, H > 0 else { return false }
    guard let target = free(W, H) else { return false } // every surface is still on its way to the screen
    var staged: [(Int, [Cell], ClosedRange<Int>?)] = []; var f = s.frame(all: force) { y, c, sel in staged.append((y, c, sel)) }
    if !f.changed, !force, f.cursor == last.cursor { return false }
    if rows.count != f.rows { rows = Array(repeating: Row(), count: f.rows) }
    for (y, c, sel) in staged where y < rows.count { build(y, c, sel, f) }
    if glyphs.generation != generation { generation = glyphs.generation; f = s.frame(all: true) { y, c, sel in if y < rows.count { build(y, c, sel, f) } }; generation = glyphs.generation }
    last = f
    var over: [Inst] = []; let cur = f.cursor, w = glyphs.cellW, h = glyphs.cellH
    if cur.shown, cur.y < rows.count {
      let x = padding + cur.x * w, y = padding + cur.y * h, cw = cur.wide ? w * 2 : w, col = Self.pack(f.cursorColor ?? f.foreground), t = max(1, Int(glyphs.scale)), style = focused ? cur.style : 3
      func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { over.append(Inst(x: Int16(x), y: Int16(y), w: Int16(w), h: Int16(h), color: col)) }
      switch style { case 0: r(x, y, t, h); case 2: r(x, y + h - t * 2, cw, t * 2); case 3: r(x, y, cw, t); r(x, y + h - t, cw, t); r(x, y, t, h); r(x + cw - t, y, t, h)
      default: r(x, y, cw, h); for var g in rows[cur.y].front where Int(g.col) == cur.x { if g.kind != 2 { g.color = Self.pack(f.background) }; over.append(g) } }
      if !marked.isEmpty { var mx = x; for ch in marked { let k = Glyphs.Key(code: ch.unicodeScalars.first!.value, cluster: ch.unicodeScalars.count > 1 ? String(ch) : nil, style: 0, wide: (ch.unicodeScalars.first!.value) > 0x2E7F), mw = k.wide ? w * 2 : w; over.append(Inst(x: Int16(mx), y: Int16(y), w: Int16(mw), h: Int16(h), color: 0xFF333333)); if let g = glyphs.slot(k) { over.append(Inst(x: Int16(mx - glyphs.pad), y: Int16(y), w: Int16(g.w), h: Int16(h), u: g.x, v: g.y, kind: g.color ? 2 : 1, color: 0xFFFFFFFF)) }; over.append(Inst(x: Int16(mx), y: Int16(y + glyphs.underlineY), w: Int16(mw), h: Int16(glyphs.line), color: 0xFFFFFFFF)); mx += mw } }
    }
    let n = rows.reduce(over.count) { $0 + $1.back.count + $1.front.count }, stride = MemoryLayout<Inst>.stride; turn = (turn + 1) % 3
    if (buffers[turn]?.length ?? 0) < n * stride { buffers[turn] = device.makeBuffer(length: max(16_384, n * stride * 5 / 4), options: .storageModeShared) }
    guard let cb = queue.makeCommandBuffer(), let buf = buffers[turn] else { return false }
    var at = buf.contents(); func put(_ a: [Inst]) { a.withUnsafeBytes { if $0.count > 0 { at.copyMemory(from: $0.baseAddress!, byteCount: $0.count); at += $0.count } } }
    for r in rows { put(r.back) }; for r in rows { put(r.front) }; put(over)
    let pass = MTLRenderPassDescriptor(), a = pass.colorAttachments[0]!, b = f.background; a.texture = target.texture; a.loadAction = .clear; a.storeAction = .store; a.clearColor = MTLClearColor(red: Double(b.r) / 255, green: Double(b.g) / 255, blue: Double(b.b) / 255, alpha: 1)
    let e = cb.makeRenderCommandEncoder(descriptor: pass)!; e.setRenderPipelineState(pipe); e.setVertexBuffer(buf, offset: 0, index: 0); var view = SIMD2<Float>(Float(W), Float(H)); e.setVertexBytes(&view, length: 8, index: 1); e.setFragmentTexture(glyphs.mask, index: 0); e.setFragmentTexture(glyphs.color ?? glyphs.mask, index: 1)
    if n > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n) }; e.endEncoding()
    target.busy = true; frames += 1
    let show = { [weak self] in CATransaction.begin(); CATransaction.setDisableActions(true); layer.contents = target.surface; CATransaction.commit(); target.busy = false; self?.front = target; self?.settle(); shown?() }
    if wait { cb.commit(); cb.waitUntilCompleted(); show() } else { cb.addCompletedHandler { _ in DispatchQueue.main.async(execute: show) }; cb.commit() }
    return true
  }
  /// Up to three surfaces while busy. After a second of quiet only the visible one is kept.
  private func free(_ w: Int, _ h: Int) -> Target? {
    targets.removeAll { !$0.busy && $0 !== front && ($0.texture.width != w || $0.texture.height != h) }
    if let t = targets.first(where: { !$0.busy && $0 !== front && !IOSurfaceIsInUse($0.surface) && $0.texture.width == w && $0.texture.height == h }) { return t }
    guard targets.count < 4 else { return nil }
    let row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, w * 4)
    guard let s = IOSurfaceCreate([kIOSurfaceWidth: w, kIOSurfaceHeight: h, kIOSurfaceBytesPerElement: 4, kIOSurfaceBytesPerRow: row, kIOSurfacePixelFormat: 0x42475241] as CFDictionary) else { return nil }
    if let p = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(s, "IOSurfaceColorSpace" as CFString, p) }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = .renderTarget; d.storageMode = .shared
    guard let x = device.makeTexture(descriptor: d, iosurface: s, plane: 0) else { return nil }; let t = Target(s, x); targets.append(t); return t
  }
  private func settle() { trim?.cancel(); let i = DispatchWorkItem { [weak self] in guard let self else { return }; self.targets.removeAll { $0 !== self.front && !$0.busy } }; trim = i; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: i) }
  func snapshot() -> CGImage? {
    guard let s = front?.surface else { return nil }; IOSurfaceLock(s, .readOnly, nil); defer { IOSurfaceUnlock(s, .readOnly, nil) }; let w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), r = IOSurfaceGetBytesPerRow(s)
    return CGContext(data: IOSurfaceGetBaseAddress(s), width: w, height: h, bitsPerComponent: 8, bytesPerRow: r, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
  }
}
