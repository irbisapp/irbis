import AppKit
import IrbisCore

/// The first thing you see: a new terminal, a project, or one you had open before. The brackets mark what Return opens.
final class Welcome: Pane {
  struct Recent: Equatable { var path: String, news: String, calls: Bool }
  var open: (String?) -> Void = { _ in }, terminal: () -> Void = {}, server: () -> Void = {}, back: () -> Void = {}
  /// Something this Mac still needs before agents can work, and what to do about it.
  var need: (text: String, fix: String, go: () -> Void)? { didSet { fixer?.removeFromSuperview(); fixer = need.map { n in let b = Button(n.fix, go: n.go); b.on = true; addSubview(b); return b }; place() } }; private var fixer: Button?
  var recents: [Recent] = [] { didSet { if recents != oldValue { build() } } }
  /// The logos of the agents that can start now, and one line about them.
  var agents: (logos: [NSImage], text: String) = ([], "") { didSet { needsDisplay = true } }
  /// What was open when you quit. One click brings all of it back.
  var past: String? { didSet { if past != oldValue { resume?.removeFromSuperview(); resume = past.map { p in let c = Choice("Reopen last session", p, icon: "history") { [weak self] in self?.again() }; addSubview(c); return c }; place(); if !isHiddenOrHasHiddenAncestor, window?.firstResponder === window || resume != nil && rows.first?.lit == true { focus() } } } }; var again: () -> Void = {}; private var resume: Choice?
  private var tiles: [Choice] = [], rows: [Choice] = [], top: CGFloat = 0, head: CGFloat = 0; private var all: [Choice] { tiles + (resume.map { [$0] } ?? []) + rows }
  /// This screen has no dark ground of its own, so what is quiet elsewhere is a little brighter here.
  static let soft = T.white(0.74), wide: CGFloat = 560; var titles: [String] { rows.compactMap { $0.accessibilityLabel() } }
  override init() {
    super.init(); tiles = [Choice("New terminal", "In your home folder", icon: "square-terminal", short: "New Tab", tile: true) { [weak self] in self?.terminal() }, Choice("Open a project", "Any folder on this Mac", icon: "folder-open", short: "Open a Project", tile: true) { [weak self] in self?.open(nil) }, Choice("Connect to a server", "Over ssh", icon: "server", short: "Connect to a Server", tile: true) { [weak self] in self?.server() }]
    tiles.forEach(addSubview); registerForDraggedTypes([.fileURL])
  }
  required init?(coder: NSCoder) { fatalError() }

  private func build() {
    let at = all.firstIndex { $0.lit }; rows.forEach { $0.removeFromSuperview() }
    rows = recents.prefix(6).map { r in let c = Choice(Shell.called(r.path), Shell.path(r.path), icon: Remote.name(r.path) == nil ? "folder" : "server", news: r.news, calls: r.calls) { [weak self] in self?.open(r.path) }; c.toolTip = r.path; addSubview(c); return c }
    place(); if let at, !isHiddenOrHasHiddenAncestor { window?.makeFirstResponder(all[min(at, all.count - 1)]) }
  }
  /// What the tour shows: the tiles, and the line about your agents.
  var starts: NSRect { tiles.dropFirst().reduce(tiles[0].frame) { $0.union($1.frame) } }
  var helpers: NSRect? { need == nil ? NSRect(x: (bounds.width - told) / 2 - 10, y: bounds.height - 54, width: told + 20, height: 32) : nil }; private var told: CGFloat { min(Self.wide, T.str(agents.text, T.ui(12), Self.soft).size().width.rounded(.up)) + CGFloat(min(8, agents.logos.count)) * 24 }
  private func place() {
    let w = min(Self.wide, bounds.width - 48), x = ((bounds.width - w) / 2).rounded(), list = (resume == nil ? 0 : 52) + (rows.isEmpty ? 0 : 60 + CGFloat(rows.count) * 40), foot: CGFloat = 96; top = max(16, ((bounds.height - foot - 216 - list) / 2).rounded()); var y = top + 112
    let n = CGFloat(tiles.count), one = ((w - 12 * (n - 1)) / n).rounded(.down); for (i, t) in tiles.enumerated() { t.frame = NSRect(x: x + CGFloat(i) * (one + 12), y: y, width: one, height: 104) }; y += 104; if let r = resume { r.frame = NSRect(x: x + 4, y: y + 12, width: w - 8, height: 40); y += 52 }; y += 28; head = y; y += 28
    for r in rows { r.frame = NSRect(x: x + 4, y: y, width: w - 8, height: 40); r.isHidden = y + 40 > bounds.height - foot; y += 40 }
    if let f = fixer { let s = f.wanted; f.frame = NSRect(x: (bounds.width - s.width) / 2, y: bounds.height - 56, width: s.width, height: 28) }; needsDisplay = true
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place() }
  /// What you had open last is one Return away. Without that, a new terminal is.
  func focus() { guard !isHiddenOrHasHiddenAncestor else { return }; window?.makeFirstResponder(resume ?? rows.first ?? tiles[0]) }
  override func draw(_ d: NSRect) {
    let w = Self.wide; T.wordmark(216)?.at((bounds.width - 216) / 2, top + 20 - 108); T.draw(T.str("Every click is an agent.", T.ui(15), Self.soft, line: 24, center: true), NSRect(x: 0, y: top + 56, width: bounds.width, height: 24))
    if let r = rows.first { T.draw(T.str("Recent", T.ui(12), Self.soft), NSRect(x: r.frame.minX + 12, y: head, width: 200, height: 20)) }
    if let n = need { T.draw(T.str(n.text, T.ui(), Self.soft, center: true), NSRect(x: 40, y: bounds.height - 84, width: bounds.width - 80, height: 20)); return }
    let l = agents.logos.prefix(8), t = T.str(agents.text, T.ui(12), Self.soft), tw = min(w, t.size().width.rounded(.up)), pics = CGFloat(l.count) * 24; var x = ((bounds.width - tw - pics - (l.isEmpty ? 0 : 4)) / 2).rounded(); let y = bounds.height - 48
    for i in l { i.at(x, y + 2); x += 24 }; T.draw(t, NSRect(x: x + (l.isEmpty ? 0 : 4), y: y, width: tw + 2, height: 20))
  }
  override func isAccessibilityElement() -> Bool { false }
  override var acceptsFirstResponder: Bool { true }

