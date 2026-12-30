import XCTest
@testable import IrbisCore

/// Runs the built app (build.sh driver) in a real window with real key and mouse events, a throwaway home and its own clipboard.
final class AppTests: XCTestCase {
  struct Failed: Error { let why: String }
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  func run(_ steps: [[Any]], home extra: [String: String] = [:], agent: Bool = false, env: [String: String] = [:], look: String? = nil, setup: ((String) throws -> Void)? = nil) throws -> [[String: Any]] {
    let home = NSTemporaryDirectory() + "irbis-app-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: home, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: home) }
    var files = extra; files[".zshrc"] = "PROMPT='%% '\n" + (extra[".zshrc"] ?? ""); files["steps"] = try (steps + [["quit"]]).map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
    for (n, t) in files { try t.write(toFile: home + "/" + n, atomically: true, encoding: .utf8) }
    // IRBIS_LOOK=Light runs the same tests on the light look.
    if let look = look ?? ProcessInfo.processInfo.environment["IRBIS_LOOK"] { let d = home + "/Library/Application Support/Irbis"; try fm.createDirectory(atPath: d, withIntermediateDirectories: true); try #"{"look": 2, "theme": "\#(look)"}"#.write(toFile: d + "/settings.json", atomically: true, encoding: .utf8) }
    let p = Process(); p.executableURL = URL(fileURLWithPath: Self.root + "/build/IrbisDriver.app/Contents/MacOS/Irbis"); p.environment = ["HOME": home, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "IRBIS_SCRIPT": home + "/steps", "IRBIS_OUT": home + "/out", "IRBIS_PROJECT": home, "USER": NSUserName()]
    if agent { let node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { fm.isExecutableFile(atPath: $0) } ?? LoginEnv.which("node")); p.environment!.merge(["IRBIS_FAKE_AGENT": (Self.root as NSString).deletingLastPathComponent + "/tests/fake-agent.mjs", "IRBIS_FAKE_NODE": node, "IRBIS_FAKE_DIR": home, "IRBIS_PROJECT": home + "/shop", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"]) { $1 } }
    p.environment!.merge(env) { $1 }; try setup?(home)
    try p.run(); let end = Date().addingTimeInterval(40); while p.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.02) }; if p.isRunning { p.terminate(); p.waitUntilExit(); throw Failed(why: "The app did not finish") }
    let out = try String(contentsOfFile: home + "/out", encoding: .utf8).split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    // Stops the test here. Going on would read results that are not there and crash the test itself.
    guard p.terminationReason == .exit else { throw Failed(why: "Irbis itself crashed with signal \(p.terminationStatus) after \(out.count) results. The report is in ~/Library/Logs/DiagnosticReports") }
    guard p.terminationStatus == 0 else { throw Failed(why: "The app ended with \(p.terminationStatus) after \(out.count) results") }; for o in out { if let f = o["failed"] { throw Failed(why: "\(f)\n\(o["text"] ?? "")") } }; return out
  }
  func shot(_ n: String) -> [Any] { try? FileManager.default.createDirectory(atPath: Self.root + "/build/shots", withIntermediateDirectories: true); return ["shot", Self.root + "/build/shots/\(n).png"] }
  let prompt: [Any] = ["until", "% ?$"]

  /// The first start after the update: the folder with the earlier name comes along, and nothing of it is left behind.
  func testTheFirstStartWithTheNewName() throws {
    var seen: [String: Any] = [:], left: [String] = []; let o = try run([["wait", 200], ["voice-home"], ["shell", "ls -1 \"$HOME/Library/Application Support\"; cat \"$HOME/Library/Application Support/Irbis/settings.json\""]], env: ["IRBIS_PROJECT": ""]) { h in
      let d = h + "/Library/Application Support/" + Move.before; for x in ["/one", "/Library/Application Support/" + Move.before] { try FileManager.default.createDirectory(atPath: h + x, withIntermediateDirectories: true) }
      try JSONSerialization.data(withJSONObject: ["projects": [h + "/one"], "see": 40]).write(to: URL(fileURLWithPath: d + "/settings.json")) }
    XCTAssertEqual(o[0]["home"] as? Bool, true); XCTAssertEqual((o[0]["rows"] as? [String])?.count, 1, "the project you had"); let t = o[1]["shell"] as! String, b = try XCTUnwrap(t.firstIndex(of: "{")); left = t[..<b].split(separator: "\n").map(String.init); seen = try JSONSerialization.jsonObject(with: Data(t[b...].utf8)) as! [String: Any]
    XCTAssertTrue(left.contains("Irbis")); XCTAssertFalse(left.contains(Move.before), "\(left)"); XCTAssertEqual(seen["see"] as? Int, 40)
  }

  /// The first screen: Return opens the project you had last, going back keeps its terminal, and a terminal needs no project.
  func testTheFirstScreen() throws {
    var home = ""; let o = try run([["wait", 200], ["voice-home"], ["cmd", "k"], ["cmd", "b"], ["key", "return"], prompt, ["state"], ["type", "echo still"], ["key", "return"], ["until", "still\n"], ["cmd", "H"], ["wait", 80], ["voice-home"], ["key", "escape"], ["until", "still\n"], ["cmd", "H"], ["key", "up"], ["key", "return"], prompt, ["type", "pwd"], ["key", "return"], ["until", "irbis-app-[^/]*\n"], ["cmd", "k"], ["state"], ["cmd", "H"], ["press", "New terminal, In your home folder"], ["until", "irbis-app-[^/]*\n"], ["cmd", "H"], ["cmd", "t"], ["tabs"]], env: ["IRBIS_PROJECT": ""]) { h in
      home = h; for d in ["one", "two"] { try FileManager.default.createDirectory(atPath: h + "/" + d, withIntermediateDirectories: true) }; let d = h + "/Library/Application Support/Irbis"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
      try JSONSerialization.data(withJSONObject: ["projects": [h + "/one", h + "/two"], "visited": [h + "/one": Date().timeIntervalSince1970 - 7200]]).write(to: URL(fileURLWithPath: d + "/settings.json")) }
    XCTAssertFalse(home.isEmpty); XCTAssertEqual(o[0]["home"] as? Bool, true); XCTAssertEqual(o[0]["rows"] as? [String], ["one, 2 hours ago", "two, " + ((home + "/two") as NSString).abbreviatingWithTildeInPath]); XCTAssertEqual(o[1]["project"] as? String, "one"); XCTAssertEqual(o[2]["home"] as? Bool, true)
    XCTAssertEqual(o[3]["point"] as? Bool, false, "nothing to point at without a project"); XCTAssertEqual((o[4]["titles"] as? [String])?.count, 1, "the terminal that was open comes back")
  }
  /// An agent you start yourself is listed too: what it works on, whether it waits for you, and a click brings its terminal back.
  func testAnAgentStartedInATerminalIsListed() throws {
    let turn = "Fix the cart total, Claude Code, your turn", busy = "Fix the cart total, Claude Code, working", o = try run([prompt, ["type", "vim-claude"], ["key", "return"], ["wait", 1400], ["state"], ["type", "claude"], ["key", "return"], ["guest", "Claude Code, Claude Code, your turn"], ["state"], ["type", "go"], ["key", "return"], ["guest", busy], ["press", "Agents"], ["wait", 200], ["state"], shot("guest-working"), ["cmd", "t"], prompt, ["state"], ["tabs"], ["guest", turn], ["wait", 100], ["state"], shot("guest-turn"), ["visit"], ["tabs"], ["type", "bye"], ["key", "return"], ["guest", ""], ["state"]], home: [".zshrc": "export PATH=$HOME/bin:$PATH\nalias vim-claude='echo claude'\n"]) { h in
      try FileManager.default.createDirectory(atPath: h + "/bin", withIntermediateDirectories: true); let f = h + "/bin/claude"
      try #"""
        #!/bin/sh
        printf '\033]0;✳ Claude Code\007ready\n'; read a; printf '\033]0;⠂ Fix the cart total\007'; i=0; while [ $i -lt 70 ]; do printf "\r$i "; sleep 0.1; i=$((i+1)); done; printf '\033]0;✳ Fix the cart total\007done\n'; read b
        """#.write(toFile: f, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f)
    }
    let list = { (i: Int) in o[i]["list"] as? [String] ?? [] }; XCTAssertEqual(list(0), [], "a word that only looks like an agent is not one"); XCTAssertEqual(list(1), ["# In your terminals 1", "Claude Code, Claude Code, your turn"]); XCTAssertEqual(list(3), ["# In your terminals 1", busy], "it goes on in the other tab")
    XCTAssertEqual(o[4]["active"] as? Int, 1); XCTAssertEqual(o[6]["active"] as? Int, 0, "the click went to its tab"); XCTAssertEqual(o[6]["focus"] as? Bool, true); XCTAssertEqual(list(7), [], "gone when it ends")
    let cub = { (i: Int) in ((o[i]["visitors"] as? [String])?.first ?? "").split(separator: " ").map(String.init) }, works = cub(2), turns = cub(5); XCTAssertEqual(works.last, "works", "its cub reads"); XCTAssertEqual(turns.last, "sits"); XCTAssertEqual(works.first, turns.first, "it stays the same cub"); XCTAssertNotNil(Cub.Cat(rawValue: works.first ?? ""))
  }
  /// The icons many prompts use are there without any font of yours.
  func testIconsInTheTerminal() throws {
    let o = try run([prompt, ["type", "sh icons.sh"], ["key", "return"], ["until", "END"], ["wait", 100], shot("icons"), ["text"]], home: ["icons.sh": "printf ' \\356\\202\\240 main  \\357\\204\\223  \\357\\201\\273  \\357\\204\\241  \\356\\230\\206  \\356\\236\\250  \\356\\230\\235  \\357\\222\\211  \\363\\260\\212\\242  \\363\\260\\214\\240  \\356\\202\\260 \\356\\202\\262 \\356\\202\\266 \\356\\202\\264\\nEND\\n'\n"]); XCTAssertTrue((o[0]["text"] as! String).contains("\u{F07B}"))
    XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root + "/build/IrbisDriver.app/Contents/Resources/SymbolsNerdFontMono-Regular.ttf"))
  }
  /// Who updated from Nokto still has the app in Nokto.app. Finder and the Dock call it Irbis all the same.
  func testTheOldFileShowsTheNewName() throws {
    let d = NSTemporaryDirectory() + "nokto-name-" + UUID().uuidString, fm = FileManager.default; defer { try? fm.removeItem(atPath: d) }; let from = Self.root + "/build/IrbisDriver.app/Contents"
    for n in ["Nokto", "Irbis"] {
      let to = d + "/\(n).app/Contents"; for x in ["/MacOS", "/Resources"] { try fm.createDirectory(atPath: to + x, withIntermediateDirectories: true) }; for x in ["/Info.plist", "/Resources/en.lproj", "/MacOS/Irbis"] { try fm.copyItem(atPath: from + x, toPath: to + x) }
      XCTAssertEqual(fm.displayName(atPath: d + "/\(n).app"), "Irbis"); XCTAssertEqual(Bundle(path: d + "/\(n).app")?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Irbis", "what macOS asks you for says Irbis")
    }
  }
  func testShellColorsAndTitle() throws {
    let o = try run([prompt, ["type", "sh colors.sh"], ["key", "return"], ["until", "END"], ["wait", 100], shot("colors"), ["text"]], home: ["colors.sh": #"""
      printf '\033]2;my title\007'; for i in 0 1 2 3 4 5 6 7; do printf "\033[3${i}m color$i \033[9${i}m bright \033[0;4${i}m  \033[0m"; done; echo
      i=0; while [ $i -lt 120 ]; do printf "\033[48;2;$((i*2));$((255-i*2));160m "; i=$((i+1)); done; printf '\033[0m\n'
      printf '\033[1mbold\033[0m \033[3mitalic\033[0m \033[1;3mboth\033[0m \033[2mfaint\033[0m \033[4munder\033[0m \033[4:2mdouble\033[0m \033[9mstrike\033[0m \033[7mreverse\033[0m\n'
      printf '┌──────┬──────┐ ╭────╮ ▁▂▃▄▅▆▇█ ░▒▓\n│ box  │ 漢字 │ │ ok │ 🙂 👩‍👩‍👧 é ✓ →\n└──────┴──────┘ ╰────╯ \356\202\260 \356\202\262 \356\202\264\nEND\n'
      """#]); XCTAssertEqual(o[0]["title"] as? String, "my title"); XCTAssertTrue((o[0]["text"] as! String).contains("👩‍👩‍👧"))
  }
  func testScrolling() throws { let o = try run([prompt, ["type", "seq 1 3000"], ["key", "return"], ["until", "3000\n% ?$"], ["text"], ["scroll", -40], ["wait", 60], shot("scrolled"), ["double", 0, 1], ["cmd", "c"], ["clip"], ["type", "echo back"], ["key", "return"], ["until", "back\n% ?$"], ["wait", 80], shot("bottom")]); let rows = o[0]["rows"] as! Int, n = Int(o[1]["clip"] as! String)!; XCTAssertEqual(n, 3000 - rows + 2 - 40 + 1, accuracy: 1) }
  func testResizing() throws {
    let o = try run([prompt, ["type", "stty size; echo done1"], ["key", "return"], ["until", "done1\n"], ["text"], ["size", 700, 400], ["type", "stty size; echo done2"], ["key", "return"], ["until", "done2\n"], ["text"], shot("small"), ["size", 1300, 800], ["type", "stty size; echo done3"], ["key", "return"], ["until", "done3\n"], ["text"]])
    var last = 0; for x in o { let c = x["cols"] as! Int, r = x["rows"] as! Int; XCTAssertTrue((x["text"] as! String).contains("\(r) \(c)"), "\(r) \(c)"); XCTAssertNotEqual(c, last); last = c }
  }
  func testCopyAndPaste() throws {
    let o = try run([prompt, ["type", "echo hello brave world"], ["key", "return"], ["until", "world\n% ?$"], ["drag", 6, 1, 10, 1], shot("selected"), ["cmd", "c"], ["clip"], ["double", 12, 1], ["cmd", "c"], ["clip"], ["type", "echo "], ["cmd", "v"], ["key", "return"], ["until", "\nworld\n"], ["board", "echo one\necho two"], ["cmd", "v"], ["wait", 200], ["text"]])
    XCTAssertEqual(o[0]["clip"] as? String, "brave"); XCTAssertEqual(o[1]["clip"] as? String, "world"); XCTAssertEqual(o[2]["sheet"] as? Bool, false, "zsh marks pastes itself, so nothing runs"); XCTAssertFalse((o[2]["text"] as! String).contains("\none\n"))
  }
  func testPastingLinesIntoAPlainProgramAsksFirst() throws { let o = try run([prompt, ["type", "cat"], ["key", "return"], ["wait", 300], ["board", "a\nb"], ["cmd", "v"], ["wait", 300], ["text"]]); XCTAssertEqual(o[0]["sheet"] as? Bool, true); XCTAssertFalse((o[0]["text"] as! String).contains("\na")) }
  func testVim() throws {
    let o = try run([prompt, ["type", "vim -u NONE -N f.txt"], ["key", "return"], ["until", "line 1\n"], ["type", ":syntax on | set mouse=a number"], ["key", "return"], ["type", "ohello from vim"], ["key", "escape"], ["type", "yyp"], ["type", "gg"], ["key", "down"], ["key", "down"], ["type", "x"], ["wait", 100], shot("vim"), ["size", 900, 500], ["wait", 150], ["ctrl", "f"], ["ctrl", "b"], ["type", "gg"], ["wait", 100], shot("vim-small"), ["text"], ["type", ":wq"], ["key", "return"], ["until", "% ?$"], ["type", "head -3 f.txt; echo saved"], ["key", "return"], ["until", "saved\n"], ["text"]], home: ["f.txt": (1...200).map { "line \($0)" }.joined(separator: "\n") + "\n"])
    XCTAssertTrue((o[0]["text"] as! String).contains("ello from vim")); let t = o[1]["text"] as! String; XCTAssertTrue(t.contains("line 1\nhello from vim\nello from vim\nsaved"), t); XCTAssertFalse(t.contains("line 100"), "vim's screen must not stay in the scrollback")
  }
  func testControlCAndJobs() throws { let o = try run([prompt, ["type", "sleep 50"], ["key", "return"], ["wait", 200], ["ctrl", "c"], ["type", "echo status $?"], ["key", "return"], ["until", "status 130"], ["text"]]); XCTAssertEqual(o.count, 1) }
  func testNothingIsDrawnWhenIdle() throws { let o = try run([prompt, ["wait", 500], ["text"], ["wait", 2500], ["text"]]); XCTAssertEqual(o[0]["frames"] as! Int, o[1]["frames"] as! Int) }
  /// Every key must reach the screen, also when macOS still holds all the drawing surfaces.
  func testEveryKeyIsDrawn() throws { let o = try run([prompt, ["retina"], ["wait", 1500], ["latency", 120], ["text"]]); XCTAssertEqual(o[0]["samples"] as? Int, 120); XCTAssertEqual((o[1]["text"] as! String).filter { $0 == "x" }.count, 120) }
  func testTheTextPointerStaysOutOfWhatLiesOnTop() throws {
    let o = try run([prompt, ["wait", 300], ["state"], ["cmd", ","], ["wait", 200], ["state"], ["key", "escape"], ["wait", 200], ["state"]]), b = o.map { $0["beam"] as! Int }; XCTAssertGreaterThan(b[0], 80); XCTAssertEqual(b[1], 0, "Settings covers the terminal"); XCTAssertEqual(b[2], b[0])
  }
  func testComposedTextIsShown() throws { let o = try run([prompt, ["marked", "かん"], ["wait", 80], shot("composing"), ["text"]]); XCTAssertFalse((o[0]["text"] as! String).contains("かん")) }

  // ---- agents ----
  func shop(_ home: String) throws { let d = home + "/shop"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try "const user = undefined\nconsole.log(user.name)\n".write(toFile: d + "/app.js", atomically: true, encoding: .utf8); try "hello\n".write(toFile: d + "/notes.txt", atomically: true, encoding: .utf8); for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(d, a) } }
  private func words(_ o: [String: Any]) -> [String] { (o["cards"] as! [[String: Any]]).map { $0["word"] as! String } }
  func testPointSayProveKeepUndo() throws {
    let o = try run([prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["state"], ["key", "return"], ["type", "Fix it [sub app.js user.name=>1]"], ["key", "return"], ["count", 1], ["state"], ["card", "Fixed"], ["agent", "Fix it"], ["press", "Keep"], ["card", "Kept"], ["wait", 700], ["state"], ["agent", "Fix it"], ["press", "Undo Keep"], ["card", "Fixed"], ["wait", 700], ["state"], ["key", "escape"], ["key", "escape"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["command"] as? String, "node app.js"); XCTAssertEqual(o[0]["exit"] as? Int, 1); XCTAssertTrue((o[0]["targets"] as! [String])[0].contains("reading 'name'")); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true, "the terminal gets the keyboard back"); XCTAssertEqual(o[2]["changes"] as? [String], ["app.js"]); XCTAssertEqual(o[3]["changes"] as? [String], [])
  }
  func testPointWithTheMouseThenDenyThenToss() throws {
    let o = try run([prompt, ["wait", 300], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [ask touch x]"], ["key", "return"], ["card", "Needs you"], ["state"], ["agent", "Go"], ["press", "Deny"], ["card", "Done, not verified"], ["press", "Toss"], ["state"], ["press", "Really toss?"], ["card", "Tossed"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewing"] as? Bool, false, "a click in point mode must not open the file"); XCTAssertEqual(words(o[1]), ["Done, not verified"], "one click never tosses"); XCTAssertEqual(words(o[2]), ["Tossed"]); XCTAssertEqual(o[2]["viewing"] as? Bool, false, "nothing is left to review")
  }
  func testViewerLogAndStop() throws {
    let o = try run([prompt, ["wait", 300], ["file-row", "notes.txt"], ["wait", 200], ["state"], ["key", "escape"], ["cmd", "k"], ["file-row", "app.js"], ["type", "Go [say talking] [sleep 60000]"], ["key", "return"], ["card", "Working"], ["agent", "Go"], ["log", "talking"], ["state"], ["press", "Stop"], ["card", "Stopped"], ["cmd", "w"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewer"] as? String, "hello"); XCTAssertTrue((o[2]["viewer"] as! String).contains("talking"), "\(o[2])"); XCTAssertEqual(o[3]["viewing"] as? Bool, false)
  }
  func testEscapeLeavesPointModeAndTypingGoesOn() throws { let o = try run([prompt, ["wait", 200], ["cmd", "k"], ["state"], ["key", "escape"], ["state"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]], agent: true, setup: shop); XCTAssertEqual(o[0]["point"] as? Bool, true); XCTAssertEqual(o[1]["point"] as? Bool, false); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true) }

  func testArrowsPickAnIdeaAndTheBoxNeverCoversTheError() throws {
    let o = try run([["size", 1000, 600], prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 150], ["state"], ["key", "escape"], ["cmd", "b"], ["wait", 300], ["type", "node tall.js"], ["key", "return"], ["until", "f29(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 300], ["state"], shotUI("tall"), ["key", "down"], ["key", "down"], ["key", "return"], ["wait", 2500], ["state"]], agent: true, setup: { h in try self.shop(h); try ("Error.stackTraceLimit = 60\n" + (0..<40).map { "function f\($0)() { " + ($0 == 39 ? "throw new Error('deep')" : "f\($0 + 1)()") + " }\n" }.joined() + "f0()\n").write(toFile: h + "/shop/tall.js", atomically: true, encoding: .utf8) })
    XCTAssertEqual(o[0]["covers"] as? Bool, false); XCTAssertEqual(o[1]["point"] as? Bool, true); XCTAssertEqual(o[1]["covers"] as? Bool, false); XCTAssertEqual((o[2]["cards"] as! [[String: Any]]).first?["request"] as? String, "Explain why this happens")
  }
  func testSeveralAgentsInTheWindow() throws {
    let go = { (f: String, t: String, n: Int) -> [[Any]] in (n > 1 ? [["press", "Files"]] : []) + [["cmd", "k"], ["file-row", f], ["type", t], ["key", "return"], ["count", n]] }, one: [[Any]] = [prompt, ["wait", 300], ["cmd", ","], ["wait", 150], ["press", "Agents"]] + Array(repeating: ["press", "Fewer agents at once"], count: 2) + [shotUI("limit"), ["key", "escape"]]
    let o = try run(one + go("notes.txt", "First [write notes.txt a] [sleep 60000]", 1) + go("app.js", "Second [write notes.txt b] [ask touch one] [ask touch one more] [sleep 60000]", 2) + go("app.js", "Third [sleep 60000]", 3) + [["card", "Needs you"], ["card", "Queued"], ["wait", 2600], ["state"], ["press", "Agents"], shotUI("agents"), ["agent", "Second"], shotUI("needs-you"), ["press", "Allow for this agent"], ["wait", 1500], ["state"], ["cmd", ","], ["wait", 100], ["press", "Agents"], ["press", "More agents at once"], ["key", "escape"], ["wait", 400], ["state"]], agent: true, setup: shop)
    func by(_ n: Int, _ r: String) -> [String: Any] { (o[n]["cards"] as! [[String: Any]]).first { ($0["request"] as! String).hasPrefix(r) } ?? [:] }
    XCTAssertEqual(by(0, "Third")["word"] as? String, "Queued"); XCTAssertEqual(by(0, "First")["overlaps"] as? [String], ["notes.txt"]); XCTAssertEqual(by(0, "Second")["overlaps"] as? [String], ["notes.txt"]); XCTAssertEqual(by(1, "Second")["word"] as? String, "Working", "the second one like it is not asked again"); XCTAssertEqual(by(2, "Third")["word"] as? String, "Working", "a higher limit starts it")
  }
  // ---- panels, list, details ----
  private func go(_ f: String, _ t: String, _ n: Int) -> [[Any]] { (n > 1 ? [["press", "Files"]] : []) + [["cmd", "k"], ["file-row", f], ["type", t], ["key", "return"], ["count", n]] }
  func testPanelsAndTheTerminalSize() throws {
    let o = try run([prompt, ["wait", 300], ["state"]] + go("notes.txt", "First [write notes.txt a]", 1) + [["card", "Done, not verified"], ["state"], ["agent", "First"], ["state"], ["grip", 1, -60], ["state"], ["grip", 0, 50], ["state"], ["press", "Close details"], ["state"], ["cmd", "b"], ["state"], ["cmd", "i"], ["wait", 100], ["state"], ["size", 900, 560], ["state"]], agent: true, setup: shop)
    func w(_ n: Int) -> [Int] { o[n]["widths"] as! [Int] }; XCTAssertEqual(o[0]["side"] as? String, "files", "files until the first agent"); XCTAssertEqual(o[0]["strip"] as? Bool, false, "one tab needs no tab bar"); XCTAssertEqual(o[1]["side"] as? String, "agents"); XCTAssertEqual(w(1)[2], 0, "details stay closed until you open them"); XCTAssertGreaterThan(w(2)[2], 300)
    let drag = o[3]["cols"] as! [Int]; XCTAssertEqual(drag[0], drag[1], "the terminal waits while you drag"); XCTAssertLessThan(drag[2], drag[1]); XCTAssertEqual(w(4)[2], w(2)[2] + 60); let left = o[5]["cols"] as! [Int]; XCTAssertEqual(left[0], left[1]); XCTAssertEqual(w(6)[0], w(4)[0] + 50)
    XCTAssertEqual(w(7)[2], 0); XCTAssertEqual(w(8)[0], 0); XCTAssertGreaterThan(w(9)[2], 0); for n in [2, 4, 6, 9, 10] { XCTAssertGreaterThan(w(n)[1], w(n)[2], "the terminal is the largest"); XCTAssertGreaterThan(w(n)[1], w(n)[0]) }
  }
  func testListKeysDecisionsAndSettled() throws {
    let o = try run([prompt, ["wait", 300]] + go("notes.txt", "Apple [write a.txt a]", 1) + go("notes.txt", "Banana [write b.txt b]", 2) + go("notes.txt", "Cherry [write c.txt c]", 3) + [["ready", 3], ["press", "Agents"], ["cmd", "j"], ["state"], ["type", "j"], ["key", "return"], ["wait", 200], ["state"], ["type", "k"], ["wait", 200], ["state"], shotUI("review"), ["press", "Keep"], ["card", "Kept"], ["wait", 300], ["state"], ["press", "Toss"], ["press", "Really toss?"], ["card", "Tossed"], ["state"], ["cmd", "1"], ["wait", 100], ["state"], ["key", "escape"], ["state"], ["agent", "Cherry"], ["state"], ["press", "Close details"], ["key", "escape"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
    func at(_ n: Int) -> String { String((o[n]["agent"] as! String).prefix(6)).trimmingCharacters(in: .whitespaces) }; func list(_ n: Int) -> [String] { (o[n]["list"] as! [String]).map { $0.hasPrefix("#") ? $0 : String($0.prefix { $0 != " " }) } }
    XCTAssertEqual(list(0), ["# Ready to review 3", "Cherry", "Banana", "Apple"]); XCTAssertEqual(o[0]["list_focus"] as? Bool, true); XCTAssertEqual(at(1), "Banana"); XCTAssertEqual(at(2), "Cherry", "moving shows each agent while the details are open")
    XCTAssertEqual(at(3), "Banana", "after Keep comes the next one to review"); XCTAssertEqual(list(3), ["# Ready to review 2", "Banana", "Apple", "# Settled 1"]); XCTAssertEqual(at(4), "Apple"); XCTAssertEqual(at(5), "Apple"); XCTAssertEqual(o[6]["viewing"] as? Bool, false); XCTAssertEqual(o[6]["list_focus"] as? Bool, true); XCTAssertEqual(at(7), "Cherry"); XCTAssertEqual(list(7), ["# Ready to review 1", "Apple", "# Settled 2", "search", "Banana", "Cherry"])
  }
  func testMarksRunsAndTheHint() throws {
    let o = try run([prompt, ["wait", 400], ["state"], ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 500], ["type", "node app.js"], ["key", "return"], ["until", "Node.js v(.|\n)*Node.js v.*\n(.|\n)*% ?$"], ["wait", 500], ["state"], shotUI("marks"), ["margin"], ["state"], ["key", "escape"], ["state"], ["type", "seq 1 300"], ["key", "return"], ["until", "\n300\n"], ["wait", 400], ["state"], ["run", 0], ["text"], ["type", "clear"], ["key", "return"], ["wait", 500], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["hint"] as? Bool, true); XCTAssertEqual(o[0]["marks"] as? [String], []); XCTAssertEqual(o[0]["runs"] as? [Int], []); XCTAssertEqual((o[1]["marks"] as! [String]).count, 1, "the same error twice is one error, like in point mode"); XCTAssertEqual(o[1]["runs"] as? [Int], [1, 1]); XCTAssertEqual(o[2]["point"] as? Bool, true, "a mark points at its error"); XCTAssertEqual(o[3]["hint"] as? Bool, false, "gone after the first use"); XCTAssertEqual(o[4]["marks"] as? [String], []); XCTAssertEqual(o[4]["runs"] as? [Int], [0])
  }
  func shotUI(_ n: String) -> [Any] { ["ui", Self.root + "/build/shots/\(n).png"] }

  // ---- tabs, splits, search, links ----
  func testTabsAndSplits() throws {
    let o = try run([prompt, ["type", "echo one"], ["key", "return"], ["until", "\none\n"], ["cmd", "d"], prompt, ["tabs"], ["type", "cd /usr/lib"], ["key", "return"], ["wait", 200], ["cmd", "D"], prompt, ["type", "pwd"], ["key", "return"], ["until", "\n/usr/lib\n"], ["tabs"], ["bar", -120, 0], ["tabs"], shotUI("splits"), ["cmd", "]"], ["tabs"], ["cmd", "t"], prompt, ["type", "sleep 30"], ["key", "return"], ["wait", 200], ["tabs"], shotUI("tabs"), ["cmd", "{"], ["wait", 100], ["tabs"], ["cmd", "w"], ["cmd", "w"], ["cmd", "w"], ["wait", 100], ["tabs"], ["cmd", "w"], ["wait", 200], ["sheet", "Close"], prompt, ["tabs"], ["type", "echo fresh"], ["key", "return"], ["until", "\nfresh\n"]])
    func i(_ n: Int, _ k: String) -> Int { o[n][k] as! Int }; XCTAssertEqual(i(0, "panes"), 2); XCTAssertEqual(i(0, "pane"), 1); XCTAssertEqual(o[0]["focus"] as? Bool, true); XCTAssertEqual(i(1, "panes"), 3); XCTAssertEqual(o[1]["folder"] as? String, "/usr/lib", "a split opens in the same folder")
    XCTAssertLessThan((o[2]["sizes"] as! [[Int]])[0][0], (o[1]["sizes"] as! [[Int]])[0][0]); XCTAssertEqual(i(3, "pane"), 0); XCTAssertEqual((o[4]["titles"] as! [String])[1], "sleep 30"); XCTAssertEqual(i(4, "active"), 1); XCTAssertEqual(i(4, "shells"), 4); XCTAssertEqual(i(5, "active"), 0); XCTAssertEqual(i(5, "panes"), 3); XCTAssertEqual(i(6, "shells"), 1); XCTAssertEqual(i(7, "shells"), 1, "closing the last one gives a new one")
  }
  func testExitClosesThePaneAndTheLastOneStays() throws { let o = try run([prompt, ["cmd", "d"], prompt, ["wait", 1100], ["type", "exit"], ["key", "return"], ["wait", 500], ["tabs"], ["wait", 800], ["type", "exit 3"], ["key", "return"], ["until", "ended with code 3"], ["key", "return"], prompt, ["tabs"], ["type", "echo back"], ["key", "return"], ["until", "\nback\n"]]); XCTAssertEqual(o[0]["panes"] as? Int, 1); XCTAssertEqual(o[0]["focus"] as? Bool, true); XCTAssertEqual(o[1]["shells"] as? Int, 1) }
  func testHiddenTabsKeepWorking() throws { let o = try run([prompt, ["type", "sleep 0.5; seq 1 5000; echo finished"], ["key", "return"], ["cmd", "t"], prompt, ["wait", 1200], ["cmd", "{"], ["until", "\n5000\nfinished\n"], ["wait", 100], shotUI("back"), ["text"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]]); XCTAssertGreaterThan(o[0]["frames"] as! Int, 0) }
  func testSearchBar() throws {
    let o = try run([prompt, ["type", "seq 1 2000"], ["key", "return"], ["until", "\n2000\n"], ["cmd", "f"], ["type", "199"], ["wait", 300], ["tabs"], ["key", "return"], ["wait", 150], ["tabs"], shotUI("search"), ["type", "zz"], ["wait", 200], ["tabs"], ["key", "escape"], ["wait", 100], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"], ["tabs"]])
    XCTAssertEqual(o[0]["found"] as? String, "1 of 12"); XCTAssertEqual(o[0]["picked"] as? String, "199"); XCTAssertEqual(o[1]["found"] as? String, "2 of 12"); XCTAssertEqual(o[2]["found"] as? String, "None"); XCTAssertEqual(o[3]["found"] as? String, ""); XCTAssertEqual(o[3]["focus"] as? Bool, true)
  }
  func testLinksOpenWithCommandClick() throws {
    let o = try run([prompt, ["type", "clear; printf 'go https://irbis.test/a now\\n\\e]8;;https://irbis.test/hidden\\e\\\\here\\e]8;;\\e\\\\\\n'"], ["key", "return"], ["wait", 300], ["over-link", 5, 0], shotUI("link"), ["over-link", 1, 1], shotUI("link-hidden"), ["open-link", 5, 0], ["open-link", 1, 1], ["open-link", 0, 0], ["tabs"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]]); XCTAssertEqual(o[0]["opened"] as? [String], ["https://irbis.test/a", "https://irbis.test/hidden"])
  }
  func testTabsComeBackAfterAnUpdate() throws {
    let data = NSTemporaryDirectory() + "irbis-data-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: data) }; let keep = ["IRBIS_DATA": data, "IRBIS_PROJECT": Self.root]
    let a = try run([prompt, ["cmd", "d"], prompt, ["type", "cd /usr/share"], ["key", "return"], ["wait", 700], ["cmd", "t"], prompt, ["type", "cd /usr/bin"], ["key", "return"], ["wait", 700], ["cmd", "{"], ["wait", 200], ["cmd", "]"], ["wait", 100], ["tabs"], ["ending", "update"]], env: keep), b = try run([prompt, ["tabs"], ["cmd", "}"], prompt, ["wait", 200], ["tabs"]], env: keep)
    XCTAssertEqual(b[0]["titles"] as? [String], a[0]["titles"] as? [String]); XCTAssertEqual(b[0]["panes"] as? Int, 2); XCTAssertEqual(b[0]["shells"] as? Int, 3, "all of them went on"); XCTAssertEqual(b[0]["pane"] as? Int, a[0]["pane"] as? Int); XCTAssertEqual(b[0]["folder"] as? String, a[0]["folder"] as? String); XCTAssertEqual(b[1]["folder"] as? String, "/usr/bin"); XCTAssertEqual(b[1]["shells"] as? Int, 3)
    let h = History(data + "/history.jsonl").read(); XCTAssertEqual(h.map(\.command), ["cd /usr/share", "cd /usr/bin"]); XCTAssertEqual(h.map(\.exit), [0, 0])
  }

  // ---- real programs ----
  func testLess() throws { let o = try run([prompt, ["type", "seq 1 500 | less"], ["key", "return"], ["until", "1\n2\n3\n(.|\n)*:"], ["type", " "], ["wait", 100], ["type", "/321"], ["key", "return"], ["wait", 200], ["text"], shot("less"), ["type", "q"], ["until", "% ?$"], ["wait", 100], ["text"]]); XCTAssertTrue((o[0]["text"] as! String).contains("321")); XCTAssertFalse((o[1]["text"] as! String).contains("321"), "less leaves nothing behind") }
  func testTopRedrawsAndEnds() throws { let o = try run([prompt, ["type", "top -s 1"], ["key", "return"], ["until", "Processes:(.|\n)*PID"], ["wait", 2300], shot("top"), ["text"], ["size", 1100, 600], ["wait", 1300], shot("top-small"), ["type", "q"], ["until", "% ?$"], ["type", "echo out"], ["key", "return"], ["until", "\nout\n"]]); XCTAssertTrue((o[0]["text"] as! String).contains("CPU usage")) }
  func testALongRunningServerSurvivesTabsAndEndsWithThem() throws {
    let mark = "71.\(getpid())\(Int.random(in: 1000...9999))", o = try run([prompt, ["type", "sh server.sh"], ["key", "return"], ["until", "tick 3"], ["cmd", "t"], prompt, ["wait", 2200], ["cmd", "{"], ["until", "tick 1[0-9]"], ["shell", "pgrep -xf 'sleep \(mark)' | wc -l"], ["cmd", "w"], ["wait", 200], ["sheet", "Close"], ["wait", 500], ["shell", "pgrep -xf 'sleep \(mark)' | wc -l"]], home: ["server.sh": "sleep \(mark) &\ni=0; while [ $i -lt 200 ]; do i=$((i+1)); echo tick $i; sleep 0.25; done\n"])
    let n = o.compactMap { ($0["shell"] as? String).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }; XCTAssertGreaterThanOrEqual(n[0], 1); XCTAssertEqual(n[1], 0, "closing the tab ends the server and what it started")
  }
  /// The real ssh client. The far side is a small server from the Twisted library that talks through a pipe, so no port is opened. macOS's own sshd needs root.
  func testSSH() throws {
    let py = ["/opt/anaconda3/bin/python", "/usr/bin/python3"].first { p in FileManager.default.isExecutableFile(atPath: p) && (try? Exec.run(p, ["-W", "ignore", "-c", "import twisted.conch.ssh.session"], cwd: "/", env: [:]).code) == 0 }; guard let py else { throw XCTSkip("Twisted is not installed") }
    let o = try run([prompt, ["type", "sh connect.sh"], ["key", "return"], ["until", "remote% ?$"], ["type", "stty size; tput colors"], ["key", "return"], ["until", "\n256\n"], ["text"], ["type", "vim -u NONE -N far.txt"], ["key", "return"], ["until", "far.txt"], ["type", "ihello far"], ["key", "escape"], ["wait", 100], shot("ssh-vim"), ["type", ":wq"], ["key", "return"], ["until", "remote% ?$"], ["size", 1000, 600], ["wait", 400], ["type", "stty size; cat far.txt; echo resized"], ["key", "return"], ["until", "\nresized\n"], ["text"], ["type", "sleep 20"], ["key", "return"], ["wait", 200], ["ctrl", "c"], ["type", "exit"], ["key", "return"], ["until", "left the server"]], home: ["connect.sh": """
      cd "$HOME"; umask 077; ssh-keygen -q -t ed25519 -N '' -f host; ssh-keygen -q -t ed25519 -N '' -f me
      ssh -F none -tt -i me -o IdentitiesOnly=yes -o IdentityAgent=none -o UserKnownHostsFile="$HOME/known" -o StrictHostKeyChecking=accept-new -o ProxyCommand="\(py) -W ignore \(Self.root)/Tests/ssh_server.py $HOME" throwaway
      echo left the server
      """]); let a = o[0], b = o[1]; XCTAssertTrue((a["text"] as! String).contains("\(a["rows"]!) \(a["cols"]!)"), a["text"] as! String); XCTAssertNotEqual(a["cols"] as? Int, b["cols"] as? Int); XCTAssertTrue((b["text"] as! String).contains("\(b["rows"]!) \(b["cols"]!)\nhello far"), "a new size reaches the far side: " + (b["text"] as! String))
  }

  func testTheMeterThePanelAndAPausedAgent() throws {
    let o = try run([prompt, ["size", 1100, 700], ["wait", 200], ["press", "Files"], ["wait", 200], shotUI("meter-empty"), ["usage"], ["cmd", "u"], ["wait", 100], ["usage"], shotUI("usage-empty"), ["key", "escape"], ["away", 1], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [write notes.txt a] [limits 0.87 0.46 8000] [run npm 1] [run npm 1] [run npm 1]"], ["key", "return"], ["count", 1], ["card", "May be stuck"], ["wait", 1600], ["press", "Agents"], ["agent", "Go"], ["usage"], shotUI("stuck"),
      ["cmd", "u"], ["wait", 100], ["usage"], shotUI("usage"), ["press", "Turn on"], ["usage"], ["key", "escape"], ["cmd", ","], ["wait", 150], ["press", "Notifications"], ["press", "Send a test"], ["press", "An agent used 80% of its budget"], ["press", "Agents"], ["press", "Smaller budget"], ["key", "escape"], ["usage"], ["press", "Stop here"], ["ready", 1], ["state"]], agent: true, setup: { h in try self.shop(h); for f in ["CLAUDE.md", "GEMINI.md", "AGENTS.md", "README.md"] { try "x\n".write(toFile: h + "/shop/" + f, atomically: true, encoding: .utf8) } })
    XCTAssertEqual(o[0]["meter"] as? String, "Fake agent usage"); XCTAssertTrue((o[1]["panel"] as! String).contains("Claude reports its limits while an agent runs.")); XCTAssertEqual(o[2]["ask"] as? String, "stuck"); XCTAssertEqual(o[2]["meter"] as? String, "Fake agent usage. 5 hour limit 87% used, Weekly limit 46% used")
    let told = o[2]["told"] as! [[String]]; XCTAssertEqual(told.flatMap { $0 }.filter { $0.contains("May be stuck") }.isEmpty, false, "\(told)"); let p = o[3]["panel"] as! String; for t in ["87% used", "46% used", "Resets in 2h 13m", "Updated"] { XCTAssertTrue(p.contains(t), "\(t)\n\(p)") }
    XCTAssertEqual(o[4]["saver"] as? Bool, true); XCTAssertEqual(o[5]["budget"] as? Int, 1_000_000); XCTAssertEqual((o[5]["told"] as! [[String]]).last?[1], "Notifications work"); XCTAssertEqual(o[5]["muted"] as? [String], ["budget"]); XCTAssertEqual((o[6]["cards"] as! [[String: Any]])[0]["state"] as? String, "done")
  }

  /// The limits come from a terminal: one click, the same status line as before, and the numbers are there by themselves.
  func testTheMeterFillsFromYourOwnClaudeCode() throws {
    let data = "Library/Application Support/Irbis", end = Int(Date().timeIntervalSince1970) + 8000, line = { (n: Double) in #"cd "$HOME/\#(data)"; c=$(/usr/bin/plutil -extract statusLine.command raw claude/settings.json); printf '%s' '{"rate_limits":{"five_hour":{"used_percentage":\#(n),"resets_at":\#(end)},"seven_day":{"used_percentage":41,"resets_at":\#(end)}}}' | /bin/sh -c "$c""# }
    let o = try run([prompt, ["size", 1100, 700], ["wait", 200], shotUI("meter-empty"), ["usage"], ["cmd", "u"], ["wait", 100], ["press", "Connect"], ["wait", 100], ["shell", line(29)], ["wait", 100], shotUI("meter-opening"), ["wait", 600], ["usage"], shotUI("usage-connected"), ["shell", line(12)], ["wait", 300], ["usage"], ["shell", line(78)], ["wait", 300], ["usage"], ["press", "Disconnect"], ["wait", 100], ["shell", "cat \"$HOME/\(data)/claude/settings.json\""]], agent: true, setup: { h in try self.shop(h); try FileManager.default.createDirectory(atPath: h + "/" + data + "/claude", withIntermediateDirectories: true); try #"{ "statusLine": { "type": "command", "command": "echo mine" }, "z": 1 }"#.write(toFile: h + "/" + data + "/claude/settings.json", atomically: true, encoding: .utf8) })
    XCTAssertEqual(o[0]["meter"] as? String, "Fake agent usage"); XCTAssertEqual((o[1]["shell"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), "mine"); let m = "Fake agent usage. 5 hour limit 29% used, Weekly limit 41% used"; XCTAssertEqual(o[2]["meter"] as? String, m); XCTAssertTrue((o[2]["panel"] as! String).contains("Your terminals are connected")); XCTAssertEqual(o[4]["meter"] as? String, m, "an older terminal")
    XCTAssertEqual(o[6]["meter"] as? String, "Fake agent usage. 5 hour limit 78% used, Weekly limit 41% used"); XCTAssertEqual((o[7]["shell"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), #"{ "statusLine": { "type": "command", "command": "echo mine" }, "z": 1 }"#)
  }

  /// Each setting is changed the way you would, and looked for in the terminal itself.
  /// Updating would stop an agent, so it asks first. "Later" leaves everything as it is.
  func testUpdatingAsksWhileAnAgentIsNotDone() throws {
    let o = try run([prompt, ["wait", 300], ["update"], ["text"], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [ask touch x]"], ["key", "return"], ["card", "Needs you"], ["update"], ["text"], ["sheet", "Later"], ["text"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o.compactMap { $0["sheet"] as? Bool }, [false, true, false]); XCTAssertEqual(words(o.last!), ["Needs you"])
  }
  /// The menu in Settings lights up under the mouse. The files button behind it does not.
  func testTheSettingsMenuLightsUpUnderTheMouse() throws {
    let o = try run([prompt, ["size", 1200, 760], ["wait", 200], ["over-button", "Agents"], ["cmd", ","], ["wait", 200], ["lit"], ["over-button", "Shortcuts"], shotUI("settings-hover"), ["over-button", "Files"]], agent: true, setup: shop)
    XCTAssertEqual(o.compactMap { $0["glows"] as? Bool }, [true, true, false]); XCTAssertEqual(o.compactMap { $0["glowing"] as? [String] }, [[]], "what was lit before goes dark")
  }
  /// With Settings, search or usage open, the files behind do not light up under the mouse.
  func testNothingBehindAnOpenWindowReactsToTheMouse() throws {
    let o = try run([prompt, ["size", 1200, 760], ["wait", 200], ["over-file", "app.js"], ["cmd", ","], ["wait", 200], ["over-file", "app.js"], shotUI("files-behind-settings"), ["key", "escape"], ["wait", 200], ["over-file", "app.js"], ["cmd", "p"], ["wait", 200], ["over-file", "app.js"], ["key", "escape"], ["wait", 200], shotUI("files-named")], agent: true, setup: shop)
    XCTAssertEqual(o.compactMap { $0["lit"] as? String }, ["app.js", "", "app.js", ""])
  }
  func testSettingsChangeTheOpenTerminal() throws {
    let o = try run([prompt, ["size", 1200, 760], ["wait", 200], ["settings"], ["type", "printf '\\033[31mred\\033[0m\\n'"], ["key", "return"], ["wait", 200], ["cmd", ","], ["wait", 150], ["press", "Appearance"], shotUI("settings"), ["choose", "Font", "Menlo"], ["press", "Larger text"], ["press", "Larger text"], ["press", "Looser lines"], ["choose", "Colors", "Dracula"], ["choose", "Cursor", "Bar"], ["wait", 100], ["settings"], shotUI("settings-changed"),
      ["press", "Terminal"], ["wait", 50], shotUI("settings-terminal"), ["choose", "Scrollback", "50 MB"], ["choose", "Option key", "Symbols"], ["press", "Copy when you select"], ["choose", "New tabs open in", "Same folder"], ["press", "Shortcuts"], ["wait", 50], shotUI("settings-keys"), ["settings"], ["press", "Agents"], ["wait", 50], shotUI("settings-agents"), ["press", "Usage"], ["wait", 50], shotUI("settings-usage"), ["press", "Notifications"], ["wait", 50], shotUI("settings-news"), ["press", "Privacy and data"], ["wait", 50], shotUI("settings-data"),
      ["key", "escape"], ["cmd", "0"], ["wait", 100], ["settings"], ["cmd", "="], ["cmd", "-"], ["cmd", "-"], ["type", "cd /usr/lib; printf '\\a'"], ["key", "return"], ["wait", 300], ["double", 3, 0], ["clip"], ["cmd", "t"], ["until", "% ?$"], ["type", "pwd"], ["key", "return"], ["until", "/usr/lib"], ["settings"]], agent: true, setup: shop)
    func set(_ i: Int) -> [String: Any] { o[i]["settings"] as! [String: Any] }; let cell = { (i: Int) in o[i]["cell"] as! [Int] }
    XCTAssertEqual(set(0)["font"] as? String, "Geist Mono"); XCTAssertEqual(set(1)["font"] as? String, "Menlo"); XCTAssertEqual(set(1)["fontSize"] as? Double, 15); XCTAssertGreaterThan(cell(1)[0], cell(0)[0]); XCTAssertGreaterThan(cell(1)[1], cell(0)[1]); XCTAssertLessThan(o[1]["cols"] as! Int, o[0]["cols"] as! Int); XCTAssertEqual(o[0]["style"] as? Int, 1); XCTAssertEqual(o[1]["style"] as? Int, 0)
    XCTAssertEqual(set(2)["scrollback"] as? Int, 50); XCTAssertEqual(set(2)["optionKey"] as? String, "Characters"); let words = o[2]["words"] as! [String]; for w in ["New Tab", "Point", "Larger Text", "Jump to an agent"] { XCTAssertTrue(words.contains(w), w) }
    XCTAssertEqual(set(3)["fontSize"] as? Double, 13); XCTAssertEqual(o[4]["clip"] as? String, "printf", "copied by selecting"); XCTAssertEqual(set(5)["fontSize"] as? Double, 12); XCTAssertEqual(o[5]["bells"] as? Int, 1)
  }
  /// The change is there at once, in the terminal that is open, and programs that ask or listen are told.
  func testLightModeChangesEverythingAtOnce() throws {
    let shot = Self.root + "/build/shots/light-terminal.png", ask = "stty -echo; printf '\\e[?996n'; read -rs -d n x; stty echo; print -r -- \"asked ${(qqqq)x}\"", wait = "stty -echo; printf '\\e[?2031h'; read -rs -d n x; stty echo; print -r -- \"told ${(qqqq)x}\"; printf '\\e[?2031l'"
    let o = try run([prompt, ["size", 1200, 760], ["wait", 200], ["type", ask], ["key", "return"], ["until", "\nasked .*1"], ["type", wait], ["key", "return"], ["wait", 300], ["cmd", ","], ["wait", 150], ["press", "Appearance"], shotUI("look-dark"), ["press", "Light mode"], ["wait", 150], shotUI("look-light"), ["settings"], ["key", "escape"], ["until", "\ntold .*2"],
      ["type", "clear; printf '\\e[38;2;230;230;230mpale words\\e[0m \\e[97mwhite words\\e[0m \\e[33myellow words\\e[0m\\n'"], ["key", "return"], ["until", "yellow words\n"], ["wait", 200], ["shot", shot], shotUI("light"), ["cmd", ","], ["wait", 100], ["press", "Privacy and data"], ["press", "Reset settings"], ["wait", 200], ["sheet", "Reset"], ["wait", 300], ["settings"], shotUI("look-back")], agent: true, look: "Dark", setup: shop)
    XCTAssertEqual((o[0]["settings"] as! [String: Any])["theme"] as? String, "Light"); XCTAssertEqual((o[1]["settings"] as! [String: Any])["theme"] as? String, "Dark")
    let later = try run([prompt, ["wait", 300], ["settings"], shotUI("light-start")], agent: true, look: "Light", setup: shop)
    XCTAssertEqual((o + later).map { $0["lamp"] as? Double }, [20, 20, 20], "the window buttons stay in the middle of the bar")
    // Every letter of the first line is dark enough to read on a light window, also the pale ones. A screen that is not Retina has fewer pixels, and few of them are full.
    let i = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: URL(fileURLWithPath: shot)))), k = i.pixelsWide > 1200 ? 2 : 1; var ink = 0; for y in 0..<30 * k { for x in 0..<i.pixelsWide { guard let c = i.colorAt(x: x, y: y), c.alphaComponent > 0.8 else { continue }; ink += 1; XCTAssertLessThan(c.redComponent * 0.3 + c.greenComponent * 0.6 + c.blueComponent * 0.1, 0.5) } }; XCTAssertGreaterThan(ink, 60 * k)
  }
  func testABlinkingCursorBlinksAndAStillOneCostsNothing() throws {
    let o = try run([prompt, ["wait", 900], ["settings"], ["wait", 1600], ["settings"], ["cmd", ","], ["wait", 100], ["press", "Appearance"], ["press", "Blinking cursor"], ["key", "escape"], ["wait", 300], ["settings"], ["wait", 2100], ["settings"]], agent: true, setup: shop), f = o.map { $0["frames"] as! Int }
    XCTAssertEqual(f[1], f[0], "nothing is drawn at rest"); XCTAssertTrue((3...4).contains(f[3] - f[2]), "\(f)")
  }
  func testClosingARunningCommandAsksFirst() throws {
    let o = try run([prompt, ["cmd", "t"], ["until", "% ?$"], ["type", "sleep 500"], ["key", "return"], ["wait", 900], ["cmd", "w"], ["wait", 300], ["text"], ["tabs"], ["sheet", "Close"], ["wait", 300], ["tabs"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["sheet"] as? Bool, true); XCTAssertEqual((o[1]["titles"] as! [Any]).count, 2); XCTAssertEqual((o[2]["titles"] as! [Any]).count, 1)
  }

  // ---- palette, shortcuts, VoiceOver, opening folders ----
  func testThePaletteFindsAndRunsEverything() throws {
    let o = try run([prompt, ["size", 1200, 760], ["cmd", "p"], ["wait", 300], ["palette"], shotUI("palette"), ["type", "notes"], ["wait", 300], ["palette"], shotUI("palette-file"), ["key", "return"], ["wait", 300], ["state"], ["key", "escape"], ["cmd", "p"], ["wait", 100], ["type", "split ri"], ["wait", 100], ["palette"], ["key", "return"], ["wait", 300], ["tabs"],
      ["cmd", "p"], ["wait", 100], ["type", "dracula"], ["key", "return"], ["wait", 200], ["settings"], ["cmd", "p"], ["wait", 100], ["type", "notifi"], ["wait", 50], ["key", "return"], ["wait", 200], ["palette"], ["cmd", "/"], ["wait", 100], ["palette"], ["cmd", "p"], ["wait", 100], ["type", "zzqqy"], ["wait", 100], ["palette"], ["key", "return"], ["key", "escape"], ["wait", 100], ["palette"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
    func t(_ i: Int) -> [String] { o[i]["titles"] as! [String] }; for w in ["Point", "New Tab", "Command Palette"].dropLast() { XCTAssertTrue(t(0).contains(w), "\(w) in \(t(0))") }; XCTAssertFalse(t(0).contains { $0.contains("Dictation") || $0.contains("Emoji") }); XCTAssertEqual(t(1).first, "notes.txt"); XCTAssertTrue("\(o[2])".contains("notes"))
    XCTAssertEqual(t(3).first, "Split Right"); XCTAssertEqual(o[4]["panes"] as? Int, 2); XCTAssertEqual((o[5]["settings"] as! [String: Any])["colors"] as? String, "Dracula"); XCTAssertEqual(o[6]["sheet"] as? String, "Notifications"); XCTAssertEqual(o[7]["sheet"] as? String, "Shortcuts"); XCTAssertEqual(t(8), ["Search conversations for zzqqy"], "what is nowhere else may be in an old conversation"); XCTAssertEqual(o[9]["open"] as? Bool, false)
  }
  func testVoiceOverHearsEverything() throws {
    let o = try run([prompt, ["type", "echo hello there"], ["key", "return"], ["until", "\nhello there\n"], ["type", "ls"], ["wait", 200], ["voice"], ["cmd", "k"], ["wait", 200], ["voice"], ["key", "escape"], ["cmd", "p"], ["wait", 200], ["voice"], ["key", "escape"], ["cmd", "u"], ["wait", 200], ["voice"], ["key", "escape"], ["file-row", "notes.txt"], ["wait", 300], ["voice"], ["key", "escape"]] + ["Appearance", "Terminal", "Shortcuts", "Agents", "Usage", "Notifications", "Privacy and data"].flatMap { [["cmd", "p"], ["wait", 80], ["type", "settings: \($0)"], ["key", "return"], ["wait", 150], ["voice"]] }, agent: true, setup: shop)
    XCTAssertEqual(o.count, 12); for (i, x) in o.enumerated() { XCTAssertEqual(x["bad"] as? [String], [], "page \(i)") }; let first = o[0]["seen"] as! [String]
    XCTAssertTrue((o[0]["terminal"] as! String).contains("\nhello there\n")); XCTAssertEqual(o[0]["line"] as? String, "% ls"); XCTAssertTrue(first.contains { $0.hasPrefix("AXTextArea: Terminal") }, "\(first)"); XCTAssertTrue((o[5]["seen"] as! [String]).contains { $0.hasPrefix("AXPopUpButton: Font") }, "\(o[5])"); XCTAssertTrue((o[10]["seen"] as! [String]).contains("AXCheckBox: An agent is done"), "\(o[10])")
  }
  /// An agent in a terminal opens a tab, a split and a project. Nothing it does takes your keyboard, and a command runs only after a yes.
  private static let hand = "#!/bin/bash\necho agent ready; while read -r l; do eval \"$l\"; done\n"
  private func hired(_ s: [[Any]], env: [String: String] = [:]) throws -> [[String: Any]] {
    try run([prompt, ["shell", "mkdir -p $HOME/bin $HOME/api; mv $HOME/claude $HOME/bin/claude; chmod +x $HOME/bin/claude"], ["type", "export PATH=$HOME/bin:$PATH; claude"], ["key", "return"], ["until", "agent ready"]] + s, home: ["claude": Self.hand], env: env).filter { $0["shell"] == nil }
  }
  private func tells(_ t: String, _ until: String) -> [[Any]] { [["type", t], ["key", "return"], ["until", until]] }
  func testAnAgentOpensTabsAndProjects() throws {
    let o = try hired(tells("irbis tab; irbis split down; echo o''ne", "one") + [["tabs"]] + tells("irbis project api; irbis list; echo t''wo", "two") + [["wait", 300], ["tabs"], ["text"]] + tells("irbis close t2; irbis close t3; irbis close t1; irbis read t9; echo th''ree", "three") + [["tabs"], ["text"], shotUI("projects"), ["press", "api"], ["until", "% ?$"], ["tabs"], ["cmd", "W"], ["until", "three"], ["tabs"]])
    XCTAssertEqual(o[0]["active"] as? Int, 0); XCTAssertEqual((o[0]["titles"] as! [String]).count, 2); XCTAssertEqual(o[0]["panes"] as? Int, 2); XCTAssertEqual(o[0]["pane"] as? Int, 0); XCTAssertEqual(o[0]["focus"] as? Bool, true); XCTAssertEqual(o[0]["shells"] as? Int, 3)
    XCTAssertEqual((o[1]["rooms"] as! [String]).last, "api"); XCTAssertNotEqual(o[1]["front"] as? String, "api", "it stays behind"); XCTAssertEqual(o[1]["others"] as? [String], ["api"]); XCTAssertEqual(o[1]["shells"] as? Int, 4); let t = o[2]["text"] as! String; XCTAssertTrue(t.contains("(you are here)")); XCTAssertTrue(t.contains("(yours, ready)")); XCTAssertTrue(t.contains("Opened t4, the project api"), t)
    XCTAssertEqual(o[3]["shells"] as? Int, 2); XCTAssertEqual(o[3]["panes"] as? Int, 1); XCTAssertEqual(o[3]["focus"] as? Bool, true); let u = o[4]["text"] as! String; XCTAssertTrue(u.contains("t1 is not a tab you opened"), u); XCTAssertTrue(u.contains("There is no tab t9"))
    XCTAssertEqual(o[5]["front"] as? String, "api"); XCTAssertEqual((o[5]["others"] as! [String]).count, 1, "the first project is still open"); XCTAssertEqual(o[5]["shells"] as? Int, 2); XCTAssertNotEqual(o[6]["front"] as? String, "api"); XCTAssertEqual(o[6]["shells"] as? Int, 1); XCTAssertEqual(o[6]["others"] as? [String], [])
  }
  func testTheMenuBar() throws {
    let go = { (f: String, t: String, n: Int) -> [[Any]] in (n > 1 ? [["press", "Files"]] : []) + [["cmd", "k"], ["file-row", f], ["type", t], ["key", "return"], ["count", n]] }
    let o = try run([prompt, ["tray"]] + go("notes.txt", "First [write notes.txt a]", 1) + [["card", "Done, not verified"]] + go("app.js", "Second [ask touch one] [sleep 60000]", 2) + [["card", "Needs you"], ["tray"], ["tray-go", "Second", "Show in Irbis"], ["state"], ["tray-go", "Second", "Allow Once"], ["card", "Working"], ["tray"], ["tray-go", "First"], ["wait", 200], ["state"], ["tray-go", "New Terminal"], ["wait", 300], ["tabs"], ["tray-go", "Connect to a Server"], ["wait", 200], shotUI("tray-servers")], agent: true, setup: shop)
    let l = { (n: Int) in o[n]["tray"] as! [String] }; XCTAssertEqual(l(0).first, "No agents running"); XCTAssertEqual(o[0]["calls"] as? Int, 0)
    XCTAssertEqual(o[1]["calls"] as? Int, 1); XCTAssertEqual(l(1).prefix(2).map { $0.components(separatedBy: " [").first! }, ["Needs you", "Second"]); XCTAssertTrue(l(1).contains("  touch one"), "\(l(1))"); XCTAssertTrue(l(1).contains("  Allow Once")); XCTAssertTrue(l(1).contains("  Deny")); XCTAssertTrue(l(1).contains("Ready to review")); XCTAssertFalse(l(1).contains { $0.contains("Always") || $0.contains("this agent") }, "\(l(1))")
    XCTAssertEqual(o[3]["calls"] as? Int, 0); XCTAssertTrue(l(3).contains("Working")); XCTAssertFalse(l(3).contains("Needs you")); XCTAssertEqual((o[5]["titles"] as! [String]).count, 2)
  }
  func testAnAgentAsksBeforeItRuns() throws {
    let o = try hired([["type", "irbis tab --run 'touch no.txt'; echo o''ne"], ["key", "return"], ["want", "touch no.txt"], ["key", "return"], ["key", "return"], ["wait", 300], ["shell", "ls $HOME > $HOME/before"], shotUI("want"), ["press", "Don’t allow"], ["until", "one"], ["tabs"]]
      + [["type", "irbis tab --run 'touch yes.txt; false' && irbis wait t2; echo t''wo"], ["key", "return"], ["want", "touch yes.txt; false"], ["press", "Allow for this agent"], ["until", "two"], ["text"]]
      + tells("irbis run t2 'touch yes.txt; false'; irbis wait t2; irbis read t2; echo th''ree", "three") + [["type", "irbis run t2 'sudo ls'; echo fo''ur"], ["key", "return"], ["want", "sudo ls"], ["state"], ["press", "Don’t allow"], ["until", "four"], ["text"], ["shell", "ls $HOME > $HOME/after; cat $HOME/before > $HOME/both; echo - >> $HOME/both; cat $HOME/after >> $HOME/both"], ["type", "cat both"], ["key", "return"], ["until", "yes.txt"], ["text"]])
    XCTAssertEqual((o[0]["titles"] as! [String]).count, 1, "a no leaves no tab behind"); let a = o[1]["text"] as! String; XCTAssertTrue(a.contains("The user said no. Nothing was run."), a); XCTAssertTrue(a.contains("Ended with exit code 1."), a)
    let b = o[3]["text"] as! String; XCTAssertEqual(b.components(separatedBy: "Ended with exit code 1.").count, 3, "the same kind of command was not asked again: \(b)"); XCTAssertEqual(b.components(separatedBy: "The user said no").count, 3); let c = o[4]["text"] as! String; XCTAssertFalse(c.contains("no.txt\n"), "Return in the terminal is no answer: \(c)"); XCTAssertTrue(c.contains("yes.txt"))
  }
  /// No answer is a no. And a question goes away with the agent that asked, or with its terminal, so that a late yes runs nothing.
  func testAQuestionEndsWithItsAgent() throws {
    let o = try hired([["type", "irbis tab --run 'touch no.txt'; echo o''ne"], ["key", "return"], ["want", "touch no.txt"], ["until", "has not answered(.|\n)*one"], ["tabs"], ["type", "irbis tab --run 'touch gone.txt' & sleep 1; kill $!; sleep 0.4; echo t''wo"], ["key", "return"], ["want", "touch gone.txt"], ["tabs"], ["until", "two"], ["tabs"]]
      + [["cmd", "t"], ["until", "% ?$"], ["cmd", "{"], ["type", "irbis tab --run 'touch closed.txt'"], ["key", "return"], ["want", "touch closed.txt"], ["cmd", "w"], ["wait", 200], ["sheet", "Close"], ["wait", 400], ["tabs"], ["type", "ls; echo th''ree"], ["key", "return"], ["until", "three"], ["text"]], env: ["IRBIS_PATIENCE": "4"])
    XCTAssertEqual(o[0]["want"] as? String, ""); XCTAssertEqual((o[0]["titles"] as! [String]).count, 1); XCTAssertEqual(o[1]["want"] as? String, "touch gone.txt"); XCTAssertEqual(o[2]["want"] as? String, "", "the agent is gone, and so is its question"); XCTAssertEqual((o[2]["titles"] as! [String]).count, 1)
    XCTAssertEqual(o[3]["want"] as? String, "", "the terminal is closed"); XCTAssertEqual((o[3]["titles"] as! [String]).count, 1); let t = o[4]["text"] as! String; for f in ["no.txt", "gone.txt", "closed.txt"] { XCTAssertFalse(t.contains(f), t) }
  }
  func testOpeningAFolderFromOutside() throws {
    let v = try XCTUnwrap(NSDictionary(contentsOfFile: Self.root + "/build/IrbisDriver.app/Contents/Info.plist")?["CFBundleShortVersionString"] as? String)
    let o = try run([prompt, ["shell", "mkdir -p $HOME/other; echo x > $HOME/other/f.txt"], ["open-url", "other/f.txt"], ["until", "% ?$"], ["type", "pwd"], ["key", "return"], ["until", "/other\n"], ["type", "irbis --version; irbis nowhere; which irbis"], ["key", "return"], ["until", "Irbis \(v)\nirbis: no folder at nowhere\n/.*/Resources/bin/irbis"], ["open-url", "other"], ["wait", 200], ["text"]])
    XCTAssertTrue((o.last!["text"] as! String).contains("Irbis \(v)"), "the same folder keeps its terminals")
  }
}
