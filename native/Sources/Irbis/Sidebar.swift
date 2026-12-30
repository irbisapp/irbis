import AppKit
import IrbisCore

/// Changed files first, then the folders. Names are gray until you are on them.
final class Tree: Rows {
  private(set) var rows: [FileRow] = []; private var open: Set<String> = [], shownHidden: Set<String> = []
  weak var project: Project?; var show: (String, Bool) -> Void = { _, _ in }; private(set) var problem: String?
  /// The file that is open in the details panel.
  var chosen: String? { didSet { if chosen != oldValue { needsDisplay = true } } }
  /// A changed file stands in both parts of the list. Only the one you see is marked.
  var changes = false { didSet { if changes != oldValue { needsDisplay = true } } }
  private func marked(_ i: Int) -> Bool { guard rows[i].entry.path == chosen, !rows[i].entry.dir, can(i) else { return false }; if case .changed = rows[i].kind { return changes }; return !changes }
  override var keys: Bool { true }
  func reset(_ p: Project) { project = p; open = []; shownHidden = []; cursor = -1; load(); scroll(to: 0) }
  func load() {
    guard let p = project else { return }; let was = rows.indices.contains(cursor) ? rows[cursor] : nil
    do { rows = try p.rows(open: open, shown: shownHidden); problem = rows.isEmpty ? p.far != nil && !p.ready ? "Reading the folder" : "This folder is empty." : nil } catch { rows = []; problem = "\(error)" }
    set(heights: rows.enumerated().map { $1.kind != .gap ? 26 : $0 == 0 ? 24 : 38 }); if let was { cursor = rows.firstIndex { $0.entry.path == was.entry.path && $0.depth == was.depth && Self.same($0.kind, was.kind) } ?? -1 }; needsDisplay = true
  }
  private static func same(_ a: FileRow.Kind, _ b: FileRow.Kind) -> Bool { switch (a, b) { case (.changed, .changed), (.entry, .entry), (.hidden, .hidden): return true; default: return false } }
  override func can(_ i: Int) -> Bool { rows[i].kind != .gap }
  override func label(_ i: Int) -> String {
    let e = rows[i].entry, words = ["M": "modified", "A": "added", "D": "deleted", "R": "renamed", "!": "in conflict"]
    switch rows[i].kind { case .gap: return e.name; case .hidden: return "\(e.name), \(shownHidden.contains(e.path) ? "shown" : "not shown")"; case .changed(let c): return "\(e.path), \(words[c] ?? c)"; case .entry(let c): return "\(e.name), \(e.dir ? open.contains(e.path) ? "open folder" : "folder" : "file")" + (c.map { ", \(words[$0] ?? $0)" } ?? "") }
  }
  override func open(_ i: Int) {
    let e = rows[i].entry
    switch rows[i].kind {
    case .gap: return
    case .hidden: if shownHidden.remove(e.path) == nil { shownHidden.insert(e.path) }
    case .changed: if !e.dir { return show(e.path, true) }; open.insert(e.path)
    case .entry: if !e.dir { return show(e.path, false) }; if open.remove(e.path) == nil { open.insert(e.path) } }
    load()
  }
  override func draw(_ d: NSRect) { super.draw(d); if let problem { T.draw(T.str(problem, T.ui(), T.dim, wrap: true), NSRect(x: 16, y: 4, width: bounds.width - 32, height: 100)) } }
  override func back(_ i: Int, _ r: NSRect) { if marked(i) { T.white(0.09).setFill(); r.insetBy(dx: 6, dy: 0).round(6).fill() } else { super.back(i, r) } }
  static func tone(_ c: String) -> NSColor { ["A": T.green, "D": T.red, "R": T.blue, "!": T.orange][c] ?? T.yellow }
  override func drawRow(_ i: Int, _ r: NSRect) {
    let row = rows[i], e = row.entry, x = 14 + CGFloat(row.depth) * 14, on = i == over || i == cursor && window?.firstResponder === self || marked(i), ink = on ? T.text : T.dim; var code: String?, icon = FileIcon.name(e.name, dir: e.dir, open: open.contains(e.path)), side = ""
    switch row.kind { case .gap: return T.draw(T.str(e.name, T.ui(12), T.quiet), NSRect(x: 16, y: r.maxY - 23, width: r.width - 32, height: 20)); case .hidden: icon = "ellipsis"; case .entry(let c): code = c; case .changed(let c): code = c; side = (e.path as NSString).deletingLastPathComponent }
    T.icon(icon, on ? T.text : T.gray)?.at(x, r.minY + 5); let w = r.width - x - 24 - (code == nil ? 12 : 34), name = T.str(e.name, T.ui(), ink), nw = min(w, name.size().width.rounded(.up) + 1); T.draw(name, NSRect(x: x + 24, y: r.minY + 3, width: nw, height: 20))
    if !side.isEmpty, w - nw > 30 { T.draw(T.str(side, T.ui(12), T.quiet), NSRect(x: x + 24 + nw + 8, y: r.minY + 3, width: w - nw - 8, height: 20)) }
    if let code { T.draw(T.str(code, T.mono(11), Self.tone(code), center: true), NSRect(x: r.width - 30, y: r.minY + 3, width: 18, height: 20)) }
  }
}

