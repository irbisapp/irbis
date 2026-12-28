import XCTest
@testable import NoktoCore

/// Shortcuts: how they are written, and which ones are no good.
final class ComboTests: XCTestCase {
  func testEveryWayToWriteOneIsTheSame() {
    for t in ["cmd+t", "ctrl+opt+shift+cmd+k", "cmd++", "cmd+-", "ctrl+tab", "f5", "opt+space", "shift+cmd+up", "cmd+}"] { let c = Combo(t); XCTAssertEqual(c?.text, t); XCTAssertEqual(c.flatMap { Combo(menu: $0.menu, cmd: $0.cmd, shift: $0.shift, option: $0.option, control: $0.control) }, c) }
    XCTAssertEqual(Combo(menu: "T", cmd: true, shift: false, option: false, control: false), Combo("shift+cmd+t")); XCTAssertEqual(Combo("shift+cmd+}")?.folded, Combo("cmd+}"), "Shift is in the sign already"); XCTAssertEqual(Combo("shift+opt+1")?.shift, true); XCTAssertEqual(Combo("shift+cmd+t")?.folded.shift, true); XCTAssertEqual(Combo("shift+cmd+t")?.caps, ["⇧", "⌘", "T"]); XCTAssertEqual(Combo("cmd+}")?.said, "⇧⌘]"); XCTAssertEqual(Combo("ctrl+opt+space")?.said, "⌃⌥Space")
    for bad in ["", "cmd", "cmd+tt", "win+t", "cmd+", "+t"] { XCTAssertNil(Combo(bad), bad) }
  }
  func testKeysOfTheProgramsAreLeftToThem() {
    for t in ["a", "ctrl+a", "shift+a", "opt+a", "opt+shift+a", "ctrl+space", "tab", "return"] { XCTAssertNotNil(Combo(t)?.problem, t) }; for t in ["cmd+a", "ctrl+tab", "ctrl+opt+a", "ctrl+shift+a", "f5", "shift+f5"] { XCTAssertNil(Combo(t)!.problem, t) }
    // In every app: nothing that another app needs.
    for t in ["cmd+c", "shift+cmd+t", "ctrl+c", "a", "shift+a", "space"] { XCTAssertNotNil(Combo(t)?.far, t) }; for t in ["opt+space", "ctrl+`", "ctrl+space", "f12", "opt+cmd+t", "ctrl+cmd+c", "ctrl+opt+c"] { XCTAssertNil(Combo(t)!.far, t) }
  }
}
