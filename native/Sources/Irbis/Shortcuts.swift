import AppKit
import IrbisCore

/// The shortcuts of the menu bar: how Irbis came, and what you made of them. Everything that shows one asks here.
@MainActor enum Shortcuts {
  private static var first: [String: (key: String, mask: NSEvent.ModifierFlags)] = [:], tips: [(view: () -> NSView?, words: String, name: String)] = []
  /// The name an entry has in the settings file. macOS changes some titles, such as Enter Full Screen.
  static func name(_ i: NSMenuItem) -> String { i.identifier.flatMap { $0.rawValue.hasPrefix(mark) ? String($0.rawValue.dropFirst(mark.count)) : nil } ?? "" }; nonisolated static let mark = "irbis "
  static var items: [NSMenuItem] { (NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }.filter { !$0.isHidden && !name($0).isEmpty } }
  private static func item(_ n: String) -> NSMenuItem? { items.first { name($0) == n } }
  static func combo(_ i: NSMenuItem) -> Combo? { let m = i.keyEquivalentModifierMask; return Combo(menu: i.keyEquivalent, cmd: m.contains(.command), shift: m.contains(.shift), option: m.contains(.option), control: m.contains(.control)) }
  static func caps(_ n: String) -> [String] { item(n).flatMap(combo)?.caps ?? [] }
  static func text(_ n: String) -> String { caps(n).joined() }
  /// What Irbis came with.
  static func original(_ n: String) -> Combo? { first[n].flatMap { Combo(menu: $0.key, cmd: $0.mask.contains(.command), shift: $0.mask.contains(.shift), option: $0.mask.contains(.option), control: $0.mask.contains(.control)) } }
  /// The entry that has these keys now.
  static func owner(_ c: Combo, but n: String) -> String? { items.first { name($0) != n && combo($0) == c }.map(name) }

