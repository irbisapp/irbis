import AppKit
import CueCore

/// Everything in the window, and what the shortcuts do.
@MainActor final class Shell: Pane {
  let store: Store, manager: Manager, bar = TopBar(), side = Sidebar(), cards: CardList, viewer: Viewer, back = NSVisualEffectView(), tint = Pane(), ground = Pane(), welcome = Welcome(), clip: NSPasteboard, always: Bool
  let deck: Deck; var term: TermView? { deck.term }
  private(set) var project: Project?, point: Point?, sheet: SettingsSheet?; private var toastView: Hint?, toastEnd: DispatchWorkItem?, finding = false
  init(_ s: Store, clip c: NSPasteboard, always a: Bool) {
    store = s; manager = Manager(s); cards = CardList(manager); viewer = Viewer(s); clip = c; always = a; deck = Deck(s, clip: c, always: a); super.init()
    back.material = .underWindowBackground; back.blendingMode = .behindWindow; back.state = .active; ground.fill = T.page; [back, tint, ground, bar, side, cards, deck, viewer, welcome].forEach(addSubview); viewer.isHidden = true; glass()
    manager.changed = { [unowned self] c in if c.project == project?.path { cards.put(c, arriving: false); if viewer.what?.card == c.id, c.state == .done || c.state == .kept, case .log? = viewer.what {} else if viewer.what?.card == c.id, let w = viewer.what { viewer.show(w, project, c) } }; count() }
    manager.removed = { [unowned self] id in cards.remove(id); if viewer.what?.card == id { closeViewer() }; count() }; manager.filesChanged = { [unowned self] in project?.refresh() }
    let toast = { [unowned self] (t: String, bad: Bool) in say(t, bad: bad) }; cards.toast = toast; side.toast = toast; deck.toast = toast; deck.titled = { [unowned self] t in window?.title = t.isEmpty ? "Cue" : t }; cards.open = { [unowned self] in view($0) }; cards.back = { [unowned self] in focusTerm() }; cards.recheck = { [unowned self] in findTools(force: true) }
    cards.resize = { [unowned self] w, end in width = w; place(); if end { store.settings.cardsWidth = Double(w) } }; width = CGFloat(s.settings.cardsWidth)
    side.tree.show = { [unowned self] in view(.file($0)) }; side.changes.show = { [unowned self] in view(.change($0)) }; viewer.close = { [unowned self] in closeViewer() }; bar.openProject = { [unowned self] in pick() }; welcome.open = { [unowned self] in if let p = $0 { open(p) } else { pick() } }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(looksChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---- looks ----

  /// Only the ground is see-through. Text, icons, status colors and brackets are drawn solid on top of it.
  func glass() { let off = T.opaque || store.settings.see == 0; back.isHidden = off; tint.fill = off ? T.solid : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - CGFloat(store.settings.see) / 100); window?.isOpaque = off; window?.backgroundColor = off ? T.solid : .clear }
  @objc private func looksChanged() { glass() }
  private var width: CGFloat = 360
  func place() {
    let w = bounds.width, h = bounds.height, H = max(0, h - 40), on = project != nil, s = on && store.settings.sidebar ? CGFloat(store.settings.sidebarWidth) : 0, c = on && store.settings.cards ? min(width, max(280, w - s - 240)) : 0
    back.frame = bounds; tint.frame = bounds; bar.frame = NSRect(x: 0, y: 0, width: w, height: 40); side.isHidden = s == 0; cards.isHidden = c == 0; if s > 0 { side.frame = NSRect(x: 0, y: 40, width: s, height: H) }; if c > 0 { cards.frame = NSRect(x: w - c, y: 40, width: c, height: H) }
    let mid = NSRect(x: s, y: 40, width: max(100, w - s - c), height: H); if deck.frame != mid { deck.frame = mid }; deck.isHidden = !on || !viewer.isHidden; viewer.frame = mid; ground.frame = mid; ground.isHidden = !on; welcome.isHidden = on; welcome.frame = NSRect(x: 0, y: 40, width: w, height: H); point?.frame = bounds; sheet?.frame = bounds; putToast()
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if point != nil { closePoint() }; place(); lights() }
  /// The three window buttons sit in the middle of the 40 point bar.
  func lights() {
    guard let w = window, !w.styleMask.contains(.fullScreen), let c = w.standardWindowButton(.closeButton), let t = c.superview, let box = t.superview else { return }; var f = box.frame; f.size.height = 40; f.origin.y = w.frame.height - 40; if box.frame != f { box.frame = f }
    for (i, b) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() { if let b = w.standardWindowButton(b) { b.setFrameOrigin(NSPoint(x: 16 + CGFloat(i) * 20, y: (40 - b.frame.height) / 2)) } }
  }
  func say(_ t: String, bad: Bool = false) { toastEnd?.cancel(); toastView?.removeFromSuperview(); let v = Hint(); v.color = bad ? T.red : T.text; v.text = t; addSubview(v); toastView = v; putToast(); v.appear(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: t, .priority: NSAccessibilityPriorityLevel.high.rawValue]); let i = DispatchWorkItem { [weak self] in self?.toastView?.removeFromSuperview(); self?.toastView = nil }; toastEnd = i; DispatchQueue.main.asyncAfter(deadline: .now() + (bad ? 7 : 4), execute: i) }
  private func putToast() { if let v = toastView { let s = v.wanted; v.frame = NSRect(x: (bounds.width - s.width) / 2, y: bounds.height - s.height - 24, width: s.width, height: s.height) } }
  func count() { bar.show(project, project.map { manager.cards($0.path) } ?? [], full: window?.styleMask.contains(.fullScreen) == true) }

