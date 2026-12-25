import AppKit
import CueCore

/// Takes the place of the terminal while a file, change or log is open.
final class Viewer: Pane {
  enum What: Equatable { case file(String), change(String), diff(String), log(String), check(String), proof(String); var card: String? { switch self { case .diff(let c), .log(let c), .check(let c), .proof(let c): return c; default: return nil } } }
  struct Line { var text: String, number: Int? = nil, mark = "", color: NSColor, fill = false, head = false }
  final class Body: Rows {
    var lines: [Line] = [] { didSet { flow(); picked = nil } }; private var parts: [(line: Int, from: Int, to: Int)] = [], cols = 0, picked: ClosedRange<Int>?, start = 0, chars: [[Character]] = []; var gutter: CGFloat = 68; private let w = ("0" as NSString).size(withAttributes: [.font: T.mono()]).width
    override var clickable: Bool { false }; override var acceptsFirstResponder: Bool { true }
    /// Long lines are cut into rows of equal width, so any row can be found without measuring text.
    private func flow() { cols = max(10, Int((bounds.width - gutter - 16) / w)); parts = []; chars = lines.map { Array($0.text.replacingOccurrences(of: "\t", with: "    ")) }; for (i, c) in chars.enumerated() { var a = 0; repeat { let b = min(c.count, a + cols); parts.append((i, a, b)); a = b } while a < c.count }; count = parts.count }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if max(10, Int((n.width - gutter - 16) / w)) != cols, !lines.isEmpty { flow() } }
    override func label(_ i: Int) -> String { let p = parts[i]; return String(chars[p.line][p.from..<p.to]) }
    override func drawRow(_ i: Int, _ r: NSRect) {
      let p = parts[i], l = lines[p.line]; if picked?.contains(i) == true { T.rgb(0x3A4A66).setFill(); r.fill() } else if l.fill { T.white(0.05).setFill(); r.fill(using: .sourceOver) }
      if p.from == 0 { if let n = l.number { let s = T.str("\(n)", T.mono(), T.quiet, line: 18), x = s.size().width; T.draw(s, NSRect(x: 40 - x, y: r.minY, width: x + 2, height: 18)) }; if !l.mark.isEmpty { T.draw(T.str(l.mark, T.mono(), l.mark == "+" ? T.green : T.red, line: 18), NSRect(x: 52, y: r.minY, width: 14, height: 18)) } }
      T.draw(T.str(label(i), l.head ? T.ui(13, medium: true) : T.mono(), l.color, line: 18), NSRect(x: l.head ? 16 : gutter, y: r.minY, width: r.width - (l.head ? 32 : gutter), height: 18))
    }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); picked = nil; start = row(e); needsDisplay = true }
    override func mouseDragged(with e: NSEvent) { let i = row(e); guard i >= 0, start >= 0 else { return }; picked = min(i, start)...max(i, start); needsDisplay = true }
    @objc func copy(_ s: Any?) { guard let p = picked else { return }; var out = "", last = -1; for i in p { if parts[i].line != last, last >= 0 { out += "\n" }; out += label(i); last = parts[i].line }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(out, forType: .string) }
    @objc override func selectAll(_ s: Any?) { if count > 0 { picked = 0...(count - 1); needsDisplay = true } }
    var leave: () -> Void = {}
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 53: leave(); case 125: scroll(to: offset + rowH * 3); case 126: scroll(to: offset - rowH * 3); case 121, 49: scroll(to: offset + bounds.height - 36); case 116: scroll(to: offset - bounds.height + 36); case 115: scroll(to: 0); case 119: toEnd(); default: super.keyDown(with: e) } }
  }
  let body = Body(); private(set) var what: What?; private var word = "", title = "", note = "Loading", turn = 0, reading = false, again = false; var close: () -> Void = {}
  private lazy var x = Button("", .ghost, picture: T.icon("close", 14, T.dim), label: "Close") { [weak self] in self?.close() }
  private let store: Store; init(_ s: Store) { store = s; super.init(); body.rowH = 18; body.bottom = 12; addSubview(body); addSubview(x); body.leave = { [weak self] in self?.close() } }
  required init?(coder: NSCoder) { fatalError() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); body.frame = NSRect(x: 0, y: 40, width: n.width, height: max(0, n.height - 40)); x.frame = NSRect(x: n.width - 32, y: 6, width: 24, height: 24); needsDisplay = true }
  override func draw(_ d: NSRect) {
    let a = T.str(word, T.ui(), T.dim), w = a.size().width.rounded(.up) + 1; T.draw(a, NSRect(x: 16, y: 8, width: w, height: 20)); T.draw(T.str(title, T.ui(), T.text), NSRect(x: 28 + w, y: 8, width: max(0, bounds.width - w - 72), height: 20)); T.border.setFill(); NSRect(x: 0, y: 35, width: bounds.width, height: 1).fill(using: .sourceOver)
    if !note.isEmpty { T.draw(T.str(note, T.ui(), T.dim, center: true), NSRect(x: 16, y: bounds.midY - 10, width: bounds.width - 32, height: 20)) }
  }
  private func put(_ l: [Line], _ empty: String) { note = l.isEmpty ? empty : ""; body.lines = l; needsDisplay = true }
  private static func numbered(_ s: String) -> [Line] { var l = s.components(separatedBy: "\n"); if l.last == "" { l.removeLast() }; return l.enumerated().map { Line(text: $1, number: $0 + 1, color: T.text) } }
  private static func diff(_ d: String) -> [Line] { DiffRow.rows(d).map { r in switch r.kind { case .file: return Line(text: r.text, color: T.text, head: true); case .hunk: return Line(text: r.text, color: T.quiet); case .add: return Line(text: r.text, number: r.number, mark: "+", color: T.text, fill: true); case .del: return Line(text: r.text, number: r.number, mark: "−", color: T.rgb(0x9A9A9A)); case .same: return Line(text: r.text, number: r.number, color: T.text) } } }
  func show(_ w: What, _ p: Project?, _ c: Card?) {
    let same = w == what; what = w; turn += 1; let t = turn; if !same { note = "Loading"; body.lines = []; body.scroll(to: 0) }; body.gutter = 68; store.watchLog(nil)
    func read(_ empty: String, _ f: @escaping () throws -> (String, String?), _ make: @escaping (String) -> [Line]) { DispatchQueue.global(qos: .userInitiated).async { let r = Result { try f() }; let l = (try? r.get()).map { $0.1 == nil ? make($0.0) : [] }; DispatchQueue.main.async { guard self.turn == t else { return }; switch r { case .success(let v): self.put(l ?? [], v.1 ?? empty); case .failure(let e): self.put([], "\(e)") } } } }
    let part = { (n: String, r: RunFacts?) in r.map { "\(n), exit code \($0.exitCode)\n\n\($0.output.isEmpty ? "It printed nothing." : $0.output)" } }
    switch w {
    case .file(let f): word = "File"; title = f; read("This file is empty.", { try p?.read(f) ?? ("", nil) }, Self.numbered)
    case .change(let f): word = "Change"; title = f; read("No difference to show.", { (try p?.diff(f) ?? "", nil) }, Self.diff)
    case .diff(let id): word = "Change"; title = c?.request ?? ""; let f = store.folder(id) + "/change.diff"; read("No changes were made.", { (FileManager.default.contents(atPath: f).map { String(decoding: $0, as: UTF8.self) } ?? "", nil) }, Self.diff)
    case .check: word = "Check"; title = c?.checks.command ?? ""; put(Self.numbered(c?.checks.output ?? ""), "The check printed nothing.")
    case .proof: word = "Proof"; title = c?.proof?.command ?? ""; put(Self.numbered([part("Before", c?.proof?.before), part("After", c?.proof?.after)].compactMap { $0 }.joined(separator: "\n\n\n")), "Nothing ran yet.")
    case .log(let id): word = "Log"; title = c?.request ?? ""; body.gutter = 16; log(id, first: true); store.watchLog(id) { [weak self] in self?.log(id, first: false) } }
    needsDisplay = true; setAccessibilityLabel("\(word): \(title)")
  }
  /// Read from disk only while it is open, at most a few times a second.
  private func log(_ id: String, first: Bool) {
    if reading { again = true; return }; reading = true; let t = turn, s = store, low = first || body.atEnd
    DispatchQueue.global(qos: .userInitiated).async { let l = s.readLog(id).flatMap { e -> [Line] in let c = e.kind == .error ? T.red : e.kind == .output || e.kind == .info ? T.dim : T.text; return ((e.kind == .you ? "You: " : "") + e.text).components(separatedBy: "\n").map { Line(text: $0, number: nil, color: c) } }
      DispatchQueue.main.asyncAfter(deadline: .now() + (first ? 0 : 0.2)) { self.reading = false; guard self.turn == t else { if case .log(let n)? = self.what { self.log(n, first: true) }; return }; self.put(l, "Nothing logged yet."); if low { self.body.toEnd() }; if self.again { self.again = false; self.log(id, first: false) } } }
  }
  func stop() { what = nil; turn += 1; store.watchLog(nil); body.lines = [] }
}
