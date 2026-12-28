import XCTest
@testable import NoktoCore

/// The look of Ghostty and iTerm2, read from files like theirs.
final class LookTests: XCTestCase {
  private let nord = (0..<16).map { "palette = \($0)=#\(String(format: "%02x", $0))0000" }.joined(separator: "\n") + "\nbackground = #2e3440\nforeground = d8dee9\ncursor-color = #abc\n"
  func testGhosttyWithAThemeAFileInAFileAndChangesOfYourOwn() throws {
    let h = try tempFolder([".config/ghostty/config": "# mine\ntheme = Nord\nfont-family = \"\"\nfont-family = \"JetBrains Mono\"\nfont-family = Symbols\nfont-size = 14.5\npalette = 1=#ff0000\nconfig-file = ?more/extra\nconfig-file = ?nowhere\nadjust-cell-height = 12%\n", ".config/ghostty/more/extra": "cursor-style = bar\ncursor-style-blink = false\npalette = 2 = 00ff00\nconfig-file = ../config\n", ".config/ghostty/themes/Nord": nord])
    XCTAssertTrue(Look.has("Ghostty", home: h)); XCTAssertFalse(Look.has("iTerm2", home: h)); let f = try Look.read("Ghostty", home: h); XCTAssertEqual(f.theme, "Nord"); XCTAssertEqual(f.font, "JetBrains Mono"); XCTAssertEqual(f.size, 14.5); XCTAssertEqual(f.line ?? 0, 1.12, accuracy: 0.0001); XCTAssertEqual(f.cursor, "Bar"); XCTAssertEqual(f.blink, false)
    let c = f.look.dark; XCTAssertNil(f.look.light); XCTAssertEqual(c.ansi[1], 0xFF0000); XCTAssertEqual(c.ansi[2], 0x00FF00); XCTAssertEqual(c.ansi[3], 0x030000); XCTAssertEqual(c.text, 0xD8DEE9); XCTAssertEqual(c.back, 0x2E3440); XCTAssertEqual(c.cursor, 0xAABBCC)
  }
  func testGhosttyWithNothingSaidOrTwoThemesOrOneThatIsGone() throws {
    let bare = try Look.read("Ghostty", home: tempFolder([".config/ghostty/config": "font-size = 14\n"])); XCTAssertEqual(bare.look.dark.ansi[1], 0xCC6666); XCTAssertEqual(bare.look.dark.text, 0xFFFFFF); XCTAssertNil(bare.font); XCTAssertNil(bare.cursor)
    let h = try tempFolder([".config/ghostty/config": "theme = light:Paper,dark:Nord\n", "app/Nord": nord, "app/Paper": "background = #ffffff\nforeground = #101010\n"]), two = try Look.read("Ghostty", home: h, themes: [h + "/app"]); XCTAssertEqual(two.look.dark.text, 0xD8DEE9); XCTAssertEqual(two.look.light?.text, 0x101010)
    XCTAssertThrowsError(try Look.read("Ghostty", home: tempFolder([".config/ghostty/config": "theme = Gone\n"]))) { XCTAssertTrue("\($0)".contains("Gone")) }; XCTAssertThrowsError(try Look.read("Ghostty", home: tempFolder([".config/ghostty/config": "theme = ../../../secret\n"]))); XCTAssertThrowsError(try Look.read("Ghostty", home: tempFolder([:]))); XCTAssertThrowsError(try Look.read("iTerm2", home: tempFolder([:])))
  }
  private func iterm(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> String {
    func c(_ r: Double, _ g: Double, _ b: Double, _ space: String = "sRGB") -> [String: Any] { ["Red Component": r, "Green Component": g, "Blue Component": b, "Alpha Component": 1, "Color Space": space] }
    var p: [String: Any] = ["Guid": "b", "Name": "Work", "Normal Font": "Menlo-Regular 15", "Cursor Type": 0, "Blinking Cursor": true, "Vertical Spacing": 1.2, "Foreground Color": c(1, 1, 1), "Background Color": c(0, 0, 0), "Cursor Color": c(0, 1, 0)]; for i in 0..<16 { p["Ansi \(i) Color"] = c(Double(i) / 15, 0, 0) }; p["Ansi 9 Color"] = c(1, 0, 0, "P3"); change(&p)
    let h = try tempFolder(["Library/Preferences/x": ""]); try PropertyListSerialization.data(fromPropertyList: ["Default Bookmark Guid": "b", "New Bookmarks": [["Guid": "a", "Name": "Other"], p]] as [String: Any], format: .binary, options: 0).write(to: URL(fileURLWithPath: h + "/Library/Preferences/com.googlecode.iterm2.plist")); return h
  }
  func testITermsDefaultProfile() throws {
    let f = try Look.read("iTerm2", home: iterm()); XCTAssertEqual(f.theme, "Work"); XCTAssertEqual(f.font, "Menlo-Regular"); XCTAssertEqual(f.size, 15); XCTAssertEqual(f.line, 1.2); XCTAssertEqual(f.cursor, "Underline"); XCTAssertEqual(f.blink, true)
    XCTAssertEqual(f.look.dark.ansi[15], 0xFF0000); XCTAssertEqual(f.look.dark.ansi[3], 0x330000); XCTAssertEqual(f.look.dark.cursor, 0x00FF00); XCTAssertEqual(f.look.dark.ansi[9], 0xFF0000, "the wider red of P3 becomes the strongest one there is"); XCTAssertNil(f.look.light)
    let two = try Look.read("iTerm2", home: iterm { p in p["Use Separate Colors for Light and Dark Mode"] = true; p["Foreground Color (Light)"] = ["Red Component": 0.0, "Green Component": 0.0, "Blue Component": 0.0]; p["Background Color (Light)"] = p["Foreground Color"] }); XCTAssertEqual(two.look.light?.text, 0); XCTAssertEqual(two.look.dark.text, 0xFFFFFF)
  }
  /// Black text made for a white page would be gone in Nokto's dark window.
  func testColorsMadeForPaperStayReadable() {
    let paper = Look(name: "Ghostty", dark: .init(text: 0x101010, back: 0xFFFFFF, ansi: (0..<16).map { _ in 0x202060 })), dark = paper.theme(light: false), light = paper.theme(light: true); XCTAssertGreaterThan(dark.foreground.contrast(RGB(0)), 4.5); XCTAssertGreaterThanOrEqual(dark.ansi[4].contrast(RGB(0)), 4.5); XCTAssertEqual(light.foreground, RGB(0x101010))
    Theme.own = [paper, Look(name: "Broken", dark: .init(text: 0, back: 0, ansi: [1]))]; defer { Theme.own = [] }; XCTAssertEqual(Theme.named("Ghostty", light: true).foreground, RGB(0x101010)); XCTAssertEqual(Theme.named("Broken").ansi, Theme.nokto.ansi, "a damaged one does no harm"); XCTAssertEqual(Theme.names.last, "Ghostty")
  }
}
