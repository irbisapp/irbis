import AppKit
import NoktoCore

extension Limits.Tone { var color: NSColor { switch self { case .ok: return T.text; case .warn: return T.orange; case .high, .reached: return T.red } } }
func percent(_ u: Double?) -> String? { u.map(Limits.percent) }
/// "1.2M", "340k", "80"
func tokens(_ n: Int) -> String { n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6) : n >= 1000 ? "\(n / 1000)k" : "\(n)" }
/// When something starts over: how long, and the clock time or day.
func resets(_ at: Double, _ now: Double) -> String { let d = Date(timeIntervalSince1970: at), f = DateFormatter(); f.dateFormat = at - now < 86400 ? "HH:mm" : "EEEE HH:mm"; f.locale = Locale(identifier: "en_US"); let s = at - now; return "\(s >= 86400 ? "\(Int(s / 86400))d \(Int(s / 3600) % 24)h" : span(s)), \(f.string(from: d))" }
extension Hold {
  var why: String { let now = Date().timeIntervalSince1970, r = resetsAt.map { ". Resets in \(resets($0, now))" } ?? ""; return reached ? "Claude's \(name) is reached\(r)" : "Claude's \(name) is \(percent(used) ?? "almost") used, so new agents start one at a time\(r)" }
}

/// Claude's two limits in the top bar. Nothing is shown that Claude did not report: until then it is only the logo, next to the panel buttons.
final class Meter: Pane {
  var limits: Limits? { didSet { if limits != oldValue { tick() } } }; var go: () -> Void = {}; private var over = false, shown = "", timer: Timer?
  /// 0 is only the logo, 1 is both bars. In between it opens to the left.
  private(set) var open: CGFloat = 0; private var opening: Timer?, right: CGFloat = 0, full: CGFloat = 30
  var resized: () -> Void = {}
  func put(right x: CGFloat) { right = x; let w = 30 + (full - 30) * open, f = NSRect(x: x - w, y: 7, width: w, height: 26); if frame != f { frame = f; needsDisplay = true } }
  private func turn(_ on: Bool) {
    opening?.invalidate(); opening = nil; let to: CGFloat = on ? 1 : 0; guard open != to else { return }; guard !T.still, window != nil, !isHidden else { open = to; put(right: right); return resized() }
    let from = open, t0 = CACurrentMediaTime(), t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in MainActor.assumeIsolated { guard let self else { return t.invalidate() }; let k = min(1, (CACurrentMediaTime() - t0) / 0.25), e = 1 - pow(1 - k, 3); self.open = from + (to - from) * e; self.put(right: self.right); self.needsDisplay = true; if k == 1 { t.invalidate(); self.opening = nil; self.resized() } } }
    RunLoop.main.add(t, forMode: .common); opening = t
  }
  /// Nothing, when there is no number that still holds.
  private var live: [Limits.Row] { let r = limits?.rows(now) ?? []; return r.contains { !$0.over } ? r : [] }
  private func words(_ r: Limits.Row) -> String { r.over ? "–" : percent(r.used) ?? "Full" }
  private func wide(_ s: String) -> CGFloat { T.str(s, T.ui(11), T.dim, line: 18).size().width.rounded(.up) + 1 }
  override init() { super.init(); setAccessibilityElement(true); setAccessibilityRole(.button); toolTip = "Usage  ⌘U"; tick() }
  required init?(coder: NSCoder) { fatalError() }
  private var now: Double { Date().timeIntervalSince1970 }
  /// Old numbers fade and passed ones go away, so it looks again once a minute while there is something to show.
  func tick() {
    let rows = limits?.rows(now) ?? [], s = "\(rows)\(limits?.stale(now) ?? false)"; if s != shown || limits == nil { shown = s; needsDisplay = true; let l = live; if !l.isEmpty { full = 20 + l.reduce(0) { $0 + wide($1.name) + 48 + wide(words($1)) }; put(right: right) }; if open == 1, !l.isEmpty { resized() }; turn(!l.isEmpty) }
    setAccessibilityLabel(rows.isEmpty ? "Claude usage, not reported yet" : "Claude usage. " + rows.map { "\($0.long) " + ($0.over ? "has reset" : $0.tone == .reached ? "reached" : "\(percent($0.used) ?? "unknown") used") }.joined(separator: ", "))
    if limits == nil { timer?.invalidate(); timer = nil } else if timer == nil { let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }; t.tolerance = 10; RunLoop.main.add(t, forMode: .common); timer = t }
  }
  override func draw(_ d: NSRect) {
    if over { T.hover.setFill(); bounds.round(6).fill() }; T.logo(.claude, 14)?.at(8, 6); let rows = live, old = limits?.stale(now) ?? false; var x: CGFloat = 30; guard open > 0 else { return }; NSGraphicsContext.current?.cgContext.setAlpha(open)
    for r in rows { let ink = old || r.over ? T.quiet : r.tone.color
      func put(_ s: String, _ c: NSColor) { let t = T.str(s, T.ui(11), c, line: 18), w = t.size().width.rounded(.up) + 1; T.draw(t, NSRect(x: x, y: 4, width: w, height: 18)); x += w }
      put(r.name, T.dim); x += 5; T.white(0.16).setFill(); NSRect(x: x, y: 11.5, width: 28, height: 3).round(1.5).fill(); if let u = r.tone == .reached ? 1 : r.used, u > 0 { ink.setFill(); NSRect(x: x, y: 11.5, width: max(3, 28 * min(1, u)), height: 3).round(1.5).fill() }
      x += 33; put(words(r), ink); x += 10 }
  }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { guard !covered else { return }; over = true; needsDisplay = true }; override func mouseExited(with e: NSEvent) { over = false; needsDisplay = true }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { go() } }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }; override func accessibilityPerformPress() -> Bool { go(); return true }
}

