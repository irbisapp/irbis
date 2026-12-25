import AppKit
import CueCore

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  var window: NSWindow!, shell: Shell!, script: Script?; var view: TermView! { shell.term }
  func applicationDidFinishLaunching(_ n: Notification) {
    Glyphs.register(); let env = ProcessInfo.processInfo.environment, file = env["CUE_SCRIPT"], home = env["HOME"] ?? NSHomeDirectory()
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 868), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    window.title = "Cue"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.titlebarSeparatorStyle = .none; window.appearance = NSAppearance(named: .darkAqua); window.isRestorable = false; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 900, height: 560); window.tabbingMode = .disallowed; window.delegate = self; window.center()
    // Scripted runs use their own clipboard, so yours is never touched.
    shell = Shell(Store(env["CUE_DATA"] ?? home + "/Library/Application Support/dev.rithik.cue.native"), clip: file == nil ? .general : NSPasteboard(name: .init("cue-script-\(getpid())")), always: file != nil); window.contentView = shell; shell.glass(); shell.boot(env["CUE_PROJECT"])
    if file != nil { window.orderFrontRegardless() } else { window.makeKeyAndOrderFront(nil); NSApp.activate() }; shell.lights(); shell.focusTerm(); shell.term?.redraw()
    if let file { script = Script(file, self); script!.next() }
  }
  /// macOS refuses to quit while a question is open, so an open question is answered with Cancel first.
  @objc func quit(_ s: Any?) { if let q = window?.attachedSheet { window.endSheet(q, returnCode: .cancel) }; DispatchQueue.main.async { NSApp.terminate(nil) } }
  @objc func point(_ s: Any?) { shell.togglePoint() }; @objc func settings(_ s: Any?) { shell.settings() }; @objc func openProject(_ s: Any?) { shell.openPanel() }; @objc func side(_ s: Any?) { shell.toggleSide() }; @objc func cards(_ s: Any?) { shell.toggleCards() }; @objc func jump(_ s: NSMenuItem) { shell.jump(s.tag) }
  @objc func close(_ s: Any?) { if shell.point != nil { shell.closePoint() } else if !shell.viewer.isHidden { shell.closeViewer() } else { window.performClose(nil) } }
  func validateMenuItem(_ i: NSMenuItem) -> Bool { switch i.action { case #selector(point), #selector(side), #selector(cards): return shell?.project != nil; case #selector(jump): return shell.map { $0.cards.order.count >= i.tag } ?? false; default: return true } }
  func windowDidBecomeKey(_ n: Notification) { shell?.lights(); if let v = view, window.firstResponder === v { v.focus(true) } }
  func windowDidResignKey(_ n: Notification) { if script == nil { view?.focus(false) } }
  func windowDidChangeOcclusionState(_ n: Notification) { view?.visibilityChanged() }
  func windowDidEnterFullScreen(_ n: Notification) { shell.bar.inset(true) }; func windowDidExitFullScreen(_ n: Notification) { shell.bar.inset(false); shell.lights() }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ n: Notification) { view?.session.hangUp(); shell?.manager.shutdown() }
  func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
}
@MainActor func menu() -> NSMenu {
  func item(_ t: String, _ a: Selector?, _ k: String, tag: Int = 0) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.tag = tag; return i }
  let bar = NSMenu(); for (t, items) in [
    ("Cue", [item("Settings…", #selector(App.settings(_:)), ","), item("Hide Cue", #selector(NSApplication.hide(_:)), "h"), item("Quit Cue", #selector(App.quit(_:)), "q")]),
    ("File", [item("Open a Project…", #selector(App.openProject(_:)), "o"), item("Close", #selector(App.close(_:)), "w")]),
    ("Edit", [item("Copy", #selector(TermView.copy(_:)), "c"), item("Paste", #selector(TermView.paste(_:)), "v"), item("Select All", #selector(NSResponder.selectAll(_:)), "a")]),
    ("Agents", [item("Point", #selector(App.point(_:)), "k")] + (1...9).map { item("Jump to Card \($0)", #selector(App.jump(_:)), "\($0)", tag: $0) }),
    ("View", [item("Toggle Sidebar", #selector(App.side(_:)), "b"), item("Toggle Cards", #selector(App.cards(_:)), "j")]),
    ("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "F")])] { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
  return bar
}
// After a crash macOS would otherwise stop the launch to ask about reopening windows.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
signal(SIGTERM, SIG_IGN); let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term.setEventHandler { MainActor.assumeIsolated { delegate.quit(nil) } }; term.resume()
let app = NSApplication.shared, delegate = MainActor.assumeIsolated { App() }; app.setActivationPolicy(ProcessInfo.processInfo.environment["CUE_SCRIPT"] == nil ? .regular : .accessory); app.mainMenu = MainActor.assumeIsolated { menu() }; app.delegate = delegate; app.run()
