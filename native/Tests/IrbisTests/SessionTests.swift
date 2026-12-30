import XCTest
@testable import IrbisCore

final class SessionTests: XCTestCase {
  func rows(_ s: Session, all: Bool = false) -> (Frame, [Int: [Cell]], [Int: ClosedRange<Int>]) { var r: [Int: [Cell]] = [:], sel: [Int: ClosedRange<Int>] = [:]; let f = s.frame(all: all) { y, c, x in r[y] = c; sel[y] = x }; return (f, r, sel) }
  func text(_ c: [Cell]) -> String { String(String.UnicodeScalarView(c.map { Unicode.Scalar($0.code == 0 ? 32 : $0.code)! })).trimmingCharacters(in: .whitespaces) }

  func testColorsAndStyles() {
    let s = Session(cols: 40, rows: 5); s.feed("a\u{1b}[1;31mred\u{1b}[0m \u{1b}[38;2;1;2;3;44mx\u{1b}[0m\u{1b}[4;7mu\u{1b}[0m"); let (f, r, _) = rows(s), l = r[0]!
    XCTAssertTrue(f.full); XCTAssertEqual(text(l), "ared xu"); XCTAssertNil(l[0].fg); XCTAssertEqual(l[1].fg, RGB(0xFF6B5E)); XCTAssertTrue(l[1].bold); XCTAssertEqual(l[5].fg, RGB(0x010203)); XCTAssertEqual(l[5].bg, RGB(0x5B9DFF)); XCTAssertTrue(l[6].inverse); XCTAssertEqual(l[6].underline, 1)
  }
  func testOnlyChangedRowsAreHandedOver() {
    let s = Session(cols: 20, rows: 10); s.feed("one\r\ntwo\r\n"); _ = rows(s); let (idle, none, _) = rows(s); XCTAssertFalse(idle.changed); XCTAssertTrue(none.isEmpty)
    s.feed("three"); let (f, r, _) = rows(s); XCTAssertTrue(f.changed); XCTAssertFalse(f.full); XCTAssertEqual(text(r[2]!), "three"); XCTAssertNil(r[0]); XCTAssertEqual(f.cursor.x, 5)
  }
  func testWideAndJoinedCharacters() { let s = Session(cols: 20, rows: 3); s.feed("漢e\u{301}👩‍👩‍👧"); let l = rows(s).1[0]!; XCTAssertTrue(l[0].wide); XCTAssertEqual(l[2].cluster, "e\u{301}"); XCTAssertEqual(l[3].cluster, "👩‍👩‍👧"); XCTAssertTrue(l[3].wide) }
  func testResizeReflowsLongLines() { let s = Session(cols: 20, rows: 5); s.feed("abcdefghijklmnopqrst"); s.resize(cols: 10, rows: 5, cellW: 8, cellH: 16); XCTAssertEqual(text(rows(s).1[1]!), "klmnopqrst"); s.resize(cols: 20, rows: 5, cellW: 8, cellH: 16); XCTAssertEqual(text(rows(s).1[0]!), "abcdefghijklmnopqrst") }
  func testSelectionAndCopy() {
    let s = Session(cols: 12, rows: 5); s.feed("hello world this wraps\r\nnext  \r\n"); s.beginSelection(x: 7, y: 0, unit: .word); XCTAssertEqual(s.selectedText, "world")
    s.beginSelection(x: 0, y: 0, unit: .cell); XCTAssertNil(s.selectedText); s.extendSelection(x: 3, y: 2, unit: .cell); XCTAssertEqual(s.selectedText, "hello world this wraps\nnext"); XCTAssertEqual(rows(s).2[1], 0...11)
    s.beginSelection(x: 1, y: 1, unit: .line); XCTAssertEqual(s.selectedText, "hello world this wraps"); s.clearSelection(); XCTAssertNil(s.selectedText)
  }
  func testKeys() {
    let s = Session(cols: 20, rows: 5); func k(_ c: UInt16, _ t: String = "", _ u: UInt32 = 0, _ m: Mods = []) -> String { String(decoding: s.key(c, text: t, unshifted: u, mods: m), as: UTF8.self) }
    XCTAssertEqual(k(0, "a", 97), "a"); XCTAssertEqual(k(0, "A", 97, .shift), "A"); XCTAssertEqual(k(8, "", 99, .ctrl), "\u{3}"); XCTAssertEqual(k(36), "\r"); XCTAssertEqual(k(51), "\u{7f}"); XCTAssertEqual(k(53), "\u{1b}"); XCTAssertEqual(k(126), "\u{1b}[A"); XCTAssertEqual(k(48, "", 0, .shift), "\u{1b}[Z"); XCTAssertEqual(k(11, "b", 98, .alt), "\u{1b}b")
    s.feed("\u{1b}[?1h"); XCTAssertEqual(k(126), "\u{1b}OA")
  }
  func testPaste() { let s = Session(cols: 20, rows: 5); XCTAssertTrue(s.pasteIsSafe("ls")); XCTAssertFalse(s.pasteIsSafe("ls\nrm x")); s.feed("\u{1b}[?2004h"); XCTAssertTrue(s.pasteIsSafe("a\nb")); XCTAssertEqual(String(decoding: s.paste("a\u{1b}[201~b"), as: UTF8.self).components(separatedBy: "\u{1b}[201~").count, 2) }
  func testScrollbackIsCapped() { let s = Session(cols: 100, rows: 30, scrollbackBytes: 5_000_000); let line = String(repeating: "x", count: 90) + "\r\n"; for _ in 0..<400 { s.feed(String(repeating: line, count: 500)) }; XCTAssertLessThan(s.memory, 7_000_000); while s.compress() {}; XCTAssertLessThan(s.memory, 7_000_000) }
  func testRealShell() throws {
    let s = Session(cols: 80, rows: 24), done = expectation(description: "exit"); let home = NSTemporaryDirectory() + "irbis-\(getpid())"; try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: home) }
    var code: Int32 = -1; s.ended = { code = $0; done.fulfill() }; try s.start(shell: "/bin/zsh", cwd: "/tmp", env: ["HOME": home, "PATH": "/usr/bin:/bin", "TERM": "xterm-256color"]); s.send("tty; stty size; echo $PWD $((40+2)); exit 7\r"); wait(for: [done], timeout: 10); Thread.sleep(forTimeInterval: 0.1)
    XCTAssertEqual(code, 7); XCTAssertTrue(s.allText.contains("/dev/ttys")); XCTAssertTrue(s.allText.contains("24 80")); XCTAssertTrue(s.allText.contains("/tmp 42"), s.allText)
  }
  func testClosingEndsTheShell() throws { var s: Session? = Session(cols: 80, rows: 24); let gone = expectation(description: "gone"); s!.ended = { _ in gone.fulfill() }; try s!.start(shell: "/bin/sh", cwd: "/", env: ["PATH": "/usr/bin:/bin"]); s!.send("sleep 300\r"); Thread.sleep(forTimeInterval: 0.5); s!.hangUp(); wait(for: [gone], timeout: 5); s = nil }
  func testShellControlsItsTerminal() throws {
    let s = Session(cols: 80, rows: 24); try s.start(shell: "/bin/sh", cwd: "/", env: ["PATH": "/usr/bin:/bin"]); defer { s.hangUp() }
    s.send("sleep 30; echo code $?\r"); Thread.sleep(forTimeInterval: 0.6); s.send("\u{3}"); Thread.sleep(forTimeInterval: 0.4); s.send("trap 'echo resized' WINCH; echo after\r"); Thread.sleep(forTimeInterval: 0.3)
    s.resize(cols: 60, rows: 20, cellW: 8, cellH: 16); Thread.sleep(forTimeInterval: 0.2); s.send("\r"); Thread.sleep(forTimeInterval: 0.3); XCTAssertTrue(s.allText.contains("\nafter"), s.allText); XCTAssertTrue(s.allText.contains("resized\n"), s.allText)
  }
  func testMissingShellIsReported() { let s = Session(cols: 80, rows: 24); XCTAssertThrowsError(try s.start(shell: "/bin/none", cwd: "/", env: [:])) { XCTAssertEqual(($0 as? Pty.Failed)?.code, ENOENT) } }

  // ---- commands ----
  private let shell = "\u{1b}]7;file://mac/tmp/my%20app\u{7}\u{1b}]133;A\u{7}$ node app.js\r\n\u{1b}]633;E;node app.js\u{7}\u{1b}]133;C\u{7}"
  private let crash = "/tmp/my app/app.js:4\r\n  return user.name\r\n              ^\r\n\r\nTypeError: Cannot read properties of undefined (reading 'name')\r\n    at greet (/tmp/my app/app.js:4:15)\r\n    at Object.<anonymous> (/tmp/my app/app.js:6:1)\r\n\r\nNode.js v24.1.0\r\n"
  func testCommandsAreFollowedAndErrorsCanBePointedAt() {
    let s = Session(cols: 60, rows: 30); s.feed(shell + crash); XCTAssertEqual(s.lastCommand?.command, "node app.js"); XCTAssertNil(s.lastCommand?.exit); s.feed("\u{1b}]133;D;1\u{7}$ "); XCTAssertEqual(s.lastCommand?.exit, 1); XCTAssertEqual(s.cwd, "/tmp/my app")
    let e = s.spots(); XCTAssertEqual(e.count, 1); let i = e[0].item; XCTAssertEqual(i.command, "node app.js"); XCTAssertEqual(i.exitCode, 1); XCTAssertEqual(i.cwd, "/tmp/my app"); XCTAssertEqual(i.line, 4); XCTAssertTrue(i.log!.contains("Node.js v24")); XCTAssertFalse(i.log!.contains("$ node")); XCTAssertTrue(e[0].rows.lowerBound >= 1)
  }
  /// What an agent reads from a tab: not the shell's welcome text, and after waiting only the last command.
  func testTheLastLinesLeaveOutTheWelcome() {
    let s = Session(cols: 60, rows: 12), run = { (c: String, out: String) in "\u{1b}]133;A\u{7}$ \u{1b}]633;E;\(c)\u{7}\(c)\r\n\u{1b}]133;C\u{7}\(out)\r\n\u{1b}]133;D;0\u{7}" }
    s.feed("WELCOME\r\n"); XCTAssertEqual(s.tail(20), "WELCOME", "nothing ran yet"); s.feed(run("one", "first")); XCTAssertFalse(s.tail(20).contains("WELCOME")); XCTAssertTrue(s.tail(20).contains("first")); s.feed(run("two", "second"))
    XCTAssertTrue(s.tail(20).contains("first")); let l = s.tail(20, last: true); XCTAssertFalse(l.contains("first"), l); XCTAssertTrue(l.contains("second")); s.feed(run("many", (0..<200).map { "line \($0)" }.joined(separator: "\r\n"))); XCTAssertEqual(s.tail(3, last: true), "line 197\nline 198\nline 199")
  }
  func testMarksSplitAtEveryByteStillCount() { let whole = Array((shell + "hi\r\n\u{1b}]133;D;3\u{1b}\\").utf8); for cut in 1..<whole.count { let s = Session(cols: 60, rows: 10); Array(whole[..<cut]).withUnsafeBytes { s.feed($0) }; Array(whole[cut...]).withUnsafeBytes { s.feed($0) }; XCTAssertEqual(s.lastCommand?.exit, 3, "\(cut)"); XCTAssertEqual(s.lastCommand?.command, "node app.js"); XCTAssertTrue(s.allText.contains("hi")) } }
  func testCommandsSurviveClearScrollAndResize() {
    var s = Session(cols: 60, rows: 12); s.feed(shell + "\u{1b}[H\u{1b}[2J\u{1b}[3J" + crash + "\u{1b}]133;D;1\u{7}$ "); XCTAssertEqual(s.spots().first?.item.command, "node app.js", "clear")
    s = Session(cols: 60, rows: 12); s.feed(shell + (0..<200).map { "line \($0)\r\n" }.joined() + crash + "\u{1b}]133;D;1\u{7}$ "); XCTAssertEqual(s.spots().first?.item.command, "node app.js", "scroll"); XCTAssertTrue(s.spots()[0].item.log!.contains("line 3\n"))
    s.resize(cols: 25, rows: 20, cellW: 8, cellH: 16); XCTAssertEqual(s.spots().first?.item.title?.contains("reading 'name'"), true, "a wrapped line is one line")
  }
  func testSelectionIsASpotAndFullScreenProgramsAreNot() { let s = Session(cols: 60, rows: 12); s.feed("alpha beta\r\n" + crash); s.beginSelection(x: 7, y: 0, unit: .word); XCTAssertEqual(s.spots().first?.item.text, "beta"); s.feed("\u{1b}[?1049h" + crash); XCTAssertTrue(s.spots().allSatisfy { $0.item.kind != .error }) }
  func testDiffFoldsAndMarksWords() {
    let same = (1...20).map { " line \($0)" }.joined(separator: "\n"), d = "diff --git a/x.js b/x.js\n--- a/x.js\n+++ b/x.js\n@@ -1,41 +1,42 @@\n\(same)\n-const a = total(items)\n+const a = total(items, 2)\n+const b = 1\n\(same)\n", r = DiffRow.rows(d), l = Diff.lines(r, beside: false)
    XCTAssertEqual(l.map(\.kind), [.file, .fold] + Array(repeating: .line, count: 9) + [.fold]); XCTAssertEqual(l[0].added, 2); XCTAssertEqual(l[0].removed, 1); XCTAssertEqual(l[1].hidden, 17); XCTAssertEqual(l[11].hidden, 17); XCTAssertEqual(l[2].right?.text, "line 18")
    XCTAssertEqual(l[5].left?.marks, []); let new = l[6].right!; XCTAssertEqual(new.marks.map { String(Array(new.text)[$0]) }, [", 2"]); XCTAssertEqual(l[7].right?.marks, [])
    let b = Diff.lines(r, beside: true); XCTAssertEqual(b[5].left?.text, "const a = total(items)"); XCTAssertEqual(b[5].right?.text, "const a = total(items, 2)"); XCTAssertNil(b[6].left); XCTAssertEqual(b[2].left?.number, 18); XCTAssertEqual(b[7].left?.number, 22); XCTAssertEqual(b[7].right?.number, 23)
    let open = Diff.lines(r, beside: false, open: [l[1].fold!]); XCTAssertEqual(open.count, l.count + 16); XCTAssertEqual(open.filter { $0.kind == .fold }.count, 1)
    let (x, y) = Diff.words("the quick brown fox", "completely different words here"); XCTAssertTrue(x.isEmpty && y.isEmpty, "a line that is all new gets no marks"); let (p, q) = Diff.words("let old = 1", "let new = 1"); XCTAssertEqual(p, [4..<7]); XCTAssertEqual(q, [4..<7])
    // A short diff has no lines to open, only a count of what it leaves out.
    let short = Diff.lines(DiffRow.rows("diff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -10,2 +10,2 @@\n same\n-old\n+new\n"), beside: false); XCTAssertEqual(short[1].hidden, 9); XCTAssertNil(short[1].fold)
  }
  func testJumpToEarlierOutput() {
    let s = Session(cols: 40, rows: 6); var at: [Double] = []; s.commandStarted = { at.append($2) }; func run(_ c: String, _ out: String, _ code: Int) { s.feed("\u{1b}]133;A\u{7}$ \u{1b}]633;E;\(c)\u{7}\u{1b}]7;file://h/tmp\u{7}\(c)\r\n\u{1b}]133;C\u{7}\(out)\u{1b}]133;D;\(code)\u{7}") }; run("one", "first out\r\n", 1); Thread.sleep(forTimeInterval: 0.01); run("two", (1...40).map { "n\($0)\r\n" }.joined(), 0); RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    guard at.count == 2 else { return XCTFail("\(at)") }; XCTAssertTrue(s.jump(to: at[0])); XCTAssertFalse(s.jump(to: 5), "output that is gone")
  }
  func testDiffRows() { let r = DiffRow.rows("diff --git a/a.js b/a.js\nindex 1..2 100644\n--- a/a.js\n+++ b/a.js\n@@ -1,2 +1,2 @@ f()\n same\n-old\n+new\n\\ No newline\n"); XCTAssertEqual(r.map(\.kind), [.file, .hunk, .same, .del, .add]); XCTAssertEqual(r.map(\.number), [nil, 1, 1, 2, 2]); XCTAssertEqual(r[0].text, "a.js") }

  func testARepeatedErrorIsOneTargetAndTheLastOneCounts() {
    let s = Session(cols: 80, rows: 40), t = "✖ adds up (0.5ms)\r\n  TypeError: x is undefined\r\n      at total (/a/cart.js:4:39)\r\n"; s.feed("\u{1b}]633;E;npm test\u{7}\u{1b}]133;C\u{7}" + t + "\r\nℹ tests 1\r\n\r\n✖ failing tests:\r\n\r\ntest at cart.test.js:5:1\r\n" + t + "\u{1b}]133;D;1\u{7}$ ")
    let e = s.spots(); XCTAssertEqual(e.count, 1, "\(e.map(\.item.label))"); XCTAssertGreaterThan(e.first?.rows.lowerBound ?? 0, 5)
  }

  private func look(_ s: Session, _ w: String) -> (Int?, Int) { var r: (Int?, Int) = (nil, 0); let e = expectation(description: w); s.find(w) { r = ($0, $1); e.fulfill() }; wait(for: [e], timeout: 5); return r }
  private func step(_ s: Session, _ older: Bool) -> (Int?, Int) { var r: (Int?, Int) = (nil, 0); let e = expectation(description: "step"); s.findStep(older: older) { r = ($0, $1); e.fulfill() }; wait(for: [e], timeout: 5); return r }
  func testSearchGoesThroughScrollbackBothWays() {
    let s = Session(cols: 40, rows: 10); s.feed("first Needle here\r\n" + (1...3000).map { "line \($0)\r\n" }.joined() + "last needle\r\n"); var r = look(s, "needle"); XCTAssertEqual(r.0, 0); XCTAssertEqual(r.1, 2); XCTAssertEqual(s.selectedText, "needle")
    r = step(s, true); XCTAssertEqual(r.0, 1); XCTAssertEqual(s.selectedText, "Needle"); r = step(s, true); XCTAssertEqual(r.0, 0, "it starts over"); r = step(s, false); XCTAssertEqual(r.0, 1)
    r = look(s, "nothing like it"); XCTAssertEqual(r.1, 0); XCTAssertNil(s.selectedText); while s.compress() {}; r = look(s, "line 1234"); XCTAssertEqual(r.1, 1, "packed scrollback is searched too"); s.endFind()
  }
  func testSearchWhileOutputGoesOn() {
    let s = Session(cols: 80, rows: 24), done = expectation(description: "out"); DispatchQueue.global().async { for i in 0..<20_000 { s.feed("row \(i) of plenty\r\n") }; done.fulfill() }
    for w in ["row 1", "plenty", "", "row 199", "of"] { _ = look(s, w); _ = step(s, true) }; wait(for: [done], timeout: 20); XCTAssertEqual(look(s, "row 19999").1, 1); s.endFind(); s.find("x") { _, _ in }
  }
  func testLinks() {
    let s = Session(cols: 30, rows: 12); s.feed("see https://a.dev/x_(y), ok\r\n(http://b.dev/p?q=1&r=2).\r\nhttps://long.dev/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/end next\r\n\u{1b}]8;;https://real.dev/z\u{1b}\\click me\u{1b}]8;;\u{1b}\\ \u{1b}]8;;file:///etc/passwd\u{1b}\\bad\u{1b}]8;;\u{1b}\\\r\n漢字 https://c.dev/é done\r\nftp://no.dev javascript:alert(1)")
    XCTAssertEqual(s.link(x: 6, y: 0), .init(url: "https://a.dev/x_(y)", spans: [0: 4...22], hidden: false)); XCTAssertNil(s.link(x: 23, y: 0), "the comma is not part of it"); XCTAssertNil(s.link(x: 1, y: 0)); XCTAssertEqual(s.link(x: 5, y: 1)?.url, "http://b.dev/p?q=1&r=2")
    let l = s.link(x: 3, y: 3); XCTAssertEqual(l?.url, "https://long.dev/" + String(repeating: "a", count: 31) + "/end"); XCTAssertEqual(l?.spans, [2: 0...29, 3: 0...21]); XCTAssertEqual(s.link(x: 5, y: 2), l)
    XCTAssertEqual(s.link(x: 0, y: 4), .init(url: "https://real.dev/z", spans: [4: 0...7], hidden: true)); XCTAssertNil(s.link(x: 10, y: 4), "only web addresses"); XCTAssertEqual(s.link(x: 6, y: 5)?.spans, [5: 5...19]); XCTAssertNil(s.link(x: 2, y: 6)); XCTAssertNil(s.link(x: 15, y: 6)); XCTAssertNil(s.link(x: 99, y: 99))
  }
}
