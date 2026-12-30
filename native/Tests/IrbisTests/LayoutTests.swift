import AppKit
import XCTest
@testable import IrbisCore

final class LayoutTests: XCTestCase {
  func testIcons() {
    for (f, i) in ["a.py": "mark-python", "a.js": "mark-javascript", "b.ts": "mark-typescript", "b.tsx": "mark-react", "A.swift": "mark-swift", "a.json": "mark-json", "package.json": "mark-npm", "Cargo.lock": "mark-rust", "vite.config.ts": "mark-vitejs", ".eslintrc.json": "mark-eslint", "tsconfig.json": "mark-typescript", "tsconfig.app.json": "mark-typescript", ".env": "braces", ".env.local": "braces", ".whateverrc": "braces", "x.yml": "mark-yaml", "README.md": "mark-markdown", "CLAUDE.md": "logo-claude", "docs/claude.local.md": "logo-claude", "GEMINI.md": "logo-gemini", "AGENTS.md": "bot", "my-agents.md": "mark-markdown", "n.ipynb": "mark-jupyter", "p.PNG": "image", "d.csv": "database", "run.sh": "mark-bash", ".zshrc": "mark-zsh", "cart.test.js": "mark-javascript", "test_cart.py": "mark-python", "Dockerfile": "mark-docker", "Dockerfile.dev": "mark-docker", "docker-compose.yml": "mark-docker", "compose.yaml": "mark-docker", ".gitignore": "mark-git", "LICENSE": "scale", "Geist-LICENSE.txt": "scale", "what.xyz": "file", "Makefile": "file", "src/deep/a.py": "mark-python"] { XCTAssertEqual(FileIcon.name(f), i, f) }
    XCTAssertEqual(FileIcon.name("src", dir: true), "folder"); XCTAssertEqual(FileIcon.name("src", dir: true, open: true), "folder-open")
  }
  func testEveryIconIsDrawnAndNoneComesFromApple() throws {
    let dir = AppTests.root + "/Sources/", names = try FileManager.default.subpathsOfDirectory(atPath: dir).filter { $0.hasSuffix(".swift") }, code = names.compactMap { Disk.read(dir + $0) }.joined(), set = Disk.read(dir + "Irbis/Icons.swift")!
    XCTAssertFalse(code.contains("systemSymbolName")); let used = Set(Rx(#"T\.icon\("([a-z0-9-]+)""#).all(code).compactMap { $0[1] } + ["braces", "image", "database", "square-terminal", "flask-conical", "git-branch", "scale", "bot", "file", "folder", "folder-open", "wrench", "hammer", "circle-question-mark"])
    for i in used { XCTAssertTrue(set.contains("\"\(i)\": #"), i) }; XCTAssertTrue(Disk.read(AppTests.root + "/build/Irbis.app/Contents/Resources/icons/LUCIDE-LICENSE.txt")?.contains("ISC License") == true)
  }
  /// Every logo a file can get is there and can be drawn, nothing else is, and no ending has two of them.
  func testLogosOfFiles() throws {
    let dir = AppTests.root + "/Resources/logos/files/", have = Set(try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".svg") }.map { "mark-" + $0.dropLast(4) }); XCTAssertEqual(FileIcon.marks.subtracting(have), []); XCTAssertEqual(have.subtracting(FileIcon.marks), [])
    for m in have { let t = Disk.read(dir + m.dropFirst(5) + ".svg")!; XCTAssertLessThan(t.count, 200_000); XCTAssertGreaterThan(NSImage(data: Data(t.utf8))?.size.width ?? 0, 0, m); XCTAssertNil(t.range(of: "<script|<image|<foreignObject| on[a-z]+=", options: .regularExpression), m) }
    let said = Rx(#""[a-z0-9-]+": "([^"]+)""#).all(Disk.read(AppTests.root + "/Sources/IrbisCore/FileIcon.swift")!).compactMap { $0[1] }.flatMap { $0.split(separator: " ") }; XCTAssertGreaterThan(said.count, 200); XCTAssertEqual(Dictionary(grouping: said) { $0 }.filter { $1.count > 1 }.keys.sorted(), [])
    XCTAssertTrue(Disk.read(AppTests.root + "/build/Irbis.app/Contents/Resources/logos/files/DEVICON-LICENSE.txt")?.contains("MIT License") == true)
  }
  /// "Set up git here" in a folder with files: none of them is listed twice.
  func testBeforeTheFirstCommitNoFileIsListedTwice() throws {
    let d = try tempFolder(["src/a.js": "1\n", "b.js": "1\n", ".DS_Store": "x"]), p = try Project(d); try p.setUpGit(); let done = expectation(description: "git"); p.changed = { if p.git != nil { done.fulfill() } }; done.assertForOverFulfill = false; p.refresh(); wait(for: [done], timeout: 10)
    XCTAssertEqual(try p.rows(open: [], shown: []).map(\.entry.name), ["src", "b.js"]); try Git.text(d, ["add", "b.js"]); try Git.text(d, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]); let more = expectation(description: "commit"); p.changed = { if p.git?.hasCommits == true { more.fulfill() } }; more.assertForOverFulfill = false; p.refresh(); wait(for: [more], timeout: 10)
    XCTAssertEqual(try p.rows(open: [], shown: []).map(\.entry.name), ["Changed", "src", "All files", "src", "b.js"], "and never .DS_Store")
  }
  /// 85 was the default, so nobody chose it. What somebody chose stays.
  func testTheNewSeeThroughReachesEveryone() throws {
    let see = { (s: String) throws -> Int in Store(try tempFolder(["settings.json": s])).settings.see }; XCTAssertEqual(Settings().see, 50); for old in [65, 85] { XCTAssertEqual(try see("{\"see\":\(old)}"), 50) }; XCTAssertEqual(try see(#"{"see":30}"#), 30); XCTAssertEqual(try see(#"{"see":85,"look":2}"#), 85, "chosen since")
  }
  func testFileRows() throws {
    let d = try tempFolder(["src/a.js": "1\n", "README.md": "r\n", ".gitignore": "node_modules\ndist\n", ".env": "x\n", "node_modules/x/i.js": "1\n", "dist/o.js": "1\n"]); try Git.text(d, ["init", "-q"]); try Git.text(d, ["add", "src", "README.md", ".gitignore"]); try Git.text(d, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]); try "2\n".write(toFile: d + "/src/a.js", atomically: true, encoding: .utf8)
    let p = try Project(d), done = expectation(description: "git"); p.changed = { done.fulfill() }; done.assertForOverFulfill = false; p.refresh(); wait(for: [done], timeout: 10)
    let show = { (r: [FileRow]) in r.map { x -> String in switch x.kind { case .changed(let c): return "\(c) \(x.entry.path)"; case .gap: return "- \(x.entry.name)"; case .hidden: return "[\(x.entry.name)]"; case .entry(let c): return String(repeating: " ", count: x.depth) + x.entry.name + (c.map { " \($0)" } ?? "") } } }
    XCTAssertEqual(show(try p.rows(open: [], shown: [])), ["- Changed", "M src/a.js", "A .env", "- All files", "src", "README.md", "[4 hidden]"]); XCTAssertEqual(show(try p.rows(open: ["src"], shown: [""])), ["- Changed", "M src/a.js", "A .env", "- All files", "src", " a.js M", "README.md", "[4 hidden]", "dist", "node_modules", ".env A", ".gitignore"])
    XCTAssertEqual(["UU", " D", "R ", "??", "MM", "A "].map(FileRow.letter), ["!", "D", "R", "A", "M", "A"])
  }
  func testRunsOfACommand() throws {
    let f = try tempFolder() + "/history.jsonl", h = History(f); for (i, c) in ["npm test", "ls", "npm test", "npm test"].enumerated() { h.start("t", c, i == 2 ? "/b" : "/a", at: Double(i)); h.end("t", Int32(i)) }; h.start("t", "npm test", "/a", at: 9)
    let got = expectation(description: "runs"); h.runs("npm test", "/a") { r in XCTAssertEqual(r.map(\.exit), [0, 3]); XCTAssertEqual(r.map(\.startedAt), [0, 3]); got.fulfill() }; wait(for: [got], timeout: 5)
  }
  let two = Layout.split(row: true, ratio: 0.5, a: .term(id: "a", folder: "/x"), b: .split(row: false, ratio: 0.25, a: .term(id: "b", folder: nil), b: .term(id: "c", folder: "/y")))
  func testPlacesFillTheSpaceWithoutOverlap() {
    let p = two.place(CGRect(x: 0, y: 36, width: 1001, height: 401)); XCTAssertEqual(p.terms.map(\.id), ["a", "b", "c"]); XCTAssertEqual(p.terms[0].rect, CGRect(x: 0, y: 36, width: 500, height: 401)); XCTAssertEqual(p.terms[1].rect, CGRect(x: 501, y: 36, width: 500, height: 100)); XCTAssertEqual(p.terms[2].rect, CGRect(x: 501, y: 137, width: 500, height: 300)); XCTAssertEqual(p.bars.map(\.path), [[], [true]])
  }
  func testRemovingGivesTheSpaceToTheNeighbor() { XCTAssertEqual(two.map("b") { _ in nil }, .split(row: true, ratio: 0.5, a: .term(id: "a", folder: "/x"), b: .term(id: "c", folder: "/y"))); XCTAssertNil(Layout.term(id: "a", folder: nil).map("a") { _ in nil }) }
  func testBarsMoveOnlyTheirOwnSplit() { let r = two.resized([true], 0.7).place(CGRect(x: 0, y: 0, width: 101, height: 101)); XCTAssertEqual(r.terms[0].rect.width, 50); XCTAssertEqual(r.terms[1].rect.height, 70); XCTAssertEqual(two.resized([], 5).place(CGRect(x: 0, y: 0, width: 101, height: 101)).terms[0].rect.width, 90) }
  func testTabsAreSavedAndDamagedFilesIgnored() throws {
    let d = NSTemporaryDirectory() + "irbis-tabs-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: d) }; let s = Store(d), t = Tabs(list: [Tab(id: "1", title: "x", root: two)], active: "1", pane: "c"); s.save(t, "/p"); XCTAssertEqual(s.tabs("/p"), t); XCTAssertNil(s.tabs("/q")); s.save(Tabs(list: [Tab(id: "1", title: "x", root: two)], active: "1", pane: "gone"), "/p"); XCTAssertNil(s.tabs("/p"))
    let f = d + "/tabs/" + (try FileManager.default.contentsOfDirectory(atPath: d + "/tabs"))[0]; try "{oops".write(toFile: f, atomically: true, encoding: .utf8); XCTAssertNil(s.tabs("/p"))
  }
  func testHistoryHidesSecretsAndSkipsSpacedCommands() throws {
    let d = NSTemporaryDirectory() + "irbis-hist-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    try Git.text(d, ["init", "-q"]); try "{}".write(toFile: d + "/package-lock.json", atomically: true, encoding: .utf8); try Git.text(d, ["add", "."]); try Git.text(d, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]); let h = History(d + "/h.jsonl")
    h.start("1", "API_TOKEN=abcdef123456789 npm test", d); h.end("1", 1); h.start("1", " private thing", d); h.end("1", 0); h.start("2", "npm run dev", d); h.flush(); let r = h.read()
    XCTAssertEqual(r.count, 2); XCTAssertEqual(r[0].command, "API_TOKEN=[hidden] npm test"); XCTAssertEqual(r[0].exit, 1); XCTAssertNotNil(r[0].endedAt); XCTAssertEqual(r[0].commit?.count, 40); XCTAssertEqual(r[0].lock?.count, 64); XCTAssertEqual(r[1].command, "npm run dev"); XCTAssertNil(r[1].exit)
    XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: d + "/h.jsonl")[.posixPermissions]) as? Int, 0o600)
  }

  func testOddSettingsStayUsable() throws {
    let h = try tempFolder(["settings.json": #"{"font":"Nope","fontSize":900,"lineHeight":-2,"scrollback":0,"colors":"Gone","budget":5,"new":1}"#]); defer { try? FileManager.default.removeItem(atPath: h) }
    let s = Store(h).settings; XCTAssertEqual(s.font, "Nope"); XCTAssertEqual(s.safeSize, 32); XCTAssertEqual(s.safeLine, 1); XCTAssertEqual(s.scrollbackBytes, 1_000_000); XCTAssertEqual(Theme.named(s.colors).ansi, Theme.irbis.ansi); XCTAssertTrue(s.closeWarning); XCTAssertEqual(Set(Theme.all.map(\.name)).count, 8); for t in Theme.all { XCTAssertEqual(t.theme.ansi.count, 16, t.name) }
  }
  func testColorsAndCursorChangeInAnOpenSession() {
    let t = Session(cols: 20, rows: 4); t.feed("\u{1b}[31mx"); func look() -> (RGB?, Frame) { var c: RGB?; let f = t.frame(all: true) { y, l, _ in if y == 0 { c = l[0].fg } }; return (c, f) }; XCTAssertEqual(look().0, Theme.irbis.ansi[1])
    var s = Settings(); s.colors = "Nord"; s.cursor = "Underline"; s.blink = true; t.apply(s); XCTAssertEqual(look().0, Theme.named("Nord").ansi[1]); XCTAssertEqual(look().1.cursor.style, 2); XCTAssertTrue(look().1.cursor.blinking); XCTAssertEqual(look().1.foreground, Theme.named("Nord").foreground)
    t.feed("\u{1b}[2 q"); t.apply(s); XCTAssertEqual(look().1.cursor.style, 1, "the program chose"); var rang = 0; let e = expectation(description: "bell"); t.bell = { rang += 1; e.fulfill() }; t.feed("\u{7}\u{7}\u{7}"); wait(for: [e], timeout: 2); XCTAssertEqual(rang, 1)
    XCTAssertEqual(t.key(0, text: "", unshifted: 97, mods: .alt), Data([27, 97])); s.optionKey = "Characters"; t.apply(s); XCTAssertEqual(t.key(0, text: "å", unshifted: 97, mods: []), Data("å".utf8))
  }

  func testFindingByAFewLetters() {
    func best(_ q: String, _ l: [String]) -> String? { let f = Fuzzy(q); return l.compactMap { s in f.score(s).map { ($0, s) } }.max { $0.0 < $1.0 }?.1 }
    let l = ["src/cart.js", "src/components/CartTotal.tsx", "docs/cartography/readme.md", "test/cart.test.js", "package.json"]; XCTAssertEqual(best("cart", l), "src/cart.js"); XCTAssertEqual(best("cartt", l), "src/components/CartTotal.tsx"); XCTAssertEqual(best("test cart", l), "test/cart.test.js"); XCTAssertEqual(best("CARTTOTAL", l), "src/components/CartTotal.tsx"); XCTAssertNil(best("xyz", l)); XCTAssertNil(best("cart xyz", l)); XCTAssertEqual(best("split r", ["Split Down", "Split Right", "Larger Text"]), "Split Right"); XCTAssertTrue(Fuzzy("  ").empty); XCTAssertNotNil(Fuzzy("é").score("café"))
    let many = (0..<60_000).map { "packages/app\($0 % 90)/src/features/thing\($0)/index.component.tsx" }, t = Date(), f = Fuzzy("thing 599 index"); XCTAssertGreaterThan(many.compactMap(f.score).count, 0); XCTAssertLessThan(Date().timeIntervalSince(t), 1.5, "60,000 files in a debug build")
  }
}
