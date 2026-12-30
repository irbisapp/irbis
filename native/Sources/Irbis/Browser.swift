import AppKit
import IrbisCore
import WebKit

/// The console of one page. A click on a line points at it.
final class Lines: Rows {
  var lines: [PageLine] = [] { didSet { count = lines.count } }; var pick: (Int) -> Void = { _ in }
  override init() { super.init(); rowH = 22; bottom = 4 }
  required init?(coder: NSCoder) { fatalError() }
  override var keys: Bool { true }
  override func can(_ i: Int) -> Bool { lines.indices.contains(i) }; override func open(_ i: Int) { if can(i) { pick(i) } }
  override func label(_ i: Int) -> String { can(i) ? "\(lines[i].kind.rawValue): \(lines[i].text)" : "" }
  override func drawRow(_ i: Int, _ r: NSRect) {
    guard can(i) else { return }; let l = lines[i], tone = l.bad ? T.red : l.kind == .warn ? T.yellow : T.gray; tone.setFill(); NSBezierPath(ovalIn: NSRect(x: 16, y: r.minY + 8, width: 6, height: 6)).fill()
    let from = l.source.map { URL(string: $0)?.lastPathComponent ?? $0 } ?? "", s = T.str(from, T.mono(11), T.dim), w = from.isEmpty ? 0 : min(180, s.size().width.rounded(.up) + 1); if w > 0 { T.draw(s, NSRect(x: r.width - w - 16, y: r.minY + 1, width: w, height: 20)) }
    T.draw(T.str(l.text.components(separatedBy: "\n")[0], T.mono(12), l.bad ? T.text : T.dim), NSRect(x: 32, y: r.minY + 1, width: r.width - w - 64, height: 20))
  }
}

/// A panel with a few words on it.
final class Words: Pane { var lines: [(NSAttributedString, NSRect)] = [] { didSet { needsDisplay = true } }; override func draw(_ d: NSRect) { for (s, r) in lines { T.draw(s, r) } } }

