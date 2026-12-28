import AppKit
import NoktoCore

final class TermView: NSView, NSTextInputClient {
  let session: Session, renderer: Renderer, board: NSPasteboard
  private var frames: CADisplayLink?, idle: DispatchWorkItem?, dirty = false, forceNext = false, queued = false, quietFrames = 0, typed: [String]?, wheel: CGFloat = 0, unit = Session.Unit.cell, dragging = false, pressed = false
  private let flag = NSLock(); private var asleep = false, under: Session.Link?
  var onFrame: (() -> Void)?
  /// Return after the shell ended. True when a new one was started.
  var closed: () -> Bool = { false }
  var gotFocus: () -> Void = {}, link: (String) -> Void = { _ in }, hovered: (String?) -> Void = { _ in }
  var title = "" { didSet { titledAt = Date().timeIntervalSince1970; if guest != nil, title != oldValue { guested() } } }
  static let pad: CGFloat = 12
  /// Errors on screen, told only when what is on screen may hold other ones.
  var looked: (([Session.Spot]) -> Void)?; private var glancing = false, glanced: [Int] = []
  /// Web servers a program says it started. Read from the screen at most once a second, and only while a command runs.
  var served: ([URL]) -> Void = { _ in }; private var seeking = false, servers: [URL] = []
  private func seek() {
    guard !seeking else { return }; let l = session.lastCommand; guard l != nil, l!.exit == nil else { servers = []; return }; seeking = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in guard let self else { return }; self.seeking = false; let l = Address.servers(self.session.screen.rows.joined(separator: "\n")); if l != self.servers { self.servers = l; if !l.isEmpty { self.served(l) } } }
  }
  /// The agent you started here yourself, and whether it works. Looked at once a second, and only while something is written.
  private(set) var guest: Guest?, pulse = Pulse(); var guested: () -> Void = {}; private var greeting = false, front: pid_t = 0, heard = 0, yours = 0.0, titledAt = 0.0
  private func greet() { guard !greeting else { return }; greeting = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.meet() } }
  private func meet() {
    greeting = false; let f = session.front, was = (guest, pulse.working), n = session.heard; if f != front || guest == nil { front = f; let g = Guest.find(group: f); if g != guest { guest = g; pulse = Pulse() } }
    if guest != nil, pulse.beat(output: n != heard, yours: CACurrentMediaTime() - yours < 1.5) { greet() }; heard = n; if was.0 != guest || was.1 != pulse.working { guested() }
  }
  /// What it works on, when it says so in the title.
  var topic: String { guest.map { g in (titledAt > g.since ? Guest.topic(title, g.name) : nil) ?? g.name } ?? "" }
  func touched() { yours = CACurrentMediaTime() }
  private func glance() {
    guard looked != nil, !glancing else { return }; glancing = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in guard let self else { return }; self.glancing = false; let k = self.session.errorView + [self.session.alternateScreen ? 1 : 0]; if k != self.glanced { self.glanced = k; self.looked?(self.session.spots().filter { $0.item.kind == .error }) } }
  }
  private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

  init(session: Session, renderer: Renderer, board: NSPasteboard, frame: NSRect) {
    self.session = session; self.renderer = renderer; self.board = board; super.init(frame: frame)
    layer = Self.blank(); wantsLayer = true; layerContentsRedrawPolicy = .never
    session.changed = { [weak self] in self?.poke() }
  }
  required init?(coder: NSCoder) { fatalError() }
  private static func blank() -> CALayer { let l = CALayer(); l.isOpaque = false; l.contentsGravity = .topLeft; return l }
  override var acceptsFirstResponder: Bool { true }; override var isFlipped: Bool { true }; override var isOpaque: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  // ---- VoiceOver: the rows on screen as text, the line the cursor is on, and how each command ended ----

  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
  override func accessibilityLabel() -> String? { "Terminal" }
  override func accessibilityHelp() -> String? { session.cwd.map { "In " + ($0 as NSString).abbreviatingWithTildeInPath } }
  override func isAccessibilityFocused() -> Bool { window?.firstResponder === self }
  override func setAccessibilityFocused(_ on: Bool) { if on { window?.makeFirstResponder(self) } }
  private var shownText: String { session.screen.rows.joined(separator: "\n") }
  override func accessibilityValue() -> Any? { shownText }
  override func accessibilityNumberOfCharacters() -> Int { shownText.utf16.count }
  override func accessibilitySelectedText() -> String? { session.selectedText ?? "" }
  private func spans() -> [NSRange] { var at = 0; return session.screen.rows.map { let n = $0.utf16.count; defer { at += n + 1 }; return NSRange(location: at, length: n) } }
  override func accessibilitySelectedTextRange() -> NSRange { let s = session.screen, l = spans(); guard l.indices.contains(s.y) else { return NSRange(location: 0, length: 0) }; return NSRange(location: l[s.y].location + min(s.x, l[s.y].length), length: 0) }
  override func accessibilityInsertionPointLineNumber() -> Int { let s = session.screen; return max(0, min(s.y, s.rows.count - 1)) }
  override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: accessibilityNumberOfCharacters()) }
  override func accessibilityString(for r: NSRange) -> String? { let t = shownText as NSString; return r.location >= 0 && NSMaxRange(r) <= t.length ? t.substring(with: r) : nil }
  override func accessibilityLine(for i: Int) -> Int { spans().lastIndex { $0.location <= i } ?? 0 }
  override func accessibilityRange(forLine n: Int) -> NSRange { let l = spans(); return l.indices.contains(n) ? l[n] : NSRange(location: NSNotFound, length: 0) }
  override func accessibilityFrame(for r: NSRange) -> NSRect { let y = accessibilityLine(for: r.location), l = spans(), w = CGFloat(renderer.glyphs.cellW) / scale, a = l.indices.contains(y) ? r.location - l[y].location : 0, q = rect(y...y); return window?.convertToScreen(convert(NSRect(x: Self.pad + CGFloat(a) * w, y: q.minY, width: max(w, CGFloat(r.length) * w), height: q.height), to: nil)) ?? .zero }
  private var toldAt = 0.0
  private func tellVoice() { guard NSWorkspace.shared.isVoiceOverEnabled, renderer.focused else { return }; let n = CACurrentMediaTime(); guard n - toldAt > 0.2 else { return }; toldAt = n; NSAccessibility.post(element: self, notification: .valueChanged); NSAccessibility.post(element: self, notification: .selectedTextChanged) }
  func spoke(_ code: Int32) { guard NSWorkspace.shared.isVoiceOverEnabled, renderer.focused, let w = window else { return }; NSAccessibility.post(element: w, notification: .announcementRequested, userInfo: [.announcement: code == 0 ? "Finished" : "Failed with code \(code)", .priority: NSAccessibilityPriorityLevel.medium.rawValue]) }

  // ---- your settings ----

  /// The same for every terminal.
  static var prefs = Settings()
  func restyle() { session.apply(Self.prefs); renderer.glyphs = .shared(scale); if window != nil { fit(); drawNow(force: true) }; beat() }
  private var blink: Timer?
  /// The cursor only costs time while it blinks: when you turned it on, in the terminal you type in, on a visible window.
  private func beat() {
    let on = Self.prefs.blink && renderer.focused && renderer.cursor.blinking && visible; guard on != (blink != nil) else { return }; blink?.invalidate(); blink = nil; renderer.off = false; guard on else { return }
    let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; self.renderer.off.toggle(); self.drawNow() } }; t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); blink = t
  }

  // ---- drawing only when something changed ----

  /// Scripted tests also draw while the screen is locked or the window is covered.
  var always = false
  private var visible: Bool { window != nil && !isHiddenOrHasHiddenAncestor && (always || window?.occlusionState.contains(.visible) == true) }

  /// Any thread. Many calls before the next frame cost one hop to the main thread.
  private func poke() { flag.lock(); let had = queued; queued = true; flag.unlock(); if !had { DispatchQueue.main.asyncAfter(deadline: .now() + (asleep ? 2 : 0)) { [weak self] in self?.wake() } } }
  private func wake() {
    flag.lock(); queued = false; flag.unlock(); seek(); greet(); dirty = true; quietFrames = 0; renderer.off = false; if under != nil { hover(nil, draw: false); forceNext = true }
    guard visible else { return pack() }
    if frames == nil { let l = displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); frames = l; l.isPaused = true }
    // The first change after a pause is drawn right away. What follows is paced by the screen.
    if frames!.isPaused { drawNow(); frames!.isPaused = false }
  }
  @objc private func tick() { if dirty { drawNow(); quietFrames = 0 } else { quietFrames += 1; if quietFrames > 2 { frames?.isPaused = true; rest() } } }
  private func drawNow(force: Bool = false) {
    guard let layer, window != nil, !isHiddenOrHasHiddenAncestor else { dirty = true; return }; dirty = false; let all = force || forceNext; forceNext = false
    if renderer.draw(session, into: layer, size: pixels, force: all, shown: onFrame) == .retry { dirty = true; forceNext = all; quietFrames = 0; frames?.isPaused = false } else { glance(); beat(); tellVoice() }
  }
  private var pixels: CGSize { CGSize(width: (bounds.width * scale).rounded(.down), height: (bounds.height * scale).rounded(.down)) }
  func redraw() { drawNow(force: true) }
  /// After two quiet seconds, scrollback is packed in small steps.
  private func rest() { idle?.cancel(); let i = DispatchWorkItem { [weak self] in self?.pack() }; idle = i; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: i) }
  private func pack() { guard frames?.isPaused != false else { return }; if session.compress() { DispatchQueue.main.async { [weak self] in self?.pack() } } }
  /// A terminal out of sight looks at its output every two seconds, only to pack it away.
  @objc func visibilityChanged() { let on = visible; beat(); flag.lock(); asleep = !on; if on { queued = false }; flag.unlock(); if on { if dirty { drawNow() } } else { frames?.isPaused = true; rest() } }
  /// macOS keeps the last picture of a layer that is out of sight, about 10 MB, for as long as the layer lives. So it gets a new one.
  override func viewDidHide() { visibilityChanged(); renderer.drop(); layer = Self.blank() }
  override func viewDidUnhide() { visibilityChanged(); if window != nil { layer?.contentsScale = scale; fit(); drawNow(force: true) } }
  override func viewDidMoveToWindow() { if window == nil { viewDidHide() } else { viewDidUnhide() } }
  /// The screen timer holds on to this view, so it must be ended.
  func stop() { blink?.invalidate(); blink = nil; frames?.invalidate(); frames = nil; idle?.cancel(); session.changed = nil; renderer.drop(); layer?.contents = nil }

  func grid(_ s: CGSize) -> (UInt16, UInt16) { let p = Int(Self.pad * scale) * 2; return (UInt16(max(2, (Int(s.width * scale) - p) / renderer.glyphs.cellW)), UInt16(max(1, (Int(s.height * scale) - p) / renderer.glyphs.cellH))) }
  /// Where these visible rows are, for pointing at them.
  func rect(_ r: ClosedRange<Int>) -> NSRect { let h = CGFloat(renderer.glyphs.cellH) / scale; return NSRect(x: 6, y: Self.pad + CGFloat(r.lowerBound) * h - 2, width: bounds.width - 12, height: CGFloat(r.count) * h + 4) }
  func fit() { renderer.padding = Int(Self.pad * scale); let (c, r) = grid(bounds.size); if c != session.cols || r != session.rowCount { touched(); session.resize(cols: c, rows: r, cellW: UInt32(renderer.glyphs.cellW), cellH: UInt32(renderer.glyphs.cellH)) } }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); guard window != nil else { return }; fit(); drawNow(force: true) }
  override func viewDidChangeBackingProperties() { layer?.contentsScale = scale; guard scale != renderer.glyphs.scale else { return }; renderer.glyphs = .shared(scale); fit(); drawNow(force: true) }

  // ---- keys ----

  private func mods(_ e: NSEvent) -> Mods { let f = e.modifierFlags; var m: Mods = []; if f.contains(.shift) { m.insert(.shift) }; if f.contains(.control) { m.insert(.ctrl) }; if f.contains(.option) { m.insert(.alt) }; if f.contains(.command) { m.insert(.cmd) }; if f.contains(.capsLock) { m.insert(.caps) }; return m }
  /// What the key types with nothing held down.
  private func plain(_ e: NSEvent) -> UInt32 { let s = e.characters(byApplyingModifiers: []) ?? ""; return (s.isEmpty ? e.charactersIgnoringModifiers ?? "" : s).unicodeScalars.first?.value ?? 0 }
  override func keyDown(with e: NSEvent) {
    touched(); if e.keyCode == 36, closed() { return }; NSCursor.setHiddenUntilMouseMoves(true); var m = mods(e); let had = !renderer.marked.isEmpty; var text = ""
    // Option types the symbols on your keyboard, such as @ or {, instead of acting as Alt.
    let symbols = Self.prefs.optionKey == "Characters" && m.contains(.alt) && m.isDisjoint(with: [.ctrl, .cmd]); if symbols { m.remove(.alt) }
    if m.isDisjoint(with: [.ctrl, .alt, .cmd]) || had {
      typed = []; interpretKeyEvents([e]); text = (typed ?? []).joined(); typed = nil
      if had || !renderer.marked.isEmpty { if !text.isEmpty { session.send(text) }; return }
    } else if m.contains(.alt) { text = e.characters(byApplyingModifiers: e.modifierFlags.intersection([.shift, .capsLock])) ?? "" }
    if let u = text.unicodeScalars.first, u.value < 32 || u.value == 127 || (0xF700...0xF8FF).contains(u.value) { text = "" }
    session.clearIfSelected(); session.key(e.keyCode, text: text, unshifted: plain(e), mods: m, repeating: e.isARepeat)
  }
  override func keyUp(with e: NSEvent) { session.key(e.keyCode, text: "", unshifted: plain(e), mods: mods(e), down: false) }
  override func doCommand(by s: Selector) {} // keys go to the program, so no beep
  func insertText(_ s: Any, replacementRange: NSRange) { let t = (s as? NSAttributedString)?.string ?? s as? String ?? ""; unmarkText(); if typed != nil { typed!.append(t) } else { session.send(t) } }
  func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) { renderer.marked = (s as? NSAttributedString)?.string ?? s as? String ?? ""; redraw() }
  func unmarkText() { if !renderer.marked.isEmpty { renderer.marked = ""; redraw() } }
  func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }; func markedRange() -> NSRange { renderer.marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: renderer.marked.utf16.count) }; func hasMarkedText() -> Bool { !renderer.marked.isEmpty }
  func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }; func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }; func characterIndex(for p: NSPoint) -> Int { 0 }
  func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect { let c = renderer.cursor, w = CGFloat(renderer.glyphs.cellW) / scale, h = CGFloat(renderer.glyphs.cellH) / scale; return window?.convertToScreen(convert(NSRect(x: Self.pad + CGFloat(c.x) * w, y: Self.pad + CGFloat(c.y) * h, width: w, height: h), to: nil)) ?? .zero }
  override func becomeFirstResponder() -> Bool { focus(true); gotFocus(); return true }
  override func resignFirstResponder() -> Bool { focus(false); return true }
  func focus(_ on: Bool) { guard renderer.focused != on else { return }; touched(); renderer.focused = on; session.focus(on); redraw(); beat() }

  // ---- copy and paste ----

  @objc func copy(_ s: Any?) { guard let t = session.selectedText, !t.isEmpty else { return }; board.clearContents(); board.setString(t, forType: .string) }
  @objc func paste(_ s: Any?) {
    touched()
    guard let t = board.string(forType: .string), !t.isEmpty else { return }
    if Self.prefs.pasteWarning, !session.pasteIsSafe(t), let w = window { let a = NSAlert(); a.messageText = "Paste \(t.split(separator: "\n").count) lines?"; a.informativeText = "This text has line breaks, so your shell may run it right away."; a.addButton(withTitle: "Paste"); a.addButton(withTitle: "Cancel"); a.beginSheetModal(for: w) { [session] in if $0 == .alertFirstButtonReturn { session.paste(t) } } } else { session.paste(t) }
  }
  @objc override func selectAll(_ s: Any?) { session.selectAll() }

  // ---- mouse ----

  private func place(_ e: NSEvent) -> (Int, Int, Float, Float) { let p = convert(e.locationInWindow, from: nil), x = (p.x - Self.pad) * scale, y = (p.y - Self.pad) * scale; return (Int((x / CGFloat(renderer.glyphs.cellW)).rounded(.down)), Int((y / CGFloat(renderer.glyphs.cellH)).rounded(.down)), Float(max(0, x)), Float(max(0, y))) }
  private func report(_ p: Session.Press, _ b: Session.Button?, _ e: NSEvent) { touched(); let (_, _, x, y) = place(e), g = renderer.glyphs; session.mouse(p, b, x: x, y: y, mods: mods(e), pressed: pressed, cell: (UInt32(g.cellW), UInt32(g.cellH)), screen: (UInt32(session.cols) * UInt32(g.cellW), UInt32(session.rowCount) * UInt32(g.cellH))) }
  private func toProgram(_ e: NSEvent) -> Bool { session.mouseTracking && !e.modifierFlags.contains(.shift) }
  /// Hold Command over a web address to see it as a link, click to open it.
  private func hover(_ l: Session.Link?, draw: Bool = true) { guard l != under else { return }; under = l; renderer.links = l?.spans ?? [:]; hovered(l?.hidden == true ? l!.url : nil); window?.invalidateCursorRects(for: self); if draw { redraw() } }
  private func look(_ e: NSEvent) { if e.modifierFlags.contains(.command) { let (x, y, _, _) = place(e); hover(session.link(x: x, y: y)) } else { hover(nil) } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseMoved(with e: NSEvent) { guard !covered else { return hover(nil) }; look(e); if toProgram(e) { report(.move, nil, e) } }; override func mouseExited(with e: NSEvent) { hover(nil) }
  override func flagsChanged(with e: NSEvent) { if let w = window, let m = NSEvent.mouseEvent(with: .mouseMoved, location: w.mouseLocationOutsideOfEventStream, modifierFlags: e.modifierFlags, timestamp: e.timestamp, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { look(m) } }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); if e.modifierFlags.contains(.command) { let (x, y, _, _) = place(e); if let l = session.link(x: x, y: y) { return link(l.url) } }; if toProgram(e) { pressed = true; report(.down, .left, e); return }; dragging = true; let (x, y, _, _) = place(e); unit = e.clickCount == 1 ? .cell : e.clickCount == 2 ? .word : .line; session.beginSelection(x: x, y: y, unit: unit) }
  override func mouseDragged(with e: NSEvent) { if pressed { report(.move, .left, e); return }; guard dragging else { return }; let (x, y, _, _) = place(e); if y < 0 { session.scroll(-1) } else if y >= Int(session.rowCount) { session.scroll(1) }; session.extendSelection(x: x, y: y, unit: unit, rectangle: e.modifierFlags.contains(.option)) }
  override func mouseUp(with e: NSEvent) { if pressed { report(.up, .left, e); pressed = false }; if dragging, Self.prefs.copyOnSelect { copy(nil) }; dragging = false }
  override func rightMouseDown(with e: NSEvent) { if toProgram(e) { report(.down, .right, e) } }; override func rightMouseUp(with e: NSEvent) { if toProgram(e) { report(.up, .right, e) } }
  override func scrollWheel(with e: NSEvent) {
    wheel += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * scale / CGFloat(renderer.glyphs.cellH) : e.scrollingDeltaY * 3; let n = Int(wheel.rounded(.towardZero)); guard n != 0 else { return }; wheel -= CGFloat(n); scrollLines(-n, e)
  }
  func scrollLines(_ n: Int, _ e: NSEvent?) {
    touched(); if let e, toProgram(e) { for _ in 0..<abs(n) { report(.down, n < 0 ? .up : .down, e) } } else if session.alternateScreen { if session.mode(1007) { for _ in 0..<abs(n) { session.key(n < 0 ? 126 : 125, text: "", unshifted: 0, mods: []) } } } else { session.scroll(n) }
  }
  /// Where the terminal can be seen. Settings, menus and other boxes lie on top of it, and the text pointer must not shine through them.
  var free: [NSRect] {
    var l = [bounds], v: NSView = self
    while let p = v.superview, let i = p.subviews.firstIndex(of: v) { for o in p.subviews[(i + 1)...] where !o.isHidden { let c = convert(o.bounds, from: o); l = l.flatMap { $0.without(c) } }; v = p }
    return l
  }
  override func resetCursorRects() { for r in free { addCursorRect(r, cursor: under == nil ? .iBeam : .pointingHand) } }
}
