import AppKit
import CIrbis
import IrbisCore
import IOSurface

/// One rectangle, glyph or picture, in pixels from the left edge and from the top of its row.
struct Inst { var x, y, w, h: Int32; var col: Int32 = 0; var glyph: UnsafeMutablePointer<UInt8>?; var picture = false; var color: UInt32 }

/// Draws a session on the CPU into a surface that Core Animation shows as is. Only rows that changed are drawn.
/// No Metal: the GPU keeps about 70 MB for any app that uses it, and a terminal has little to gain from it.
final class Renderer {
  private struct Row { var back: [Inst] = [], front: [Inst] = [], version = 0 }
  private final class Target { let surface: IOSurfaceRef, w: Int, h: Int; var versions: [Int] = [], ground: UInt32 = 0; init(_ s: IOSurfaceRef, _ w: Int, _ h: Int) { surface = s; self.w = w; self.h = h } }
  var glyphs: Glyphs
  private var rows: [Row] = [], targets: [Target] = [], front: Target?, last = Frame(), generation = 0, version = 0, cursorRow = -1, trim: DispatchWorkItem?
  var focused = true, padding = 0, marked = ""
  private(set) var frames = 0
  var cursor: Cursor { last.cursor }
  init(scale: CGFloat) { glyphs = .shared(scale); generation = glyphs.generation }
  /// Cells to underline because the pointer is over a link.
  var links: [Int: ClosedRange<Int>] = [:]
  /// The blinking cursor is in its dark half.
  var off = false
  /// Gives back the pictures of a terminal nobody can see.
  func drop() { trim?.cancel(); targets = []; front = nil; rows = [] }
  private static func pack(_ c: RGB, _ a: UInt8 = 255) -> UInt32 { UInt32(c.b) | UInt32(c.g) << 8 | UInt32(c.r) << 16 | UInt32(a) << 24 }

  private var shades = Shades()
  private func build(_ y: Int, _ cells: [Cell], _ sel: ClosedRange<Int>?, _ f: Frame) {
    let bright = T.light; version += 1; var r = Row(version: version); r.front.reserveCapacity(cells.count); let w = glyphs.cellW, h = glyphs.cellH
    func rect(_ out: inout [Inst], _ x: Int, _ yy: Int, _ ww: Int, _ hh: Int, _ c: UInt32, col: Int = 0) { out.append(Inst(x: Int32(x), y: Int32(yy), w: Int32(ww), h: Int32(hh), col: Int32(col), color: c)) }
    var runStart = 0, runColor: UInt32 = 0
    func flush(_ x: Int) { if runColor != 0 { rect(&r.back, padding + runStart * w, 0, (x - runStart) * w, h, runColor) }; runStart = x }
    for (x, c) in cells.enumerated() {
      var fg = c.fg ?? f.foreground, bg = c.bg; if c.inverse { let b = bg ?? f.background; bg = fg; fg = b }
      if sel?.contains(x) == true { bg = RGB(bright ? 0xB9D2FA : 0x3A4A66) }; if bright, !c.solid { fg = shades.ink(fg, on: bg ?? f.background) }
      let b = bg.map { Self.pack($0) } ?? 0; if b != runColor { flush(x); runColor = b }
      if c.hidden { continue }; let ink = Self.pack(fg, c.faint ? bright ? 175 : 140 : 255), px = padding + x * w, span = c.wide ? 2 : 1
      if c.code > 32 || c.cluster != nil, let s = glyphs.slot(.init(code: c.code, cluster: c.cluster, style: (c.bold ? 1 : 0) | (c.italic ? 2 : 0), wide: c.wide || Glyphs.icon(c.code) && x + 1 < cells.count && cells[x + 1].code <= 32 && cells[x + 1].cluster == nil)) { r.front.append(Inst(x: Int32(px - glyphs.pad), y: 0, w: Int32(s.w), h: Int32(h), col: Int32(x), glyph: s.pixels, picture: s.color, color: ink)) }
      if c.flags & 0x7C0 != 0 { let l = glyphs.line; if c.underline > 0 { rect(&r.front, px, glyphs.underlineY, w * span, l, ink, col: x); if c.underline == 2 { rect(&r.front, px, max(0, glyphs.underlineY - l * 2), w * span, l, ink, col: x) } }; if c.strike { rect(&r.front, px, h / 2, w * span, l, ink, col: x) }; if c.overline { rect(&r.front, px, 0, w * span, l, ink, col: x) } }
    }
    flush(cells.count); rows[y] = r
  }

