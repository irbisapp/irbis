import AppKit
import IrbisCore

/// On or off. A button in every other way, so Tab, Space and VoiceOver work the same.
final class Switch: Button {
  init(_ label: String, _ v: Bool, _ put: @escaping (Bool) -> Void) { super.init("", .ghost, label: nil) {}; on = v; setAccessibilityLabel(label); setAccessibilityRole(.checkBox); go = { [weak self] in guard let self else { return }; self.on.toggle(); put(self.on) } }
  required init?(coder: NSCoder) { fatalError() }
  override var wanted: NSSize { NSSize(width: 36, height: 22) }
  override func accessibilityValue() -> Any? { on ? 1 : 0 }
  override func draw(_ d: NSRect) {
    NSGraphicsContext.current?.cgContext.setAlpha(enabled ? 1 : 0.4); let r = bounds.insetBy(dx: 1, dy: 1); (on ? T.text : T.white(over ? 0.26 : 0.18)).setFill(); r.round(10).fill(); (on ? T.solid : T.text).setFill(); NSBezierPath(ovalIn: NSRect(x: on ? r.maxX - 18 : r.minX + 2, y: r.minY + 2, width: 16, height: 16)).fill()
    if window?.firstResponder === self { T.blue.setStroke(); let p = bounds.insetBy(dx: 0.75, dy: 0.75).round(11); p.lineWidth = 1.5; p.stroke() }
  }
}
/// One of several, in a normal macOS menu.
final class Pick: Button {
  private var names: () -> [String] = { [] }, put: (String) -> Void = { _ in }, now: String, shown: (String) -> String
  init(_ label: String, _ v: String, _ n: @escaping () -> [String], shown s: @escaping (String) -> String = { $0 }, _ p: @escaping (String) -> Void) { now = v; shown = s; super.init(s(v), .plain, label: nil) {}; names = n; put = p; setAccessibilityLabel(label); setAccessibilityRole(.popUpButton); go = { [weak self] in self?.pop() } }
  required init?(coder: NSCoder) { fatalError() }
  override var title: String { get { super.title } set { let l = accessibilityLabel(); super.title = newValue; setAccessibilityLabel(l) } }
  override func accessibilityValue() -> Any? { title }
  override var wanted: NSSize { NSSize(width: min(230, (title as NSString).size(withAttributes: [.font: T.ui(13)]).width.rounded(.up) + 40), height: 28) }
  func choose(_ n: String) -> Bool { guard let v = names().first(where: { $0 == n || shown($0) == n }) else { return false }; now = v; put(v); return true }
  @objc private func chose(_ i: NSMenuItem) { if let v = i.representedObject as? String { now = v; put(v) } }
  private func pop() { let m = NSMenu(); for n in names() { let i = NSMenuItem(title: shown(n), action: #selector(chose(_:)), keyEquivalent: ""); i.target = self; i.representedObject = n; i.state = n == now ? .on : .off; m.addItem(i) }; m.popUp(positioning: m.items.first { $0.state == .on }, at: NSPoint(x: 0, y: bounds.height), in: self) }
  override func draw(_ d: NSRect) {
    NSGraphicsContext.current?.cgContext.setAlpha(enabled ? 1 : 0.4); T.white(over && enabled ? 0.14 : 0.09).setFill(); bounds.round(6).fill(); T.draw(T.str(title, T.ui(), T.text, line: 18), NSRect(x: 10, y: 5, width: bounds.width - 36, height: 18)); T.icon("chevron-down", T.dim)?.at(bounds.width - 22, 6)
    if window?.firstResponder === self { T.blue.setStroke(); let p = bounds.insetBy(dx: 0.75, dy: 0.75).round(6); p.lineWidth = 1.5; p.stroke() }
  }
}
/// Fewer, the value, more.
final class Steps: Pane {
  private let less: Button, more: Button, text: String
  init(_ text: String, _ a: String, _ b: String, less x: (() -> Void)?, more y: (() -> Void)?) {
    self.text = text; less = Button("", picture: T.icon("minus"), label: a) { x?() }; more = Button("", picture: T.icon("plus"), label: b) { y?() }; super.init(); less.enabled = x != nil; more.enabled = y != nil; [less, more].forEach(addSubview); frame = NSRect(x: 0, y: 0, width: 132, height: 28); less.frame = NSRect(x: 0, y: 0, width: 28, height: 28); more.frame = NSRect(x: 104, y: 0, width: 28, height: 28) }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ d: NSRect) { T.draw(T.str(text, T.ui(), T.text, line: 18, center: true), NSRect(x: 28, y: 5, width: 76, height: 18)) }
}
/// A field with a visible edge.
final class Box: Pane {
  let field: Field; init(_ v: String, hint: String, label: String, _ put: @escaping (String) -> Void) { field = Field(hint, label: label); super.init(); field.stringValue = v; field.font = T.mono(12); field.typed = { [weak field] in put(field?.stringValue ?? "") }; addSubview(field); frame = NSRect(x: 0, y: 0, width: 230, height: 28); field.frame = NSRect(x: 8, y: 6, width: 214, height: 17) }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ d: NSRect) { T.white(0.06).setFill(); bounds.round(6).fill(); T.border.setStroke(); bounds.insetBy(dx: 0.5, dy: 0.5).round(6).stroke() }
}
/// The keys of a shortcut, each on its own cap.
final class Keys: Pane {
  private let caps: [String]; init(_ c: [String]) { caps = c; super.init(); frame = NSRect(x: 0, y: 0, width: caps.reduce(-4) { $0 + Self.width($1) + 4 }, height: 22) }
  required init?(coder: NSCoder) { fatalError() }
  static func width(_ s: String) -> CGFloat { max(22, (s as NSString).size(withAttributes: [.font: T.ui(12)]).width.rounded(.up) + 12) }
  override func draw(_ d: NSRect) { var x: CGFloat = 0; for c in caps { let w = Self.width(c); Self.cap(c, NSRect(x: x, y: 0, width: w, height: 22)); x += w + 4 } }
  static func cap(_ c: String, _ r: NSRect) { T.white(0.09).setFill(); r.round(5).fill(); T.draw(T.str(c, T.ui(12), T.text, line: 16, center: true), NSRect(x: r.minX, y: r.minY + 3, width: r.width, height: 16)) }
}
/// A few lines of terminal in the font and colors you picked.
final class Sample: Pane {
  private let s: Settings; init(_ s: Settings) { self.s = s; super.init(); let l = (s.safeSize * 1.3 * s.safeLine).rounded(.up); frame = NSRect(x: 0, y: 0, width: 100, height: l * 3 + 24); setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Preview of the terminal text") }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ d: NSRect) {
    T.paper.setFill(); bounds.round(8).fill(); T.border.setStroke(); bounds.insetBy(dx: 0.5, dy: 0.5).round(8).stroke(); let t = Theme.named(s.colors, light: s.light); var k = Shades(); let light = s.light, c = { (x: RGB) -> NSColor in let x = light ? k.ink(x, on: t.background) : x; return T.rgb(UInt32(x.r) << 16 | UInt32(x.g) << 8 | UInt32(x.b)) }, f = NSFontManager.shared.font(withFamily: s.font, traits: [], weight: 5, size: s.safeSize) ?? T.mono(s.safeSize), l = (s.safeSize * 1.3 * s.safeLine).rounded(.up)
    for (n, row) in [[("~/shop ", 4), ("main ", 5), ("❯ ", 2), ("npm test", -1)], [("✓ 12 passed  ", 2), ("✗ 1 failed  ", 1), ("0.8s", 8)], [("warning ", 3), ("src/cart.js:4 ", 6), ("total is undefined", -1)]].enumerated() { let line = NSMutableAttributedString(); for (w, i) in row { line.append(T.str(w, f, i < 0 ? c(t.foreground) : c(t.ansi[i]), line: l)) }; T.draw(line, NSRect(x: 14, y: 12 + CGFloat(n) * l, width: bounds.width - 28, height: l)) }
  }
}

/// Dark or light, each shown as a small window. The brackets are around the one in use.
final class Looks: Pane {
  private let cards: [Card]
  init(_ now: String, _ put: @escaping (String) -> Void) { cards = ["Dark", "Light"].map { n in Card(n, n == now) { put(n) } }; super.init(); frame = NSRect(x: 0, y: 0, width: 100, height: 162); cards.forEach(addSubview); setAccessibilityElement(false) }
  required init?(coder: NSCoder) { fatalError() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let w = min(212, (n.width - 20) / 2); for (i, c) in cards.enumerated() { c.frame = NSRect(x: CGFloat(i) * (w + 20), y: 0, width: w, height: n.height) } }
  final class Card: Button {
    init(_ n: String, _ now: Bool, _ put: @escaping () -> Void) { super.init(n, .ghost, go: put); on = now; setAccessibilityLabel(n + " mode"); setAccessibilityRole(.radioButton) }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { on ? 1 : 0 }
    override func draw(_ d: NSRect) {
      let pic = NSRect(x: 8, y: 8, width: bounds.width - 16, height: bounds.height - 40), lit = over || window?.firstResponder === self
      if lit || down { T.white(down ? 0.1 : 0.06).setFill(); pic.insetBy(dx: -4, dy: -4).round(12).fill() }; Self.window(pic, title == "Light"); if on { Head.mark(bounds.insetBy(dx: 1, dy: 1).with(height: pic.height + 14)) }
      T.draw(T.str(title, T.ui(13, medium: on), on || lit ? T.text : T.dim, center: true), NSRect(x: 0, y: bounds.height - 24, width: bounds.width, height: 20))
    }
    /// Irbis in small: the three window buttons, the list on the left, and a terminal with a few lines and a cursor. Its colors are its own, so both can be seen side by side.
    static func window(_ r: NSRect, _ light: Bool) {
      let ink = { (a: CGFloat) in light ? T.rgb(0, a) : T.rgb(0xFFFFFF, a) }, t = Theme.named("Irbis", light: light), c = { (n: Int) in T.rgb(UInt32(t.ansi[n].r) << 16 | UInt32(t.ansi[n].g) << 8 | UInt32(t.ansi[n].b)) }
      func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ col: NSColor) { col.setFill(); NSRect(x: x, y: y, width: w, height: 3).round(1.5).fill() }
      T.rgb(light ? 0xD8D8DA : 0x101011).setFill(); r.round(9).fill(); let left = (r.width * 0.28).rounded(), side = NSRect(x: r.minX + 5, y: r.minY + 17, width: left, height: r.height - 22), term = NSRect(x: side.maxX + 4, y: side.minY, width: r.maxX - side.maxX - 9, height: side.height)
      for (i, h) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() { T.rgb(UInt32(h)).setFill(); NSBezierPath(ovalIn: NSRect(x: r.minX + 8 + CGFloat(i) * 8, y: r.minY + 6, width: 5, height: 5)).fill() }
      T.rgb(light ? 0xCBCBCE : 0x1C1C1D).setFill(); side.round(5).fill(); T.rgb(light ? 0xE8E8EA : 0x000000).setFill(); term.round(5).fill()
      for (i, (n, w)) in [(2, 0.62), (4, 0.48), (3, 0.56)].enumerated() { let y = side.minY + 11 + CGFloat(i) * 14; c(n).setFill(); NSBezierPath(ovalIn: NSRect(x: side.minX + 6, y: y - 0.5, width: 4, height: 4)).fill(); bar(side.minX + 14, y, (left - 20) * w * 1.3, ink(0.55)) }
      let x = term.minX + 9, u = term.width / 100; var y = term.minY + 12
      for l in [[(2, 6), (-1, 34)], [(8, 52)], [(1, 8), (-1, 44)], [(6, 26), (8, 22)]] as [[(Int, CGFloat)]] { var at = x; for (n, w) in l { bar(at, y, w * u, n < 0 ? ink(0.85) : c(n)); at += w * u + 5 }; y += 12 }
      bar(x, y, 6 * u, c(2)); ink(0.9).setFill(); NSRect(x: x + 6 * u + 5, y: y - 2.5, width: 4.5, height: 8).fill(); ink(light ? 0.16 : 0.2).setStroke(); let e = r.insetBy(dx: 0.5, dy: 0.5).round(9); e.lineWidth = 1; e.stroke()
    }
  }
}

