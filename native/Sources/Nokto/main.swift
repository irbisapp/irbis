import AppKit
import NoktoCore

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  var window: NSWindow!, shell: Shell!; var view: TermView! { shell.term }
  #if NOKTO_DRIVER
  private var script: Script?; static let driven = ProcessInfo.processInfo.environment["NOKTO_SCRIPT"]
  #else
  static let driven: String? = nil
  #endif
  func applicationDidFinishLaunching(_ n: Notification) {
    Glyphs.register(); let env = ProcessInfo.processInfo.environment, file = Self.driven, home = env["HOME"] ?? NSHomeDirectory()
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 868), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    window.title = "Nokto"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.titlebarSeparatorStyle = .none; window.isRestorable = false; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 900, height: 560); window.tabbingMode = .disallowed; window.delegate = self; window.center()
    let data = home + "/Library/Application Support/dev.rithik.nokto.native"; if env["NOKTO_DATA"] == nil { bring(home + "/Library/Application Support/" + Move.oldApp, data) }
    // Scripted runs use their own clipboard, so yours is never touched.
    let store = Store(env["NOKTO_DATA"] ?? data); Shell.wear(store.settings.light); shell = Shell(store, clip: file == nil ? .general : NSPasteboard(name: .init("nokto-script-\(getpid())")), always: file != nil); window.contentView = shell; T.logos = shell.store.home + "/logos"; if let f = shell.store.settings.frame, f.count == 4 { let r = NSRect(x: f[0], y: f[1], width: f[2], height: f[3]); if NSScreen.screens.contains(where: { $0.visibleFrame.intersection(r).width > 200 && $0.visibleFrame.intersection(r).height > 100 }) { window.setFrame(r, display: false) } }; shell.glass(); shell.boot(env["NOKTO_PROJECT"].flatMap { $0.isEmpty ? nil : $0 } ?? asked)
    if file != nil { window.orderFrontRegardless() } else { window.makeKeyAndOrderFront(nil); NSApp.activate() }; shell.glass(); shell.lights(); shell.focusTerm(); shell.term?.redraw()
    #if NOKTO_DRIVER
    if let f = env["NOKTO_FEED"] { shell.startUpdates(Updater(feed: f)) }
    #else
    if env["NOKTO_DATA"] == nil { shell.startUpdates(Updater()) }
    #endif
    #if NOKTO_DRIVER
    if let file { script = Script(file, self); script!.next() }
    #endif
  }
  /// A folder dropped on the icon, or `nokto folder` in a terminal. Before the window exists it waits.
  private var asked: String?
  func application(_ a: NSApplication, open urls: [URL]) {
    guard let u = urls.last(where: \.isFileURL) else { return }; var d: ObjCBool = false; guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d) else { return }; let p = d.boolValue ? u.path : u.deletingLastPathComponent().path
    guard let shell else { asked = p; return }; shell.closePoint(); if shell.here?.path != realpath(p, nil).map({ r in defer { free(r) }; return String(cString: r) }) { shell.open(p) }; window.makeKeyAndOrderFront(nil)
  }
  /// The app's earlier name was Cue. Its data must not move while it still runs.
  private func bring(_ old: String, _ new: String) {
    func ask(_ t: String, _ m: String) { let a = NSAlert(); a.messageText = t; a.informativeText = m; a.addButton(withTitle: "Try Again"); a.addButton(withTitle: "Quit"); if a.runModal() == .alertSecondButtonReturn { exit(0) } }
    while Self.driven == nil, Move.needed(old, new), !NSRunningApplication.runningApplications(withBundleIdentifier: Move.oldApp).isEmpty { ask("Quit Cue first", "Cue is now Nokto. Your settings and agents move over once Cue is closed.") }
    while true { do { try Move.run(old, new); return } catch { if Self.driven != nil { return }; ask("Your Cue data could not be moved", "\(error)") } }
  }
  /// macOS refuses to quit while a question is open, so an open question is answered with Cancel first.
  @objc func quit(_ s: Any?) { if let q = window?.attachedSheet { window.endSheet(q, returnCode: .cancel) }; DispatchQueue.main.async { NSApp.terminate(nil) } }
  @objc func update(_ s: Any?) { shell.updates?.check() }
  @objc func point(_ s: Any?) { shell.togglePoint() }; @objc func settings(_ s: Any?) { shell.settings() }; @objc func home(_ s: Any?) { if shell.home { shell.leaveHome() } else { shell.goHome() } }; @objc func openProject(_ s: Any?) { shell.openPanel() }; @objc func side(_ s: Any?) { shell.toggleSide() }; @objc func agents(_ s: Any?) { shell.toList() }; @objc func details(_ s: Any?) { shell.toggleDetails() }; @objc func jump(_ s: NSMenuItem) { shell.jump(s.tag) }
  @objc func nextProject(_ s: Any?) { shell.turn(1) }; @objc func previousProject(_ s: Any?) { shell.turn(-1) }; @objc func closeProject(_ s: Any?) { shell.closePoint(); shell.shut() }
  @objc func browser(_ s: Any?) { shell.openBrowser() }; @objc func reloadPage(_ s: Any?) { shell.browser?.reload() }
  @objc func usage(_ s: Any?) { shell.usage() }; @objc func palette(_ s: Any?) { shell.togglePalette() }; @objc func shortcuts(_ s: Any?) { shell.settings(.keys) }
  @objc func larger(_ s: Any?) { shell.zoom(1) }; @objc func smaller(_ s: Any?) { shell.zoom(-1) }; @objc func normal(_ s: Any?) { shell.zoom(0) }
  @objc func close(_ s: Any?) { if shell.asking != nil { shell.closeKnock() } else if shell.palette != nil { shell.closePalette() } else if shell.panel != nil { shell.usage() } else if shell.point != nil { shell.closePoint() } else if shell.sheet != nil { shell.settings() } else if let b = shell.browser, (window.firstResponder as? NSView)?.isDescendant(of: b) == true { shell.closeBrowser() } else if shell.details.what != nil, !(window.firstResponder is TermView) { shell.details.leave() } else if !shell.home { shell.deck.closeByHand() } else { window.performClose(nil) } }
  @objc func newTab(_ s: Any?) { if shell.home { return shell.terminal() }; deck { $0.newTab() } }; @objc func splitRight(_ s: Any?) { deck { $0.split(row: true) } }; @objc func splitDown(_ s: Any?) { deck { $0.split(row: false) } }; @objc func nextPane(_ s: Any?) { deck { $0.nextPane() } }; @objc func nextTab(_ s: Any?) { deck { $0.step(1) } }; @objc func previousTab(_ s: Any?) { deck { $0.step(-1) } }; @objc func search(_ s: Any?) { deck { $0.openFind() } }
  private func deck(_ f: (Deck) -> Void) { shell.closePoint(); shell.focusTerm(); f(shell.deck) }
  func windowDidEndLiveResize(_ n: Notification) { keepFrame() }; func windowDidMove(_ n: Notification) { keepFrame() }
  private func keepFrame() { guard Self.driven == nil, let w = window, w.isVisible, !w.styleMask.contains(.fullScreen) else { return }; let f = w.frame, v = [f.minX, f.minY, f.width, f.height].map(Double.init); if shell.store.settings.frame != v { shell.store.settings.frame = v } }
  func validateMenuItem(_ i: NSMenuItem) -> Bool { switch i.action { case #selector(update): return shell?.updates != nil; case #selector(reloadPage): return shell?.browser != nil; case #selector(nextProject), #selector(previousProject): return (shell?.deck.rooms.count ?? 0) > 1; case #selector(closeProject): return shell?.deck.rooms.isEmpty == false; case #selector(point), #selector(browser(_:)), #selector(usage), #selector(side), #selector(agents): return shell?.here != nil; case #selector(splitRight), #selector(splitDown), #selector(nextPane), #selector(nextTab), #selector(previousTab), #selector(search): return shell?.home == false; case #selector(jump): return shell.map { !$0.home && $0.agents.listed.count >= i.tag } ?? false; case #selector(details): return shell.map { !$0.home && (!$0.agents.cards.isEmpty || $0.details.what != nil) } ?? false; default: return true } }
  func windowDidBecomeKey(_ n: Notification) { shell?.lights(); if let v = view, window.firstResponder === v { v.focus(true) } }
  func windowDidResignKey(_ n: Notification) { if Self.driven == nil { view?.focus(false) } }
  func windowDidChangeOcclusionState(_ n: Notification) { shell?.deck.visible.forEach { $0.visibilityChanged() } }
  func windowDidEnterFullScreen(_ n: Notification) { shell.bar.inset(true) }; func windowDidExitFullScreen(_ n: Notification) { shell.bar.inset(false); shell.lights() }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ n: Notification) { shell?.browser?.stop(); shell?.link.stop(); shell?.phone.quit(); shell?.desk.stop(); shell?.deck.quit(); shell?.manager.shutdown() }
  func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
}
@MainActor func menu() -> NSMenu {
  func item(_ t: String, _ a: Selector?, _ k: String, tag: Int = 0, also: NSEvent.ModifierFlags = []) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.tag = tag; i.keyEquivalentModifierMask.formUnion(also); return i }
  let bar = NSMenu(); for (t, items) in [
    ("Nokto", [item("About Nokto", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), item("Check for Updates…", #selector(App.update(_:)), ""), item("Settings…", #selector(App.settings(_:)), ","), item("Hide Nokto", #selector(NSApplication.hide(_:)), "h"), item("Quit Nokto", #selector(App.quit(_:)), "q")]),
    ("File", [item("Open a Project…", #selector(App.openProject(_:)), "o"), item("Next Project", #selector(App.nextProject(_:)), "]", also: .control), item("Previous Project", #selector(App.previousProject(_:)), "[", also: .control), item("Close Project", #selector(App.closeProject(_:)), "W"), item("Close", #selector(App.close(_:)), "w")]),
    ("Edit", [item("Copy", #selector(TermView.copy(_:)), "c"), item("Paste", #selector(TermView.paste(_:)), "v"), item("Select All", #selector(NSResponder.selectAll(_:)), "a")]),
    ("Agents", [item("Point", #selector(App.point(_:)), "k")] + (1...9).map { item("Jump to Agent \($0)", #selector(App.jump(_:)), "\($0)", tag: $0) }),
    ("Terminal", [item("New Tab", #selector(App.newTab(_:)), "t"), item("Split Right", #selector(App.splitRight(_:)), "d"), item("Split Down", #selector(App.splitDown(_:)), "D"), item("Next Pane", #selector(App.nextPane(_:)), "]"), item("Next Tab", #selector(App.nextTab(_:)), "}"), item("Previous Tab", #selector(App.previousTab(_:)), "{"), item("Search…", #selector(App.search(_:)), "f")]),
    ("View", [item("Home", #selector(App.home(_:)), "H"), item("Agents and Files", #selector(App.side(_:)), "b"), item("Go to the List", #selector(App.agents(_:)), "j"), item("Agent Details", #selector(App.details(_:)), "i"), item("Browser", #selector(App.browser(_:)), "l"), item("Reload Page", #selector(App.reloadPage(_:)), "r"), item("Usage", #selector(App.usage(_:)), "u"), item("Command Palette", #selector(App.palette(_:)), "p"), item("Shortcuts", #selector(App.shortcuts(_:)), "/"), item("Larger Text", #selector(App.larger(_:)), "+"), item("Smaller Text", #selector(App.smaller(_:)), "-"), item("Normal Text Size", #selector(App.normal(_:)), "0")]),
    ("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "F")])] { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
  // Command and = is the same key as Command and + without Shift.
  let same = item("Larger Text", #selector(App.larger(_:)), "="); same.isHidden = true; same.allowsKeyEquivalentWhenHidden = true; bar.items.first { $0.submenu?.title == "View" }?.submenu?.addItem(same)
  return bar
}
// Chrome starts this for the Nokto extension, and names the extension that asks.
if CommandLine.arguments.count > 1, CommandLine.arguments[1].hasPrefix("chrome-extension://") {
  let e = ProcessInfo.processInfo.environment; guard CommandLine.arguments[1] == Link.origin else { exit(1) }
  exit(Link.host(home: e["NOKTO_DATA"] ?? (e["HOME"] ?? NSHomeDirectory()) + "/Library/Application Support/dev.rithik.nokto.native", app: App.driven == nil ? Bundle.main.bundlePath : nil))
}
// `nokto browser …` from an agent. It never gets as far as a window.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "browser" { exit(Hub.client(Array(CommandLine.arguments.dropFirst(2)))) }
// `nokto tab …` and the like, from an agent in a terminal.
if CommandLine.arguments.count > 1, Order.verbs.contains(CommandLine.arguments[1]), App.driven == nil || ProcessInfo.processInfo.environment["NOKTO_TERMINAL"] != nil { exit(Hub.client(Array(CommandLine.arguments.dropFirst()), terminal: true)) }
// After a crash macOS would otherwise stop the launch to ask about reopening windows.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
signal(SIGTERM, SIG_IGN); let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term.setEventHandler { MainActor.assumeIsolated { delegate.quit(nil) } }; term.resume()
let app = NSApplication.shared, delegate = MainActor.assumeIsolated { App() }; app.setActivationPolicy(MainActor.assumeIsolated { App.driven } == nil ? .regular : .accessory); app.mainMenu = MainActor.assumeIsolated { menu() }; app.delegate = delegate; app.run()