/// The left panel: agents and files, one at a time.
final class Side: Pane {
  enum View { case agents, files }
  let tree = Tree(), agents: AgentList; private var project: Project?; var toast: (String, Bool) -> Void = { _, _ in }
  private(set) var view = View.files; private lazy var a = Button("Agents", .ghost) { [weak self] in self?.show(.agents) }; private lazy var f = Button("Files", .ghost) { [weak self] in self?.show(.files) }
  private lazy var setUp = Button("Set up git here") { [weak self] in self?.askGit() }
  private lazy var commit = Button("Commit", .ghost, picture: T.icon("git-commit-horizontal", T.dim)) { [weak self] in self?.ship() }; var ship: () -> Void = {}
  private static let why = T.str("Agents need a git repository, so your files stay safe while they work.", T.ui(), T.dim, wrap: true)
  init(_ m: Manager) { agents = AgentList(m); super.init(); fill = T.panel; layer?.cornerRadius = 10; layer?.masksToBounds = true; [a, f, tree, agents, setUp, commit].forEach(addSubview); setUp.isHidden = true; commit.isHidden = true; tree.clipsToBounds = true; agents.clipsToBounds = true; tree.bottom = 8; agents.bottom = 8; setAccessibilityElement(true); setAccessibilityRole(.group); show(.files) }
  required init?(coder: NSCoder) { fatalError() }
  var list: Rows { view == .files ? tree : agents }
  func show(_ v: View) {
    let had = window?.firstResponder === tree || window?.firstResponder === agents; view = v; a.on = v == .agents; f.on = v == .files; a.color = a.on ? T.text : nil; f.color = f.on ? T.text : nil
    tree.isHidden = v != .files; agents.isHidden = v != .agents; setAccessibilityLabel(v == .files ? "Files" : "Agents"); a.setAccessibilityValue(a.on ? 1 : 0); f.setAccessibilityValue(f.on ? 1 : 0); place(); agents.wake(); if had { window?.makeFirstResponder(list) }; needsDisplay = true
  }
  /// Yellow next to "Agents" while you look at files and an agent needs you.
  var calls = false { didSet { if calls != oldValue { needsDisplay = true } } }
  /// A quiet dot when an agent you started in a terminal is listed there too.
  var visited = false { didSet { if visited != oldValue { needsDisplay = true } } }
  func open(_ p: Project) { project = p; tree.reset(p); refresh() }
  func refresh() { guard let p = project else { return }; tree.load(); place(); needsDisplay = true; _ = p }
  private func askGit() { guard let p = project else { return }; setUp.enabled = false; DispatchQueue.global().async { let r = Result { try p.setUpGit() }; DispatchQueue.main.async { self.setUp.enabled = true; if case .failure(let e) = r { self.toast("\(e)", true) }; p.refresh() } } }
  /// Room at the bottom for the button that updates Irbis.
  var foot: CGFloat = 0 { didSet { if foot != oldValue { place(); needsDisplay = true } } }
  private var noGit: Bool { project.map { $0.ready && $0.git == nil && $0.far == nil } ?? false }
  private func place() {
    let w = bounds.width, H = bounds.height - foot, ask = noGit && view == .files; a.frame = NSRect(x: 8, y: 8, width: a.wanted.width, height: 24); f.frame = NSRect(x: a.frame.maxX + 2, y: 8, width: f.wanted.width, height: 24); setUp.isHidden = !ask; let c = commit.wanted; commit.isHidden = view != .files || project?.git == nil || project?.status.isEmpty != false || w - 8 - c.width < f.frame.maxX + 4; commit.frame = NSRect(x: w - 8 - c.width, y: 8, width: c.width, height: 24)
    let r = NSRect(x: 0, y: 40, width: w, height: max(0, H - 40)); agents.frame = r; tree.frame = NSRect(x: 0, y: 40, width: w, height: max(0, r.height - (ask ? 124 : 0))); let s = setUp.wanted; setUp.frame = NSRect(x: 6, y: H - 40, width: s.width, height: s.height)
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place(); needsDisplay = true }
  override func draw(_ d: NSRect) {
    if calls || visited, view == .files { (calls ? T.yellow : T.gray).setFill(); NSBezierPath(ovalIn: NSRect(x: a.frame.maxX - 8, y: 11, width: 6, height: 6)).fill() }
    if noGit, view == .files { T.draw(Self.why, NSRect(x: 16, y: bounds.height - foot - 112, width: bounds.width - 32, height: 64)) }
  }
}

