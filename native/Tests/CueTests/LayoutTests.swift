import XCTest
@testable import CueCore

final class LayoutTests: XCTestCase {
  let two = Layout.split(row: true, ratio: 0.5, a: .term(id: "a", folder: "/x"), b: .split(row: false, ratio: 0.25, a: .term(id: "b", folder: nil), b: .term(id: "c", folder: "/y")))
  func testPlacesFillTheSpaceWithoutOverlap() {
    let p = two.place(CGRect(x: 0, y: 36, width: 1001, height: 401)); XCTAssertEqual(p.terms.map(\.id), ["a", "b", "c"]); XCTAssertEqual(p.terms[0].rect, CGRect(x: 0, y: 36, width: 500, height: 401)); XCTAssertEqual(p.terms[1].rect, CGRect(x: 501, y: 36, width: 500, height: 100)); XCTAssertEqual(p.terms[2].rect, CGRect(x: 501, y: 137, width: 500, height: 300)); XCTAssertEqual(p.bars.map(\.path), [[], [true]])
  }
  func testRemovingGivesTheSpaceToTheNeighbor() { XCTAssertEqual(two.map("b") { _ in nil }, .split(row: true, ratio: 0.5, a: .term(id: "a", folder: "/x"), b: .term(id: "c", folder: "/y"))); XCTAssertNil(Layout.term(id: "a", folder: nil).map("a") { _ in nil }) }
  func testBarsMoveOnlyTheirOwnSplit() { let r = two.resized([true], 0.7).place(CGRect(x: 0, y: 0, width: 101, height: 101)); XCTAssertEqual(r.terms[0].rect.width, 50); XCTAssertEqual(r.terms[1].rect.height, 70); XCTAssertEqual(two.resized([], 5).place(CGRect(x: 0, y: 0, width: 101, height: 101)).terms[0].rect.width, 90) }
  func testTabsAreSavedAndDamagedFilesIgnored() throws {
    let d = NSTemporaryDirectory() + "cue-tabs-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: d) }; let s = Store(d), t = Tabs(list: [Tab(id: "1", title: "x", root: two)], active: "1", pane: "c"); s.save(t, "/p"); XCTAssertEqual(s.tabs("/p"), t); XCTAssertNil(s.tabs("/q")); s.save(Tabs(list: [Tab(id: "1", title: "x", root: two)], active: "1", pane: "gone"), "/p"); XCTAssertNil(s.tabs("/p"))
    let f = d + "/tabs/" + (try FileManager.default.contentsOfDirectory(atPath: d + "/tabs"))[0]; try "{oops".write(toFile: f, atomically: true, encoding: .utf8); XCTAssertNil(s.tabs("/p"))
  }
  func testHistoryHidesSecretsAndSkipsSpacedCommands() throws {
    let d = NSTemporaryDirectory() + "cue-hist-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    try Git.text(d, ["init", "-q"]); try "{}".write(toFile: d + "/package-lock.json", atomically: true, encoding: .utf8); try Git.text(d, ["add", "."]); try Git.text(d, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]); let h = History(d + "/h.jsonl")
    h.start("1", "API_TOKEN=abcdef123456789 npm test", d); h.end("1", 1); h.start("1", " private thing", d); h.end("1", 0); h.start("2", "npm run dev", d); h.flush(); let r = h.read()
    XCTAssertEqual(r.count, 2); XCTAssertEqual(r[0].command, "API_TOKEN=[hidden] npm test"); XCTAssertEqual(r[0].exit, 1); XCTAssertNotNil(r[0].endedAt); XCTAssertEqual(r[0].commit?.count, 40); XCTAssertEqual(r[0].lock?.count, 64); XCTAssertEqual(r[1].command, "npm run dev"); XCTAssertNil(r[1].exit)
    XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: d + "/h.jsonl")[.posixPermissions]) as? Int, 0o600)
  }
}
