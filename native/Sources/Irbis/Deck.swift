import AppKit
import IrbisCore

/// The terminals of the project you see: a strip of tabs, and splits inside each tab. The shells of other open projects keep running behind it.
@MainActor final class Deck: Pane {
  private let store: Store, clip: NSPasteboard, always: Bool, strip = Strip(), address = Hint(), runs = RunStrip(), history: History; private(set) var margins: [String: Margin] = [:]; var runStrip: RunStrip { runs }
  /// A mark in the margin was clicked.
  var point: (Item, NSRect) -> Void = { _, _ in }
  private(set) var tabs = Tabs(list: [], active: "", pane: ""), terms: [String: TermView] = [:], bars: [Divider] = [], find: Find?, opened: [String] = []
  private var project = "", born: [String: Date] = [:], dead: Set<String> = []
  var toast: (String, Bool) -> Void = { _, _ in }, titled: (String) -> Void = { _ in }
  private var tab: Int? { tabs.list.firstIndex { $0.id == tabs.active } }
  /// Every open project, in the order you opened them. `tabs` belongs to the one in front, the others wait here.
  private(set) var rooms: [String] = []; private var parked: [String: Tabs] = [:]; var front: String { project }
  func tabs(_ p: String) -> Tabs? { p == project ? tabs : parked[p] }
  private func put(_ t: Tabs, _ p: String) { if p == project { tabs = t; strip.show(t) } else { parked[p] = t }; keep(t, p) }
  /// Plain terminals can be open in several windows, so they have no file of their own.
  private func keep(_ t: Tabs, _ p: String) { if !p.isEmpty { if p != Shell.den { store.save(t, p) }; saved() } }; var saved: () -> Void = {}
  private func kept(_ p: String) -> Tabs? { p == Shell.den ? nil : store.tabs(p) }
  /// The project a terminal belongs to.
  func room(_ id: String) -> String? { rooms.first { tabs($0)?.at(id) != nil } }
  /// The terminal that has the keyboard, or had it last.
  var term: TermView? { terms[tabs.pane] }
  var visible: [TermView] { tab.map { tabs.list[$0].root.leaves.compactMap { terms[$0.id] } } ?? [] }