  enum Outcome { case drawn, unchanged, retry }
  /// `retry` means macOS still holds every surface. The change is kept for the next try.
  func draw(_ s: Session, into layer: CALayer, size: CGSize, force: Bool = false, shown: (() -> Void)? = nil) -> Outcome {
    let W = Int(size.width), H = Int(size.height); guard W > 0, H > 0 else { return .unchanged }
    guard let target = free(W, H) else { return .retry }
    var staged: [(Int, [Cell], ClosedRange<Int>?)] = []; var f = s.frame(all: force) { y, c, sel in staged.append((y, c, sel)) }
    if off, f.cursor.blinking { f.cursor.shown = false }
    if !f.changed, !force, f.cursor == last.cursor { return .unchanged }
    if rows.count != f.rows { rows = Array(repeating: Row(), count: f.rows); staged = staged.count == f.rows ? staged : [] }
    for (y, c, sel) in staged where y < rows.count { build(y, c, sel, f) }
    // The glyph store was emptied on the way, so rows built before that point at glyphs that are gone.
    if glyphs.generation != generation { f = s.frame(all: true) { y, c, sel in if y < rows.count { build(y, c, sel, f) } }; if off, f.cursor.blinking { f.cursor.shown = false }; generation = glyphs.generation }
    // The rows the cursor left and entered are drawn again.
    if f.cursor != last.cursor || force { version += 1; if rows.indices.contains(cursorRow) { rows[cursorRow].version = version }; if rows.indices.contains(f.cursor.y) { rows[f.cursor.y].version = version } }
    last = f; cursorRow = f.cursor.shown ? f.cursor.y : -1
    // Nothing where the terminal has no color of its own, so the window shows through.
    let ground: UInt32 = 0, over = overlay(f), h = glyphs.cellH
    IOSurfaceLock(target.surface, [], nil); let stride = IOSurfaceGetBytesPerRow(target.surface), base = IOSurfaceGetBaseAddress(target.surface).assumingMemoryBound(to: UInt8.self)
    if target.versions.count != rows.count || target.ground != ground || force { irbis_fill(base, stride, Int32(W), Int32(H), ground); target.versions = Array(repeating: -1, count: rows.count); target.ground = ground }
    for y in rows.indices where target.versions[y] != rows[y].version {
      let top = padding + y * h; guard top + h <= H else { break }; let line = base + top * stride
      irbis_fill(line, stride, Int32(W), Int32(h), ground); func put(_ a: [Inst]) { for i in a { paint(i, line, stride, W) } }
      put(rows[y].back); put(rows[y].front); if let l = links[y] { irbis_fill(line + glyphs.underlineY * stride + (padding + l.lowerBound * glyphs.cellW) * 4, stride, Int32(max(0, min(l.count * glyphs.cellW, W - padding - l.lowerBound * glyphs.cellW))), Int32(glyphs.line), T.light ? 0xFF141414 : 0xFFF5F5F5) }; if y == cursorRow { put(over) }; target.versions[y] = rows[y].version
    }
    IOSurfaceUnlock(target.surface, [], nil); frames += 1
    CATransaction.begin(); CATransaction.setDisableActions(true); layer.contents = target.surface; CATransaction.commit(); front = target; settle(); shown?()
    return .drawn
  }
  /// Everything is cut off at the window edge, so a wide glyph in the last column stays inside.
  private func paint(_ i: Inst, _ line: UnsafeMutablePointer<UInt8>, _ stride: Int, _ W: Int) {
    let cut = max(0, -Int(i.x)), x = Int(i.x) + cut, w = min(Int(i.w) - cut, W - x); guard w > 0 else { return }; let at = line + Int(i.y) * stride + x * 4
    if let g = i.glyph { if i.picture { irbis_picture(at, stride, g + cut * 4, Int(i.w) * 4, Int32(w), i.h) } else { irbis_mask(at, stride, g + cut, Int(i.w), Int32(w), i.h, i.color) } } else { irbis_fill(at, stride, Int32(w), i.h, i.color) }
  }
  private func overlay(_ f: Frame) -> [Inst] {
    var over: [Inst] = []; let cur = f.cursor, w = glyphs.cellW, h = glyphs.cellH; guard cur.shown, rows.indices.contains(cur.y) else { return [] }
    let x = padding + cur.x * w, cw = cur.wide ? w * 2 : w, col = Self.pack(f.cursorColor ?? f.foreground), t = max(1, Int(glyphs.scale)), style = focused ? cur.style : 3
    func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: UInt32) { over.append(Inst(x: Int32(x), y: Int32(y), w: Int32(w), h: Int32(h), color: c)) }
    switch style { case 0: r(x, 0, t, h, col); case 2: r(x, h - t * 2, cw, t * 2, col); case 3: r(x, 0, cw, t, col); r(x, h - t, cw, t, col); r(x, 0, t, h, col); r(x + cw - t, 0, t, h, col)
    default: r(x, 0, cw, h, col); for var g in rows[cur.y].front where Int(g.col) == cur.x { if !g.picture { g.color = Self.pack(f.background) }; over.append(g) } }
    var mx = x
    for ch in marked { let k = Glyphs.Key(code: ch.unicodeScalars.first!.value, cluster: ch.unicodeScalars.count > 1 ? String(ch) : nil, style: 0, wide: ch.unicodeScalars.first!.value > 0x2E7F), mw = k.wide ? w * 2 : w; r(mx, 0, mw, h, T.light ? 0xFFDADADA : 0xFF333333); if let g = glyphs.slot(k, keep: true) { over.append(Inst(x: Int32(mx - glyphs.pad), y: 0, w: Int32(g.w), h: Int32(h), glyph: g.pixels, picture: g.color, color: T.light ? 0xFF000000 : 0xFFFFFFFF)) }; r(mx, glyphs.underlineY, mw, glyphs.line, T.light ? 0xFF000000 : 0xFFFFFFFF); mx += mw }
    return over
  }
  /// Up to three surfaces while busy. After a second of quiet only the visible one is kept.
  private func free(_ w: Int, _ h: Int) -> Target? {
    targets.removeAll { $0 !== front && ($0.w != w || $0.h != h) }
    if let t = targets.first(where: { $0 !== front && !IOSurfaceIsInUse($0.surface) && $0.w == w && $0.h == h }) { return t }
    guard targets.count < 3 else { return nil }
    guard let s = IOSurfaceCreate([kIOSurfaceWidth: w, kIOSurfaceHeight: h, kIOSurfaceBytesPerElement: 4, kIOSurfaceBytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, w * 4), kIOSurfacePixelFormat: 0x42475241] as CFDictionary) else { return nil }
    if let p = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(s, "IOSurfaceColorSpace" as CFString, p) }
    let t = Target(s, w, h); targets.append(t); return t
  }
  private func settle() { trim?.cancel(); let i = DispatchWorkItem { [weak self] in guard let self else { return }; self.targets.removeAll { $0 !== self.front } }; trim = i; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: i) }
  func snapshot() -> CGImage? {
    guard let s = front?.surface else { return nil }; IOSurfaceLock(s, .readOnly, nil); defer { IOSurfaceUnlock(s, .readOnly, nil) }; let w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), r = IOSurfaceGetBytesPerRow(s)
    return CGContext(data: IOSurfaceGetBaseAddress(s), width: w, height: h, bitsPerComponent: 8, bytesPerRow: r, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
  }
}
