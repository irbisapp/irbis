import AppKit
import IrbisCore

/// Everything Irbis can do, your agents, files, projects and settings, found by a few letters.
final class Palette: Pane {
  struct Entry { var title: String, detail = "", keys: [String] = [], icon: String? = nil, picture: NSImage? = nil, file = false, go: () -> Void }
  private final class List: Rows {
    var all: [Entry] = [], pick: (Int) -> Void = { _ in }; override init() { super.init(); rowH = 36; clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    override func label(_ i: Int) -> String { all.indices.contains(i) ? [all[i].title, all[i].detail].filter { !$0.isEmpty }.joined(separator: ", ") : "" }
    override func open(_ i: Int) { pick(i) }
    override func back(_ i: Int, _ r: NSRect) { if i == over || i == cursor { (i == cursor ? T.white(0.1) : T.hover).setFill(); r.insetBy(dx: 8, dy: 0).round(7).fill() } }
    override func drawRow(_ i: Int, _ r: NSRect) {
      let e = all[i]; (e.picture ?? e.icon.flatMap { T.icon($0, T.dim) })?.at(20, r.minY + 10); var x = r.maxX - 20
      for k in e.keys.reversed() { let w = Keys.width(k); x -= w; Keys.cap(k, NSRect(x: x, y: r.minY + 7, width: w, height: 22)); x -= 4 }
      let t = T.str(e.title, T.ui(), T.text), w = min(t.size().width.rounded(.up) + 2, x - 56); T.draw(t, NSRect(x: 46, y: r.minY + 8, width: w, height: 20)); if !e.detail.isEmpty, x - 58 - w > 30 { T.draw(T.str(e.detail, T.ui(12), T.dim), NSRect(x: 54 + w, y: r.minY + 8, width: x - 62 - w, height: 20)) }
    }
  }
  private let input: Field, list = List(), fixed: [Entry]; private var files: [String] = [], openFile: (String) -> Void; /// Below everything else: the same words in your old conversations.
    private let last: (String) -> Entry; var close: () -> Void = {}
  /// `load` runs away from the main thread. The file names live only as long as the palette.
  init(_ e: [Entry], hint: String = "Search commands, agents, files and settings", load: @escaping () -> [String], last l: @escaping (String) -> Entry, open o: @escaping (String) -> Void) {
    input = Field(hint, size: 15, label: hint); last = l; fixed = e; openFile = o; super.init(); [input, list].forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Command palette"); input.typed = { [weak self] in self?.find() }; list.pick = { [weak self] in self?.run($0) }
    input.key = { [unowned self] s, _ in switch s { case #selector(moveDown(_:)): list.step(1); case #selector(moveUp(_:)): list.step(-1); case #selector(insertNewline(_:)): run(list.cursor); case #selector(cancelOperation(_:)): close(); default: return false }; return true }
    DispatchQueue.global(qos: .userInitiated).async { let f = load(); DispatchQueue.main.async { [weak self] in guard let self else { return }; self.files = f; if !self.input.stringValue.isEmpty { self.find() } } }
  }
  required init?(coder: NSCoder) { fatalError() }
  func begin() { find(); input.focus() }
  private func find() {
    let q = Fuzzy(input.stringValue); if q.empty { list.all = fixed } else {
      var hits: [(Int, Int, Entry)] = []; for (i, e) in fixed.enumerated() { if let s = q.score(e.title) ?? q.score(e.title + " " + e.detail).map({ $0 - 40 }) { hits.append((s + 15, i, e)) } }
      // Only the best names become rows, however many files there are.
      var names: [(Int, Int)] = []; for (i, f) in files.enumerated() { if let s = q.score(f) { names.append((s, i)) } }; names.sort { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
      for (s, i) in names.prefix(50) { let f = files[i], dir = (f as NSString).deletingLastPathComponent; hits.append((s, fixed.count + i, Entry(title: (f as NSString).lastPathComponent, detail: dir, icon: FileIcon.name(f), file: true) { [openFile] in openFile(f) })) }
      list.all = hits.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map(\.2) + [last(input.stringValue)] }
    list.scroll(to: 0); list.count = list.all.count; list.cursor = list.all.isEmpty ? -1 : 0; place(); list.needsDisplay = true; needsDisplay = true
  }
  var titles: [String] { list.all.map(\.title) }
  private func run(_ i: Int) { guard list.all.indices.contains(i) else { return }; let e = list.all[i]; close(); e.go() }
  private var box = NSRect.zero
  private func place() { let w = min(620, bounds.width - 48), n = CGFloat(min(max(1, list.all.count), 11)), h = min(bounds.height - 120, 53 + n * 36 + 16); box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: 72, width: w, height: h); input.frame = NSRect(x: box.minX + 46, y: box.minY + 16, width: w - 66, height: 21); list.frame = NSRect(x: box.minX, y: box.minY + 61, width: w, height: max(0, h - 69)); needsDisplay = true }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place() }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke(); T.icon("search", T.dim)?.at(box.minX + 20, box.minY + 18); T.border.setFill(); NSRect(x: box.minX + 1, y: box.minY + 52, width: box.width - 2, height: 1).fill()
    if list.all.isEmpty { T.draw(T.str("Nothing found", T.ui(), T.dim), NSRect(x: box.minX + 20, y: box.minY + 69, width: 300, height: 20)) }
  }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { close() } }
}
extension Shell {
  func togglePalette() {
    if palette != nil { return closePalette() }; closeTalks(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; let dir = project?.path
    let p = Palette(entries(), load: { dir.map { Project.files($0) } ?? [] }, last: { [unowned self] q in .init(title: "Search conversations for \(q)", icon: "search") { [unowned self] in toggleTalks(q) } }) { [unowned self] f in open(.file(f)) }; open(p)
  }
  func open(_ p: Palette) { p.frame = bounds; p.close = { [unowned self] in closePalette() }; palette = p; addSubview(p); p.appear(); p.begin() }
  /// The agents that wait for you, everything in the menu bar, then places and settings.
  private func entries() -> [Palette.Entry] {
    var out: [Palette.Entry] = [], late: [Palette.Entry] = []
    for id in agents.listed { if let c = agents.cards[id] { let e = Palette.Entry(title: c.request, detail: c.look.1, picture: T.logo(c.model)) { [unowned self] in if side.isHidden { toggleSide() }; side.show(.agents); open(.agent(id)) }; if c.state == .needsMe || c.state == .done { out.append(e) } else { late.append(e) } } }
    let delegate = NSApp.delegate as? App; let first = ["Agents", "Terminal", "View", "File", "Irbis", "Edit"], place = { (m: NSMenuItem) in first.firstIndex(of: m.submenu?.title ?? "") ?? 9 }
    for m in (NSApp.mainMenu?.items ?? []).sorted(by: { place($0) < place($1) }) { for i in m.submenu?.items ?? [] { guard let a = i.action, !i.isHidden, ![#selector(App.jump(_:)), #selector(App.palette(_:)), #selector(NSApplication.orderFrontCharacterPalette(_:))].contains(a), Self.ours.contains(i.title), delegate?.validateMenuItem(i) != false else { continue }
      out.append(.init(title: i.title.replacingOccurrences(of: "…", with: ""), detail: m.submenu!.title == "Irbis" ? "" : m.submenu!.title, keys: Shortcuts.combo(i)?.caps ?? [], icon: ["Agents": "bot", "Terminal": "square-terminal", "View": "panel-left", "File": i.title == "Commit…" ? "git-commit-horizontal" : i.title == "Connect to a Server…" ? "server" : "folder", "Help": "circle-question-mark"][m.submenu!.title] ?? "command") { [weak i] in guard let i else { return }; NSApp.sendAction(a, to: i.target, from: i) }) } }
    for p in deck.rooms where p != deck.front { out.append(.init(title: "Go to \(Self.called(p))", detail: Self.path(p), icon: Remote.name(p) == nil ? "folder-open" : "server") { [unowned self] in turn(to: p) }) }
    for p in store.settings.projects where p != project?.path && !deck.rooms.contains(p) { out.append(.init(title: "Open \(Self.called(p))", detail: Self.path(p), icon: Remote.name(p) == nil ? "folder" : "server") { [unowned self] in open(p) }) }
    for p in SettingsSheet.Page.allCases { out.append(.init(title: "Settings: \(p.rawValue)", icon: p.icon) { [unowned self] in settings(p) }) }
    out.append(.init(title: store.settings.saver ? "Turn off Saver mode" : "Turn on Saver mode", detail: "Fewer agents, smaller budgets", icon: "gauge") { [unowned self] in change { $0.saver.toggle() }; say(store.settings.saver ? "Saver mode is on" : "Saver mode is off") })
    out.append(.init(title: store.settings.light ? "Dark mode" : "Light mode", detail: "How Irbis looks", icon: store.settings.light ? "moon" : "sun") { [unowned self] in change { $0.theme = $0.light ? "Dark" : "Light" } })
    for n in Theme.names { out.append(.init(title: "Colors: \(n)", detail: n == store.settings.colors ? "In use" : "", icon: "type") { [unowned self] in change { $0.colors = n } }) }
    for n in otherLooks { out.append(.init(title: "Take over the look of \(n)", detail: "Its colors and font", icon: "type") { [unowned self] in takeLook(n) }) }
    return out + late
  }
  /// macOS adds items of its own to the menus. Only Irbis's are listed.
  static let ours: Set<String> = Set(Irbis.menu().items.flatMap { $0.submenu?.items.map(\.title) ?? [] })
}