/// Settings: a list of pages on the left, one page on the right. Every change counts at once.
final class SettingsSheet: Pane {
  enum Page: String, CaseIterable { case look = "Appearance", terminal = "Terminal", keys = "Shortcuts", agents = "Agents", cubs = "Cubs", web = "Browser", phone = "Phone", usage = "Usage", news = "Notifications", data = "Privacy and data"
    var icon: String { switch self { case .look: return "type"; case .terminal: return "square-terminal"; case .keys: return "keyboard"; case .agents: return "bot"; case .cubs: return "cat"; case .web: return "globe"; case .phone: return "smartphone"; case .usage: return "gauge"; case .news: return "bell"; case .data: return "database" } } }
  struct Row { var name: String, note = "", views: [NSView] = [], below: NSView? = nil, head = false, logo: NSImage? = nil }
  private static var last = Page.look
  unowned let shell: Shell; private(set) var page: Page; private var rows: [(Row, CGFloat)] = [], nav: [Button] = [], blocked = false, seen: NSObjectProtocol?
  private let scroll = NSScrollView(), body = Body()
  /// The words of the page, drawn in one layer under its controls.
  private final class Body: Pane { var pics: [(NSImage, NSRect)] = [], lines: [(NSAttributedString, NSRect)] = [], rules: [CGFloat] = []
    override func draw(_ d: NSRect) { T.border.setFill(); for y in rules { NSRect(x: 0, y: y, width: bounds.width, height: 1).fill() }; for (s, r) in lines where r.intersects(d) { T.draw(s, r) }; for (i, r) in pics where r.intersects(d) { i.at(r.minX, r.minY) } }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { lines.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews } }
  init(_ s: Shell, _ p: Page?) {
    shell = s; page = p ?? Self.last; super.init(); fill = T.veil; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = body; scroll.setAccessibilityLabel("Page"); addSubview(scroll)
    nav = Page.allCases.map { p in let b = Button(p.rawValue, .row, picture: T.icon(p.icon, T.dim)) { [weak self] in self?.open(p) }; addSubview(b); return b }; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Settings")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  override func accessibilityChildren() -> [Any]? { nav + [scroll] }
  private var box: NSRect { let w = min(860, bounds.width - 48), h = min(620, bounds.height - 80); return NSRect(x: ((bounds.width - w) / 2).rounded(), y: max(48, ((bounds.height - h) / 2).rounded()), width: w, height: h) }
  func open(_ p: Page) { page = p; adding = false; making = nil; if changing != nil { changing = nil; shell.base.quick.listen() }; Self.last = p; scroll.contentView.scroll(to: .zero); build(); if p == .news { look() } }
  /// The driver reads these.
  var words: [String] { body.lines.map(\.0.string) }

  // ---- pages ----

  private var s: Settings { shell.store.settings }
  private func put(_ f: (inout Settings) -> Void) { shell.change(f); build() }
  private func flip(_ n: String, _ note: String, _ k: WritableKeyPath<Settings, Bool>) -> Row { Row(name: n, note: note, views: [Switch(n, s[keyPath: k]) { [weak self] v in self?.put { $0[keyPath: k] = v } }]) }
  private func pick(_ n: String, _ note: String, _ k: WritableKeyPath<Settings, String>, _ all: [String]) -> Row { Row(name: n, note: note, views: [Pick(n, s[keyPath: k], { all }) { [weak self] v in self?.put { $0[keyPath: k] = v } }]) }
  private func steps(_ n: String, _ note: String, _ value: String, _ a: String, _ b: String, less: Bool, more: Bool, _ f: @escaping (inout Settings, Int) -> Void) -> Row { Row(name: n, note: note, views: [Steps(value, a, b, less: less ? { [weak self] in self?.put { f(&$0, -1) } } : nil, more: more ? { [weak self] in self?.put { f(&$0, 1) } } : nil)]) }

  private func content() -> [Row] {
    let s = s; switch page {
    case .look:
      let slide = NSSlider(value: Double(s.see), minValue: 0, maxValue: 90, target: self, action: #selector(slid(_:))); slide.trackFillColor = T.text; slide.isEnabled = !T.opaque; slide.setAccessibilityLabel("See-through"); slide.cell?.setAccessibilityLabel("See-through"); slide.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
      let there = shell.otherLooks, take = there.isEmpty ? [] : [Row(name: "Take over a look", note: "Text colors, font, size and cursor of your other terminal. Nothing changes there.", views: there.map { n in act(n, label: "Take over the look of \(n)") { [weak self] in self?.shell.takeLook(n); self?.build() } })]
      return [Row(name: "", below: Looks(s.theme) { [weak self] v in self?.put { $0.theme = v } }), Row(name: "", below: Sample(s)), Row(name: "Font", note: "Every font on this Mac with letters of one width.", views: [Pick("Font", s.font, Glyphs.families) { [weak self] v in self?.put { $0.font = v } }]),
        steps("Text size", [Shortcuts.text("Larger Text"), Shortcuts.text("Smaller Text")].filter { !$0.isEmpty }.joined(separator: " and ") + " work anywhere. The normal size is 13.", "\(Int(s.safeSize.rounded()))", "Smaller text", "Larger text", less: s.safeSize > 8, more: s.safeSize < 32) { $0.fontSize = min(32, max(8, $0.safeSize.rounded() + Double($1))) },
        steps("Line height", "", String(format: "%.2f", s.safeLine), "Tighter lines", "Looser lines", less: s.safeLine > 1.001, more: s.safeLine < 1.799) { $0.lineHeight = min(1.8, max(1, (($0.safeLine + Double($1) * 0.04) * 100).rounded() / 100)) },
        pick("Colors", "For the text. The background is the see-through window.", \.colors, Theme.names), pick("Cursor", "Programs such as vim can still choose their own.", \.cursor, ["Block", "Bar", "Underline"]), flip("Blinking cursor", "", \.blink),
        Row(name: "See-through", note: T.opaque ? "Solid, because Reduce Transparency is on in macOS." : "\(s.see)%. Text always stays solid.", views: [slide])] + take
    case .terminal:
      let shells = [""] + ((try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }, own = ((ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh") as NSString).lastPathComponent
      return [Row(name: "Shell", note: s.shell.isEmpty || s.shell.hasSuffix("/zsh") ? "For new terminals." : "For new terminals. Run dots, error marks and reruns need zsh.", views: [Pick("Shell", s.shell, { shells }, shown: { $0.isEmpty ? "Your login shell (\(own))" : $0 }) { [weak self] v in self?.put { $0.shell = v } }]),
        pick("Irbis opens with", "Home lists your projects." + (Shortcuts.text("Home").isEmpty ? "" : " \(Shortcuts.text("Home")) goes there at any time."), \.opens, ["Home", "Last project", "Last session"]),
        pick("New tabs open in", "Splits always open in the folder you are in.", \.newTab, ["Project folder", "Same folder"]),
        Row(name: "Scrollback", note: "How much output each terminal remembers.", views: [Pick("Scrollback", "\(s.scrollback)", { Settings.scrollbacks.map { "\($0)" } }, shown: { "\($0) MB" }) { [weak self] v in self?.put { $0.scrollback = Int(v) ?? 10 } }]),
        Row(name: "Option key", note: s.optionKey == "Alt" ? "Works as Alt, for shortcuts in the shell and in programs." : "Types the symbols of your keyboard, such as @ or {.", views: [Pick("Option key", s.optionKey, { ["Alt", "Characters"] }, shown: { $0 == "Alt" ? "Alt" : "Symbols" }) { [weak self] v in self?.put { $0.optionKey = v } }]),
        flip("Copy when you select", "Selected text goes straight to the clipboard.", \.copyOnSelect), pick("Bell", "When a program rings it.", \.bell, ["Off", "Sound", "Dock"]),
        flip("Ask before pasting several lines", "A shell may run them right away.", \.pasteWarning), flip("Ask before closing a running command", "", \.closeWarning),
        Row(name: "When you quit while something runs", note: s.quits == "Stop" ? "It ends with Irbis. An update never ends it." : "It can go on in the background until you open Irbis again.", views: [Pick("When you quit while something runs", s.quits, { ["Ask", "Keep", "Stop"] }, shown: { $0 == "Keep" ? "Keep it running" : $0 == "Stop" ? "Stop it" : "Ask" }) { [weak self] v in self?.put { $0.quits = v } }])]
    case .keys: return keyRows()
    case .agents:
      if adding { return addPage() }
      let at = Budget.sizes.firstIndex(of: s.budget) ?? 3, models = shell.store.tools.filter(\.signedIn).flatMap(\.models), name = { (k: String) in k.isEmpty ? "The last one you used" : models.first { $0.key == k }?.name ?? "Not available now" }
      var r = [Row(name: "Model", note: "What a new request starts with. Tab still switches it.", views: [Pick("Model", s.defaultModel ?? "", { [""] + models.map(\.key) }, shown: name) { [weak self] v in self?.put { $0.defaultModel = v.isEmpty ? nil : v } }]),
        steps("Agents at once", s.saver ? "Saver mode keeps it at 2 or fewer." : "The rest wait in line. Low memory can hold them back too.", "\(min(8, max(1, s.agents)))", "Fewer agents at once", "More agents at once", less: s.agents > 1, more: s.agents < 8) { $0.agents = min(8, max(1, $0.agents + $1)) },
        steps("Budget per agent", s.saver && s.budget > 0 ? "Tokens. Saver mode gives new agents 40% of this." : "Tokens. An agent that reaches it pauses and asks you.", Budget.name(s.budget), "Smaller budget", "Larger budget", less: at > 0, more: at < Budget.sizes.count - 1) { x, d in x.budget = Budget.sizes[min(Budget.sizes.count - 1, max(0, (Budget.sizes.firstIndex(of: x.budget) ?? 3) + d))] }]
      r.append(Row(name: "When an agent asks you something", note: s.trails == "Off" ? "It waits for your answer." : "Irbis tries two of the answers\(s.trails == "Away" ? " while you are in another app" : ""), each in a copy of its own, and you take one. Only Claude Code. It waits for you when it sees that one could delete, pay, send or touch a secret.", views: [Pick("When an agent asks you something", s.trails, { ["Always", "Away", "Off"] }, shown: { $0 == "Off" ? "Wait for me" : $0 == "Away" ? "Try both when I am away" : "Try both answers" }) { [weak self] v in self?.put { $0.trails = v } }]))
      if s.trails != "Off" { let i = Budget.sizes.firstIndex(of: s.extra) ?? 2; r.append(steps("Extra tokens for each question", (s.saver ? "Both answers together. Saver mode gives them 40% of this." : "Both answers together, also when they ask more.") + " One that reaches its half stops and shows how far it got.", Budget.name(s.extra), "Fewer extra tokens", "More extra tokens", less: i > 0, more: i < Budget.sizes.count - 1) { x, d in x.extra = Budget.sizes[min(Budget.sizes.count - 1, max(0, (Budget.sizes.firstIndex(of: x.extra) ?? 2) + d))] }) }
      let t = shell.manager.tally; if t.any { r.append(Row(name: "Is it worth it?", note: t.verdict + "\n" + t.numbers + "\nThese numbers stay on this Mac.")) }
      if let p = shell.project { let found = Checks.detect(p.path); r.append(Row(name: "Check command", note: "Runs after each change in \(p.name). Empty means Irbis finds it.", views: [Box(s.checks[p.path] ?? "", hint: found ?? "None found", label: "Check command") { [weak self] v in let v = v.trimmingCharacters(in: .whitespaces); self?.shell.change { $0.checks[p.path] = v.isEmpty ? nil : v } }])) }
      r.append(flip("Your own Claude setup", "Agents on Claude Code get your skills, your CLAUDE.md and your MCP servers. Each command and MCP tool still asks you. Your hooks and allow rules stay off.", \.personal))
      r.append(Row(name: "Agents in your terminals", head: true)); r.append(flip("Open tabs and projects", "With the irbis command. You see each command before it runs, and say yes or no.", \.agentTabs))
      r.append(Row(name: "Tell Claude Code and Codex about it", note: "Adds a small skill called irbis to ~/.claude/skills and ~/.agents/skills. Off removes it.", views: [Switch("Tell Claude Code and Codex about it", shell.guide.on) { [weak self] v in self?.shell.teach(v); self?.build() }]))
      r.append(Row(name: "Tools", head: true)); for t in shell.store.tools {
        let mine = t.id.hasPrefix(Added.mark), logo = mine ? T.logo(Model(tool: t.id, id: "", name: ""), 18) : T.logo(t.id == "claude" ? .claude : t.id == "codex" ? .openai : .other, 18)
        r.append(Row(name: t.name, note: (t.signedIn ? "Ready, \(t.models.count) model\(t.models.count == 1 ? "" : "s")" : [t.hint.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }, t.fix.map { "Run: \($0)" }].compactMap { $0 }.joined(separator: ". ")) + (s.experimental(t.id) ? ". Experimental until it proves a fix here" : ""), views: mine ? [act("Remove", label: "Remove \(t.name)") { [weak self] in self?.shell.drop(t.id) }] : [], logo: logo))
      }
      r.append(Row(name: "More agents", note: "Anything that speaks the Agent Client Protocol.", views: [act("Check again") { [weak self] in self?.shell.findTools(force: true) }, act("Add an agent") { [weak self] in guard let self else { return }; adding = true; scroll.contentView.scroll(to: .zero); if listed == nil { fetch() } else { build() } }]))
      return r
    case .web:
      let l = shell.link; var r: [Row] = []
      if let p = shell.project { r.append(Row(name: "Web server", note: "Starts \(p.name) for an agent's browser, Try it and Compare. $PORT is the port Irbis picks.", views: [Box(s.serves[p.path] ?? "", hint: Serve.detect(p.path) ?? "None found", label: "Web server") { [weak self] v in let v = v.trimmingCharacters(in: .whitespaces); self?.shell.change { $0.serves[p.path] = v.isEmpty ? nil : v }; self?.shell.manager.servesChanged() }])) }
      r.append(Row(name: "Browser data", note: "Logins and data of the pages you opened in Irbis. Your real browser is not touched.", views: [act("Clear", label: "Clear browser data") { [weak self] in guard let sh = self?.shell else { return }; sh.closeBrowser(); Task { do { try await Site.forget(); sh.store.settings.pages = [:]; sh.say("Browser data cleared") } catch { sh.say("Could not clear it: \(error.localizedDescription)", bad: true) } } }]))
      r.append(Row(name: "Chrome", head: true))
      if let c = l.code {
        r.append(Row(name: "1. Add the extension", note: "In Chrome, open chrome://extensions, turn on Developer mode, and drag this folder onto the page.", views: [act("Show the folder") { NSWorkspace.shared.selectFile(l.extensionFolder, inFileViewerRootedAtPath: "") }]))
        r.append(Row(name: "2. Type this code", note: "Press the Irbis button in Chrome's toolbar. The code works once, for 10 minutes.", views: [Keys([c])])); r.append(Row(name: "", views: [act("Cancel") { l.cancel() }]))
      } else if l.paired { r.append(Row(name: "Connected", note: "Press the Irbis button in Chrome, or ⇧⌘K there, and point at something. Only pages on this Mac, unless you allow a site.", views: [act("Disconnect", label: "Disconnect Chrome") { l.forget() }, act("Set up again") { [weak self] in self?.join() }])) }
      else { r.append(Row(name: "Point at things in Chrome", note: "Sends what you point at to Irbis. Adds one small file to Chrome's folder so it can find Irbis.", views: [act("Set up", label: "Set up Chrome") { [weak self] in self?.join() }])) }
      return r
    case .cubs: return making.map(cubPage) ?? cubRows()
    case .phone: return phoneRows(0)
    case .usage:
      return [Row(name: "Limits from your terminals", note: "Reads Claude's limits from its status line in any terminal. The line looks the same.", views: [Switch("Limits from your terminals", shell.line.on) { [weak self] v in _ = self?.shell.join(v); self?.build() }]),
        flip("Saver mode", "2 agents at once, smaller budgets, and a lighter model for simple tasks.", \.saver), Row(name: "Now", note: shell.bar.meter.words.replacingOccurrences(of: "\n", with: ". "), views: [act("Open usage") { [weak self] in guard let sh = self?.shell else { return }; sh.settings(); sh.usage() }])]
    case .news:
      return [flip("Irbis in the menu bar", "Agents that need you, what works, your servers and limits.", \.tray), flip("Follow your pull requests", "Asks GitHub about their checks and comments, through your own gh.", \.follow), flip("Notifications", blocked ? "macOS is blocking them. Allow Irbis in System Settings." : "Only while Irbis is in the background.", \.notify), Row(name: "Try it", note: "", views: [act(blocked ? "Open System Settings" : "Send a test", s.notify) { [weak self] in guard let self else { return }; if blocked { Banner.settings() } else { shell.testNews(); look(4) } }]), Row(name: "Tell me when", head: true)]
        + Note.Kind.allCases.map { k in let w = Switch(k.long, !s.muted.contains(k.rawValue)) { [weak self] on in self?.put { x in x.muted.removeAll { $0 == k.rawValue }; if !on { x.muted.append(k.rawValue) } } }; w.enabled = s.notify; return Row(name: k.long, views: [w]) }
    case .data:
      return [Row(name: "Data folder", note: (shell.store.home as NSString).abbreviatingWithTildeInPath + ". Irbis sends none of it anywhere, unless you turn on your phone. It only looks for updates on GitHub, and fetches the public list of agents when you add one.", views: [act("Show in Finder") { [weak self] in if let h = self?.shell.store.home { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: h) } }]),
        Row(name: "Look for updates", note: "Every hour, on GitHub. Nothing about you or your projects is sent. You decide when to install.", views: [act("Check now", shell.updates != nil) { [weak self] in self?.shell.updates?.check() }, Switch("Look for updates", s.updates) { [weak self] v in self?.put { $0.updates = v } }]),
        flip("Remember commands", "For the run dots under the terminal. Keys and passwords are hidden first.", \.history), Row(name: "Clear", head: true),
        Row(name: "Command history", note: "What you ran and if it worked. Your shell's own history stays.", views: [act("Clear", label: "Clear command history") { [weak self] in self?.sure("Clear Irbis's command history?", "The run dots start over.", "Clear") { sh in sh.deck.clearHistory(); sh.say("History cleared") } }]),
        Row(name: "Something went wrong?", note: "Look at the report, then send it from your browser. Irbis sends nothing by itself.", views: [act("Report", label: "Report a problem") { [weak self] in self?.shell.report() }]),
        Row(name: "Agents", note: "All agents, their copies and changes you did not keep. Your projects stay as they are.", views: [act("Clear", label: "Clear all agents") { [weak self] in self?.sure("Clear all agents?", "Changes you did not keep go to the Trash with them. What you kept stays in your projects.", "Clear") { sh in Task { do { try await sh.manager.clear(SettingsSheet.away); sh.count(); sh.say("Agents cleared") } catch { sh.say("\(error)", bad: true) } } } }]),
        Row(name: "Settings", note: "Back to how Irbis came. Your projects and agents stay.", views: [act("Reset", label: "Reset settings") { [weak self] in self?.sure("Reset all settings?", "Fonts, colors and everything else on these pages go back to normal.", "Reset") { sh in sh.change { x in let o = x; x = Settings(); x.projects = o.projects; x.visited = o.visited; x.recents = o.recents; x.added = o.added; x.passed = o.passed; x.removed = o.removed; x.frame = o.frame; x.pointed = o.pointed; x.windows = o.windows; x.cubs = o.cubs; x.sidebar = o.sidebar; x.sidebarWidth = o.sidebarWidth; x.detailsWidth = o.detailsWidth; x.phoneOn = o.phoneOn }; sh.sheet?.build() } }])]
    }
  }
  /// The cub you are making or changing.
  private var making: Cub?
  private func cubRows() -> [Row] {
    let names = { (k: String) in k.isEmpty ? "the model you use" : self.shell.store.tools.flatMap(\.models).first { $0.key == k }?.name ?? "a model that is not ready" }
    var r = [flip("Cubs", "Every agent gets one, so you can tell them apart and see how each is doing.", \.showsCubs)]; if s.showsCubs, !T.still { r.append(Row(name: "", below: Den())) } else if s.showsCubs { r.append(Row(name: "", note: "They sit still, because Reduce Motion is on in macOS.")) }
    r.append(Row(name: "Your own", head: true)); for c in s.cubs {
      r.append(Row(name: c.name, note: "Works with \(names(c.model)). " + (c.rule.isEmpty ? "No instructions yet." : c.rule.components(separatedBy: .newlines)[0]), views: [act("Remove", label: "Remove \(c.name)") { [weak self] in self?.put { $0.cubs.removeAll { $0.id == c.id }; if $0.cub == c.id { $0.cub = nil } } }, act("Edit", label: "Edit \(c.name)") { [weak self] in self?.making = c; self?.build() }], logo: T.cub(c.cat, 28)))
    }
    return r + [Row(name: "New cub", note: "A name, a face, a model, and instructions it follows every time. Pick it in the box where you say what you want.", views: [act("Make one") { [weak self] in guard let self else { return }; making = Cub(cat: Cub.Cat.allCases.first { c in !self.s.cubs.contains { $0.cat == c } } ?? .snow); scroll.contentView.scroll(to: .zero); build() }])]
  }
  private func cubPage(_ c: Cub) -> [Row] {
    let models = shell.store.tools.filter(\.signedIn).flatMap(\.models), name = { (k: String) in k.isEmpty ? "The one you use" : models.first { $0.key == k }?.name ?? "Not available now" }, change = { [weak self] (f: (inout Cub) -> Void) in if var c = self?.making { f(&c); self?.making = c } }
    return [Row(name: c.id.isEmpty ? "New cub" : c.name, note: "An agent that has already started keeps what it started with.", views: [act("Back") { [weak self] in self?.making = nil; self?.build() }]), Row(name: "", below: Den(c.cat) { [weak self] v in change { $0.cat = v }; self?.build() }),
      Row(name: "Name", views: [Box(c.name, hint: "Frost", label: "Name of the cub") { v in change { $0.name = v } }]), Row(name: "Model", views: [Pick("Model of the cub", c.model, { [""] + models.map(\.key) }, shown: name) { [weak self] v in change { $0.model = v }; self?.build() }]),
      Row(name: "Instructions", note: "It gets them with every task. They never allow a command: each one still asks you."), Row(name: "", below: Slip(c.rule, hint: "Keep changes small. Add a test for every fix.", label: "Instructions of the cub") { v in change { $0.rule = v } }),
      Row(name: "", views: [act("Save", label: "Save the cub") { [weak self] in guard let self, var c = making?.tidy else { return }; guard !c.name.isEmpty else { return shell.say("Give it a name first", bad: true) }; guard !s.cubs.contains(where: { $0.id != c.id && $0.name == c.name }) else { return shell.say("Another cub has that name", bad: true) }; making = nil; if c.id.isEmpty { c.id = UUID().uuidString.lowercased() }; put { x in if let i = x.cubs.firstIndex(where: { $0.id == c.id }) { x.cubs[i] = c } else { x.cubs.append(c) } } }])]
  }
  /// Agents to add: one you type, then the official list.
  private var adding = false, listed: [Listed]?, noList: String?, typed = ""
  private func addPage() -> [Row] {
    let own = Box(typed, hint: "my-agent acp", label: "Agent command") { [weak self] v in self?.typed = v }, has = Set(s.added.map(\.id))
    var r = [Row(name: "Add an agent", note: "It works in its own copy, like the others, but asks by its own rules.", views: [act("Back") { [weak self] in self?.adding = false; self?.build() }]), Row(name: "Your own command", note: "Any command that speaks the Agent Client Protocol.", views: [own, act("Add", label: "Add this command") { [weak self] in guard let self else { return }; do { let a = try Added.typed(typed); typed = ""; adding = false; shell.add(a) } catch { shell.say("\(error)", bad: true) } }]), Row(name: "Official list. All experimental until one proves a fix here. Irbis never installs them for you", head: true)]
    guard let l = listed else { return r + [Row(name: noList == nil ? "Loading the list" : "The list could not be loaded", note: noList ?? "", views: noList == nil ? [] : [act("Try again") { [weak self] in self?.fetch() }])] }
    for x in l {
      let there = x.added != nil, get: Button? = x.install.map { c in act("Copy", label: "Copy the install command for \(x.name)") { [weak self] in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string); self?.shell.say("Copied. Run it in a terminal.") } } ?? x.site.flatMap(URL.init(string:)).flatMap { u in ["https", "http"].contains(u.scheme ?? "") ? act("Website", label: "Website of \(x.name)") { NSWorkspace.shared.open(u) } : nil }
      r.append(Row(name: x.name, note: [x.about, there ? "Installed." : "Not installed. " + (x.install.map { "Run: \($0)" } ?? "Its website shows how to get it.")].filter { !$0.isEmpty }.joined(separator: "\n"), views: has.contains(x.id) ? [act("Added", false, label: "\(x.name) is added") {}] : there ? [act("Add", label: "Add \(x.name)") { [weak self] in guard let self, let a = x.added else { return }; adding = false; shell.add(a, icon: x.icon) }] : get.map { [$0] } ?? [], logo: T.agent(x.id, 18) ?? T.icon("bot", T.dim, 18)))
    }
    return r
  }
  /// The public list and its logos. Nothing about you goes with the request.
  private func fetch() {
    noList = nil; build(); let dir = shell.store.home + "/logos/list"
    Task.detached { [weak self] in
      let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15; c.httpAdditionalHeaders = ["User-Agent": "Irbis"]; let net = URLSession(configuration: c); defer { net.finishTasksAndInvalidate() }
      do {
        let (d, a) = try await net.data(from: Listed.address); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("The server did not answer as expected.") }; let l = Listed.read(d); guard !l.isEmpty else { throw Problem("The list was empty.") }; await self?.got(l)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        await withTaskGroup(of: Void.self) { g in for x in l where !FileManager.default.fileExists(atPath: "\(dir)/\(x.id).svg") { guard let u = x.icon.flatMap(URL.init(string:)), u.scheme == "https", u.host == Listed.address.host else { continue }; g.addTask { if let (d, a) = try? await net.data(from: u), (a as? HTTPURLResponse)?.statusCode == 200, d.count < 200_000 { try? d.write(to: URL(fileURLWithPath: "\(dir)/\(x.id).svg"), options: .atomic) } } } }; await self?.got(l)
      } catch { await self?.lost((error as? Problem)?.description ?? error.localizedDescription) }
    }
  }
  private func got(_ l: [Listed]) { listed = l; if adding { build() } }
  private func lost(_ s: String) { noList = s; if adding { build() } }
  private func join() { do { try shell.link.begin() } catch { shell.say("\(error)", bad: true) } }
  func act(_ t: String, _ on: Bool = true, label: String? = nil, _ f: @escaping () -> Void) -> Button { let b = Button(t, go: f); if let label { b.setAccessibilityLabel(label) }; b.on = true; b.enabled = on; return b }
  #if IRBIS_DRIVER
  nonisolated private static func away(_ u: URL) throws { try FileManager.default.removeItem(at: u) }
  #else
  nonisolated private static func away(_ u: URL) throws { try FileManager.default.trashItem(at: u, resultingItemURL: nil) }
  #endif
  private func sure(_ t: String, _ m: String, _ go: String, _ f: @escaping (Shell) -> Void) { guard let w = window else { return }; let a = NSAlert(); a.messageText = t; a.informativeText = m; a.addButton(withTitle: go).hasDestructiveAction = true; a.addButton(withTitle: "Cancel"); a.beginSheetModal(for: w) { [weak self] in if $0 == .alertFirstButtonReturn, let s = self?.shell { f(s) } } }
  @objc private func slid(_ x: NSSlider) { let v = Int(x.doubleValue.rounded()); if [.leftMouseDown, .leftMouseDragged].contains(NSApp.currentEvent?.type) { shell.preview(v) } else { put { $0.see = v } } }
  /// Looks if macOS lets news through: now, when you come back from System Settings, and shortly after a test.
  private func look(_ more: Int = 0) { shell.newsBlocked { [weak self] no in guard let self else { return }; if no != blocked { blocked = no; if page == .news { build() } }; if more > 0, superview != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.look(more - 1) } } } }
  override func viewDidMoveToSuperview() { if superview != nil { build(); look(); seen = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } } } else { if changing != nil { shell.base.quick.listen() }; if let s = seen { NotificationCenter.default.removeObserver(s); seen = nil } } }

  var changing: Changing?
  /// Keys that work without a menu item.
  static let fixed: [(String, [(String, [String])])] = [("While you point", [("Pick more than one", ["⇧", "Click"]), ("Next model", ["Tab"]), ("Earlier requests", ["↑"]), ("Start", ["Return"]), ("Leave", ["Esc"])]), ("In a list", [("Up and down", ["K", "J"]), ("Open", ["Return"]), ("Back to the terminal", ["Esc"])]), ("In the terminal", [("Open a link", ["⌘", "Click"]), ("Select a block", ["⌥", "Drag"]), ("Name a tab", ["Double-click"])])]

  // ---- layout ----

  func build() {
    // The control you just used keeps the keyboard, though it is a new one.
    let held = (window?.firstResponder as? NSView).flatMap { v in v.isDescendant(of: body) ? v.accessibilityLabel()?.replacingOccurrences(of: "New shortcut", with: "Shortcut") : nil }; body.subviews.forEach { $0.removeFromSuperview() }; body.lines = []; body.rules = []; body.pics = []
    for (b, p) in zip(nav, Page.allCases) { b.on = p == page }; let w = max(100, box.width - 200 - 48); var y: CGFloat = 4
    for (n, r) in content().enumerated() {
      if r.head { y += n == 0 ? 0 : 20; body.lines.append((T.str(r.name, T.ui(12), T.dim), NSRect(x: 0, y: y, width: w, height: 20))); y += 26; continue }
      if let b = r.below { b.frame = NSRect(x: 0, y: y, width: w, height: b.frame.height); body.addSubview(b); y += b.frame.height + 12; continue }
      var x = w; for v in r.views.reversed() { let s = (v as? Button)?.wanted ?? v.frame.size; x -= s.width; v.frame = NSRect(x: x, y: 0, width: s.width, height: s.height); x -= 8 }
      let note = r.note.isEmpty ? nil : T.str(r.note, T.ui(12), T.dim, line: 17, wrap: true), left: CGFloat = r.logo.map { $0.size.width + 14 } ?? 0, room = x - 12 - left, nh = note.map { T.size($0, room).height } ?? 0, slim = page == .keys, h = max(slim ? 34 : 48, 20 + nh + (note == nil ? 0 : 2) + 22), top = y + (h - 20 - nh - (note == nil ? 0 : 2)) / 2
      body.lines.append((T.str(r.name, T.ui(), T.text), NSRect(x: left, y: top, width: room, height: 20))); if let i = r.logo { body.pics.append((i, NSRect(x: 2, y: i.size.width > 20 ? (y + (h - i.size.height) / 2).rounded() : top + 1, width: i.size.width, height: i.size.height))) }; if let note { body.lines.append((note, NSRect(x: left, y: top + 22, width: room, height: nh))) }
      for v in r.views { v.setFrameOrigin(NSPoint(x: v.frame.minX, y: (y + (h - v.frame.height) / 2).rounded())); body.addSubview(v) }; y += h; body.rules.append(y - 1)
    }
    if !body.rules.isEmpty { body.rules.removeLast() }; body.frame = NSRect(x: 0, y: 0, width: w, height: y + 24); body.needsDisplay = true; needsDisplay = true
    if let k = all(body).first(where: { $0 is Recorder }) { window?.makeFirstResponder(k); k.scrollToVisible(k.bounds.insetBy(dx: 0, dy: -20)) } else if let held, let v = all(body).first(where: { $0.accessibilityLabel() == held && $0.acceptsFirstResponder }) { window?.makeFirstResponder(v) }
    if window?.firstResponder === window { window?.makeFirstResponder(self) } // So that Escape still closes the settings.
  }
  private func all(_ v: NSView) -> [NSView] { v.subviews.flatMap { [$0] + all($0) } }
  private func place() { let b = box; scroll.frame = NSRect(x: b.minX + 224, y: b.minY + 60, width: b.width - 224, height: b.height - 61); var y = b.minY + 60; for (n, v) in nav.enumerated() { if n == 3 { y += 40 }; v.frame = NSRect(x: b.minX + 12, y: y + 24, width: 176, height: 30); y += 32 } }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place(); if superview != nil { build() } }
  override func draw(_ d: NSRect) {
    let b = box, r = b.insetBy(dx: 0.5, dy: 0.5).round(14); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke(); T.border.setFill(); NSRect(x: b.minX + 200, y: b.minY + 1, width: 1, height: b.height - 2).fill()
    T.draw(T.str("Settings", T.ui(14, medium: true), T.text), NSRect(x: b.minX + 22, y: b.minY + 20, width: 160, height: 20)); T.draw(T.str(page.rawValue, T.ui(16, medium: true), T.text, line: 24), NSRect(x: b.minX + 224, y: b.minY + 18, width: 400, height: 24))
    for (t, v) in [("Terminal", nav[0]), ("Irbis", nav[3])] { T.draw(T.str(t, T.ui(12), T.quiet), NSRect(x: b.minX + 22, y: v.frame.minY - 24, width: 160, height: 20)) }
  }
  override func mouseDown(with e: NSEvent) { if !box.contains(convert(e.locationInWindow, from: nil)) { shell.settings() } }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { shell.settings() } else { super.keyDown(with: e) } }
}
extension Note.Kind { var long: String { switch self { case .done: return "An agent is done"; case .failed: return "An agent failed"; case .needsMe: return "An agent needs you"; case .stuck: return "An agent may be stuck"; case .budget: return "An agent used 80% of its budget"; case .limits: return "A Claude limit is near or has reset" } } }