  /// Without a project around it, so there is nothing to point at.
  private let plain: Bool
  init(_ s: Store, _ h: History, clip c: NSPasteboard, always a: Bool, plain x: Bool = false) {
    plain = x; store = s; clip = c; always = a; history = h; super.init(); addSubview(strip); address.isHidden = true; addSubview(address); addSubview(runs); runs.isHidden = true; runs.hint = !x && !s.settings.pointed; runs.jump = { [unowned self] at in guard let (id, _) = terms.first(where: { $0.value.session.jump(to: at) }) else { return false }; if let i = tabs.list.firstIndex(where: { $0.root.leaves.contains { $0.id == id } }), tabs.list[i].id != tabs.active { go(i) }; return true }
    strip.pick = { [unowned self] in go($0) }; strip.close = { [unowned self] i in guard tabs.list.indices.contains(i) else { return }; let id = tabs.list[i].id; ask(tabs.list[i].root.leaves.map(\.id)) { [weak self] in if let n = self?.tabs.list.firstIndex(where: { $0.id == id }) { self?.closeTab(n) } } }; strip.add = { [unowned self] in newTab() }; strip.rename = { [unowned self] in rename($0) }; strip.others = { [unowned self] in closeOthers($0) }; strip.reopen = { [unowned self] in lastGone == nil ? nil : bringBack }
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---- open, save, quit ----

  func open(_ path: String) {
    closeFind(); if !project.isEmpty { save(); parked[project] = tabs }; if !rooms.contains(path) { rooms.append(path) }
    project = path; tabs = parked.removeValue(forKey: path) ?? kept(path) ?? { let t = fresh(path); return Tabs(list: [t], active: t.id, pane: t.root.leaves[0].id) }(); show(); guested()
  }
  /// Ends every shell of one project. Its tabs are there again when you open it next time.
  func leave(_ p: String) {
    guard let t = tabs(p) else { return }; if p == project { closeFind(); save(); project = ""; tabs = Tabs(list: [], active: "", pane: "") }; parked[p] = nil; rooms.removeAll { $0 == p }; for l in t.list.flatMap(\.root.leaves) { drop(l.id, stay: Remote.name(p) != nil) }; guested()
  }
  private func fresh(_ folder: String?) -> Tab { Tab(title: ((folder ?? project) as NSString).lastPathComponent, root: .term(id: UUID().uuidString, folder: folder)) }
  /// Before the shells of a project end: asks if a command still runs.
  func sure(_ p: String, _ then: @escaping () -> Void) { if Remote.name(p) != nil { return then() }; ask(tabs(p)?.list.flatMap(\.root.leaves).map(\.id) ?? [], then) }
  /// The helper that lets terminals go on without Irbis: what it has for this one from before, a terminal it should know, and one that is closed.
  var spared: (String) -> Keeper.Kept? = { _ in nil }, hold: (String, Session) -> Void = { _, _ in }, letGo: (String) -> Void = { _ in }, rejoin: (String, [String: String]) -> Void = { _, _ in }
  /// Starts the terminals that were kept, also those you do not see, so that none of them waits for a reader.
  func adopt(_ ids: Set<String>) { for p in rooms { for l in tabs(p)?.list.flatMap(\.root.leaves) ?? [] where ids.contains(l.id) { behind(l.id, l.folder) } } }
  /// Irbis closes, and what runs here goes on.
  func part(_ k: Keeper) { closeFind(); for (id, v) in terms { v.stop(); if !dead.contains(id), v.session.terminal != nil { k.note(id, v.session.pack()) } else { k.drop(id) } } }
  /// Ends every shell.
  func shut() { closeFind(); for id in Array(terms.keys) { drop(id, stay: true) } }

  // ---- after an update or a restart ----

  /// What must still be typed into terminals that came back, such as `claude --resume …`.
  private var words: [String: String] = [:], talk: [String: Past.Talk] = [:]
  func talks(_ claude: String, _ copilot: String) -> [String: Past.Talk] { talk.merging(terms.compactMapValues { $0.guest.flatMap { $0.far ? nil : $0 }?.talk(claude: claude, copilot: copilot) }.filter { $0.value.command(alone: true) != nil }) { $1 } }
  /// Puts back tabs, splits and folders. The shells of agents start by themselves, all others when you look at them.
  func bring(_ l: [String], _ t: [String: Tabs], _ who: [String: Past.Talk]) {
    for p in l { guard var x = t[p], x.sound else { continue }; if !rooms.contains(p) { rooms.append(p) }; if let now = tabs(p) { let ids = Set(now.list.flatMap(\.root.leaves).map(\.id)); x.list.removeAll { $0.root.leaves.contains { ids.contains($0.id) } }; x = Tabs(list: now.list + x.list, active: now.active, pane: now.pane) }; put(x, p); for id in x.list.flatMap(\.root.leaves).map(\.id) { talk[id] = who[id] } }
  }
  /// Once it is known which conversation each agent was in.
  func wake(_ p: Past) { for id in Array(talk.keys) { words[id] = p.windows.lazy.compactMap { $0.talks[id] }.first?.command(alone: p.alone(id)); if words[id] == nil { talk[id] = nil } }; wake() }
  /// One after the other, so that ten agents do not all start in the same second.
  private func wake() {
    guard let id = words.keys.first(where: { i in visible.contains { $0 === terms[i] } }) ?? words.keys.sorted().first, let c = words.removeValue(forKey: id) else { return }; defer { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.wake() } }
    guard let p = room(id), let l = tabs(p)?.list.flatMap(\.root.leaves).first(where: { $0.id == id }) else { return }; behind(id, l.folder); Task { [weak self] in _ = await self?.enter(c, in: id, if: {}); try? await Task.sleep(nanoseconds: 8_000_000_000); self?.talk[id] = nil }
  }
  /// Starts a shell that you do not see yet. It has the size it will have, so nothing is laid out twice.
  private func behind(_ id: String, _ folder: String?) {
    guard terms[id] == nil else { return }; make(id, folder, NSRect(x: 0, y: 36, width: max(600, bounds.width), height: max(400, bounds.height - 48))); if tab.map({ tabs.list[$0].root.leaves.contains { $0.id == id } }) != true { terms[id]?.removeFromSuperview(); margins[id]?.removeFromSuperview() }
  }
  /// Puts a command in as pasted text once the shell is ready, so that the shell does not complete or replace any of it, and presses Return. False when the shell is gone or busy.
  func enter(_ c: String, in id: String, if fine: () throws -> Void) async rethrows -> Bool {
    let end = Date().addingTimeInterval(15); while let s = terms[id]?.session, !(s.prompted ? s.idle : s.idle && s.heard > 0 && Date() > end.addingTimeInterval(-12)), Date() < end, !Task.isCancelled { try? await Task.sleep(nanoseconds: 50_000_000) }
    guard let s = terms[id]?.session else { return false }; try fine(); let n = s.commands; s.send("\u{15}"); s.paste(c); s.send("\r")
    let wait = Date().addingTimeInterval(2); while s.prompted, s.commands == n, Date() < wait, !Task.isCancelled { try? await Task.sleep(nanoseconds: 20_000_000) }; return true
  }
  /// `stay` is for terminals on a server: they go on there, and only the connection ends.
  private func drop(_ id: String, stay: Bool = false) { guard let v = terms.removeValue(forKey: id) else { return }; signs.removeValue(forKey: id)?.removeFromSuperview(); history.end(id, nil); born[id] = nil; dead.remove(id); v.stop(); if v.session.far != nil { v.session.leave(end: !stay) } else { v.session.hangUp() }; v.removeFromSuperview(); margins.removeValue(forKey: id)?.removeFromSuperview(); letGo(id); dropped(id); if v.guest != nil { guested() } }

  /// The terminal in which this conversation goes on right now.
  func holds(_ talk: String) -> String? { let h = homes(); return terms.first { $0.value.guest?.talk(claude: h.claude, copilot: h.copilot).id == talk }?.key }
  /// Types a command into a new tab, or into the only one while nothing has happened there.
  func begin(_ command: String, in folder: String) {
    if tabs.list.count == 1, let v = term, visible.count == 1, v.session.commands == 0, v.session.idle, v.guest == nil {} else { let t = fresh(folder); tabs.list.append(t); tabs.active = t.id; tabs.pane = t.root.leaves[0].id; show() }
    let id = tabs.pane; Task { [weak self] in _ = await self?.enter(command, in: id, if: {}) }
  }