  /// Yours win. An entry that had the same keys by default goes without, until you change yours again.
  static func apply(_ own: [String: String]) {
    if first.isEmpty { for i in items { first[name(i)] = (i.keyEquivalent, i.keyEquivalentModifierMask) } }; let taken = Set(own.values.compactMap(Combo.init))
    for i in items { let n = name(i)
      if let t = own[n] { let c = Combo(t); i.keyEquivalent = c?.menu ?? ""; i.keyEquivalentModifierMask = c.map { c in var m: NSEvent.ModifierFlags = []; if c.cmd { m.insert(.command) }; if c.shift { m.insert(.shift) }; if c.option { m.insert(.option) }; if c.control { m.insert(.control) }; return m } ?? .command }
      else if let d = first[n] { let free = original(n).map { !taken.contains($0) } ?? true; i.keyEquivalent = free ? d.key : ""; i.keyEquivalentModifierMask = d.mask } }
    // Command and = is the same key as Command and + without Shift. It goes with that one.
    for i in (NSApp.mainMenu?.items ?? []).flatMap({ $0.submenu?.items ?? [] }) where i.identifier == same { i.keyEquivalent = own["Larger Text"] == nil && !taken.contains(Combo(key: "=", cmd: true)) && !text("Larger Text").isEmpty ? "=" : "" }
    tips = tips.filter { $0.view() != nil }; for t in tips { t.view()?.toolTip = says(t.words, t.name) }; for w in NSApp.windows { w.contentView.map(redraw) }
  }
  static let same = NSUserInterfaceItemIdentifier("="); private static func redraw(_ v: NSView) { if v is Pane { v.needsDisplay = true }; v.subviews.forEach(redraw) }
  static func says(_ words: String, _ n: String) -> String { let t = text(n); return t.isEmpty ? words : words + "  " + t }
  /// A help text that follows your shortcut.
  static func tip(_ v: NSView, _ words: String, _ n: String) { tips.append(({ [weak v] in v }, words, n)); v.toolTip = says(words, n) }
}
extension Combo {
  /// What was pressed. Nil while only Shift and the like are held down.
  /// `far` is for the key that works in every app: macOS wants to know the key itself there, 1 and not !.
  init?(_ e: NSEvent, far: Bool = false) {
    guard e.type == .keyDown else { return nil }; let f = e.modifierFlags, codes: [UInt16: String] = [48: "tab", 49: "space", 36: "return", 76: "return", 51: "delete", 53: "escape", 126: "up", 125: "down", 123: "left", 124: "right", 115: "home", 119: "end", 116: "pageup", 121: "pagedown"]
    var k = codes[e.keyCode] ?? (far ? e.characters(byApplyingModifiers: []) : nil) ?? e.charactersIgnoringModifiers ?? ""; if k.count == 1, let s = Combo.special.first(where: { $0.menu == k }) { k = s.name }
    // Keyboards with other letters type Latin ones while Command is down, and shortcuts go by those.
    if k.count == 1, k.utf8.count > 1, let l = e.characters(byApplyingModifiers: .command), l.utf8.count == 1 { k = l }
    guard !k.isEmpty, k.unicodeScalars.allSatisfy({ $0.value > 32 && !(0xF700...0xF8FF).contains($0.value) }) else { return nil }; self.init(key: k, cmd: f.contains(.command), shift: f.contains(.shift), option: f.contains(.option), control: f.contains(.control)); if !far { self = folded }
  }
}
/// The caps of a shortcut that you can change with a click.
final class KeyButton: Button {
  private let caps: [String]; init(_ name: String, _ c: [String], _ g: @escaping () -> Void) { caps = c; super.init("", .ghost, go: g); setAccessibilityLabel("Shortcut for \(name)"); toolTip = "Change" }
  required init?(coder: NSCoder) { fatalError() }
  private var words: [String] { caps.isEmpty ? ["None"] : caps }
  override func accessibilityValue() -> Any? { words.joined() }
  override var wanted: NSSize { NSSize(width: words.reduce(4) { $0 + Keys.width($1) + 4 }, height: 28) }
  override func draw(_ d: NSRect) {
    let lit = over || window?.firstResponder === self; if lit { T.white(down ? 0.14 : 0.09).setFill(); bounds.round(7).fill() }; var x: CGFloat = 4
    if caps.isEmpty { T.draw(T.str("None", T.ui(12), lit ? T.text : T.quiet, line: 16, center: true), NSRect(x: 4, y: 6, width: bounds.width - 8, height: 16)) } else { for c in caps { let w = Keys.width(c); Keys.cap(c, NSRect(x: x, y: 3, width: w, height: 22)); x += w + 4 } }
  }
}
/// Waits for the keys you press. It has the keyboard, so nothing else hears them, not even the menu bar.
final class Recorder: Pane {
  /// The new keys, or nil and true for none at all, or nil and false when you changed your mind.
  var done: (Combo?, Bool) -> Void = { _, _ in }; /// Which key it was on the keyboard, whatever it types.
    private(set) var code = 0; private var held: [String] = []
  private let far: Bool
  init(_ name: String, far f: Bool = false) { far = f; super.init(); frame = NSRect(x: 0, y: 0, width: 130, height: 28); setAccessibilityElement(true); setAccessibilityRole(.textField); setAccessibilityLabel("New shortcut for \(name)") }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  private func take(_ e: NSEvent) { guard let c = Combo(e, far: far) else { return }; code = Int(e.keyCode); let bare = c == Combo(key: c.key); if bare, c.key == "escape" { done(nil, false) } else if bare, c.key == "delete" { done(nil, true) } else { done(c, true) } }
  override func keyDown(with e: NSEvent) { take(e) }
  override func performKeyEquivalent(with e: NSEvent) -> Bool { guard window?.firstResponder === self else { return false }; take(e); return true }
  override func flagsChanged(with e: NSEvent) { let f = e.modifierFlags; held = (f.contains(.control) ? ["⌃"] : []) + (f.contains(.option) ? ["⌥"] : []) + (f.contains(.shift) ? ["⇧"] : []) + (f.contains(.command) ? ["⌘"] : []); needsDisplay = true }
  override func resignFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in if let self, superview != nil, window?.firstResponder !== self { done(nil, false) } }; return true }
  override func draw(_ d: NSRect) {
    T.white(0.09).setFill(); bounds.round(6).fill(); T.text.setStroke(); let p = bounds.insetBy(dx: 0.5, dy: 0.5).round(6); p.lineWidth = 1; p.stroke(); var x: CGFloat = 6
    if held.isEmpty { T.draw(T.str("Press the keys", T.ui(12), T.dim, line: 16, center: true), NSRect(x: 4, y: 6, width: bounds.width - 8, height: 16)) } else { for c in held { let w = Keys.width(c); Keys.cap(c, NSRect(x: x, y: 3, width: w, height: 22)); x += w + 4 } }
  }
}
extension SettingsSheet {
  /// What you are changing: its name, why the last try did not work, and the entry that has these keys already.
  struct Changing { var name: String, why: String? = nil, clash: (combo: Combo, owner: String)? = nil }
  /// Every entry of the menu bar, and below it the keys that work without one.
  func keyRows() -> [Row] {
    let own = shell.store.settings.keys; var r = [Row(name: "From any app", head: true), quickRow(), Row(name: "Click elsewhere puts it away", views: [Switch("Click elsewhere puts it away", shell.store.settings.quickHides) { [weak self] v in self?.shell.change { $0.quickHides = v }; self?.build() }]), Row(name: "In Irbis", head: true), Row(name: "Click a shortcut to change it.", views: own.isEmpty ? [] : [act("Reset all", label: "Reset all shortcuts") { [weak self] in self?.changing = nil; self?.shell.change { $0.keys = [:] }; self?.build() }])]
    for m in NSApp.mainMenu?.items ?? [] {
      let l = (m.submenu?.items ?? []).filter { !$0.isHidden && !Shortcuts.name($0).isEmpty && ![#selector(App.jump(_:)), #selector(NSApplication.orderFrontStandardAboutPanel(_:)), #selector(App.quickTerminal(_:))].contains($0.action) }; guard !l.isEmpty else { continue }
      r.append(Row(name: m.submenu!.title, head: true)); r += l.map { keyRow(Shortcuts.name($0)) }; if m.submenu!.title == "Agents" { r.append(Row(name: "Jump to an agent", views: [Keys(["⌘", "1 to 9"])])) }
    }
    for (t, l) in Self.fixed { r.append(Row(name: t, head: true)); r += l.map { Row(name: $0.0, views: [Keys($0.1)]) } }; return r
  }
  private func save(_ n: String, _ c: Combo?, from o: String? = nil) { changing = nil; shell.change { s in if let o, s.keys[o] != nil { s.keys[o] = "" }; s.keys[n] = c == Shortcuts.original(n) ? nil : c?.text ?? "" }; build() }
  private static let quick = "Quick terminal"
  /// Its keys work in every app, so they follow stricter rules.
  private func quickRow() -> Row {
    let n = Self.quick, s = shell.store.settings, b = shell.base; func set(_ c: Combo?, _ code: Int?) { changing = nil; let same = c?.text ?? "" == s.quick; shell.change { $0.quick = c?.text ?? ""; $0.quickCode = code }; if same { b.quick.listen() }; build() }
    if let c = changing, c.name == n {
      // While you choose, the old keys are only keys.
      b.quick.listen(false); let k = Recorder(n, far: true); k.done = { [weak self, weak k] c, sure in guard let self else { return }; guard sure else { changing = nil; b.quick.listen(); return build() }; guard let c else { return set(nil, nil) }
        if let p = c.far { changing?.why = p; return build() }; if let o = Shortcuts.owner(c.folded, but: "") { changing?.why = "\(c.said) already belongs to \(o) in Irbis. Try others."; return build() }; set(c, k?.code) }
      return Row(name: n, note: c.why ?? "Such as ⌥Space or ⌃`. Delete turns it off. Esc leaves it as it was.", views: [k])
    }
    return Row(name: n, note: "A terminal that drops down from the top of the screen, whatever app you are in.", views: [KeyButton(n, Combo(s.quick)?.caps ?? []) { [weak self] in self?.changing = .init(name: n); self?.build() }])
  }
  private func keyRow(_ n: String) -> Row {
    if let c = changing, c.name == n {
      if let x = c.clash { return Row(name: n, note: "\(x.combo.said) already belongs to \(x.owner).", views: [act("Use it here", label: "Use it for \(n)") { [weak self] in self?.save(n, x.combo, from: x.owner) }, act("Cancel") { [weak self] in self?.changing = nil; self?.build() }]) }
      let k = Recorder(n); k.done = { [weak self] c, sure in guard let self else { return }; guard sure else { changing = nil; return build() }; guard let c else { return save(n, nil) }
        if let p = c.problem { changing?.why = p } else if let o = Shortcuts.owner(c, but: n) { changing?.clash = (c, o) } else { return save(n, c) }; build() }
      return Row(name: n, note: c.why ?? "Delete turns it off. Esc leaves it as it was.", views: [k])
    }
    let back = shell.store.settings.keys[n] == nil ? [] : [act("Reset", label: "Reset the shortcut for \(n)") { [weak self] in self?.shell.change { $0.keys[n] = nil }; self?.build() }]
    return Row(name: n, views: back + [KeyButton(n, Shortcuts.caps(n)) { [weak self] in self?.changing = .init(name: n); self?.build() }])
  }
}
