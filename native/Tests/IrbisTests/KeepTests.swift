import XCTest
@testable import IrbisCore

final class KeepTests: XCTestCase {
  func rows(_ s: Session) -> [String] { s.screen.rows }
  /// What a second terminal shows after it was fed the picture of the first.
  func again(_ s: Session) -> Session { let (t, d) = Session.opened(s.pack())!, n = Session(cols: t.cols, rows: t.rows); d.withUnsafeBytes { n.feed($0) }; return n }

  func testAScreenComesBackAsItWas() {
    let s = Session(cols: 30, rows: 6); for i in 1...20 { s.feed("line \(i)\r\n") }; s.feed("\u{1b}[31mred\u{1b}[0m and a line that is much longer than thirty letters\r\n\u{1b}[?2004h\u{1b}[?1h$ ab\u{1b}[1D"); let n = again(s)
    XCTAssertEqual(n.screen.rows, s.screen.rows); XCTAssertEqual(n.screen.x, s.screen.x); XCTAssertEqual(n.screen.y, s.screen.y); XCTAssertEqual(n.allText, s.allText); XCTAssertTrue(n.mode(2004)); XCTAssertFalse(n.alternateScreen)
    var a: [[Cell]] = [], b: [[Cell]] = []; _ = s.frame(all: true) { _, c, _ in a.append(c) }; _ = n.frame(all: true) { _, c, _ in b.append(c) }; XCTAssertEqual(a.map { $0.map(\.fg) }, b.map { $0.map(\.fg) })
  }
  func testAShortScreenKeepsItsPlace() { let s = Session(cols: 30, rows: 8); s.feed("one\r\n\r\ntwo\r\n% "); let n = again(s); XCTAssertEqual(n.screen.rows, s.screen.rows); XCTAssertEqual(n.screen.y, 3); XCTAssertEqual(n.screen.x, 2) }
  /// The small picture for after a crash is the screen and what is just above it.
  func testTheSmallPictureIsTheEndOfTheBigOne() {
    let s = Session(cols: 30, rows: 6); for i in 1...2000 { s.feed("line \(i)\r\n") }; s.feed("\u{1b}[31mred\u{1b}[0m\r\n$ ab\u{1b}[1D"); let t0 = Date(), d = s.note(), ms = Date().timeIntervalSince(t0) * 1000; let (t, p) = Session.opened(d)!, n = Session(cols: 30, rows: 6); p.withUnsafeBytes { n.feed($0) }; XCTAssertEqual(t.rough, true)
    XCTAssertEqual(n.screen.rows, s.screen.rows); XCTAssertEqual(n.screen.x, s.screen.x); XCTAssertEqual(n.screen.y, s.screen.y); XCTAssertTrue(s.allText.hasSuffix(n.allText)); XCTAssertEqual(n.allText.components(separatedBy: "\n").count, 306); XCTAssertLessThan(d.count, 20_000); XCTAssertLessThan(ms, 20)
    let v = Session(cols: 30, rows: 5); v.feed("% vim\r\n\u{1b}[?1049h\u{1b}[H\u{1b}[2Jfull\r\nscreen"); let (_, q) = Session.opened(v.note())!, w = Session(cols: 30, rows: 5); q.withUnsafeBytes { w.feed($0) }; XCTAssertTrue(v.alternateScreen, "the note changes nothing"); XCTAssertTrue(w.alternateScreen); XCTAssertEqual(w.screen.rows, v.screen.rows)
  }
  /// A program that fills the screen: its picture is in front, and what was there before comes back when it ends.
  func testAProgramThatFillsTheScreen() {
    let s = Session(cols: 30, rows: 5); s.feed("before\r\n% vim\r\n\u{1b}[?1049h\u{1b}[H\u{1b}[2Jfull\r\nscreen\u{1b}[?1000h\u{1b}[?1006h"); let was = s.screen, n = again(s)
    XCTAssertTrue(n.alternateScreen); XCTAssertEqual(n.screen.rows, was.rows); XCTAssertEqual(n.screen.x, was.x); XCTAssertEqual(n.screen.y, was.y); XCTAssertTrue(n.mouseTracking)
    n.feed("\u{1b}[?1000l\u{1b}[?1049l"); XCTAssertFalse(n.alternateScreen); XCTAssertEqual(n.screen.rows.prefix(2), ["before", "% vim"]); XCTAssertEqual(n.screen.y, 2)
  }
  /// What was printed meanwhile follows, a gap is said, and marks of the shell in it still count. Old questions of programs get no answer.
  func testWhatWasPrintedMeanwhileFollows() {
    let s = Session(cols: 80, rows: 6); s.feed("\u{1b}]133;A\u{7}% \u{1b}]633;E;make\u{7}make\r\n\u{1b}]133;C\u{7}one\r\n"); let d = s.pack(), n = Session(cols: 80, rows: 6), gone = expectation(description: "gone"); n.ended = { _ in gone.fulfill() }
    n.resume(Keeper.Kept(id: "a", terminal: -1, note: d, printed: Data("two\r\n\u{1b}[6n\u{1b}]133;D;2\u{7}".utf8), lost: true, ended: true)); XCTAssertEqual(n.lastCommand?.command, "make"); XCTAssertEqual(n.lastCommand?.exit, 2); XCTAssertTrue(n.prompted)
    let t = n.allText; XCTAssertTrue(t.contains("one\n") && t.contains("is missing here.") && t.contains("two"), t); wait(for: [gone], timeout: 3)
  }
  func testNotesThatMakeNoSenseEndTheTerminal() { for d in [Data(), Data([1, 2]), Data([255, 255, 255, 255, 1]), Data([2, 0, 0, 0, 123, 125])] { XCTAssertNil(Session.opened(d)) } }
  /// The helper itself: a terminal goes to it, Irbis goes away, and the next one gets the terminal with what was printed. Files of helpers that are gone are cleaned up.
  func testTheHelperKeepsATerminal() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, room = NSTemporaryDirectory() + "irbis-room-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: room) }
    var k: Keeper? = try XCTUnwrap(Keeper(program: root + "/build/IrbisDriver.app/Contents/MacOS/nokto-keep", room: room)); XCTAssertFalse(Keeper.waits(room))
    let s = Session(cols: 80, rows: 10); try s.start(shell: "/bin/sh", cwd: "/", env: ["PS1": "$ ", "PATH": "/bin:/usr/bin"]); let end = Date().addingTimeInterval(5); while !s.allText.contains("$"), Date() < end { usleep(20_000) }
    s.send("sleep 0.4; echo la''ter; X=5\n"); usleep(150_000); k!.add("one", s.terminal!, s.note()); k!.note("one", s.pack()); k!.leave(); k = nil; usleep(700_000); XCTAssertTrue(Keeper.waits(room)); let (l, done) = Keeper.waiting(room); XCTAssertEqual(l.map(\.id), ["one"]); XCTAssertTrue(String(decoding: l[0].printed, as: UTF8.self).contains("later")); done(); usleep(100_000); XCTAssertFalse(Keeper.waits(room))
    let n = Session(cols: 80, rows: 10); n.resume(l[0]); XCTAssertTrue(n.allText.contains("later")); XCTAssertFalse(n.allText.contains("closed unexpectedly")); n.send("echo $X$X\n"); let e = Date().addingTimeInterval(5); while !n.allText.contains("55"), Date() < e { usleep(20_000) }; XCTAssertTrue(n.allText.contains("55"), n.allText); XCTAssertNil(n.runs)
    try "x".write(toFile: Keeper.doors(room)! + "/stale", atomically: true, encoding: .utf8); XCTAssertEqual(Keeper.waiting(room).all.count, 0); n.hangUp()
  }
}
