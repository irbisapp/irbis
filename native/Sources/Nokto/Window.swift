import AppKit
import NoktoCore

/// Everything in the window, and what the shortcuts do. Three panels on a see-through ground: left, terminal, details.
@MainActor final class Shell: Pane {
  let store: Store, manager: Manager, bar = TopBar(), side: Side, details: Details, back = NSVisualEffectView(), tint = Pane(), ground = Pane(), welcome = Welcome(), clip: NSPasteboard, always: Bool
  let deck: Deck, grips = [Grip(), Grip(), Grip()]; private(set) var browser: Browser?, offer: Offer?; var term: TermView? { deck.term }; var agents: AgentList { side.agents }
  private(set) var project: Project?, loose = false, point: Point?, sheet: SettingsSheet?, panel: UsagePanel?; var asking: Knock?, want: Want?; private(set) lazy var desk = Desk(deck, store); var updates: Updater?; let updateButton = Button("", .main) {}, news = News(); var palette: Palette?; private var toastView: Hint?, toastEnd: DispatchWorkItem?, finding = false, gitless = false
  /// The first screen is in front. `loose` is a terminal without a project. `here` is the project you are looking at.
  var home = true; var here: Project? { home ? nil : project }
  init(_ s: Store, clip c: NSPasteboard, always a: Bool) {
    store = s; manager = Manager(s); side = Side(manager); details = Details(manager); clip = c; always = a; deck = Deck(s, clip: c, always: a); super.init(); restyle()
    back.material = .underWindowBackground; back.blendingMode = .behindWindow; back.state = .active; ground.fill = T.page; ground.layer?.cornerRadius = 10; [back, tint, ground, bar, side, deck, details, welcome].forEach(addSubview); grips.forEach(addSubview); updateButton.go = { [unowned self] in update() }; updateButton.isHidden = true; addSubview(news); addSubview(updateButton); details.isHidden = true; glass()
    manager.changed = { [unowned self] c in if c.project == project?.path { let first = agents.cards.isEmpty; agents.put(c); details.update(c); if c.state != .done, let b = browser, let s = b.sights.first(where: { $0.card == c.id }) { b.drop(s) }; if first { side.show(.agents) } }; count() }
    manager.removed = { [unowned self] id in agents.remove(id); if details.what?.card == id { closeDetails() }; count() }; manager.filesChanged = { [unowned self] in project?.refresh() }
    manager.limitsChanged = { [unowned self] in bar.meter.limits = store.limits; bar.meter.tick(); panel?.build() }; bar.meter.limits = s.limits; bar.meter.go = { [unowned self] in usage() }
    watch = Watch(line.limits) { [unowned self] d, at in manager.terminal(d, at: at) }
    manager.attention = { [unowned self] c, a in notes.add(Note(c, a)) }; manager.note = { [unowned self] n in if NSApp.isActive || always { say("\(n.title). \(n.body)") }; notes.add(n) }
    let toast = { [unowned self] (t: String, bad: Bool) in say(t, bad: bad) }; details.toast = toast; side.toast = toast; deck.toast = toast; deck.titled = { [unowned self] t in window?.title = t.isEmpty ? "Nokto" : t }; deck.point = { [unowned self] in togglePoint($0, at: $1) }; deck.served = { [unowned self] in heard($0) }; deck.local = { [unowned self] in openBrowser($0) }
    deck.guested = { [unowned self] in agents.guests = deck.guests(); side.visited = !agents.guests.isEmpty; count() }; desk.changed = { [unowned self] in wish() }; desk.say = { [unowned self] in say($0) }; desk.asks = { [unowned self] w in notes.add(Note(.needsMe, "\(w.who) needs you", "It wants to run a command in \(w.place).")); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(w.who) wants to run a command", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    desk.opened = { [unowned self] p in store.settings.projects = Array((store.settings.projects.filter { $0 != p } + [p]).suffix(12)); store.settings.visited[p] = Date().timeIntervalSince1970; count() }; bar.go = { [unowned self] in turn(to: $0) }; bar.shut = { [unowned self] in shut($0) }; agents.visit = { [unowned self] in closePoint(); deck.visit($0) }
    if let r = Bundle.main.resourceURL { manager.bin = r.path + "/bin"; manager.makePage = { Site(mine: false) } }; details.tryIt = { [unowned self] in tryIt($0, compare: $1) }; grips[2].moved = { [unowned self] x, end in store.settings.browserWidth = Double(max(280, (browser?.frame.maxX ?? 0) - x)); place(live: !end) }
    agents.show = { [unowned self] in open(.agent($0)) }; agents.recheck = { [unowned self] in findTools(force: true) }; side.tree.show = { [unowned self] in open($1 ? .change($0) : .file($0)) }; agents.leave = { [unowned self] in leave() }; side.tree.leave = { [unowned self] in leave() }
    details.close = { [unowned self] in closeDetails() }; details.go = { [unowned self] in open($0) }; details.decided = { [unowned self] id in if details.what == .agent(id) { if let n = upNext { open(.agent(n)) } else { closeDetails() } } }; details.wide = { [unowned self] in if details.bounds.width < 640 { width = 640; place() } }
    bar.openProject = { [unowned self] in goHome() }; bar.left = { [unowned self] in toggleSide() }; bar.right = { [unowned self] in toggleDetails() }; welcome.open = { [unowned self] in if let p = $0 { open(p) } else { pick() } }; welcome.terminal = { [unowned self] in terminal() }; welcome.back = { [unowned self] in leaveHome() }
    grips[0].moved = { [unowned self] x, end in store.settings.sidebarWidth = Double(min(400, max(220, x - 12))); place(live: !end) }; width = CGFloat(s.settings.detailsWidth); grips[1].moved = { [unowned self] x, end in width = max(280, bounds.width - x - 12); place(live: !end); if end { width = details.frame.width; store.settings.detailsWidth = Double(width) } }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(looksChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  /// Something came to lie on top, or went away: every pointer is worked out again, also when the mouse does not move.
  private func pointers(_ v: NSView, came: Bool) { let cover = came && !(v is Point) && v.frame == bounds; DispatchQueue.main.async { [weak self] in self?.window?.resetCursorRects(); if cover { NSCursor.arrow.set(); self?.calm() } } }
  override func didAddSubview(_ v: NSView) { super.didAddSubview(v); if window != nil { pointers(v, came: true) } }
  override func willRemoveSubview(_ v: NSView) { super.willRemoveSubview(v); if window != nil { pointers(v, came: false) } }

  // ---- usage and news ----

  private var watch: Watch?
  /// Claude Code's own settings folder. The test driver never touches the real one.
  private(set) lazy var line: StatusLine = {
    #if NOKTO_DRIVER
    StatusLine(claude: store.home + "/claude", data: store.home)
    #else
    StatusLine(claude: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude", data: store.home)
    #endif
  }()
  /// The skill about the `nokto` command. The test driver never touches the real folders.
  private(set) lazy var guide: Guide = {
    #if NOKTO_DRIVER
    Guide(claude: store.home + "/claude", agents: store.home + "/agents")
    #else
    Guide(claude: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude", agents: NSHomeDirectory() + "/.agents")
    #endif
  }()
  func teach(_ on: Bool) { do { if on { try guide.add(); say("Added. New sessions of Claude Code and Codex know it") } else { try guide.remove(); say("Removed") } } catch { say("\(error)", bad: true) } }
  func join(_ on: Bool) -> Bool { do { if on { try line.connect(); say("Connected. Your status line looks the same") } else { try line.disconnect(); say("Disconnected. Your status line is as it was") } } catch { say("\(error)", bad: true) }; return line.on }

  static let hello = Note(.done, "Notifications work", "Nokto tells you here when an agent is done or needs you.")
  #if NOKTO_DRIVER
  private func allowNews() {}
  func testNews() { told.append(Self.hello) }
  func newsBlocked(_ f: @escaping (Bool) -> Void) { f(false) }
  var told: [Note] = [], away = false
  private lazy var notes = Notifier(settings: { [unowned self] in store.settings }, away: { [unowned self] in away }, show: { [unowned self] in told.append($0) })
  #else
  private lazy var banner = Banner { [unowned self] in find($0) }
  private func allowNews() { if store.settings.notify { banner.ask() } }
  func testNews() { banner.show(Self.hello) }
  func newsBlocked(_ f: @escaping (Bool) -> Void) { banner.blocked(f) }
  private lazy var notes = Notifier(settings: { [unowned self] in store.settings }, away: { !NSApp.isActive }, show: { [unowned self] in banner.show($0) })
  #endif
  /// A notification opens its agent, also when another project is in front.
  func find(_ id: String) { guard let c = manager.card(id) else { return }; closePoint(); if here?.path != c.project { open(c.project) }; if project?.path == c.project { side.show(.agents); open(.agent(id)) } }
  func usage() {
    if let p = panel { p.removeFromSuperview(); panel = nil; focusTerm(); return }; closePalette(); guard here != nil, sheet == nil else { return }; closePoint(); let p = UsagePanel(store, linked: line.on, join: { [unowned self] in join($0) }) { [unowned self] in project.map { manager.cards($0.path) } ?? [] }
    p.frame = bounds; p.close = { [unowned self] in usage() }; p.turn = { [unowned self] in manager.setSaver($0) }; panel = p; addSubview(p); p.appear(); window?.makeFirstResponder(p)
  }

  // ---- looks ----

  /// Light or dark, for every window, menu and question of Nokto's own.
  static func wear(_ light: Bool) { T.light = light; NSApp.appearance = NSAppearance(named: light ? .aqua : .darkAqua) }
  /// Only the ground is see-through. Text, icons, status colors and brackets are drawn solid on top of it.
  func glass() { let off = T.opaque || store.settings.see == 0; paint(store.settings.see); window?.isOpaque = off; window?.backgroundColor = off ? T.solid : NSColor(white: 0, alpha: 0.001) }
  /// The desktop shows through a soft blur, darkened so that text stays easy to read over a white page too.
  private func paint(_ see: Int) {
    let off = T.opaque || see == 0, clear = !off && window.map { Blur.set($0, 28) } ?? false; if off, let w = window { _ = Blur.set(w, 0) }
    back.isHidden = off || clear; let s = CGFloat(see) / 100
    // Dark text is lost sooner on a dark desktop than light text on a bright one, so the light look lets less through.
    tint.fill = off ? T.solid : T.pair(NSColor(srgbRed: 0.02, green: 0.02, blue: 0.024, alpha: 1 - (clear ? 0.72 : 1) * s), T.rgb(0xD8D8DA, 1 - (clear ? 0.4 : 0.6) * s))
  }
  @objc private func looksChanged() { glass() }
  private var width: CGFloat = 480; static let gap: CGFloat = 8
  /// While you drag an edge the terminal keeps its size. It changes once, when you let go.
  func place(live: Bool = false) {
    let g = Self.gap, w = bounds.width, on = here != nil, H = max(0, bounds.height - 40 - g), s = on && store.settings.sidebar ? min(CGFloat(store.settings.sidebarWidth), max(220, w * 0.3)) : 0, x = g + (s > 0 ? s + g : 0), room = w - x - g
    // The terminal stays the largest panel.
    var c = on && details.what != nil ? min(max(280, min(width, (room - g) / 2 - 1)), max(120, room - 160)) : 0, b: CGFloat = 0
    // The browser stands between them. Without room for all three it waits until the details close.
    if !on { browser?.isHidden = true }; if on, let v = browser { if c > 0 { c = min(c, max(280, (room - 2 * g) * 0.32)) }; b = min(max(280, CGFloat(store.settings.browserWidth)), room - (c > 0 ? c + g : 0) - g - 280); if b < 280 { b = 0 }; v.isHidden = b == 0; if b > 0 { v.frame = NSRect(x: w - g - (c > 0 ? c + g : 0) - b, y: 40, width: b, height: H) } }
    back.frame = bounds; tint.frame = bounds; bar.frame = NSRect(x: 0, y: 0, width: w, height: 40); side.isHidden = s == 0; details.isHidden = c == 0; if s > 0 { side.frame = NSRect(x: g, y: 40, width: s, height: H) }; if c > 0 { details.frame = NSRect(x: w - g - c, y: 40, width: c, height: H) }
    let mid = NSRect(x: x, y: 40, width: max(100, room - (c > 0 ? c + g : 0) - (b > 0 ? b + g : 0)), height: H); ground.frame = mid; ground.isHidden = home; if !live, !home, deck.frame != mid { deck.frame = mid }; deck.isHidden = home; welcome.isHidden = !home; welcome.frame = NSRect(x: 0, y: 40, width: w, height: H); point?.frame = bounds; sheet?.frame = bounds; asking?.frame = bounds; putWish(); panel?.frame = bounds; palette?.frame = bounds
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
  var toastText: String { toastView?.text ?? "" }
  private func putToast() { if let v = toastView { let s = v.wanted; v.frame = NSRect(x: (bounds.width - s.width) / 2, y: 2, width: s.width, height: s.height) }; if let o = offer { let s = o.wanted; o.frame = NSRect(x: (bounds.width - s.width) / 2, y: 2, width: s.width, height: s.height) } }
  func count() { let all = here.map { manager.cards($0.path) } ?? []; if home { greet() }; bar.show(here, all, loose: loose && !home, full: window?.styleMask.contains(.fullScreen) == true)
    bar.others = home ? [] : deck.rooms.filter { $0 != deck.front }.map { p in let c = manager.cards(p), g = deck.guests(p); return .init(path: p, name: Self.called(p), calls: c.contains { $0.state == .needsMe } || g.contains { !$0.working }, works: c.contains { $0.state == .working } || g.contains(where: \.working)) }; side.calls = all.contains { $0.state == .needsMe }; bar.panels(!side.isHidden, !details.isHidden, any: !agents.cards.isEmpty) }

  // ---- project and terminal ----

  /// Off until you turn it on in Settings.
  private(set) lazy var phone: Phone = {
    #if NOKTO_DRIVER
    let r = ProcessInfo.processInfo.environment["NOKTO_RELAY"] ?? "ws://127.0.0.1:9 http://127.0.0.1:9" // Never the real one by accident.
    #else
    let r: String? = nil
    #endif
    let p = Phone(manager, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "", relay: r); p.changed = { [weak self] in self?.settleKnock(); if let s = self?.sheet, s.page == .phone { s.build() } }; p.knocked = { [weak self] in self?.knock($0) }
    let c = NSWorkspace.shared.notificationCenter; c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak p] _ in MainActor.assumeIsolated { p?.sleeps() } }; c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak p] _ in MainActor.assumeIsolated { p?.wakes() } }; return p
  }()
  /// Chrome's extension. The driver never touches your real Chrome.
  private(set) lazy var link: Link = {
    let e = ProcessInfo.processInfo.environment, real = (e["HOME"] ?? NSHomeDirectory()) + "/Library/Application Support/Google/Chrome", l = Link(home: store.home, chrome: App.driven == nil ? real : e["NOKTO_CHROME"], program: Bundle.main.executablePath ?? "", source: (Bundle.main.resourcePath ?? "") + "/chrome")
    l.changed = { [weak self] in self?.sheet?.build() }; l.take = { [weak self] i, p in guard let self else { return "Nokto is closing." }; return receive(i, p) }; return l
  }()
  /// Something you pointed at in Chrome. It lands in the request box, with its picture above it. Nothing starts until you say what should happen.
  private func receive(_ i: Item, _ png: Data?) -> String? {
    guard project != nil else { return "Open a project in Nokto first." }; leaveHome(); if window?.attachedSheet != nil { return "Nokto is waiting for an answer to a question." }; var i = i; if sheet != nil { settings() }
    let shot = png.flatMap(NSImage.init(data:)); if let png, shot != nil { let f = NSTemporaryDirectory() + "nokto-\(UUID().uuidString).png"; if (try? png.write(to: URL(fileURLWithPath: f))) != nil { i.image = f } }
    if point == nil { togglePoint() }; point?.bring(i, shot); window?.deminiaturize(nil); window?.makeKeyAndOrderFront(nil); NSApp.activate(); return nil
  }
  func boot(_ path: String?) { link.start(); place(); count(); if let p = path ?? (store.settings.opens == "Last project" ? store.settings.projects.first : nil) { open(p) }; Task { await manager.restore(); if store.settings.phoneOn { phone.start() }; if let p = project { fill(p) }; count(); findTools() } }
  private func pick() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = "Open"; if let w = window { o.beginSheetModal(for: w) { [weak self] in if $0 == .OK, let u = o.url { self?.open(u.path) } } } }
  /// Files until the first agent exists, then agents.
  private func fill(_ p: Project) { agents.reset(manager.cards(p.path)); side.show(agents.cards.isEmpty ? .files : .agents) }
  /// A terminal in your home folder, with no project around it.
  func terminal() {
    if loose { return leaveHome() }; project = nil; loose = true; home = false; closeBrowser(); hideOffer(); closeDetails(); place(); deck.runStrip.hint = false; deck.open(Self.den); count(); say("Type nokto . inside a project to use agents there")
  }
  static let den = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
  static func called(_ p: String) -> String { p == den ? "Terminal" : (p as NSString).lastPathComponent }
  /// Brings an open project to the front.
  func turn(to p: String) { closePoint(); if p == Self.den { terminal() } else { open(p) } }
  /// The next open project, going around.
  func turn(_ n: Int) { let r = deck.rooms; guard r.count > 1, let i = r.firstIndex(of: deck.front) else { return }; turn(to: r[(i + n + r.count) % r.count]) }
  /// Ends the terminals of a project, and goes on with the one before. Agents with a copy of their own work on.
  func shut(_ path: String? = nil) {
    let p = path ?? deck.front; guard deck.rooms.contains(p) else { return }
    deck.sure(p) { [weak self] in guard let self, let i = deck.rooms.firstIndex(of: p) else { return }; let front = p == deck.front; deck.leave(p); guard front else { return count() }
      closeBrowser(); hideOffer(); closeDetails(); project = nil; loose = false; if deck.rooms.isEmpty || home { home = false; goHome() } else { turn(to: deck.rooms[max(0, i - 1)]) } }
  }
  func open(_ path: String) {
    if let p = project, p.path == realpath(path, nil).map({ r in defer { free(r) }; return String(cString: r) }) { return home ? leaveHome() : focusTerm() }; enter(path)
  }
  private func enter(_ path: String) {
    do { let p = try Project(path); project = p; loose = false; home = false; deck.runStrip.hint = !store.settings.pointed; store.settings.visited[p.path] = Date().timeIntervalSince1970; closeBrowser(); hideOffer(); closeDetails(); store.settings.projects = Array(([p.path] + store.settings.projects.filter { $0 != p.path }).prefix(12)); p.changed = { [weak self] in guard let self else { return }; side.refresh(); count(); if case .change? = details.what { details.show(details.what!, project) } }; side.open(p); fill(p); place(); deck.open(p.path); count(); p.refresh() }
    catch { store.settings.projects.removeAll { $0 == path }; count(); say("\(error)", bad: true) }
  }
  func focusTerm() { if home { welcome.focus() } else { deck.focus() } }

  // ---- browser ----

  private var served: [URL] = [], refusals: Set<String> = []
  /// A server started in the terminal. Offered once, and only when it really answers.
  private func heard(_ l: [URL]) {
    guard let u = l.last, let p = u.port else { return }; served.removeAll { Address.place($0) == Address.place(u) }; served.append(u); let at = Address.place(u); guard !refusals.contains(at), browser?.sights.contains(where: { $0.site.address.map(Address.place) == at }) != true else { return }; refusals.insert(at)
    DispatchQueue.global(qos: .utility).async { var up = false; for _ in 0..<20 { if Address.answers(p) { up = true; break }; usleep(250_000) }; DispatchQueue.main.async { [weak self] in guard let self else { return }; guard up else { refusals.remove(at); return }; hideOffer(); if let b = browser, b.empty { return b.go(u) }; let o = Offer("\(at) is running", open: { [weak self] in self?.openBrowser(u) }, no: { [weak self] in self?.hideOffer() }); offer = o; addSubview(o); putToast(); o.appear(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(at) is running. Command L opens it."]); DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak o] in if let self, offer === o { hideOffer() } } } }
  }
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
  func open(_ w: Details.What) {
    let new = details.what == nil, list = window?.firstResponder === side.list; if case .agent(let id) = w { upNext = agents.next(after: id) }; details.show(w, project); agents.chosen = w.card; side.tree.chosen = w.path
    if new { place(); details.appear() } else { count() }; if !list { window?.makeFirstResponder(details.page) }
  }
  func closeDetails() { guard details.what != nil else { return }; let inside = (window?.firstResponder as? NSView)?.isDescendant(of: details) ?? false; details.stop(); agents.chosen = nil; side.tree.chosen = nil; place(); if inside { focusTerm() } }
  /// The agent you are on, or the first one worth a look.
  func toggleDetails() { closePoint(); if details.what != nil { return closeDetails() }; if case .card(let id)? = agents.cells.indices.contains(agents.cursor) ? agents.cells[agents.cursor] : nil { return open(.agent(id)) }; if let c = Card.Group.allCases.lazy.compactMap({ self.agents.group($0).first }).first { open(.agent(c.id)) } }
  /// Escape in a list: first the details close, then the keyboard goes back to the terminal.
  private func leave() { if details.what != nil { details.leave() } else { focusTerm() } }

  // ---- agents ----

  /// Adds the proven agents on this Mac, except those you removed. Then asks every tool what it can do, once a day.
  func findTools(force: Bool = false) {
    guard Tools.looks else { return ask(force) }
    DispatchQueue.global(qos: .userInitiated).async { let l = Added.found(); DispatchQueue.main.async { let s = self.store.settings, new = l.filter { a in !s.removed.contains(a.id) && !s.added.contains { $0.id == a.id } }; if !new.isEmpty { self.change { $0.added += new } }; self.ask(force) } }
  }
  private func ask(_ force: Bool) {
    let known = store.tools, new = Date().timeIntervalSince1970 - 86400; ready(); guard force || known.isEmpty || !known.contains(where: \.signedIn) || known.contains(where: { $0.at < new }) || Set(known.map(\.id)) != Set(Tools.all.map(\.id)), !finding else { return }; finding = true; agents.again.enabled = false
    DispatchQueue.global(qos: .userInitiated).async { let git = Git.ready; DispatchQueue.main.async { self.needGit(!git) } }
    DispatchQueue.global(qos: .userInitiated).async { let l = Tools.all, f = Self.askAll(l); DispatchQueue.main.async { self.finding = false; self.agents.again.enabled = true; self.store.tools = f; self.ready(); self.sheet?.build(); if l.map(\.id) != Tools.all.map(\.id) { self.ask(true) } } }
  }
  /// All at once, because one that does not answer takes its time.
  nonisolated private static func askAll(_ l: [AgentTool]) -> [ToolStatus] { let lock = NSLock(); nonisolated(unsafe) var out = [Int: ToolStatus](); DispatchQueue.concurrentPerform(iterations: l.count) { i in let s = l[i].detect(); lock.lock(); out[i] = s; lock.unlock() }; return l.indices.compactMap { out[$0] } }
  /// Adds an agent and asks only that one what it can do.
  func add(_ a: Added, icon: String? = nil) {
    guard !store.settings.added.contains(where: { $0.id == a.id }) else { return say("\(a.name) is already added", bad: true) }; change { $0.added.append(a); $0.removed.removeAll { $0 == a.id } }; store.tools.append(ToolStatus(id: a.tool, name: a.name, waiting: "Asking it which models it has")); sheet?.build(); let logos = T.logos
    DispatchQueue.global(qos: .userInitiated).async {
      if let icon, let u = URL(string: icon), u.scheme == "https", u.host == Listed.address.host, let d = try? Data(contentsOf: u), d.count < 200_000 { try? FileManager.default.createDirectory(atPath: logos, withIntermediateDirectories: true); try? d.write(to: URL(fileURLWithPath: "\(logos)/\(a.id).svg"), options: .atomic) }
      guard let s = Tools.find(a.tool)?.detect() else { return }; DispatchQueue.main.async { if let i = self.store.tools.firstIndex(where: { $0.id == a.tool }) { self.store.tools[i] = s }; self.ready(); self.sheet?.build() }
    }
  }
  func drop(_ id: String) { change { $0.removed.append(String(id.dropFirst(Added.mark.count))); $0.added.removeAll { $0.tool == id }; $0.passed.removeAll { $0 == id } }; store.tools.removeAll { $0.id == id }; ready(); sheet?.build() }
  /// A new Mac has no git until Apple's command line tools are there.
  private func needGit(_ no: Bool) {
    guard no else { if gitless { gitless = false; welcome.need = nil; project?.refresh() }; return }; gitless = true
    welcome.need = ("Agents need git, which comes with Apple's command line tools.", "Install them", { [unowned self] in let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select"); p.arguments = ["--install"]; try? p.run(); say("macOS asks you to install them. Open Nokto again when it is done.") }); if project != nil { say("Agents need git. Run xcode-select --install", bad: true) }
  }
  private func ready() { if home { greet() }; agents.missing = store.tools.isEmpty || store.tools.contains(where: \.signedIn) ? nil : store.tools.first }
  func togglePoint(_ again: Item? = nil, at spot: NSRect? = nil) {
    if point != nil { return closePoint() }; closePalette(); guard here != nil, sheet == nil else { return }; if panel != nil { usage() }; DispatchQueue.global(qos: .utility).async { _ = LoginEnv.get() }; var t: [Point.Target] = []
    for v in deck.visible { t += v.session.spots().map { Point.Target(item: $0.item, rect: convert(v.rect($0.rows), from: v)) } }
    let web = browser.flatMap { $0.isHidden ? nil : $0 }; if let web { t += web.errorRows().map { .init(item: $0.0, rect: convert($0.1, from: web)) } }
    if !side.isHidden {
      let l = side.list; for i in l.shown { let r = l.rect(i); guard r.minY >= -1, r.maxY <= l.bounds.height + 1, l.can(i) else { continue }; let at = convert(r.insetBy(dx: 6, dy: 0), from: l)
        if side.view == .files { let f = side.tree.rows[i]; if case .hidden = f.kind { continue }; t.append(.init(item: Item(kind: .path, label: f.entry.path, path: f.entry.path, dir: f.entry.dir), rect: at)) }
        else if case .card(let id) = agents.cells[i], let c = agents.cards[id], [.done, .kept].contains(c.state) { var i = Item(kind: .card, label: c.request, text: (try? String(contentsOfFile: store.folder(id) + "/change.diff", encoding: .utf8)).map { String($0.prefix(200_000)) } ?? c.answer ?? ""); i.card = id; i.request = c.request; t.append(.init(item: i, rect: at)) } } }
    let m = store.tools.filter(\.signedIn).flatMap(\.models), v = Point(t, models: m, recents: store.settings.recents, wanted: store.settings.defaultModel ?? store.settings.model, none: finding || store.tools.isEmpty ? nil : store.tools.first { !$0.signedIn }?.hint ?? "No agent is ready"); v.experimental = { [unowned self] in store.settings.experimental($0) }; v.frame = bounds; v.close = { [unowned self] in closePoint() }
    v.start = { [unowned self] text, items, model, from in Task { await launch(text, items, model, from) } }; point = v; addSubview(v)
    if let web { let l = web.sights.filter { !$0.site.view.isHidden && $0.site.address != nil }; v.pages = l.map { s in let r = convert(s.site.view.bounds, from: s.site.view); return Point.Page(rect: r) { [weak self, weak s] p in guard let self, let s, let (i, at) = await s.site.at(s.site.view.convert(p, from: self)) else { return nil }; return .init(item: i, rect: self.convert(at, from: s.site.view)) } }; Task { [weak v] in for s in l { let f = await s.site.all(); v?.add(f.map { .init(item: $0.0, rect: self.convert($0.1, from: s.site.view)) }) } } }
    v.begin(); if !store.settings.pointed { store.settings.pointed = true; deck.pointed() }
    // A very tall error leaves no free place. The left panel makes one.
    if side.isHidden { v.noRoom = { [unowned self] i in closePoint(); toggleSide(); togglePoint(i) } }; if let again { v.pick(like: again, at: spot.map { convert($0, from: nil) }) }
  }
  func closePalette() { guard let p = palette else { return }; palette = nil; p.removeFromSuperview(); focusTerm() }
  func closePoint() { closePalette(); guard let p = point else { return }; point = nil; p.tidy(); p.removeFromSuperview(); focusTerm() }
  private func launch(_ text: String, _ items: [Item], _ model: Model, _ from: NSRect) async {
    guard let p = project else { return }; var items = items; let sites = browser?.sights ?? []; for (n, i) in items.enumerated() where [.element, .console].contains(i.kind) && i.image == nil { if let s = sites.first(where: { $0.site.address?.absoluteString == i.url }) { items[n] = await s.site.finish(i) } }
    // Pointing at an agent's own version tells that agent. A new one would not have its changes.
    if let u = items.first?.url.flatMap(URL.init(string:)), let c = manager.owner(of: u) { closePoint(); do { if let b = browser, let s = b.sights.first(where: { $0.card == c.id }) { b.drop(s) }; await manager.endTry(c.id); try await manager.redirect(c.id, text, items); say("Sent to the agent that made this version"); open(.agent(c.id)) } catch { say("\(error)", bad: true) }; return }
    do {
      let c = try await manager.start(project: p.path, request: text, items: items, model: model); store.settings.recents = Array(([text] + store.settings.recents.filter { $0 != text }).prefix(30)); store.settings.model = model.key; closePoint(); allowNews()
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
  /// Every setting goes through here, so what it changes is on screen at once.
  func change(_ f: (inout Settings) -> Void) {
    let was = store.settings; var n = was; f(&n); guard n != was else { return }; store.settings = n; if n.agents != was.agents { manager.setLimit(n.agents) }; if n.saver != was.saver { manager.setSaver(n.saver) }; if n.light != was.light { Self.wear(n.light) }; if n.see != was.see || n.light != was.light { glass() }; if n.updates != was.updates { updates?.auto(n.updates) }
    let look = { (s: Settings) in [s.theme, s.font, "\(s.safeSize)", "\(s.safeLine)", s.colors, s.cursor, "\(s.blink)", "\(s.scrollback)", s.optionKey, "\(s.copyOnSelect)", "\(s.pasteWarning)", "\(s.history)"] }; if look(n) != look(was) { restyle() }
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
  init(_ t: String, open: @escaping () -> Void, no n: @escaping () -> Void) { text = t; yes = Button("Open", go: open); no = Button("", .ghost, picture: T.icon("x", T.dim), label: "Not now", go: n); super.init(); fill = T.float; layer?.cornerRadius = 10; yes.on = true; yes.setAccessibilityLabel("Open \(t)"); addSubview(yes); addSubview(no) }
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