  // ---- shells ----

  /// Restored tabs start their shell when they are first shown.
  private func make(_ id: String, _ folder: String?, _ r: NSRect) {
    let set = store.settings, old = spared(id), was = old.flatMap(Session.trail), s = Session(cols: was?.cols ?? 80, rows: was?.rows ?? 24, theme: .named(set.colors, light: set.light), scrollbackBytes: set.scrollbackBytes); s.apply(set); if let old { s.resume(old) }; let v = TermView(session: s, renderer: Renderer(scale: window?.backingScaleFactor ?? 2), board: clip, frame: r); v.always = always; terms[id] = v; addSubview(v, positioned: .below, relativeTo: nil); v.fit()
    let g = Margin(); margins[id] = g; addSubview(g, positioned: .above, relativeTo: v); g.frame = NSRect(x: r.minX, y: r.minY, width: Margin.width, height: r.height); g.pick = { [weak self] in self?.point($0, $1) }
    if !plain { v.looked = { [weak g, weak v] s in if let g, let v { g.show(s.map { (v.rect($0.rows), $0.item) }) } } }
    v.guested = { [weak self] in self?.guested() }; v.served = { [weak self] in self?.served($0) }; v.gotFocus = { [weak self] in guard let self else { return }; focused(id); if Remote.name(project) != nil { wandered() } }; v.troubled = { [weak self] in self?.toast($0, true) }; v.link = { [weak self] in self?.follow($0, id) }; v.carry = { [weak self] in self?.send($0, id) }; v.hovered = { [weak self, weak v] u in if let self, let v { self.show(u, v) } }
    v.closed = { [weak self, weak v] in guard let self, let v, self.dead.contains(id) else { return false }; let f = self.terms[id]?.session.cwd ?? folder, r = v.frame; self.drop(id); self.make(id, f, r); self.focus(); return true }
    s.bell = { [weak self] in self?.rang() }
    s.titleChanged = { [weak self, weak v] t in v?.title = t; if self?.tabs.pane == id { self?.titled(t) } }; s.shellChanged = { [weak self] in guard let self else { return }; told(id); if tabs.pane == id, Remote.name(project) != nil { wandered() } }
    s.commandStarted = { [weak self] c, d, at in self?.history.start(id, c, d, at: at) }; s.commandEnded = { [weak self, weak v] in v?.spoke($0); self?.history.end(id, $0); if self?.tabs.pane == id { self?.recent() } }
    s.ended = { [weak self, weak v] code in
      guard let self, let v, self.terms[id] === v else { return }; self.history.end(id, nil)
      // The last terminal stays, and so does one that failed at once, so you can read why.
      if Date().timeIntervalSince(self.born[id] ?? .distantPast) > 1, let r = self.room(id), self.tabs(r)!.list.flatMap(\.root.leaves).count > 1 { self.close(id, quiet: true) } else { self.dead.insert(id); s.feed("\r\n\u{1b}[2mThe shell ended\(code == 0 ? "" : " with code \(code)"). Press Return for a new one.\u{1b}[0m") }
    }
    if let n = room(id).flatMap(Remote.name) { return reach(n, id, folder, s, v, old != nil) }
    if old != nil { born[id] = Date(); if let c = s.lastCommand, c.exit == nil { history.start(id, c.command, was?.from, at: was?.at ?? 0) }; rejoin(id, s.pass); hold(id, s); v.back(); return }
    var env = ProcessInfo.processInfo.environment; if !set.shell.isEmpty, FileManager.default.isExecutableFile(atPath: set.shell) { env["SHELL"] = set.shell }; var dir: ObjCBool = false; let cwd = folder.flatMap { FileManager.default.fileExists(atPath: $0, isDirectory: &dir) && dir.boolValue ? $0 : nil } ?? project, mine = pass(id); born[id] = Date(); s.pass = mine
    do { try s.start(shell: env["SHELL"] ?? "/bin/zsh", cwd: cwd, env: ShellEnv.make(env, integration: Bundle.main.resourceURL.map { $0.path + "/shell" }, bin: Bundle.main.resourceURL.map { $0.path + "/bin" }).merging(mine) { $1 }); hold(id, s) } catch { dead.insert(id); s.feed("Irbis could not start your shell: \(error)\r\nPress Return to try again.\r\n") }
  }
  /// A terminal on a server. What runs there is not in the history of this Mac.
  private func reach(_ n: String, _ id: String, _ folder: String?, _ s: Session, _ v: TermView, _ kept: Bool) {
    s.commandStarted = nil; s.commandEnded = { [weak v] in v?.spoke($0) }; born[id] = Date(); if kept { hold(id, s); v.back(); return sign(id, s.far?.sign(n)) }
    // With the PATH of your shell, because ssh may start other programs that your config names.
    DispatchQueue.global(qos: .userInitiated).async { let e = LoginEnv.get(); DispatchQueue.main.async { [weak self, weak v] in
      guard let self, let v, terms[id] === v else { return }; let at = folder.flatMap { Remote.name($0) == nil ? $0 : nil }
      do { try s.start(link: Self.helper, server: n, id: id, folder: at, env: ShellEnv.make(e)); hold(id, s) } catch { dead.insert(id); s.feed("Irbis could not start its helper: \(error)\r\nPress Return to try again.\r\n") }
    } }
  }
  /// How the connection to a server stands, over the lower edge of its terminal, while something is wrong with it.
  private(set) var signs: [String: Hint] = [:]
  private func sign(_ id: String, _ t: String?) {
    guard let t, let v = terms[id] else { signs.removeValue(forKey: id)?.removeFromSuperview(); return }; if signs[id]?.text == t { return }; let new = signs[id] == nil, h = signs[id] ?? Hint(); signs[id] = h; h.text = t; if new { addSubview(h); h.appear() }; putSigns()
    NSAccessibility.post(element: v, notification: .announcementRequested, userInfo: [.announcement: t.replacingOccurrences(of: "**", with: ""), .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  private func putSigns() { for (id, h) in signs { guard let v = terms[id], v.superview === self else { h.isHidden = true; continue }; h.isHidden = false; let f = v.frame, s = h.wanted, w = min(s.width, f.width - 24); h.frame = NSRect(x: (f.midX - w / 2).rounded(), y: f.maxY - s.height - 12, width: w, height: s.height) } }
  static let helper = (Bundle.main.executableURL?.deletingLastPathComponent().path ?? "") + "/nokto-keep"
  /// A command started or ended, or the folder changed. Tab titles and saved folders follow.
  private func told(_ id: String) {
    guard let v = terms[id], let p = room(id), var all = tabs(p), let i = all.at(id) else { return }; var t = all.list[i]; let f = v.session.cwd; hold(id, v.session); if let n = Remote.name(p) { sign(id, v.session.far?.sign(n)); v.back() }
    if let f { t.root = t.root.map(id) { _ in .term(id: id, folder: f) } ?? t.root }; if t.id != all.active || all.pane == id { t.title = name(v) }; if t != all.list[i] { all.list[i] = t; put(all, p) }
  }
  /// Agents you started yourself, in the order of the tabs.
  var guested: () -> Void = {}, /// The terminal in front is another one, or it went somewhere on its server.
    wandered: () -> Void = {}
  func guests(_ p: String? = nil) -> [AgentList.Visitor] { let l = tabs(p ?? project)?.list ?? [], named = l.reduce(into: [String: String]()) { if let n = $1.name, $1.root.leaves.count == 1 { $0[$1.root.leaves[0].id] = n } }; return l.flatMap(\.root.leaves).compactMap { l in terms[l.id].flatMap { v in v.guest.map { AgentList.Visitor(id: l.id, name: named[l.id] ?? v.topic, tool: $0.name, logo: $0.logo, since: $0.since, working: v.pulse.working) } } } }
  /// Puts words into what an agent in a terminal has to type in, and goes there. You press Return yourself.
  func hand(_ id: String, _ t: String) -> Bool { guard let v = terms[id], v.guest != nil else { return false }; visit(id); v.session.paste(v.session.pasteIsSafe(t) ? t : t.components(separatedBy: .newlines).joined(separator: " ")); v.window?.makeFirstResponder(v); return true }
  /// Brings a terminal to the front.
  func visit(_ id: String) { guard let i = tabs.at(id) else { return }; tabs.active = tabs.list[i].id; tabs.pane = id; show() }
  /// How the last command went before, from the history.
  private func recent() {
    guard let l = term?.session.lastRun else { return runs.show("", []) }
    history.runs(l.command, l.cwd) { [weak self] r in guard let self, let n = self.term?.session.lastRun, n == l else { return }; self.runs.show(l.command, r) }
  }
  func pointed() { runs.hint = false }
  private func name(_ v: TermView) -> String { let c = v.session.lastCommand, run = v.session.far?.program ?? (c?.exit == nil ? c?.command.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ") : nil); return String((run?.isEmpty == false ? run! : (v.session.cwd as NSString?)?.lastPathComponent ?? "Terminal").prefix(60)) }
  private func save() { keep(tabs, project) }
  private func focused(_ id: String) { guard tabs.pane != id, visible.contains(where: { $0 === terms[id] }) else { return }; tabs.pane = id; closeFind(); titled(terms[id]?.title ?? ""); told(id); recent(); save() }

  // ---- your settings ----

  func restyle() { history.on = store.settings.history; terms.values.forEach { $0.restyle() } }
  func clearHistory() { history.clear(); recent() }
  private(set) var bells = 0
  private func rang() { bells += 1; guard !always else { return }; switch store.settings.bell { case "Sound": NSSound.beep(); case "Dock": if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }; default: break } }
  /// What still runs in these terminals, as told by the shell.
  private func running(_ ids: [String]) -> [String] { ids.compactMap { id in dead.contains(id) ? nil : terms[id]?.session.runs } }
  /// Closing by hand. Asks first when that would end a command.
  private func ask(_ ids: [String], _ then: @escaping () -> Void) {
    let r = running(ids); guard store.settings.closeWarning, let c = r.first, let w = window else { return then() }; let a = NSAlert(); a.messageText = r.count == 1 ? "End \(c.prefix(60))?" : "End \(r.count) running commands?"; a.informativeText = Remote.name(project).map { "Closing this tab stops it on \($0)." } ?? "Closing this terminal stops what runs in it."; a.addButton(withTitle: "Close"); a.addButton(withTitle: "Cancel"); a.beginSheetModal(for: w) { if $0 == .alertFirstButtonReturn { then() } }
  }
  /// Everything but this tab, after one question for all of it.
  private func closeOthers(_ i: Int) { guard tabs.list.indices.contains(i) else { return }; let id = tabs.list[i].id; ask(tabs.list.filter { $0.id != id }.flatMap(\.root.leaves).map(\.id)) { [weak self] in while let self, let n = tabs.list.firstIndex(where: { $0.id != id }) { closeTab(n) } } }
  /// Everything that runs on this Mac, for the question before Irbis quits. What runs on a server goes on there.
  var going: [String] { running(terms.filter { $0.value.session.far == nil }.keys.sorted()) }
  func closeByHand() { let id = tabs.pane; ask([id]) { [weak self] in self?.close(id) } }

  // ---- tabs and splits ----

  private func show() { closeFind(); place(); strip.show(tabs); save(); titled(term?.title ?? ""); recent(); focus(); if Remote.name(project) != nil { wandered() } }
  /// The same, for a change you did not make yourself: the keyboard and the search stay.
  private func settle() { place(); strip.show(tabs); save() }
  func focus() { if let t = term, !isHiddenOrHasHiddenAncestor { window?.makeFirstResponder(t) } }
  func place() {
    // The run strip lies in the empty edge below the terminal, whose place never changes. So it can come and go without a resize.
    let top: CGFloat = tabs.list.count > 1 || naming || tabs.list.first?.name != nil ? 36 : 0; strip.isHidden = top == 0; strip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 36); runs.frame = NSRect(x: 0, y: bounds.height - RunStrip.height - 2, width: bounds.width, height: RunStrip.height); guard bounds.width > 60, bounds.height > 60, let i = tab else { return }
    let p = tabs.list[i].root.place(NSRect(x: 0, y: top, width: bounds.width, height: bounds.height - top - 12)), folders = Dictionary(uniqueKeysWithValues: tabs.list[i].root.leaves.map { ($0.id, $0.folder) })
    // Taken out of the window, not just hidden: macOS keeps the picture of a hidden view, about 10 MB each.
    for (id, v) in terms where folders[id] == nil && v.superview != nil { v.removeFromSuperview(); margins[id]?.removeFromSuperview() }
    for (id, r) in p.terms { if let v = terms[id] { if v.frame != r { v.frame = r }; if v.superview == nil { addSubview(v, positioned: .below, relativeTo: nil) }; if let g = margins[id] { if g.superview == nil { addSubview(g, positioned: .above, relativeTo: v) }; g.frame = NSRect(x: r.minX, y: r.minY, width: Margin.width, height: r.height) } } else { make(id, folders[id] ?? nil, r) } }
    while bars.count > p.bars.count { bars.removeLast().removeFromSuperview() }; while bars.count < p.bars.count { let d = Divider(); bars.append(d); addSubview(d, positioned: .below, relativeTo: strip) }
    for (d, b) in zip(bars, p.bars) { d.row = b.row; d.frame = b.rect.insetBy(dx: b.row ? -3 : 0, dy: b.row ? 0 : -3); d.moved = { [unowned self] q, end in let q = convert(q, from: nil), at = b.row ? (q.x - b.whole.minX) / b.whole.width : (q.y - b.whole.minY) / b.whole.height; if let i = tab { tabs.list[i].root = tabs.list[i].root.resized(b.path[...], at); place(); if end { save() } } } }
    putSigns(); putFind()
  }
  override func setFrameSize(_ n: NSSize) { let old = bounds.size; super.setFrameSize(n); if n != old { place() } }
  func newTab() { guard !project.isEmpty else { return }; let t = fresh(store.settings.newTab == "Same folder" ? term?.session.cwd ?? project : project); tabs.list.append(t); tabs.active = t.id; tabs.pane = t.root.leaves[0].id; show() }
  /// A tab or a split that an agent asked for. Its shell starts at once, and what you see and where you type stay the same. Nil when there is no room.
  func add(to p: String, _ folder: String, beside at: String? = nil, down: Bool = false) -> String? {
    let id = UUID().uuidString, new = Tab(title: (folder as NSString).lastPathComponent, root: .term(id: id, folder: folder)); var t = tabs(p) ?? kept(p) ?? Tabs(list: [new], active: new.id, pane: id)
    if let at { guard let i = t.at(at), let v = terms[at], down ? v.frame.height >= 140 : v.frame.width >= 240, let r = t.list[i].root.map(at, { .split(row: !down, ratio: 0.5, a: $0, b: .term(id: id, folder: folder)) }) else { return nil }; t.list[i].root = r } else if t.at(id) == nil { t.list.append(new) }
    if !rooms.contains(p) { rooms.append(p) }; put(t, p); if p == project { settle() }
    behind(id, folder); return id
  }
  /// What a new terminal gets in its environment, and who hears that one is gone.
  var pass: (String) -> [String: String] = { _ in [:] }, dropped: (String) -> Void = { _ in }
  func split(row: Bool) {
    guard let i = tab, let v = term else { return }; guard row ? v.frame.width >= 240 : v.frame.height >= 140 else { return toast("There is no room to split this terminal.", false) }
    let id = UUID().uuidString, f = v.session.cwd ?? project; tabs.list[i].root = tabs.list[i].root.map(tabs.pane) { .split(row: row, ratio: 0.5, a: $0, b: .term(id: id, folder: f)) } ?? tabs.list[i].root; tabs.pane = id; show()
  }
  /// `quiet` leaves the keyboard where it is, unless what you see was closed.
  func close(_ id: String? = nil, quiet: Bool = false, note: Bool = true) {
    let id = id ?? tabs.pane; guard let p = room(id), var t = tabs(p) else { return }; if note { remember([id]) }; drop(id); let seen = p == project && t.at(id) == tab; t.remove(id) { let n = fresh(p); if gone.last?.ids.contains(id) == true { gone[gone.count - 1].stand = n.root.leaves[0].id }; return n }; guard p == project else { return put(t, p) }
    tabs = t; if let i = tab, let v = term { tabs.list[i].title = name(v) }; if seen || !quiet { show() } else { settle() }
  }
  func closeTab(_ i: Int) { guard tabs.list.indices.contains(i) else { return }; let l = tabs.list[i].root.leaves.map(\.id); remember(l); for id in l { close(id, note: false) } }

  // ---- closed by accident ----

  /// The last twenty tabs and splits that were closed, in memory only.
  private var gone: [Gone] = []; var lastGone: String? { gone.last?.room }; /// Where Claude Code and Copilot note which conversation is where.
    var homes: () -> (claude: String, copilot: String) = { ("", "") }, bringBack: () -> Void = {}
  private func remember(_ ids: [String]) {
    let h = homes(), t = ids.reduce(into: [String: Past.Talk]()) { m, id in if let x = talk[id] ?? terms[id]?.guest?.talk(claude: h.claude, copilot: h.copilot), x.command(alone: true) != nil { m[id] = x } }
    guard let p = ids.first.flatMap(room), let now = tabs(p), let g = Gone(ids, room: p, tabs: now, talks: t) else { return }; gone = Array((gone + [g]).suffix(20))
  }
  func skipGone() { _ = gone.popLast() }
  /// Brings the last one back: its place, its folders, its splits, its name, and the conversation of an agent that was in it. What ran in it has ended.
  func reopen() {
    guard let g = gone.last, g.room == project else { return }; skipGone(); let spare = g.stand.flatMap { s in tabs.list.first { $0.root.leaves.map(\.id) == [s] && $0.name == nil } != nil && terms[s]?.session.commands == 0 ? s : nil }
    g.back(in: &tabs); if let spare { drop(spare); tabs.remove(spare) { fresh(project) } }; show(); guard !g.talks.isEmpty else { return }
    // The other agents are asked about too, so that none of them loses its conversation to this one.
    let h = homes(); talk.merge(g.talks) { $1 }; let w = Past.Window(frame: [], rooms: rooms, front: project, home: false, tabs: rooms.reduce(into: [:]) { $0[$1] = tabs($1) }, talks: talks(h.claude, h.copilot)), p = Past(at: 0, end: .quit, windows: [w], cards: [])
    Task { [weak self] in let q = await Task.detached { p.resolved() }.value; self?.wake(q) }
  }

  // ---- names of your own ----

  private var naming = false
  func rename(_ i: Int? = nil) {
    guard let i = i ?? tab, tabs.list.indices.contains(i) else { return }; closeFind(); let id = tabs.list[i].id; naming = true; place(); strip.show(tabs)
    strip.edit(i) { [weak self] t, byKey in guard let self else { return }; naming = false; if let t, let n = tabs.list.firstIndex(where: { $0.id == id }) { tabs.list[n].call(t) }; if byKey { show() } else { settle(); guested() } }
  }
  func go(_ i: Int) { guard tabs.list.indices.contains(i) else { return }; let t = tabs.list[i]; if t.id != tabs.active { tabs.active = t.id; tabs.pane = t.root.leaves[0].id }; show() }
  func step(_ n: Int) { if let i = tab { go((i + n + tabs.list.count) % tabs.list.count) } }
  func nextPane() { guard let i = tab else { return }; let l = tabs.list[i].root.leaves, k = l.firstIndex { $0.id == tabs.pane } ?? 0; if let v = terms[l[(k + 1) % l.count].id] { window?.makeFirstResponder(v) } }

  // ---- links ----

  /// Only web addresses are ever opened, whatever a program prints.
  private func follow(_ s: String, _ id: String) { guard let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return }; if Address.local(u) { if let n = room(id).flatMap(Remote.name) { return lend(u, n) }; return local(u) }; outside(s) }
  /// A web address of the server itself, such as localhost:3000. It opens in your browser, over the same connection.
  private func lend(_ u: URL, _ n: String) {
    let port = u.port ?? (u.scheme == "https" ? 443 : 80); var c = URLComponents(url: u, resolvingAgainstBaseURL: false); c?.host = "localhost"; let to = c?.string ?? u.absoluteString
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try Remote.lend(port, of: n, plain: u.scheme != "https") }; DispatchQueue.main.async { [weak self] in switch r { case .success: self?.outside(to); case .failure(let e): self?.toast("\(e)", true) } } }
  }
  /// Files for a program on a server. It gets the path they have there.
  private func send(_ l: [String], _ id: String) {
    guard let n = room(id).flatMap(Remote.name), let v = terms[id] else { return }; guard let s = v.session.far?.state, s == .on || s == .plain else { return toast("Not connected to \(n), so nothing was sent.", true) }; toast(l.count == 1 ? "Sending \((l[0] as NSString).lastPathComponent) to \(n)" : "Sending \(l.count) files to \(n)", false)
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try l.map { try Remote.send($0, to: n) } }; DispatchQueue.main.async { [weak self, weak v] in switch r { case .success(let p): v?.put(Dropped.words(p)); case .failure(let e): self?.toast("\(e)", true) } } }
  }
  var served: ([URL]) -> Void = { _ in }, local: (URL) -> Void = { _ in }
  func outside(_ s: String) { guard let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return }; if always { opened.append(s) } else { NSWorkspace.shared.open(u) } }
  /// Shows where a link goes when its text does not say.
  private func show(_ u: String?, _ v: TermView) { address.isHidden = u == nil; if let u { address.text = u.replacingOccurrences(of: "**", with: "* *"); let s = address.wanted, f = v.frame; address.frame = NSRect(x: f.minX + 12, y: f.maxY - 48, width: min(s.width, f.width - 24), height: 36) } }

  // ---- search ----

  func openFind() { if find == nil, let v = term { let f = Find(v.session); f.done = { [unowned self] in closeFind(); focus() }; find = f; addSubview(f); putFind(); f.appear() }; find?.focus() }
  func closeFind() { guard let f = find else { return }; find = nil; f.end(); f.removeFromSuperview() }
  private func putFind() { if let f = find, let v = term { let w = min(340, v.frame.width - 24); f.frame = NSRect(x: v.frame.maxX - w - 12, y: v.frame.minY + 8, width: w, height: 38) } }
}

