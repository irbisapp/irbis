import AppKit
import IrbisCore

/// The models of one race next to each other: what each changed, what Irbis saw when it ran it, and what it cost. You keep one.
final class RaceSheet: Pane {
  private let id: String, manager: Manager; private var cards: [Card] = [], box = NSRect.zero, words: [(NSAttributedString, NSRect)] = [], pics: [(NSImage, CGFloat, CGFloat)] = [], dots: [(NSColor, NSRect)] = [], tiles: [(NSRect, Bool)] = [], buttons: [Button] = [], faces: [String: CubView] = [:], waiting = false, timer: Timer?
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close") { [weak self] in self?.close() }
  var close: () -> Void = {}, open: (String) -> Void = { _ in }, keep: (String) -> Void = { _ in }
  init(_ i: String, _ m: Manager) { id = i; manager = m; super.init(); fill = T.veil; addSubview(x); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Race")
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self, self.cards.contains(where: { !$0.over }) { self.build() } } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); if superview == nil { timer?.invalidate() } }
  func about(_ c: Card) -> Bool { cards.contains { $0.id == c.id } }
  /// Nothing is pressed twice while the first press is at work.
  func wait(_ on: Bool) { waiting = on; build() }
  func build() {
    cards = manager.racers(id); guard !cards.isEmpty, bounds.width > 0 else { return }; words = []; pics = []; dots = []; tiles = []; let had = buttons.firstIndex { window?.firstResponder === $0 }; buttons.forEach { $0.removeFromSuperview() }; buttons = []
    let n = CGFloat(cards.count), w = min(bounds.width - 48, max(520, n * 300 + 40)), one = ((w - 40 - 12 * (n - 1)) / n).rounded(.down), ask = T.str(cards[0].name, T.ui(), T.dim, line: 20, wrap: true), ah = min(40, T.size(ask, w - 90).height)
    let cubs = manager.store.settings.showsCubs, nest: CGFloat = cubs ? 50 : 0; var high: CGFloat = 0; let live = cards.contains { $0.state == .done && !$0.files.isEmpty }
    func column(_ c: Card, _ X: CGFloat) {
      let L = X + 14, W = one - 28; var y: CGFloat = 14 + 46 + ah + 14; let (tone, word) = c.look
      func put(_ s: NSAttributedString, _ h: CGFloat, max: CGFloat = 1e4, x: CGFloat = 0) { let t = min(max, h == 0 ? T.size(s, W - x).height : h); words.append((s, NSRect(x: L + x, y: y, width: W - x, height: t))); y += t }
      if cubs { let f = faces[c.id] ?? { let f = CubView(40); f.enabled = false; f.setAccessibilityElement(false); addSubview(f); faces[c.id] = f; return f }(); f.setFrameOrigin(NSPoint(x: L, y: y + 3)); f.cub.show(c.face, c.pose, dot: c.look.0, seed: c.id) } // Its place in the window follows below.
      if let i = T.logo(c.model, 16) { pics.append((i, L + nest, y + 2)) }; put(T.str(c.model.name, T.ui(14, medium: true), T.text), 20, x: nest + 24); y += cubs ? 2 : 6; if !cubs { dots.append((tone, NSRect(x: L + 1, y: y + 7, width: 6, height: 6))) }; put(T.str(word, T.ui(), c.over ? tone == T.gray ? T.dim : tone : T.dim), 20, x: cubs ? nest : 16); y += 14
      let plus = NSMutableAttributedString(attributedString: T.str("+\(c.added)", T.mono(18), c.files.isEmpty ? T.quiet : T.green, line: 26)); plus.append(T.str("  −\(c.gone)", T.mono(18), c.files.isEmpty ? T.quiet : T.red, line: 26)); if c.kind != .explain { put(plus, 26); y += 2 }
      put(T.str([c.kind == .explain ? "" : c.files.count == 1 ? "1 file" : "\(c.files.count) files", (c.usage?.total ?? 0) > 0 ? "\(tokens(c.usage!.total)) tokens" : "", c.time].filter { !$0.isEmpty }.joined(separator: "   "), T.ui(12), T.dim), 18); y += 10
      /// What Irbis ran itself, never what the model says about it.
      func ran(_ ok: Bool?, _ s: String) { if let i = T.icon(ok == nil ? "circle-question-mark" : ok! ? "check" : "x", ok == nil ? T.gray : ok! ? T.green : T.red, 14) { pics.append((i, L, y + 3)) }; put(T.str(s, ok == nil ? T.ui(12) : T.mono(12), T.dim), 20, x: 22) }
      if let p = c.proof, let a = p.after { ran(p.state == .fixed, "\(p.command)  Exit \(p.before?.exitCode ?? 1) → \(a.exitCode)") }
      if c.checks.status == .passed || c.checks.status == .failed, let k = c.checks.command, k != c.proof?.command { ran(c.checks.status == .passed, k) } else if c.over, c.proof?.after == nil, c.kind != .explain, c.state != .failed { ran(nil, "Nothing was run") }
      if c.state == .working || c.state == .queued { put(T.str(c.state == .queued ? "Waits in line" : c.action ?? "Working", T.ui(12), T.dim), 20) } else if let a = c.ask { put(T.str(a.command.isEmpty ? a.reason ?? "It has a question" : a.command, T.ui(12), T.yellow, line: 16, wrap: true), 0, max: 48) }
      if let f = c.failure { put(T.str(f.message, T.ui(12), T.dim, line: 16, wrap: true), 0, max: 80) }
      if c.over, let s = c.answer ?? c.summary { y += 8; put(Head.rich(s), 0, max: c.kind == .explain ? 240 : 100) }
      if !c.files.isEmpty { y += 10; for f in c.files.prefix(5) { if let i = T.icon(FileIcon.name(f.path), T.gray, 14) { pics.append((i, L, y + 3)) }; put(T.str((f.path as NSString).lastPathComponent, T.ui(12), T.dim), 20, x: 22) }; if c.files.count > 5 { put(T.str("and \(c.files.count - 5) more", T.ui(12), T.quiet), 20, x: 22) } }
      high = max(high, y)
    }
    for (i, c) in cards.enumerated() { column(c, 20 + CGFloat(i) * (one + 12)) }; let top = 14 + 46 + ah, foot = high + 14, h = min(bounds.height - 88, foot + 40 + 14 + 34); box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: max(48, ((bounds.height - h) / 2)).rounded(), width: w, height: h); let low = h - 34 - 14 - 40; for f in faces.values { f.setFrameOrigin(NSPoint(x: box.minX + f.frame.minX, y: box.minY + f.frame.minY)) }
    for (i, c) in cards.enumerated() {
      let X = 20 + CGFloat(i) * (one + 12); tiles.append((NSRect(x: X, y: top, width: one, height: low + 40 + 2 - top), c.standing == 2)); var bx = X + 10
      let can = c.state == .done && !c.files.isEmpty && c.conflicts == nil, l = (can ? [Button("Keep this one", c.standing == 2 || !cards.contains { $0.standing == 2 } ? .main : .plain) { [unowned self] in keep(c.id) }] : []) + [Button(c.over ? "Look closer" : "Follow it") { [unowned self] in open(c.id) }]
      for b in l { let s = b.wanted; if bx > X + 10, bx + s.width > X + one - 6 { break }; b.frame = NSRect(x: box.minX + bx, y: box.minY + low + 4, width: min(s.width, one - 16), height: 28); b.enabled = !waiting; b.setAccessibilityLabel("\(b.title), \(c.model.name)"); addSubview(b); buttons.append(b); bx += s.width + 4 }
    }
    words.append((T.str("Race", T.ui(15, medium: true), T.text), NSRect(x: 20, y: 15, width: 200, height: 22))); words.append((ask, NSRect(x: 20, y: 42, width: w - 90, height: ah))); x.frame = NSRect(x: box.maxX - 40, y: box.minY + 14, width: 26, height: 24)
    words.append((T.str(live ? "Keeping one tosses the others. Those can come back for 7 days." : cards.allSatisfy(\.over) ? "None of them is waiting to be kept." : "They started from the same files.", T.ui(12), T.dim), NSRect(x: 20, y: h - 27, width: w - 40, height: 18)))
    if let had, buttons.indices.contains(had) { window?.makeFirstResponder(buttons[had]) }; needsDisplay = true
  }
  override func setFrameSize(_ n: NSSize) { let o = frame.size; super.setFrameSize(n); if n != o { build() } }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke()
    for (r, good) in tiles { let r = r.offsetBy(dx: box.minX, dy: box.minY); T.white(good ? 0.07 : 0.04).setFill(); r.round(8).fill(); if good { Head.mark(r) } }
    for (c, r) in dots { c.setFill(); NSBezierPath(ovalIn: r.offsetBy(dx: box.minX, dy: box.minY)).fill() }; for (i, a, b) in pics { i.at(box.minX + a, box.minY + b) }; for (s, r) in words { T.draw(s, r.offsetBy(dx: box.minX, dy: box.minY)) }
  }
  override var acceptsFirstResponder: Bool { true }; override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { close() } }; override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func accessibilityChildren() -> [Any]? { words.map { (s, r) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); let r = r.offsetBy(dx: box.minX, dy: box.minY); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews }
  var state: [String: Any] { ["words": words.map(\.0.string), "proven": tiles.filter(\.1).count, "buttons": buttons.compactMap { $0.accessibilityLabel() }] }
}
extension Shell {
  func compare(_ id: String) {
    guard racing == nil, !manager.racers(id).isEmpty else { return }; closePalette(); closePoint(); let v = RaceSheet(id, manager); v.frame = bounds; racing = v; v.close = { [unowned self] in closeRace() }; v.open = { [unowned self] in closeRace(); open(.agent($0)) }
    v.keep = { [unowned self, weak v] i in v?.wait(true); Task { let said = await winner(i); v?.wait(false); if said { closeRace(); if details.what?.card.map({ manager.card($0)?.group == .settled }) == true { closeDetails() } } } }; addSubview(v); v.build(); v.appear(); window?.makeFirstResponder(v)
  }
  /// True when it was kept.
  func winner(_ id: String) async -> Bool {
    do { let r = try await manager.win(id); if let c = r.conflict { say("Not kept. You changed \(c.prefix(2).joined(separator: ", ")) since the race began", bad: true); return false }; say(r.tossed == 0 ? "Kept. The changes are in your folder, not staged." : "Kept. The other\(r.tossed == 1 ? " one is" : " \(r.tossed) are") tossed, and can come back for 7 days."); return true } catch { say("\(error)", bad: true); return false }
  }
  func closeRace() { guard let v = racing else { return }; racing = nil; v.removeFromSuperview(); focusTerm() }
}
