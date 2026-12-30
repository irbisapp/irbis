import XCTest
@testable import IrbisCore

/// Notes on lines: how they are kept, what an agent gets, and writing them in the real window.
final class NotesTests: XCTestCase {
  private func note(_ p: String, _ n: Int, _ t: String, old: Bool = false, code: String = "", id: String = UUID().uuidString) -> Remark { Remark(id: id, path: p, line: n, old: old, text: t, code: code) }
  func testNotesStayInOrderAndEmptyOnesGo() {
    var l: [Remark] = []; for r in [note("b.js", 2, "two"), note("a.js", 9, "nine", id: "x"), note("a.js", 3, "new"), note("a.js", 3, "old", old: true)] { l = Remark.put(r, in: l) }
    XCTAssertEqual(l.map(\.text), ["old", "new", "nine", "two"]); var x = l[2]; x.text = "  ten \n"; l = Remark.put(x, in: l); XCTAssertEqual(l.map(\.text), ["old", "new", "ten", "two"]); x.text = " \n "; XCTAssertEqual(Remark.put(x, in: l).count, 3)
  }
  func testWhatAnAgentGets() {
    let l = [note("src/a.js", 4, "Use the name\nof the user", code: "  return `x`"), note("a.js", 2, "Why is this gone?", old: true, code: "const key = 'sk-ant-api03-\(String(repeating: "a1B2", count: 12))'")], t = Remark.message(l, code: true)
    XCTAssertTrue(t.contains("1. src/a.js, line 4: `return 'x'`\n   Use the name\n   of the user"), t); XCTAssertTrue(t.contains("2. a.js, line 2, which was removed: `")); XCTAssertFalse(t.contains("a1B2a1B2"), "a key does not leave with the line"); XCTAssertFalse(Remark.message(l, code: false).contains("return"))
    XCTAssertEqual(Remark.said(l), "a.js:4  Use the name of the user\na.js:2  Why is this gone?")
  }
  func testNothingInANoteActsAsAKey() { let t = Remark.message(Remark.put(note("a\u{1b}[2J.js", 1, "stop\u{3}\u{1b}[201~ now", code: "x\u{7}\ty"), in: []), code: true); XCTAssertFalse(t.unicodeScalars.contains { $0.value < 32 && $0 != "\n" || $0.value == 127 }, t); XCTAssertTrue(t.contains("stop[201~ now")) }
  @MainActor func testNotesOnYourOwnFilesAreKeptPerProject() throws {
    let s = Store(try tempFolder()), l = [note("a.js", 1, "one")]; s.save(l, "/one"); XCTAssertEqual(s.remarks("/one"), l); XCTAssertEqual(s.remarks("/two"), []); XCTAssertEqual(Store(s.home).remarks("/one"), l); s.save([], "/one"); XCTAssertEqual(s.remarks("/one"), [])
  }
}
