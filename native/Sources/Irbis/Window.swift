import AppKit
import IrbisCore

/// Everything in one window, and what the shortcuts do. What all windows share is in `Base`. Three panels on a see-through ground: left, terminal, details.
@MainActor final class Shell: Pane {
  let base: Base, store: Store, manager: Manager, bar = TopBar(), side: Side, details: Details, back = NSVisualEffectView(), tint = Pane(), ground = Pane(), welcome = Welcome(), clip: NSPasteboard, always: Bool
  let deck: Deck, grips = [Grip(), Grip(), Grip()]; private(set) var browser: Browser?, offer: Offer?; var term: TermView? { deck.term }; var agents: AgentList { side.agents }
  private(set) var project: Project?, loose = false, point: Point?, sheet: SettingsSheet?, panel: UsagePanel?; var asking: Knock?, want: Want?; private(set) lazy var desk = Desk(deck, store); let updateButton = Button("", .main) {}, news = News(); var palette: Palette?, talks: TalkSearch?, search: Talks?, ship: ShipSheet?, racing: RaceSheet?, trailing: TrailSheet?, /// The pull request you are about to hand over.
    arming: String?, tour: Tour?, touring = false, recapped: Recap?; var clash: ClashSheet?, reporting: ReportSheet?, looking = false; private var toastView: Hint?, toastEnd: DispatchWorkItem?, gitless = false
  /// The first screen is in front. `loose` is a terminal without a project. `here` is the project you are looking at.
  var home = true; /// The folder on a server, and what asks there again.
  var away: Project?, beat: Timer?; /// What GitHub said about each pull request you looked at, and when it was changed then.
  var told: [String: (at: String, news: PullNews)] = [:], reading = Set<String>(), issues: [Issue] = [], sending = false; var here: Project? { home ? nil : project }
  /// You closed the window. What runs in it goes on.
  var closed = false
  var phone: Phone { base.phone }; var link: Link { base.link }; var line: StatusLine { base.line }; var guide: Guide { base.guide }; var updates: Updater? { base.updates }
  init(_ b: Base) {
    base = b; let s = b.store; store = s; manager = b.manager; side = Side(manager); details = Details(manager); clip = b.clip; always = b.always; deck = Deck(s, b.history, clip: clip, always: always); super.init(); restyle()
    back.material = .underWindowBackground; back.blendingMode = .behindWindow; back.state = .active; ground.fill = T.page; ground.layer?.cornerRadius = 10; [back, tint, ground, bar, side, deck, details, welcome].forEach(addSubview); grips.forEach(addSubview); updateButton.go = { [unowned self] in update() }; updateButton.isHidden = true; addSubview(news); addSubview(updateButton); details.isHidden = true; glass()
    bar.meter.feed = { [unowned b] in (b.agents, b.store.settings.bars) }; bar.meter.go = { [unowned self] in usage($0) }; bar.meter.tick(); deck.saved = { [unowned b] in b.save() }; b.lend(deck); news.moved = { [unowned self] in base.later = news.later; base.updated(base.updates?.state ?? .none) }
    let toast = { [unowned self] (t: String, bad: Bool) in say(t, bad: bad) }; details.toast = toast; side.toast = toast; deck.toast = toast; deck.homes = { [unowned b] in (b.claudeHome, b.copilotHome) }; deck.bringBack = { [unowned self] in reopenTab() }; deck.titled = { [unowned self] t in window?.title = t.isEmpty ? deck.front.isEmpty ? "Irbis" : Self.called(deck.front) : t }; desk.taken = { [unowned self] in base.has($0, but: self) != nil }; deck.point = { [unowned self] in togglePoint($0, at: $1) }; deck.served = { [unowned self] in heard($0) }; deck.local = { [unowned self] in openBrowser($0) }
    deck.guested = { [unowned self] in agents.guests = deck.guests(); side.visited = !agents.guests.isEmpty; count(); base.save() }; deck.wandered = { [unowned self] in track() }; desk.changed = { [unowned self] in wish(); base.tray.tick() }; desk.say = { [unowned self] in say($0) }; desk.asks = { [unowned self] w in base.notes.add(Note(.needsMe, "\(w.who) needs you", "It wants to run a command in \(w.place).")); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(w.who) wants to run a command", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    desk.opened = { [unowned self] p in store.settings.projects = Array((store.settings.projects.filter { $0 != p } + [p]).suffix(12)); store.settings.visited[p] = Date().timeIntervalSince1970; count() }; bar.go = { [unowned self] in turn(to: $0) }; bar.shut = { [unowned self] in shut($0) }; agents.visit = { [unowned self] in closePoint(); deck.visit($0) }; agents.see = { [unowned self] in see(pull: $0) }; details.feed = { [unowned self] in feed($0) }
    details.visitors = { [unowned self] in deck.guests() }; details.hand = { [unowned self] id, t in deck.hand(id, t) }
    details.begin = { [unowned self] t in
      guard let p = workplace else { return false }; let all = able(store.tools.filter(\.signedIn).flatMap(\.models)); guard let m = all.first(where: { $0.key == store.settings.defaultModel ?? store.settings.model }) ?? all.first else { say(store.tools.first { !$0.signedIn }?.hint ?? (p.far.map { _ in "Servers need Claude Code, Codex or OpenCode" } ?? "No agent is ready"), bad: true); return false }
      do { let c = try await manager.start(project: p.path, request: t, items: [], model: m); agents.put(manager.card(c.id) ?? c); side.show(.agents); open(.agent(c.id)); count(); return true } catch { say("\(error)", bad: true); return false } }
    details.ship = { [unowned self] in ship($0) }; details.race = { [unowned self] in compare($0) }; details.trails = { [unowned self] in trails($0) }; details.cubs = { [unowned self] in settings(.cubs) }; details.win = { [unowned self] in await winner($0) }; details.see = { [unowned self] in deck.outside($0) }; side.ship = { [unowned self] in ship() }
    details.tryIt = { [unowned self] in tryIt($0, compare: $1) }; grips[2].moved = { [unowned self] x, end in store.settings.browserWidth = Double(max(280, (browser?.frame.maxX ?? 0) - x)); place(live: !end) }
    agents.show = { [unowned self] in open(.agent($0)) }; agents.recheck = { [unowned self] in base.findTools(force: true) }; side.tree.show = { [unowned self] in open($1 ? .change($0) : .file($0)) }; agents.leave = { [unowned self] in leave() }; side.tree.leave = { [unowned self] in leave() }
    details.close = { [unowned self] in closeDetails() }; details.go = { [unowned self] in open($0) }; details.decided = { [unowned self] id in if details.what == .agent(id) { if let n = upNext { open(.agent(n)) } else { closeDetails() } } }; details.wide = { [unowned self] in if details.bounds.width < 640 { width = 640; place() } }
    bar.openProject = { [unowned self] in goHome() }; bar.branches = { [unowned self] in branches() }; bar.left = { [unowned self] in toggleSide() }; bar.right = { [unowned self] in toggleDetails() }; welcome.open = { [unowned self] in if let p = $0 { open(p) } else { pick() } }; welcome.server = { [unowned self] in servers() }; welcome.terminal = { [unowned self] in terminal() }; welcome.back = { [unowned self] in leaveHome() }; welcome.again = { [unowned self] in base.again() }
    grips[0].moved = { [unowned self] x, end in store.settings.sidebarWidth = Double(min(400, max(220, x - 12))); place(live: !end) }; width = CGFloat(s.settings.detailsWidth); grips[1].moved = { [unowned self] x, end in width = max(280, bounds.width - x - 12); place(live: !end); if end { width = details.frame.width; store.settings.detailsWidth = Double(width) } }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(looksChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  /// Something came to lie on top, or went away: every pointer is worked out again, also when the mouse does not move.
  private func pointers(_ v: NSView, came: Bool) { let cover = came && !(v is Point) && v.frame == bounds; DispatchQueue.main.async { [weak self] in self?.window?.resetCursorRects(); if cover { NSCursor.arrow.set(); self?.calm() } } }
  override func didAddSubview(_ v: NSView) { super.didAddSubview(v); if window != nil { pointers(v, came: true) } }
  override func willRemoveSubview(_ v: NSView) { super.willRemoveSubview(v); if window != nil { pointers(v, came: false) } }

  // ---- what the shared part tells ----

  func changed(_ c: Card) { if holds(c) { let first = agents.cards.isEmpty; if manager.shows(c) { agents.put(c) } else { agents.remove(c.id); if details.what?.card == c.id, let n = manager.face(c.id), n.id != c.id, manager.shows(n) { open(.agent(n.id)) } }; details.update(c); if c.state != .done, let b = browser, let s = b.sights.first(where: { $0.card == c.id }) { b.drop(s) }; if first { side.show(.agents) } }; if racing?.about(c) == true { racing?.build() }; if trailing?.about(c) == true { trailing?.build() }; count() }
  func removed(_ id: String) { agents.remove(id); if details.what?.card == id { closeDetails() }; count() }
  func refill() { if let p = project { fill(p) } else if let r = room { agents.reset(manager.cards(r)) }; count(); followed() }
  func change(_ f: (inout Settings) -> Void) { base.change(f) }; func findTools(force: Bool = false) { base.findTools(force: force) }; func add(_ a: Added, icon: String? = nil) { base.add(a, icon: icon) }; func drop(_ id: String) { base.drop(id) }
  func testNews() { base.testNews() }; func newsBlocked(_ f: @escaping (Bool) -> Void) { base.newsBlocked(f) }
  func teach(_ on: Bool) { do { if on { try guide.add(); say("Added. New sessions of Claude Code and Codex know it") } else { try guide.remove(); say("Removed") } } catch { say("\(error)", bad: true) } }
  func join(_ on: Bool) -> Bool { do { if on { try line.connect(); say("Connected. Your status line looks the same") } else { try line.disconnect(); say("Disconnected. Your status line is as it was") } } catch { say("\(error)", bad: true) }; return line.on }

  /// A notification opens its agent, also when another project is in front.
  func find(_ id: String) { guard let c = manager.card(id) else { return }; closePoint(); if home || !holds(c) { if let n = Remote.server(c.project) { server(n) } else { open(c.project) } }; if holds(c) { side.show(.agents); open(.agent(id)) } }
  /// Opens the panel at one agent, or at the first. The logo of the open one closes it, another logo changes to that one.
  func usage(_ id: String? = nil) {
    if let p = panel { if let id, id != p.chosen { return p.pick(id) }; p.removeFromSuperview(); panel = nil; focusTerm(); return }; closePalette(); guard !home, sheet == nil else { return }; closePoint(); let p = UsagePanel(self, id); p.frame = bounds; p.close = { [unowned self] in usage() }; panel = p; addSubview(p); p.appear(); window?.makeFirstResponder(p)
  }

  // ---- looks ----

  /// Light or dark, for every window, menu and question of Irbis's own.
  static func wear(_ light: Bool) { T.light = light; NSApp.appearance = NSAppearance(named: light ? .aqua : .darkAqua) }
  /// Only the ground is see-through. Text, icons, status colors and brackets are drawn solid on top of it.
  func glass() { let off = T.opaque || store.settings.see == 0; paint(store.settings.see); window?.isOpaque = off; window?.backgroundColor = off ? T.solid : NSColor(white: 0, alpha: 0.001) }
  /// The desktop shows through a soft blur, darkened so that text stays easy to read over a white page too.
  private func paint(_ see: Int) {
    let off = T.opaque || see == 0, clear = !off && window.map { Blur.set($0, 28) } ?? false; if off, let w = window { _ = Blur.set(w, 0) }
    back.isHidden = off || clear
    tint.fill = Self.ground(see, off: off, clear: clear)
  }
  /// Dark text is lost sooner on a dark desktop than light text on a bright one, so the light look lets less through.
  static func ground(_ see: Int, off: Bool, clear: Bool) -> NSColor { let s = CGFloat(see) / 100; return off ? T.solid : T.pair(NSColor(srgbRed: 0.02, green: 0.02, blue: 0.024, alpha: 1 - (clear ? 0.72 : 1) * s), T.rgb(0xD8D8DA, 1 - (clear ? 0.4 : 0.6) * s)) }
  @objc private func looksChanged() { glass() }
  private var width: CGFloat = 480; static let gap: CGFloat = 8
  /// While you drag an edge the terminal keeps its size. It changes once, when you let go.
  func place(live: Bool = false) {
    let g = Self.gap, w = bounds.width, on = here != nil || !home && away != nil, H = max(0, bounds.height - 40 - g), s = on && store.settings.sidebar ? min(CGFloat(store.settings.sidebarWidth), max(220, w * 0.3)) : 0, x = g + (s > 0 ? s + g : 0), room = w - x - g
    // The terminal stays the largest panel.
    var c = on && details.what != nil ? min(max(280, min(width, (room - g) / 2 - 1)), max(120, room - 160)) : 0, b: CGFloat = 0
    // The browser stands between them. Without room for all three it waits until the details close.
    if !on { browser?.isHidden = true }; if on, let v = browser { if c > 0 { c = min(c, max(280, (room - 2 * g) * 0.32)) }; b = min(max(280, CGFloat(store.settings.browserWidth)), room - (c > 0 ? c + g : 0) - g - 280); if b < 280 { b = 0 }; v.isHidden = b == 0; if b > 0 { v.frame = NSRect(x: w - g - (c > 0 ? c + g : 0) - b, y: 40, width: b, height: H) } }
    back.frame = bounds; tint.frame = bounds; bar.frame = NSRect(x: 0, y: 0, width: w, height: 40); side.isHidden = s == 0; details.isHidden = c == 0; if s > 0 { side.frame = NSRect(x: g, y: 40, width: s, height: H) }; if c > 0 { details.frame = NSRect(x: w - g - c, y: 40, width: c, height: H) }
    let mid = NSRect(x: x, y: 40, width: max(100, room - (c > 0 ? c + g : 0) - (b > 0 ? b + g : 0)), height: H); ground.frame = mid; ground.isHidden = home; if !live, !home, deck.frame != mid { deck.frame = mid }; deck.isHidden = home; welcome.isHidden = !home; welcome.frame = NSRect(x: 0, y: 40, width: w, height: H); point?.frame = bounds; sheet?.frame = bounds; asking?.frame = bounds; putWish(); panel?.frame = bounds; palette?.frame = bounds; talks?.frame = bounds; ship?.frame = bounds; racing?.frame = bounds; trailing?.frame = bounds; tour?.frame = bounds; placeRecap(); offerTour(); reporting?.frame = bounds
    grips[0].isHidden = s == 0; grips[0].frame = NSRect(x: x - g, y: 40, width: g, height: H); grips[2].isHidden = b == 0; grips[2].frame = NSRect(x: mid.maxX, y: 40, width: g, height: H); grips[1].isHidden = c == 0; grips[1].frame = NSRect(x: w - g - c - g, y: 40, width: g, height: H); grips.forEach { window?.invalidateCursorRects(for: $0) }; putToast(); bar.panels(s > 0, c > 0, any: !agents.cards.isEmpty)
    // Bottom left. With the panel closed you type there, so it waits at the top.
    let z = updateButton.wanted, low = s > 0 || home, pop = !news.isHidden && !updateButton.isHidden
    if pop { let k = News.high, n = low && !home ? s - 16 : 248; news.frame = low ? NSRect(x: g + 8, y: bounds.height - g - 8 - k, width: n, height: k) : NSRect(x: mid.maxX - n - 10, y: 50, width: n, height: k); news.lay(z); updateButton.frame = news.seat(z).offsetBy(dx: news.frame.minX, dy: news.frame.minY) }
    else if !updateButton.isHidden { updateButton.frame = low ? NSRect(x: g + 10, y: bounds.height - g - 10 - z.height, width: z.width, height: z.height) : NSRect(x: bar.meter.frame.minX - z.width - 12, y: 7, width: z.width, height: 26) }; side.foot = updateButton.isHidden ? 0 : pop ? News.high + 16 : 44
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if point != nil { closePoint() }; place(); lights() }
  /// The three window buttons sit in the middle of the 40 point bar. macOS lays its title bar out anew when it likes, such as for another look, so they are put back each time.
  private var bars: NSObjectProtocol?
  func lights() {
    guard let w = window, !w.styleMask.contains(.fullScreen), let c = w.standardWindowButton(.closeButton), let t = c.superview, let box = t.superview else { return }; var f = box.frame; f.size.height = 40; f.origin.y = w.frame.height - 40; if box.frame != f { box.frame = f }
    if bars == nil { box.postsFrameChangedNotifications = true; bars = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: box, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.lights() } } }
    for (i, b) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() { if let b = w.standardWindowButton(b) { b.setFrameOrigin(NSPoint(x: 16 + CGFloat(i) * 20, y: (40 - b.frame.height) / 2)) } }
  }
  /// Short news, in the top bar so it never covers the terminal.
  func say(_ t: String, bad: Bool = false) { toastEnd?.cancel(); toastView?.removeFromSuperview(); let v = Hint(); v.color = bad ? T.red : T.text; v.text = t; addSubview(v); toastView = v; putToast(); v.appear(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: t, .priority: NSAccessibilityPriorityLevel.high.rawValue]); let i = DispatchWorkItem { [weak self] in self?.toastView?.removeFromSuperview(); self?.toastView = nil }; toastEnd = i; DispatchQueue.main.asyncAfter(deadline: .now() + (bad ? 7 : 4), execute: i) }
  /// What it said is over.
  func hush() { toastEnd?.cancel(); toastView?.removeFromSuperview(); toastView = nil }
  var toastText: String { toastView?.text ?? "" }
  private func putToast() { if let v = toastView { let s = v.wanted; v.frame = NSRect(x: (bounds.width - s.width) / 2, y: 2, width: s.width, height: s.height) }; if let o = offer { let s = o.wanted; o.frame = NSRect(x: (bounds.width - s.width) / 2, y: 2, width: s.width, height: s.height) } }
  func count() { let all = room.map(manager.cards) ?? []; if home { greet() }; bar.show(here, all, loose: loose && !home ? away.flatMap { $0.ready ? $0.name : nil } ?? Self.called(deck.front) : nil, away: home ? nil : away, full: window?.styleMask.contains(.fullScreen) == true)
    bar.others = home ? [] : deck.rooms.filter { $0 != deck.front }.map { p in let c = manager.cards(p), g = deck.guests(p); return .init(path: p, name: Self.called(p), calls: c.contains { $0.group == .needsYou } || g.contains { !$0.working }, works: c.contains { $0.state == .working || $0.trying } || g.contains(where: \.working)) }; side.calls = all.contains { $0.state == .needsMe && !$0.trying }; bar.panels(!side.isHidden, !details.isHidden, any: !agents.cards.isEmpty) }

