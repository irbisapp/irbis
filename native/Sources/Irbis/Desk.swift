import AppKit
import IrbisCore

/// Answers `irbis tab`, `irbis run` and the like from agents in your terminals. Opening something is free and stays behind what you see. A command runs only after you said yes.
@MainActor final class Desk {
  /// A command an agent wants to run, and where.
  struct Wish { let id: UUID, from: String, who: String, logo: NSImage?, command: String, folder: String, place: String, risk: String?, key: String?, done: (Bool?) -> Void }
  private let deck: Deck, store: Store; private var hub: Hub?, keys: [String: String] = [:], made: [String: String] = [:], names: [String: Int] = [:], last = 0, fine: [String: (agent: pid_t, keys: Set<String>)] = [:]
  private(set) var wishes: [Wish] = [] { didSet { changed() } }
  var changed: () -> Void = {}, say: (String) -> Void = { _ in }, asks: (Wish) -> Void = { _ in }, opened: (String) -> Void = { _ in }, /// Open in another window.
    taken: (String) -> Bool = { _ in false }
  /// How long an agent waits for you. Its own tools give up after two minutes, and a yes must never come after that.
  #if IRBIS_DRIVER
  let patience = Double(ProcessInfo.processInfo.environment["IRBIS_PATIENCE"] ?? "") ?? 100
  #else
  let patience = 100.0
  #endif
  static let most = 8

  init(_ d: Deck, _ s: Store) {
    deck = d; store = s; d.pass = { [unowned self] in pass($0) }; d.rejoin = { [unowned self] in rejoin($0, $1) }
    d.dropped = { [unowned self] id in keys = keys.filter { $0.value != id }; made[id] = nil; fine[id] = nil; for w in wishes where w.from == id { settle(w.id, nil) } }
  }
  func stop(keep: Bool = false) { for w in wishes { settle(w.id, nil) }; hub?.stop(keep: keep); hub = nil; old.values.forEach { $0.stop(keep: keep) }; old = [:] }
  /// The sockets that terminals from before still know.
  private var old: [String: Hub] = [:]
  /// A terminal that went on without Irbis keeps its key and its way to Irbis.
  private func rejoin(_ id: String, _ pass: [String: String]) {
    guard let p = pass["IRBIS_TERMINAL"], let k = pass["IRBIS_TERMINAL_KEY"], !k.isEmpty else { return }; _ = name(id); keys[k] = id; guard hub?.path != p, old[p] == nil else { return }
    if let h = Hub(again: p, leaves: true, { [weak self] q in await self?.answer(q) ?? .init(false, "Irbis is closing.") }) { old[p] = h }
  }
  /// What a new terminal gets, so that Irbis knows who asks. The key ends with the terminal.
  private func pass(_ id: String) -> [String: String] {
    _ = name(id); if hub == nil { hub = Hub(leaves: true) { [weak self] q in await self?.answer(q) ?? .init(false, "Irbis is closing.") } }; guard let hub else { return [:] }
    let k = (0..<4).map { _ in String(UInt64.random(in: 0...UInt64.max), radix: 36) }.joined(); keys = keys.filter { $0.value != id }; keys[k] = id; return ["IRBIS_TERMINAL": hub.path, "IRBIS_TERMINAL_KEY": k]
  }

