import AppKit
import NoktoCore

/// Old conversations with your agents, found by any words you remember. Return goes on with one, in its own folder.
final class TalkSearch: Pane {
  private final class List: Rows {
    var hits: [Talks.Hit] = [], pick: (Int) -> Void = { _ in }, gone: [String: Bool] = [:]; override init() { super.init(); rowH = 54; clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    func missing(_ f: String) -> Bool { if let g = gone[f] { return g }; let g = !FileManager.default.fileExists(atPath: f); gone[f] = g; return g }
    static func place(_ f: String) -> String { f == Shell.den ? "Home folder" : (f as NSString).lastPathComponent }
    override func label(_ i: Int) -> String { hits.indices.contains(i) ? [hits[i].talk.title, Guest.tool(hits[i].talk.logo), Self.place(hits[i].talk.folder), Shell.ago(hits[i].talk.at)].joined(separator: ", ") : "" }
    override func open(_ i: Int) { pick(i) }
    override func back(_ i: Int, _ r: NSRect) { if i == over || i == cursor { (i == cursor ? T.white(0.1) : T.hover).setFill(); r.insetBy(dx: 8, dy: 0).round(7).fill() } }
    override func drawRow(_ i: Int, _ r: NSRect) {
      let h = hits[i], off = missing(h.talk.folder); (T.agent(h.talk.logo, 16) ?? T.icon("bot", T.dim))?.at(20, r.minY + 10); let when = T.str(Shell.ago(h.talk.at), T.ui(12), T.quiet), n = when.size().width.rounded(.up) + 1; T.draw(when, NSRect(x: r.maxX - 20 - n, y: r.minY + 7, width: n, height: 20))
      let t = T.str(h.talk.title, T.ui(), off ? T.dim : T.text), p = T.str(Self.place(h.talk.folder) + (off ? ", folder is gone" : ""), T.ui(12), T.dim), room = r.maxX - 20 - n - 16 - 46, pw = min(p.size().width.rounded(.up) + 1, room * 0.4), tw = min(t.size().width.rounded(.up) + 2, room - pw - 10)
      T.draw(t, NSRect(x: 46, y: r.minY + 7, width: tw, height: 20)); T.draw(p, NSRect(x: 46 + tw + 10, y: r.minY + 7, width: pw, height: 20))
      let you = h.mine ? "You: " : "", s = NSMutableAttributedString(attributedString: T.str(you + h.text, T.ui(12), T.quiet)); for m in h.marks { var r = NSRange(m, in: h.text); r.location += you.utf16.count; s.addAttribute(.foregroundColor, value: T.text, range: r) }; T.draw(s, NSRect(x: 46, y: r.minY + 27, width: r.maxX - 66, height: 20))
    }
  }
  private let input = Field("Search what you and your agents said", size: 15, label: "Search conversations"), list = List(), talks: Talks; private(set) var done = false; var close: () -> Void = {}, go: (Talks.Talk) -> Void = { _ in }
  init(_ t: Talks) {
    talks = t; super.init(); [input, list].forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Search conversations"); input.typed = { [weak self] in self?.find() }; list.pick = { [weak self] in self?.run($0) }
    input.key = { [unowned self] s, _ in switch s { case #selector(moveDown(_:)): list.step(1); case #selector(moveUp(_:)): list.step(-1); case #selector(insertNewline(_:)): run(list.cursor); case #selector(cancelOperation(_:)): close(); default: return false }; return true }
  }
  required init?(coder: NSCoder) { fatalError() }
  func begin(_ q: String) { input.stringValue = q; find(); input.focus(); if !q.isEmpty { input.currentEditor()?.selectedRange = NSRange(location: q.utf16.count, length: 0) }; talks.load { [weak self] end in DispatchQueue.main.async { guard let self, self.superview != nil else { return }; self.done = end; self.find(keep: true) } } }
  /// What is found while the rest is still being read comes in below your place in the list.
  private func find(keep: Bool = false) {
    let at = list.hits.indices.contains(list.cursor) ? list.hits[list.cursor].talk.id : nil; list.hits = talks.find(input.stringValue); let i = keep && list.cursor > 0 ? list.hits.firstIndex { $0.talk.id == at } : nil; if i == nil { list.scroll(to: 0) }
    list.count = list.hits.count; list.cursor = i ?? (list.hits.isEmpty ? -1 : 0); place(); list.needsDisplay = true; needsDisplay = true
  }
  private func run(_ i: Int) { guard list.hits.indices.contains(i) else { return }; let t = list.hits[i].talk; close(); go(t) }
  /// The driver reads these.
  var found: [(title: String, text: String)] { list.hits.map { ($0.talk.title, $0.text) } }
  private var box = NSRect.zero
  private var status: String { let p = talks.progress; return done ? p.found == 0 ? "No conversations on this Mac yet" : "\(p.found) conversation\(p.found == 1 ? "" : "s") on this Mac. Nothing is copied or sent." : p.of == 0 ? "Looking for conversations" : "Reading \(p.read) of \(p.of)" }
  private func place() {
    let w = min(760, bounds.width - 48), n = CGFloat(min(max(1, list.hits.count), 8)), h = min(bounds.height - 120, 53 + n * 54 + 16 + 34); box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: 72, width: w, height: h)
    input.frame = NSRect(x: box.minX + 46, y: box.minY + 16, width: w - 66, height: 21); list.frame = NSRect(x: box.minX, y: box.minY + 61, width: w, height: max(0, h - 69 - 34)); needsDisplay = true
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place() }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke(); T.icon("search", T.dim)?.at(box.minX + 20, box.minY + 18); T.border.setFill(); NSRect(x: box.minX + 1, y: box.minY + 52, width: box.width - 2, height: 1).fill(); NSRect(x: box.minX + 1, y: box.maxY - 35, width: box.width - 2, height: 1).fill()
    if list.hits.isEmpty { T.draw(T.str(done ? "Nothing found" : "", T.ui(), T.dim), NSRect(x: box.minX + 20, y: box.minY + 76, width: 300, height: 20)) }; T.draw(T.str(status, T.ui(12), T.quiet), NSRect(x: box.minX + 20, y: box.maxY - 28, width: box.width - 40, height: 20))
  }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { close() } }
}
extension Shell {
  func toggleTalks(_ q: String = "") {
    if talks != nil { return closeTalks() }; closeShip(); closePalette(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; let t = Talks(base.homes, skip: store.home), v = TalkSearch(t)
    v.frame = bounds; v.close = { [unowned self] in closeTalks() }; v.go = { [unowned self] in goOn($0) }; talks = v; search = t; addSubview(v); v.appear(); v.begin(q)
  }
  /// What was read is forgotten with it.
  func closeTalks() { guard let v = talks else { return }; v.removeFromSuperview(); talks = nil; search?.stop(); search = nil; focusTerm() }
  /// Goes on with a conversation in its folder. One that is open in a terminal already comes to the front instead.
  func goOn(_ t: Talks.Talk) {
    for s in base.shells { if let id = s.deck.holds(t.id) { if s !== self { base.show(s) }; if let p = s.deck.room(id) { if s.home || p != s.deck.front { s.turn(to: p) }; s.deck.visit(id) }; return } }
    if let q = base.quick.deck, let id = q.holds(t.id) { base.quick.show(); q.visit(id); return }
    var d: ObjCBool = false; guard FileManager.default.fileExists(atPath: t.folder, isDirectory: &d), d.boolValue else { return say("Its folder is gone: \((t.folder as NSString).abbreviatingWithTildeInPath)", bad: true) }; guard let c = t.command else { return }
    if t.folder == Self.den { if home || deck.front != Self.den { terminal() } } else { open(t.folder) }
    // Another window may have that project, and is in front now.
    guard let s = base.front, !s.home, !s.deck.front.isEmpty else { return }; s.deck.begin(c, in: t.folder)
  }
}