  // ---- project and terminal ----

  /// Something you pointed at in Chrome. It lands in the request box, with its picture above it. Nothing starts until you say what should happen.
  func receive(_ i: Item, _ png: Data?) -> String? {
    guard project != nil else { return "Open a project in Irbis first." }; leaveHome(); if window?.attachedSheet != nil { return "Irbis is waiting for an answer to a question." }; var i = i; if sheet != nil { settings() }
    let shot = png.flatMap(NSImage.init(data:)); if let png, shot != nil { let f = NSTemporaryDirectory() + "irbis-\(UUID().uuidString).png"; if (try? png.write(to: URL(fileURLWithPath: f))) != nil { i.image = f } }
    if point == nil { togglePoint() }; point?.bring(i, shot); window?.deminiaturize(nil); window?.makeKeyAndOrderFront(nil); NSApp.activate(); return nil
  }
  func boot(_ path: String?) { place(); count(); if let path { open(path) } }
  /// What is open here, for the next start. Nil when nothing is.
  func past(_ claude: String, _ copilot: String) -> Past.Window? {
    guard !deck.rooms.isEmpty else { return nil }; let f = window?.frame ?? .zero; return Past.Window(frame: [f.minX, f.minY, f.width, f.height].map(Double.init), rooms: deck.rooms, front: deck.front, home: home, tabs: deck.rooms.reduce(into: [:]) { $0[$1] = deck.tabs($1) }, talks: deck.talks(claude, copilot))
  }
  /// Opens again what was open. Folders that are gone and projects that are open already are left out.
  func bring(_ w: Past.Window) {
    var d: ObjCBool = false; let l = w.rooms.filter { (Remote.name($0) != nil || FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue) && base.has($0, but: self) == nil }; guard let first = l.first else { return }
    deck.bring(l, w.tabs, w.talks.filter { base.kept[$0.key] == nil }); turn(to: l.contains(w.front) ? w.front : first); if w.home { goHome() }
  }
  /// The window goes away for good, or Irbis quits.
  func end(_ k: Keeper? = nil) { browser?.stop(); desk.stop(keep: k != nil); if let k { deck.part(k) } else { deck.shut() } }
  private func pick() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = "Open"; if let w = window { o.beginSheetModal(for: w) { [weak self] in if $0 == .OK, let u = o.url { self?.open(u.path) } } } }
  /// Files until the first agent exists, then agents.
  private func fill(_ p: Project) { agents.reset(manager.cards(p.path)); side.show(agents.cards.isEmpty ? .files : .agents) }
  /// A terminal in your home folder, with no project around it.
  func terminal() { if lone(Self.den) { say("Type irbis . inside a project to use agents there") } }
  /// A server, with its own tabs. What runs there goes on when you close it.
  func server(_ n: String) {
    guard Remote.fine(n) else { return say("\(n.prefix(60)) is not the name of a server", bad: true) }; let r = Remote.room(n); if let o = base.has(r, but: self) { base.show(o); return o.server(n) }
    if lone(r) { store.settings.visited[r] = Date().timeIntervalSince1970; store.settings.projects = Array(([r] + store.settings.projects.filter { $0 != r }).prefix(12)) }
  }
  /// Terminals without a project around them. True when they were not in front already.
  private func lone(_ r: String) -> Bool {
    if loose, deck.front == r { leaveHome(); return false }; closePoint(); project = nil; loose = true; home = false; closeBrowser(); hideOffer(); closeDetails(); place(); deck.runStrip.hint = false; deck.open(r); track(); count(); return true
  }
  static let den = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
  static func called(_ p: String) -> String { if let n = Remote.server(p) { return "\((p as NSString).lastPathComponent) on \(n)" }; if let n = Remote.name(p) { return n }; return p == den ? "Terminal" : (p as NSString).lastPathComponent }
  /// Brings an open project to the front.
  func turn(to p: String) { closePoint(); if p == Self.den { terminal() } else { open(p) } }
  /// A server from your ssh config, one you had before, or any other name.
  func servers() {
    guard palette == nil else { return closePalette() }; closeTalks(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; let used = store.settings.projects.compactMap(Remote.name), config = Self.den + "/.ssh/config", all = used + Remote.known((try? String(contentsOfFile: config, encoding: .utf8)) ?? "").filter { !used.contains($0) }
    let e = all.map { n in Palette.Entry(title: n, detail: used.contains(n) ? "You were there before" : "From your ssh config", icon: "server") { [unowned self] in server(n) } }
    open(Palette(e, hint: "Name of a server, or you@address", load: { [] }, last: { [unowned self] q in .init(title: "Connect to \(q.trimmingCharacters(in: .whitespaces))", icon: "server") { [unowned self] in server(q.trimmingCharacters(in: .whitespaces)) } }) { _ in })
  }
  /// The tab you closed last, also when it was in another project.
  func reopenTab() {
    guard let p = deck.lastGone else { return say("There is no closed tab to bring back") }; closePoint(); if home || p != deck.front { turn(to: p) }; guard deck.front == p, !home else { return deck.skipGone() }; deck.reopen()
  }
  /// The next open project, going around.
  func turn(_ n: Int) { let r = deck.rooms; guard r.count > 1, let i = r.firstIndex(of: deck.front) else { return }; turn(to: r[(i + n + r.count) % r.count]) }
  /// Ends the terminals of a project, and goes on with the one before. Agents with a copy of their own work on.
  func shut(_ path: String? = nil) {
    let p = path ?? deck.front; guard deck.rooms.contains(p) else { return }
    deck.sure(p) { [weak self] in guard let self, let i = deck.rooms.firstIndex(of: p) else { return }; let front = p == deck.front; deck.leave(p); guard front else { return count() }
      closeBrowser(); hideOffer(); closeDetails(); letGo(); project = nil; loose = false; if deck.rooms.isEmpty || home { home = false; goHome() } else { turn(to: deck.rooms[max(0, i - 1)]) } }
  }
  func open(_ path: String) {
    if let n = Remote.name(path) { return server(n) }
    let real = realpath(path, nil).map { r in defer { free(r) }; return String(cString: r) }; if let p = project, p.path == real { return home ? leaveHome() : focusTerm() }
    // Every project is in one window only, so that one comes to the front.
    if let real, let o = base.has(real, but: self) { base.show(o); return o.open(real) }; enter(path)
  }
  private func enter(_ path: String) {
    do { let p = try Project(path); letGo(); project = p; loose = false; home = false; deck.runStrip.hint = !store.settings.pointed; store.settings.visited[p.path] = Date().timeIntervalSince1970; closeBrowser(); hideOffer(); closeDetails(); store.settings.projects = Array(([p.path] + store.settings.projects.filter { $0 != p.path }).prefix(12)); p.changed = { [weak self] in guard let self else { return }; side.refresh(); count(); if case .change? = details.what { details.show(details.what!, project) } }; side.open(p); fill(p); place(); deck.open(p.path); count(); p.refresh() }
    catch { store.settings.projects.removeAll { $0 == path }; count(); say("\(error)", bad: true) }
  }
  func focusTerm() { if let r = reporting { r.focus() } else if let s = ship { s.focus() } else if let r = racing { window?.makeFirstResponder(r) } else if let t = trailing { window?.makeFirstResponder(t) } else if home { welcome.focus() } else { deck.focus() } }

  // ---- browser ----

  private var served: [URL] = [], refusals: Set<String> = []
  /// A server started in the terminal. Offered once, and only when it really answers.
  private func heard(_ l: [URL]) {
    guard let u = l.last, let p = u.port else { return }; served.removeAll { Address.place($0) == Address.place(u) }; served.append(u); let at = Address.place(u); guard !refusals.contains(at), browser?.sights.contains(where: { $0.site.address.map(Address.place) == at }) != true else { return }; refusals.insert(at)
    DispatchQueue.global(qos: .utility).async { var up = false; for _ in 0..<20 { if Address.answers(p) { up = true; break }; usleep(250_000) }; DispatchQueue.main.async { [weak self] in guard let self else { return }; guard up else { refusals.remove(at); return }; hideOffer(); if let b = browser, b.empty { return b.go(u) }; put(Offer("\(at) is running", open: { [weak self] in self?.openBrowser(u) }, no: { [weak self] in self?.hideOffer() }), for: 30, "\(at) is running. Browser in the View menu opens it.") } }
  }
  /// Something you may want to open, at the top for a while.
  func put(_ o: Offer, for s: Double, _ said: String) { hideOffer(); offer = o; addSubview(o); putToast(); o.appear(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: said]); DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self, weak o] in if let self, offer === o { hideOffer() } } }
  func hideOffer() { offer?.removeFromSuperview(); offer = nil }
  @discardableResult private func makeBrowser() -> Browser {
    if let b = browser { return b }; let b = Browser(); browser = b; addSubview(b, positioned: .below, relativeTo: grips[0]); b.close = { [unowned self] in closeBrowser() }; b.point = { [unowned self] in togglePoint($0) }; b.outside = { [unowned self] in deck.outside($0.absoluteString) }
    b.visited = { [unowned self] u in if let p = project?.path, store.settings.pages[p] != u.absoluteString { store.settings.pages[p] = u.absoluteString } }; b.ended = { [unowned self] s in if let id = s.card { Task { await manager.endTry(id) } } }
    place(); if b.isHidden { closeDetails() }; b.appear(); return b
  }
  private func own(_ b: Browser) -> Browser.Sight { let s = Browser.Sight(Site(mine: true, store: Site.memory(project?.path ?? "")), card: nil, name: "Your version"); b.put(s); return s }
  /// Without an address: the server you started last, or the page you had open last.
  func openBrowser(_ u: URL? = nil) {
    guard let p = here else { return }; closePoint(); if sheet != nil { settings() }; if panel != nil { usage() }; hideOffer(); let b = makeBrowser(); if b.sight == nil { _ = own(b) }; if b.isHidden { closeDetails() }
    if let u { if b.sight?.card != nil { _ = own(b) }; b.go(u); b.focusPage() } else if b.sight?.site.address == nil, let last = served.last ?? store.settings.pages[p.path].flatMap(URL.init(string:)), let port = last.port { DispatchQueue.global(qos: .userInitiated).async { let up = Address.answers(port); DispatchQueue.main.async { if up { b.go(last) }; b.typeAddress() } } } else { b.typeAddress() }
  }
  func closeBrowser() { guard let b = browser else { return }; let inside = (window?.firstResponder as? NSView)?.isDescendant(of: b) ?? false; closePoint(); browser = nil; b.stop(); b.removeFromSuperview(); place(); if inside { focusTerm() } }
  /// Shows an agent's version, alone or next to yours or another agent's.
  func tryIt(_ id: String, compare: Bool) {
    guard let c = manager.card(id), let p = project?.path else { return }; say("Starting this agent's version")
    Task { do {
      if let b = browser, let s = b.sights.first(where: { $0.card == id }) { b.drop(s); await manager.endTry(id) }; let u = try await manager.tryIt(id); guard project?.path == p else { return await manager.endTry(id) }
      if compare, browser?.sight?.site.address == nil || browser?.sights.first?.site.problem != nil {
        guard let last = served.last ?? store.settings.pages[p].flatMap(URL.init(string:)), let port = last.port, await Task.detached(operation: { Address.answers(port) }).value, var l = URLComponents(url: last, resolvingAgainstBaseURL: false) else { await manager.endTry(id); throw Problem("Start your own web server first. Compare then shows both.") }
        l.path = u.path; l.query = u.query; l.fragment = u.fragment; let s = own(makeBrowser()); s.site.load(l.url ?? last) }
      let b = makeBrowser(), s = Browser.Sight(Site(mine: true), card: id, name: "Agent: \(c.name)"); b.put(s, beside: compare); s.site.load(u); if b.isHidden { closeDetails() }
    } catch { say("\(error)", bad: true) } }
  }

  // ---- details ----

  private var upNext: String?
  func open(_ w: Details.What, plain: Bool = false) {
    if !plain, case .agent(let id) = w, manager.card(id)?.forked == true { return trails(id) }
    let new = details.what == nil, list = window?.firstResponder === side.list; if case .agent(let id) = w { upNext = agents.next(after: id) }; details.show(w, beside); agents.chosen = w.card; agents.seen = w.link; side.tree.chosen = w.path; if case .change = w { side.tree.changes = true } else { side.tree.changes = false }
    if new { place(); details.appear() } else { count() }; if !list { window?.makeFirstResponder(details.page) }
  }
  func closeDetails() { guard details.what != nil else { return }; let inside = (window?.firstResponder as? NSView)?.isDescendant(of: details) ?? false || window?.firstResponder === window; details.stop(); agents.chosen = nil; agents.seen = nil; side.tree.chosen = nil; place(); if inside { focusTerm() } }
  /// The agent you are on, or the first one worth a look.
  func toggleDetails() { closePoint(); if details.what != nil { return closeDetails() }; if case .card(let id)? = agents.cells.indices.contains(agents.cursor) ? agents.cells[agents.cursor] : nil { return open(.agent(id)) }; if let c = Card.Group.allCases.lazy.compactMap({ self.agents.group($0).first }).first { open(.agent(c.id)) } }
  /// Escape in a list: first the details close, then the keyboard goes back to the terminal.
  private func leave() { if details.what != nil { details.leave() } else { focusTerm() } }

  // ---- agents ----

  /// A new Mac has no git until Apple's command line tools are there.
  func need(_ no: Bool) {
    guard no else { if gitless { gitless = false; welcome.need = nil; project?.refresh() }; return }; gitless = true
    welcome.need = ("Agents need git, which comes with Apple's command line tools.", "Install them", { [unowned self] in let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select"); p.arguments = ["--install"]; try? p.run(); say("macOS asks you to install them. Open Irbis again when it is done.") }); if project != nil { say("Agents need git. Run xcode-select --install", bad: true) }
  }
  /// The models you can use now, or why there are none. While they are looked for there is no reason yet.
  private var usable: ([Model], String?) { (store.tools.filter(\.signedIn).flatMap(\.models), base.finding || store.tools.isEmpty ? nil : store.tools.first { !$0.signedIn }?.hint ?? "No agent is ready") }
  func ready() { let u = usable; if !u.0.isEmpty || u.1 != nil { point?.know(u.0, none: u.1) }; if home { greet() }; agents.missing = store.tools.isEmpty || store.tools.contains(where: \.signedIn) ? nil : store.tools.first }
  func togglePoint(_ again: Item? = nil, at spot: NSRect? = nil) {
    endTour(); if point != nil { return closePoint() }; closePalette(); guard workplace != nil, sheet == nil, ship == nil else { if away?.ready == true, away?.git == nil { say("Agents on a server need a git repository") }; return }; if panel != nil { usage() }; DispatchQueue.global(qos: .utility).async { _ = LoginEnv.get() }; var t: [Point.Target] = []
    for v in deck.visible { t += v.session.spots().map { Point.Target(item: $0.item, rect: convert(v.rect($0.rows), from: v)) } }
    let web = browser.flatMap { $0.isHidden ? nil : $0 }; if let web { t += web.errorRows().map { .init(item: $0.0, rect: convert($0.1, from: web)) } }
    if !side.isHidden {
      let l = side.list; for i in l.shown { let r = l.rect(i); guard r.minY >= -1, r.maxY <= l.bounds.height + 1, l.can(i) else { continue }; let at = convert(r.insetBy(dx: 6, dy: 0), from: l)
        if side.view == .files { let f = side.tree.rows[i]; if case .hidden = f.kind { continue }; t.append(.init(item: Item(kind: .path, label: f.entry.path, path: f.entry.path, dir: f.entry.dir), rect: at)) }
        else if case .card(let id) = agents.cells[i], let c = agents.cards[id], [.done, .kept].contains(c.state) { var i = Item(kind: .card, label: c.request, text: (try? String(contentsOfFile: store.folder(id) + "/change.diff", encoding: .utf8)).map { String($0.prefix(200_000)) } ?? c.answer ?? ""); i.card = id; i.request = c.request; t.append(.init(item: i, rect: at)) } } }
    var u = usable; if workplace?.far != nil, !u.0.isEmpty { u.0 = able(u.0); if u.0.isEmpty { u.1 = "Servers need Claude Code, Codex or OpenCode" } }; let v = Point(t, models: u.0, recents: store.settings.recents, wanted: store.settings.defaultModel ?? store.settings.model, none: u.1); v.experimental = { [unowned self] in store.settings.experimental($0) }; if store.settings.showsCubs { v.cubs = store.settings.cubs; v.cubbed = store.settings.cub }; v.frame = bounds; v.close = { [unowned self] in closePoint() }
    v.start = { [unowned self] text, items, models, cub, from in Task { await launch(text, items, models, cub, from) } }; point = v; addSubview(v)
    if let web { let l = web.sights.filter { !$0.site.view.isHidden && $0.site.address != nil }; v.pages = l.map { s in let r = convert(s.site.view.bounds, from: s.site.view); return Point.Page(rect: r) { [weak self, weak s] p in guard let self, let s, let (i, at) = await s.site.at(s.site.view.convert(p, from: self)) else { return nil }; return .init(item: i, rect: self.convert(at, from: s.site.view)) } }; Task { [weak v] in for s in l { let f = await s.site.all(); v?.add(f.map { .init(item: $0.0, rect: self.convert($0.1, from: s.site.view)) }) } } }
    v.begin(); if !store.settings.pointed { store.settings.pointed = true; deck.pointed() }
    // A very tall error leaves no free place. The left panel makes one.
    if side.isHidden { v.noRoom = { [unowned self] i in closePoint(); toggleSide(); togglePoint(i) } }; if let again { v.pick(like: again, at: spot.map { convert($0, from: nil) }) }
  }
  func closePalette() { guard let p = palette else { return }; palette = nil; p.removeFromSuperview(); focusTerm() }
  func closePoint() { closePalette(); guard let p = point else { return }; point = nil; p.tidy(); p.removeFromSuperview(); focusTerm() }
  private func launch(_ text: String, _ items: [Item], _ models: [Model], _ cub: Cub?, _ from: NSRect) async {
    guard let p = workplace else { return }; var items = items; let sites = browser?.sights ?? []; for (n, i) in items.enumerated() where [.element, .console].contains(i.kind) && i.image == nil { if let s = sites.first(where: { $0.site.address?.absoluteString == i.url }) { items[n] = await s.site.finish(i) } }
    // Pointing at an agent's own version tells that agent. A new one would not have its changes.
    if let u = items.first?.url.flatMap(URL.init(string:)), let c = manager.owner(of: u) { closePoint(); do { if let b = browser, let s = b.sights.first(where: { $0.card == c.id }) { b.drop(s) }; await manager.endTry(c.id); try await manager.redirect(c.id, text, items); say("Sent to the agent that made this version"); open(.agent(c.id)) } catch { say("\(error)", bad: true) }; return }
    do {
      let model = models[0], all = models.count > 1 ? try await manager.race(project: p.path, request: text, items: items, models: models) : [try await manager.start(project: p.path, request: text, items: items, model: model, cub: cub)], c = all[0]; for o in all.dropFirst() { agents.put(manager.card(o.id) ?? o) }; store.settings.recents = Array(([text] + store.settings.recents.filter { $0 != text }).prefix(30)); store.settings.cub = cub?.id; if cub == nil { store.settings.model = model.key }; closePoint(); base.allowNews()
      agents.put(manager.card(c.id) ?? c, arriving: true); let to = side.isHidden ? nil : agents.place(c.id); if let to { Point.fly(from: from, to: convert(to, from: nil), over: self) { [weak self] in self?.agents.landed() } } else { agents.landed() }; count()
    } catch { say("\(error)", bad: true); point?.failed() }
  }

  // ---- shortcuts ----

  func jump(_ n: Int) { let l = agents.listed; guard l.indices.contains(n - 1) else { return }; closePoint(); if !store.settings.sidebar { toggleSide() }; side.show(.agents); window?.makeFirstResponder(agents); open(.agent(l[n - 1])) }
  func toggleSide() { closePoint(); let had = window?.firstResponder === side.list; store.settings.sidebar.toggle(); place(); agents.wake(); if !store.settings.sidebar, had { focusTerm() } }
  /// The keyboard goes to the list, or back to the terminal.
  func toList() { closePoint(); if window?.firstResponder === side.list { return focusTerm() }; if !store.settings.sidebar { toggleSide() }; if !agents.cards.isEmpty { side.show(.agents) }; window?.makeFirstResponder(side.list) }
  func openPanel() { closePoint(); pick() }
  func settings(_ page: SettingsSheet.Page? = nil) {
    if let s = sheet { if let page, page != s.page { return s.open(page) }; s.removeFromSuperview(); sheet = nil; focusTerm(); return }; closePoint(); if panel != nil { usage() }
    let s = SettingsSheet(self, page); s.frame = bounds; sheet = s; addSubview(s); s.appear(); window?.makeFirstResponder(s)
  }
  func restyle() { let s = store.settings; TermView.prefs = s; Glyphs.style = (Glyphs.has(s.font) ? s.font : Settings.ownFont, s.safeSize, s.safeLine); deck.restyle() }
  func zoom(_ d: Int) { change { $0.fontSize = d == 0 ? 13 : min(32, max(8, $0.safeSize.rounded() + Double(d))) }; sheet?.build() }
  func preview(_ v: Int) { paint(v) }
}
/// A plain blur of what lies behind the window, the way other terminals do it. AppKit only offers materials, and those are nearly solid. Where macOS does not have it, the material stays.
@MainActor enum Blur {
  private typealias Main = @convention(c) () -> Int32; private typealias Put = @convention(c) (Int32, Int, Int32) -> Int32
  private static let all = UnsafeMutableRawPointer(bitPattern: -2), main = dlsym(all, "CGSMainConnectionID").map { unsafeBitCast($0, to: Main.self) }, put = dlsym(all, "CGSSetWindowBackgroundBlurRadius").map { unsafeBitCast($0, to: Put.self) }
  static func set(_ w: NSWindow, _ r: Int32) -> Bool { guard w.windowNumber > 0, let main, let put else { return false }; return put(main(), w.windowNumber, r) == 0 }
}
/// News with something to press: a web server is running.
final class Offer: Pane {
  private let text: String, yes: Button, no: Button
  init(_ t: String, yes y: String = "Open", open: @escaping () -> Void, no n: @escaping () -> Void) { text = t; yes = Button(y, go: open); no = Button("", .ghost, picture: T.icon("x", T.dim), label: "Not now", go: n); super.init(); fill = T.float; layer?.cornerRadius = 10; yes.on = true; yes.setAccessibilityLabel(y == "Open" ? "Open \(t)" : "\(y): \(t)"); addSubview(yes); addSubview(no) }
  required init?(coder: NSCoder) { fatalError() }
  private var words: NSAttributedString { T.str(text, T.ui(), T.text) }
  var wanted: NSSize { NSSize(width: words.size().width.rounded(.up) + 16 + 12 + yes.wanted.width + 4 + 26 + 6, height: 36) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let y = yes.wanted.width; no.frame = NSRect(x: n.width - 32, y: 6, width: 26, height: 24); yes.frame = NSRect(x: n.width - 36 - y, y: 5, width: y, height: 26) }
  override func draw(_ d: NSRect) { T.draw(words, NSRect(x: 16, y: 8, width: yes.frame.minX - 20, height: 20)) }
}
/// The gap between two panels. Drag it to change their width.
final class Grip: Pane {
  var moved: (CGFloat, Bool) -> Void = { _, _ in }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  private func x(_ e: NSEvent) -> CGFloat { superview?.convert(e.locationInWindow, from: nil).x ?? 0 }
  override func mouseDown(with e: NSEvent) {}; override func mouseDragged(with e: NSEvent) { moved(x(e), false) }; override func mouseUp(with e: NSEvent) { moved(x(e), true) }
}
