import AppKit
import IrbisCore

/// The Irbis mark in the menu bar, while Irbis is open. It says how many agents need you, and its menu has what you would otherwise open a window for.
@MainActor final class Tray: NSObject, NSMenuDelegate {
  private unowned let base: Base; private var item: NSStatusItem?; let menu = NSMenu()
  init(_ b: Base) { base = b; super.init(); menu.delegate = self; menu.autoenablesItems = false }
  /// The leopard of the app icon, in the ink of the menu bar.
  private static let mark: NSImage? = { let i = Bundle.main.resourceURL.flatMap { NSImage(contentsOf: $0.appendingPathComponent("brand/mark.svg")) }; i?.size = NSSize(width: 21, height: 17); i?.isTemplate = true; return i }()
  /// The mark stays where you put it when it still had its earlier name.
  private static func place() { let d = UserDefaults.standard, k = "NSStatusItem Preferred Position "; if d.object(forKey: k + "Irbis") == nil, let v = d.object(forKey: k + "Nokto") { d.set(v, forKey: k + "Irbis") } }
  #if IRBIS_DRIVER
  private static let shown = ProcessInfo.processInfo.environment["IRBIS_TRAY"] != nil
  var real: [String: Any] { ["there": item != nil, "visible": item?.isVisible ?? false, "title": item?.button?.title ?? "", "says": item?.button?.accessibilityLabel() ?? "", "wide": Double(item?.button?.frame.width ?? 0), "image": item?.button?.image != nil] }
  #else
  private static let shown = false
  #endif
  /// Shows or takes away the icon, and counts again. Tests build the menu without putting anything in your real menu bar.
  func tick() {
    guard base.store.settings.tray, !base.always || Self.shown else { if let i = item { NSStatusBar.system.removeStatusItem(i); item = nil }; return }
    if item == nil { let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.button?.image = Self.mark; i.button?.imagePosition = .imageLeading; i.menu = menu; Self.place(); i.autosaveName = "Irbis"; item = i }
    let n = calls, t = n > 0 ? " \(n)" : ""; if let b = item?.button, b.title != t || b.toolTip == nil { b.title = t; b.toolTip = n > 0 ? "\(n) \(n == 1 ? "needs" : "need") you" : "Irbis"; b.setAccessibilityLabel("Irbis" + (n > 0 ? ", \(n) \(n == 1 ? "needs" : "need") you" : "")) }
  }
  var calls: Int { base.manager.every.filter { $0.state == .needsMe }.count + base.shells.reduce(0) { $0 + $1.desk.wishes.count } }

  // ---- the menu, made new each time it opens ----