/// The line between two terminals. Wider than it looks, so it is easy to grab.
final class Divider: Pane {
  var row = true { didSet { if row != oldValue { window?.invalidateCursorRects(for: self); needsDisplay = true } } }; var moved: (NSPoint, Bool) -> Void = { _, _ in }
  override func draw(_ d: NSRect) { T.border.setFill(); (row ? NSRect(x: 3, y: 0, width: 1, height: bounds.height) : NSRect(x: 0, y: 3, width: bounds.width, height: 1)).fill() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); needsDisplay = true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: row ? .resizeLeftRight : .resizeUpDown) }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {}
  override func mouseDragged(with e: NSEvent) { moved(e.locationInWindow, false) }; override func mouseUp(with e: NSEvent) { moved(e.locationInWindow, true) }
}

final class Strip: Pane {
  var pick: (Int) -> Void = { _ in }, close: (Int) -> Void = { _ in }, add: () -> Void = {}, rename: (Int) -> Void = { _ in }, others: (Int) -> Void = { _ in }, reopen: () -> (() -> Void)? = { nil }
  private var editor: (id: String, box: NameBox, done: (String?, Bool) -> Void)?
  private var items: [(tab: Button, close: Button)] = [], now = Tabs(list: [], active: "", pane: ""), over = -1
  private lazy var plus = Button("", .ghost, label: "New tab") { [weak self] in self?.add() }
  override init() { super.init(); plus.picture = T.icon("plus", T.dim); Shortcuts.tip(plus, "New tab", "New Tab"); addSubview(plus); setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel("Terminal tabs") }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ t: Tabs) {
    now = t; while items.count > t.list.count { let i = items.removeLast(); i.tab.removeFromSuperview(); i.close.removeFromSuperview() }
    while items.count < t.list.count { let k = items.count, b = Button("", .row) { [unowned self] in if let e = NSApp.currentEvent, e.type == .leftMouseUp, e.clickCount == 2 { rename(k) } else { pick(k) } }, c = Button("", .ghost) { [unowned self] in close(k) }; c.picture = T.icon("x", T.dim, 12); b.hover = { [unowned self] in over = k; lay() }; b.unhover = { [unowned self] in if over == k { over = -1; lay() } }; b.setAccessibilityRole(.radioButton); addSubview(b); addSubview(c); items.append((b, c)) }
    for (i, x) in t.list.enumerated() { let on = x.id == t.active; items[i].tab.title = x.shown; items[i].tab.on = on && t.list.count > 1; items[i].tab.color = on ? T.text : T.dim; items[i].tab.setAccessibilityValue(on ? 1 : 0); items[i].close.setAccessibilityLabel("Close \(x.shown)") }; if let e = editor, !t.list.contains(where: { $0.id == e.id }) { finish(nil, false) }; lay()
  }
  private func lay() {
    let n = CGFloat(max(1, items.count)), w = max(44, min(180, ((bounds.width - 48) / n).rounded(.down))); var x: CGFloat = 6
    for (i, b) in items.enumerated() { b.tab.frame = NSRect(x: x, y: 5, width: w - 2, height: 26); b.close.frame = NSRect(x: x + w - 25, y: 8, width: 20, height: 20); b.close.isHidden = w < 70 || items.count == 1 || !(i == over || now.list.indices.contains(i) && now.list[i].id == now.active); x += w }
    plus.frame = NSRect(x: min(x + 2, bounds.width - 34), y: 5, width: 26, height: 26)
    if let e = editor, let i = now.list.firstIndex(where: { $0.id == e.id }) { let f = items[i].tab.frame, n = min(max(160, f.width), bounds.width - 12); e.box.frame = NSRect(x: min(f.minX, bounds.width - n - 6), y: f.minY, width: n, height: f.height) }
  }

  // ---- your own name on a tab ----

  /// You type right on the tab. Return and a click elsewhere keep it, Escape does not. An empty name gives the tab its automatic one back.
  func edit(_ i: Int, _ done: @escaping (String?, Bool) -> Void) {
    finish(nil, false); let t = now.list[i], b = NameBox(t.shown, hint: t.title); editor = (t.id, b, done); b.done = { [weak self] in self?.finish($0, $1) }; addSubview(b); lay(); b.begin()
  }
  private func finish(_ t: String?, _ byKey: Bool) { guard let e = editor else { return }; editor = nil; e.box.done = { _, _ in }; e.box.removeFromSuperview(); e.done(t, byKey) }
  override func menu(for e: NSEvent) -> NSMenu? {
    let p = convert(e.locationInWindow, from: nil); guard let i = items.firstIndex(where: { $0.tab.frame.contains(p) }) else { return nil }
    let m = NSMenu(); m.addItem(Choose("Rename…") { [weak self] in self?.rename(i) }); if let r = reopen() { m.addItem(Choose("Reopen Closed Tab", r)) }; m.addItem(.separator()); m.addItem(Choose("Close") { [weak self] in self?.close(i) }); if items.count > 1 { m.addItem(Choose("Close Others") { [weak self] in self?.others(i) }) }; return m
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); lay() }
}

