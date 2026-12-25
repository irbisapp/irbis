import AppKit
import NoktoCore

/// Everything in the window, and what the shortcuts do. Three panels on a see-through ground: left, terminal, details.
@MainActor final class Shell: Pane {
  let store: Store, manager: Manager, bar = TopBar(), side: Side, details: Details, back = NSVisualEffectView(), tint = Pane(), ground = Pane(), welcome = Welcome(), clip: NSPasteboard, always: Bool
  let deck: Deck, grips = [Grip(), Grip()]; var term: TermView? { deck.term }; var agents: AgentList { side.agents }
  private(set) var project: Project?, point: Point?, sheet: SettingsSheet?; private var toastView: Hint?, toastEnd: DispatchWorkItem?, finding = false
  init(_ s: Store, clip c: NSPasteboard, always a: Bool) {
    store = s; manager = Manager(s); side = Side(manager); details = Details(manager); clip = c; always = a; deck = Deck(s, clip: c, always: a); super.init()
    back.material = .underWindowBackground; back.blendingMode = .behindWindow; back.state = .active; ground.fill = T.page; ground.layer?.cornerRadius = 10; [back, tint, ground, bar, side, deck, details, welcome].forEach(addSubview); grips.forEach(addSubview); details.isHidden = true; glass()
    manager.changed = { [unowned self] c in if c.project == project?.path { let first = agents.cards.isEmpty; agents.put(c); details.update(c); if first { side.show(.agents) } }; count() }
    manager.removed = { [unowned self] id in agents.remove(id); if details.what?.card == id { closeDetails() }; count() }; manager.filesChanged = { [unowned self] in project?.refresh() }
    let toast = { [unowned self] (t: String, bad: Bool) in say(t, bad: bad) }; details.toast = toast; side.toast = toast; deck.toast = toast; deck.titled = { [unowned self] t in window?.title = t.isEmpty ? "Nokto" : t }; deck.point = { [unowned self] in togglePoint($0, at: $1) }
    agents.show = { [unowned self] in open(.agent($0)) }; agents.recheck = { [unowned self] in findTools(force: true) }; side.tree.show = { [unowned self] in open($1 ? .change($0) : .file($0)) }; agents.leave = { [unowned self] in leave() }; side.tree.leave = { [unowned self] in leave() }
    details.close = { [unowned self] in closeDetails() }; details.go = { [unowned self] in open($0) }; details.decided = { [unowned self] id in if details.what == .agent(id) { if let n = upNext { open(.agent(n)) } else { closeDetails() } } }; details.wide = { [unowned self] in if details.bounds.width < 640 { width = 640; place() } }
    bar.openProject = { [unowned self] in pick() }; bar.left = { [unowned self] in toggleSide() }; bar.right = { [unowned self] in toggleDetails() }; welcome.open = { [unowned self] in if let p = $0 { open(p) } else { pick() } }
    grips[0].moved = { [unowned self] x, end in store.settings.sidebarWidth = Double(min(400, max(220, x - 12))); place(live: !end) }; width = CGFloat(s.settings.detailsWidth); grips[1].moved = { [unowned self] x, end in width = max(280, bounds.width - x - 12); place(live: !end); if end { width = details.frame.width; store.settings.detailsWidth = Double(width) } }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(looksChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---- looks ----

  /// Only the ground is see-through. Text, icons, status colors and brackets are drawn solid on top of it.
  func glass() { let off = T.opaque || store.settings.see == 0; back.isHidden = off; tint.fill = off ? T.solid : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - CGFloat(store.settings.see) / 100); window?.isOpaque = off; window?.backgroundColor = off ? T.solid : .clear }
  @objc private func looksChanged() { glass() }
  private var width: CGFloat = 480; static let gap: CGFloat = 8
  /// While you drag an edge the terminal keeps its size. It changes once, when you let go.
  func place(live: Bool = false) {
    let g = Self.gap, w = bounds.width, on = project != nil, H = max(0, bounds.height - 40 - g), s = on && store.settings.sidebar ? min(CGFloat(store.settings.sidebarWidth), max(220, w * 0.3)) : 0, x = g + (s > 0 ? s + g : 0), room = w - x - g
    // The terminal stays the largest panel.
    let c = on && details.what != nil ? min(max(280, min(width, (room - g) / 2 - 1)), max(120, room - 160)) : 0
    back.frame = bounds; tint.frame = bounds; bar.frame = NSRect(x: 0, y: 0, width: w, height: 40); side.isHidden = s == 0; details.isHidden = c == 0; if s > 0 { side.frame = NSRect(x: g, y: 40, width: s, height: H) }; if c > 0 { details.frame = NSRect(x: w - g - c, y: 40, width: c, height: H) }
    let mid = NSRect(x: x, y: 40, width: max(100, room - (c > 0 ? c + g : 0)), height: H); ground.frame = mid; ground.isHidden = !on; if !live, deck.frame != mid { deck.frame = mid }; deck.isHidden = !on; welcome.isHidden = on; welcome.frame = NSRect(x: 0, y: 40, width: w, height: H); point?.frame = bounds; sheet?.frame = bounds
    grips[0].isHidden = s == 0; grips[0].frame = NSRect(x: x - g, y: 40, width: g, height: H); grips[1].isHidden = c == 0; grips[1].frame = NSRect(x: mid.maxX, y: 40, width: g, height: H); grips.forEach { window?.invalidateCursorRects(for: $0) }; putToast(); bar.panels(s > 0, c > 0, any: !agents.cards.isEmpty)
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if point != nil { closePoint() }; place(); lights() }
  /// The three window buttons sit in the middle of the 40 point bar.
  func lights() {
    guard let w = window, !w.styleMask.contains(.fullScreen), let c = w.standardWindowButton(.closeButton), let t = c.superview, let box = t.superview else { return }; var f = box.frame; f.size.height = 40; f.origin.y = w.frame.height - 40; if box.frame != f { box.frame = f }
    for (i, b) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() { if let b = w.standardWindowButton(b) { b.setFrameOrigin(NSPoint(x: 16 + CGFloat(i) * 20, y: (40 - b.frame.height) / 2)) } }
  }
  /// Short news, in the top bar so it never covers the terminal.
  func say(_ t: String, bad: Bool = false) { toastEnd?.cancel(); toastView?.removeFromSuperview(); let v = Hint(); v.color = bad ? T.red : T.text; v.text = t; addSubview(v); toastView = v; putToast(); v.appear(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: t, .priority: NSAccessibilityPriorityLevel.high.rawValue]); let i = DispatchWorkItem { [weak self] in self?.toastView?.removeFromSuperview(); self?.toastView = nil }; toastEnd = i; DispatchQueue.main.asyncAfter(deadline: .now() + (bad ? 7 : 4), execute: i) }
  private func putToast() { if let v = toastView { let s = v.wanted; v.frame = NSRect(x: (bounds.width - s.width) / 2, y: 2, width: s.width, height: s.height) } }
  func count() { let all = project.map { manager.cards($0.path) } ?? []; bar.show(project, all, full: window?.styleMask.contains(.fullScreen) == true); side.calls = all.contains { $0.state == .needsMe }; bar.panels(!side.isHidden, !details.isHidden, any: !agents.cards.isEmpty) }