/// Name and branch, the panel buttons, and room on the right for the usage meter. Also the handle that moves the window.
final class TopBar: Pane {
  let name: Button; var openProject: () -> Void = {}, branches: () -> Void = {}, left: () -> Void = {}, right: () -> Void = {}; private var branch = "", choice = false, counts = "", inset: CGFloat = 88, calls = false
  let meter = Meter()
  /// The other open projects, after the one you see. A yellow dot waits for you, a blue one works.
  struct Other: Equatable { var path: String, name: String, calls: Bool, works: Bool }
  var others: [Other] = [] { didSet { if others != oldValue { stock() } } }; var go: (String) -> Void = { _ in }, shut: (String) -> Void = { _ in }; private var doors: [(open: Button, close: Button)] = [], rule: CGFloat?
  private func stock() {
    doors.forEach { $0.open.removeFromSuperview(); $0.close.removeFromSuperview() }
    doors = others.map { o in
      let b = Button(o.name, .ghost, picture: o.calls || o.works ? T.dot(o.calls ? T.yellow : T.blue) : nil) { [weak self] in self?.go(o.path) }, x = Button("", .ghost, picture: T.icon("x", T.dim, 12), label: "Close \(o.name)") { [weak self] in self?.shut(o.path) }
      b.color = T.dim; b.toolTip = (o.path as NSString).abbreviatingWithTildeInPath; b.setAccessibilityLabel(o.name + (o.calls ? ", waits for you" : o.works ? ", working" : "")); x.isHidden = true; x.toolTip = "Close project"
      // The cross shows while the mouse is on either of the two.
      let see = { [weak b, weak x] in DispatchQueue.main.async { guard let b, let x else { return }; x.isHidden = !(b.over || x.over) } }; b.hover = see; b.unhover = see; x.hover = see; x.unhover = see; addSubview(b); addSubview(x); return (b, x)
    }; place(); needsDisplay = true
  }
  /// The branch, which opens the list of them, with the commits that wait to be pulled.
  private(set) lazy var twig = Button("", .ghost, picture: T.icon("git-branch", T.gray)) { [weak self] in self?.branches() }
  private lazy var l = Button("", .ghost, picture: T.icon("panel-left", T.dim), label: "Agents and files") { [weak self] in self?.left() }
  private lazy var r = Button("", .ghost, picture: T.icon("panel-right", T.dim), label: "Agent details") { [weak self] in self?.right() }
  override init() { var f: () -> Void = {}; name = Button("", .ghost) { f() }; super.init(); f = { [weak self] in self?.openProject() }; name.color = T.text; Shortcuts.tip(name, "Home", "Home"); Shortcuts.tip(l, "Agents and files", "Agents and Files"); Shortcuts.tip(r, "Agent details", "Agent Details"); [name, twig, l, r, meter].forEach { addSubview($0); $0.isHidden = true }; twig.color = T.dim; Shortcuts.tip(twig, "Branches", "Branches") }
  required init?(coder: NSCoder) { fatalError() }
  func panels(_ a: Bool, _ b: Bool, any: Bool) { if l.on != a { l.on = a; needsDisplay = true }; if r.on != b { r.on = b }; if r.enabled != (any || b) { r.enabled = any || b } }
  func show(_ p: Project?, _ cards: [Card], loose: String? = nil, away: Project? = nil, full: Bool) {
    let n = { (s: [Card.State]) in cards.filter { s.contains($0.trying ? .working : $0.state) }.count }, me = n([.needsMe]), was = (branch, inset, calls, name.title, name.isHidden); inset = full ? 12 : 84; calls = me > 0
    counts = [(me, me == 1 ? "needs you" : "need you"), (n([.done, .failed]), "ready to review"), (n([.working]), "working"), (n([.queued]), "queued")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    branch = ""; if let g = p?.git ?? away?.git { branch = g.detached ? "detached at \(g.branch ?? "a commit")" : g.branch ?? ""; if let o = g.operation { branch += ", \(o) in progress" }; if let n = p?.behind, n > 0 { branch += "  ↓\(n)" } }; twig.title = branch; choice = p != nil
    name.title = p?.name ?? loose ?? ""; let none = p == nil && loose == nil; guard was != (branch, inset, calls, name.title, none) || l.isHidden != (p == nil && away == nil) else { return }; name.isHidden = none; [l, r].forEach { $0.isHidden = p == nil && away == nil }; meter.isHidden = none; place(); needsDisplay = true
  }
  func inset(_ full: Bool) { inset = full ? 12 : 84; place(); needsDisplay = true }
  private static let mark: CGFloat = 74
  private func place() { let s = name.wanted, w = bounds.width; name.frame = NSRect(x: inset + Self.mark + 16, y: 8, width: min(s.width, 260), height: 24); r.frame = NSRect(x: w - 36, y: 7, width: 26, height: 26); l.frame = NSRect(x: w - 64, y: 7, width: 26, height: 26); meter.resized = { [weak self] in self?.place(); self?.needsDisplay = true }; meter.put(right: l.isHidden ? w - 10 : l.frame.minX - 8)
    var x = name.frame.maxX + 6 + (branch.isEmpty ? 0 : min(twig.wanted.width, 240) + 12) + 8; rule = nil; twig.isHidden = branch.isEmpty || name.isHidden
    for d in doors { let n = min(d.open.wanted.width, 180), ok = !name.isHidden && x + n + 34 < meter.frame.minX; d.open.isHidden = !ok; if !ok { d.close.isHidden = true; continue }; if rule == nil { rule = x; x += 10 }; d.open.frame = NSRect(x: x, y: 8, width: n, height: 24); d.close.frame = NSRect(x: x + n, y: 10, width: 20, height: 20); x += n + 22 }
    twig.frame = NSRect(x: name.frame.maxX, y: 8, width: max(0, min(twig.wanted.width, 240, (rule ?? meter.frame.minX - 6) - name.frame.maxX - 20)), height: 24)
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place(); needsDisplay = true }
  override func draw(_ d: NSRect) {
    // The welcome screen has its own, larger wordmark.
    guard !name.isHidden else { return }; T.wordmark(Self.mark)?.at(inset + 8, 20 - Self.mark / 2); if let rule { T.border.setFill(); NSRect(x: rule, y: 13, width: 1, height: 14).fill() }
    if !branch.isEmpty, choice { T.icon("chevron-down", T.gray, 12)?.at(twig.frame.maxX - 2, 14) }
    if calls, !l.on { T.yellow.setFill(); NSBezierPath(ovalIn: NSRect(x: l.frame.minX - 8, y: 17, width: 6, height: 6)).fill() }
  }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: e) } }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }; override func accessibilityLabel() -> String? { counts.isEmpty ? "No agents running" : counts }; override func isAccessibilityElement() -> Bool { true }
}
