import XCTest
@testable import NoktoCore

/// Runs the built app (build.sh driver) in a real window with real key and mouse events, a throwaway home and its own clipboard.
final class AppTests: XCTestCase {
  struct Failed: Error { let why: String }
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  func run(_ steps: [[Any]], home extra: [String: String] = [:], agent: Bool = false, env: [String: String] = [:], setup: ((String) throws -> Void)? = nil) throws -> [[String: Any]] {
    let home = NSTemporaryDirectory() + "nokto-app-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: home, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: home) }
    var files = extra; files[".zshrc"] = "PROMPT='%% '\n" + (extra[".zshrc"] ?? ""); files["steps"] = try (steps + [["quit"]]).map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
    for (n, t) in files { try t.write(toFile: home + "/" + n, atomically: true, encoding: .utf8) }
    let p = Process(); p.executableURL = URL(fileURLWithPath: Self.root + "/build/NoktoDriver.app/Contents/MacOS/Nokto"); p.environment = ["HOME": home, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "NOKTO_SCRIPT": home + "/steps", "NOKTO_OUT": home + "/out", "NOKTO_PROJECT": home, "USER": NSUserName()]
    if agent { let node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { fm.isExecutableFile(atPath: $0) } ?? LoginEnv.which("node")); p.environment!.merge(["NOKTO_FAKE_AGENT": (Self.root as NSString).deletingLastPathComponent + "/tests/fake-agent.mjs", "NOKTO_FAKE_NODE": node, "NOKTO_FAKE_DIR": home, "NOKTO_PROJECT": home + "/shop", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"]) { $1 } }
    p.environment!.merge(env) { $1 }; try setup?(home)
    try p.run(); let end = Date().addingTimeInterval(40); while p.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.02) }; if p.isRunning { p.terminate(); p.waitUntilExit(); throw Failed(why: "The app did not finish") }
    let out = try String(contentsOfFile: home + "/out", encoding: .utf8).split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    // Stops the test here. Going on would read results that are not there and crash the test itself.
    guard p.terminationReason == .exit else { throw Failed(why: "Nokto itself crashed with signal \(p.terminationStatus) after \(out.count) results. The report is in ~/Library/Logs/DiagnosticReports") }
    guard p.terminationStatus == 0 else { throw Failed(why: "The app ended with \(p.terminationStatus) after \(out.count) results") }; for o in out { if let f = o["failed"] { throw Failed(why: "\(f)\n\(o["text"] ?? "")") } }; return out
  }
  func shot(_ n: String) -> [Any] { try? FileManager.default.createDirectory(atPath: Self.root + "/build/shots", withIntermediateDirectories: true); return ["shot", Self.root + "/build/shots/\(n).png"] }
  let prompt: [Any] = ["until", "% ?$"]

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
  func testComposedTextIsShown() throws { let o = try run([prompt, ["marked", "かん"], ["wait", 80], shot("composing"), ["text"]]); XCTAssertFalse((o[0]["text"] as! String).contains("かん")) }

