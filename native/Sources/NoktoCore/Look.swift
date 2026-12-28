import CoreGraphics
import Foundation

/// The colors you took over from another terminal on this Mac. Nokto keeps its own window, so of the background only its brightness counts.
public struct Look: Codable, Equatable {
  public struct Colors: Codable, Equatable {
    public var text: UInt32, back: UInt32, cursor: UInt32, ansi: [UInt32]
    public init(text: UInt32, back: UInt32, cursor: UInt32? = nil, ansi: [UInt32]) { self.text = text; self.back = back; self.cursor = cursor ?? text; self.ansi = ansi }
    /// Colors made for a white page are lost on black, and the other way round. Those move until you can read them.
    func theme(light: Bool) -> Theme {
      let page = light ? RGB(0xE6E6E8) : RGB(0), fits = (RGB(back).glow > 0.5) == light; var k = Shades(), t = Theme(ansi: ansi); t.background = page; func ink(_ c: UInt32) -> RGB { fits ? RGB(c) : k.ink(RGB(c), on: page) }
      if !fits { t.ansi = ansi.enumerated().map { [0, 15].contains($0) ? RGB($1) : ink($1) } }; t.foreground = ink(text); t.cursor = ink(cursor); return t
    }
  }
  /// `light` when the other terminal has colors of its own for the light look.
  public var name: String, dark: Colors, light: Colors? = nil
  var sound: Bool { ([dark] + (light.map { [$0] } ?? [])).allSatisfy { $0.ansi.count == 16 } }
  func theme(light on: Bool) -> Theme { (on ? light ?? dark : dark).theme(light: on) }

  /// Everything about its look that Nokto knows too. What the other terminal does not say stays as it is here.
  public struct Found: Equatable { public var look: Look, theme: String? = nil, font: String? = nil, size: Double? = nil, line: Double? = nil, cursor: String? = nil, blink: Bool? = nil }
  public static let names = ["Ghostty", "iTerm2"]
  /// The settings files that are there. `resources` are folders of the app itself with themes in them.
  public static func has(_ n: String, home: String) -> Bool { n == "Ghostty" ? !ghosttyFiles(home).isEmpty : FileManager.default.fileExists(atPath: iterm(home)) }
  /// Reads the other terminal's settings and changes nothing there.
  public static func read(_ n: String, home: String, themes: [String] = []) throws -> Found { n == "Ghostty" ? try ghostty(home, themes) : try iterm2(home) }

  // ---- Ghostty: lines of `key = value`, later ones win ----