  private func answer(_ q: Hub.Ask) async -> Hub.Reply {
    guard let me = keys[q.key], deck.terms[me] != nil else { return .init(false, "This terminal is closed.") }; guard store.settings.agentTabs else { return .init(false, "The user turned this off in Irbis: Settings, Agents.") }
    do { let (ok, t) = try await carry(try Order(q.args), me, q.cwd ?? NSHomeDirectory()); return .init(ok, Secrets.redact(t)) } catch { return .init(false, Secrets.redact("\(error)")) }
  }
  private func carry(_ o: Order, _ me: String, _ cwd: String) async throws -> (Bool, String) {
    switch o {
    case .list: return (true, list(me))
    case .tab(let f, let c): let d = try Order.folder(f ?? ".", from: cwd); return try await open(me, d, c, "a new tab") { [unowned self] in deck.add(to: deck.room(me) ?? "", d) }
    case .split(let down, let f, let c): let d = try Order.folder(f ?? ".", from: cwd); return try await open(me, d, c, "a new split") { [unowned self] in deck.add(to: deck.room(me) ?? "", d, beside: me, down: down) }
    case .project(let f, let c):
      let d = try Order.folder(f, from: cwd); guard d != "/" else { throw Order.Wrong("The whole disk is no project.") }; guard !taken(d) else { throw Order.Wrong("\(Shell.called(d)) is open in another window. irbis tab \(d) opens a tab for it here.") }; let new = !deck.rooms.contains(d)
      return try await open(me, d, c, new ? "the project \(Shell.called(d))" : "a new tab in \(Shell.called(d))") { [unowned self] in let id = deck.add(to: d, d); if id != nil, new { opened(d) }; return id }
    case .run(let t, let c): let id = try mine(t, me); try free(id, t); let d = deck.terms[id]?.session.cwd ?? cwd; try await ask(me, c, d, "a tab it opened"); try await type(c, id, t); return (true, "Running in \(t). irbis wait \(t) waits for its end, irbis read \(t) shows what it says.")
    case .read(let t, let n): let s = try mine(t, me), text = deck.terms[s]?.session.tail(n) ?? ""; return (true, text.isEmpty ? "\(t) is still empty." : text)
    case .wait(let t, let s): return try await wait(mine(t, me), t, s)
    case .stop(let t): let id = try mine(t, me); guard deck.terms[id]?.session.idle == false else { return (true, "Nothing runs in \(t).") }; deck.terms[id]?.session.send("\u{3}"); return (true, "Pressed Control-C in \(t).")
    case .close(let t): let id = try mine(t, me); deck.close(id, quiet: true, note: false); return (true, "Closed \(t).")
    }
  }

  // ---- whose is what ----

  private func name(_ id: String) -> String { if names[id] == nil { last += 1; names[id] = last }; return "t\(names[id]!)" }
  /// An agent may use what it opened, and what was opened from there. Never your own tabs, and never the one it runs in.
  private func owns(_ me: String, _ id: String) -> Bool { var at = made[id], seen = 0; while let a = at, seen < 50 { if a == me { return true }; at = made[a]; seen += 1 }; return false }
  private func mine(_ t: String, _ me: String) throws -> String {
    guard let id = names.first(where: { "t\($0.value)" == t })?.key, deck.terms[id] != nil else { throw Order.Wrong("There is no tab \(t). irbis list shows what is open.") }
    guard owns(me, id) else { throw Order.Wrong("\(t) is not a tab you opened, so you cannot use it.") }; return id
  }
  private func free(_ id: String, _ t: String) throws { guard let s = deck.terms[id]?.session, !s.idle, s.prompted || s.commands > 0 else { return }; throw Order.Wrong("Something still runs in \(t). Wait for it, stop it, or open another tab.") }
  private func who(_ me: String) -> (name: String, logo: NSImage?, pid: pid_t) { guard let v = deck.terms[me] else { return ("An agent", nil, 0) }; let g = Guest.find(group: v.session.front); return (g?.name ?? "A program in \(Shell.called(deck.room(me) ?? ""))", g.flatMap { T.agent($0.logo, 18) }, g?.pid ?? 0) }

  private func list(_ me: String) -> String {
    deck.rooms.map { p in
      let rows = (deck.tabs(p)?.list ?? []).flatMap { t in t.root.leaves.map { l -> String in
        let s = deck.terms[l.id]?.session, own = owns(me, l.id), end = s?.lastCommand?.exit
        // Of your own tabs an agent learns the name, as it is on the tab. What runs there stays between you and the tab.
        let state = l.id == me ? "you are here" : s == nil ? "not started" : !own ? "the user's" : s!.idle ? "yours, " + (end.map { "ended with exit code \($0)" } ?? "ready") : "yours, running"
        return "  \(name(l.id))  \(l.id == me || own ? t.shown : String(t.title.split(separator: " ").first ?? "Terminal"))  (\(state))"
      } }
      return "\(Shell.called(p))  \(p)\(p == deck.front ? "  (in front)" : "")\n" + rows.joined(separator: "\n")
    }.joined(separator: "\n")
  }

  // ---- open, run, wait ----

