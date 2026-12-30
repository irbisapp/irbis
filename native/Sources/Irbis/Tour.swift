import AppKit
import IrbisCore

/// Shows what is what, once: the rest of the window goes dim and one real part of it glows. Return goes on, Esc ends it.
final class Tour: Pane {
  struct Step { var at: () -> NSRect?, title: String, text: String, inside = false }
  private let steps: [Step], shade = CAShapeLayer(), glow = CAShapeLayer(), card = Pane(); private var n = 0, hole = NSRect.zero
  private lazy var next = Button("Next", .main) { [weak self] in self?.go(1) }; private lazy var skip = Button("Skip", .ghost) { [weak self] in self?.close() }; var close: () -> Void = {}
  private lazy var words = Words()
  private final class Words: Pane { var title = "", text = "", n = 0, of = 0
    static let wide: CGFloat = 320; var high: CGFloat { T.size(T.str(text, T.ui(), T.dim, line: 19, wrap: true), Self.wide - 36).height + 100 }
    override func draw(_ d: NSRect) {
      super.draw(d); T.draw(T.str(title, T.ui(15, medium: true), T.text), NSRect(x: 18, y: 16, width: Self.wide - 36, height: 22)); T.draw(T.str(text, T.ui(), T.dim, line: 19, wrap: true), NSRect(x: 18, y: 42, width: Self.wide - 36, height: bounds.height - 96))
      if of > 1 { for i in 0..<of { (i == n ? T.text : T.quiet).setFill(); NSBezierPath(ovalIn: NSRect(x: 18 + CGFloat(i) * 12, y: bounds.height - 30, width: 6, height: 6)).fill() } }
    }
  }
  init(_ s: [Step]) {
    steps = s; super.init(); layer?.addSublayer(shade); layer?.addSublayer(glow); shade.fillRule = .evenOdd; shade.fillColor = NSColor(white: 0, alpha: 0.62).cgColor; glow.fillColor = nil; glow.lineWidth = 1.5; glow.shadowOffset = .zero; glow.shadowRadius = 14; glow.shadowOpacity = 1
    words.fill = T.float; words.layer?.cornerRadius = 12; words.layer?.borderWidth = 1; words.layer?.borderColor = T.line.cgColor; words.layer?.zPosition = 10; addSubview(words); words.addSubview(next); words.addSubview(skip); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tour")
  }
  required init?(coder: NSCoder) { fatalError() }
  /// Parts that are not on screen are left out.
  var state: [String: Any] { ["step": n + 1, "of": steps.count, "title": steps[n].title, "text": steps[n].text, "hole": [hole.minX, hole.minY, hole.width, hole.height].map { Double($0) }, "inside": bounds.contains(words.frame) && bounds.contains(hole)] }
  private func go(_ by: Int) { let to = n + by; guard to >= 0 else { return }; guard to < steps.count else { return close() }; n = to; show(moves: true) }
  func show(moves: Bool = false) {
    guard bounds.width > 0 else { return }; let s = steps[n]; guard let r = s.at() else { return n + 1 < steps.count ? go(1) : close() }; hole = r.insetBy(dx: -4, dy: -4).intersection(bounds.insetBy(dx: 3, dy: 3))
    let round = CGPath(roundedRect: hole, cornerWidth: min(12, hole.height / 2), cornerHeight: min(12, hole.height / 2), transform: nil), all = CGMutablePath(); all.addRect(bounds); all.addPath(round); let ink = NSColor.white
    CATransaction.begin(); CATransaction.setDisableActions(true); shade.frame = bounds; glow.frame = bounds
    if moves, !T.still { for (l, p) in [(shade, all as CGPath), (glow, round)] { let a = CABasicAnimation(keyPath: "path"); a.fromValue = l.presentation()?.path ?? l.path; a.toValue = p; a.duration = 0.28; a.timingFunction = T.ease; l.add(a, forKey: "move") } }
    shade.path = all; glow.path = round; glow.strokeColor = ink.cgColor; glow.shadowColor = ink.cgColor; CATransaction.commit()
    if !T.still, glow.animation(forKey: "pulse") == nil { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 0.4; a.duration = 1.1; a.autoreverses = true; a.repeatCount = .infinity; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); glow.add(a, forKey: "pulse") }
    words.title = s.title; words.text = s.text; words.n = n; words.of = steps.count; let last = n == steps.count - 1; next.title = last ? "Done" : "Next"; skip.isHidden = last; seat(s.inside); words.needsDisplay = true; if words.superview != nil, moves { words.appear(scale: true) }
    NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(s.title). \(s.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }
  /// Below what glows, above it, beside it, or in the middle of it.
  private func seat(_ inside: Bool) {
    let w = Words.wide, h = words.high, g: CGFloat = 16, room = bounds.insetBy(dx: 12, dy: 12), x = min(max(room.minX, hole.midX - w / 2), room.maxX - w), y = min(max(room.minY, hole.minY + 24), room.maxY - h)
    let l = inside ? [] : [NSRect(x: x, y: hole.maxY + g, width: w, height: h), NSRect(x: x, y: hole.minY - g - h, width: w, height: h), NSRect(x: hole.maxX + g, y: y, width: w, height: h), NSRect(x: hole.minX - g - w, y: y, width: w, height: h)]
    words.frame = (l.first(where: room.contains) ?? NSRect(x: x, y: min(max(room.minY, hole.midY - h / 2), room.maxY - h), width: w, height: h)).integral
    let a = next.wanted, b = skip.wanted; next.frame = NSRect(x: w - 14 - a.width, y: h - 42, width: a.width, height: 28); skip.frame = NSRect(x: next.frame.minX - 4 - b.width, y: h - 42, width: b.width, height: 28)
  }
  override func setFrameSize(_ s: NSSize) { let o = frame.size; super.setFrameSize(s); if s != o { show() } }
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 53: close(); case 36, 49, 76, 124: go(1); case 123: go(-1); default: break } }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) { if hole.contains(convert(e.locationInWindow, from: nil)) { go(1) } }; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}
extension Shell {
  /// The first screen and a project each have their own few steps.
  private var chapter: String? { home ? "home" : workplace != nil ? "work" : nil }
  private func steps(_ c: String?) -> [Tour.Step] {
    let on = { [unowned self] (v: NSView, r: NSRect?) -> NSRect? in v.isHiddenOrHasHiddenAncestor || v.bounds.isEmpty ? nil : convert(r ?? v.bounds, from: v) }, ready = !store.tools.filter(\.signedIn).isEmpty
    if c == "home" { return [.init(at: { [unowned self] in on(welcome, welcome.starts) }, title: "Start anywhere", text: "A new terminal, a project on this Mac, or a server over ssh."), .init(at: { [unowned self] in on(welcome, welcome.helpers) }, title: "Your own agents", text: ready ? "Irbis found these on your Mac. Each one uses the login it already has." : "Claude Code, Codex and others show up here once they are installed and signed in.")] }
    var l: [Tour.Step] = [.init(at: { [unowned self] in on(deck, nil) }, title: "This is your terminal", text: "Type as always. When something fails, a red line marks the error.", inside: true)]
    if workplace != nil { let hint = deck.runStrip.hint; l += [.init(at: { [unowned self] in on(deck, hint ? NSRect(x: deck.bounds.maxX - 192, y: deck.bounds.maxY - 32, width: 184, height: 26) : nil) }, title: "Press ⌘K", text: "Then click the error, a file or some text, and say what you want. An agent starts right there.", inside: !hint), .init(at: { [unowned self] in on(side, nil) }, title: "Agents show up here", text: "Each works in its own copy. Your files stay as they are until you press Keep.")] }
    return l + [.init(at: { [unowned self] in bar.meter.bounds.width < 8 ? nil : on(bar.meter, nil) }, title: "What is left", text: "One logo for each agent, with how much of its plan is left.")]
  }
  /// Asked for in the Help menu.
  func showTour() { guard tour == nil else { return }; closePoint(); closePalette(); if sheet != nil { settings() }; if panel != nil { usage() }; begin(steps(home ? "home" : "work")) }
  private func begin(_ s: [Tour.Step]) { let l = s.filter { $0.at() != nil }; guard !l.isEmpty else { return }; let v = Tour(l); v.frame = bounds; v.close = { [unowned self] in endTour() }; tour = v; addSubview(v); v.show(); v.appear(); window?.makeFirstResponder(v) }
  func endTour() { guard let v = tour else { return }; tour = nil; v.removeFromSuperview(); if home { welcome.focus() } else { focusTerm() } }
  /// By itself only the first time you see a screen, a moment after it is there, and never over something else.
  func offerTour() {
    guard base.guides, !touring, tour == nil, let c = chapter, !store.settings.toured.contains(c) else { return }; touring = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
      guard let self else { return }; touring = false; guard chapter == c else { return offerTour() }; guard tour == nil, !store.settings.toured.contains(c), window?.isKeyWindow == true || base.always, point == nil, sheet == nil, palette == nil, panel == nil, asking == nil, reporting == nil else { return }
      store.settings.toured.append(c); begin(steps(c))
    }
  }
}