  // ---- keys ----

  override func keyDown(with e: NSEvent) {
    let i = all.firstIndex { $0.lit }, last = all.count - 1
    switch e.keyCode {
    case 53: back()
    case 125: go(i.map { $0 < tiles.count ? tiles.count : $0 + 1 } ?? 0)
    case 126: go(i.map { $0 <= tiles.count ? 0 : $0 - 1 } ?? last)
    case 123: if let i, i > 0, i < tiles.count { go(i - 1) }
    case 124: if let i, i < tiles.count - 1 { go(i + 1) }
    default: super.keyDown(with: e) }
  }
  private func go(_ i: Int) { if all.indices.contains(i), !all[i].isHidden { window?.makeFirstResponder(all[i]) } }

  // ---- a folder dropped on it ----

  private func dropped(_ s: NSDraggingInfo) -> String? { let u = (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first; return u.flatMap { $0.hasDirectoryPath ? $0.path : nil } }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { guard dropped(s) != nil else { return [] }; go(1); return .generic }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool { guard let p = dropped(s) else { return false }; open(p); return true }
}
/// One thing to open: a tile, or a row in the list. The mouse and the arrow keys move the same mark.
private final class Choice: Button {
  static let soft = Welcome.soft; private let note: String, icon: String, short: String, tile: Bool, news: String, calls: Bool
  init(_ t: String, _ n: String, icon i: String, short k: String = "", tile big: Bool = false, news w: String = "", calls c: Bool = false, go g: @escaping () -> Void) {
    note = n; icon = i; short = k; tile = big; news = w; calls = c; super.init(t, .row, go: g); setAccessibilityLabel([t, w.isEmpty ? n : w].joined(separator: ", ")); hover = { [unowned self] in window?.makeFirstResponder(self) }
  }
  required init?(coder: NSCoder) { fatalError() }
  var lit: Bool { window?.firstResponder === self }
  override func draw(_ d: NSRect) {
    let on = lit; if tile { (down ? T.white(0.12) : on ? T.hover : T.card).setFill(); bounds.insetBy(dx: 4, dy: 4).round(10).fill(); if on { corners(bounds.insetBy(dx: 1, dy: 1), 12, 20) } } else if on || down { (down ? T.white(0.12) : T.hover).setFill(); bounds.insetBy(dx: 0, dy: 1).round(8).fill() }
    let ink = on ? T.text : Self.soft
    if tile {
      T.icon(icon, ink, 18)?.at(20, 20); var x = bounds.width - 20; for k in Shortcuts.caps(short).reversed() { let w = Keys.width(k); x -= w; Keys.cap(k, NSRect(x: x, y: 18, width: w, height: 22)); x -= 4 }
      T.draw(T.str(title, T.ui(14, medium: true), T.text), NSRect(x: 20, y: 46, width: bounds.width - 40, height: 20)); return T.draw(T.str(note, T.ui(12), Self.soft), NSRect(x: 20, y: 66, width: bounds.width - 40, height: 20))
    }
    T.icon(icon, ink)?.at(12, 12); let t = T.str(title, T.ui(), T.text), n = T.str(news, T.ui(12), calls ? T.yellow : Self.soft), nw = n.size().width.rounded(.up), tw = min(t.size().width.rounded(.up) + 2, bounds.width - 72 - nw); T.draw(t, NSRect(x: 38, y: 10, width: tw, height: 20))
    T.draw(n, NSRect(x: bounds.width - 12 - nw, y: 10, width: nw + 2, height: 20)); let room = bounds.width - 12 - nw - 16 - (50 + tw); if room > 40 { T.draw(T.str(note, T.ui(12), Self.soft), NSRect(x: 50 + tw, y: 10, width: room, height: 20)) }
  }
  /// Two opposite corners, as in the logo.
  private func corners(_ r: NSRect, _ round: CGFloat, _ arm: CGFloat) {
    let p = NSBezierPath(); p.lineWidth = 2; p.lineCapStyle = .butt; T.text.setStroke()
    p.move(to: NSPoint(x: r.minX, y: r.minY + arm)); p.line(to: NSPoint(x: r.minX, y: r.minY + round)); p.appendArc(withCenter: NSPoint(x: r.minX + round, y: r.minY + round), radius: round, startAngle: 180, endAngle: 270); p.line(to: NSPoint(x: r.minX + arm, y: r.minY))
    p.move(to: NSPoint(x: r.maxX, y: r.maxY - arm)); p.line(to: NSPoint(x: r.maxX, y: r.maxY - round)); p.appendArc(withCenter: NSPoint(x: r.maxX - round, y: r.maxY - round), radius: round, startAngle: 0, endAngle: 90); p.line(to: NSPoint(x: r.maxX - arm, y: r.maxY)); p.stroke()
  }
}
extension Shell {
  /// The first screen again. Terminals, agents and the open project go on behind it.
  func goHome() { guard !home else { return }; if sheet != nil { settings() }; if panel != nil { usage() }; closePoint(); hideOffer(); home = true; place(); count(); welcome.appear(); welcome.focus() }
  /// Back to what was open. Without a project or a terminal there is nothing to go back to.
  func leaveHome() { guard home, project != nil || loose else { return }; home = false; place(); count(); focusTerm() }
  func greet() {
    let all = store.settings.projects.map { p -> Welcome.Recent in
      let c = manager.cards(p), me = c.filter { $0.group == .needsYou }.count, work = c.filter { $0.state == .working || $0.trying }.count + deck.guests(p).filter(\.working).count, turn = deck.guests(p).contains { !$0.working }, done = c.filter { [.done, .failed].contains($0.state) }.count
      let news = me > 0 ? (me == 1 ? "1 needs you" : "\(me) need you") : done > 0 ? "\(done) ready to review" : work > 0 ? "\(work) working" : turn ? "Your turn" : deck.rooms.contains(p) ? "Open" : base.has(p) != nil ? "In another window" : Self.told(following.of(p)) ?? store.settings.visited[p].map(Self.ago) ?? ""; return .init(path: p, news: news, calls: me > 0 || (turn && news == "Your turn")) }
    if welcome.recents != all { welcome.recents = all }; welcome.past = base.past.map(Self.told)
    let up = store.tools.filter(\.signedIn), names = up.map(\.name); welcome.agents = (up.compactMap { t in T.logo(t.models.first ?? Model(tool: t.id, id: "", name: "")) }, up.isEmpty ? store.tools.isEmpty ? "Looking for your agents" : store.tools.first?.hint ?? "No agent is signed in yet" : up.count < 4 ? ListFormatter.localizedString(byJoining: names) + " ready" : "\(up.count) agents ready")
  }
  static func path(_ p: String) -> String { Remote.name(p) == nil ? (p as NSString).abbreviatingWithTildeInPath : "Server" }
  /// "shop, website and 2 agents"
  static func told(_ p: Past) -> String {
    let all = p.rooms.map(called), l = all.filter { $0 != "Terminal" } + (all.contains("Terminal") ? ["Terminal"] : []), n = p.talks, names = l.count > 3 ? Array(l.prefix(2)) + ["\(l.count - 2) more"] : l; return ListFormatter.localizedString(byJoining: names + (n == 0 ? [] : [n == 1 ? "1 agent" : "\(n) agents"]))
  }
  /// The pull request that needs you most.
  static func told(_ l: [Pull]) -> String? { l.first { $0.calls }.map { "#\($0.number): \($0.status.word.lowercased())" } }
  static func ago(_ t: Double) -> String { let s = Date().timeIntervalSince1970 - t; if s < 90 { return "Just now" }; let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "en_US"); f.dateTimeStyle = .named; return f.localizedString(fromTimeInterval: -s) }
}