  private static func ghosttyFiles(_ home: String) -> [String] {
    let x = (ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? home + "/.config") + "/ghostty/", a = home + "/Library/Application Support/com.mitchellh.ghostty/"; return [x + "config", x + "config.ghostty", a + "config", a + "config.ghostty"].filter { (FileManager.default.contents(atPath: $0)?.count ?? 0) > 0 }
  }
  private static func lines(_ t: String) -> [(String, String)] {
    t.split(whereSeparator: \.isNewline).compactMap { l in
      let l = l.trimmingCharacters(in: .whitespaces); guard !l.hasPrefix("#"), let e = l.firstIndex(of: "=") else { return nil }; var v = l[l.index(after: e)...].trimmingCharacters(in: .whitespaces); if v.count > 1, v.hasPrefix("\""), v.hasSuffix("\"") { v = String(v.dropFirst().dropLast()) }; return (l[..<e].trimmingCharacters(in: .whitespaces), v) }
  }
  static func hex(_ s: String) -> UInt32? { var h = s.hasPrefix("#") ? String(s.dropFirst()) : s; if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }; return h.count == 6 ? UInt32(h, radix: 16) : nil }
  /// What Ghostty uses when nobody says anything else.
  private static let plain = Colors(text: 0xFFFFFF, back: 0x282C34, ansi: [0x1D1F21, 0xCC6666, 0xB5BD68, 0xF0C674, 0x81A2BE, 0xB294BB, 0x8ABEB7, 0xC5C8C6, 0x666666, 0xD54E53, 0xB9CA4A, 0xE7C547, 0x7AA6DA, 0xC397D8, 0x70C0B1, 0xEAEAEA])
  private static func paint(_ c: Colors, _ l: [(String, String)]) -> Colors {
    // Without a color of its own the cursor has the one of the text.
    var own = c.cursor == c.text ? nil : c.cursor, c = c; for (k, v) in l { switch k {
      case "background": c.back = hex(v) ?? c.back; case "foreground": c.text = hex(v) ?? c.text; case "cursor-color": own = hex(v) ?? own
      case "palette": let p = v.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; if p.count == 2, let i = Int(p[0]), c.ansi.indices.contains(i), let x = hex(p[1]) { c.ansi[i] = x }
      default: break } }; c.cursor = own ?? c.text; return c
  }
  private static func ghostty(_ home: String, _ themes: [String]) throws -> Found {
    var all: [(String, String)] = [], wait = ghosttyFiles(home), seen = Set<String>(); guard !wait.isEmpty else { throw Problem("Ghostty has no settings file on this Mac.") }
    while !wait.isEmpty, seen.count < 40 { let f = wait.removeFirst(); guard seen.insert(f).inserted, let t = Disk.read(f) else { continue }; for (k, v) in lines(t) { if k == "config-file" { let p = v.hasPrefix("?") ? String(v.dropFirst()).trimmingCharacters(in: ["\""]) : v, q = p.hasPrefix("~/") ? home + p.dropFirst(1) : p.hasPrefix("/") ? p : (f as NSString).deletingLastPathComponent + "/" + p; if !p.isEmpty { wait.append((q as NSString).standardizingPath) } } else { all.append((k, v)) } } }
    func last(_ k: String) -> String? { all.last { $0.0 == k }.flatMap { $0.1.isEmpty ? nil : $0.1 } }
    // "Nord", or "light:One Light,dark:One Dark".
    var pair: (dark: String?, light: String?) = (nil, nil); if let t = last("theme") { for p in t.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) { if p.hasPrefix("light:") { pair.light = String(p.dropFirst(6)) } else if p.hasPrefix("dark:") { pair.dark = String(p.dropFirst(5)) } else { pair.dark = t } } }
    let dirs = [home + "/.config/ghostty/themes"] + themes; func theme(_ n: String?) throws -> Colors { guard let n = n?.trimmingCharacters(in: .whitespaces) else { return plain }; guard let t = n.hasPrefix("/") ? Disk.read(n) : n.contains("/") ? nil : dirs.lazy.compactMap({ Disk.read($0 + "/" + n) }).first else { throw Problem("Ghostty's theme \(n) was not found.") }; return paint(plain, lines(t)) }
    let dark = paint(try theme(pair.dark ?? pair.light), all), light = pair.light == nil || pair.dark == nil ? nil : paint(try theme(pair.light), all)
    var f = Found(look: Look(name: "Ghostty", dark: dark, light: light), theme: pair.dark ?? pair.light)
    // The first family is the font, the others only fill in for it. An empty one starts anew.
    var fonts: [String] = []; for (k, v) in all where k == "font-family" { if v.isEmpty { fonts = [] } else { fonts.append(v) } }; f.font = fonts.first; f.size = last("font-size").flatMap(Double.init); f.line = last("adjust-cell-height").flatMap { $0.hasSuffix("%") ? Double($0.dropLast()).map { 1 + $0 / 100 } : nil }
    f.cursor = last("cursor-style").flatMap { ["bar": "Bar", "underline": "Underline", "block": "Block", "block_hollow": "Block"][$0] }; f.blink = last("cursor-style-blink").flatMap { ["true": true, "false": false][$0] }; return f
  }

  // ---- iTerm2: its settings file, and in it the profile that opens by default ----

  private static func iterm(_ home: String) -> String {
    let n = "com.googlecode.iterm2.plist", f = home + "/Library/Preferences/" + n; guard let d = plist(f), d["LoadPrefsFromCustomFolder"] as? Bool == true, let p = d["PrefsCustomFolder"] as? String else { return f }
    let q = (p.hasPrefix("~/") ? home + p.dropFirst(1) : p) + "/" + n; return q.hasPrefix("/") && FileManager.default.fileExists(atPath: q) ? q : f
  }
  private static func plist(_ f: String) -> [String: Any]? { FileManager.default.contents(atPath: f).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } }
  private static func color(_ v: Any?) -> UInt32? {
    guard let d = v as? [String: Any], let r = (d["Red Component"] as? NSNumber)?.doubleValue, let g = (d["Green Component"] as? NSNumber)?.doubleValue, let b = (d["Blue Component"] as? NSNumber)?.doubleValue else { return nil }; var c = [r, g, b]
    if d["Color Space"] as? String == "P3", let s = CGColorSpace(name: CGColorSpace.displayP3), let to = CGColorSpace(name: CGColorSpace.sRGB), let x = CGColor(colorSpace: s, components: [r, g, b, 1])?.converted(to: to, intent: .defaultIntent, options: nil)?.components { c = x.prefix(3).map(Double.init) }
    return c.reduce(0) { $0 << 8 | UInt32((min(1, max(0, $1)) * 255).rounded()) }
  }
  private static func iterm2(_ home: String) throws -> Found {
    guard let d = plist(iterm(home)), let l = d["New Bookmarks"] as? [[String: Any]], let p = l.first(where: { $0["Guid"] as? String == d["Default Bookmark Guid"] as? String }) ?? l.first else { throw Problem("iTerm2 has no profile on this Mac.") }
    func colors(_ end: String) -> Colors? {
      func c(_ n: String) -> UInt32? { color(p["\(n) Color\(end)"]) ?? color(p["\(n) Color"]) }; let a = (0..<16).compactMap { c("Ansi \($0)") }; guard a.count == 16, let t = c("Foreground"), let b = c("Background") else { return nil }; return Colors(text: t, back: b, cursor: c("Cursor"), ansi: a) }
    let two = p["Use Separate Colors for Light and Dark Mode"] as? Bool == true; guard let dark = colors(two ? " (Dark)" : "") else { throw Problem("iTerm2's profile has no colors in it.") }
    var f = Found(look: Look(name: "iTerm2", dark: dark, light: two ? colors(" (Light)") : nil), theme: p["Name"] as? String)
    if let t = p["Normal Font"] as? String, let i = t.lastIndex(of: " "), let s = Double(t[t.index(after: i)...]) { f.font = String(t[..<i]); f.size = s }; f.line = (p["Vertical Spacing"] as? NSNumber)?.doubleValue
    f.cursor = (p["Cursor Type"] as? NSNumber).flatMap { [0: "Underline", 1: "Bar", 2: "Block"][$0.intValue] }; f.blink = p["Blinking Cursor"] as? Bool; return f
  }
}
extension Theme {
  /// What you took over, by name. Set together with the settings.
  nonisolated(unsafe) static var own: [Look] = []
  /// Every name you can choose.
  public static var names: [String] { all.map(\.name) + own.filter(\.sound).map(\.name) }
}
