import AppKit
import Carbon.HIToolbox
import IrbisCore

/// A terminal that drops down from the top of the screen, over whatever app you are in. The same key sends it away, and what runs in it goes on.
@MainActor final class Quick: NSObject, NSWindowDelegate {
  private unowned let base: Base; private var panel: Panel?, room: Room?; private(set) var deck: Deck?
  init(_ b: Base) { base = b }
  /// It never brings Irbis itself to the front, so your app stays where it is, also in full screen.
  private final class Panel: NSPanel { override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { false } }
  private final class Room: Pane {
    let back = NSVisualEffectView(), tint = Pane(), deck: Deck; private var news: Hint?, end: DispatchWorkItem?
    init(_ d: Deck) {
      deck = d; super.init(); back.material = .underWindowBackground; back.blendingMode = .behindWindow; back.state = .active; [back, tint, deck].forEach(addSubview)
      layer?.cornerRadius = 14; layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]; layer?.masksToBounds = true; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Quick terminal")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); back.frame = bounds; tint.frame = bounds; deck.frame = bounds.insetBy(dx: 4, dy: 4); put() }
    private func put() { if let v = news { let s = v.wanted; v.frame = NSRect(x: (bounds.width - s.width) / 2, y: 6, width: s.width, height: s.height) } }
    func say(_ t: String, _ bad: Bool) { end?.cancel(); news?.removeFromSuperview(); let v = Hint(); v.color = bad ? T.red : T.text; v.text = t; addSubview(v); news = v; put(); v.appear(); let i = DispatchWorkItem { [weak self] in self?.news?.removeFromSuperview(); self?.news = nil }; end = i; DispatchQueue.main.asyncAfter(deadline: .now() + (bad ? 7 : 4), execute: i) }
    var words: String { news?.text ?? "" }
  }
  var shown: Bool { panel?.isVisible == true }
  /// It has the keyboard, so the shortcuts are for it. In a scripted run it never takes the real keyboard.
  var front: Bool { shown && (base.always || panel?.isKeyWindow == true || panel?.attachedSheet != nil) }
  var window: NSWindow? { panel }; var said: String { room?.words ?? "" }

  // ---- in and out ----