/// The browser beside the terminal. Made when you open it, gone when you close it.
final class Browser: Pane {
  /// One page, or two side by side when you compare.
  final class Sight { let site: Site, card: String?, name: String; fileprivate(set) var frame = NSRect.zero, room = NSRect.zero, strip = NSRect.zero; init(_ s: Site, card c: String?, name n: String) { site = s; card = c; name = n } }
  private(set) var sights: [Sight] = [], front = 0; var sight: Sight? { sights.indices.contains(front) ? sights[front] : nil }
  var close: () -> Void = {}, point: (Item?) -> Void = { _ in }, visited: (URL) -> Void = { _ in }, ended: (Sight) -> Void = { _ in }, outside: (URL) -> Void = { _ in }
  private let field = Field("Address, or a port such as 5173", label: "Address"), lines = Lines(), drawer = Words(), stage = Words(); private var size: Int?, open = false, memory = "", tick: Timer?, asked: (URL, CheckedContinuation<Bool, Never>)?, asks: [Button] = [], retrying = false, seen = 0
  private lazy var back = Button("", .ghost, picture: T.icon("chevron-left", T.dim), label: "Back") { [weak self] in self?.sight?.site.view.goBack() }
  private lazy var again = Button("", .ghost, picture: T.icon("rotate-cw", T.dim), label: "Reload") { [weak self] in self?.reload() }
  private lazy var fit = Button("", .ghost, picture: T.icon("maximize", T.dim), label: "Page size: fits the panel") { [weak self] in self?.sizes() }
  private lazy var log = Button("", .ghost, picture: T.icon("terminal", T.dim), label: "Console") { [weak self] in self?.toggleConsole() }
  private lazy var aim = Button("", .ghost, picture: T.icon("square-dashed-mouse-pointer", T.dim), label: "Point at the page") { [weak self] in self?.point(nil) }
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close browser") { [weak self] in self?.close() }
  private lazy var wipe = Button("Clear", .ghost, label: "Clear the console") { [weak self] in self?.sight?.site.clearConsole() }
  private lazy var retry = Button("Try again") { [weak self] in self?.reload() }
  override init() {
    super.init(); fill = T.panel; layer?.cornerRadius = 10; layer?.masksToBounds = true; stage.fill = T.sunk; stage.layer?.masksToBounds = true; drawer.fill = T.panel; [stage, back, again, field, fit, log, aim, x, drawer, retry].forEach(addSubview); Shortcuts.tip(again, "Reload", "Reload Page"); Shortcuts.tip(aim, "Point at the page", "Point"); drawer.addSubview(lines); drawer.addSubview(wipe); drawer.isHidden = true; retry.isHidden = true; lines.clipsToBounds = true
    lines.pick = { [weak self] i in guard let self, let s = self.sight, self.lines.lines.indices.contains(i) else { return }; self.point(s.site.item(self.lines.lines[i])) }; lines.leave = { [weak self] in self?.focusPage() }
    field.key = { [weak self] s, _ in switch s { case #selector(NSResponder.insertNewline(_:)): self?.enter(); return true; case #selector(NSResponder.cancelOperation(_:)): self?.show(); self?.focusPage(); return true; default: return false } }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Browser")
    let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }; t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); tick = t
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---- pages ----

  func put(_ s: Sight, beside: Bool = false) {
    if beside, let first = sights.first { sights.dropFirst().forEach(end); sights = [first, s]; front = 1 } else { sights.forEach(end); sights = [s]; front = 0 }
    stage.addSubview(s.site.view); s.site.changed = { [weak self, weak s] in guard let self, let s, self.sights.contains(where: { $0 === s }) else { return }; if s.card == nil, let u = s.site.address, Address.local(u), s.site.problem == nil { self.visited(u) }; self.show() }
    s.site.asks = { [weak self] u, _ in await self?.ask(u) ?? false }; place(); show()
  }
  private func end(_ s: Sight) { s.site.changed = {}; s.site.close(); ended(s) }
  /// Takes one of two pages away.
  func drop(_ s: Sight) { guard sights.count > 1, let i = sights.firstIndex(where: { $0 === s }) else { return close() }; end(s); sights.remove(at: i); front = 0; place(); show() }
  /// Frees every page and what drew it.
  func stop() { answer(false); tick?.invalidate(); tick = nil; sights.forEach(end); sights = [] }
  /// Open, with no page yet and nothing typed.
  var empty: Bool { sight.map { $0.site.address == nil && !$0.site.loading } == true && field.stringValue.isEmpty }
  func go(_ u: URL) { sight?.site.load(u) }
  private func enter() { let t = field.stringValue.trimmingCharacters(in: .whitespaces); guard !t.isEmpty, let s = sight else { return }; guard let u = Address.parse(t, base: s.site.address) else { NSSound.beep(); return }; go(u); focusPage() }
  func reload() { for s in sights { if s.site.problem != nil || s.site.address == nil, let u = s.site.address ?? Address.parse(field.stringValue) { s.site.load(u) } else { s.site.view.reload() }; s.site.clearConsole() } }
  func typeAddress() { field.focus(); field.currentEditor()?.selectAll(nil) }
  func focusPage() { window?.makeFirstResponder(sight?.site.address == nil ? field : sight?.site.view) }
  func resize(_ n: Int?) { size = n; place(); show() }
  private func sizes() { let m = NSMenu(); for (i, t) in (["Fits the panel"] + Browse.sizes.map { "\($0.name), \($0.w) by \($0.h)" }).enumerated() { let x = NSMenuItem(title: t, action: #selector(sized(_:)), keyEquivalent: ""); x.target = self; x.tag = i - 1; x.state = (size ?? -1) == i - 1 ? .on : .off; m.addItem(x) }; m.popUp(positioning: nil, at: NSPoint(x: fit.frame.minX, y: fit.frame.maxY + 6), in: self) }
  @objc private func sized(_ i: NSMenuItem) { resize(i.tag < 0 ? nil : i.tag) }
  func toggleConsole() { open.toggle(); drawer.isHidden = !open; log.on = open; place(); show(); beat() }

  // ---- questions ----

  /// A page that is not on this Mac opens only when you say so.
  private func ask(_ u: URL) async -> Bool {
    answer(false); return await withCheckedContinuation { c in asked = (u, c); asks = [Button("Open here", .main) { [weak self] in self?.answer(true) }, Button("Open in my browser") { [weak self] in self?.outside(u); self?.answer(false) }, Button("Cancel") { [weak self] in self?.answer(false) }]; asks.forEach(addSubview); place(); show(); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(Address.place(u)) is not on this Mac. Open it?"]) }
  }
  func answer(_ yes: Bool) { guard let a = asked else { return }; asked = nil; asks.forEach { $0.removeFromSuperview() }; asks = []; place(); show(); a.1.resume(returning: yes) }

  // ---- what it shows ----

  private func show() {
    guard let s = sight else { return }; if field.currentEditor() == nil { let t = s.site.address.map { $0.absoluteString.replacingOccurrences(of: "http://", with: "") } ?? field.stringValue; if field.stringValue != t { field.stringValue = t } }
    back.enabled = s.site.view.canGoBack; let bad = s.site.console.filter(\.bad).count; log.title = bad > 0 ? "\(min(bad, 99))" : ""; log.color = bad > 0 ? T.red : nil; log.picture = T.icon("terminal", bad > 0 ? T.red : T.dim); log.setAccessibilityLabel(bad > 0 ? "Console, \(bad) error\(bad == 1 ? "" : "s")" : "Console")
    if open { let end = lines.atEnd; lines.lines = s.site.console; if end { lines.toEnd() } }; let stuck = s.site.problem != nil; retry.isHidden = !stuck; for v in sights { v.site.view.isHidden = v.site.problem != nil || v.site.address == nil && !v.site.loading }
    fit.picture = T.icon(size == nil ? "maximize" : ["smartphone", "tablet", "monitor"][size!], size == nil ? T.dim : T.text); fit.toolTip = size.map { "Page size: \(Browse.sizes[$0].name)" } ?? "Page size: fits the panel"; bar(); words(); needsDisplay = true
  }
  /// Memory of the page's own process, and a stopped server that may be back.
  private func beat() {
    guard !isHiddenOrHasHiddenAncestor else { return }; if open { let n = sights.compactMap { $0.site.process.map(Memory.of) }.reduce(0, +), t = n > 0 ? "Page memory \(Int(n / 1_048_576)) MB" : ""; if t != memory { memory = t; words() } }
    if !retrying, let s = sights.first(where: { $0.site.problem != nil }), let u = s.site.address ?? Address.parse(field.stringValue), Address.local(u), let p = u.port { retrying = true; DispatchQueue.global(qos: .utility).async { let up = Address.answers(p); DispatchQueue.main.async { self.retrying = false; if up, s.site.problem?.hasPrefix("Nothing") == true { s.site.load(u) } } } }
  }
  private func bar() {
    let w = bounds.width, lw = log.wanted.width; back.frame = NSRect(x: 8, y: 8, width: 26, height: 24); again.frame = NSRect(x: 34, y: 8, width: 26, height: 24); x.frame = NSRect(x: w - 34, y: 8, width: 26, height: 24); aim.frame = NSRect(x: w - 60, y: 8, width: 26, height: 24); log.frame = NSRect(x: w - 62 - max(26, lw), y: 8, width: max(26, lw), height: 24); fit.frame = NSRect(x: log.frame.minX - 26, y: 8, width: 26, height: 24)
    field.frame = NSRect(x: 76, y: 12, width: max(40, fit.frame.minX - 92), height: 18)
  }
  private func place() {
    let w = bounds.width, H = bounds.height; guard w > 0 else { return }; bar(); var top: CGFloat = 40
    if !asks.isEmpty { var bx: CGFloat = 12; for b in asks { let s = b.wanted; b.frame = NSRect(x: bx, y: top + 34, width: s.width, height: 28); bx += s.width + 4 }; top += 74 }
    let d: CGFloat = open ? min(200, H * 0.4) : 0; drawer.frame = NSRect(x: 0, y: H - d, width: w, height: d); lines.frame = NSRect(x: 0, y: 28, width: w, height: max(0, d - 28)); let c = wipe.wanted; wipe.frame = NSRect(x: w - c.width - 8, y: 3, width: c.width, height: 22)
    let labels = sights.contains { $0.card != nil } || sights.count > 1, box = NSRect(x: 0, y: top, width: w, height: max(0, H - top - d)); stage.frame = box; let gap: CGFloat = sights.count > 1 ? 8 : 0, each = (w - gap) / CGFloat(max(1, sights.count)); kids.forEach { $0.removeFromSuperview() }; kids = []
    for (i, s) in sights.enumerated() {
      s.room = NSRect(x: CGFloat(i) * (each + gap), y: labels ? 28 : 0, width: each, height: max(1, box.height - (labels ? 28 : 0))); s.strip = NSRect(x: s.room.minX, y: top, width: each, height: 28)
      if let n = size { let z = Browse.sizes[n], k = min(1, each / CGFloat(z.w)); s.frame = NSRect(x: s.room.minX + ((each - CGFloat(z.w) * k) / 2).rounded(), y: s.room.minY, width: (CGFloat(z.w) * k).rounded(), height: min(s.room.height, CGFloat(z.h) * k).rounded()); s.site.view.pageZoom = k } else { s.frame = s.room; s.site.view.pageZoom = 1 }; s.site.view.frame = s.frame
      if labels { let b = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close \(s.name)") { [weak self, weak s] in if let s { self?.drop(s) } }; b.frame = NSRect(x: s.strip.maxX - 30, y: s.strip.minY + 3, width: 22, height: 22); addSubview(b); kids.append(b) } }
    let r = retry.wanted; retry.frame = NSRect(x: (w - r.width) / 2, y: box.midY + 16, width: r.width, height: 28); words(); needsDisplay = true
  }
  private var kids: [Button] = []
  override func setFrameSize(_ n: NSSize) { let old = bounds.size; super.setFrameSize(n); if n != old { place() } }
  override func draw(_ d: NSRect) {
    let w = bounds.width; T.white(0.07).setFill(); NSRect(x: 66, y: 8, width: max(60, fit.frame.minX - 72), height: 24).round(6).fill()
    if let a = asked { T.draw(T.str("\(Address.place(a.0)) is not on this Mac. Open it in Irbis?", T.ui(), T.text), NSRect(x: 16, y: 46, width: w - 32, height: 20)) }
    for (i, s) in sights.enumerated() where s.strip.width > 0 && !kids.isEmpty { if sights.count > 1, i == front { T.white(0.06).setFill(); s.strip.fill(using: .sourceOver) }; T.draw(T.str(s.name, T.ui(12), i == front ? T.text : T.dim), NSRect(x: s.strip.minX + 12, y: s.strip.minY + 4, width: s.strip.width - 46, height: 20)) }
  }
  override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if !kids.isEmpty, let i = sights.firstIndex(where: { $0.strip.contains(p) }) { front = i; show() } }
  /// What stands in place of a page, and the head of the console.
  private func words() {
    let r = stage.bounds; var t: String?; if let s = sight { t = s.site.problem ?? (s.site.address == nil && !s.site.loading ? "Start your web server in the terminal, or type its address above." : nil) }
    stage.lines = t.map { [(T.str($0, T.ui(), T.dim, wrap: true, center: true), NSRect(x: 32, y: r.midY - 32, width: max(40, r.width - 64), height: 40))] } ?? []
    let empty = sight?.site.console.isEmpty != false; drawer.lines = open ? [(T.str(empty ? "Console, empty" : "Console", T.ui(12), T.dim), NSRect(x: 16, y: 4, width: 120, height: 20)), (T.str(memory, T.ui(12), T.dim), NSRect(x: 130, y: 4, width: max(0, bounds.width - 200), height: 20))] : []; wipe.isHidden = empty
  }
  var consoleOpen: Bool { open }; var memoryText: String { memory }
  /// Rows of the console you can see, for pointing.
  func errorRows() -> [(Item, NSRect)] { guard open, let s = sight else { return [] }; return lines.shown.compactMap { i in let r = lines.rect(i); guard r.minY >= -1, r.maxY <= lines.bounds.height + 1 else { return nil }; return (s.site.item(lines.lines[i]), lines.convert(r.insetBy(dx: 6, dy: 0), to: self)) } }
}
