import AppKit
import NoktoCore

/// Taking over the look of another terminal: colors of the text, font, size, line height and cursor.
extension Shell {
  /// Those that are set up on this Mac.
  var otherLooks: [String] { Look.names.filter { Look.has($0, home: Self.den) } }
  func takeLook(_ n: String) {
    do {
      let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mitchellh.ghostty")?.path ?? "/Applications/Ghostty.app", l = try Look.read(n, home: Self.den, themes: [app + "/Contents/Resources/ghostty/themes"])
      // iTerm2 names the font itself, Ghostty its family.
      let family = l.font.flatMap { f in Glyphs.has(f) ? f : NSFont(name: f, size: 12)?.familyName.flatMap { Glyphs.has($0) ? $0 : nil } }
      change { s in s.looks.removeAll { $0.name == n }; s.looks.append(l.look); s.colors = n; if let family { s.font = family }; if let x = l.size, x.isFinite { s.fontSize = min(32, max(8, x)) }; if let x = l.line, x.isFinite { s.lineHeight = min(1.8, max(1, x)) }; if let x = l.cursor { s.cursor = x }; if let x = l.blink { s.blink = x } }
      if let f = l.font, family == nil { say("Took over \(n)'s colors. Its font \(f) is not on this Mac", bad: true) } else { say("Nokto has \(n)'s colors\(l.font == nil ? "" : " and font") now") }
    } catch { say("\(error)", bad: true) }
  }
}
