import AppKit
import CueCore

final class Tree: Rows {
  private(set) var rows: [(e: Entry, depth: Int)] = []; private var open: Set<String> = [], codes: [String: String] = [:]
  weak var project: Project?; var show: (String) -> Void = { _ in }; private(set) var problem: String?
  func reset(_ p: Project) { project = p; open = []; load(); scroll(to: 0) }
  func load() {
    guard let p = project else { return }; codes = Dictionary(p.status.map { ($0.path, $0.code) }, uniquingKeysWith: { a, _ in a }); var out: [(Entry, Int)] = []
    func go(_ d: String, _ n: Int) throws { for e in try p.list(d) { out.append((e, n)); if e.dir, open.contains(e.path) { do { try go(e.path, n + 1) } catch { open.remove(e.path) } } } }
    do { try go("", 0); problem = out.isEmpty ? "This folder is empty." : nil } catch { problem = "\(error)" }; rows = out; count = out.count; needsDisplay = true
  }
  override func label(_ i: Int) -> String { let e = rows[i].e; return "\(e.name), \(e.dir ? open.contains(e.path) ? "open folder" : "folder" : "file")" + (codes[e.path].map { ", git status \($0)" } ?? "") }
  override func open(_ i: Int) { let e = rows[i].e; if !e.dir { return show(e.path) }; if open.remove(e.path) == nil { open.insert(e.path) }; load() }
  override func draw(_ d: NSRect) { super.draw(d); if let problem { T.draw(T.str(problem, T.ui(), T.dim, wrap: true), NSRect(x: 16, y: 0, width: bounds.width - 32, height: 100)) } }
  override func drawRow(_ i: Int, _ r: NSRect) {
    let (e, n) = rows[i], x = 16 + CGFloat(n) * 12, code = codes[e.path]; T.icon(e.dir ? open.contains(e.path) ? "down" : "chevron" : "file", 12, T.dim)?.at(x, r.minY + 7)
    T.draw(T.str(e.name, T.ui(), T.text), NSRect(x: x + 20, y: r.minY + 3, width: r.width - x - 20 - (code == nil ? 12 : 34), height: 20)); if let code { T.draw(T.str(code, T.mono(11), T.dim, center: true), NSRect(x: r.width - 30, y: r.minY + 3, width: 18, height: 20)) }
  }
}
final class Changes: Rows {
  var list: [(code: String, path: String)] = [] { didSet { count = min(300, list.count); needsDisplay = true } }; var show: (String) -> Void = { _ in }
  override func label(_ i: Int) -> String { "\(list[i].path), git status \(list[i].code)" }
  override func open(_ i: Int) { if !list[i].path.hasSuffix("/") { show(list[i].path) } }
  override func drawRow(_ i: Int, _ r: NSRect) { T.draw(T.str(list[i].code, T.mono(11), T.dim, center: true), NSRect(x: 14, y: r.minY + 3, width: 18, height: 20)); T.draw(T.str(list[i].path, T.ui(), T.text), NSRect(x: 40, y: r.minY + 3, width: r.width - 52, height: 20)) }
}
final class Sidebar: Pane {
  let tree = Tree(), changes = Changes(); private var project: Project?; private lazy var setUp = Button("Set up git here") { [weak self] in self?.askGit() }; var toast: (String, Bool) -> Void = { _, _ in }
  private static let why = T.str("Agents need a git repository, so your files stay safe while they work.", T.ui(), T.dim, wrap: true)
  override init() { super.init(); fill = T.panel; [tree, changes, setUp].forEach(addSubview); setUp.isHidden = true; changes.bottom = 8; tree.bottom = 8; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Files") }
  required init?(coder: NSCoder) { fatalError() }
  func open(_ p: Project) { project = p; tree.reset(p); refresh() }
  func refresh() { guard let p = project else { return }; tree.load(); changes.list = p.status; setUp.isHidden = !(p.ready && p.git == nil); place(); needsDisplay = true }
  private func askGit() { guard let p = project else { return }; setUp.enabled = false; DispatchQueue.global().async { let r = Result { try p.setUpGit() }; DispatchQueue.main.async { self.setUp.enabled = true; if case .failure(let e) = r { self.toast("\(e)", true) }; p.refresh() } } }
  private var top: CGFloat = 0
  private func place() {
    let w = bounds.width - 1, H = bounds.height; let need: CGFloat = !(project?.ready ?? false) ? 36 : project?.git == nil ? 36 + 60 + 12 + 28 + 16 : changes.count == 0 ? 72 : 36 + CGFloat(changes.count) * 26 + 8
    let h = min(need, max(130, H * 0.4)); top = H - h; tree.frame = NSRect(x: 0, y: 36, width: w, height: max(0, top - 36)); changes.frame = NSRect(x: 0, y: top + 36, width: w, height: max(0, h - 36)); changes.isHidden = changes.count == 0; let s = setUp.wanted; setUp.frame = NSRect(x: 6, y: top + 36 + 72, width: s.width, height: s.height)
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place(); needsDisplay = true }
  override func draw(_ d: NSRect) {
    let w = bounds.width; T.border.setFill(); NSRect(x: w - 1, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver); T.draw(T.str("Files", T.ui(12), T.dim), NSRect(x: 16, y: 8, width: 100, height: 20)); guard let p = project, p.ready else { return }
    T.border.setFill(); NSRect(x: 0, y: top, width: w - 1, height: 1).fill(using: .sourceOver); T.draw(T.str("Changes", T.ui(12), T.dim), NSRect(x: 16, y: top + 8, width: 100, height: 20))
    if p.git == nil { T.draw(Self.why, NSRect(x: 16, y: top + 36, width: w - 32, height: 64)); return }
    if p.status.isEmpty { T.draw(T.str("No changes", T.ui(), T.dim), NSRect(x: 16, y: top + 36, width: w - 32, height: 20)) } else { let n = T.str("\(p.status.count)", T.ui(12), T.dim), s = n.size().width; T.draw(n, NSRect(x: w - 14 - s, y: top + 8, width: s + 2, height: 20)) }
  }
}

/// Name, branch and what the agents are doing. Also the handle that moves the window.
final class TopBar: Pane {
  private let name: Button; var openProject: () -> Void = {}; private var branch = "", counts = "", inset: CGFloat = 88
  override init() { var f: () -> Void = {}; name = Button("", .ghost) { f() }; super.init(); f = { [weak self] in self?.openProject() }; name.color = T.text; name.toolTip = "Open a project ⌘O"; addSubview(name); name.isHidden = true }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ p: Project?, _ cards: [Card], full: Bool) {
    let n = { (s: [Card.State]) in cards.filter { s.contains($0.state) }.count }, me = n([.needsMe]); inset = full ? 12 : 84
    let c = [(n([.working]), "working"), (me, me == 1 ? "needs you" : "need you"), (n([.queued]), "queued"), (n([.done, .failed]), "to review")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    var b = ""; if let g = p?.git { b = g.detached ? "detached at \(g.branch ?? "a commit")" : g.branch ?? ""; if let o = g.operation { b += ", \(o) in progress" } }
    if c == counts, b == branch, name.title == p?.name ?? "" { return }; counts = c; branch = b; name.title = p?.name ?? ""; name.isHidden = p == nil; place(); needsDisplay = true
  }
  func inset(_ full: Bool) { inset = full ? 12 : 84; place(); needsDisplay = true }
  private static let mark: CGFloat = 34
  private func place() { let s = name.wanted; name.frame = NSRect(x: inset + Self.mark + 16, y: 8, width: min(s.width, 260), height: 24) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place(); needsDisplay = true }
  override func draw(_ d: NSRect) {
    let c = T.str(counts, T.ui(), T.dim), cw = counts.isEmpty ? 0 : c.size().width.rounded(.up) + 1, x = name.isHidden ? inset + 8 : name.frame.maxX + 8
    T.border.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill(using: .sourceOver); // The welcome screen has its own, larger wordmark.
    if !name.isHidden { T.wordmark(Self.mark)?.at(inset + 8, 20 - Self.mark / 2); T.draw(T.str(branch, T.ui(), T.dim), NSRect(x: x, y: 10, width: max(0, bounds.width - x - cw - 32), height: 20)) }
    if cw > 0 { T.draw(c, NSRect(x: bounds.width - 16 - cw, y: 10, width: cw, height: 20)) }
  }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: e) } }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }; override func accessibilityLabel() -> String? { counts.isEmpty ? "No agents running" : counts }; override func isAccessibilityElement() -> Bool { true }
}
