import AppKit
import IrbisCore

/// The one place for color, type, spacing and motion.
enum T {
  static func rgb(_ v: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a) }
  /// The light look. Colors and pictures ask for it each time they are drawn, so nothing is made anew when it changes.
  nonisolated(unsafe) static var light = false
  static func pair(_ dark: NSColor, _ bright: NSColor) -> NSColor { NSColor(name: nil) { _ in light ? bright : dark } }
  static func pair(_ dark: UInt32, _ bright: UInt32) -> NSColor { pair(rgb(dark), rgb(bright)) }
  static let text = pair(0xF5F5F5, 0x141414), dim = pair(0xBCBCBC, 0x3E3E3E), quiet = pair(0x9C9C9C, 0x4E4E4E), solid = pair(0x0A0A0A, 0xD8D8DA), blue = pair(0x4C9AFF, 0x0A4FBA), green = pair(0x3DD68C, 0x0A6338), red = pair(0xFF5A4A, 0xB3261A), yellow = pair(0xF5C542, 0x6F4E00), orange = pair(0xFF8A3D, 0x963E00), gray = pair(0xA2A2A2, 0x4E4E4E)
  /// The light look is a soft silver gray, never plain white. White on the dark look, black on the light one. `paper` is the other way round.
  static func white(_ a: CGFloat) -> NSColor { pair(rgb(0xFFFFFF, a), rgb(0, a)) }
  static let paper = pair(0, 0xE6E6E8)
  static let border = white(0.09), line = white(0.17), hover = white(0.07), card = white(0.045), panel = white(0.045), page = pair(rgb(0, 0.42), rgb(0xFFFFFF, 0.36)), float = pair(0x121212, 0xE9E9EB), sunk = pair(rgb(0, 0.4), rgb(0, 0.06)), veil = pair(rgb(0, 0.4), rgb(0, 0.2))
  static func ui(_ s: CGFloat = 13, medium: Bool = false) -> NSFont { NSFont(name: medium ? "Geist-Medium" : "Geist-Regular", size: s) ?? .systemFont(ofSize: s, weight: medium ? .medium : .regular) }
  static func mono(_ s: CGFloat = 12) -> NSFont { NSFont(name: "GeistMono-Regular", size: s) ?? .monospacedSystemFont(ofSize: s, weight: .regular) }
  static let fast = 0.14, launch = 0.23, ease = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
  static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  #if IRBIS_DRIVER
  static var opaque: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || ProcessInfo.processInfo.environment["IRBIS_OPAQUE"] != nil }
  #else
  static var opaque: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
  #endif

  /// Text with a fixed line height, so rows line up the way they were designed.
  static func str(_ s: String, _ f: NSFont, _ c: NSColor, line: CGFloat = 20, wrap: Bool = false, center: Bool = false, chars: Bool = false) -> NSAttributedString {
    let p = NSMutableParagraphStyle(); p.minimumLineHeight = line; p.maximumLineHeight = line; p.lineBreakMode = wrap ? (chars ? .byCharWrapping : .byWordWrapping) : .byTruncatingTail; if center { p.alignment = .center }
    return NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p, .kern: f.pointSize * -0.003, .baselineOffset: max(0, (line - (f.ascender - f.descender)) / 2)])
  }
  static func size(_ s: NSAttributedString, _ w: CGFloat) -> NSSize { let r = s.boundingRect(with: NSSize(width: w, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading]); return NSSize(width: min(w, r.width.rounded(.up)), height: r.height.rounded(.up)) }
  static func draw(_ s: NSAttributedString, _ r: NSRect) { s.draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]) }

  // ---- pictures ----
  private static var made: [String: NSImage] = [:]
  /// Drawn once at the size it is shown, then kept as plain pixels.
  private static func bake(_ key: String, _ w: CGFloat, _ make: () -> NSImage?) -> NSImage? {
    let k = "\(key) \(w)"; if let i = made[k] { return i }; guard let from = make(), let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int(w * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = NSSize(width: w, height: w); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current?.imageInterpolation = .high
    let s = from.size, f = w / max(s.width, s.height); from.draw(in: NSRect(x: (w - s.width * f) / 2, y: (w - s.height * f) / 2, width: s.width * f, height: s.height * f)); NSGraphicsContext.restoreGraphicsState(); let i = NSImage(size: rep.size); i.addRepresentation(rep); made[k] = i; return i
  }
  /// Looks its colors up each time it is drawn, as a color does.
  private static func live(_ w: CGFloat, _ get: @escaping () -> NSImage?) -> NSImage? {
    guard get() != nil else { return nil }; let i = NSImage(size: NSSize(width: w, height: w), flipped: false) { r in get()?.draw(in: r); return true }; i.cacheMode = .never; return i
  }
  /// The same shape in one color.
  private static func tint(_ i: NSImage, _ c: NSColor) -> NSImage { NSImage(size: i.size, flipped: false) { r in i.draw(in: r); c.setFill(); r.fill(using: .sourceAtop); return true } }
  static func icon(_ n: String, _ c: NSColor = text, _ w: CGFloat = 16) -> NSImage? {
    // Files show the logo of their language, tool or company.
    if n.hasPrefix("mark-") { return Bundle.main.resourceURL.flatMap { mark($0.path + "/logos/files/\(n.dropFirst(5)).svg", w, c) } ?? icon("file", c, w) }
    if n.hasPrefix("logo-"), let m = Maker(rawValue: String(n.dropFirst(5))) { return logo(m, w, c) }
    return live(w) { shape(n, c, w) }
  }
  private static func hex(_ c: NSColor) -> String { let p = c.usingColorSpace(.sRGB)!; return String(format: "#%02X%02X%02X", Int(p.redComponent * 255), Int(p.greenComponent * 255), Int(p.blueComponent * 255)) }
  private static func shape(_ n: String, _ c: NSColor, _ w: CGFloat) -> NSImage? {
    let hex = hex(c); return bake("\(n) \(hex)", w) { NSImage(data: Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="\#(hex)" stroke-width="\#(1.5 * Icons.box / w)" stroke-linecap="round" stroke-linejoin="round">\#(Icons.shapes[n]!)</svg>"#.utf8)) }
  }
  /// A small status dot, as wide as the text around it is high.
  static func dot(_ c: NSColor) -> NSImage { let i = NSImage(size: NSSize(width: 8, height: 16), flipped: false) { r in c.setFill(); NSBezierPath(ovalIn: NSRect(x: 1, y: r.midY - 3, width: 6, height: 6)).fill(); return true }; i.cacheMode = .never; return i }
  /// The leopard and "Irbis", w points wide, in the middle of a square w points high. The drawing is one file: Resources/brand/wordmark.svg.
  static func wordmark(_ w: CGFloat) -> NSImage? { live(w) { bake("wordmark \(light)", w) { Bundle.main.resourceURL.flatMap { NSImage(contentsOf: $0.appendingPathComponent("brand/wordmark.svg")) }.map { light ? tint($0, text) : $0 } } } }
  /// Where the logos of agents you added are.
  static var logos = ""
  /// An added agent shows its own logo. The others show who made the model.
  static func logo(_ m: Model, _ w: CGFloat = 16) -> NSImage? { m.tool.hasPrefix(Added.mark) ? agent(String(m.tool.dropFirst(Added.mark.count)), w) ?? logo(m.maker, w) : logo(m.maker, w) }
  /// The official logo of an agent: the one that comes with Irbis, or a newer agent's from the list.
  static func agent(_ id: String, _ w: CGFloat = 16, _ c: NSColor = text) -> NSImage? { (Bundle.main.resourceURL.flatMap { mark($0.path + "/logos/agents/\(id).svg", w, c) }) ?? mark("\(logos)/\(id).svg", w, c) ?? mark("\(logos)/list/\(id).svg", w, c) }
  static func logo(_ m: Maker, _ w: CGFloat = 16, _ c: NSColor = text) -> NSImage? { m == .other ? icon("bot", dim, w) : Bundle.main.resourceURL.flatMap { mark("\($0.path)/logos/\(m.rawValue)." + (m == .deepseek ? "png" : "svg"), w, c, zoom: m == .openai ? 1.75 : 1) } }
  /// The real shape of a logo in one ink, so that color only ever means a state.
  static func mark(_ f: String, _ w: CGFloat = 16, _ c: NSColor = text, zoom: CGFloat = 1) -> NSImage? { live(w) { bake("mark \(f) \(hex(c))", w) { ink(f, zoom).map { tint($0, c) } } } }
  private static var inks: [String: NSImage?] = [:]
  /// `zoom` cuts off the wide empty edges of a file.
  private static func ink(_ f: String, _ zoom: CGFloat) -> NSImage? {
    if let i = inks[f] { return i }; let i: NSImage? = FileManager.default.contents(atPath: f).flatMap { d in
      guard d.count < 200_000, let i = f.hasSuffix(".png") ? NSImage(data: d) : NSImage(data: Data(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "currentColor", with: "#1A1A1A").utf8)), i.size.width > 0, i.size.height > 0 else { return nil }
      let n = Ink.side, r = Ink.sheet(), s = i.size, k = CGFloat(n) / max(s.width, s.height) * zoom, m = CGFloat(n) / 2; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current?.imageInterpolation = .high
      i.draw(in: NSRect(x: m - s.width * k / 2, y: m - s.height * k / 2, width: s.width * k, height: s.height * k)); NSGraphicsContext.restoreGraphicsState(); Ink.flatten(r); let o = NSImage(size: r.size); o.addRepresentation(r); return o
    }; inks[f] = i; return i
  }
}
/// Turns a colored logo into one ink. The main color is the full ink and other colors are a lighter tone of it. White, black or gray inside a color is a hole, and on its own it is a shape like any other.
enum Ink {
  static let side = 72
  static func sheet() -> NSBitmapImageRep { NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32)! }
  static func flatten(_ rep: NSBitmapImageRep) {
    guard let b = rep.bitmapData else { return }; let n = side, all = n * n; typealias C = (r: Double, g: Double, b: Double); var a = [Double](repeating: 0, count: all), c = [C](repeating: (0, 0, 0), count: all), bins: [Int: (c: C, n: Double)] = [:]
    for i in 0..<all {
      a[i] = Double(b[i * 4 + 3]) / 255; guard a[i] > 0.02 else { a[i] = 0; continue }; let f = 1 / 255 / a[i], q = C(min(1, Double(b[i * 4]) * f), min(1, Double(b[i * 4 + 1]) * f), min(1, Double(b[i * 4 + 2]) * f)); c[i] = q; guard a[i] > 0.5 else { continue }
      let k = Int(q.r * 5.99) * 36 + Int(q.g * 5.99) * 6 + Int(q.b * 5.99); var x = bins[k] ?? ((0, 0, 0), 0); x.c.r += q.r * a[i]; x.c.g += q.g * a[i]; x.c.b += q.b * a[i]; x.n += a[i]; bins[k] = x
    }
    let vivid = { (q: C) in max(q.r, q.g, q.b) - min(q.r, q.g, q.b) }, sorts = bins.sorted { $0.key < $1.key }.map { (c: C($0.value.c.r / $0.value.n, $0.value.c.g / $0.value.n, $0.value.c.b / $0.value.n), n: $0.value.n) }, colors = sorts.filter { vivid($0.c) > 0.18 }, painted = colors.reduce(0) { $0 + $1.n } > sorts.reduce(0) { $0 + $1.n } * 0.2
    guard let main = (painted ? colors : sorts).max(by: { $0.n < $1.n })?.c else { return }; let far = { (q: C) in ((q.r - main.r) * (q.r - main.r) + (q.g - main.g) * (q.g - main.g) + (q.b - main.b) * (q.b - main.b)).squareRoot() }
    // Pieces without color that border mostly on nothing are shapes, not holes.
    var free = [Bool](repeating: false, count: all), seen = free
    if painted { for s in 0..<all where !seen[s] && a[s] > 0.5 && vivid(c[s]) < 0.12 {
      var piece = [s], k = 0, rim = 0, open = 0; seen[s] = true
      while k < piece.count { let i = piece[k], x = i % n, y = i / n; k += 1
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { let u = x + dx, v = y + dy; guard u >= 0, v >= 0, u < n, v < n else { rim += 1; open += 1; continue }; let j = v * n + u; if a[j] <= 0.5 { rim += 1; open += 1 } else if vivid(c[j]) >= 0.12 { rim += 1 } else if !seen[j] { seen[j] = true; piece.append(j) } } }
      if rim > 0, Double(open) / Double(rim) > 0.5 { for i in piece { free[i] = true } } } }
    for i in 0..<all { var o = 0.0; if a[i] > 0 { let d = far(c[i]), tone = 1 - 0.55 * min(1, d / 0.9), gray = free[i] ? 0 : max(0, 1 - vivid(c[i]) / 0.25); o = a[i] * (tone * (1 - gray) + (1 - min(1, d / 0.75)) * gray) }; for k in 0..<3 { b[i * 4 + k] = 0 }; b[i * 4 + 3] = UInt8((o * 255).rounded()) }
  }
}
extension NSImage { func at(_ x: CGFloat, _ y: CGFloat) { draw(in: NSRect(x: x, y: y, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) } }
extension NSRect {
  /// What is left of it, in up to four pieces, when `o` lies on top.
  func without(_ o: NSRect) -> [NSRect] {
    let c = intersection(o); guard !c.isEmpty else { return [self] }
    return [NSRect(x: minX, y: minY, width: width, height: c.minY - minY), NSRect(x: minX, y: c.maxY, width: width, height: maxY - c.maxY), NSRect(x: minX, y: c.minY, width: c.minX - minX, height: c.height), NSRect(x: c.maxX, y: c.minY, width: maxX - c.maxX, height: c.height)].filter { $0.width > 0 && $0.height > 0 }
  }
}
extension NSRect { func with(height h: CGFloat) -> NSRect { NSRect(x: minX, y: minY, width: width, height: h) }; var path: NSBezierPath { NSBezierPath(rect: self) }; func round(_ r: CGFloat) -> NSBezierPath { let k = min(r, height / 2, width / 2); return NSBezierPath(roundedRect: self, xRadius: k, yRadius: k) } }

extension NSView {
  /// Something came to lie on top: what the mouse had lit up goes dark.
  func calm() { if covered { (self as? Button)?.dark(); (self as? Rows)?.dark() }; subviews.forEach { $0.calm() } }
  /// Settings, search or another window of Irbis's own lies over it. What is below does not react to the mouse then.
  var covered: Bool {
    var v = self; while let s = v.superview, !(s is Shell) { v = s }; guard let sh = v.superview as? Shell else { return false }
    for o in sh.subviews.reversed() { if o === v { return false }; if !o.isHidden, !(o is Point), o.frame == sh.bounds { return true } }; return false
  }
}

/// A flipped view with its own layer that draws only when told to.
class Pane: NSView {
  override var isFlipped: Bool { true }
  init() { super.init(frame: .zero); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay }
  required init?(coder: NSCoder) { fatalError() }
  var fill: NSColor? { didSet { layer?.backgroundColor = fill?.cgColor } }
  /// Light became dark, or the other way round. A layer keeps a plain color, so it is told again.
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); if let f = fill { fill = f }; needsDisplay = true }
  func appear(scale: Bool = false) {
    guard !T.still, let l = layer else { return }; let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = T.fast; a.timingFunction = T.ease; l.add(a, forKey: "appear")
    if scale { let m = CABasicAnimation(keyPath: "transform.translation.y"); m.fromValue = 6; m.duration = T.fast; m.timingFunction = T.ease; l.add(m, forKey: "rise") }
  }
}
/// A button. Pills for actions, chips for suggestions, plain ones for icons and rows of text.
class Button: Pane {
  enum Look { case main, plain, row, ghost }
  var title: String { didSet { if title != oldValue { needsDisplay = true; setAccessibilityLabel(title) } } }
  var look: Look, picture: NSImage?, color: NSColor?, go: () -> Void
  var on = false { didSet { needsDisplay = true } }
  var enabled = true { didSet { needsDisplay = true } }
  /// Off where the list has a mark of its own that follows the mouse.
  var glows = true
  fileprivate(set) var over = false, down = false; var hover: () -> Void = {}, unhover: () -> Void = {}
  init(_ t: String, _ l: Look = .plain, picture p: NSImage? = nil, label: String? = nil, go g: @escaping () -> Void) { title = t; look = l; picture = p; go = g; super.init(); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label ?? t); toolTip = label; focusRingType = .none }
  required init?(coder: NSCoder) { fatalError() }
  private var font: NSFont { T.ui(13) }
  var wanted: NSSize { let p = picture.map { $0.size.width + (title.isEmpty ? 0 : 6) } ?? 0; return NSSize(width: (title as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + p + (look == .ghost ? (title.isEmpty ? 10 : 16) : look == .main ? 26 : 20), height: look == .ghost ? 24 : 28) }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { guard !covered else { return }; over = glows; needsDisplay = true; hover() }; override func mouseExited(with e: NSEvent) { unhover(); over = false; down = false; needsDisplay = true }
  fileprivate func dark() { if over { unhover(); over = false; down = false; needsDisplay = true } }
  /// Off where a click that only brings Irbis to the front must not count, as for a yes.
  var first = true
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { first }
  override func mouseDown(with e: NSEvent) { down = enabled; needsDisplay = true }
  override func mouseUp(with e: NSEvent) { let was = down; down = false; needsDisplay = true; if was, bounds.contains(convert(e.locationInWindow, from: nil)) { go() } }
  override func accessibilityPerformPress() -> Bool { guard enabled else { return false }; go(); return true }
  override func isAccessibilityEnabled() -> Bool { enabled }
  /// Reached with Tab, never by a click, so the terminal keeps the keyboard.
  override var acceptsFirstResponder: Bool { enabled && ![.leftMouseDown, .leftMouseUp].contains(NSApp.currentEvent?.type) && !down }; override var canBecomeKeyView: Bool { enabled && !isHiddenOrHasHiddenAncestor }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }; override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
  override func keyDown(with e: NSEvent) { if e.keyCode == 36 || e.keyCode == 49 { go() } else { super.keyDown(with: e) } }
  override func draw(_ d: NSRect) {
    let a: CGFloat = enabled ? 1 : 0.4, lit = over && enabled; NSGraphicsContext.current?.cgContext.setAlpha(a); var ink = color ?? T.text
    let keys = window?.firstResponder === self && enabled; if look == .plain { T.white(0.2).setStroke(); let p = bounds.insetBy(dx: 0.5, dy: 0.5).round(6); p.lineWidth = 1; p.stroke() }
    switch look {
    case .main: (lit || down ? T.pair(0xD9D9D9, 0x3A3A3A) : T.text).setFill(); bounds.round(6).fill(); ink = T.paper; if keys { T.paper.setStroke(); let p = bounds.insetBy(dx: 3, dy: 3).round(4); p.lineWidth = 1.5; p.stroke() }
    case .plain, .row, .ghost: if keys || lit || on { (keys ? T.white(0.24) : down ? T.white(0.14) : look == .row && !on ? T.white(0.06) : T.white(0.09)).setFill(); bounds.round(6).fill() }; if look == .ghost, color == nil { ink = lit || keys ? T.text : T.dim } else if look == .row, lit { ink = T.text } }
    let s = T.str(title, font, ink, line: 18), tw = title.isEmpty ? 0 : min(s.size().width.rounded(.up), bounds.width - 12), pw = picture?.size.width ?? 0, gap: CGFloat = pw > 0 && tw > 0 ? 6 : 0; var x = max(6, (bounds.width - tw - pw - gap) / 2); if title.isEmpty { x = (bounds.width - pw) / 2 }; if look == .row { x = 10 }
    if let picture { picture.at(x, (bounds.height - picture.size.height) / 2); x += pw + gap }; if tw > 0 { T.draw(s, NSRect(x: x, y: (bounds.height - 18) / 2, width: bounds.width - x - 4, height: 18)) }
  }
}
/// One line you can type in. Keys it does not use itself go to `key` first.
final class Field: NSTextField, NSTextFieldDelegate {
  var hint = "" { didSet { if hint != oldValue { placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: font ?? T.ui(13), .foregroundColor: T.dim]) } } }
  var key: ((Selector, NSEvent.ModifierFlags) -> Bool)?, typed: (() -> Void)?, ended: (() -> Void)?
  init(_ hint: String, size: CGFloat = 13, label: String) {
    super.init(frame: .zero); isBordered = false; drawsBackground = false; focusRingType = .none; font = T.ui(size); textColor = T.text; usesSingleLineMode = true; cell?.isScrollable = true; cell?.wraps = false; delegate = self; setAccessibilityLabel(label); cell?.setAccessibilityLabel(label)
    placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: T.ui(size), .foregroundColor: T.dim])
  }
  required init?(coder: NSCoder) { fatalError() }
  func focus() { window?.makeFirstResponder(self); (currentEditor() as? NSTextView)?.insertionPointColor = T.text }
  func controlTextDidChange(_ n: Notification) { typed?() }; func controlTextDidEndEditing(_ n: Notification) { ended?() }
  func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { key?(s, NSApp.currentEvent?.modifierFlags ?? []) ?? false }
}