  private func open(_ me: String, _ folder: String, _ command: String?, _ place: String, _ make: () -> String?) async throws -> (Bool, String) {
    func room() throws { guard deck.terms.keys.filter({ owns(me, $0) }).count < Self.most else { throw Order.Wrong("You have \(Self.most) tabs open already. Close one first.") } }
    // The question comes first, so that a no leaves no empty tab behind.
    try room(); if let command { try await ask(me, command, folder, place); try room() }; let n = who(me).name; guard let id = make() else { throw Order.Wrong("There is no room to split this terminal. Open a tab.") }
    made[id] = me; let t = name(id); if command == nil { say("\(n) opened \(place)") }; guard let command else { return (true, "Opened \(t), \(place) in \(folder).") }
    try await type(command, id, t); return (true, "Running in \(t), \(place) in \(folder). irbis wait \(t) waits for its end, irbis read \(t) shows what it says.")
  }
  /// Waits for your yes. A no, no answer, and an agent that is gone all mean that nothing runs.
  private func ask(_ me: String, _ command: String, _ folder: String, _ place: String) async throws {
    let w = who(me), key = Policy.repeatable(command, worktree: folder); if let key, w.pid > 0, let f = fine[me], f.agent == w.pid, f.keys.contains(key) { return }
    let id = UUID(), yes: Bool? = await withTaskCancellationHandler { await withCheckedContinuation { c in
      var open = true; let wish = Wish(id: id, from: me, who: w.name, logo: w.logo, command: command, folder: folder, place: place, risk: Order.risk(command, in: folder), key: w.pid > 0 ? key : nil) { if open { open = false; c.resume(returning: $0) } }
      wishes.append(wish); asks(wish); DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in self?.settle(id, nil) }
    } } onCancel: { Task { @MainActor [weak self] in self?.settle(id, nil) } }
    guard deck.terms[me] != nil else { throw Order.Wrong("This terminal is closed.") }; try here()
    switch yes { case true?: return; case false?: throw Order.Wrong("The user said no. Nothing was run."); case nil: throw Order.Wrong("The user has not answered, so nothing was run. Tell the user what you need, and go on without it.") }
  }
  /// You interrupted the agent, or it gave up. Then a yes that comes late runs nothing.
  private func here() throws { if Task.isCancelled { throw Order.Wrong("Nobody waits for this any more.") } }
  /// Your answer. `always` holds for this kind of command, until this agent ends.
  func settle(_ id: UUID, _ yes: Bool?, always: Bool = false) {
    guard let i = wishes.firstIndex(where: { $0.id == id }) else { return }; let w = wishes.remove(at: i); guard yes == true, always, let k = w.key else { return w.done(yes) }
    let pid = who(w.from).pid; if pid > 0 { var f = fine[w.from] ?? (pid, []); if f.agent != pid { f = (pid, []) }; f.keys.insert(k); fine[w.from] = f }; w.done(true)
    // The same agent may have asked for the same kind of thing twice.
    for x in wishes where x.from == w.from && x.key == k { settle(x.id, true) }
  }
  private func type(_ c: String, _ id: String, _ t: String) async throws {
    guard try await deck.enter(c, in: id, if: { try here(); try free(id, t) }) else { throw Order.Wrong("\(t) was closed.") }
  }
  private func wait(_ id: String, _ t: String, _ seconds: Int) async throws -> (Bool, String) {
    let end = Date().addingTimeInterval(Double(seconds)); while let s = deck.terms[id]?.session, !s.idle, Date() < end, !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
    guard let s = deck.terms[id]?.session else { return (false, "\(t) was closed.") }; guard s.idle else { return (false, "Still running after \(seconds) seconds.\n\(s.tail(20, last: true))") }
    guard let c = s.lastCommand else { return (true, s.prompted ? "Nothing ran in \(t) yet." : "It ended. This shell does not tell Irbis the exit code.\n\(s.tail(20))") }
    return (c.exit == 0, "Ended with exit code \(c.exit ?? 0).\n\(s.tail(20, last: true))")
  }
}