  // ---- project and terminal ----

  func boot(_ path: String?) { welcome.recents = store.settings.projects; place(); if let p = path ?? store.settings.projects.first { open(p) }; Task { await manager.restore(); if let p = project { cards.reset(manager.cards(p.path)) }; count(); findTools() } }
  private func pick() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = "Open"; if let w = window { o.beginSheetModal(for: w) { [weak self] in if $0 == .OK, let u = o.url { self?.open(u.path) } } } }
  func open(_ path: String) {
    do { let p = try Project(path); project = p; closeViewer(); store.settings.projects = Array(([p.path] + store.settings.projects.filter { $0 != p.path }).prefix(12)); p.changed = { [weak self] in self?.side.refresh(); self?.count(); if case .change? = self?.viewer.what, let s = self { s.viewer.show(s.viewer.what!, s.project, nil) } }; side.open(p); cards.reset(manager.cards(p.path)); place(); deck.open(p.path); count(); p.refresh() }
    catch { store.settings.projects.removeAll { $0 == path }; welcome.recents = store.settings.projects; say("\(error)", bad: true) }
  }
  func focusTerm() { deck.focus() }

  // ---- viewer ----

  func view(_ w: Viewer.What) { viewer.show(w, project, w.card.flatMap(manager.card)); if viewer.isHidden { viewer.isHidden = false; viewer.appear(); deck.closeFind(); deck.isHidden = true }; window?.makeFirstResponder(viewer.body) }
  func closeViewer() { guard !viewer.isHidden else { return }; viewer.isHidden = true; viewer.stop(); deck.isHidden = false; focusTerm() }

  // ---- agents ----

  private func findTools(force: Bool = false) {
    let known = store.tools, new = Date().timeIntervalSince1970 - 86400; ready(); guard force || known.isEmpty || !known.contains(where: \.signedIn) || known.contains(where: { $0.at < new }) || Set(known.map(\.id)) != Set(Tools.all.map(\.id)), !finding else { return }; finding = true; cards.again.enabled = false
    DispatchQueue.global(qos: .userInitiated).async { let f = Tools.all.map { $0.detect() }; DispatchQueue.main.async { self.finding = false; self.cards.again.enabled = true; self.store.tools = f; self.ready() } }
  }
  private func ready() { cards.missing = store.tools.isEmpty || store.tools.contains(where: \.signedIn) ? nil : store.tools.first }
  func togglePoint(_ again: Item? = nil) {
    if point != nil { return closePoint() }; guard let p = project, sheet == nil else { return }; _ = p; DispatchQueue.global(qos: .utility).async { _ = LoginEnv.get() }; var t: [Point.Target] = []
    if viewer.isHidden { for v in deck.visible { t += v.session.spots().map { Point.Target(item: $0.item, rect: convert(v.rect($0.rows), from: v)) } } }
    if store.settings.sidebar { for i in side.tree.shown { let r = side.tree.rect(i); if r.minY >= -1, r.maxY <= side.tree.bounds.height + 1 { let e = side.tree.rows[i].e; t.append(.init(item: Item(kind: .path, label: e.path, path: e.path, dir: e.dir), rect: convert(r, from: side.tree))) } }
      for i in side.changes.shown where !side.changes.isHidden { let r = side.changes.rect(i); if r.minY >= -1, r.maxY <= side.changes.bounds.height + 1 { let q = side.changes.list[i].path; t.append(.init(item: Item(kind: .path, label: q, path: q, dir: q.hasSuffix("/")), rect: convert(r, from: side.changes))) } } }
    if store.settings.cards { for id in cards.order { if let v = cards.views[id], [.done, .kept].contains(v.c.state) { let r = v.visibleRect; if r.height > 60 { var i = Item(kind: .card, label: v.c.request, text: (try? String(contentsOfFile: store.folder(id) + "/change.diff", encoding: .utf8)).map { String($0.prefix(200_000)) } ?? v.c.answer ?? ""); i.card = id; i.request = v.c.request; t.append(.init(item: i, rect: convert(r, from: v))) } } } }
    let m = store.tools.filter(\.signedIn).flatMap(\.models), v = Point(t, models: m, recents: store.settings.recents, wanted: store.settings.model, none: finding || store.tools.isEmpty ? nil : store.tools.first { !$0.signedIn }?.hint ?? "No agent is ready"); v.frame = bounds; v.close = { [unowned self] in closePoint() }
    v.start = { [unowned self] text, items, model, from in Task { await launch(text, items, model, from) } }; point = v; addSubview(v); v.begin()
    // A very tall error leaves no free place. The cards panel makes one, and the new card lands there anyway.
    if !store.settings.cards, again == nil { v.noRoom = { [unowned self] i in closePoint(); toggleCards(); togglePoint(i) } }; if let again { v.pick(like: again) }
  }
  func closePoint() { guard let p = point else { return }; point = nil; p.removeFromSuperview(); if viewer.isHidden { focusTerm() } else { window?.makeFirstResponder(viewer.body) } }
  private func launch(_ text: String, _ items: [Item], _ model: Model, _ from: NSRect) async {
    guard let p = project else { return }; do {
      let c = try await manager.start(project: p.path, request: text, items: items, model: model); store.settings.recents = Array(([text] + store.settings.recents.filter { $0 != text }).prefix(30)); store.settings.model = model.key; closePoint()
      if !store.settings.cards { store.settings.cards = true; place() }; cards.put(manager.card(c.id) ?? c, arriving: true); if let to = cards.place(c.id) { Point.fly(from: from, to: convert(to, from: nil), over: self) { [weak self] in self?.cards.landed() } } else { cards.landed() }; count()
    } catch { say("\(error)", bad: true); point?.failed() }
  }

  // ---- shortcuts ----

  func jump(_ n: Int) { if cards.order.indices.contains(n - 1) { if !store.settings.cards { toggleCards() }; cards.focus(cards.order[n - 1]) } }
  func toggleSide() { closePoint(); store.settings.sidebar.toggle(); place() }; func toggleCards() { closePoint(); store.settings.cards.toggle(); place() }
  func openPanel() { closePoint(); pick() }
  func settings() { if let s = sheet { s.removeFromSuperview(); sheet = nil; focusTerm(); return }; closePoint(); let s = SettingsSheet(store.settings.see, store.settings.limit); s.frame = bounds; s.agents = { [unowned self] in manager.setLimit($0) }; s.change = { [unowned self] v, end in if end { store.settings.see = v } else { let k = store.settings; var n = k; n.see = v; preview(n.see) }; if end { glass() } }; s.close = { [unowned self] in settings() }; sheet = s; addSubview(s); s.appear(); window?.makeFirstResponder(s) }
  private func preview(_ v: Int) { let off = T.opaque || v == 0; back.isHidden = off; tint.fill = off ? T.solid : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - CGFloat(v) / 100) }
}
final class Welcome: Pane {
  var open: (String?) -> Void = { _ in }; var recents: [String] = [] { didSet { build() } }; private var kids: [Button] = [], names: [(String, NSRect)] = []
  private lazy var main = Button("Open a project", .main) { [weak self] in self?.open(nil) }
  private func build() { kids.forEach { $0.removeFromSuperview() }; if main.superview == nil { addSubview(main) }; kids = recents.prefix(8).map { p in let b = Button((p as NSString).lastPathComponent, .ghost) { [weak self] in self?.open(p) }; b.color = T.text; b.toolTip = p; addSubview(b); return b }; place() }
  private func place() { let h = 40 + 24 + 32 + 16 + 28 + (kids.isEmpty ? 0 : 32 + CGFloat(kids.count) * 32); var y = max(20, (bounds.height - h) / 2 - 20); mark = y; y += 64; top = y; y += 48; let s = main.wanted; main.frame = NSRect(x: (bounds.width - s.width) / 2, y: y, width: s.width, height: 28); y += 60; names = []; let x = (bounds.width - 360) / 2; for (i, b) in kids.enumerated() { let w = min(150, b.wanted.width); b.frame = NSRect(x: x, y: y + 2, width: w, height: 28); names.append(((recents[i] as NSString).abbreviatingWithTildeInPath, NSRect(x: x + w + 8, y: y + 6, width: 352 - w, height: 20))); y += 32 }; needsDisplay = true }
  private var top: CGFloat = 0, mark: CGFloat = 0
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if main.superview == nil { build() } else { place() } }
  override func draw(_ d: NSRect) { T.wordmark(124)?.at((bounds.width - 124) / 2, mark + 20 - 62); let t = NSMutableAttributedString(attributedString: T.str("Every click is an agent.", T.ui(24, medium: true), T.text, line: 32, center: true)); t.addAttribute(.kern, value: -0.48, range: NSRange(location: 0, length: t.length)); T.draw(t, NSRect(x: 0, y: top, width: bounds.width, height: 32)); for (n, r) in names { T.draw(T.str(n, T.ui(), T.dim), r) } }
}
final class SettingsSheet: Pane {
  private let slider: NSSlider; private var value: Int, limit: Int; var change: (Int, Bool) -> Void = { _, _ in }, agents: (Int) -> Void = { _ in }, close: () -> Void = {}
  private lazy var less = Button("−", label: "Fewer agents at once") { [weak self] in self?.step(-1) }
  private lazy var more = Button("+", label: "More agents at once") { [weak self] in self?.step(1) }
  private var box: NSRect { NSRect(x: (bounds.width - 480) / 2, y: bounds.height * 0.16, width: 480, height: 216) }
  init(_ v: Int, _ n: Int) { value = v; limit = n; slider = NSSlider(value: Double(v), minValue: 0, maxValue: 90, target: nil, action: nil); super.init(); fill = T.sunk; slider.target = self; slider.action = #selector(moved); slider.trackFillColor = T.text; slider.isEnabled = !T.opaque; slider.setAccessibilityLabel("See-through"); addSubview(slider); addSubview(less); addSubview(more); step(0) }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  private func step(_ d: Int) { let n = min(8, max(1, limit + d)); if n != limit { limit = n; agents(n); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(n) agents at once", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }; less.enabled = limit > 1; more.enabled = limit < 8; needsDisplay = true }
  @objc private func moved() { value = Int(slider.doubleValue.rounded()); change(value, ![.leftMouseDown, .leftMouseDragged].contains(NSApp.currentEvent?.type)); needsDisplay = true }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); slider.frame = NSRect(x: box.minX + 140, y: box.minY + 60, width: 260, height: 24); less.frame = NSRect(x: box.minX + 140, y: box.minY + 136, width: 28, height: 28); more.frame = NSRect(x: box.minX + 200, y: box.minY + 136, width: 28, height: 28); needsDisplay = true }
  override func draw(_ d: NSRect) {
    let b = box, r = b.insetBy(dx: 0.5, dy: 0.5).round(14); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke(); T.draw(T.str("Settings", T.ui(14, medium: true), T.text), NSRect(x: b.minX + 20, y: b.minY + 16, width: 200, height: 20)); T.draw(T.str("See-through", T.ui(), T.text), NSRect(x: b.minX + 20, y: b.minY + 60, width: 110, height: 20)); T.draw(T.str("\(T.opaque ? 0 : value)%", T.ui(), T.dim), NSRect(x: b.minX + 416, y: b.minY + 60, width: 50, height: 20))
    T.draw(T.str(T.opaque ? "Solid, because Reduce Transparency is on in macOS." : "Only the background is see-through. Text always stays solid.", T.ui(12), T.dim), NSRect(x: b.minX + 20, y: b.minY + 90, width: 440, height: 20))
    T.draw(T.str("Agents at once", T.ui(), T.text), NSRect(x: b.minX + 20, y: b.minY + 140, width: 110, height: 20)); T.draw(T.str("\(limit)", T.ui(), T.text, center: true), NSRect(x: b.minX + 168, y: b.minY + 140, width: 32, height: 20))
    T.draw(T.str("The rest wait in line. Low memory can hold them back too.", T.ui(12), T.dim), NSRect(x: b.minX + 20, y: b.minY + 176, width: 440, height: 20))
  }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { change(value, true); close() } }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { change(value, true); close() } }
}
