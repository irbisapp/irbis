import AppKit
import IrbisCore

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  /// The shared part, and the window you used last.
  private(set) var base: Base!; private var windows: [NSWindow] = []; var shell: Shell! { base?.front }; var window: NSWindow! { shell?.window }; var view: TermView! { shell?.term }
  #if IRBIS_DRIVER
  private var script: Script?; static let driven = ProcessInfo.processInfo.environment["IRBIS_SCRIPT"]
  #else
  static let driven: String? = nil
  #endif
  func applicationDidFinishLaunching(_ n: Notification) {
    Glyphs.register(); let env = ProcessInfo.processInfo.environment, file = Self.driven, home = env["HOME"] ?? NSHomeDirectory()
    let support = home + "/Library/Application Support/", data = support + Move.folder, was = support + Move.before; if env["IRBIS_DATA"] == nil { rename(was, data); bring(support + Move.oldApp, data) }
    // Scripted runs use their own clipboard, so yours is never touched.
    let store = Store(env["IRBIS_DATA"] ?? data); Shell.wear(store.settings.light); Shortcuts.apply(store.settings.keys); T.logos = store.home + "/logos"; base = Base(store, clip: file == nil ? .general : NSPasteboard(name: .init("irbis-script-\(getpid())")), always: file != nil)
    base.make = { [unowned self] in make($0) }; base.gone = { [unowned self] s in windows.removeAll { $0.contentView === s } }; let one = make(store.settings.frame), path = env["IRBIS_PROJECT"].flatMap { $0.isEmpty ? nil : $0 } ?? asked, back = base.start(path)
    one.boot(path ?? (!back && store.settings.opens == "Last project" ? store.settings.projects.first : nil)); if !back { base.show(one) }; if file == nil { NSApp.activate() }; base.boot()
    #if IRBIS_DRIVER
    if let f = env["IRBIS_FEED"] { base.startUpdates(Updater(feed: f)) }
    #else
    if env["IRBIS_DATA"] == nil { base.startUpdates(Updater()) }
    #endif
    #if IRBIS_DRIVER
    if let file { script = Script(file, self); script!.next() }
    #endif
  }

  // ---- windows ----

  /// A window with the first screen. The first one stands where the last one stood, another one a little beside the one in front.
  private func make(_ f: [Double]?) -> Shell {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 868), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    w.title = "Irbis"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none; w.isRestorable = false; w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 900, height: 560); w.tabbingMode = .disallowed; w.center(); Self.seat(w, f)
    if f == nil, let o = window, !o.styleMask.contains(.fullScreen) { w.setContentSize(o.frame.size); w.cascadeTopLeft(from: o.cascadeTopLeft(from: .zero)) }; let s = Shell(base); w.contentView = s; w.delegate = self; windows.append(w); base.add(s); s.glass(); return s
  }
  /// Only where a screen is.
  static func seat(_ w: NSWindow, _ f: [Double]?) { guard let f, f.count == 4 else { return }; let r = NSRect(x: f[0], y: f[1], width: f[2], height: f[3]); if NSScreen.screens.contains(where: { $0.visibleFrame.intersection(r).width > 200 && $0.visibleFrame.intersection(r).height > 100 }) { w.setFrame(r, display: false) } }
  private func shell(_ n: Notification) -> Shell? { (n.object as? NSWindow)?.contentView as? Shell }
  @objc func newWindow(_ s: Any?) { if base.quick.front { base.quick.hide() }; let n = make(nil); n.boot(nil); base.show(n); if Self.driven == nil { NSApp.activate() } }
  @objc func showWindow(_ s: NSMenuItem) { if let o = s.representedObject as? Shell { base.show(o); if Self.driven == nil { NSApp.activate() } } }
  /// macOS lists the open windows itself. Here are a new one, and those you closed that still run.
  func applicationDockMenu(_ a: NSApplication) -> NSMenu? {
    let m = NSMenu(), n = NSMenuItem(title: "New Window", action: #selector(newWindow(_:)), keyEquivalent: ""); n.target = self; m.addItem(n); let l = base?.shells.filter(\.closed) ?? []; if !l.isEmpty { m.addItem(.separator()) }
    for s in l { let i = NSMenuItem(title: "Reopen " + (s.deck.rooms.isEmpty ? "Irbis" : ListFormatter.localizedString(byJoining: s.deck.rooms.prefix(3).map(Shell.called))), action: #selector(showWindow(_:)), keyEquivalent: ""); i.target = self; i.representedObject = s; m.addItem(i) }; return m
  }
  /// A click on the icon in the Dock.
  func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { guard let base, base.shells.allSatisfy(\.closed) else { return true }; base.reopen(); return false }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
  /// When the Mac restarts or you log out, macOS asks Irbis to quit. That is not you who quit, so the next start brings everything back.
  func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
    if let base, base.ending == .quit, let why = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) { if Self.leaves(why.typeCodeValue) || Self.leaves(why.enumCodeValue) { base.ending = .restart } }
    // From the Dock, or from another app: the same question as with the shortcut.
    if let base, base.ending == .quit, base.stay == nil, !base.going.isEmpty { quit(nil); return .terminateCancel }; return .terminateNow
  }
  static func leaves(_ c: OSType) -> Bool { [kAELogOut, kAEReallyLogOut, kAEShutDown, kAERestart, kAEShowRestartDialog, kAEShowShutdownDialog].contains { OSType($0) == c } }
  func windowWillClose(_ n: Notification) { if let s = shell(n) { base.closed(s) } }

  /// A folder dropped on the icon, or `irbis folder` in a terminal. Before the window exists it waits.
  private var asked: String?
  func application(_ a: NSApplication, open urls: [URL]) {
    guard let u = urls.last(where: \.isFileURL) else { return }; var d: ObjCBool = false; guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d) else { return }; let p = d.boolValue ? u.path : u.deletingLastPathComponent().path
    guard let shell else { asked = p; return }; shell.closePoint(); if shell.here?.path != realpath(p, nil).map({ r in defer { free(r) }; return String(cString: r) }) { shell.open(p) }; base.show(shell)
  }
  /// The data folder had the earlier name Nokto.
  private func rename(_ old: String, _ new: String) {
    while true { do { try Move.rename(old, new); return } catch { if Self.driven != nil { return }; let a = NSAlert(); a.messageText = "Your data could not be moved"; a.informativeText = "\(error)\nIt is still where it was."; a.addButton(withTitle: "Try Again"); a.addButton(withTitle: "Quit"); if a.runModal() == .alertSecondButtonReturn { exit(0) } } }
  }
  /// Before that the app was called Cue. Its data must not move while it still runs.
  private func bring(_ old: String, _ new: String) {
    func ask(_ t: String, _ m: String) { let a = NSAlert(); a.messageText = t; a.informativeText = m; a.addButton(withTitle: "Try Again"); a.addButton(withTitle: "Quit"); if a.runModal() == .alertSecondButtonReturn { exit(0) } }
    while Self.driven == nil, Move.needed(old, new), !NSRunningApplication.runningApplications(withBundleIdentifier: Move.oldApp).isEmpty { ask("Quit Cue first", "Cue is now Irbis. Your settings and agents move over once Cue is closed.") }
    while true { do { try Move.run(old, new); return } catch { if Self.driven != nil { return }; ask("Your Cue data could not be moved", "\(error)") } }
  }
  /// macOS refuses to quit while a question is open, so an open question is answered with Cancel first.
  @objc func quit(_ s: Any?) { base?.quick.answer(); for w in windows { if let q = w.attachedSheet { w.endSheet(q, returnCode: .cancel) } }; DispatchQueue.main.async { [self] in if let base { base.leaving { NSApp.terminate(nil) } } else { NSApp.terminate(nil) } } }
  /// With every window closed, these bring them back first.
  private func up() { if base.quick.front { base.quick.hide(); if Self.driven == nil { NSApp.activate() }; if let s = shell, !s.closed { base.show(s) } }; if shell?.closed == true { base.reopen() } }
  /// The terminal that drops down has the keyboard, so tabs, splits and search are its own.
  private var quick: Deck? { base?.quick.front == true ? base.quick.deck : nil }
  @objc func quickTerminal(_ s: Any?) { let q = base.quick; q.toggle(); if q.shown, base.store.settings.quick.isEmpty { q.deck?.toast("Settings, Shortcuts: choose a key that opens this from any app", false) } }
  @objc func update(_ s: Any?) { up(); base.updates?.check() }
  @objc func talks(_ s: Any?) { up(); shell.toggleTalks() }; @objc func commit(_ s: Any?) { up(); shell.ship() }; @objc func branches(_ s: Any?) { up(); shell.branches() }; @objc func pull(_ s: Any?) { up(); shell.pull() }; @objc func conflicts(_ s: Any?) { up(); shell.conflicts() }; @objc func connect(_ s: Any?) { up(); shell.servers() }; @objc func report(_ s: Any?) { up(); shell.report() }; @objc func tour(_ s: Any?) { up(); shell.showTour() }
  @objc func point(_ s: Any?) { shell.togglePoint() }; @objc func settings(_ s: Any?) { up(); shell.settings() }; @objc func home(_ s: Any?) { if shell.home { shell.leaveHome() } else { shell.goHome() } }; @objc func openProject(_ s: Any?) { up(); shell.openPanel() }; @objc func side(_ s: Any?) { shell.toggleSide() }; @objc func agents(_ s: Any?) { shell.toList() }; @objc func details(_ s: Any?) { shell.toggleDetails() }; @objc func jump(_ s: NSMenuItem) { shell.jump(s.tag) }
  @objc func nextProject(_ s: Any?) { shell.turn(1) }; @objc func previousProject(_ s: Any?) { shell.turn(-1) }; @objc func closeProject(_ s: Any?) { shell.closePoint(); shell.shut() }
  @objc func browser(_ s: Any?) { shell.openBrowser() }; @objc func reloadPage(_ s: Any?) { shell.browser?.reload() }
  @objc func issue(_ s: Any?) { up(); shell.startFromIssue() }
  @objc func usage(_ s: Any?) { shell.usage() }; @objc func palette(_ s: Any?) { shell.togglePalette() }; @objc func shortcuts(_ s: Any?) { up(); shell.settings(.keys) }
  @objc func larger(_ s: Any?) { shell.zoom(1) }; @objc func smaller(_ s: Any?) { shell.zoom(-1) }; @objc func normal(_ s: Any?) { shell.zoom(0) }
  @objc func close(_ s: Any?) { if quick != nil { base.quick.close() } else if shell.asking != nil { shell.closeKnock() } else if shell.ship != nil { shell.closeShip() } else if shell.clash != nil { shell.closeClash() } else if shell.talks != nil { shell.closeTalks() } else if shell.palette != nil { shell.closePalette() } else if shell.panel != nil { shell.usage() } else if shell.point != nil { shell.closePoint() } else if shell.sheet != nil { shell.settings() } else if let b = shell.browser, (window.firstResponder as? NSView)?.isDescendant(of: b) == true { shell.closeBrowser() } else if shell.details.what != nil, !(window.firstResponder is TermView) { shell.details.leave() } else if !shell.home { shell.deck.closeByHand() } else { window.performClose(nil) } }
  @objc func newTab(_ s: Any?) { if let q = quick { return q.newTab() }; if shell.home { return shell.terminal() }; deck { $0.newTab() } }; @objc func reopenTab(_ s: Any?) { if quick != nil { base.quick.reopen() } else { shell.reopenTab() } }; @objc func renameTab(_ s: Any?) { deck { $0.rename() } }; @objc func splitRight(_ s: Any?) { deck { $0.split(row: true) } }; @objc func splitDown(_ s: Any?) { deck { $0.split(row: false) } }; @objc func nextPane(_ s: Any?) { deck { $0.nextPane() } }; @objc func nextTab(_ s: Any?) { deck { $0.step(1) } }; @objc func previousTab(_ s: Any?) { deck { $0.step(-1) } }; @objc func search(_ s: Any?) { deck { $0.openFind() } }
  private func deck(_ f: (Deck) -> Void) { if let q = quick { return f(q) }; shell.closePoint(); shell.focusTerm(); f(shell.deck) }
  func windowDidEndLiveResize(_ n: Notification) { keepFrame(n) }; func windowDidMove(_ n: Notification) { keepFrame(n) }
  private func keepFrame(_ n: Notification) { guard Self.driven == nil, let w = n.object as? NSWindow, w === window, w.isVisible, !w.styleMask.contains(.fullScreen) else { return }; let f = w.frame, v = [f.minX, f.minY, f.width, f.height].map(Double.init); if base.store.settings.frame != v { base.store.settings.frame = v; base.save() } }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    if let q = quick, let a = i.action { return a == #selector(reopenTab(_:)) ? q.lastGone != nil : [#selector(newTab(_:)), #selector(renameTab(_:)), #selector(splitRight(_:)), #selector(splitDown(_:)), #selector(nextPane(_:)), #selector(nextTab(_:)), #selector(previousTab(_:)), #selector(search(_:)), #selector(close(_:)), #selector(quickTerminal(_:)), #selector(larger(_:)), #selector(smaller(_:)), #selector(normal(_:)), #selector(newWindow(_:)), #selector(openProject(_:)), #selector(settings(_:)), #selector(shortcuts(_:)), #selector(talks(_:)), #selector(quit(_:)), #selector(update(_:))].contains(a) }
    if shell?.closed != false, let a = i.action, ![#selector(newWindow(_:)), #selector(showWindow(_:)), #selector(openProject(_:)), #selector(settings(_:)), #selector(quit(_:)), #selector(update(_:)), #selector(quickTerminal(_:)), #selector(talks(_:))].contains(a) { return false }
    switch i.action { case #selector(update): return base?.updates != nil; case #selector(reloadPage): return shell?.browser != nil; case #selector(nextProject), #selector(previousProject): return (shell?.deck.rooms.count ?? 0) > 1; case #selector(closeProject): return shell?.deck.rooms.isEmpty == false; case #selector(usage(_:)): return shell?.home == false; case #selector(commit(_:)), #selector(branches(_:)), #selector(pull(_:)), #selector(conflicts(_:)), #selector(issue(_:)): return shell?.here?.git != nil; case #selector(point), #selector(browser(_:)): return shell?.here != nil; case #selector(side), #selector(agents): return shell?.here != nil || shell?.away != nil; case #selector(reopenTab): return shell?.deck.lastGone != nil; case #selector(splitRight), #selector(renameTab), #selector(splitDown), #selector(nextPane), #selector(nextTab), #selector(previousTab), #selector(search): return shell?.home == false; case #selector(jump): return shell.map { !$0.home && $0.agents.listed.count >= i.tag } ?? false; case #selector(details): return shell.map { !$0.home && (!$0.agents.cards.isEmpty || $0.details.what != nil) } ?? false; default: return true } }
  func windowDidBecomeKey(_ n: Notification) { guard let s = shell(n) else { return }; base.came(s); base.following.wake(); s.clash?.again(); s.lights(); if let v = s.term, s.window?.firstResponder === v { v.focus(true) } }
  func windowDidResignKey(_ n: Notification) { if Self.driven == nil { shell(n)?.term?.focus(false) } }
  func windowDidChangeOcclusionState(_ n: Notification) { shell(n)?.deck.visible.forEach { $0.visibilityChanged() } }
  func windowDidEnterFullScreen(_ n: Notification) { shell(n)?.bar.inset(true) }; func windowDidExitFullScreen(_ n: Notification) { shell(n)?.bar.inset(false); shell(n)?.lights() }
  func applicationWillTerminate(_ n: Notification) { base?.quit() }
  func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
}
@MainActor func menu() -> NSMenu {
  func item(_ t: String, _ a: Selector?, _ k: String, tag: Int = 0, also: NSEvent.ModifierFlags = []) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.tag = tag; i.identifier = .init(Shortcuts.mark + t.replacingOccurrences(of: "…", with: "")); i.keyEquivalentModifierMask.formUnion(also); return i }
  let bar = NSMenu(); for (t, items) in [
    ("Irbis", [item("About Irbis", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), item("Check for Updates…", #selector(App.update(_:)), ""), item("Settings…", #selector(App.settings(_:)), ","), item("Hide Irbis", #selector(NSApplication.hide(_:)), "h"), item("Quit Irbis", #selector(App.quit(_:)), "q")]),
    ("File", [item("New Window", #selector(App.newWindow(_:)), "n"), item("Open a Project…", #selector(App.openProject(_:)), "o"), item("Connect to a Server…", #selector(App.connect(_:)), "O"), item("Next Project", #selector(App.nextProject(_:)), "]", also: .control), item("Previous Project", #selector(App.previousProject(_:)), "[", also: .control), item("Commit…", #selector(App.commit(_:)), "c", also: .option), item("Branches…", #selector(App.branches(_:)), "b", also: .option), item("Pull", #selector(App.pull(_:)), "l", also: .option), item("Solve Conflicts…", #selector(App.conflicts(_:)), ""), item("Start from an Issue…", #selector(App.issue(_:)), ""), item("Close Project", #selector(App.closeProject(_:)), "W"), item("Close", #selector(App.close(_:)), "w")]),
    ("Edit", [item("Copy", #selector(TermView.copy(_:)), "c"), item("Paste", #selector(TermView.paste(_:)), "v"), item("Select All", #selector(NSResponder.selectAll(_:)), "a")]),
    ("Agents", [item("Point", #selector(App.point(_:)), "k"), item("Search Conversations…", #selector(App.talks(_:)), "f", also: .option)] + (1...9).map { item("Jump to Agent \($0)", #selector(App.jump(_:)), "\($0)", tag: $0) }),
    ("Terminal", [item("New Tab", #selector(App.newTab(_:)), "t"), item("Reopen Closed Tab", #selector(App.reopenTab(_:)), "T"), item("Rename Tab…", #selector(App.renameTab(_:)), "R"), item("Split Right", #selector(App.splitRight(_:)), "d"), item("Split Down", #selector(App.splitDown(_:)), "D"), item("Next Pane", #selector(App.nextPane(_:)), "]"), item("Next Tab", #selector(App.nextTab(_:)), "}"), item("Previous Tab", #selector(App.previousTab(_:)), "{"), item("Search…", #selector(App.search(_:)), "f"), item("Quick Terminal", #selector(App.quickTerminal(_:)), "")]),
    ("View", [item("Home", #selector(App.home(_:)), "H"), item("Agents and Files", #selector(App.side(_:)), "b"), item("Go to the List", #selector(App.agents(_:)), "j"), item("Agent Details", #selector(App.details(_:)), "i"), item("Browser", #selector(App.browser(_:)), "l"), item("Reload Page", #selector(App.reloadPage(_:)), "r"), item("Usage", #selector(App.usage(_:)), "u"), item("Command Palette", #selector(App.palette(_:)), "p"), item("Shortcuts", #selector(App.shortcuts(_:)), "/"), item("Larger Text", #selector(App.larger(_:)), "+"), item("Smaller Text", #selector(App.smaller(_:)), "-"), item("Normal Text Size", #selector(App.normal(_:)), "0")]),
    ("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "F")]),
    ("Help", [item("Show the Tour", #selector(App.tour(_:)), ""), item("Report a Problem…", #selector(App.report(_:)), "")])] { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
  // Command and = is the same key as Command and + without Shift.
  let same = item("Larger Text", #selector(App.larger(_:)), "="); same.identifier = Shortcuts.same; same.isHidden = true; same.allowsKeyEquivalentWhenHidden = true; bar.items.first { $0.submenu?.title == "View" }?.submenu?.addItem(same)
  return bar
}
// Chrome starts this for the Irbis extension, and names the extension that asks.
if CommandLine.arguments.count > 1, CommandLine.arguments[1].hasPrefix("chrome-extension://") {
  let e = ProcessInfo.processInfo.environment; guard CommandLine.arguments[1] == Link.origin else { exit(1) }
  exit(Link.host(home: e["IRBIS_DATA"] ?? Move.data((e["HOME"] ?? NSHomeDirectory()) + "/Library/Application Support"), app: App.driven == nil ? Bundle.main.bundlePath : nil))
}
// `irbis browser …` from an agent. It never gets as far as a window.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "browser" { exit(Hub.client(Array(CommandLine.arguments.dropFirst(2)))) }
// `irbis tab …` and the like, from an agent in a terminal.
if CommandLine.arguments.count > 1, Order.verbs.contains(CommandLine.arguments[1]), App.driven == nil || ProcessInfo.processInfo.environment["IRBIS_TERMINAL"] != nil { exit(Hub.client(Array(CommandLine.arguments.dropFirst()), terminal: true)) }
// After a crash macOS would otherwise stop the launch to ask about reopening windows.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
signal(SIGTERM, SIG_IGN); let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term.setEventHandler { MainActor.assumeIsolated { if let b = delegate.base { b.stay = b.stay ?? (b.store.settings.quits != "Stop" && !b.going.isEmpty) }; delegate.quit(nil) } }; term.resume()
let app = NSApplication.shared, delegate = MainActor.assumeIsolated { App() }; app.setActivationPolicy(MainActor.assumeIsolated { App.driven } == nil ? .regular : .accessory); app.mainMenu = MainActor.assumeIsolated { menu() }; app.windowsMenu = app.mainMenu?.items.first { $0.submenu?.title == "Window" }?.submenu; app.helpMenu = app.mainMenu?.items.last?.submenu; app.delegate = delegate; app.run()
