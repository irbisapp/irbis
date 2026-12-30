import AppKit
import IrbisCore

/// What all windows share: your settings and agents, your phone, Chrome, updates and notifications. A window adds its terminals and what you look at.
@MainActor final class Base {
  let store: Store, manager: Manager, history: History, clip: NSPasteboard, always: Bool
  /// Every window, also one you closed: what runs in it goes on, and it comes back as it was.
  private(set) var shells: [Shell] = []; private weak var last: Shell?
  /// The window you used last.
  var front: Shell? { last ?? shells.first }
  var updates: Updater?, /// The version you do not want to hear about again until Irbis is opened anew.
    later = ""
  private var watch: Watch?, minute: Timer?
  init(_ s: Store, clip c: NSPasteboard, always a: Bool) {
    store = s; manager = Manager(s); history = History(s.home + "/history.jsonl"); clip = c; always = a
    manager.changed = { [unowned self] c in shells.forEach { $0.changed(c) }; tray.tick(); save(); chaser.tick() }; manager.removed = { [unowned self] id in shells.forEach { $0.removed(id) }; tray.tick() }; manager.filesChanged = { [unowned self] in shells.forEach { $0.beside?.refresh() } }; manager.limitsChanged = { [unowned self] in limits() }
    manager.attention = { [unowned self] c, a in notes.add(Note(c, a)) }; manager.away = { NSApp.isActive == false }; manager.note = { [unowned self] n in if NSApp.isActive || always { front?.say("\(n.title). \(n.body)") }; notes.add(n) }
    if let r = Bundle.main.resourceURL { manager.bin = r.path + "/bin"; manager.makePage = { Site(mine: false) } }
    watch = Watch(line.limits) { [unowned self] d, at in manager.terminal(d, at: at) }
    let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self, self.store.settings.bars, NSApp.isActive { self.look("codex", after: 600) } } }; t.tolerance = 10; RunLoop.main.add(t, forMode: .common); minute = t
  }

  // ---- windows ----

  /// Makes a window. Set by the app, which owns them.
  var make: ([Double]?) -> Shell = { _ in fatalError() }, /// A window without anything in it went away for good.
    gone: (Shell) -> Void = { _ in }
  func add(_ s: Shell) { shells.append(s); last = s; s.need(gitless); s.showUpdate(updates?.state ?? .none) }
  func came(_ s: Shell) { last = s }
  func show(_ s: Shell) {
    last = s; s.closed = false; guard let w = s.window else { return }; w.deminiaturize(nil); if always { w.orderFrontRegardless() } else { w.makeKeyAndOrderFront(nil) }; s.glass(); s.lights(); s.focusTerm(); s.term?.redraw()
  }
  /// Everything you closed is in front again, the last one on top.
  func reopen() { let l = shells.filter(\.closed), f = front; for s in l where s !== f { show(s) }; if let f { show(f) } }
  /// The red button. What runs goes on, and an empty window has nothing to keep.
  func closed(_ s: Shell) {
    s.closed = true; s.closePoint(); if last === s, let n = shells.last(where: { !$0.closed }) { last = n }
    if s.deck.rooms.isEmpty, shells.count > 1 { shells.removeAll { $0 === s }; if last === s { last = shells.last }; s.end(); gone(s) }; save()
  }
  /// The window that has this project open. It is never open twice, except for plain terminals.
  func has(_ p: String, but me: Shell? = nil) -> Shell? { p == Shell.den ? nil : shells.first { $0 !== me && $0.deck.rooms.contains(p) } }

  /// Your open pull requests.
  private(set) lazy var following: Following = { let f = Following(); f.on = store.settings.follow
    f.changed = { [unowned self] in shells.forEach { $0.followed() }; tray.tick(); chaser.tick() }; f.turned = { [unowned self] p in tell(p, "Pull request #\(p.number): \(p.status.word.lowercased())", p.checks == .failed ? .failed : .needsMe) }
    f.ended = { [unowned self] p, s in manager.ended(p.link, s); chaser.over(p.link); shells.forEach { if $0.details.what == .pull(p.link) { $0.closeDetails() } }; tell(p, "Pull request #\(p.number) was \(s)", .done) }; return f }()
  /// The pull requests you handed over until they are green.
  private(set) lazy var chaser: Chaser = { let c = Chaser(manager, following); c.changed = { [unowned self] in shells.forEach { if case .pull? = $0.details.what { $0.details.fed() } }; tray.tick() }
    c.told = { [unowned self] c, t, k in if NSApp.isActive || always { front?.say(t, bad: false) }; note(c.link, Note(k, t, c.end == nil ? c.title : c.why)) }; return c }()
  private func tell(_ p: Pull, _ t: String, _ k: Note.Kind) { if NSApp.isActive || always { front?.say(t, bad: k == .failed) }; note(p.link, Note(k, t, p.title)) }
  private func note(_ link: String, _ n: Note) { if left != nil { heard.append((link, n)) }; notes.add(n) }
  /// When you stopped looking, what waited for you then, and what was said about pull requests since.
  var left: Double?, before = Set<String>(), heard: [(String, Note)] = []
  /// Whether the tour comes by itself. Never in a test that did not ask for it.
  let guides = App.driven == nil || ProcessInfo.processInfo.environment["IRBIS_TOUR"] == "1"
  private func watchYou() {
    let app = NotificationCenter.default, mac = NSWorkspace.shared.notificationCenter, lock = DistributedNotificationCenter.default(), go = { [weak self] (_: Notification) in MainActor.assumeIsolated { self?.leaves() } as Void }, back = { [weak self] (_: Notification) in MainActor.assumeIsolated { if NSApp.isActive { self?.returns() } } as Void }
    app.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: go); app.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: back)
    for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { mac.addObserver(forName: n, object: nil, queue: .main, using: go) }; for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { mac.addObserver(forName: n, object: nil, queue: .main, using: back) }
    lock.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: go); lock.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: back)
  }
  /// The projects that are open somewhere. Plain terminals and servers have none.
  func follow() { following.watch(Set(shells.flatMap(\.deck.rooms).filter { $0 != Shell.den && Remote.name($0) == nil } + shells.compactMap { $0.away.flatMap { $0.hosted ? $0.path : nil } })) }
  /// The mark in the menu bar.
  private(set) lazy var tray = Tray(self)
  /// The terminal that drops down over any app.
  private(set) lazy var quick = Quick(self)

  // ---- what was open last time ----

  /// Waits on the first screen until you want it back.
  private(set) var past: Past? { didSet { shells.forEach { $0.count(); $0.welcome.past = past.map(Shell.told) } } } // also in a window that shows something else by now
  /// Why Irbis closes, for the next start.
  var ending = Past.End.quit; private var quiet = false, waiting = false
  /// The window you used last is the last in the list, so it comes back on top.
  private func now(_ e: Past.End) -> Past { Past(at: Date().timeIntervalSince1970, end: e, windows: (shells.filter { $0 !== front } + [front].compactMap { $0 }).compactMap { $0.past(claudeHome, copilotHome) }, cards: manager.every.filter { [.working, .needsMe, .queued].contains($0.state) }.map(\.id), quick: quick.deck?.tabs(Shell.den)) }
  /// A moment after something opened, closed or moved. Not right after bringing things back, so that what was saved outlives a crash.
  func save() { follow(); guard !waiting, !quiet else { return }; waiting = true; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in guard let self, waiting else { return }; waiting = false; if !quiet { store.note(now(.open)) } } }
  /// The first moment. Gives back whether windows came back by themselves.
  func start(_ asked: String?) -> Bool {
    link.start(); let old = store.past(), waits = Keeper.waits(room); if let old, old.end == .open { askAboutCrash(Date(timeIntervalSince1970: old.at - 1)) }; guard let old else { if waits { Keeper.finish(room) }; return false }
    let r = asked == nil || old.end != .quit, again = r && old.returns(store.settings.opens == "Last session") || waits && old.tries < 2; store.fresh(); if again { bring(old); return true }; past = old; return false
  }
  func again() { guard let p = past else { return }; bring(p); past = nil }
  private func bring(_ p: Past) {
    store.trying(p); let (all, done) = Keeper.waits(room) ? Keeper.waiting(room) : ([], {}); kept = Dictionary(all.map { ($0.id, $0) }) { $1 }; let ids = Set(kept.keys); quiet = true; DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in guard let self else { return }; quiet = false; store.forget(); save() }
    var first = shells.first { $0.deck.rooms.isEmpty }; for w in p.windows { let s = first ?? make(w.frame); if s === first, let n = s.window { App.seat(n, w.frame) }; first = nil; s.bring(w); s.deck.adopt(ids); show(s) }; if let q = p.quick, q.sound, q.list.contains(where: { $0.root.leaves.contains { ids.contains($0.id) } }) { quick.bring(q, ids) }
    // Whatever has no place anymore ends. The helper of last time ends once the new one knows them all.
    for k in kept.values where k.terminal >= 0 { close(k.terminal) }; kept = [:]; if !all.isEmpty { helper(); done() }; back = p.cards; Task { let q = p.windows.contains { !$0.talks.isEmpty } ? await Task.detached { p.resolved() }.value : p; shells.forEach { $0.deck.wake(q) } }; if restored { cards() }
  }
  private var back: [String] = [], restored = false
  /// Agents of Irbis's own go on where they were stopped.
  private func cards() { let l = back; back = []; for id in l { guard let c = manager.card(id) else { continue }; if c.state == .queued { manager.unpause(id) } else if c.state == .failed, c.failure?.kind == .interrupted { try? manager.resume(id) } } }
  func boot() { let g = guide, l = line, h = store.home; DispatchQueue.global(qos: .utility).async { g.renew(); Move.tidy(h, l) }; if !always { watchYou() }; quick.listen(); tray.tick(); Task { await manager.restore(); restored = true; if store.settings.phoneOn { phone.start() }; shells.forEach { $0.refill() }; tray.tick(); findTools(); cards() } }
  func quit() {
    store.note(now(ending)); quiet = true; link.stop(); phone.quit(); let k = keeps ? helper() : nil; for s in shells { s.end(k) }; quick.end(k); if let k { k.leave() } else { keeper?.end(); if Keeper.waits(room) { Keeper.finish(room) } }; leaveRest() }

  // ---- going on while Irbis is closed ----

  private var keeper: Keeper?, calling = false; private var room: String { store.home + "/keep" }
  /// Terminals from before that have not found their place yet.
  private(set) var kept: [String: Keeper.Kept] = [:]
  /// Whether what runs goes on after Irbis closes: always after an update, otherwise as you said when you quit.
  var stay: Bool?; private var keeps: Bool { ending == .update || (ending == .quit && stay == true) }
  func lend(_ d: Deck) { d.spared = { [unowned self] in kept.removeValue(forKey: $0) }; d.hold = { [unowned self] in hold($0, $1) }; d.letGo = { [unowned self] in keeper?.drop($0); held.remove($0) } }
  private var held = Set<String>(), soon = Set<String>()
  private func hold(_ id: String, _ s: Session) {
    guard let k = keeper else { if !calling { calling = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.call() } }; return }
    guard let t = s.terminal else { return }; if held.insert(id).inserted { k.add(id, t, s.note()) }
    // A moment later the prompt is there, and many commands in a row cost one note.
    guard soon.insert(id).inserted else { return }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self, weak s] in guard let self else { return }; soon.remove(id); if let s, held.contains(id), !quiet, s.terminal != nil { keeper?.note(id, s.note()) } }
  }
  /// Starts the helper a second after the first terminal, so that opening Irbis does not wait for it.
  private func call() { guard keeper == nil else { return }; let r = room; DispatchQueue.global(qos: .utility).async { let k = Self.made(r); DispatchQueue.main.async { [weak self] in guard let self, keeper == nil else { k?.end(); return }; keeper = k; if k != nil { tell() } } } }
  nonisolated private static func made(_ room: String) -> Keeper? { (Bundle.main.executableURL?.deletingLastPathComponent().path).flatMap { Keeper(program: $0 + "/irbis-keep", room: room) } }
  /// The helper, now. Nil when macOS does not let it start.
  @discardableResult private func helper() -> Keeper? { if keeper == nil { keeper = Self.made(room) }; if keeper != nil { tell() }; return keeper }
  private func tell() { for d in shells.map(\.deck) + [quick.deck].compactMap({ $0 }) { for (id, v) in d.terms where !held.contains(id) { hold(id, v.session) } } }
  /// What still runs in all terminals, for the question when you quit.
  var going: [String] { (shells.map(\.deck) + [quick.deck].compactMap { $0 }).flatMap(\.going) }
  /// You quit while something runs: does it go on? `then` is called unless you cancel.
  func leaving(_ then: @escaping () -> Void) {
    let l = going; guard ending == .quit, stay == nil, !l.isEmpty else { return then() }; switch store.settings.quits { case "Keep": stay = true; return then(); case "Stop": stay = false; return then(); default: break }
    let a = NSAlert(); a.messageText = l.count == 1 ? "Keep \(l[0].prefix(60)) running?" : "Keep \(l.count) commands running?"
    a.informativeText = (l.count == 1 ? "It goes on" : "They go on") + " in the background while Irbis is closed. Open Irbis again and your tabs are back as they were. Shutting down or restarting your Mac ends " + (l.count == 1 ? "it." : "them.")
    a.addButton(withTitle: "Keep Running"); a.addButton(withTitle: l.count == 1 ? "Stop It" : "Stop Them"); a.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
    let done = { [weak self] (r: NSApplication.ModalResponse) in guard r != .alertThirdButtonReturn, r == .alertFirstButtonReturn || r == .alertSecondButtonReturn else { return }; self?.stay = r == .alertFirstButtonReturn; DispatchQueue.main.async(execute: then) }
    if let w = front?.window, w.isVisible, !w.isMiniaturized { a.beginSheetModal(for: w, completionHandler: done) } else { done(a.runModal()) }
  }
  private func leaveRest() { history.flush(); manager.shutdown(); Tracked.stopAll() }

  // ---- your settings ----

  /// Every setting goes through here, so what it changes is on screen at once.
  func change(_ f: (inout Settings) -> Void) {
    let was = store.settings; var n = was; f(&n); guard n != was else { return }; store.settings = n; if n.agents != was.agents { manager.setLimit(n.agents) }; if n.saver != was.saver { manager.setSaver(n.saver) }; if n.light != was.light { Shell.wear(n.light) }; if n.see != was.see || n.light != was.light { shells.forEach { $0.glass() }; quick.glass() }; if n.updates != was.updates { updates?.auto(n.updates) }; if n.keys != was.keys { Shortcuts.apply(n.keys) }
    let style = { (s: Settings) in [s.theme, s.font, "\(s.safeSize)", "\(s.safeLine)", s.colors, "\(s.looks)", s.cursor, "\(s.blink)", "\(s.scrollback)", s.optionKey, "\(s.copyOnSelect)", "\(s.pasteWarning)", "\(s.history)"] }; if style(n) != style(was) { shells.forEach { $0.restyle() }; quick.restyle() }
    if n.quick != was.quick || n.quickCode != was.quickCode, !quick.listen() { front?.say("macOS does not allow these keys here. Try others.", bad: true) }
    if n.showsCubs != was.showsCubs { shells.forEach { $0.agents.restyle(); $0.details.layOut(); $0.racing?.build(); $0.trailing?.build() } }
    if n.follow != was.follow { following.on = n.follow }; if n.tray != was.tray { tray.tick() }; if n.bars != was.bars { limits(); if n.bars { look("codex", after: 600) } }
  }

  // ---- limits and use ----

  func limits() { shells.forEach { $0.bar.meter.tick(); $0.panel?.build() } }
  /// Claude's limits come with its answers. The other tools are asked.
  static func claude(_ id: String) -> Bool {
    #if IRBIS_DRIVER
    if id == "fake" { return true }
    #endif
    return id == "claude"
  }
  /// The agents this person has, with what is known about their limits.
  var agents: [Meter.Agent] { let now = Date().timeIntervalSince1970; return store.tools.filter(\.signedIn).map { t in Meter.Agent(id: t.id, name: t.name, rows: Self.claude(t.id) ? store.limits?.rows(now) ?? [] : store.reports[t.id]?.rows(now) ?? [], old: now - (stamp(t.id) ?? 0) > 1800) } }
  func stamp(_ id: String) -> Double? { Self.claude(id) ? store.limits?.at : store.reports[id]?.at }
  func plan(_ id: String) -> String? { Self.claude(id) ? store.tools.first { $0.id == id }?.plan : store.reports[id]?.plan }
  func noLimits(_ a: Meter.Agent) -> String {
    if Self.claude(a.id) { return line.on ? "Limits come with Claude's next answer." : "Claude reports its limits while an agent runs." }; if looking.contains(a.id), store.reports[a.id] == nil { return "Asking \(a.name)" }
    return silent.contains(a.id) && store.reports[a.id] == nil ? "\(a.name) did not answer." : "\(a.name) does not tell other apps about limits."
  }
  private var looking = Set<String>(), silent = Set<String>()
  /// Asks the agent's own tool, and only when there is something to ask.
  func look(_ id: String, after s: Double = 60) {
    guard Report.can(id), store.tools.contains(where: { $0.id == id && $0.signedIn }), !looking.contains(id), Date().timeIntervalSince1970 - (store.reports[id]?.at ?? 0) > s else { return }; looking.insert(id); silent.remove(id)
    DispatchQueue.global(qos: .userInitiated).async {
      #if IRBIS_DRIVER
      let r = ProcessInfo.processInfo.environment["IRBIS_REPORTS"].flatMap { FileManager.default.contents(atPath: "\($0)/\(Guest.logo(id)).json") }.flatMap { try? JSONDecoder().decode(Report.self, from: $0) } // Never your real account.
      #else
      let r = Report.ask(id)
      #endif
      DispatchQueue.main.async { self.looking.remove(id); if let r { self.store.reports[id] = r } else { self.silent.insert(id) }; self.limits() }
    }
  }
  struct Use { var count = 0, tokens = 0, cost = 0.0, working = 0, open = 0, busy = 0, last: [Card] = [] }
  /// What one agent does and did here: Irbis's own agents of the last week, and the ones in your terminals.
  func use(_ id: String) -> Use {
    let week = Date().timeIntervalSince1970 - 7 * 86400, mine = manager.every.filter { $0.model.tool == id && ($0.startedAt ?? 0) > week }, used = mine.filter { ($0.usage?.total ?? 0) > 0 }.sorted { ($0.startedAt ?? 0) > ($1.startedAt ?? 0) }, g = shells.flatMap { s in s.deck.rooms.flatMap { s.deck.guests($0) } }.filter { Guest.tool($0.logo) == id }, busy = g.filter(\.working).count
    return Use(count: mine.count, tokens: used.reduce(0) { $0 + $1.usage!.total }, cost: used.reduce(0) { $0 + ($1.usage!.cost ?? 0) }, working: mine.filter { $0.state == .working }.count + busy, open: g.count, busy: busy, last: Array(used.prefix(3)))
  }

  // ---- Claude Code's own folder ----

  /// The test driver never touches the real one.
  private(set) lazy var claudeHome: String = {
    #if IRBIS_DRIVER
    store.home + "/claude"
    #else
    ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
    #endif
  }()
  var copilotHome: String {
    #if IRBIS_DRIVER
    store.home + "/copilot"
    #else
    NSHomeDirectory() + "/.copilot"
    #endif
  }
  /// Where the agents' own tools keep your conversations with them.
  var homes: Talks.Homes {
    #if IRBIS_DRIVER
    .init(claude: claudeHome, codex: store.home + "/codex", copilot: copilotHome, opencode: store.home + "/opencode.db")
    #else
    let e = ProcessInfo.processInfo.environment, h = NSHomeDirectory(); return .init(claude: claudeHome, codex: e["CODEX_HOME"] ?? h + "/.codex", copilot: copilotHome, opencode: (e["XDG_DATA_HOME"] ?? h + "/.local/share") + "/opencode/opencode.db")
    #endif
  }
  private(set) lazy var line = StatusLine(claude: claudeHome, data: store.home)
  /// The skill about the `irbis` command.
  private(set) lazy var guide: Guide = {
    #if IRBIS_DRIVER
    Guide(claude: claudeHome, agents: store.home + "/agents")
    #else
    Guide(claude: claudeHome, agents: NSHomeDirectory() + "/.agents")
    #endif
  }()

  // ---- news ----

  static let hello = Note(.done, "Notifications work", "Irbis tells you here when an agent is done or needs you.")
  #if IRBIS_DRIVER
  func allowNews() {}
  func testNews() { told.append(Self.hello) }
  func newsBlocked(_ f: @escaping (Bool) -> Void) { f(false) }
  var told: [Note] = [], away = false
  private(set) lazy var notes = Notifier(settings: { [unowned self] in store.settings }, away: { [unowned self] in away }, show: { [unowned self] in told.append($0) })
  #else
  private lazy var banner = Banner { [unowned self] in find($0) }
  func allowNews() { if store.settings.notify { banner.ask() } }
  func testNews() { banner.show(Self.hello) }
  func newsBlocked(_ f: @escaping (Bool) -> Void) { banner.blocked(f) }
  /// With every window closed you see nothing either, also while Irbis is the app in front.
  private(set) lazy var notes = Notifier(settings: { [unowned self] in store.settings }, away: { [unowned self] in !NSApp.isActive || shells.allSatisfy(\.closed) }, show: { [unowned self] in banner.show($0) })
  #endif
  /// A notification opens its agent, in the window that has its project.
  func find(_ id: String?) { guard let c = id.flatMap(manager.card), let s = has(Remote.home(c.project)) ?? front else { if shells.allSatisfy(\.closed) { reopen() }; return }; show(s); s.find(c.id) }

  // ---- your phone and Chrome ----

  /// Off until you turn it on in Settings.
  private(set) lazy var phone: Phone = {
    #if IRBIS_DRIVER
    let r = ProcessInfo.processInfo.environment["IRBIS_RELAY"] ?? "ws://127.0.0.1:9 http://127.0.0.1:9" // Never the real one by accident.
    #else
    let r: String? = nil
    #endif
    let p = Phone(manager, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "", relay: r); p.changed = { [weak self] in self?.shells.forEach { $0.settleKnock(); if let s = $0.sheet, s.page == .phone { s.build() } } }; p.knocked = { [weak self] d in guard let self, let s = shells.first(where: { $0.asking != nil }) ?? front else { return }; if s.closed { show(s) }; s.knock(d) }
    let c = NSWorkspace.shared.notificationCenter; c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak p] _ in MainActor.assumeIsolated { p?.sleeps() } }; c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak p] _ in MainActor.assumeIsolated { p?.wakes() } }; return p
  }()
  /// Chrome's extension. The driver never touches your real Chrome.
  private(set) lazy var link: Link = {
    let e = ProcessInfo.processInfo.environment, real = (e["HOME"] ?? NSHomeDirectory()) + "/Library/Application Support/Google/Chrome", l = Link(home: store.home, chrome: App.driven == nil ? real : e["IRBIS_CHROME"], program: Bundle.main.executablePath ?? "", source: (Bundle.main.resourcePath ?? "") + "/chrome")
    l.changed = { [weak self] in self?.shells.forEach { $0.sheet?.build() } }; l.take = { [weak self] i, p in guard let self, let s = front else { return "Irbis is closing." }; return s.receive(i, p) }; return l
  }()

  // ---- agents ----

  private(set) var finding = false; private var gitless = false
  /// Adds the proven agents on this Mac, except those you removed. Then asks every tool what it can do, once a day.
  func findTools(force: Bool = false) {
    guard Tools.looks else { return ask(force) }
    DispatchQueue.global(qos: .userInitiated).async { let l = Added.found(); DispatchQueue.main.async { let s = self.store.settings, new = l.filter { a in !s.removed.contains(a.id) && !s.added.contains { $0.id == a.id } }; if !new.isEmpty { self.change { $0.added += new } }; self.ask(force) } }
  }
  private func ask(_ force: Bool) {
    let known = store.tools, new = Date().timeIntervalSince1970 - 86400; ready(); guard force || known.isEmpty || !known.contains(where: \.signedIn) || known.contains(where: { $0.at < new }) || Set(known.map(\.id)) != Set(Tools.all.map(\.id)), !finding else { return }; finding = true; shells.forEach { $0.agents.again.enabled = false }
    DispatchQueue.global(qos: .userInitiated).async { let git = Git.ready; DispatchQueue.main.async { self.gitless = !git; self.shells.forEach { $0.need(!git) } } }
    DispatchQueue.global(qos: .userInitiated).async { let l = Tools.all, f = Self.askAll(l); DispatchQueue.main.async { self.finding = false; self.store.tools = f; self.ready(); self.shells.forEach { $0.agents.again.enabled = true; $0.sheet?.build() }; if l.map(\.id) != Tools.all.map(\.id) { self.ask(true) } } }
  }
  /// All at once, because one that does not answer takes its time.
  nonisolated private static func askAll(_ l: [AgentTool]) -> [ToolStatus] { let lock = NSLock(); nonisolated(unsafe) var out = [Int: ToolStatus](); DispatchQueue.concurrentPerform(iterations: l.count) { i in let s = l[i].detect(); lock.lock(); out[i] = s; lock.unlock() }; return l.indices.compactMap { out[$0] } }
  private func ready() { shells.forEach { $0.ready() }; limits() }
  private func sheets() { shells.forEach { $0.sheet?.build() } }
  /// Adds an agent and asks only that one what it can do.
  func add(_ a: Added, icon: String? = nil) {
    guard !store.settings.added.contains(where: { $0.id == a.id }) else { front?.say("\(a.name) is already added", bad: true); return }; change { $0.added.append(a); $0.removed.removeAll { $0 == a.id } }; store.tools.append(ToolStatus(id: a.tool, name: a.name, waiting: "Asking it which models it has")); sheets(); let logos = T.logos
    DispatchQueue.global(qos: .userInitiated).async {
      if let icon, let u = URL(string: icon), u.scheme == "https", u.host == Listed.address.host, let d = try? Data(contentsOf: u), d.count < 200_000 { try? FileManager.default.createDirectory(atPath: logos, withIntermediateDirectories: true); try? d.write(to: URL(fileURLWithPath: "\(logos)/\(a.id).svg"), options: .atomic) }
      guard let s = Tools.find(a.tool)?.detect() else { return }; DispatchQueue.main.async { if let i = self.store.tools.firstIndex(where: { $0.id == a.tool }) { self.store.tools[i] = s }; self.ready(); self.sheets() }
    }
  }
  func drop(_ id: String) { change { $0.removed.append(String(id.dropFirst(Added.mark.count))); $0.added.removeAll { $0.tool == id }; $0.passed.removeAll { $0 == id } }; store.tools.removeAll { $0.id == id }; ready(); sheets() }

  // ---- updates ----

  func startUpdates(_ u: Updater) {
    updates = u; u.changed = { [weak self] s in self?.updated(s) }; u.say = { [weak self] in self?.front?.say($0, bad: $1) }
    // From here on the next start brings everything back.
    u.leaving = { [weak self] in guard let self else { return }; ending = .update; for s in shells { if let w = s.window, let q = w.attachedSheet { w.endSheet(q, returnCode: .cancel) } }; quick.answer() }; u.start(store.settings.updates)
  }
  func updated(_ s: Updater.State) { if case .opening = s {} else { ending = .quit }; shells.forEach { $0.showUpdate(s) } }
}
