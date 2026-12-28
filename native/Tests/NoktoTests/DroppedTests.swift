import XCTest
@testable import NoktoCore

/// Files and pictures on their way into a terminal, and tabs that were closed.
final class DroppedTests: XCTestCase {
  /// Whatever a file is called, a shell sees one word, and that word is the file.
  func testAPathIsOneWordInEveryShell() throws {
    for n in ["a.png", "Screenshot 2026-12-28 at 3.30.12\u{202F}PM.png", "it's $HOME `id` \"x\".txt", "a;rm -rf b&c|d>e<f(g){h}[i]*?!#~\\j", "-n", "ü é 日本.md", "two\nlines; echo no\t.txt", "=ls", "a'\\\n'b"] {
      for sh in ["/bin/zsh", "/bin/bash"] { let r = try Exec.run(sh, ["-c", "printf '<%s>' " + Dropped.words(["/x/" + n, "/y"])], cwd: "/", env: [:], timeout: 10); XCTAssertEqual(String(decoding: r.out, as: UTF8.self), "</x/\(n)></y>", sh) }
    }
    XCTAssertEqual(Dropped.words(["/a b.png"]), "/a\\ b.png "); XCTAssertFalse(Dropped.word("/a\nb").contains("\n"))
  }
  func testAPictureIsKeptWhereOnlyYouCanReadIt() throws {
    let d = try tempFolder([:]) + "/pictures", at = Date(timeIntervalSince1970: 1_800_000_000), a = try Dropped.keep(Data([1]), in: d, at: at), b = try Dropped.keep(Data([2]), in: d, at: at)
    XCTAssertNotEqual(a, b); XCTAssertTrue(b.hasSuffix("-2.png"), b); XCTAssertEqual(FileManager.default.contents(atPath: a), Data([1])); let mode = { (p: String) in (try FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as? Int) }; XCTAssertEqual(try mode(a), 0o600); XCTAssertEqual(try mode(d), 0o700)
  }
  /// The file behind the small picture after a screenshot is gone seconds later.
  func testAFleetingScreenshotIsCopied() throws {
    let d = try tempFolder(["TemporaryItems/NSIRD_x/Shot 1.png": "png", "own/Shot 1.png": "own"]), to = d + "/kept", p = Dropped.stay(d + "/TemporaryItems/NSIRD_x/Shot 1.png", in: to); XCTAssertEqual(p, to + "/Shot 1.png"); XCTAssertEqual(Disk.read(p), "png")
    XCTAssertEqual(Dropped.stay(d + "/own/Shot 1.png", in: to), d + "/own/Shot 1.png"); XCTAssertEqual(Dropped.stay(d + "/TemporaryItems/none.png", in: to), d + "/TemporaryItems/none.png")
  }

  // ---- tabs ----

  func testANameOfYourOwnAndOldFiles() throws {
    var t = Tab(title: "zsh", root: .term(id: "a", folder: "/x")); XCTAssertEqual(t.shown, "zsh"); t.call("  my \n server\u{7} "); XCTAssertEqual(t.shown, "my server"); t.title = "npm run"; XCTAssertEqual(t.shown, "my server"); t.call(" "); XCTAssertEqual(t.shown, "npm run"); t.call("npm run"); XCTAssertNil(t.name); t.call(String(repeating: "x", count: 90)); XCTAssertEqual(t.shown.count, 60)
    let old = try JSONDecoder().decode(Tab.self, from: Data(#"{"id":"1","title":"shop","root":{"term":{"id":"a","folder":"/x"}}}"#.utf8)); XCTAssertNil(old.name); t.name = "kept"; XCTAssertEqual(try JSONDecoder().decode(Tab.self, from: JSONEncoder().encode(t)).name, "kept")
  }
  func testWhatWasClosedGoesBackWhereItWas() {
    func term(_ i: String, _ f: String = "/x") -> Layout { .term(id: i, folder: f) }; func empty() -> Tab { Tab(title: "new", root: term("new")) }
    let split = Layout.split(row: true, ratio: 0.3, a: term("b"), b: .split(row: false, ratio: 0.6, a: term("c"), b: term("d"))), start = Tabs(list: [Tab(id: "1", title: "one", root: term("a")), Tab(id: "2", title: "two", name: "mine", root: split), Tab(id: "3", title: "three", root: term("e"))], active: "2", pane: "c")
    // A split, while the rest of its tab went on in another folder.
    var t = start; let one = Gone(["c"], room: "/x", tabs: t, talks: [:])!; t.remove("c", or: empty); t.list[1].root = t.list[1].root.map("d") { _ in term("d", "/other") }!; t.active = "1"; t.pane = "a"; one.back(in: &t); XCTAssertEqual(t.list[1].root, .split(row: true, ratio: 0.3, a: term("b"), b: .split(row: false, ratio: 0.6, a: term("c"), b: term("d", "/other")))); XCTAssertEqual([t.active, t.pane], ["2", "c"]); XCTAssertTrue(t.sound)
    // A whole tab, with its splits and its name.
    t = start; let all = Gone(["b", "c", "d"], room: "/x", tabs: t, talks: [:])!; for i in ["b", "c", "d"] { t.remove(i, or: empty) }; XCTAssertEqual(t.list.count, 2); all.back(in: &t); XCTAssertEqual(t.list, start.list); XCTAssertEqual(t.pane, "b")
    // The rest of its tab changed since: then it gets a tab of its own.
    t = start; let gone = Gone(["c"], room: "/x", tabs: t, talks: [:])!; t.remove("c", or: empty); t.remove("d", or: empty); gone.back(in: &t); XCTAssertEqual(t.list.map(\.id).prefix(1), ["1"]); XCTAssertEqual(t.list.count, 4); XCTAssertEqual(t.list[1].root, term("c")); XCTAssertNil(t.list[1].name); XCTAssertEqual(t.pane, "c"); XCTAssertTrue(t.sound)
    XCTAssertNil(Gone(["nobody"], room: "/x", tabs: t, talks: [:]))
  }
}
