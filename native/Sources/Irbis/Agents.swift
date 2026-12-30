import AppKit
import IrbisCore

extension Card.Tone { var color: NSColor { switch self { case .green: return T.green; case .red: return T.red; case .orange: return T.orange; case .yellow: return T.yellow; case .blue: return T.blue; case .gray: return T.gray } } }
extension Card {
  var look: (NSColor, String) { (status.tone.color, status.word) }
  enum Group: Int, CaseIterable { case needsYou, ready, working, settled; var title: String { ["Needs you", "Ready to review", "Working", "Settled"][rawValue] } }
  var group: Group { switch state { case .needsMe: return trying ? .working : .needsYou; case .done, .failed: return .ready; case .working, .queued: return .working; case .kept, .tossed: return .settled } }
  /// What the row and the details panel are called: the last thing you asked for.
  var name: String { (redirects.last ?? request).components(separatedBy: "\n")[0] }
  var time: String { startedAt.map { span((doneAt ?? Date().timeIntervalSince1970) - $0) } ?? "" }
}
func span(_ s: Double) -> String { let n = max(0, Int(s)); return n < 60 ? "\(n)s" : n < 3600 ? "\(n / 60)m \(n % 60)s" : "\(n / 3600)h \(n / 60 % 60)m" }
extension TaskKind { var icon: String { switch self { case .fix: return "wrench"; case .build: return "hammer"; case .test: return "flask-conical"; case .explain: return "circle-question-mark" } } }