  // ---- agents ----
  private func shop(_ home: String) throws { let d = home + "/shop"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try "const user = undefined\nconsole.log(user.name)\n".write(toFile: d + "/app.js", atomically: true, encoding: .utf8); try "hello\n".write(toFile: d + "/notes.txt", atomically: true, encoding: .utf8); for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(d, a) } }
  private func words(_ o: [String: Any]) -> [String] { (o["cards"] as! [[String: Any]]).map { $0["word"] as! String } }
  func testPointSayProveKeepUndo() throws {
    let o = try run([prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["state"], ["key", "return"], ["type", "Fix it [sub app.js user.name=>1]"], ["key", "return"], ["count", 1], ["state"], ["card", "Fixed"], ["agent", "Fix it"], ["press", "Keep"], ["card", "Kept"], ["wait", 700], ["state"], ["agent", "Fix it"], ["press", "Undo Keep"], ["card", "Fixed"], ["wait", 700], ["state"], ["key", "escape"], ["key", "escape"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["command"] as? String, "node app.js"); XCTAssertEqual(o[0]["exit"] as? Int, 1); XCTAssertTrue((o[0]["targets"] as! [String])[0].contains("reading 'name'")); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true, "the terminal gets the keyboard back"); XCTAssertEqual(o[2]["changes"] as? [String], ["app.js"]); XCTAssertEqual(o[3]["changes"] as? [String], [])
  }
  func testPointWithTheMouseThenDenyThenToss() throws {
    let o = try run([prompt, ["wait", 300], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [ask touch x]"], ["key", "return"], ["card", "Needs you"], ["state"], ["agent", "Go"], ["press", "Deny"], ["card", "Done, not verified"], ["press", "Toss"], ["state"], ["press", "Really toss?"], ["wait", 500], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewing"] as? Bool, false, "a click in point mode must not open the file"); XCTAssertEqual(words(o[1]), ["Done, not verified"], "one click never tosses"); XCTAssertEqual(words(o[2]), ["Tossed"]); XCTAssertEqual(o[2]["viewing"] as? Bool, false, "nothing is left to review")
  }
  func testViewerLogAndStop() throws {
    let o = try run([prompt, ["wait", 300], ["file-row", "notes.txt"], ["wait", 200], ["state"], ["key", "escape"], ["cmd", "k"], ["file-row", "app.js"], ["type", "Go [say talking] [sleep 60000]"], ["key", "return"], ["card", "Working"], ["wait", 2500], ["agent", "Go"], ["wait", 400], ["state"], ["press", "Stop"], ["card", "Stopped"], ["cmd", "w"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewer"] as? String, "hello"); XCTAssertTrue((o[1]["viewer"] as! String).contains("talking"), "\(o[1])"); XCTAssertEqual(o[2]["viewing"] as? Bool, false)
  }
  func testEscapeLeavesPointModeAndTypingGoesOn() throws { let o = try run([prompt, ["wait", 200], ["cmd", "k"], ["state"], ["key", "escape"], ["state"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]], agent: true, setup: shop); XCTAssertEqual(o[0]["point"] as? Bool, true); XCTAssertEqual(o[1]["point"] as? Bool, false); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true) }

  func testArrowsPickAnIdeaAndTheBoxNeverCoversTheError() throws {
    let o = try run([["size", 1000, 600], prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 150], ["state"], ["key", "escape"], ["cmd", "b"], ["wait", 300], ["type", "node tall.js"], ["key", "return"], ["until", "f29(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 300], ["state"], shotUI("tall"), ["key", "down"], ["key", "down"], ["key", "return"], ["wait", 2500], ["state"]], agent: true, setup: { h in try self.shop(h); try ("Error.stackTraceLimit = 60\n" + (0..<40).map { "function f\($0)() { " + ($0 == 39 ? "throw new Error('deep')" : "f\($0 + 1)()") + " }\n" }.joined() + "f0()\n").write(toFile: h + "/shop/tall.js", atomically: true, encoding: .utf8) })
    XCTAssertEqual(o[0]["covers"] as? Bool, false); XCTAssertEqual(o[1]["point"] as? Bool, true); XCTAssertEqual(o[1]["covers"] as? Bool, false); XCTAssertEqual((o[2]["cards"] as! [[String: Any]]).first?["request"] as? String, "Explain why this happens")
  }
  func testSeveralAgentsInTheWindow() throws {
    let go = { (f: String, t: String, n: Int) -> [[Any]] in (n > 1 ? [["press", "Files"]] : []) + [["cmd", "k"], ["file-row", f], ["type", t], ["key", "return"], ["count", n]] }, one: [[Any]] = [prompt, ["wait", 300], ["cmd", ","], ["wait", 150]] + Array(repeating: ["press", "Fewer agents at once"], count: 2) + [shotUI("limit"), ["key", "escape"]]
    let o = try run(one + go("notes.txt", "First [write notes.txt a] [sleep 60000]", 1) + go("app.js", "Second [write notes.txt b] [ask touch one] [ask touch one more] [sleep 60000]", 2) + go("app.js", "Third [sleep 60000]", 3) + [["card", "Needs you"], ["card", "Queued"], ["wait", 2600], ["state"], ["press", "Agents"], shotUI("agents"), ["agent", "Second"], shotUI("needs-you"), ["press", "Allow for this agent"], ["wait", 600], ["state"], ["cmd", ","], ["wait", 100], ["press", "More agents at once"], ["key", "escape"], ["wait", 400], ["state"]], agent: true, setup: shop)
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
    let o = try run([prompt, ["wait", 300]] + go("notes.txt", "Apple [write a.txt a]", 1) + go("notes.txt", "Banana [write b.txt b]", 2) + go("notes.txt", "Cherry [write c.txt c]", 3) + [["ready", 3], ["press", "Agents"], ["cmd", "j"], ["state"], ["type", "j"], ["key", "return"], ["wait", 200], ["state"], ["type", "k"], ["wait", 200], ["state"], shotUI("review"), ["press", "Keep"], ["card", "Kept"], ["wait", 300], ["state"], ["press", "Toss"], ["press", "Really toss?"], ["wait", 400], ["state"], ["cmd", "1"], ["wait", 100], ["state"], ["key", "escape"], ["state"], ["agent", "Cherry"], ["state"], ["press", "Close details"], ["key", "escape"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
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
    let o = try run([prompt, ["type", "echo one"], ["key", "return"], ["until", "\none\n"], ["cmd", "d"], prompt, ["tabs"], ["type", "cd /usr/lib"], ["key", "return"], ["wait", 200], ["cmd", "D"], prompt, ["type", "pwd"], ["key", "return"], ["until", "\n/usr/lib\n"], ["tabs"], ["bar", -120, 0], ["tabs"], shotUI("splits"), ["cmd", "]"], ["tabs"], ["cmd", "t"], prompt, ["type", "sleep 30"], ["key", "return"], ["wait", 200], ["tabs"], shotUI("tabs"), ["cmd", "{"], ["wait", 100], ["tabs"], ["cmd", "w"], ["cmd", "w"], ["cmd", "w"], ["wait", 100], ["tabs"], ["cmd", "w"], prompt, ["tabs"], ["type", "echo fresh"], ["key", "return"], ["until", "\nfresh\n"]])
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
    let o = try run([prompt, ["type", "clear; printf 'go https://nokto.test/a now\\n\\e]8;;https://nokto.test/hidden\\e\\\\here\\e]8;;\\e\\\\\\n'"], ["key", "return"], ["wait", 300], ["over-link", 5, 0], shotUI("link"), ["over-link", 1, 1], shotUI("link-hidden"), ["open-link", 5, 0], ["open-link", 1, 1], ["open-link", 0, 0], ["tabs"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]]); XCTAssertEqual(o[0]["opened"] as? [String], ["https://nokto.test/a", "https://nokto.test/hidden"])
  }
  func testTabsComeBackAfterARestart() throws {
    let data = NSTemporaryDirectory() + "nokto-data-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: data) }; let keep = ["NOKTO_DATA": data, "NOKTO_PROJECT": Self.root]
    let a = try run([prompt, ["cmd", "d"], prompt, ["type", "cd /usr/share"], ["key", "return"], ["wait", 200], ["cmd", "t"], prompt, ["type", "cd /usr/bin"], ["key", "return"], ["wait", 200], ["cmd", "{"], ["wait", 200], ["cmd", "]"], ["wait", 100], ["tabs"]], env: keep), b = try run([prompt, ["tabs"], ["cmd", "}"], prompt, ["wait", 200], ["tabs"]], env: keep)
    XCTAssertEqual(b[0]["titles"] as? [String], a[0]["titles"] as? [String]); XCTAssertEqual(b[0]["panes"] as? Int, 2); XCTAssertEqual(b[0]["shells"] as? Int, 2, "the other tab waits until it is opened"); XCTAssertEqual(b[0]["pane"] as? Int, a[0]["pane"] as? Int); XCTAssertEqual(b[0]["folder"] as? String, a[0]["folder"] as? String); XCTAssertEqual(b[1]["folder"] as? String, "/usr/bin"); XCTAssertEqual(b[1]["shells"] as? Int, 3)
    let h = History(data + "/history.jsonl").read(); XCTAssertEqual(h.map(\.command), ["cd /usr/share", "cd /usr/bin"]); XCTAssertEqual(h.map(\.exit), [0, 0])
  }

  // ---- real programs ----
  func testLess() throws { let o = try run([prompt, ["type", "seq 1 500 | less"], ["key", "return"], ["until", "1\n2\n3\n(.|\n)*:"], ["type", " "], ["wait", 100], ["type", "/321"], ["key", "return"], ["wait", 200], ["text"], shot("less"), ["type", "q"], ["until", "% ?$"], ["wait", 100], ["text"]]); XCTAssertTrue((o[0]["text"] as! String).contains("321")); XCTAssertFalse((o[1]["text"] as! String).contains("321"), "less leaves nothing behind") }
  func testTopRedrawsAndEnds() throws { let o = try run([prompt, ["type", "top -s 1"], ["key", "return"], ["until", "Processes:(.|\n)*PID"], ["wait", 2300], shot("top"), ["text"], ["size", 1100, 600], ["wait", 1300], shot("top-small"), ["type", "q"], ["until", "% ?$"], ["type", "echo out"], ["key", "return"], ["until", "\nout\n"]]); XCTAssertTrue((o[0]["text"] as! String).contains("CPU usage")) }
  func testALongRunningServerSurvivesTabsAndEndsWithThem() throws {
    let mark = "71.\(getpid())\(Int.random(in: 1000...9999))", o = try run([prompt, ["type", "sh server.sh"], ["key", "return"], ["until", "tick 3"], ["cmd", "t"], prompt, ["wait", 2200], ["cmd", "{"], ["until", "tick 1[0-9]"], ["shell", "pgrep -xf 'sleep \(mark)' | wc -l"], ["cmd", "w"], ["wait", 500], ["shell", "pgrep -xf 'sleep \(mark)' | wc -l"]], home: ["server.sh": "sleep \(mark) &\ni=0; while [ $i -lt 200 ]; do i=$((i+1)); echo tick $i; sleep 0.25; done\n"])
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
      ["cmd", "u"], ["wait", 100], ["usage"], shotUI("usage"), ["press", "Turn on"], ["usage"], ["key", "escape"], ["cmd", ","], ["wait", 150], shotUI("settings"), ["press", "Send a test"], ["press", "Smaller budget"], ["press", "Budget"], ["key", "escape"], ["usage"], ["press", "Stop here"], ["ready", 1], ["state"]], agent: true, setup: { h in try self.shop(h); for f in ["CLAUDE.md", "GEMINI.md", "AGENTS.md", "README.md"] { try "x\n".write(toFile: h + "/shop/" + f, atomically: true, encoding: .utf8) } })
    XCTAssertEqual(o[0]["meter"] as? String, "Claude usage, not reported yet"); XCTAssertTrue((o[1]["panel"] as! String).contains("Limits not available yet.")); XCTAssertEqual(o[2]["ask"] as? String, "stuck"); XCTAssertEqual(o[2]["meter"] as? String, "Claude usage. 5 hour limit 87% used, Weekly limit 46% used")
    let told = o[2]["told"] as! [[String]]; XCTAssertEqual(told.flatMap { $0 }.filter { $0.contains("May be stuck") }.isEmpty, false, "\(told)"); let p = o[3]["panel"] as! String; for t in ["87% used", "46% used", "Resets in 2h 13m", "Updated"] { XCTAssertTrue(p.contains(t), "\(t)\n\(p)") }
    XCTAssertEqual(o[4]["saver"] as? Bool, true); XCTAssertEqual(o[5]["budget"] as? Int, 1_000_000); XCTAssertEqual((o[5]["told"] as! [[String]]).last?[1], "Notifications work"); XCTAssertEqual(o[5]["muted"] as? [String], ["budget"]); XCTAssertEqual((o[6]["cards"] as! [[String: Any]])[0]["state"] as? String, "done")
  }
}