  func toggle() { if front { hide() } else { show() } }
  func show() {
    let d = deck ?? make(), p = panel!, new = !shown; guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
    if new { p.setFrame(seat(s.visibleFrame), display: false); p.alphaValue = T.still ? 1 : 0 }; if base.always { p.orderFrontRegardless() } else { p.makeKeyAndOrderFront(nil) }; glass(); if d.rooms.isEmpty { d.open(Shell.den) }; d.focus(); d.term?.redraw(); guard new else { return }
    if !T.still { let at = p.frame; p.setFrameOrigin(NSPoint(x: at.minX, y: at.minY + 26)); NSAnimationContext.runAnimationGroup { $0.duration = T.launch; $0.timingFunction = T.ease; p.animator().alphaValue = 1; p.animator().setFrame(at, display: true) } }
    NSAccessibility.post(element: p, notification: .announcementRequested, userInfo: [.announcement: "Quick terminal", .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }
  /// The app you were in has the keyboard again.
  func hide() { guard let p = panel, shown else { return }; p.orderOut(nil); rest() }
  private func rest() { deck?.visible.forEach { $0.visibilityChanged() } }
  /// In the middle under the menu bar. Drag an edge, and it opens that large from then on.
  private func seat(_ r: NSRect) -> NSRect { let k = base.store.settings.quickSize, w = min(r.width, max(480, CGFloat(k?.first ?? 1180))), h = min(r.height, max(160, CGFloat(k?.last ?? Double(r.height * 0.46)))); return NSRect(x: (r.midX - w / 2).rounded(), y: r.maxY - h, width: w.rounded(), height: h.rounded()) }
  private func make() -> Deck {
    let d = Deck(base.store, base.history, clip: base.clip, always: base.always, plain: true), v = Room(d), p = Panel(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 420), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: true)
    base.lend(d); d.toast = { [weak v] in v?.say($0, $1) }; d.homes = { [unowned base] in (base.claudeHome, base.copilotHome) }; d.bringBack = { [weak self] in self?.reopen() }; d.local = { [weak d] in d?.outside($0.absoluteString) }
    p.title = "Quick Terminal"; p.level = .floating; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; p.isReleasedWhenClosed = false; p.isRestorable = false; p.hidesOnDeactivate = false; p.becomesKeyOnlyIfNeeded = false; p.hasShadow = true; p.isMovable = false; p.minSize = NSSize(width: 480, height: 160); p.backgroundColor = .clear; p.isOpaque = false; p.contentView = v; p.delegate = self
    panel = p; room = v; deck = d; return d
  }
  func glass() {
    guard let p = panel, let v = room else { return }; let see = base.store.settings.see, off = T.opaque || see == 0, clear = !off && Blur.set(p, 28); if off { _ = Blur.set(p, 0) }; v.back.isHidden = off || clear; v.tint.fill = Shell.ground(see, off: off, clear: clear); v.fill = T.page
  }
  func restyle() { deck?.restyle(); glass() }
  func reopen() { if deck?.lastGone == nil { room?.say("There is no closed tab to bring back", false) } else { deck?.reopen() } }
  /// The last terminal is not closed but put away.
  func close() { guard let d = deck else { return }; if d.terms.count == 1, d.going.isEmpty { hide() } else { d.closeByHand() } }
  func end(_ k: Keeper? = nil) { panel?.orderOut(nil); if let k { deck?.part(k) } else { deck?.shut() } }
  /// What was in it goes on, out of sight until you call it.
  func bring(_ t: Tabs, _ ids: Set<String>) { let d = deck ?? make(); d.bring([Shell.den], [Shell.den: t], [:]); d.adopt(ids) }
  /// A question in it is answered with Cancel before Irbis quits.
  func answer() { if let p = panel, let q = p.attachedSheet { p.endSheet(q, returnCode: .cancel) } }

  func windowDidBecomeKey(_ n: Notification) { if let v = deck?.term, panel?.firstResponder === v { v.focus(true) } }
  func windowDidResignKey(_ n: Notification) { guard !base.always else { return }; deck?.term?.focus(false); DispatchQueue.main.async { [weak self] in guard let self, let p = panel, shown, !p.isKeyWindow, p.attachedSheet == nil, base.store.settings.quickHides else { return }; hide() } }
  func windowDidChangeOcclusionState(_ n: Notification) { rest() }
  func windowDidEndLiveResize(_ n: Notification) { guard let p = panel else { return }; base.store.settings.quickSize = [Double(p.frame.width), Double(p.frame.height)]; if let s = p.screen { p.setFrame(seat(s.visibleFrame), display: true) } }

  // ---- the key for every app ----

  private var hot: EventHotKeyRef?, ear: EventHandlerRef?
  /// Asks macOS for the key. It needs no permission, and Irbis hears nothing but this one key. False when macOS says no.
  @discardableResult func listen(_ on: Bool = true) -> Bool {
    if let h = hot { UnregisterEventHotKey(h); hot = nil }; let s = base.store.settings; guard on, let c = Combo(s.quick), c.far == nil, let code = s.quickCode else { return s.quick.isEmpty }
    if ear == nil {
      var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, _, me in guard let me else { return noErr }; let q = Unmanaged<Quick>.fromOpaque(me).takeUnretainedValue(); DispatchQueue.main.async { MainActor.assumeIsolated { q.toggle() } }; return noErr }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &ear)
    }
    let m = (c.cmd ? cmdKey : 0) | (c.shift ? shiftKey : 0) | (c.option ? optionKey : 0) | (c.control ? controlKey : 0); return RegisterEventHotKey(UInt32(code), UInt32(m), EventHotKeyID(signature: 0x4E4B_544F, id: 1), GetApplicationEventTarget(), 0, &hot) == noErr
  }
  var listens: Bool { hot != nil }
}