/// A long list that draws only the rows you can see, in one layer the size of the view.
class Rows: Pane {
  var count = 0 { didSet { clamp(); needsDisplay = true } }
  var rowH: CGFloat = 26, bottom: CGFloat = 0
  /// Where each row starts, and where the last one ends. nil when all rows are `rowH` high.
  private var tops: [CGFloat]?
  func set(heights h: [CGFloat]) { var t: [CGFloat] = [0]; t.reserveCapacity(h.count + 1); for x in h { t.append(t.last! + x) }; tops = t; count = h.count }
  private(set) var offset: CGFloat = 0, over = -1; private var bar: DispatchWorkItem?, barShown = false
  /// The row the keyboard is on.
  var cursor = -1 { didSet { if cursor != oldValue { needsDisplay = true } } }
  /// Lists that take the keyboard: J, K and arrows move, Enter opens, Escape leaves.
  var keys: Bool { false }; var leave: () -> Void = {}
  func can(_ i: Int) -> Bool { true }; func drawRow(_ i: Int, _ r: NSRect) {}; func label(_ i: Int) -> String { "" }; func open(_ i: Int) {}; func scrolled() {}; func moved() {}
  private var total: CGFloat { tops?.last ?? CGFloat(count) * rowH }
  private var most: CGFloat { max(0, total + bottom - bounds.height) }
  var atEnd: Bool { offset >= most - 40 }
  private func clamp() { offset = min(max(0, offset), most) }
  func scroll(to y: CGFloat) { offset = y; clamp(); needsDisplay = true; scrolled() }
  func toEnd() { scroll(to: .greatestFiniteMagnitude) }
  func reveal(_ i: Int) { guard i >= 0, i < count else { return }; let r = rect(i); if r.minY < 0 { scroll(to: offset + r.minY) } else if r.maxY > bounds.height { scroll(to: offset + r.maxY - bounds.height) } }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); clamp(); needsDisplay = true; scrolled() }
  /// The row at this height of the whole list.
  private func index(_ y: CGFloat) -> Int { guard let t = tops else { return Int((y / rowH).rounded(.down)) }; var a = 0, b = t.count; while a < b { let m = (a + b) / 2; if t[m] <= y { a = m + 1 } else { b = m } }; return a - 1 }
  var shown: Range<Int> { guard count > 0, bounds.height > 0 else { return 0..<0 }; let a = max(0, min(count - 1, index(offset))); return a..<max(a, min(count, index(offset + bounds.height - 0.5) + 1)) }
  func rect(_ i: Int) -> NSRect { if let t = tops { return NSRect(x: 0, y: t[i] - offset, width: bounds.width, height: t[i + 1] - t[i]) }; return NSRect(x: 0, y: CGFloat(i) * rowH - offset, width: bounds.width, height: rowH) }
  func row(_ e: NSEvent) -> Int { let y = convert(e.locationInWindow, from: nil).y + offset, i = y < 0 ? -1 : index(y); return i >= 0 && i < count ? i : -1 }
  func back(_ i: Int, _ r: NSRect) { if can(i), i == over || i == cursor && window?.firstResponder === self { (i == cursor ? T.white(0.1) : T.hover).setFill(); r.insetBy(dx: 6, dy: 0).round(6).fill() } }
  override func draw(_ d: NSRect) {
    for i in shown { let r = rect(i); if r.intersects(d) { back(i, r); drawRow(i, r) } }
    if barShown, most > 0 { let h = max(28, bounds.height * bounds.height / (most + bounds.height)); T.white(0.22).setFill(); NSRect(x: bounds.width - 7, y: 2 + (bounds.height - h - 4) * offset / most, width: 4, height: h).round(2).fill() }
  }
  override func scrollWheel(with e: NSEvent) {
    let was = offset; offset -= e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 26; clamp(); guard offset != was else { return }; over = -1; barShown = true; needsDisplay = true; scrolled()
    bar?.cancel(); let i = DispatchWorkItem { [weak self] in self?.barShown = false; self?.needsDisplay = true }; bar = i; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: i)
  }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  private func hover(_ n: Int) { let i = covered ? -1 : n; if i != over { over = i; needsDisplay = true } }
  override func mouseMoved(with e: NSEvent) { hover(row(e)) }; override func mouseEntered(with e: NSEvent) { hover(row(e)) }; override func mouseExited(with e: NSEvent) { hover(-1) }
  fileprivate func dark() { hover(-1) }
  private var pressed = -1; override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { pressed = row(e); if keys { window?.makeFirstResponder(self); if pressed >= 0, can(pressed) { cursor = pressed } } }
  override func mouseUp(with e: NSEvent) { let i = row(e), was = pressed; pressed = -1; if i >= 0, i == was, can(i) { open(i) } }
  // ---- keyboard ----
  override var acceptsFirstResponder: Bool { keys }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; if keys, !(0..<count).contains(cursor) || !can(cursor) { cursor = (0..<count).first(where: can) ?? -1 }; return true }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
  func step(_ d: Int) { var i = cursor + d; while i >= 0, i < count, !can(i) { i += d }; if i >= 0, i < count { cursor = i; reveal(i); NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: label(i), .priority: NSAccessibilityPriorityLevel.high.rawValue]); moved() } }
  override func keyDown(with e: NSEvent) {
    guard keys else { return super.keyDown(with: e) }
    switch (e.keyCode, e.charactersIgnoringModifiers?.lowercased() ?? "") { case (125, _), (_, "j"): step(1); case (126, _), (_, "k"): step(-1); case (36, _), (76, _): if (0..<count).contains(cursor) { open(cursor) }; case (53, _): leave(); default: super.keyDown(with: e) }
  }
  /// VoiceOver sees the visible rows, the ones you can open as buttons.
  final class RowElement: NSAccessibilityElement { var go: () -> Void = {}; override func accessibilityPerformPress() -> Bool { go(); return true } }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? {
    shown.compactMap { i in let l = label(i); guard !l.isEmpty else { return nil }; let e = RowElement(); e.setAccessibilityParent(self); e.setAccessibilityRole(can(i) ? .button : .staticText); if can(i) { e.setAccessibilityLabel(l) } else { e.setAccessibilityValue(l) }; let r = rect(i); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); e.go = { [weak self] in self?.open(i) }; return e } + subviews.filter { !$0.isHidden }
  }
}
