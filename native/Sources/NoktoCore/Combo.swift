import Foundation

/// A key and the ones you hold down with it. Written as `ctrl+opt+shift+cmd+t` in the settings file.
public struct Combo: Equatable, Hashable {
  /// One character as the keyboard gives it, letters in lower case, or the name of a special key.
  public var key: String, cmd = false, shift = false, option = false, control = false
  /// Keys without a letter: how they are saved, what a menu calls them, and what is on their cap.
  public static let special: [(name: String, menu: String, cap: String)] = [("tab", "\t", "Tab"), ("space", " ", "Space"), ("return", "\r", "Return"), ("delete", "\u{8}", "Delete"), ("escape", "\u{1b}", "Esc"), ("up", "\u{F700}", "↑"), ("down", "\u{F701}", "↓"), ("left", "\u{F702}", "←"), ("right", "\u{F703}", "→"), ("home", "\u{F729}", "Home"), ("end", "\u{F72B}", "End"), ("pageup", "\u{F72C}", "Page Up"), ("pagedown", "\u{F72D}", "Page Down")]
    + (1...20).map { ("f\($0)", String(UnicodeScalar(UInt32(0xF703 + $0))!), "F\($0)") }
  private static let names = Set(special.map(\.name))

  public init(key: String, cmd: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
    let low = key.lowercased(), big = key.count == 1 && low != key; self.key = low; self.cmd = cmd; self.option = option; self.control = control
    self.shift = big || shift
  }
  /// For a menu Shift is part of a sign such as } or ! already, but not of a letter or a special key.
  public var folded: Combo { var c = self; if key.count == 1, !letter { c.shift = false }; return c }
  public init?(_ s: String) {
    guard !s.isEmpty else { return nil }; var l = s.split(separator: "+", omittingEmptySubsequences: false).map(String.init); if l.count > 1, l.suffix(2) == ["", ""] { l = Array(l.dropLast(2)) + ["+"] }
    guard let k = l.popLast(), k.count == 1 || Self.names.contains(k), Set(l).isSubset(of: ["ctrl", "opt", "shift", "cmd"]) else { return nil }; self.init(key: k, cmd: l.contains("cmd"), shift: l.contains("shift"), option: l.contains("opt"), control: l.contains("ctrl"))
  }
  /// As a menu writes it: `T` for Shift and T, `}` for Shift and ].
  public init?(menu k: String, cmd: Bool, shift: Bool, option: Bool, control: Bool) { guard !k.isEmpty else { return nil }; self.init(key: Self.special.first { $0.menu == k }?.name ?? k, cmd: cmd, shift: shift, option: option, control: control) }
  public var menu: String { Self.special.first { $0.name == key }?.menu ?? key }
  public var text: String { ((control ? ["ctrl"] : []) + (option ? ["opt"] : []) + (shift ? ["shift"] : []) + (cmd ? ["cmd"] : []) + [key]).joined(separator: "+") }
  /// What is written on the keys, one cap each, in the order of macOS.
  public var caps: [String] {
    let sign = ["{": "[", "}": "]"][key]; return (control ? ["⌃"] : []) + (option ? ["⌥"] : []) + (shift || sign != nil ? ["⇧"] : []) + (cmd ? ["⌘"] : []) + [Self.special.first { $0.name == key }?.cap ?? sign ?? (key == "-" ? "−" : key.uppercased())]
  }
  public var said: String { caps.joined() }
  private var letter: Bool { key.count == 1 && key != key.uppercased() }; private var f: Bool { key.hasPrefix("f") && key.count > 1 }

  /// Why it cannot be a shortcut in Nokto. What it says no to belongs to the programs in your terminal.
  public var problem: String? { cmd || f || control && (option || shift || key == "tab") ? nil : "Add ⌘, or ⌃ with ⌥ or ⇧. \(said) belongs to the programs in your terminal." }
  /// Why it cannot work in every app: that app would lose it.
  public var far: String? {
    if f || option || control && (cmd || shift || !letter) { return nil }
    return control ? "\(said) belongs to the programs in your terminals. Add ⌥ or ⇧." : cmd ? "Other apps would lose \(said). Add ⌥ or ⌃." : "Hold down ⌥ or ⌃ with it."
  }
}