/// One entry of a menu that says itself what it does.
final class Choose: NSMenuItem {
  private var act: () -> Void = {}
  convenience init(_ t: String, _ a: @escaping () -> Void) { self.init(title: t, action: #selector(run), keyEquivalent: ""); target = self; act = a }
  @objc private func run() { act() }
}
/// The field on a tab while you name it.
final class NameBox: Pane {
  private let field: Field; var done: (String?, Bool) -> Void = { _, _ in }
  init(_ now: String, hint: String) {
    field = Field(hint, label: "Name of this tab"); super.init(); field.stringValue = now; addSubview(field)
    field.key = { [unowned self] c, _ in switch c { case #selector(insertNewline(_:)), #selector(insertTab(_:)): done(field.stringValue, true); case #selector(cancelOperation(_:)): done(nil, true); default: return false }; return true }
    field.ended = { [weak self] in guard let self else { return }; done(field.stringValue, false) }
  }
  required init?(coder: NSCoder) { fatalError() }
  /// The whole name is selected, so that you can type a new one right away.
  func begin() { field.focus() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); field.frame = NSRect(x: 9, y: 5, width: max(20, n.width - 18), height: 17); needsDisplay = true }
  override func draw(_ d: NSRect) { T.float.setFill(); bounds.round(6).fill(); T.text.setStroke(); let p = bounds.insetBy(dx: 0.5, dy: 0.5).round(6); p.lineWidth = 1; p.stroke() }
}

/// Searches one terminal, scrollback included. Enter goes back in time, Shift Enter forward.
final class Find: Pane {
  private let s: Session, input = Field("Search", label: "Search the terminal"); private(set) var note = ""; var done: () -> Void = {}
  private lazy var up = Button("", .ghost, label: "Older match") { [weak self] in self?.step(true) }
  private lazy var down = Button("", .ghost, label: "Newer match") { [weak self] in self?.step(false) }
  private lazy var x = Button("", .ghost, label: "Close search") { [weak self] in self?.done() }
  init(_ s: Session) {
    self.s = s; super.init(); fill = T.rgb(0x2C2C2C); layer?.cornerRadius = 10; layer?.shadowOpacity = 0.4; layer?.shadowRadius = 12; layer?.shadowOffset = CGSize(width: 0, height: 4); up.picture = T.icon("chevron-up", T.dim); down.picture = T.icon("chevron-down", T.dim); x.picture = T.icon("x", T.dim); [input, up, down, x].forEach(addSubview)
    input.typed = { [unowned self] in s.find(input.stringValue) { [weak self] in self?.tell($0, $1) } }
    input.key = { [unowned self] c, f in switch c { case #selector(NSResponder.insertNewline(_:)): step(!f.contains(.shift)); return true; case #selector(NSResponder.cancelOperation(_:)): done(); return true; case #selector(NSResponder.moveUp(_:)): step(true); return true; case #selector(NSResponder.moveDown(_:)): step(false); return true; default: return false } }
  }
  required init?(coder: NSCoder) { fatalError() }
  private func step(_ older: Bool) { if !input.stringValue.isEmpty { s.findStep(older: older) { [weak self] in self?.tell($0, $1) } } }
  private func tell(_ i: Int?, _ n: Int) { note = input.stringValue.isEmpty ? "" : n == 0 ? "None" : "\((i ?? 0) + 1) of \(n)"; needsDisplay = true; if !note.isEmpty { NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: note, .priority: NSAccessibilityPriorityLevel.medium.rawValue]) } }
  func focus() { input.focus() }
  func end() { s.endFind() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let w = n.width; layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil); x.frame = NSRect(x: w - 32, y: 7, width: 24, height: 24); down.frame = NSRect(x: w - 58, y: 7, width: 24, height: 24); up.frame = NSRect(x: w - 84, y: 7, width: 24, height: 24); input.frame = NSRect(x: 12, y: 10, width: max(40, w - 180), height: 18); needsDisplay = true }
  override func draw(_ d: NSRect) { let t = T.str(note, T.ui(12), T.dim, line: 18), n = min(80, t.size().width.rounded(.up)); T.draw(t, NSRect(x: bounds.width - 90 - n, y: 10, width: n + 1, height: 18)) }
  override func mouseDown(with e: NSEvent) { focus() }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}
