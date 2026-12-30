import AppKit
import IrbisCore

/// Point at something, say what you want. Lies over the window while it is open. Outlines are shapes, so nothing the size of the window is ever drawn.
final class Point: Pane {
  struct Target { var item: Item, rect: NSRect }
  /// A web page under the overlay. What lies beneath the pointer is asked for, not known beforehand.
  struct Page { let rect: NSRect, probe: (NSPoint) async -> Target? }
  var pages: [Page] = [] { didSet { setFrameSize(frame.size); if !pages.isEmpty, targets.isEmpty { hint.text = Self.help; setFrameSize(frame.size) } } }
  private static let help = "**Click** or **Enter** to pick. **Shift** adds more. **Esc** leaves."; private var live: Int?, probing = false, next: NSPoint?
  /// Things on a page, found a moment after the overlay opened.
  func add(_ t: [Target]) { targets += t; if hot < 0, picks.isEmpty, !t.isEmpty, targets.count == t.count { hot = 0; mark() } }
  /// The target for what a page shows at this point.
  private func aim(_ p: NSPoint) async -> Int? {
    guard let g = pages.first(where: { $0.rect.contains(p) }), let t = await g.probe(p) else { return nil }; if let i = targets.firstIndex(where: { $0.item.kind == .element && $0.item.selector == t.item.selector && $0.item.url == t.item.url }) { targets[i] = t; return i }
    if let l = live, !picks.contains(l) { targets[l] = t; return l }; targets.append(t); live = targets.count - 1; return live
  }
  private func track(_ p: NSPoint) { next = p; guard !probing else { return }; probing = true; Task { while let q = next { next = nil; if let i = await aim(q), picks.isEmpty || say != nil { hot = i; mark() } }; probing = false } }
  private var targets: [Target]; private(set) var hot = -1, picks: [Int] = []; private let shade = CAShapeLayer(), marked = CAShapeLayer(), brackets = CAShapeLayer(), hint = Hint(); private var say: Say?
  var sayFrame: NSRect? { say?.frame }
  var close: () -> Void = {}, start: (String, [Item], [Model], Cub?, NSRect) -> Void = { _, _, _, _, _ in }; /// Your own cubs, and the one you used last.
  var cubs: [Cub] = [], cubbed: String?; private var models: [Model], none: String?; private let recents: [String], wanted: String?
  /// The first time, the box may be open before your agents are found.
  func know(_ m: [Model], none x: String?) { guard models.isEmpty else { return }; models = m; none = x; say?.know(m, wanted: wanted, none: x) }
  static func path(_ r: NSRect) -> CGPath {
    let p = CGMutablePath(), k = min(10, r.height * 0.4), q = r.insetBy(dx: 0.75, dy: 0.75)
    for (x, y, dx, dy) in [(q.minX, q.minY, k, k), (q.maxX, q.minY, -k, k), (q.minX, q.maxY, k, -k), (q.maxX, q.maxY, -k, -k)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { p.move(to: CGPoint(x: x, y: y + dy)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + dx, y: y)) }; return p
  }
  init(_ t: [Target], models m: [Model], recents r: [String], wanted w: String?, none n: String?) {
    targets = t; models = m; recents = r; wanted = w; none = n; super.init()
    for (l, c, w) in [(shade, NSColor.clear, 0), (marked, NSColor.clear, 0), (brackets, T.text, 1.5)] as [(CAShapeLayer, NSColor, CGFloat)] { l.fillColor = nil; l.strokeColor = c.cgColor; l.lineWidth = w; l.lineJoin = .miter; l.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]; layer?.addSublayer(l) }; marked.fillColor = T.white(0.07).cgColor; shade.fillColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36).cgColor; shade.fillRule = .evenOdd
    addSubview(hint); hint.text = t.isEmpty ? "Nothing to point at here. Select text in the terminal first, or open the left panel." : Self.help
    if t.first?.item.kind == .text { hot = 0; picks = [0] } else if let f = t.first, f.item.kind != .path { hot = 0 }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Point mode")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }; override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  func begin() { window?.makeFirstResponder(self); mark() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); line(); let d = CGMutablePath(); d.addRect(bounds); for r in Self.apart(targets.filter { $0.item.kind != .element }.map(\.rect) + pages.map(\.rect)) { d.addRect(r) }; shade.path = d; let s = hint.wanted; hint.frame = NSRect(x: (n.width - s.width) / 2, y: n.height - s.height - 24, width: s.width, height: s.height) }
  var experimental: (String) -> Bool = { _ in false }
  private func mark() {
    let p = CGMutablePath(), b = CGMutablePath(); for (i, t) in targets.enumerated() { if i == hot { b.addPath(Self.path(t.rect)) }; if i == hot || picks.contains(i) { p.addRect(t.rect) } }
    // White would be lost on a page, which is mostly white itself.
    let page = hot >= 0 && targets[hot].item.kind == .element; brackets.strokeColor = (page ? T.blue : T.text).cgColor; brackets.lineWidth = page ? 2 : 1.5; marked.fillColor = (page ? T.blue.withAlphaComponent(0.16) : T.white(0.07)).cgColor
    marked.path = p; brackets.path = b; hint.isHidden = !picks.isEmpty
    if hot >= 0 { NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: "\(targets[hot].item.kind.rawValue): \(targets[hot].item.label)", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    if picks.isEmpty { if say != nil { say!.removeFromSuperview(); say = nil; window?.makeFirstResponder(self) } }
    else { let items = picks.map { targets[$0].item }, r = targets[picks[0]].rect; if say == nil { let s = Say(models: models, recents: recents, wanted: wanted, none: none, cubs: cubs, cubbed: cubbed); s.experimental = experimental; say = s; addSubview(s); s.appear(); s.go = { [unowned self] t, m, c in sent = true; start(t, picks.map { targets[$0].item }, m, c, targets[picks[0]].rect) }; s.leave = { [unowned self] in close() }; s.move = { [unowned self] in step($0) }; s.add = { [unowned self] in if hot >= 0 { pick(hot, true) } } }; if !say!.show(items, near: r, avoid: picks.map { targets[$0].rect }, in: bounds.size), let noRoom { self.noRoom = nil; return noRoom(targets[picks[0]].item) }; say!.focus() }
  }
  /// Called when the request box would have to cover what was picked.
  var noRoom: ((Item) -> Void)?
  func pick(like i: Item, at r: NSRect? = nil) { let same = targets.indices.filter { targets[$0].item.kind == i.kind && targets[$0].item.label == i.label }; if let n = same.first(where: { k in r.map { abs(targets[k].rect.midY - $0.midY) < 3 } ?? true }) ?? same.first { pick(n, false) } }
  /// Rectangles that do not overlap, so the holes in the shade never cancel out.
  private static func apart(_ r: [NSRect]) -> [NSRect] { var o: [NSRect] = []; for var x in r { for y in o where x.intersects(y) { if x.minY >= y.minY { let d = min(x.height, y.maxY - x.minY); x.origin.y += d; x.size.height -= d } else { x.size.height = max(0, y.minY - x.minY) } }; if x.height > 0 { o.append(x) } }; return o }
  private func pick(_ i: Int, _ add: Bool) { hot = i; if !add { picks = [i] } else if let n = picks.firstIndex(of: i) { picks.remove(at: n) } else { picks.append(i) }; mark() }
  /// The nearest target in a direction, preferring ones in line with the current one.
  private func step(_ code: UInt16) {
    guard !targets.isEmpty else { return }; guard hot >= 0 else { hot = 0; return mark() }; let c = targets[hot].rect, side = code == 123 || code == 124, sign: CGFloat = code == 124 || code == 125 ? 1 : -1; var best = hot, score = CGFloat.infinity
    for (i, t) in targets.enumerated() where i != hot { let r = t.rect, d = (side ? r.midX - c.midX : r.midY - c.midY) * sign; guard d > 2 else { continue }; let line = side ? r.minY < c.maxY && r.maxY > c.minY : r.minX < c.maxX && r.maxX > c.minX, v = d + (line ? 0 : 3000) + abs(side ? r.midY - c.midY : r.midX - c.midX) * 0.3; if v < score { score = v; best = i } }
    hot = best; mark()
  }
  // Things sent from Chrome have no place in this window, so their pictures stand in a row in the middle of it.
  private var brought: [(target: Int, view: NSImageView)] = [], sent = false
  func bring(_ i: Item, _ p: NSImage?) {
    let v = NSImageView(); v.image = p; v.imageScaling = .scaleProportionallyDown; v.wantsLayer = true; v.layer?.cornerRadius = 6; v.layer?.masksToBounds = true; v.setAccessibilityLabel("Picture of \(i.label)"); addSubview(v, positioned: .below, relativeTo: say); targets.append(.init(item: i, rect: .zero)); brought.append((targets.count - 1, v)); line(); pick(targets.count - 1, true)
  }
  private func line() {
    guard !brought.isEmpty else { return }; let most = min(560, (bounds.width - 64) / CGFloat(brought.count) - 16), s = brought.map { b -> NSSize in guard let z = b.view.image?.size, z.width > 0, z.height > 0 else { return NSSize(width: 1, height: 1) }; let k = min(1, most / z.width, bounds.height * 0.34 / z.height); return NSSize(width: z.width * k, height: z.height * k) }
    var x = (bounds.width - s.reduce(-16) { $0 + $1.width + 16 }) / 2; let mid = bounds.height * 0.32; for (b, z) in zip(brought, s) { let r = NSRect(x: x, y: mid - z.height / 2, width: z.width, height: z.height).integral; b.view.frame = r; targets[b.target].rect = r.insetBy(dx: -8, dy: -8); x += z.width + 16 }
  }
  /// Pictures of a request that was never started are not kept.
  func tidy() { if !sent { for b in brought { if let f = targets[b.target].item.image { try? FileManager.default.removeItem(atPath: f) } } } }
  var menuLines: [String] { say?.lines() ?? [] }
  func choose(_ name: String) -> Bool { say?.choose(name) ?? false }; func race(_ l: [String]) -> Bool { say?.race(l) ?? false }
  func failed() { sent = false; say?.failed() }; var covers: Bool { say.map { s in picks.contains { targets[$0].rect.intersects(s.frame) } } ?? false }; var labels: [String] { targets.map(\.item.label) }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 53: close(); case 123...126: step(e.keyCode); case 48: if !targets.isEmpty { hot = (hot + (e.modifierFlags.contains(.shift) ? -1 : 1) + targets.count) % targets.count; mark() }; case 36, 76: if hot >= 0 { pick(hot, e.modifierFlags.contains(.shift)) }; default: break }
  }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return targets.indices.filter { targets[$0].item.kind != .element && targets[$0].rect.contains(p) }.min { targets[$0].rect.width * targets[$0].rect.height < targets[$1].rect.width * targets[$1].rect.height } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseMoved(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if say?.frame.contains(p) != true, at(e) == nil, pages.contains(where: { $0.rect.contains(p) }) { return track(p) }; if say?.frame.contains(convert(e.locationInWindow, from: nil)) != true, let i = at(e), i != hot { hot = i; mark() } }
  override func mouseDown(with e: NSEvent) { if let i = at(e) { pick(i, e.modifierFlags.contains(.shift)) } else if case let p = convert(e.locationInWindow, from: nil), pages.contains(where: { $0.rect.contains(p) }) { let more = e.modifierFlags.contains(.shift); Task { if let i = await aim(p), window != nil { pick(i, more) } } } else if !picks.isEmpty { close() } }
  override func mouseUp(with e: NSEvent) {}; override func mouseDragged(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: picks.isEmpty ? .crosshair : .arrow) }

  /// The brackets turn blue and travel into the card. Only the corners move, so their lines never stretch.
  static func fly(from a: NSRect, to b: NSRect, over v: NSView, done: @escaping () -> Void) {
    guard !T.still, let l = v.layer else { return done() }; let s = CAShapeLayer(); s.fillColor = nil; s.lineWidth = 1.5; s.strokeColor = T.blue.cgColor; s.path = path(b); s.zPosition = 50; l.addSublayer(s)
    CATransaction.begin(); CATransaction.setCompletionBlock { s.removeFromSuperlayer(); done() }; let m = CABasicAnimation(keyPath: "path"); m.fromValue = path(a); m.duration = T.launch; m.timingFunction = T.ease; s.add(m, forKey: "fly"); let c = CAKeyframeAnimation(keyPath: "strokeColor"); c.values = [T.text.cgColor, T.blue.cgColor, T.blue.cgColor]; c.keyTimes = [0, 0.3, 1]; c.duration = T.launch; s.add(c, forKey: "color"); CATransaction.commit()
  }
}
/// A short line on a floating pill. Words between ** are bright.
final class Hint: Pane {
  var text = "" { didSet { needsDisplay = true } }; var color = T.dim
  private var styled: NSAttributedString { let o = NSMutableAttributedString(); for (i, p) in text.components(separatedBy: "**").enumerated() { o.append(T.str(p, T.ui(color == T.dim ? 12 : 13, medium: i % 2 == 1), i % 2 == 1 ? T.text : color)) }; return o }
  var wanted: NSSize { NSSize(width: min(720, styled.size().width.rounded(.up) + 36), height: 36) }
  override func draw(_ d: NSRect) { T.float.setFill(); bounds.round(10).fill(); T.draw(styled, bounds.insetBy(dx: 17, dy: 8)) }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
}
/// The request box: what you picked, what should happen, who does it, and three quick ideas.
final class Say: Pane {
  private let input = Field("What should happen?", size: 15, label: "Request"), recents: [String]; private var models: [Model], none: String?, eager = false; private var ideas: [Button] = [], names: [String] = [], n = 0, idea = 0, recent = -1, context = ""
  /// The models of a race, or none. All of them get the same request.
  private var racers: [Int] = []; private lazy var cup = Button("", .ghost, picture: T.icon("trophy", T.dim), label: "Race: give it to several models") { [weak self] in self?.raceUp() }
  private lazy var who = Button("", .ghost) { [weak self] in guard let self else { return }; if self.racers.isEmpty { self.menuUp() } else { self.raceUp() } }; private lazy var enter = Button("", .ghost, picture: T.icon("corner-down-left", T.dim), label: "Start") { [weak self] in self?.send() }
  var experimental: (String) -> Bool = { _ in false }, go: (String, [Model], Cub?) -> Void = { _, _, _ in }, leave: () -> Void = {}, move: (UInt16) -> Void = { _ in }, add: () -> Void = {}
  /// One of your own cubs instead of a plain model.
  private let cubs: [Cub], cubbed: String?; private var own: Int?
  /// The model of this cub, or nil when it is not ready.
  private func model(of c: Cub) -> Model? { c.model.isEmpty ? models.indices.contains(n) ? models[n] : nil : models.first { $0.key == c.model } }
  private func wear() { own = cubs.firstIndex { $0.id == cubbed && model(of: $0) != nil } }
  init(models m: [Model], recents r: [String], wanted: String?, none x: String?, cubs l: [Cub] = [], cubbed b: String? = nil) {
    models = m; recents = r; none = x; cubs = l; cubbed = b; super.init(); fill = T.float; layer?.cornerRadius = 10; layer?.shadowOpacity = 0.5; layer?.shadowRadius = 18; layer?.shadowOffset = CGSize(width: 0, height: 6); n = m.firstIndex { $0.key == wanted } ?? 0; wear(); [input, who, cup, enter].forEach(addSubview); cup.toolTip = "Race: give it to several models and keep the best"; who.isHidden = m.isEmpty; model()
    input.typed = { [unowned self] in recent = -1; eager = false; light(typing ? -1 : 0) }
    input.key = { [unowned self] s, f in
      let shift = f.contains(.shift)
      switch s { case #selector(insertNewline(_:)): if shift { add() } else { send() }; return true
      case #selector(cancelOperation(_:)): leave(); return true
      case #selector(insertTab(_:)): if !models.isEmpty { next() }; return true
      case #selector(moveDown(_:)): if recent > 0 { recent -= 1; put(recents[recent]) } else if recent == 0 { recent = -1; put(""); light(0) } else { light(min(idea + 1, names.count - 1)) }; return true
      case #selector(moveUp(_:)): if idea > 0 { light(idea - 1) } else if idea == 0, typing { light(-1) } else if !recents.isEmpty, recent >= 0 || !typing { recent = min(recent + 1, recents.count - 1); put(recents[recent]); light(-1) }; return true
      case #selector(moveDownAndModifySelection(_:)): move(125); return true; case #selector(moveUpAndModifySelection(_:)): move(126); return true
      case #selector(moveLeftAndModifySelection(_:)): move(123); return true; case #selector(moveRightAndModifySelection(_:)): move(124); return true
      default: return false } }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Request")
  }
  required init?(coder: NSCoder) { fatalError() }
  private var words: String { input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }; private var typing: Bool { !words.isEmpty }
  private func light(_ i: Int) { idea = i; for (k, b) in ideas.enumerated() { b.on = k == i }; if names.indices.contains(i), window != nil { NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: names[i], .priority: NSAccessibilityPriorityLevel.medium.rawValue]) } }
  private func put(_ s: String) { input.stringValue = s; input.currentEditor()?.selectedRange = NSRange(location: s.utf16.count, length: 0) }
  private func model() { cup.isHidden = models.count < 2; cup.on = !racers.isEmpty; guard models.indices.contains(n) else { return }; if !racers.isEmpty { who.picture = nil; who.toolTip = racers.map { models[$0].name }.joined(separator: ", "); who.setAccessibilityLabel("Race: \(racers.map { models[$0].name }.joined(separator: ", "))"); return place() }; if let o = own, let x = model(of: cubs[o]) { who.picture = T.cub(cubs[o].cat, 18); who.toolTip = "\(cubs[o].name) works with \(x.name)"; who.setAccessibilityLabel("Cub: \(cubs[o].name), \(x.name)"); return place() }; who.picture = T.logo(models[n]); who.toolTip = "Tab picks the next model"; who.setAccessibilityLabel("Model: \(models[n].name)"); place() }
  /// The highlighted idea, or else what you typed.
  private func send() { let t = names.indices.contains(idea) ? names[idea] : words; if models.isEmpty { eager = none == nil && !t.isEmpty; return }; if !t.isEmpty, enter.enabled { enter.enabled = false; let c = racers.count > 1 ? nil : own.map { cubs[$0] }; go(t, racers.count > 1 ? racers.map { models[$0] } : [c.flatMap(model(of:)) ?? models[n]], c) } }
  func choose(_ name: String) -> Bool { racers = []; if let i = cubs.firstIndex(where: { $0.name == name && model(of: $0) != nil }) { own = i; model(); return true }; own = nil; guard let i = models.firstIndex(where: { $0.name == name }) else { return false }; n = i; model(); return true }
  /// Return before the models were there counts as soon as they are.
  func know(_ m: [Model], wanted: String?, none x: String?) { racers = []; models = m; none = x; n = m.firstIndex { $0.key == wanted } ?? 0; wear(); who.isHidden = m.isEmpty; model(); place(); if eager { eager = false; send() } }
  /// The menu in words, for the driver.
  func lines(_ m: NSMenu? = nil, _ d: String = "") -> [String] {
    var out: [String] = []; for i in (m ?? menu()).items where !i.isSeparatorItem { var t = d + i.title; if i.image != nil { t += " [logo]" }; if i.state == .on { t += " [on]" }; out.append(t); if let s = i.submenu { out += lines(s, d + "  ") } }; return out
  }
  func failed() { enter.enabled = true; focus() }
  func focus() { if input.currentEditor() == nil { input.focus() } }
  @objc private func chose(_ i: NSMenuItem) { n = i.tag; own = nil; model(); focus() }; @objc private func took(_ i: NSMenuItem) { own = i.tag; model(); focus() }
  /// The first press takes the model you have and one of each other agent. The menu stays until you are done picking.
  private func raceUp() {
    if racers.isEmpty { own = nil; racers = [n]; for i in models.indices where racers.count < 3 && !racers.contains(where: { models[$0].tool == models[i].tool }) { racers.append(i) }; if racers.count < 2, let i = models.indices.first(where: { $0 != n }) { racers.append(i) }; model() }
    let was = racers, m = menu(race: true), h = NSMenuItem(title: "The same task for up to \(Manager.most) models", action: nil, keyEquivalent: ""); h.isEnabled = false; m.insertItem(h, at: 0); m.addItem(.separator()); let off = NSMenuItem(title: "No race", action: #selector(noRace(_:)), keyEquivalent: ""); off.target = self; m.addItem(off)
    m.popUp(positioning: nil, at: NSPoint(x: cup.frame.minX, y: cup.frame.maxY + 6), in: self); DispatchQueue.main.async { [weak self] in guard let self, window != nil else { return }; if racers != was, !racers.isEmpty { raceUp() } else { focus() } }
  }
  @objc private func noRace(_ i: NSMenuItem) { racers = []; model() }
  @objc private func joined(_ i: NSMenuItem) { if let k = racers.firstIndex(of: i.tag) { if racers.count > 1 { racers.remove(at: k) } } else if racers.count < Manager.most { racers.append(i.tag) }; model() }
  /// By name, for the driver.
  func race(_ l: [String]) -> Bool { let i = l.compactMap { x in models.firstIndex { $0.name == x } }; guard i.count == l.count else { return false }; racers = i; model(); return true }
  /// Tools by name, when there is more than one. A long list of an added agent gets a menu of its own.
  private func menuUp() { menu().popUp(positioning: nil, at: NSPoint(x: who.frame.minX, y: who.frame.maxY + 6), in: self) }
  func menu(race: Bool = false) -> NSMenu {
    let m = NSMenu(), tools = models.reduce(into: [String]()) { if !$0.contains($1.tool) { $0.append($1.tool) } }; m.autoenablesItems = false
    if !race, !cubs.isEmpty {
      let h = NSMenuItem(title: "Your cubs", action: nil, keyEquivalent: ""); h.isEnabled = false; m.addItem(h)
      for (i, c) in cubs.enumerated() { let x = model(of: c), it = NSMenuItem(title: c.name, action: #selector(took(_:)), keyEquivalent: ""); it.target = self; it.tag = i; it.isEnabled = x != nil; it.image = T.cub(c.cat, 20); it.state = own == i ? .on : .off; let t = x?.name ?? "Its model is not ready"; if #available(macOS 14.4, *) { it.subtitle = t } else { it.toolTip = t }; m.addItem(it) }; m.addItem(.separator())
    }
    for t in tools {
      let l = models.enumerated().filter { $0.element.tool == t }, title = (Tools.find(t)?.name ?? t) + (experimental(t) ? ", experimental" : ""); var to = m
      if tools.count > 1 { if t != tools[0] { m.addItem(.separator()) }; let h = NSMenuItem(title: title, action: nil, keyEquivalent: ""); m.addItem(h); if t.hasPrefix(Added.mark), l.count > 6 { to = NSMenu(); to.autoenablesItems = false; h.submenu = to; h.image = T.logo(l[0].element); h.state = race ? racers.contains { models[$0].tool == t } ? .on : .off : own == nil && models[n].tool == t ? .on : .off } else { h.isEnabled = false } }
      for (i, x) in l { let it = NSMenuItem(title: x.name, action: race ? #selector(joined(_:)) : #selector(chose(_:)), keyEquivalent: ""); it.target = self; it.tag = i; it.image = T.logo(x); it.state = (race ? racers.contains(i) : own == nil && i == n) ? .on : .off; let pays = x.billing == .subscription ? "Your plan" : x.billing == .perUse ? "Billed per use" : "Billing: check provider"; if #available(macOS 14.4, *) { it.subtitle = pays } else { it.toolTip = pays }; to.addItem(it) }
    }
    return m
  }
  /// Tab goes through your models. An added agent may have hundreds, so only its own first choice takes part.
  private func next() { racers = []; let l = models.indices.filter { i in !models[i].tool.hasPrefix(Added.mark) || i == n || models.firstIndex { $0.tool == models[i].tool } == i }; /* Your own cubs come after the models. */ let mine = cubs.indices.filter { model(of: cubs[$0]) != nil }
    if let o = own { if let k = mine.first(where: { $0 > o }) { own = k } else { own = nil; n = l[0] } } else if n == l.last, let k = mine.first { own = k } else { n = l[((l.firstIndex(of: n) ?? -1) + 1) % l.count] }; model() }
  /// Below what you picked, or above it, or beside it. False when every place would cover it.
  func show(_ items: [Item], near r: NSRect, avoid: [NSRect], in s: NSSize) -> Bool {
    context = (items.count > 1 ? "\(items.count) items: " : "") + items.map(\.label).joined(separator: ", "); let now = Suggest.ideas(items); if now != names { names = now; ideas.forEach { $0.removeFromSuperview() }; ideas = names.enumerated().map { i, t in let b = Button(t, .row) { [unowned self] in light(i); send() }; b.glows = false; b.hover = { [unowned self] in light(i) }; return b }; ideas.forEach(addSubview); light(typing ? -1 : 0) }
    let h: CGFloat = 12 + 18 + 6 + 32 + 8 + CGFloat(names.count) * 30 + 8, w = min(560, s.width - 32), x = max(16, min(r.minX, s.width - w - 16)), side = max(48, min(r.minY, s.height - h - 16)), R = min(w, s.width - r.maxX - 16), L = min(w, r.minX - 16)
    var spots = [NSRect(x: x, y: r.maxY + 8, width: w, height: h), NSRect(x: x, y: r.minY - h - 8, width: w, height: h)]; if R >= 260 { spots.append(NSRect(x: r.maxX + 8, y: side, width: R, height: h)) }; if L >= 220 { spots.append(NSRect(x: r.minX - L - 8, y: side, width: L, height: h)) }
    let fits = { (f: NSRect) in f.minY >= 44 && f.maxY <= s.height - 8 }, good = spots.first { f in fits(f) && !avoid.contains { $0.intersects(f) } } ?? spots.first { fits($0) && !$0.intersects(r) }
    frame = good ?? NSRect(x: x, y: s.height - h - 16, width: w, height: h); layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil); place(); needsDisplay = true; return good != nil
  }
  private func place() {
    let w = bounds.width; guard w > 0 else { return }; enter.frame = NSRect(x: w - 36, y: 40, width: 26, height: 24); if models.indices.contains(n) { who.title = !racers.isEmpty ? "Race of \(racers.count)" : w < 400 ? "" : own.map { cubs[$0].name } ?? models[n].name }; input.hint = w < 400 ? "Say what you want" : "What should happen?"; let mw = models.isEmpty ? 0 : who.wanted.width + 4; who.frame = NSRect(x: enter.frame.minX - 2 - mw, y: 40, width: mw, height: 24); cup.frame = NSRect(x: who.frame.minX - 28, y: 40, width: 26, height: 24)
    input.frame = NSRect(x: 14, y: 42, width: max(60, (models.isEmpty ? w - 230 : cup.isHidden ? who.frame.minX : cup.frame.minX) - 20), height: 20); for (i, b) in ideas.enumerated() { b.frame = NSRect(x: 6, y: 76 + CGFloat(i) * 30, width: w - 12, height: 30) }; needsDisplay = true
  }
  override func draw(_ d: NSRect) {
    T.draw(T.str(context, T.ui(12), T.dim, line: 18), NSRect(x: 16, y: 12, width: bounds.width - 32, height: 18))
    if models.isEmpty { T.draw(T.str(none ?? "Finding models…", T.ui(12), T.dim), NSRect(x: bounds.width - 214, y: 42, width: 176, height: 20)) }
  }
  override func mouseUp(with e: NSEvent) {}
  override func mouseDown(with e: NSEvent) {} // a click in the box is not a click on what lies under it
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}
