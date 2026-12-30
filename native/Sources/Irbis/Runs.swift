import AppKit
import IrbisCore

/// Quiet marks in the left margin of a terminal, one for each error on screen. Clicking one points at it, like ⌘K.
final class Margin: Pane {
  static let width: CGFloat = 11
  private(set) var marks: [(rect: NSRect, item: Item)] = []; private var over = -1; var pick: (Item, NSRect) -> Void = { _, _ in }
  func show(_ m: [(rect: NSRect, item: Item)]) { guard m.map(\.rect) != marks.map(\.rect) || m.map(\.item) != marks.map(\.item) else { return }; marks = m; over = -1; window?.invalidateCursorRects(for: self); needsDisplay = true }
  private func bar(_ i: Int) -> NSRect { let r = marks[i].rect; return NSRect(x: 0, y: r.minY, width: bounds.width, height: r.height) }
  override func draw(_ d: NSRect) { for i in marks.indices { T.red.withAlphaComponent(i == over ? 1 : 0.6).setFill(); let r = bar(i); NSRect(x: 4, y: r.minY + 3, width: i == over ? 4 : 2.5, height: max(8, r.height - 6)).round(2).fill() } }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); needsDisplay = true }
  private func at(_ p: NSPoint) -> Int? { marks.indices.first { bar($0).contains(p) } }
  /// Everything between the marks still belongs to the terminal.
  override func hitTest(_ p: NSPoint) -> NSView? { at(convert(p, from: superview)) == nil ? nil : self }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  private func hover(_ n: Int) { let i = covered ? -1 : n; if i != over { over = i; needsDisplay = true } }
  override func mouseMoved(with e: NSEvent) { hover(at(convert(e.locationInWindow, from: nil)) ?? -1) }; override func mouseExited(with e: NSEvent) { hover(-1) }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) { if let i = at(convert(e.locationInWindow, from: nil)) { pick(marks[i].item, convert(marks[i].rect, to: nil)) } }
  override func resetCursorRects() { for i in marks.indices { addCursorRect(bar(i), cursor: .pointingHand) } }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? { marks.indices.map { i in let e = Rows.RowElement(), r = bar(i), m = marks[i]; e.setAccessibilityParent(self); e.setAccessibilityRole(.button); e.setAccessibilityLabel("Point at this error: \(m.item.label)"); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); e.go = { [weak self] in guard let self else { return }; self.pick(m.item, self.convert(m.rect, to: nil)) }; return e } }
}

/// One thin line under the terminal: how the last command went the last times you ran it.
final class RunStrip: Pane {
  static let height: CGFloat = 20
  private(set) var rows: [History.Row] = []; private var over = -1, command = ""; var jump: (Double) -> Bool = { _ in false }; private var gone = -1
  /// Shown until you point at something for the first time.
  var hint = false { didSet { if hint != oldValue { put() } } }
  func show(_ c: String, _ r: [History.Row]) { command = c; rows = r; over = -1; gone = -1; put() }
  private func put() { isHidden = rows.isEmpty && !hint; needsDisplay = true }
  private static let step: CGFloat = 11
  /// The newest dots that fit, with room for words next to them.
  private var seen: ArraySlice<History.Row> { rows.suffix(max(1, min(30, Int((bounds.width - 260) / Self.step)))) }
  private func rect(_ k: Int) -> NSRect { NSRect(x: 10 + CGFloat(k) * Self.step, y: 0, width: Self.step, height: bounds.height) }
  static let clock: DateFormatter = { let f = DateFormatter(); f.doesRelativeDateFormatting = true; f.dateStyle = .short; f.timeStyle = .short; return f }()
  func words(_ r: History.Row) -> String { "Exit \(r.exit ?? 0), \(Self.clock.string(from: Date(timeIntervalSince1970: r.startedAt)))" + (r.endedAt.map { ", took \(span($0 - r.startedAt))" } ?? "") }
  override func draw(_ d: NSRect) {
    let s = Array(seen); for (k, r) in s.enumerated() { let q = rect(k), n: CGFloat = k == over ? 8 : 5; (r.exit == 0 ? T.green : T.red).withAlphaComponent(over < 0 || k == over ? 0.9 : 0.5).setFill(); NSBezierPath(ovalIn: NSRect(x: q.midX - n / 2, y: q.midY - n / 2, width: n, height: n)).fill() }
    let x = rect(s.count).minX + 8; var used: CGFloat = 0; if s.indices.contains(over) { let t = T.str(gone == over ? "That output is gone" : words(s[over]), T.ui(11), T.dim, line: 16); used = t.size().width; T.draw(t, NSRect(x: x, y: 2, width: max(0, bounds.width - x - 12), height: 16)) }
    if hint { let t = NSMutableAttributedString(); for (w, c) in Shortcuts.text("Point").isEmpty ? [] : [("Press ", T.quiet), (Shortcuts.text("Point"), T.text), (" to point at anything", T.quiet)] { t.append(T.str(w, T.ui(12), c, line: 16)) }; let w = t.size().width.rounded(.up) + 1; if bounds.width - w - 14 > x + used { T.draw(t, NSRect(x: bounds.width - w - 14, y: 2, width: w, height: 16)) } }
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); needsDisplay = true }
  private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); return seen.indices.isEmpty ? -1 : (0..<seen.count).first { rect($0).contains(p) } ?? -1 }
  private func hover(_ n: Int) { let i = covered ? -1 : n; if i != over { over = i; gone = -1; needsDisplay = true } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseMoved(with e: NSEvent) { hover(at(e)) }; override func mouseEntered(with e: NSEvent) { hover(at(e)) }; override func mouseExited(with e: NSEvent) { hover(-1) }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) { let i = at(e); if i >= 0 { go(i) } }
  private func go(_ i: Int) { let s = Array(seen); guard s.indices.contains(i) else { return }; over = i; if !jump(s[i].startedAt) { gone = i }; needsDisplay = true }
  override func resetCursorRects() { for k in 0..<seen.count { addCursorRect(rect(k), cursor: .pointingHand) } }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? { Array(seen).enumerated().map { k, r in let e = Rows.RowElement(), q = rect(k); e.setAccessibilityParent(self); e.setAccessibilityRole(.button); e.setAccessibilityLabel("\(command): \(words(r))"); e.setAccessibilityFrameInParentSpace(q); e.go = { [weak self] in self?.go(k) }; return e } }
}
