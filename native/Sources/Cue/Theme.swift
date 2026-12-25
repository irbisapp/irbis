import AppKit
import CueCore

/// The one place for color, type, spacing and motion.
enum T {
  static func rgb(_ v: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a) }
  static let text = rgb(0xF5F5F5), dim = rgb(0xA0A0A0), quiet = rgb(0x7A7A7A), solid = rgb(0x0A0A0A), blue = rgb(0x4C9AFF), green = rgb(0x3DD68C), red = rgb(0xFF5A4A), yellow = rgb(0xF5C542), orange = rgb(0xFF8A3D), gray = rgb(0x8A8A8A)
  static func white(_ a: CGFloat) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
  static let border = white(0.09), line = white(0.17), hover = white(0.07), card = white(0.045), panel = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3), page = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25), float = rgb(0x121212), sunk = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.4)
  static func ui(_ s: CGFloat = 13, medium: Bool = false) -> NSFont { NSFont(name: medium ? "Geist-Medium" : "Geist-Regular", size: s) ?? .systemFont(ofSize: s, weight: medium ? .medium : .regular) }
  static func mono(_ s: CGFloat = 12) -> NSFont { NSFont(name: "GeistMono-Regular", size: s) ?? .monospacedSystemFont(ofSize: s, weight: .regular) }
  static let fast = 0.14, launch = 0.23, ease = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
  static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  #if CUE_DRIVER
  static var opaque: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || ProcessInfo.processInfo.environment["CUE_OPAQUE"] != nil }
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
  private static let shapes: [String: String] = [
    "fix": #"<path d="M10.5 2.5a3 3 0 0 0-3.8 3.8L2.5 10.5a1.8 1.8 0 0 0 2.5 2.5L9.2 8.8A3 3 0 0 0 13 5l-1.9 1.9-2-2z"/>"#, "build": #"<path d="M8 3v10M3 8h10"/>"#, "test": #"<path d="M3 8.5l3.5 3.5L13 4.5"/>"#,
    "explain": #"<circle cx="8" cy="8" r="5.5"/><path d="M6.5 6.5a1.5 1.5 0 1 1 2 1.5c-.4.2-.5.5-.5 1M8 11v.1"/>"#, "chevron": #"<path d="M6 4l4 4-4 4"/>"#, "up": #"<path d="M4 10l4-4 4 4"/>"#, "down": #"<path d="M4 6l4 4 4-4"/>"#, "close": #"<path d="M4 4l8 8M12 4l-8 8"/>"#,
    "file": #"<path d="M4 2.5h5l3 3v8H4zM9 2.5v3h3"/>"#, "other": #"<rect x="3" y="3" width="10" height="10" rx="2.5"/><circle cx="8" cy="8" r="1.5"/>"#]
  private static var made: [String: NSImage] = [:]
  /// Drawn once at the size it is shown, then kept as plain pixels.
  private static func bake(_ key: String, _ w: CGFloat, _ make: () -> NSImage?) -> NSImage? {
    let k = "\(key) \(w)"; if let i = made[k] { return i }; guard let from = make(), let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int(w * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = NSSize(width: w, height: w); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current?.imageInterpolation = .high
    let s = from.size, f = w / max(s.width, s.height); from.draw(in: NSRect(x: (w - s.width * f) / 2, y: (w - s.height * f) / 2, width: s.width * f, height: s.height * f)); NSGraphicsContext.restoreGraphicsState(); let i = NSImage(size: rep.size); i.addRepresentation(rep); made[k] = i; return i
  }
  static func icon(_ n: String, _ w: CGFloat = 14, _ c: NSColor = text) -> NSImage? {
    let p = c.usingColorSpace(.sRGB)!, hex = String(format: "#%02X%02X%02X", Int(p.redComponent * 255), Int(p.greenComponent * 255), Int(p.blueComponent * 255))
    return bake("\(n) \(hex)", w) { NSImage(data: Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 16 16" fill="none" stroke="\#(hex)" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">\#(shapes[n]!)</svg>"#.utf8)) }
  }
  /// "CUE", w points wide, in the middle of a square w points high. The drawing is one file: Resources/brand/wordmark.svg.
  static func wordmark(_ w: CGFloat) -> NSImage? { bake("wordmark", w) { Bundle.main.resourceURL.flatMap { NSImage(contentsOf: $0.appendingPathComponent("brand/wordmark.svg")) } } }
  /// Company logos as they come. Never redrawn, never tinted.
  static func logo(_ m: Maker, _ w: CGFloat = 16) -> NSImage? {
    guard m != .other else { return icon("other", w) }; let zoom: CGFloat = m == .openai ? 1.75 : 1
    return bake("logo \(m.rawValue)", w) { guard let u = Bundle.main.resourceURL, let i = NSImage(contentsOf: u.appendingPathComponent("logos/\(m.rawValue)." + (m == .deepseek ? "png" : "svg"))) else { return nil }; if zoom == 1 { return i }
      // This file has wide empty edges. Show its middle.
      let s = i.size, o = NSImage(size: NSSize(width: s.width / zoom, height: s.height / zoom), flipped: false) { r in i.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height)); return true }; return o }
  }
}
extension NSImage { func at(_ x: CGFloat, _ y: CGFloat) { draw(in: NSRect(x: x, y: y, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) } }
extension NSRect { var path: NSBezierPath { NSBezierPath(rect: self) }; func round(_ r: CGFloat) -> NSBezierPath { let k = min(r, height / 2, width / 2); return NSBezierPath(roundedRect: self, xRadius: k, yRadius: k) } }

/// A flipped view with its own layer that draws only when told to.
class Pane: NSView {
  override var isFlipped: Bool { true }
  init() { super.init(frame: .zero); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay }
  required init?(coder: NSCoder) { fatalError() }
  var fill: NSColor? { didSet { layer?.backgroundColor = fill?.cgColor } }
  func appear(scale: Bool = false) {
    guard !T.still, let l = layer else { return }; let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = T.fast; a.timingFunction = T.ease; l.add(a, forKey: "appear")
    if scale { let m = CABasicAnimation(keyPath: "transform.translation.y"); m.fromValue = 6; m.duration = T.fast; m.timingFunction = T.ease; l.add(m, forKey: "rise") }
  }
}
/// A button. Pills for actions, chips for suggestions, plain ones for icons and rows of text.
final class Button: Pane {
  enum Look { case main, plain, row, ghost }
  var title: String { didSet { if title != oldValue { needsDisplay = true; setAccessibilityLabel(title) } } }
  var look: Look, picture: NSImage?, color: NSColor?, go: () -> Void
  var on = false { didSet { needsDisplay = true } }
  var enabled = true { didSet { needsDisplay = true } }
  private var over = false, down = false; var hover: () -> Void = {}, unhover: () -> Void = {}
  init(_ t: String, _ l: Look = .plain, picture p: NSImage? = nil, label: String? = nil, go g: @escaping () -> Void) { title = t; look = l; picture = p; go = g; super.init(); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label ?? t); toolTip = label; focusRingType = .none }
  required init?(coder: NSCoder) { fatalError() }
  private var font: NSFont { T.ui(13) }
  var wanted: NSSize { let p = picture.map { $0.size.width + (title.isEmpty ? 0 : 6) } ?? 0; return NSSize(width: (title as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + p + (look == .ghost ? (title.isEmpty ? 10 : 16) : look == .main ? 26 : 20), height: look == .ghost ? 24 : 28) }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { over = look != .row; needsDisplay = true; hover() }; override func mouseExited(with e: NSEvent) { unhover(); over = false; down = false; needsDisplay = true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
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
    let keys = window?.firstResponder === self && enabled
    switch look {
    case .main: (lit || down ? T.rgb(0xD9D9D9) : T.text).setFill(); bounds.round(6).fill(); ink = .black; if keys { NSColor.black.setStroke(); let p = bounds.insetBy(dx: 3, dy: 3).round(4); p.lineWidth = 1.5; p.stroke() }
    case .plain, .row, .ghost: if keys || lit || on { (keys ? T.white(0.24) : down ? T.white(0.14) : T.white(0.09)).setFill(); bounds.round(6).fill() }; if look == .ghost, color == nil { ink = lit || keys ? T.text : T.dim } }
    let s = T.str(title, font, ink, line: 18), tw = title.isEmpty ? 0 : min(s.size().width.rounded(.up), bounds.width - 12), pw = picture?.size.width ?? 0, gap: CGFloat = pw > 0 && tw > 0 ? 6 : 0; var x = max(6, (bounds.width - tw - pw - gap) / 2); if title.isEmpty { x = (bounds.width - pw) / 2 }; if look == .row { x = 10 }
    if let picture { picture.at(x, (bounds.height - picture.size.height) / 2); x += pw + gap }; if tw > 0 { T.draw(s, NSRect(x: x, y: (bounds.height - 18) / 2, width: bounds.width - x - 4, height: 18)) }
  }
}
/// One line you can type in. Keys it does not use itself go to `key` first.
final class Field: NSTextField, NSTextFieldDelegate {
  var hint = "" { didSet { if hint != oldValue { placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: font ?? T.ui(13), .foregroundColor: T.dim]) } } }
  var key: ((Selector, NSEvent.ModifierFlags) -> Bool)?, typed: (() -> Void)?
  init(_ hint: String, size: CGFloat = 13, label: String) {
    super.init(frame: .zero); isBordered = false; drawsBackground = false; focusRingType = .none; font = T.ui(size); textColor = T.text; usesSingleLineMode = true; cell?.isScrollable = true; cell?.wraps = false; delegate = self; setAccessibilityLabel(label)
    placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: T.ui(size), .foregroundColor: T.dim])
  }
  required init?(coder: NSCoder) { fatalError() }
  func focus() { window?.makeFirstResponder(self); (currentEditor() as? NSTextView)?.insertionPointColor = T.text }
  func controlTextDidChange(_ n: Notification) { typed?() }
  func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { key?(s, NSApp.currentEvent?.modifierFlags ?? []) ?? false }
}