/// Both limits with their countdowns, what each agent used, and Saver mode. A click outside or Escape closes it.
final class UsagePanel: Pane {
  private let store: Store, cards: () -> [Card]; private var timer: Timer?, box = NSRect.zero, parts: [(NSAttributedString, NSRect)] = [], bars: [(NSRect, Double, NSColor)] = []; var close: () -> Void = {}
  private(set) lazy var saver = Button("") { [unowned self] in flip() }; var turn: (Bool) -> Void = { _ in }
  /// Reading the limits from your own Claude Code sessions as well. Returns what is on now.
  private(set) lazy var link = Button("") { [unowned self] in linked = join(!linked); build() }; private var linked: Bool, join: (Bool) -> Bool
  init(_ s: Store, linked l: Bool, join j: @escaping (Bool) -> Bool, _ c: @escaping () -> [Card]) { store = s; cards = c; linked = l; join = j; super.init(); addSubview(link); addSubview(saver); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Usage")
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.build() } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToSuperview() { if superview == nil { timer?.invalidate(); timer = nil } else { build() } }
  override var acceptsFirstResponder: Bool { true }
  private func flip() { turn(!store.settings.saver); build() }
  var text: String { parts.map(\.0.string).joined(separator: "\n") }
  func build() {
    let now = Date().timeIntervalSince1970, W: CGFloat = 360, was = text, had = box; box = NSRect(x: bounds.width - W - 8, y: 42, width: W, height: 0); parts = []; bars = []; let L = box.minX + 16, w = W - 32; var y = box.minY + 14
    func line(_ s: String, _ c: NSColor = T.dim, _ size: CGFloat = 12, right: String? = nil, _ rc: NSColor = T.dim) {
      var room = w; if let right { let t = T.str(right, T.ui(size), rc), tw = t.size().width.rounded(.up) + 1; parts.append((t, NSRect(x: L + w - tw, y: y, width: tw, height: 20))); room -= tw + 10 }; parts.append((T.str(s, T.ui(size), c), NSRect(x: L, y: y, width: room, height: 20))); y += 20 }
    let l = store.limits, rows = l?.rows(now) ?? []; line("Claude usage", T.text, 13, right: l.map { let s = now - $0.at; return s < 60 ? "Updated just now" : "Updated \(s < 3600 ? "\(Int(s / 60))m" : s < 86400 ? "\(Int(s / 3600))h" : "\(Int(s / 86400))d") ago" })
    if rows.isEmpty { y += 4; line("Limits not available yet."); line(linked ? "They come with Claude's next answer." : "Claude reports them while an agent runs.") }
    for r in rows { y += 8; line(r.long, T.text, right: r.over ? "Has reset" : r.tone == .reached ? "Reached" : percent(r.used).map { "\($0) used" }, r.over ? T.dim : r.tone.color); bars.append((NSRect(x: L, y: y + 3, width: w, height: 4), r.over ? 0 : r.tone == .reached ? 1 : r.used ?? 0, r.tone.color)); y += 12
      line(r.over ? "A new number comes with the next agent" : r.resetsAt.map { "Resets in \(resets($0, now))" } ?? "Reset time not reported") }
    let used = cards().filter { ($0.usage?.total ?? 0) > 0 }.sorted { ($0.startedAt ?? 0) > ($1.startedAt ?? 0) }
    if !used.isEmpty { y += 12; line("Agents", T.text, 13); y += 2
      for c in used.prefix(6) { line(c.name, T.dim, right: ["\(tokens(c.usage!.total)) tokens", c.time, c.usage!.cost.map { $0 > 0 && $0 < 0.01 ? "<$0.01" : String(format: "$%.2f", $0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ")) }
      if used.count > 6 { line("and \(used.count - 6) more", T.quiet) }; if used.contains(where: { $0.usage?.cost != nil }) { line("Costs are Claude's own estimates, at pay-per-use prices.", T.quiet, 11) } }
    func choice(_ b: Button, _ title: String, _ on: Bool, _ head: String, _ text: String) {
      y += 12; b.title = title; b.on = !on; let s = b.wanted, at = NSRect(x: L + w - s.width, y: y + 6, width: s.width, height: 28); if b.frame != at { b.frame = at }; let top = y
      line(head, T.text, 13); parts.append((T.str(text, T.ui(12), T.dim, line: 16, wrap: true), NSRect(x: L, y: y, width: w - s.width - 16, height: 34))); y = top + 54 }
    choice(link, linked ? "Disconnect" : "Connect", linked, linked ? "Your terminals are connected" : "Your terminals", linked ? "Limits also come from Claude Code in any terminal." : "Also read limits from Claude Code's status line. It will look the same.")
    let on = store.settings.saver; choice(saver, on ? "Turn off" : "Turn on", on, "Saver mode" + (on ? " is on" : ""), "2 agents at once, smaller budgets, and a lighter model for simple tasks"); y += 14
    box.size.height = y - box.minY; if text != was || box != had { needsDisplay = true }
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); build() }
  override func draw(_ d: NSRect) { let r = box.insetBy(dx: 0.5, dy: 0.5).round(10); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke(); for (b, u, c) in bars { T.white(0.12).setFill(); b.round(2).fill(); if u > 0 { c.setFill(); NSRect(x: b.minX, y: b.minY, width: max(4, b.width * min(1, u)), height: b.height).round(2).fill() } }; for (s, r) in parts { T.draw(s, r) } }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { close() } }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { parts.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + [link, saver] }
}
