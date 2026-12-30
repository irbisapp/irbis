import AppKit
import IrbisCore

extension Limits.Tone { var color: NSColor { switch self { case .ok: return T.text; case .warn: return T.orange; case .high, .reached: return T.red } } }
func percent(_ u: Double?) -> String? { u.map(Limits.percent) }
/// When something starts over: how long, and the clock time or day.
func resets(_ at: Double, _ now: Double) -> String { let d = Date(timeIntervalSince1970: at), f = DateFormatter(); f.dateFormat = at - now < 86400 ? "HH:mm" : "EEEE HH:mm"; f.locale = Locale(identifier: "en_US"); let s = at - now; return "\(s >= 86400 ? "\(Int(s / 86400))d \(Int(s / 3600) % 24)h" : span(s)), \(f.string(from: d))" }
extension Hold {
  var why: String { let now = Date().timeIntervalSince1970, r = resetsAt.map { ". Resets in \(resets($0, now))" } ?? ""; return reached ? "Claude's \(name) is reached\(r)" : "Claude's \(name) is \(percent(used) ?? "almost") used, so new agents start one at a time\(r)" }
}
extension Limits.Row {
  var words: String { over ? "has reset" : tone == .reached ? "reached" : "\(percent(used) ?? "unknown") used" }
}

/// The logos of the agents you have, in the top bar. A click opens what that agent used. Bars are only there when you turned them on.
final class Meter: Pane {
  struct Agent: Equatable { var id: String, name: String, rows: [Limits.Row] = [], old = false }
  /// Looks at the agents and their limits again, once a minute too, because old numbers fade and passed ones go away.
  var feed: () -> (agents: [Agent], bars: Bool) = { ([], false) }, go: (String?) -> Void = { _ in }, resized: () -> Void = {}
  private var now: (agents: [Agent], bars: Bool)?, marks: [Mark] = [], right: CGFloat = 0, timer: Timer?
  /// More would crowd the bar. The panel has them all.
  static let most = 8
  override init() { super.init(); let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }; t.tolerance = 10; RunLoop.main.add(t, forMode: .common); timer = t }
  required init?(coder: NSCoder) { fatalError() }
  deinit { timer?.invalidate() }
  var words: String { marks.compactMap { $0.accessibilityLabel() }.joined(separator: "\n") }; var ids: [String] { marks.compactMap(\.agent?.id) }
  func tick() {
    let n = feed(); if let now, now == n { return }; now = n; marks.forEach { $0.removeFromSuperview() }
    marks = n.agents.isEmpty ? [Mark(nil, bars: false)] : n.agents.prefix(Self.most).map { Mark($0, bars: n.bars) }; for m in marks { m.go = { [weak self, weak m] in self?.go(m?.agent?.id) }; addSubview(m) }; put(right: right); resized()
  }
  func put(right x: CGFloat) {
    right = x; let w = marks.reduce(0) { $0 + $1.wide }, f = NSRect(x: x - w, y: 7, width: w, height: 26); if frame != f { frame = f }; var at: CGFloat = 0; for m in marks { m.frame = NSRect(x: at, y: 0, width: m.wide, height: 26); at += m.wide }
  }
}
/// One agent in the top bar. A red dot says that a limit is almost used up.
private final class Mark: Button {
  let agent: Meter.Agent?; private let bars: [Limits.Row]; let wide: CGFloat
  init(_ a: Meter.Agent?, bars on: Bool) {
    agent = a; let l = a?.rows ?? []; bars = on && l.contains { !$0.over } ? l : []; wide = bars.isEmpty ? 28 : 24 + bars.reduce(0) { $0 + Self.wide($1.name) + 48 + Self.wide(Self.words($1)) }
    super.init("", .ghost) {}; let n = a.map { "\($0.name) usage" } ?? "Usage"; Shortcuts.tip(self, n, "Usage"); setAccessibilityLabel(n + (l.isEmpty ? "" : ". " + l.map { "\($0.long) \($0.words)" }.joined(separator: ", ")))
  }
  required init?(coder: NSCoder) { fatalError() }
  private static func words(_ r: Limits.Row) -> String { r.over ? "–" : percent(r.used) ?? "Full" }
  private static func wide(_ s: String) -> CGFloat { T.str(s, T.ui(11), T.dim, line: 18).size().width.rounded(.up) + 1 }
  override func draw(_ d: NSRect) {
    let over = over || window?.firstResponder === self; if over || down { T.hover.setFill(); bounds.insetBy(dx: 1, dy: 0).round(6).fill() }; guard let a = agent else { T.icon("gauge", over ? T.text : T.dim)?.at(6, 5); return }
    T.tool(a.id, 16, over ? T.text : T.gray)?.at(6, 5); if bars.isEmpty, !a.old, a.rows.contains(where: { $0.tone >= .high }) { T.red.setFill(); NSBezierPath(ovalIn: NSRect(x: 20, y: 3, width: 5, height: 5)).fill() }; var x: CGFloat = 30
    for r in bars { let ink = a.old || r.over ? T.quiet : r.tone.color
      func put(_ s: String, _ c: NSColor) { let t = T.str(s, T.ui(11), c, line: 18), w = Self.wide(s); T.draw(t, NSRect(x: x, y: 4, width: w, height: 18)); x += w }
      put(r.name, T.dim); x += 5; T.white(0.16).setFill(); NSRect(x: x, y: 11.5, width: 28, height: 3).round(1.5).fill(); if let u = r.tone == .reached ? 1 : r.used, u > 0 { ink.setFill(); NSRect(x: x, y: 11.5, width: max(3, 28 * min(1, u)), height: 3).round(1.5).fill() }
      x += 33; put(Self.words(r), ink); x += 10 }
  }
}
extension T {
  /// The logo of an agent's own tool.
  static func tool(_ id: String, _ w: CGFloat = 16, _ c: NSColor = text) -> NSImage? { agent(Guest.logo(id), w, c) ?? icon("bot", c, w) }
}

