import AppKit
import IrbisCore

/// What finished, failed or needs you since you last looked. Comes once when you are back, and goes with a click.
final class Recap: Pane {
  struct Row { var card: String?, link: String?, tone: NSColor, name: String, place: String, word: String, rank: Int
    init(card c: String? = nil, link l: String? = nil, tone t: NSColor, name n: String, place p: String, word w: String, rank r: Int) { card = c; link = l; tone = t; name = n; place = p; word = w; rank = r } }
  static let wide: CGFloat = 460, most = 6; let rows: [Row], gone: Double; private var buttons: [Line] = []
  var close: () -> Void = {}, open: (Row) -> Void = { _ in }
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close") { [weak self] in self?.close() }
  private final class Line: Button {
    let r: Row; init(_ r: Row, _ g: @escaping () -> Void) { self.r = r; super.init(r.name, .row, go: g); setAccessibilityLabel("\(r.name), \(r.place), \(r.word)") }; required init?(coder: NSCoder) { fatalError() }
    override func draw(_ d: NSRect) {
      if over || down || window?.firstResponder === self { T.hover.setFill(); bounds.round(8).fill() }; r.tone.setFill(); NSBezierPath(ovalIn: NSRect(x: 12, y: 15, width: 6, height: 6)).fill(); let w = T.str(r.word, T.ui(12), r.tone == T.gray ? T.dim : r.tone), ww = min(180, w.size().width.rounded(.up) + 1), p = T.str(r.place, T.ui(12), T.dim), pw = min(110, p.size().width.rounded(.up) + 1), t = T.str(r.name, T.ui(), T.text), tw = min(t.size().width.rounded(.up) + 1, bounds.width - 28 - ww - pw - 36)
      T.draw(t, NSRect(x: 28, y: 8, width: tw, height: 20)); T.draw(p, NSRect(x: 28 + tw + 12, y: 8, width: pw, height: 20)); T.draw(w, NSRect(x: bounds.width - 12 - ww, y: 8, width: ww, height: 20))
    }
  }
  init(_ l: [Row], gone g: Double) {
    rows = l; gone = g; super.init(); fill = T.float; layer?.cornerRadius = 12; layer?.borderWidth = 1; layer?.borderColor = T.line.cgColor; addSubview(x); buttons = l.prefix(Self.most).map { r in Line(r) { [weak self] in self?.open(r) } }; buttons.forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("While you were away")
  }
  required init?(coder: NSCoder) { fatalError() }
  var high: CGFloat { 66 + CGFloat(buttons.count) * 36 + (rows.count > Self.most ? 26 : 0) + 8 }
  /// "2 finished, 1 needs you"
  var sum: String {
    let n = { (k: Int) in self.rows.filter { $0.rank == k }.count }, a = n(0), f = n(1), d = rows.count - a - f; return [a == 0 ? nil : a == 1 ? "1 needs you" : "\(a) need you", f == 0 ? nil : "\(f) failed", d == 0 ? nil : "\(d) finished"].compactMap { $0 }.joined(separator: ", ")
  }
  static func span(_ s: Double) -> String { let m = Int(s / 60); return m < 60 ? "\(m) minutes" : m < 120 ? "1 hour" : m < 48 * 60 ? "\(m / 60) hours" : "\(m / 1440) days" }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); x.frame = NSRect(x: s.width - 38, y: 12, width: 26, height: 24); for (i, b) in buttons.enumerated() { b.frame = NSRect(x: 8, y: 62 + CGFloat(i) * 36, width: s.width - 16, height: 36) } }
  override func draw(_ d: NSRect) {
    super.draw(d); T.draw(T.str("While you were away", T.ui(15, medium: true), T.text), NSRect(x: 20, y: 13, width: 300, height: 22)); T.draw(T.str("\(sum)   \(Self.span(gone))", T.ui(12), T.dim), NSRect(x: 20, y: 36, width: bounds.width - 60, height: 18))
    if rows.count > Self.most { T.draw(T.str("and \(rows.count - Self.most) more in the lists", T.ui(12), T.dim), NSRect(x: 20, y: 64 + CGFloat(Self.most) * 36, width: 300, height: 18)) }
  }
  override func mouseDown(with e: NSEvent) {}
  var state: [String: Any] { ["sum": sum, "span": Self.span(gone), "rows": rows.map { "\($0.name) | \($0.place) | \($0.word)" }] }
}
extension Base {
  /// Shorter than this is no absence worth a word.
  static let absent = 600.0
  /// You are in another app, or the Mac sleeps or is locked.
  func leaves() { if left == nil { left = Date().timeIntervalSince1970; heard = []; before = Set(manager.seen.filter { $0.group == .needsYou }.map(\.id)) } }
  func returns() {
    guard let at = left else { return }; left = nil; let now = Date().timeIntervalSince1970, l = missed(since: at); heard = []; guard now - at >= Self.absent, !l.isEmpty, let s = front, !s.closed else { return }; s.recap(l, gone: now - at)
  }
  /// How things stand now, not every step on the way.
  func missed(since at: Double) -> [Recap.Row] {
    var seen = Set<String>(), l: [Recap.Row] = manager.seen.compactMap { c -> Recap.Row? in
      if let r = c.race { guard manager.racers(c.id).allSatisfy(\.over), c.state == .done || c.state == .failed, seen.insert(r).inserted else { return nil } }
      let place = Shell.called(c.project); switch c.state {
      case .needsMe: return before.contains(c.id) || c.trying ? nil : .init(card: c.id, tone: T.yellow, name: c.name, place: place, word: c.forked ? c.look.1 : "Needs you", rank: 0)
      case .failed: return (c.doneAt ?? 0) > at ? .init(card: c.id, tone: T.red, name: c.name, place: place, word: "Failed", rank: 1) : nil
      case .done: return (c.doneAt ?? 0) > at ? .init(card: c.id, tone: c.look.0, name: c.name, place: place, word: c.race == nil ? c.look.1 : "Race is over", rank: 2) : nil
      default: return nil } }
    // The last word about each pull request.
    for (link, n) in heard.reversed() where seen.insert(link).inserted { let p = following.pulls.first { $0.link == link }; l.append(.init(card: nil, link: link, tone: n.kind == .failed ? T.red : n.kind == .needsMe ? T.yellow : T.green, name: p?.title ?? n.body, place: p.map { "#\($0.number)" } ?? "", word: n.kind == .failed ? "Checks failed" : n.kind == .needsMe ? "Needs you" : n.title.hasSuffix("green") ? "Green" : n.title.hasSuffix("merged") ? "Merged" : n.title.hasSuffix("closed") ? "Closed" : "Pushed", rank: n.kind == .failed ? 1 : n.kind == .needsMe ? 0 : 2)) }
    return l.sorted { $0.rank < $1.rank }
  }
}
extension Shell {
  func recap(_ l: [Recap.Row], gone: Double) {
    closeRecap(); let v = Recap(l, gone: gone); recapped = v; v.close = { [unowned self] in closeRecap() }
    v.open = { [unowned self] r in closeRecap(); if let c = r.card { base.find(c) } else if let k = r.link { if let h = base.following.pulls.first(where: { $0.link == k }).flatMap(base.following.home), let s = base.has(Remote.home(h.dir)) { base.show(s); if s.home || s.workplace?.path != h.dir { s.open(h.dir) }; s.see(pull: k) } else { deck.outside(k) } } }
    addSubview(v); placeRecap(); v.appear(scale: true); NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "While you were away: \(v.sum)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  func closeRecap() { recapped?.removeFromSuperview(); recapped = nil }
  func placeRecap() { if let v = recapped { let w = min(Recap.wide, bounds.width - 32); v.frame = NSRect(x: ((bounds.width - w) / 2).rounded(), y: 48, width: w, height: v.high) } }
}