/// Every agent of the project in four groups. One layer for the whole list, plus one small spinning ring for each working agent.
final class AgentList: Rows {
  enum Cell: Equatable { case head(Card.Group, Int), card(String), search, nothing, own(Int), guest(String), pulls(Int), pull(String) }
  /// An agent you started yourself in a terminal. It works right in your folder, so it has no proof and no Keep.
  struct Visitor: Equatable { var id: String, name: String, tool: String, logo: String, since: Double, working: Bool }
  var guests: [Visitor] = [] { didSet { guard guests != oldValue else { return }; for g in guests where worn[g.id] == nil { worn[g.id] = Cub.cat(of: g.id, not: Set(guests.compactMap { worn[$0.id] } + cards.values.filter { $0.group != .settled }.map(\.face))) }; manager.visiting = Set(guests.compactMap { worn[$0.id] }); if guests.map(\.id) != oldValue.map(\.id) { build() } else { spin(); wake(); needsDisplay = true } } }
  var visit: (String) -> Void = { _ in }
  /// The cub of each terminal. It stays the same, also when you look at another project and come back.
  private(set) var worn: [String: Cub.Cat] = [:]
  /// Your open pull requests of this project, and the one you look at.
  var pulls: [Pull] = [] { didSet { guard pulls != oldValue else { return }; if pulls.map(\.link) != oldValue.map(\.link) { build() } else { needsDisplay = true } } }; var seen: String? { didSet { if seen != oldValue { needsDisplay = true } } }; var see: (String) -> Void = { _ in }
  private func pull(_ l: String) -> Pull? { pulls.first { $0.link == l } }
  let manager: Manager; private(set) var cards: [String: Card] = [:], cells: [Cell] = [], settledOpen = false; private var rings: [String: CAShapeLayer] = [:], faces: [String: CubLayer] = [:], timer: Timer?, arriving: String?
  var show: (String) -> Void = { _ in }, recheck: () -> Void = {}
  /// The agent whose details are open.
  var chosen: String? { didSet { if chosen != oldValue { needsDisplay = true; if let c = chosen, let i = cells.firstIndex(of: .card(c)) { cursor = i } } } }
  /// Shown in the empty list when no agent can run.
  var missing: ToolStatus? { didSet { if missing != oldValue { put(); needsDisplay = true } } }
  private(set) lazy var again = Button("Check again") { [weak self] in self?.recheck() }; private let search = Field("Search settled agents", size: 12, label: "Search settled agents")
  init(_ m: Manager) {
    manager = m; super.init(); addSubview(again); addSubview(search); again.isHidden = true; search.isHidden = true; search.typed = { [unowned self] in build() }
    search.key = { [unowned self] s, _ in switch s { case #selector(cancelOperation(_:)): search.stringValue = ""; build(); window?.makeFirstResponder(self); return true; case #selector(moveDown(_:)), #selector(insertNewline(_:)): window?.makeFirstResponder(self); if let i = cells.firstIndex(of: .search), i + 1 < cells.count, can(i + 1) { cursor = i + 1; if s == #selector(insertNewline(_:)) { open(cursor) } }; return true; default: return false } }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var keys: Bool { true }
  /// Each agent has its cub on the left, and the words start further in.
  private var cubs: Bool { manager.store.settings.showsCubs }; private var lead: CGFloat { cubs ? 54 : 34 }
  func restyle() { build() }
  /// What the cub in a row does right now.
  func pose(_ id: String) -> Cub.Pose? { faces[id]?.pose }

  // ---- what is in it ----

  func reset(_ all: [Card]) { cards = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }); settledOpen = false; search.stringValue = ""; cursor = -1; build(); scroll(to: 0) }
  func put(_ c: Card, arriving a: Bool = false) {
    if a { arriving = c.id }; let old = cards[c.id]; cards[c.id] = c
    if old?.group == c.group, old?.state == c.state, old?.position == c.position, let i = cells.firstIndex(of: .card(c.id)) {
      // Agents talk many times a second. The row is drawn again only when something it shows is different.
      if let o = old, o.files.count == c.files.count, o.overlaps.isEmpty == c.overlaps.isEmpty, o.name == c.name, o.cub == c.cub, o.look == c.look, o.hold == c.hold, o.model == c.model, o.doneAt == c.doneAt, o.startedAt == c.startedAt { return }; setNeedsDisplay(rect(i)); put() } else { build() }
  }
  func remove(_ id: String) { cards[id] = nil; build() }
  /// All cards of a group in the order they are listed.
  func group(_ g: Card.Group) -> [Card] {
    cards.values.filter { $0.group == g }.sorted { a, b in if g == .settled { return (a.decidedAt ?? 0, a.id) > (b.decidedAt ?? 0, b.id) }; if (a.state == .queued) != (b.state == .queued) { return b.state == .queued }; if a.state == .queued { return (a.position ?? 0) < (b.position ?? 0) }; return (a.createdAt, a.id) > (b.createdAt, b.id) }
  }
  /// The rows you can see and jump to with ⌘1 to ⌘9.
  var listed: [String] { cells.compactMap { if case .card(let c) = $0 { return c }; return nil } }
  /// The next agent to review after this one, going around.
  func next(after id: String) -> String? { let r = group(.ready).map(\.id); guard let i = r.firstIndex(of: id) else { return r.first }; return r.count > 1 ? r[(i + 1) % r.count] : nil }
  private func build() {
    let was = cells.indices.contains(cursor) ? cells[cursor] : nil; var out: [Cell] = []
    for g in Card.Group.allCases {
      if g == .working, !pulls.isEmpty { out.append(.pulls(pulls.count)); out += pulls.map { .pull($0.link) } }
      if g == .settled, !guests.isEmpty { out.append(.own(guests.count)); out += guests.map { .guest($0.id) } }
      let all = group(g); guard !all.isEmpty else { continue }; out.append(.head(g, all.count)); guard g == .settled else { out += all.map { .card($0.id) }; continue }; guard settledOpen else { continue }
      out.append(.search); let q = search.stringValue.lowercased().split(separator: " "), hits = all.filter { c in let t = ([c.request, c.summary ?? "", c.answer ?? "", c.model.name, c.look.1] + c.redirects + c.files.map(\.path)).joined(separator: "\n").lowercased(); return q.allSatisfy { t.contains($0) } }; out += hits.isEmpty ? [.nothing] : hits.map { .card($0.id) }
    }
    cells = out; set(heights: out.map { c in switch c { case .head, .own, .pulls: return 32; case .card, .guest, .pull: return 50; case .search: return 38; case .nothing: return 30 } })
    if let was { cursor = cells.firstIndex { a in if case .head = a, case .head = was { return true }; return a == was } ?? min(cursor, cells.count - 1) }; if cursor >= 0, !can(cursor) { cursor = cells.indices.first(where: can) ?? -1 }; put(); needsDisplay = true
  }
  private func put() {
    let s = again.wanted; again.frame = NSRect(x: (bounds.width - s.width) / 2, y: bounds.height * 0.3 + 100, width: s.width, height: s.height); again.isHidden = missing == nil || !cells.isEmpty
    if let i = cells.firstIndex(of: .search) { let r = rect(i); search.frame = NSRect(x: 22, y: r.minY + 9, width: bounds.width - 44, height: 16); search.isHidden = r.minY < -4 } else { search.isHidden = true }; spin(); wake()
  }
  override func scrolled() { put() }

  // ---- what moves ----

  /// The ring turns inside Core Animation at a low rate, without this app doing anything.
  private func spin() {
    var live: Set<String> = [], near: Set<String> = []; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    func face(_ i: Int, _ id: String) -> CubLayer { near.insert(id); let l = faces[id] ?? { let l = CubLayer(32); layer?.addSublayer(l); faces[id] = l; return l }(); l.position = CGPoint(x: 28, y: rect(i).midY); return l }
    if cubs { for i in shown { switch cells[i] {
      case .card(let id): guard id != arriving, let c = cards[id] else { continue }; let l = face(i, id); l.show(c.face, c.pose, dot: c.look.0, seed: id); l.opacity = c.group == .settled ? 0.6 : 1
      case .guest(let id): guard let g = guests.first(where: { $0.id == id }), let c = worn[id] else { continue }; let l = face(i, id), was = l.pose; l.show(c, g.working ? .works : .sits, dot: g.working ? T.blue : T.yellow, seed: id); if was == .works, !g.working { l.hop() }
      default: break } } }
    for (id, l) in faces where !near.contains(id) { l.removeFromSuperlayer(); faces[id] = nil }
    for i in shown { if !cubs, let id = busy(i), id != arriving {
      live.insert(id); let r = rect(i), l = rings[id] ?? { let l = CAShapeLayer(); l.bounds = CGRect(x: 0, y: 0, width: 10, height: 10); let p = CGMutablePath(); p.addArc(center: CGPoint(x: 5, y: 5), radius: 4.25, startAngle: 0, endAngle: .pi * 1.4, clockwise: false); l.path = p; l.fillColor = nil; l.strokeColor = T.blue.cgColor; l.lineWidth = 1.5; l.lineCap = .round; layer?.addSublayer(l); rings[id] = l
        if !T.still { let a = CABasicAnimation(keyPath: "transform.rotation.z"); a.fromValue = 0; a.toValue = Double.pi * 2; a.duration = 1.8; a.repeatCount = .infinity; a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15); a.isRemovedOnCompletion = false; l.add(a, forKey: "turn") }; return l }()
      l.contentsScale = window?.backingScaleFactor ?? 2; l.position = CGPoint(x: 20, y: r.minY + 16) } }
    for (id, l) in rings where !live.contains(id) { l.removeFromSuperlayer(); rings[id] = nil }
  }
  private func busy(_ i: Int) -> String? { switch cells[i] { case .card(let id): return cards[id].map { $0.state == .working || $0.trying } == true ? id : nil; case .guest(let id): return guests.contains { $0.id == id && $0.working } ? id : nil; default: return nil } }
  /// The clock runs only while someone works and the list can be seen.
  func wake() {
    let live = !isHiddenOrHasHiddenAncestor && cards.values.contains { $0.state == .working }
    if live, timer == nil { let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, self.window?.occlusionState.contains(.visible) == true else { return }; for i in self.shown { if case .card(let id) = self.cells[i], self.cards[id]?.state == .working { let r = self.rect(i); self.setNeedsDisplay(NSRect(x: self.lead, y: r.minY + 25, width: self.cubs ? r.width - self.lead : 106, height: 20)) } } } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t } else if !live { timer?.invalidate(); timer = nil }
  }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); rings.values.forEach { $0.strokeColor = T.blue.cgColor }; faces.values.forEach { $0.tint() } }
  override func viewDidHide() { super.viewDidHide(); wake() }; override func viewDidUnhide() { super.viewDidUnhide(); wake(); spin() }

  // ---- using it ----

  override func can(_ i: Int) -> Bool { switch cells[i] { case .card, .guest, .pull: return true; case .head(let g, _): return g == .settled; default: return false } }
  override func open(_ i: Int) { switch cells[i] { case .card(let id): show(id); case .guest(let id): visit(id); case .pull(let l): see(l); case .head(.settled, _): settledOpen.toggle(); search.stringValue = ""; build(); if settledOpen { reveal(min(i + 3, cells.count - 1)) }; default: break } }
  /// With the details open, moving through the list shows each agent.
  override func moved() { if chosen != nil, case .card(let id) = cells[cursor] { show(id) } }
  /// Where a row is, in window coordinates, for the brackets that fly into it.
  func place(_ id: String) -> NSRect? { guard !isHiddenOrHasHiddenAncestor, let i = cells.firstIndex(of: .card(id)) else { return nil }; reveal(i); return convert(rect(i).insetBy(dx: 6, dy: 1), to: nil) }
  func landed() { if let a = arriving { arriving = nil; spin(); faces[a]?.arrive(); needsDisplay = true } }
  override func label(_ i: Int) -> String {
    switch cells[i] { case .head(let g, let n): return "\(g.title), \(n)" + (g == .settled ? settledOpen ? ", open" : ", closed" : ""); case .search: return ""; case .nothing: return "Nothing found"; case .own(let n): return "In your terminals, \(n)"; case .pulls(let n): return "Pull requests, \(n)"
    case .pull(let l): guard let p = pull(l) else { return "" }; return [ "Pull request \(p.number), \(p.title). \(p.status.word)", p.said].filter { !$0.isEmpty }.joined(separator: ", ")
    case .guest(let id): guard let g = guests.first(where: { $0.id == id }) else { return "" }; return "\(g.name). \(g.working ? "Working" : "Your turn"), \(g.tool) in a terminal, works in your folder"
    case .card(let id): guard let c = cards[id] else { return "" }; return "\(c.name). \(c.look.1), " + (c.cub.map { $0.name.isEmpty ? "" : "\($0.name), " } ?? "") + c.model.name + (c.time.isEmpty ? "" : ", \(c.time)") + (c.files.isEmpty ? "" : ", \(c.files.count == 1 ? "1 file" : "\(c.files.count) files") changed") + (c.overlaps.isEmpty ? "" : ", another agent edits the same files") }
  }
  override func back(_ i: Int, _ r: NSRect) {
    if case .pull(let l) = cells[i], l == seen { T.white(0.1).setFill(); return r.insetBy(dx: 6, dy: 1).round(8).fill() }
    guard case .card(let id) = cells[i], id != arriving, let c = cards[id] else { return super.back(i, r) }; let b = r.insetBy(dx: 6, dy: 1).round(8), me = c.group == .needsYou, here = i == cursor && window?.firstResponder === self
    if me { NSColor(srgbRed: 0.96, green: 0.77, blue: 0.26, alpha: id == chosen || i == over || here ? 0.26 : 0.18).setFill(); b.fill() } else if id == chosen || here { T.white(0.1).setFill(); b.fill() } else if i == over { T.hover.setFill(); b.fill() }
    if here { T.line.setStroke(); r.insetBy(dx: 6.5, dy: 1.5).round(8).stroke() }
  }
  override func drawRow(_ i: Int, _ r: NSRect) {
    let w = r.width
    switch cells[i] {
    case .head(let g, let n): let t = T.str(g.title, T.ui(12), g == .needsYou ? T.yellow : T.dim), x: CGFloat = g == .settled ? 32 : 14; if g == .settled { T.icon(settledOpen ? "chevron-down" : "chevron-right", T.dim, 14)?.at(13, r.minY + 11) }; T.draw(t, NSRect(x: x, y: r.minY + 8, width: 160, height: 20)); T.draw(T.str("\(n)", T.ui(12), T.quiet), NSRect(x: x + t.size().width + 8, y: r.minY + 8, width: 40, height: 20))
    case .own(let n): let t = T.str("In your terminals", T.ui(12), T.dim); T.draw(t, NSRect(x: 14, y: r.minY + 8, width: 160, height: 20)); T.draw(T.str("\(n)", T.ui(12), T.quiet), NSRect(x: 22 + t.size().width, y: r.minY + 8, width: 40, height: 20))
    case .guest(let id):
      guard let g = guests.first(where: { $0.id == id }) else { return }; let y = r.minY + 6; if !cubs, !g.working { T.yellow.setFill(); NSBezierPath(ovalIn: NSRect(x: 17, y: y + 7, width: 6, height: 6)).fill() }
      T.draw(T.str(g.name, T.ui(), T.text), NSRect(x: lead, y: y, width: w - lead - 16, height: 20)); T.agent(g.logo, 14)?.at(lead, y + 22); T.draw(T.str(g.working ? "Working" : "Your turn", T.ui(12), T.dim), NSRect(x: lead + 22, y: y + 19, width: max(0, w - lead - 34), height: 20))
    case .pulls(let n): let t = T.str("Pull requests", T.ui(12), T.dim); T.draw(t, NSRect(x: 14, y: r.minY + 8, width: 160, height: 20)); T.draw(T.str("\(n)", T.ui(12), T.quiet), NSRect(x: 22 + t.size().width, y: r.minY + 8, width: 40, height: 20))
    case .pull(let l):
      guard let p = pull(l) else { return }; let y = r.minY + 6, s = p.status, c = Shell.ink(s.tone); if cubs { tile(r, T.icon("git-pull-request", T.dim), c) } else { c.setFill(); NSBezierPath(ovalIn: NSRect(x: 17, y: y + 7, width: 6, height: 6)).fill(); T.icon("git-pull-request", T.gray, 14)?.at(34, y + 22) }; T.draw(T.str(p.title, T.ui(), T.text), NSRect(x: lead, y: y, width: w - lead - 16, height: 20))
      let t = NSMutableAttributedString(attributedString: T.str("#\(p.number)  ", T.ui(12), T.dim)); t.append(T.str(s.word, T.ui(12), p.calls ? c : T.dim)); if p.open > 0 { t.append(T.str("  " + p.said, T.ui(12), T.dim)) }; T.draw(t, NSRect(x: cubs ? lead : 56, y: y + 19, width: max(0, w - 68), height: 20))
    case .search: T.white(0.07).setFill(); NSRect(x: 12, y: r.minY + 3, width: w - 24, height: 28).round(6).fill()
    case .nothing: T.draw(T.str("Nothing found", T.ui(12), T.dim), NSRect(x: 16, y: r.minY + 5, width: w - 32, height: 20))
    case .card(let id):
      guard let c = cards[id], id != arriving else { return }; let set = c.group == .settled, y = r.minY + 6; if !cubs, c.state != .working, !c.trying { c.look.0.setFill(); NSBezierPath(ovalIn: NSRect(x: 17, y: y + 7, width: 6, height: 6)).fill() }
      let hint = (i == over || i == cursor && window?.firstResponder === self) ? listed.firstIndex(of: id).flatMap { $0 < 9 ? Shortcuts.text("Jump to Agent \($0 + 1)") : nil } : nil; T.draw(T.str(c.name, T.ui(), set && id != chosen && i != over ? T.dim : T.text), NSRect(x: lead, y: y, width: w - lead - (hint == nil ? 16 : 44), height: 20)); if let hint { T.draw(T.str(hint, T.ui(12), T.dim), NSRect(x: w - 38, y: y, width: 26, height: 20)) }
      T.logo(c.model, 14)?.at(lead, y + 22); var x = lead + 22; func word(_ s: String, _ col: NSColor = T.dim) { let t = T.str(s, T.ui(12), col), tw = t.size().width.rounded(.up) + 1; if x < w - 20 { T.draw(t, NSRect(x: x, y: y + 19, width: min(tw, w - x - 12), height: 20)) }; x += tw + 10 }
      if cubs, let n = c.cub?.name, !n.isEmpty { word(n, T.text) }; word(c.state == .queued ? c.hold?.reached == true ? "Waits for the limit" : c.position.map { "Number \($0) in line" } ?? "Queued" : c.forked ? manager.ways(id).compactMap { $0.trail?.name }.joined(separator: " or ") : c.time); if !c.forked, !c.files.isEmpty { word(c.files.count == 1 ? "1 file" : "\(c.files.count) files", c.overlaps.isEmpty ? T.dim : T.orange) }; if c.race != nil { if c.state != .queued { T.icon("trophy", T.quiet, 12)?.at(x, y + 23); x += 16 }; word(c.model.name) }
    }
  }
  /// A pull request is no agent and has no cub, but stands in line with them.
  private func tile(_ r: NSRect, _ i: NSImage?, _ c: NSColor) {
    let b = NSRect(x: 12, y: r.midY - 16, width: 32, height: 32), k = NSRect(x: b.maxX - 7, y: b.maxY - 7, width: 8, height: 8), g = NSGraphicsContext.current!.cgContext; g.addPath(CGPath(roundedRect: b, cornerWidth: 7.7, cornerHeight: 7.7, transform: nil).subtracting(CGPath(ellipseIn: k.insetBy(dx: -2.5, dy: -2.5), transform: nil))); T.white(0.07).setFill(); g.fillPath(); i?.at(b.midX - 8, b.midY - 8); c.setFill(); NSBezierPath(ovalIn: k).fill()
  }
  override func draw(_ d: NSRect) {
    super.draw(d); guard cells.isEmpty else { return }; let y = bounds.height * 0.3, w = bounds.width - 32
    if let m = missing { T.draw(T.str(m.hint ?? "No agent is ready", T.ui(), T.text, wrap: true, center: true), NSRect(x: 16, y: y, width: w, height: 60)); if let f = m.fix { T.draw(T.str(f, T.mono(), T.dim, center: true), NSRect(x: 16, y: y + 66, width: w, height: 20)) } }
    else { T.draw(T.str("No agents yet", T.ui(), T.text, center: true), NSRect(x: 16, y: y, width: w, height: 20)); T.draw(T.str((Shortcuts.text("Point").isEmpty ? "Choose Point in the menu" : "Press \(Shortcuts.text("Point"))") + ", pick something, say what you want.", T.ui(), T.dim, wrap: true, center: true), NSRect(x: 16, y: y + 28, width: w, height: 44)) }
  }
}
