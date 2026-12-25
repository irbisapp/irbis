import AppKit
import CueCore

/// Point at something, say what you want. Lies over the window while it is open. Outlines are shapes, so nothing the size of the window is ever drawn.
final class Point: Pane {
  struct Target { var item: Item, rect: NSRect }
  private let targets: [Target]; private(set) var hot = -1, picks: [Int] = []; private let frames = CAShapeLayer(), marked = CAShapeLayer(), brackets = CAShapeLayer(), hint = Hint(); private var say: Say?
  var close: () -> Void = {}, start: (String, [Item], Model, NSRect) -> Void = { _, _, _, _ in }; private let models: [Model], recents: [String], wanted: String?, none: String?
  static func path(_ r: NSRect) -> CGPath {
    let p = CGMutablePath(), k = min(10, r.height * 0.4), q = r.insetBy(dx: 0.75, dy: 0.75)
    for (x, y, dx, dy) in [(q.minX, q.minY, k, k), (q.maxX, q.minY, -k, k), (q.minX, q.maxY, k, -k), (q.maxX, q.maxY, -k, -k)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { p.move(to: CGPoint(x: x, y: y + dy)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + dx, y: y)) }; return p
  }
  init(_ t: [Target], models m: [Model], recents r: [String], wanted w: String?, none n: String?) {
    targets = t; models = m; recents = r; wanted = w; none = n; super.init()
    for (l, c, w) in [(frames, T.rgb(0x5A5A5A), 1), (marked, NSColor.clear, 0), (brackets, T.text, 1.5)] as [(CAShapeLayer, NSColor, CGFloat)] { l.fillColor = nil; l.strokeColor = c.cgColor; l.lineWidth = w; l.lineJoin = .miter; l.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]; layer?.addSublayer(l) }; marked.fillColor = T.white(0.06).cgColor
    addSubview(hint); hint.text = t.isEmpty ? "Nothing to point at here. Select text in the terminal first, or show the sidebar." : "**Click** or **Enter** to pick. **Shift** adds more. **Esc** leaves."
    if t.first?.item.kind == .text { hot = 0; picks = [0] } else if let f = t.first, f.item.kind != .path { hot = 0 }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Point mode")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }; override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  func begin() { window?.makeFirstResponder(self); mark() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let s = hint.wanted; hint.frame = NSRect(x: (n.width - s.width) / 2, y: n.height - s.height - 24, width: s.width, height: s.height) }
  private func mark() {
    let f = CGMutablePath(), p = CGMutablePath(), b = CGMutablePath(); for (i, t) in targets.enumerated() { if i == hot || picks.contains(i) { b.addPath(Self.path(t.rect)); if picks.contains(i) { p.addRect(t.rect) } } else { f.addPath(CGPath(roundedRect: t.rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: min(6, t.rect.height / 2 - 0.5), cornerHeight: min(6, t.rect.height / 2 - 0.5), transform: nil)) } }
    frames.path = f; marked.path = p; brackets.path = b; hint.isHidden = !picks.isEmpty
    if hot >= 0 { NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: "\(targets[hot].item.kind.rawValue): \(targets[hot].item.label)", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    if picks.isEmpty { if say != nil { say!.removeFromSuperview(); say = nil; window?.makeFirstResponder(self) } }
    else { let items = picks.map { targets[$0].item }, r = targets[picks[0]].rect; if say == nil { let s = Say(models: models, recents: recents, wanted: wanted, none: none); say = s; addSubview(s); s.appear(); s.go = { [unowned self] t, m in start(t, picks.map { targets[$0].item }, m, targets[picks[0]].rect) }; s.leave = { [unowned self] in close() }; s.move = { [unowned self] in step($0) }; s.add = { [unowned self] in if hot >= 0 { pick(hot, true) } } }; say!.show(items, near: r, in: bounds.size); say!.focus() }
  }
  private func pick(_ i: Int, _ add: Bool) { hot = i; if !add { picks = [i] } else if let n = picks.firstIndex(of: i) { picks.remove(at: n) } else { picks.append(i) }; mark() }
  /// The nearest target in a direction, preferring ones in line with the current one.
  private func step(_ code: UInt16) {
    guard !targets.isEmpty else { return }; guard hot >= 0 else { hot = 0; return mark() }; let c = targets[hot].rect, side = code == 123 || code == 124, sign: CGFloat = code == 124 || code == 125 ? 1 : -1; var best = hot, score = CGFloat.infinity
    for (i, t) in targets.enumerated() where i != hot { let r = t.rect, d = (side ? r.midX - c.midX : r.midY - c.midY) * sign; guard d > 2 else { continue }; let line = side ? r.minY < c.maxY && r.maxY > c.minY : r.minX < c.maxX && r.maxX > c.minX, v = d + (line ? 0 : 3000) + abs(side ? r.midY - c.midY : r.midX - c.midX) * 0.3; if v < score { score = v; best = i } }
    hot = best; mark()
  }
  func failed() { say?.failed() }; var labels: [String] { targets.map(\.item.label) }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 53: close(); case 123...126: step(e.keyCode); case 48: if !targets.isEmpty { hot = (hot + (e.modifierFlags.contains(.shift) ? -1 : 1) + targets.count) % targets.count; mark() }; case 36, 76: if hot >= 0 { pick(hot, e.modifierFlags.contains(.shift)) }; default: break }
  }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return targets.indices.filter { targets[$0].rect.contains(p) }.min { targets[$0].rect.width * targets[$0].rect.height < targets[$1].rect.width * targets[$1].rect.height } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseMoved(with e: NSEvent) { if say?.frame.contains(convert(e.locationInWindow, from: nil)) != true, let i = at(e), i != hot { hot = i; mark() } }
  override func mouseDown(with e: NSEvent) { if let i = at(e) { pick(i, e.modifierFlags.contains(.shift)) } else if !picks.isEmpty { close() } }
  override func mouseUp(with e: NSEvent) {}; override func mouseDragged(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: picks.isEmpty ? .crosshair : .arrow) }

  /// The brackets turn blue and travel into the card. Only the corners move, so their lines never stretch.
  static func fly(from a: NSRect, to b: NSRect, over v: NSView, done: @escaping () -> Void) {
    guard !T.still, let l = v.layer else { return done() }; let s = CAShapeLayer(); s.fillColor = nil; s.lineWidth = 1.5; s.strokeColor = T.blue.cgColor; s.path = path(b); s.zPosition = 50; l.addSublayer(s)
    CATransaction.begin(); CATransaction.setCompletionBlock { s.removeFromSuperlayer(); done() }; let m = CABasicAnimation(keyPath: "path"); m.fromValue = path(a); m.duration = T.launch; m.timingFunction = T.ease; s.add(m, forKey: "fly"); let c = CAKeyframeAnimation(keyPath: "strokeColor"); c.values = [T.text.cgColor, T.blue.cgColor, T.blue.cgColor]; c.keyTimes = [0, 0.3, 1]; c.duration = T.launch; s.add(c, forKey: "color"); CATransaction.commit()
  }
}
/// A short line on a floating pill. Words between ** are bright.
final class Hint: Pane {
  var text = "" { didSet { needsDisplay = true } }; var color = T.dim
  private var styled: NSAttributedString { let o = NSMutableAttributedString(); for (i, p) in text.components(separatedBy: "**").enumerated() { o.append(T.str(p, T.ui(color == T.dim ? 12 : 13, medium: i % 2 == 1), i % 2 == 1 ? T.text : color)) }; return o }
  var wanted: NSSize { NSSize(width: min(720, styled.size().width.rounded(.up) + 36), height: 36) }
  override func draw(_ d: NSRect) { T.float.setFill(); let r = bounds.insetBy(dx: 0.5, dy: 0.5).round(99); r.fill(); T.line.setStroke(); r.stroke(); T.draw(styled, bounds.insetBy(dx: 17, dy: 8)) }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
}
/// The request box: what you picked, what should happen, who does it, and three quick ideas.
final class Say: Pane {
  private let input = Field("What should happen?", size: 14, label: "Request"), models: [Model], recents: [String], none: String?; private var ideas: [Button] = [], names: [String] = [], n = 0, idea = -1, recent = -1, context = ""
  private lazy var who = Button("", .ghost) { [weak self] in self?.menuUp() }; private lazy var startButton = Button("Start", .main) { [weak self] in self?.send() }
  var go: (String, Model) -> Void = { _, _ in }, leave: () -> Void = {}, move: (UInt16) -> Void = { _ in }, add: () -> Void = {}
  init(models m: [Model], recents r: [String], wanted: String?, none x: String?) {
    models = m; recents = r; none = x; super.init(); n = m.firstIndex { $0.key == wanted } ?? 0; [input, who, startButton].forEach(addSubview); who.color = T.text; who.isHidden = m.isEmpty; model()
    input.typed = { [unowned self] in idea = -1; recent = -1; ideas.forEach { $0.on = false }; startButton.enabled = ready }; startButton.enabled = false
    input.key = { [unowned self] s, f in
      let shift = f.contains(.shift)
      switch s { case #selector(insertNewline(_:)): if shift { add() } else { send() }; return true
      case #selector(cancelOperation(_:)): leave(); return true
      case #selector(insertTab(_:)): if !models.isEmpty { n = (n + 1) % models.count; model() }; return true
      case #selector(moveDown(_:)): idea = (idea + 1) % max(1, names.count); if names.indices.contains(idea) { put(names[idea]); for (i, b) in ideas.enumerated() { b.on = i == idea } }; return true
      case #selector(moveUp(_:)): if !recents.isEmpty { recent = min(recent + 1, recents.count - 1); put(recents[recent]) }; return true
      case #selector(moveDownAndModifySelection(_:)): move(125); return true; case #selector(moveUpAndModifySelection(_:)): move(126); return true
      case #selector(moveLeftAndModifySelection(_:)): move(123); return true; case #selector(moveRightAndModifySelection(_:)): move(124); return true
      default: return false } }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Request")
  }
  required init?(coder: NSCoder) { fatalError() }
  private var ready: Bool { !models.isEmpty && !input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private func put(_ s: String) { input.stringValue = s; input.currentEditor()?.selectedRange = NSRange(location: s.utf16.count, length: 0); startButton.enabled = ready }
  private func model() { guard models.indices.contains(n) else { return }; who.title = models[n].name; who.picture = T.logo(models[n].maker); who.toolTip = "Tab picks the next model"; who.setAccessibilityLabel("Model: \(models[n].name)"); place() }
  private func send() { if ready { startButton.enabled = false; go(input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), models[n]) } }
  func failed() { startButton.enabled = ready; focus() }
  func focus() { if input.currentEditor() == nil { input.focus() } }
  @objc private func chose(_ i: NSMenuItem) { n = i.tag; model(); focus() }
  private func menuUp() { let m = NSMenu(); for (i, x) in models.enumerated() { let it = NSMenuItem(title: x.name, action: #selector(chose(_:)), keyEquivalent: ""); it.target = self; it.tag = i; it.image = T.logo(x.maker); it.state = i == n ? .on : .off; let pays = x.billing == .subscription ? "Your plan" : x.billing == .perUse ? "Billed per use" : "Billing: check provider"; if #available(macOS 14.4, *) { it.subtitle = pays } else { it.toolTip = pays }; m.addItem(it) }; m.popUp(positioning: nil, at: NSPoint(x: who.frame.minX, y: who.frame.maxY + 6), in: self) }
  func show(_ items: [Item], near r: NSRect, in s: NSSize) {
    context = (items.count > 1 ? "\(items.count) items: " : "") + items.map(\.label).joined(separator: ", "); names = Suggest.ideas(items); ideas.forEach { $0.removeFromSuperview() }; ideas = names.map { t in Button(t, .chip) { [unowned self] in put(t); send() } }; ideas.forEach(addSubview); idea = -1
    let w = min(560, s.width - 32), h: CGFloat = 12 + 20 + 8 + 48 + 8 + 28 + 10, x = max(16, min(r.minX, s.width - w - 16)), below = r.maxY + 8; frame = NSRect(x: x, y: below + h < s.height - 16 ? below : r.minY - h - 8 > 48 ? r.minY - h - 8 : s.height - h - 24, width: w, height: h); place(); needsDisplay = true
  }
  private func place() { let w = bounds.width; guard w > 0 else { return }; let a = startButton.wanted, b = who.wanted, mw = min(b.width + 8, 220); startButton.frame = NSRect(x: w - 18 - a.width, y: 50, width: a.width, height: 28); who.frame = NSRect(x: startButton.frame.minX - 6 - mw, y: 50, width: mw, height: 28); input.frame = NSRect(x: 28, y: 55, width: max(60, (models.isEmpty ? w - 290 : who.frame.minX) - 36), height: 20); var x: CGFloat = 8; for i in ideas { let s = i.wanted; i.frame = NSRect(x: x, y: 96, width: min(s.width, w - 8 - x), height: 28); x += s.width + 6 }; needsDisplay = true }
  override func draw(_ d: NSRect) {
    T.float.setFill(); let r = bounds.insetBy(dx: 0.5, dy: 0.5).round(24); r.fill(); T.line.setStroke(); r.stroke(); T.draw(T.str(context, T.ui(12), T.dim), NSRect(x: 24, y: 12, width: bounds.width - 48, height: 20)); let f = NSRect(x: 8.5, y: 40.5, width: bounds.width - 17, height: 47).round(99); T.white(0.05).setFill(); f.fill(); T.white(0.34).setStroke(); f.stroke()
    if models.isEmpty { T.draw(T.str(none ?? "Finding models…", T.ui(12), T.dim), NSRect(x: bounds.width - 262, y: 54, width: 176, height: 20)) }
  }
  override func mouseUp(with e: NSEvent) {}
  override func mouseDown(with e: NSEvent) {} // a click in the box is not a click on what lies under it
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}
