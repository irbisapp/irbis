import AppKit
import NoktoCore

/// The chat with one agent, the same as on your phone. What you write works like Redirect, and waits when the agent is busy.
final class Talk: Pane {
  private final class Doc: Pane {
    var lines: [(NSAttributedString, NSRect)] = [], boxes: [(NSRect, NSColor)] = [], pics: [(NSImage, NSPoint)] = [], links: [NSRect] = [], go: () -> Void = {}
    override func draw(_ d: NSRect) { for (r, c) in boxes where r.intersects(d) { c.setFill(); r.round(min(14, r.height / 2)).fill() }; for (i, p) in pics { i.at(p.x, p.y) }; for (s, r) in lines where r.intersects(d) { T.draw(s, r) } }
    override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if links.contains(where: { $0.contains(p) }) { go() } }
    override func resetCursorRects() { links.forEach { addCursorRect($0, cursor: .pointingHand) } }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { lines.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews }
  }
  private let scroll = NSScrollView(), doc = Doc(), box = Pane(), field = Field("Message", label: "Message to this agent"), send: Button; private var card: Card?, chat: [ChatLine] = [], held: Button?
  var post: (String) -> Void = { _ in }, now: () -> Void = {}
  var result: () -> Void = {} { didSet { doc.go = result } }
  /// The driver reads these.
  var words: [String] { doc.lines.map(\.0.string) }
  override init() {
    var go: () -> Void = {}; send = Button("", .ghost, picture: T.icon("corner-down-left", T.dim), label: "Send") { go() }; super.init(); go = { [weak self] in self?.submit() }
    scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = doc; scroll.setAccessibilityLabel("Chat"); [scroll, box, field, send].forEach(addSubview); box.fill = T.white(0.07); box.layer?.cornerRadius = 8
    field.key = { [weak self] s, _ in guard let self, s == #selector(self.insertNewline(_:)) else { return false }; self.submit(); return true }
  }
  required init?(coder: NSCoder) { fatalError() }
  private func submit() { let t = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; field.stringValue = ""; post(t) }
  func focus() { if !field.isHidden { field.focus() } }
  func show(_ c: Card, _ l: [ChatLine]) { let new = c.id != card?.id; if new { field.stringValue = "" }; guard new || c != card || l != chat else { return }; let low = new || scroll.contentView.bounds.maxY >= doc.frame.height - 40; card = c; chat = l; lay(); if low { doc.scroll(NSPoint(x: 0, y: max(0, doc.frame.height - scroll.contentView.bounds.height))) } }
  override func setFrameSize(_ n: NSSize) { let w = bounds.width; super.setFrameSize(n); let on = card.map { ![.kept, .tossed].contains($0.state) } ?? true, f: CGFloat = on ? 52 : 0; for v in [box, field, send] { v.isHidden = !on }; box.frame = NSRect(x: 12, y: n.height - 44, width: n.width - 24, height: 34); field.frame = NSRect(x: 22, y: n.height - 36, width: max(0, n.width - 76), height: 18); send.frame = NSRect(x: n.width - 44, y: n.height - 40, width: 28, height: 26); scroll.frame = NSRect(x: 0, y: 0, width: n.width, height: max(0, n.height - f)); if n.width != w { lay() } }
  private func lay() {
    guard let c = card, bounds.width > 60 else { return }; doc.lines = []; doc.boxes = []; doc.pics = []; doc.links = []; held?.removeFromSuperview(); held = nil; let W = bounds.width, L: CGFloat = 16; var y: CGFloat = 12
    func put(_ s: NSAttributedString, x: CGFloat, _ z: NSSize) { doc.lines.append((s, NSRect(x: x, y: y, width: z.width + 1, height: z.height))) }
    func mine(_ s: String) { let t = T.str(s, T.ui(11), T.quiet, line: 16), z = T.size(t, W); y -= 5; put(t, x: W - L - z.width - 1, z); y += 26 }
    func link(_ icon: String, _ tone: NSColor, _ a: String, _ b: String) { let r = NSRect(x: L, y: y, width: W - 2 * L, height: 44); doc.boxes.append((r, T.white(0.05))); doc.links.append(r); if let i = T.icon(icon, tone) { doc.pics.append((i, NSPoint(x: L + 12, y: y + 14))) }; doc.lines.append((T.str(a, T.ui(13, medium: true), T.text), NSRect(x: L + 40, y: y + 4, width: r.width - 52, height: 18))); doc.lines.append((T.str(b, T.ui(12), T.dim, line: 16), NSRect(x: L + 40, y: y + 23, width: r.width - 52, height: 16))); y += 52 }
    let last = chat.lastIndex { $0.kind == .you && $0.mail == .sent }
    for (n, l) in chat.enumerated() {
      switch l.kind {
      case .you:
        let wait = l.mail != .sent, t = T.str(l.text, T.ui(), wait ? T.text : T.paper, wrap: true), z = T.size(t, W * 0.78 - 24); y += 2; doc.boxes.append((NSRect(x: W - L - z.width - 25, y: y, width: z.width + 25, height: z.height + 14), wait ? T.pair(0x333333, 0xDADADA) : T.pair(0xEDEDED, 0x1F1F1F))); y += 7; put(t, x: W - L - z.width - 12, z); y += z.height + 15
        if l.mail == .queued { mine(c.state == .queued ? "Queued, starts when there is a free place" : "Queued, goes out when this run ends") } else if n == last { mine("Sent") }
      case .agent: let t = Head.rich(l.text), z = T.size(t, W - 2 * L - 24); put(t, x: L, z); y += z.height + 10
      case .note, .bad: let t = T.str(l.text, T.ui(12), l.kind == .bad ? T.red : T.quiet, line: 17, wrap: true), z = T.size(t, W - 2 * L); put(t, x: L, z); y += z.height + 10 }
    }
    if chat.contains(where: { $0.mail == .held }) { mine("Held, because the agent stopped"); let b = Button("Send now") { [weak self] in self?.now() }; let s = b.wanted; b.frame = NSRect(x: W - L - s.width, y: y - 6, width: s.width, height: 28); doc.addSubview(b); held = b; y += 32 }
    if c.state == .needsMe { link("circle-question-mark", T.yellow, c.look.1, c.ask?.questions.first?.question ?? c.ask?.command ?? "") } else if ![.working, .queued].contains(c.state) {
      if let p = c.proof, p.state != .waiting { link(p.state == .fixed ? "check" : "circle-question-mark", p.state == .fixed ? T.green : T.orange, p.state == .fixed ? "Fixed" : p.state == .partly ? "Partly fixed" : p.state == .broken ? "Still broken" : "Not proven", p.state == .fixed ? "\(p.command) failed before, passes now" : p.note ?? p.command) }
      if !c.files.isEmpty, c.kind != .explain { link("file", T.dim, c.files.count == 1 ? "1 file" : "\(c.files.count) files", "+\(c.files.reduce(0) { $0 + $1.additions })  −\(c.files.reduce(0) { $0 + $1.deletions })") }
    }
    if c.state == .working { let t = T.str(c.action ?? "Working", T.ui(12), T.blue, line: 17), z = T.size(t, W - 2 * L); put(t, x: L, z); y += 26 }
    doc.frame = NSRect(x: 0, y: 0, width: W, height: y + 8); doc.needsDisplay = true; window?.invalidateCursorRects(for: doc)
  }
}