/// Every agent you have, one below the other. The chosen one is open, with its limits, what it used, and what it does now. A click outside or Escape closes it.
final class UsagePanel: Pane {
  private unowned let sh: Shell; private var store: Store { sh.store }; private var timer: Timer?, box = NSRect.zero, y: CGFloat = 0, shown = ""; private(set) var chosen: String?
  private let scroll = NSScrollView(), page = Sheet(); private var heads: [Head] = []; var close: () -> Void = {}
  private(set) lazy var saver = Button("") { [unowned self] in sh.change { $0.saver.toggle() }; build() }; private lazy var bars = Button("") { [unowned self] in sh.change { $0.bars.toggle() }; build() }
  /// Reading the limits from your own Claude Code sessions as well.
  private lazy var link = Button("") { [unowned self] in _ = sh.join(!sh.line.on); build() }
  static let wide: CGFloat = 372
  init(_ s: Shell, _ id: String?) {
    sh = s; super.init(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = page; addSubview(scroll); [link, bars, saver].forEach(page.addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Usage"); pick(id ?? s.base.agents.first?.id)
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.build() } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToSuperview() { if superview == nil { timer?.invalidate(); timer = nil } else { build() } }
  override var acceptsFirstResponder: Bool { true }
  func pick(_ id: String?) { chosen = id; if let id { sh.base.look(id) }; if superview != nil { build() } }
  private func step(_ n: Int) { let l = sh.base.agents.map(\.id); guard !l.isEmpty else { return }; pick(l[((l.firstIndex(of: chosen ?? "") ?? (n > 0 ? -1 : l.count)) + n + l.count) % l.count]) }
  var text: String { page.parts.map(\.0.string).joined(separator: "\n") }

  func build() {
    let now = Date().timeIntervalSince1970, W = Self.wide, R = W - 16, list = sh.base.agents; page.parts = []; page.bars = []; page.rules = []; y = 8
    func line(_ s: String, _ c: NSColor = T.dim, _ size: CGFloat = 12, right: String? = nil, _ rc: NSColor = T.dim, at L: CGFloat = 42) {
      var room = R - L; if let right { let t = T.str(right, T.ui(size), rc), tw = t.size().width.rounded(.up) + 1; page.parts.append((t, NSRect(x: R - tw, y: y, width: tw, height: 20))); room -= tw + 10 }; page.parts.append((T.str(s, T.ui(size), c), NSRect(x: L, y: y, width: room, height: 20))); y += 20 }
    func choice(_ b: Button, _ title: String, _ on: Bool, _ head: String, _ text: String, at L: CGFloat = 16) {
      b.title = title; b.on = !on; b.isHidden = false; let s = b.wanted, at = NSRect(x: R - s.width, y: y + 5, width: s.width, height: 28); if b.frame != at { b.frame = at }; let w = R - L - s.width - 14, t = T.str(text, T.ui(12), T.dim, line: 16, wrap: true), h = T.size(t, w).height
      page.parts.append((T.str(head, T.ui(13), T.text), NSRect(x: L, y: y, width: w, height: 20))); page.parts.append((t, NSRect(x: L, y: y + 20, width: w, height: h + 2))); y += max(38, 20 + h) + 12 }
    if list.isEmpty { y += 6; line("No agent is ready yet", T.text, 13, at: 16); line(store.tools.isEmpty ? "Looking for the agents on this Mac." : "Sign in to one, or add it in Settings, Agents.", at: 16); y += 8 }
    while heads.count > list.count { heads.removeLast().removeFromSuperview() }; while heads.count < list.count { let h = Head(); heads.append(h); page.addSubview(h) }; link.isHidden = true
    for (a, h) in zip(list, heads) {
      let open = a.id == chosen, use = sh.base.use(a.id); h.go = { [unowned self] in pick(open ? nil : a.id) }; let worst = a.rows.filter { !$0.over }.max { ($0.tone, $0.used ?? 0) < ($1.tone, $1.used ?? 0) }
      h.show(a, open, use.working > 0 ? "\(use.working) working" : worst.map { "\($0.name) \($0.tone == .reached ? "reached" : percent($0.used) ?? "")" } ?? "", worst.map { !a.old && $0.tone > .ok && use.working == 0 ? $0.tone.color : T.dim } ?? T.dim); h.frame = NSRect(x: 6, y: y, width: W - 12, height: 34); y += 34; guard open else { continue }; y += 2
      for r in a.rows { line(r.long, T.text, right: r.over ? "Has reset" : r.tone == .reached ? "Reached" : percent(r.used).map { "\($0) used" }, r.over ? T.dim : r.tone.color); page.bars.append((NSRect(x: 42, y: y + 3, width: R - 42, height: 4), r.over ? 0 : r.tone == .reached ? 1 : r.used ?? 0, r.tone.color)); y += 12
        line(r.over ? "A new number comes with its next answer" : r.resetsAt.map { "Resets in \(resets($0, now))" } ?? "Reset time not reported"); y += 6 }
      if a.rows.isEmpty { line(sh.base.noLimits(a)); y += 6 }
      if let p = sh.base.plan(a.id) { line("Plan", right: p, T.text) }; for f in store.reports[a.id]?.facts ?? [] { line(f.name, right: f.value, T.text) }
      if use.open > 0 { line("In your terminals now", right: "\(use.open) open" + (use.busy > 0 ? ", \(use.busy) working" : ""), T.text) }
      if use.count > 0 { line("Started here, last 7 days", right: use.count == 1 ? "1 agent" : "\(use.count) agents", T.text); if use.tokens > 0 { line("What they used", right: "\(tokens(use.tokens)) tokens" + (use.cost > 0 ? ", \(money(use.cost))" : ""), T.text) } }
      for c in use.last { line(c.name, T.quiet, right: ["\(tokens(c.usage!.total)) tokens", c.time].filter { !$0.isEmpty }.joined(separator: "  "), T.quiet) }
      if use.cost > 0 { line("Costs are Claude's own estimates, at pay-per-use prices.", T.quiet, 11) }
      if let at = sh.base.stamp(a.id) { let s = now - at; line(s < 60 ? "Updated just now" : "Updated \(s < 3600 ? "\(Int(s / 60))m" : s < 86400 ? "\(Int(s / 3600))h" : "\(Int(s / 86400))d") ago", T.quiet, 11) }
      if Base.claude(a.id) { y += 6; let on = sh.line.on; choice(link, on ? "Disconnect" : "Connect", on, on ? "Your terminals are connected" : "Your terminals", on ? "Limits also come from Claude Code in any terminal." : "Also read limits from Claude Code's status line. It will look the same.", at: 42) } else { y += 10 }
    }
    page.rules.append(y + 4); y += 16; let s = store.settings
    choice(bars, s.bars ? "Hide" : "Show", s.bars, "Limits in the top bar", "Small bars next to the logos that have a limit."); choice(saver, s.saver ? "Turn off" : "Turn on", s.saver, "Saver mode" + (s.saver ? " is on" : ""), "2 agents at once, smaller budgets, and a lighter model for simple tasks."); y += 2
    let to = NSRect(x: bounds.width - W - 8, y: 42, width: W, height: min(y, max(120, bounds.height - 54))); if page.frame.size != NSSize(width: W, height: y) { page.setFrameSize(NSSize(width: W, height: y)) }
    if box != to { box = to; scroll.frame = to.insetBy(dx: 1, dy: 1); needsDisplay = true }; let all = text + "\(page.bars.map(\.1))\(T.light)"; if all != shown { shown = all; page.needsDisplay = true }
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if superview != nil { build() } }
  override func draw(_ d: NSRect) { let r = box.insetBy(dx: 0.5, dy: 0.5).round(10); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke() }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { close() } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 53: close(); case 125: step(1); case 126: step(-1); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? {
    heads + page.parts.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(), f = page.convert(r, to: self); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(NSRect(x: f.minX, y: bounds.height - f.maxY, width: f.width, height: f.height)); return e } + [link, bars, saver].filter { !$0.isHidden }
  }

  /// What lies on the panel: text, bars and thin lines.
  private final class Sheet: Pane {
    var parts: [(NSAttributedString, NSRect)] = [], bars: [(NSRect, Double, NSColor)] = [], rules: [CGFloat] = []
    override func draw(_ d: NSRect) {
      for (b, u, c) in bars { T.white(0.12).setFill(); b.round(2).fill(); if u > 0 { c.setFill(); NSRect(x: b.minX, y: b.minY, width: max(4, b.width * min(1, u)), height: b.height).round(2).fill() } }
      T.line.setFill(); for y in rules { NSRect(x: 16, y: y, width: bounds.width - 32, height: 1).fill() }; for (s, r) in parts { T.draw(s, r) }
    }
  }
  /// The line of one agent: its logo, its name, and the one thing worth knowing while it is closed.
  private final class Head: Button {
    private var agent = "", open = false, note = "", ink = NSColor.gray
    init() { super.init("", .row) {} }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ a: Meter.Agent, _ o: Bool, _ n: String, _ c: NSColor) { title = a.name; setAccessibilityLabel(a.name + (n.isEmpty ? "" : ", \(n)")); setAccessibilityExpanded(o); if agent != a.id || open != o || note != n || ink != c { agent = a.id; open = o; note = n; ink = c; needsDisplay = true } }
    override func draw(_ d: NSRect) {
      if over || down || window?.firstResponder === self { (down ? T.white(0.12) : T.white(0.06)).setFill(); bounds.insetBy(dx: 0, dy: 1).round(7).fill() }; T.tool(agent)?.at(10, 9); T.draw(T.str(title, T.ui(13, medium: open), T.text), NSRect(x: 36, y: 7, width: bounds.width - 150, height: 20))
      T.icon(open ? "chevron-down" : "chevron-right", over ? T.text : T.quiet, 14)?.at(bounds.width - 24, 10); if !open, !note.isEmpty { let t = T.str(note, T.ui(12), ink), w = t.size().width.rounded(.up) + 1; T.draw(t, NSRect(x: bounds.width - 32 - w, y: 7, width: w, height: 20)) }
    }
  }
}
