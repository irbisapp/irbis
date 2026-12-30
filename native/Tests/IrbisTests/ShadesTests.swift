import XCTest
@testable import IrbisCore

final class ShadesTests: XCTestCase {
  func testPaleTextGetsDarkerAndKeepsItsHue() {
    var s = Shades(); let page = Theme.named("Irbis", light: true).background
    for c in [0xFFFFFF, 0xE6E6E6, 0xF2C94C, 0x7BD88F, 0x5B9DFF, 0xFF6B5E, 0x00FFFF] as [UInt32] { let v = s.ink(RGB(c), on: page); XCTAssertGreaterThanOrEqual(v.contrast(page), Shades.least, String(c, radix: 16)); XCTAssertEqual(v, s.ink(RGB(c), on: page)) }
    let y = s.ink(RGB(0xF2C94C), on: page); XCTAssertGreaterThan(y.r, y.b); XCTAssertEqual(s.ink(RGB(0x141414), on: page), RGB(0x141414), "readable text stays as it is")
    XCTAssertEqual(s.ink(RGB(0xFFFFFF), on: page), RGB(0), "white is as strong as before"); XCTAssertEqual(s.ink(RGB(0xFFFFFF), on: RGB(0x373737)), RGB(0xFFFFFF), "and stays white on a dark block"); XCTAssertGreaterThan(s.ink(RGB(0xB0B0B0), on: page).glow, s.ink(RGB(0xE0E0E0), on: page).glow, "quiet stays quieter")
    XCTAssertGreaterThanOrEqual(s.ink(RGB(0x333333), on: RGB(0x222222)).contrast(RGB(0x222222)), Shades.least, "on a dark block it gets lighter")
  }
  func testEveryThemeCanBeReadOnTheLightLook() {
    XCTAssertEqual(Set(Theme.bright.keys), Set(Theme.all.map(\.name))); var s = Shades()
    for (n, t) in Theme.bright { XCTAssertGreaterThanOrEqual(t.foreground.contrast(t.background), Shades.least, n); XCTAssertEqual(t.ansi.count, 16, n); for c in t.ansi { XCTAssertGreaterThanOrEqual(s.ink(c, on: t.background).contrast(t.background), Shades.least, n) } }
    XCTAssertEqual(Theme.named("Nord", light: false).ansi, Theme.named("Nord").ansi)
  }
  func testIrbisStaysDarkUntilYouChooseLight() throws {
    XCTAssertFalse(Settings().light); let d = NSTemporaryDirectory() + "irbis-\(UUID().uuidString)"; defer { try? FileManager.default.removeItem(atPath: d) }; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    try #"{"look": 2, "see": 30}"#.write(toFile: d + "/settings.json", atomically: true, encoding: .utf8); let s = Store(d); XCTAssertEqual(s.settings.theme, "Dark"); s.settings.theme = "Light"; s.flush(); XCTAssertTrue(Store(d).settings.light)
  }
}