/// A long list that draws only the rows you can see, in one layer the size of the view.
class Rows: Pane {
  var count = 0 { didSet { clamp(); needsDisplay = true } }
  var rowH: CGFloat = 26, bottom: CGFloat = 0
  private(set) var offset: CGFloat = 0; private var over = -1, bar: DispatchWorkItem?, barShown = false
  var clickable: Bool { true }
  func drawRow(_ i: Int, _ r: NSRect) {}; func label(_ i: Int) -> String { "" }; func open(_ i: Int) {}; func scrolled() {}
  private var most: CGFloat { max(0, CGFloat(count) * rowH + bottom - bounds.height) }
  var atEnd: Bool { offset >= most - 40 }
  private func clamp() { offset = min(max(0, offset), most) }
  func scroll(to y: CGFloat) { offset = y; clamp(); needsDisplay = true; scrolled() }
  func toEnd() { scroll(to: .greatestFiniteMagnitude) }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); clamp(); needsDisplay = true }
  var shown: Range<Int> { let a = max(0, Int(offset / rowH)); return a..<max(a, min(count, Int(((offset + bounds.height) / rowH).rounded(.up)))) }
  func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: CGFloat(i) * rowH - offset, width: bounds.width, height: rowH) }
  func row(_ e: NSEvent) -> Int { let y = convert(e.locationInWindow, from: nil).y, i = Int(((y + offset) / rowH).rounded(.down)); return i >= 0 && i < count ? i : -1 }
  override func draw(_ d: NSRect) {
    for i in shown { let r = rect(i); if i == over, clickable { T.hover.setFill(); r.fill(using: .sourceOver) }; drawRow(i, r) }
    if barShown, most > 0 { let h = max(28, bounds.height * bounds.height / (most + bounds.height)); T.white(0.22).setFill(); NSRect(x: bounds.width - 7, y: 2 + (bounds.height - h - 4) * offset / most, width: 4, height: h).round(2).fill() }
  }
  override func scrollWheel(with e: NSEvent) {
    let was = offset; offset -= e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * rowH; clamp(); guard offset != was else { return }; over = -1; barShown = true; needsDisplay = true; scrolled()
    bar?.cancel(); let i = DispatchWorkItem { [weak self] in self?.barShown = false; self?.needsDisplay = true }; bar = i; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: i)
  }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); if clickable { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) } }
  private func hover(_ i: Int) { if i != over { over = i; needsDisplay = true } }
  override func mouseMoved(with e: NSEvent) { hover(row(e)) }; override func mouseEntered(with e: NSEvent) { hover(row(e)) }; override func mouseExited(with e: NSEvent) { hover(-1) }
  private var pressed = -1; override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { pressed = row(e) }
  override func mouseUp(with e: NSEvent) { let i = row(e), was = pressed; pressed = -1; if clickable, i >= 0, i == was { open(i) } }
  /// VoiceOver sees the visible rows as buttons.
  final class RowElement: NSAccessibilityElement { var go: () -> Void = {}; override func accessibilityPerformPress() -> Bool { go(); return true } }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? {
    shown.map { i in let e = RowElement(); e.setAccessibilityParent(self); e.setAccessibilityRole(clickable ? .button : .staticText); if clickable { e.setAccessibilityLabel(label(i)) } else { e.setAccessibilityValue(label(i)) }; let r = rect(i); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); e.go = { [weak self] in self?.open(i) }; return e }
  }
}
