import AppKit
import CueCore

/// A proof of concept: one window with one shell.
final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var window: NSWindow!, view: TermView!, script: Script?
  func applicationDidFinishLaunching(_ n: Notification) {
    Glyphs.register(); let env = ProcessInfo.processInfo.environment, scale = NSScreen.main?.backingScaleFactor ?? 2
    guard let r = Renderer(scale: scale, size: 13) else { fatalError("Metal is not available") }
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 868), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
    window.title = "Cue"; window.titlebarAppearsTransparent = true; window.backgroundColor = .black; window.appearance = NSAppearance(named: .darkAqua); window.isRestorable = false; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 320, height: 200); window.tabbingMode = .disallowed; window.delegate = self; window.center()
    let s = Session(cols: 80, rows: 24), file = env["CUE_SCRIPT"]
    // Scripted runs use their own clipboard, so yours is never touched.
    view = TermView(session: s, renderer: r, board: file == nil ? .general : NSPasteboard(name: .init("cue-script-\(getpid())")), frame: window.contentLayoutRect); view.autoresizingMask = [.width, .height]; window.contentView = view
    s.titleChanged = { [weak self] in self?.window.title = $0.isEmpty ? "Cue" : $0 }; s.ended = { _ in delegate.quit(nil) }
    view.fit(); if file != nil { window.orderFrontRegardless() } else { window.makeKeyAndOrderFront(nil); NSApp.activate() }; window.makeFirstResponder(view); view.redraw()
    NotificationCenter.default.addObserver(view!, selector: #selector(TermView.visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
    let home = env["CUE_CWD"] ?? env["HOME"] ?? NSHomeDirectory()
    do { try s.start(shell: env["SHELL"] ?? "/bin/zsh", cwd: home, env: ShellEnv.make(env)) } catch { s.feed("Cue could not start your shell: \(error)\r\n") }
    if let file { script = Script(file, self); script!.next() }
  }
  /// macOS refuses to quit while a question is open, so an open question is answered with Cancel first.
  @objc func quit(_ s: Any?) { if let q = window?.attachedSheet { window.endSheet(q, returnCode: .cancel) }; DispatchQueue.main.async { NSApp.terminate(nil) } }
  func windowDidBecomeKey(_ n: Notification) { view?.focus(true) }
  func windowDidResignKey(_ n: Notification) { if script == nil { view?.focus(false) } }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ n: Notification) { view?.session.hangUp() }
  func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
}
func menu() -> NSMenu {
  func item(_ t: String, _ a: Selector?, _ k: String) -> NSMenuItem { NSMenuItem(title: t, action: a, keyEquivalent: k) }
  let bar = NSMenu(); for (t, items) in [("Cue", [item("Hide Cue", #selector(NSApplication.hide(_:)), "h"), item("Quit Cue", #selector(App.quit(_:)), "q")]), ("Edit", [item("Copy", #selector(TermView.copy(_:)), "c"), item("Paste", #selector(TermView.paste(_:)), "v"), item("Select All", #selector(NSResponder.selectAll(_:)), "a")]), ("Window", [item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "F")])] { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
  return bar
}
// After a crash macOS would otherwise stop the launch to ask about reopening windows.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
signal(SIGTERM, SIG_IGN); let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term.setEventHandler { delegate.quit(nil) }; term.resume()
let app = NSApplication.shared, delegate = App(); app.setActivationPolicy(ProcessInfo.processInfo.environment["CUE_SCRIPT"] == nil ? .regular : .accessory); app.mainMenu = menu(); app.delegate = delegate; app.run()