/// The question itself, at the bottom of the window. It never takes the keyboard, so a Return meant for the terminal cannot answer it.
final class Want: Pane {
  let wish: Desk.Wish; private let yes: Button, no: Button, all: Button?, more: Int; private let born = CACurrentMediaTime()
  init(_ w: Desk.Wish, more n: Int, answer: @escaping (Bool, Bool) -> Void) {
    wish = w; more = n; var sure: () -> Bool = { true }
    // A click that was on its way to something else does not count.
    yes = Button("Allow", .main) { if sure() { answer(true, false) } }; no = Button("Don’t allow") { answer(false, false) }; all = w.key.map { _ in Button("Allow for this agent") { if sure() { answer(true, true) } } }
    super.init(); for b in [yes, all] { b?.first = App.driven != nil }; sure = { [weak self] in self.map { CACurrentMediaTime() - $0.born > Self.calm } ?? false }; layer?.cornerRadius = 12; layer?.shadowOpacity = 0.4; layer?.shadowRadius = 16; layer?.shadowOffset = CGSize(width: 0, height: 6); [yes, all, no].compactMap { $0 }.forEach(addSubview)
    if let k = w.key { all?.toolTip = "Commands like “\(k)”, until this agent ends" }; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("\(w.who) wants to run \(w.command) in \(w.place)")
  }
  required init?(coder: NSCoder) { fatalError() }
  static let calm = App.driven == nil ? 0.6 : 0
  override func accessibilityChildren() -> [Any]? { [yes, all, no].compactMap { $0 } }
  private var title: NSAttributedString { T.str("\(wish.who) wants to run a command", T.ui(13, medium: true), T.text, line: 20) }
  private var code: NSAttributedString { T.str(wish.command, T.mono(12), T.text, line: 18, wrap: true) }
  private var place: NSAttributedString { T.str("In \(wish.place), \((wish.folder as NSString).abbreviatingWithTildeInPath)", T.ui(12), T.dim, line: 18, wrap: true) }
  private var risk: NSAttributedString? { wish.risk.map { T.str($0, T.ui(12), T.orange, line: 18, wrap: true) } }
  private func high(_ s: NSAttributedString, _ w: CGFloat) -> CGFloat { s.boundingRect(with: NSSize(width: w, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height.rounded(.up) }
  func height(_ w: CGFloat) -> CGFloat { 16 + 20 + 10 + high(code, w - 56) + 16 + 10 + high(place, w - 32) + (risk.map { 4 + high($0, w - 32) } ?? 0) + 14 + 28 + 14 }
  override func setFrameSize(_ n: NSSize) {
    super.setFrameSize(n); layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 12, cornerHeight: 12, transform: nil); var x = n.width - 16, y = n.height - 42
    for b in [yes, all, no].compactMap({ $0 }) { let w = b.wanted.width; x -= w; b.frame = NSRect(x: x, y: y, width: w, height: 28); x -= 8 }; y = 0; needsDisplay = true
  }
  override func draw(_ d: NSRect) {
    let r = bounds.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke(); let w = bounds.width; var x: CGFloat = 16; if let l = wish.logo { l.at(16, 17); x = 42 }
    T.draw(title, NSRect(x: x, y: 16, width: w - x - 90, height: 20)); if more > 0 { T.draw(T.str("\(more) more", T.ui(12), T.quiet, line: 20), NSRect(x: w - 76, y: 16, width: 60, height: 20)) }
    let h = high(code, w - 56), box = NSRect(x: 16, y: 46, width: w - 32, height: h + 16); T.white(0.05).setFill(); box.round(8).fill(); T.draw(code, NSRect(x: 28, y: 54, width: w - 56, height: h + 2)); var y = box.maxY + 10
    let p = high(place, w - 32); T.draw(place, NSRect(x: 16, y: y, width: w - 32, height: p)); y += p + 4; if let k = risk { T.draw(k, NSRect(x: 16, y: y, width: w - 32, height: high(k, w - 32))) }
  }
  override func mouseDown(with e: NSEvent) {}
}

extension Shell {
  /// Shows the first question that waits, over the terminal. Settings and other pages lie above nothing that must be answered.
  func wish() {
    let w = desk.wishes.first; if want?.wish.id != w?.id || want == nil { want?.removeFromSuperview(); want = nil } else if want != nil { want?.removeFromSuperview(); want = nil }
    guard let w else { return }; let v = Want(w, more: desk.wishes.count - 1) { [weak self] yes, all in self?.desk.settle(w.id, yes, always: all) }; want = v; addSubview(v); putWish(); v.appear()
  }
  func putWish() { guard let v = want else { return }; let area = home ? NSRect(x: 0, y: 40, width: bounds.width, height: bounds.height - 48) : ground.frame, w = min(520, max(320, area.width - 32)), h = min(v.height(w), bounds.height - 60); v.frame = NSRect(x: (area.midX - w / 2).rounded(), y: area.maxY - h - 16, width: w, height: h) }
}