  private final class Act: NSObject { let go: () -> Void; init(_ g: @escaping () -> Void) { go = g } }
  @objc private func run(_ i: NSMenuItem) { (i.representedObject as? Act)?.go() }
  @discardableResult private func add(_ m: NSMenu, _ t: String, _ note: String = "", icon: NSImage? = nil, tip: String? = nil, _ go: (() -> Void)? = nil) -> NSMenuItem {
    let i = NSMenuItem(title: t, action: go == nil ? nil : #selector(run(_:)), keyEquivalent: ""); i.target = self; i.isEnabled = go != nil; i.representedObject = go.map(Act.init); i.image = icon; i.toolTip = tip; if !note.isEmpty { if #available(macOS 14.4, *) { i.subtitle = note } else { i.title = "\(t), \(note)" } }; m.addItem(i); return i
  }
  private func head(_ t: String) { if menu.numberOfItems > 0 { menu.addItem(.separator()) }; menu.addItem(.sectionHeader(title: t)) }
  private static func short(_ s: String, _ n: Int = 48) -> String { let l = s.split(whereSeparator: \.isWhitespace).joined(separator: " "); return l.count > n ? String(l.prefix(n)) + "…" : l }
  private func open(_ s: Shell?) { if !base.always { NSApp.activate() }; if let s { base.show(s) } else if base.shells.allSatisfy(\.closed) { base.reopen() } else if let f = base.front { base.show(f) } }

  func menuNeedsUpdate(_ m: NSMenu) {
    guard m === menu else { return }; menu.removeAllItems(); let all = base.manager.every, called = { (c: Card) in Shell.called(c.project) }
    let asks = all.filter { $0.state == .needsMe }.sorted { $0.createdAt < $1.createdAt }, wishes = base.shells.flatMap { s in s.desk.wishes.map { (s, $0) } }
    if !asks.isEmpty || !wishes.isEmpty { head("Needs you") }
    for c in asks { let i = add(menu, Self.short(c.request), "\(called(c)). \(c.ask.map(Self.what) ?? "Waits for you")", icon: T.dot(T.yellow)) { [weak self] in self?.show(c) }; if let a = c.ask, [.permission, .site, .rerun].contains(a.kind) { i.submenu = decide(a.command, a.reason, a.risk, show: { [weak self] in self?.show(c) }) { [weak self] yes in self?.base.manager.decide(c.id, a.id, yes ? .once : .deny) } } }
    for (s, w) in wishes { let i = add(menu, "\(w.who) wants to run a command", "In \(w.place)", icon: T.dot(T.yellow)) {}; i.submenu = decide(w.command, nil, w.risk, show: { [weak self] in self?.open(s) }) { [weak s] yes in s?.desk.settle(w.id, yes, always: false) } }
    let done = all.filter { [.done, .failed].contains($0.state) }.sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }; if !done.isEmpty { head("Ready to review") }
    for c in done.prefix(5) { let t = c.status; add(menu, Self.short(c.request), "\(called(c)). \(t.word)", icon: T.dot(t.tone == .green ? T.green : t.tone == .red ? T.red : t.tone == .orange ? T.orange : T.gray)) { [weak self] in self?.show(c) } }; if done.count > 5 { add(menu, "\(done.count - 5) more") { [weak self] in self?.show(done[5]) } }
    let pulls = base.shells.flatMap { s in s.deck.rooms.flatMap { r in base.following.of(r).map { (s, r, $0) } } }; if !pulls.isEmpty { head("Pull requests") }
    for (s, r, p) in pulls.prefix(6) { add(menu, Self.short(p.title), "\(Shell.called(r)) #\(p.number). \(p.status.word)" + (p.open > 0 ? ", \(p.said)" : ""), icon: T.dot(Shell.ink(p.status.tone))) { [weak self, weak s] in guard let self, let s else { return }; open(s); if s.home || r != s.deck.front { s.turn(to: r) }; s.side.show(.agents); s.see(pull: p.link) } }
    // Your own agents in terminals, on this Mac and on servers, and those Irbis started.
    let guests = base.shells.flatMap { s in s.deck.rooms.flatMap { r in s.deck.guests(r).map { (s, r, $0) } } }, busy = all.filter { [.working, .queued].contains($0.state) }.sorted { ($0.startedAt ?? .infinity) < ($1.startedAt ?? .infinity) }; if !busy.isEmpty { head("Working") }
    for c in busy.prefix(8) { add(menu, Self.short(c.request), "\(called(c)). \(c.state == .queued ? "Waits in line" : Self.short(c.action ?? "Working", 40))", icon: T.dot(c.state == .queued ? T.gray : T.blue)) { [weak self] in self?.show(c) } }
    if !guests.isEmpty { head("In your terminals") }
    for (s, r, g) in guests.prefix(12) { add(menu, Self.short(g.name), "\(g.name == g.tool ? "" : g.tool + ". ")\(Shell.called(r)). \(g.working ? "Working" : "Your turn")", icon: T.dot(g.working ? T.blue : T.gray)) { [weak self, weak s] in guard let self, let s else { return }; open(s); if s.home || r != s.deck.front { s.turn(to: r) }; s.deck.visit(g.id) } }
    let servers = base.shells.flatMap { s in s.deck.rooms.compactMap { r in Remote.name(r).map { (s, $0, s.deck.link(r)) } } }, open_ = Set(servers.map(\.1)), old = base.store.settings.projects.compactMap(Remote.name).filter { !open_.contains($0) }; if !servers.isEmpty || !old.isEmpty { head("Servers") }
    for (s, n, l) in servers { add(menu, n, l.words, icon: T.dot(l.good ? T.green : T.orange)) { [weak self, weak s] in self?.open(s); s?.server(n) } }
    for n in old.prefix(3) { add(menu, n, "Not open", icon: T.dot(T.quiet)) { [weak self] in self?.open(nil); self?.base.front?.server(n) } }
    let limits = base.agents.filter { !$0.rows.isEmpty }; if !limits.isEmpty { head("Limits") }
    for a in limits { add(menu, a.name, a.rows.map { r in "\(r.name) \(r.words)" }.joined(separator: ", ") + (a.old ? ", a while ago" : ""), icon: T.tool(a.id)) { [weak self] in self?.open(nil); if let s = self?.base.front, s.panel == nil { s.usage(a.id) } } }
    if menu.numberOfItems == 0 { add(menu, "No agents running") }; menu.addItem(.separator())
    add(menu, "New Terminal") { [weak self] in guard let self else { return }; let s = base.front; open(nil); if s?.home == true { s?.terminal() } else { s?.deck.newTab() } }
    add(menu, "Connect to a Server…") { [weak self] in self?.open(nil); self?.base.front?.servers() }; add(menu, "Open Irbis") { [weak self] in self?.open(nil) }
    menu.addItem(.separator()); add(menu, "Quit Irbis") { (NSApp.delegate as? App)?.quit(nil) }
  }
  private static func what(_ a: Ask) -> String { switch a.kind { case .permission, .rerun: return a.own == true ? "Wants to use your Claude setup" : "Wants to run a command"; case .site: return "Wants to open a site"; case .question: return "Has a question"; case .stuck: return "May be stuck"; case .budget: return "Used its budget" } }
  private func show(_ c: Card) { open(base.has(Remote.home(c.project)) ?? base.front); base.find(c.id) }
  /// Yes and no, but only below the whole command. One that is too long to read here is decided in the window.
  private func decide(_ command: String, _ reason: String?, _ risk: String?, show: @escaping () -> Void, _ done: @escaping (Bool) -> Void) -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false; let lines = command.components(separatedBy: .newlines), fits = lines.count <= 6 && lines.allSatisfy { $0.count <= 90 } && !command.isEmpty
    if let r = reason, !r.isEmpty { add(m, Self.short(r, 90)) }; for l in fits ? lines : Array(lines.prefix(3)).map({ $0.count > 90 ? String($0.prefix(90)) + "…" : $0 }) { let i = add(m, l); i.attributedTitle = NSAttributedString(string: l, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.labelColor]) }
    if let r = risk { add(m, Self.short(r, 90), icon: T.dot(T.orange)) }; m.addItem(.separator())
    if fits { add(m, "Allow Once") { done(true) }; add(m, "Deny") { done(false) } } else { add(m, "Too long to decide here") }; add(m, "Show in Irbis") { show() }; return m
  }
  #if IRBIS_DRIVER
  /// What the menu would show, line by line, and a way to choose from it.
  func lines() -> [String] { menuNeedsUpdate(menu); func l(_ m: NSMenu, _ d: String) -> [String] { m.items.flatMap { i -> [String] in if i.isSeparatorItem { return [] }; var n = ""; if #available(macOS 14.4, *) { n = i.subtitle ?? "" }; return [d + i.title + (n.isEmpty ? "" : " | " + n)] + (i.submenu.map { l($0, d + "  ") } ?? []) } }; return l(menu, "") }
  func choose(_ path: [String]) -> Bool { menuNeedsUpdate(menu); var m = menu; for (n, p) in path.enumerated() { guard let i = m.items.first(where: { $0.title.hasPrefix(p) }) else { return false }; if n == path.count - 1 { guard i.isEnabled else { return false }; run(i); return true }; guard let s = i.submenu else { return false }; m = s }; return false }
  #endif
}
extension Deck {
  /// How the connection to a server stands, over all its tabs.
  func link(_ r: String) -> (good: Bool, words: String) {
    let l = (tabs(r)?.list ?? []).flatMap(\.root.leaves).compactMap { terms[$0.id]?.session.far }, n = l.filter { $0.program != nil }.count; guard !l.isEmpty else { return (true, "Open") }
    if l.contains(where: { $0.state == .signin }) { return (false, "Wants you to sign in again") }; if l.contains(where: { $0.state == .lost }) { return (false, "Connection lost, trying again") }; if l.contains(where: { $0.state == .connecting }) { return (false, "Connecting") }; if l.contains(where: { $0.state == .ask || $0.state == .refused }) { return (false, "Not connected yet") }
    return (true, "Connected" + (n == 0 ? "" : ", \(n) running"))
  }
}