  // ---- project and terminal ----

  func boot(_ path: String?) { welcome.recents = store.settings.projects; place(); if let p = path ?? store.settings.projects.first { open(p) }; Task { await manager.restore(); if let p = project { fill(p) }; count(); findTools() } }
  private func pick() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = "Open"; if let w = window { o.beginSheetModal(for: w) { [weak self] in if $0 == .OK, let u = o.url { self?.open(u.path) } } } }
  /// Files until the first agent exists, then agents.
  private func fill(_ p: Project) { agents.reset(manager.cards(p.path)); side.show(agents.cards.isEmpty ? .files : .agents) }
  func open(_ path: String) {
    do { let p = try Project(path); project = p; closeDetails(); store.settings.projects = Array(([p.path] + store.settings.projects.filter { $0 != p.path }).prefix(12)); p.changed = { [weak self] in guard let self else { return }; side.refresh(); count(); if case .change? = details.what { details.show(details.what!, project) } }; side.open(p); fill(p); place(); deck.open(p.path); count(); p.refresh() }
    catch { store.settings.projects.removeAll { $0 == path }; welcome.recents = store.settings.projects; say("\(error)", bad: true) }
  }
  func focusTerm() { deck.focus() }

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

  private func findTools(force: Bool = false) {
    let known = store.tools, new = Date().timeIntervalSince1970 - 86400; ready(); guard force || known.isEmpty || !known.contains(where: \.signedIn) || known.contains(where: { $0.at < new }) || Set(known.map(\.id)) != Set(Tools.all.map(\.id)), !finding else { return }; finding = true; agents.again.enabled = false
    DispatchQueue.global(qos: .userInitiated).async { let f = Tools.all.map { $0.detect() }; DispatchQueue.main.async { self.finding = false; self.agents.again.enabled = true; self.store.tools = f; self.ready() } }
  }
  private func ready() { agents.missing = store.tools.isEmpty || store.tools.contains(where: \.signedIn) ? nil : store.tools.first }
  func togglePoint(_ again: Item? = nil, at spot: NSRect? = nil) {
    if point != nil { return closePoint() }; guard project != nil, sheet == nil else { return }; DispatchQueue.global(qos: .utility).async { _ = LoginEnv.get() }; var t: [Point.Target] = []
    for v in deck.visible { t += v.session.spots().map { Point.Target(item: $0.item, rect: convert(v.rect($0.rows), from: v)) } }
    if !side.isHidden {
      let l = side.list; for i in l.shown { let r = l.rect(i); guard r.minY >= -1, r.maxY <= l.bounds.height + 1, l.can(i) else { continue }; let at = convert(r.insetBy(dx: 6, dy: 0), from: l)
        if side.view == .files { let f = side.tree.rows[i]; if case .hidden = f.kind { continue }; t.append(.init(item: Item(kind: .path, label: f.entry.path, path: f.entry.path, dir: f.entry.dir), rect: at)) }
        else if case .card(let id) = agents.cells[i], let c = agents.cards[id], [.done, .kept].contains(c.state) { var i = Item(kind: .card, label: c.request, text: (try? String(contentsOfFile: store.folder(id) + "/change.diff", encoding: .utf8)).map { String($0.prefix(200_000)) } ?? c.answer ?? ""); i.card = id; i.request = c.request; t.append(.init(item: i, rect: at)) } } }
    let m = store.tools.filter(\.signedIn).flatMap(\.models), v = Point(t, models: m, recents: store.settings.recents, wanted: store.settings.model, none: finding || store.tools.isEmpty ? nil : store.tools.first { !$0.signedIn }?.hint ?? "No agent is ready"); v.frame = bounds; v.close = { [unowned self] in closePoint() }
    v.start = { [unowned self] text, items, model, from in Task { await launch(text, items, model, from) } }; point = v; addSubview(v); v.begin(); if !store.settings.pointed { store.settings.pointed = true; deck.pointed() }
    // A very tall error leaves no free place. The left panel makes one.
    if side.isHidden { v.noRoom = { [unowned self] i in closePoint(); toggleSide(); togglePoint(i) } }; if let again { v.pick(like: again, at: spot.map { convert($0, from: nil) }) }
  }
  func closePoint() { guard let p = point else { return }; point = nil; p.removeFromSuperview(); focusTerm() }
  private func launch(_ text: String, _ items: [Item], _ model: Model, _ from: NSRect) async {
    guard let p = project else { return }; do {
      let c = try await manager.start(project: p.path, request: text, items: items, model: model); store.settings.recents = Array(([text] + store.settings.recents.filter { $0 != text }).prefix(30)); store.settings.model = model.key; closePoint()
      agents.put(manager.card(c.id) ?? c, arriving: true); let to = side.isHidden ? nil : agents.place(c.id); if let to { Point.fly(from: from, to: convert(to, from: nil), over: self) { [weak self] in self?.agents.landed() } } else { agents.landed() }; count()
    } catch { say("\(error)", bad: true); point?.failed() }
  }

  // ---- shortcuts ----

  func jump(_ n: Int) { let l = agents.listed; guard l.indices.contains(n - 1) else { return }; closePoint(); if !store.settings.sidebar { toggleSide() }; side.show(.agents); window?.makeFirstResponder(agents); open(.agent(l[n - 1])) }
  func toggleSide() { closePoint(); let had = window?.firstResponder === side.list; store.settings.sidebar.toggle(); place(); agents.wake(); if !store.settings.sidebar, had { focusTerm() } }
  /// The keyboard goes to the list, or back to the terminal.
  func toList() { closePoint(); if window?.firstResponder === side.list { return focusTerm() }; if !store.settings.sidebar { toggleSide() }; if !agents.cards.isEmpty { side.show(.agents) }; window?.makeFirstResponder(side.list) }
  func openPanel() { closePoint(); pick() }
  func settings() { if let s = sheet { s.removeFromSuperview(); sheet = nil; focusTerm(); return }; closePoint(); let s = SettingsSheet(store.settings.see, store.settings.limit); s.frame = bounds; s.agents = { [unowned self] in manager.setLimit($0) }; s.change = { [unowned self] v, end in if end { store.settings.see = v } else { let k = store.settings; var n = k; n.see = v; preview(n.see) }; if end { glass() } }; s.close = { [unowned self] in settings() }; sheet = s; addSubview(s); s.appear(); window?.makeFirstResponder(s) }
  private func preview(_ v: Int) { let off = T.opaque || v == 0; back.isHidden = off; tint.fill = off ? T.solid : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - CGFloat(v) / 100) }
}
/// The gap between two panels. Drag it to change their width.
final class Grip: Pane {
  var moved: (CGFloat, Bool) -> Void = { _, _ in }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  private func x(_ e: NSEvent) -> CGFloat { superview?.convert(e.locationInWindow, from: nil).x ?? 0 }
  override func mouseDown(with e: NSEvent) {}; override func mouseDragged(with e: NSEvent) { moved(x(e), false) }; override func mouseUp(with e: NSEvent) { moved(x(e), true) }
}
final class Welcome: Pane {
  var open: (String?) -> Void = { _ in }; var recents: [String] = [] { didSet { build() } }; private var kids: [Button] = [], names: [(String, NSRect)] = []
  private lazy var main = Button("Open a project", .main) { [weak self] in self?.open(nil) }
  private func build() { kids.forEach { $0.removeFromSuperview() }; if main.superview == nil { addSubview(main) }; kids = recents.prefix(8).map { p in let b = Button((p as NSString).lastPathComponent, .ghost) { [weak self] in self?.open(p) }; b.color = T.text; b.toolTip = p; addSubview(b); return b }; place() }
  private func place() { let h = 40 + 24 + 32 + 16 + 28 + (kids.isEmpty ? 0 : 32 + CGFloat(kids.count) * 32); var y = max(20, (bounds.height - h) / 2 - 20); mark = y; y += 64; top = y; y += 48; let s = main.wanted; main.frame = NSRect(x: (bounds.width - s.width) / 2, y: y, width: s.width, height: 28); y += 60; names = []; let x = (bounds.width - 360) / 2; for (i, b) in kids.enumerated() { let w = min(150, b.wanted.width); b.frame = NSRect(x: x, y: y + 2, width: w, height: 28); names.append(((recents[i] as NSString).abbreviatingWithTildeInPath, NSRect(x: x + w + 8, y: y + 6, width: 352 - w, height: 20))); y += 32 }; needsDisplay = true }
  private var top: CGFloat = 0, mark: CGFloat = 0
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if main.superview == nil { build() } else { place() } }
  override func draw(_ d: NSRect) { T.wordmark(216)?.at((bounds.width - 216) / 2, mark + 20 - 108); let t = NSMutableAttributedString(attributedString: T.str("Every click is an agent.", T.ui(24, medium: true), T.text, line: 32, center: true)); t.addAttribute(.kern, value: -0.48, range: NSRange(location: 0, length: t.length)); T.draw(t, NSRect(x: 0, y: top, width: bounds.width, height: 32)); for (n, r) in names { T.draw(T.str(n, T.ui(), T.dim), r) } }
}
final class SettingsSheet: Pane {
  private let slider: NSSlider; private var value: Int, limit: Int; var change: (Int, Bool) -> Void = { _, _ in }, agents: (Int) -> Void = { _ in }, close: () -> Void = {}
  private lazy var less = Button("", picture: T.icon("minus"), label: "Fewer agents at once") { [weak self] in self?.step(-1) }
  private lazy var more = Button("", picture: T.icon("plus"), label: "More agents at once") { [weak self] in self?.step(1) }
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
