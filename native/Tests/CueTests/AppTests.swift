import XCTest
@testable import CueCore

/// Runs the built app (build.sh first) in a real window with real key and mouse events, a throwaway home and its own clipboard.
final class AppTests: XCTestCase {
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  func run(_ steps: [[Any]], home extra: [String: String] = [:], agent: Bool = false, setup: ((String) throws -> Void)? = nil) throws -> [[String: Any]] {
    let home = NSTemporaryDirectory() + "cue-app-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: home, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: home) }
    var files = extra; files[".zshrc"] = "PROMPT='%% '\n" + (extra[".zshrc"] ?? ""); files["steps"] = try (steps + [["quit"]]).map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
    for (n, t) in files { try t.write(toFile: home + "/" + n, atomically: true, encoding: .utf8) }
    let p = Process(); p.executableURL = URL(fileURLWithPath: Self.root + "/build/Cue.app/Contents/MacOS/Cue"); p.environment = ["HOME": home, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "CUE_SCRIPT": home + "/steps", "CUE_OUT": home + "/out", "CUE_PROJECT": home, "USER": NSUserName()]
    if agent { let node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { fm.isExecutableFile(atPath: $0) } ?? LoginEnv.which("node")); p.environment!.merge(["CUE_FAKE_AGENT": (Self.root as NSString).deletingLastPathComponent + "/tests/fake-agent.mjs", "CUE_FAKE_NODE": node, "CUE_FAKE_DIR": home, "CUE_PROJECT": home + "/shop", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"]) { $1 } }
    try setup?(home)
    try p.run(); let end = Date().addingTimeInterval(40); while p.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.02) }; if p.isRunning { p.terminate(); XCTFail("The app did not finish") }; XCTAssertEqual(p.terminationStatus, 0)
    let out = try String(contentsOfFile: home + "/out", encoding: .utf8).split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    for o in out { if let f = o["failed"] { XCTFail("\(f)\n\(o["text"] ?? "")") } }; return out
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
    let o = try run([prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["state"], ["key", "return"], ["type", "Fix it [sub app.js user.name=>1]"], ["key", "return"], ["wait", 150], ["state"], ["card", "Fixed"], ["press", "Keep"], ["card", "Kept"], ["wait", 700], ["state"], ["press", "Undo Keep"], ["card", "Fixed"], ["wait", 700], ["state"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped\n"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["command"] as? String, "node app.js"); XCTAssertEqual(o[0]["exit"] as? Int, 1); XCTAssertTrue((o[0]["targets"] as! [String])[0].contains("reading 'name'")); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true, "the terminal gets the keyboard back"); XCTAssertEqual(o[2]["changes"] as? [String], ["app.js"]); XCTAssertEqual(o[3]["changes"] as? [String], [])
  }
  func testPointWithTheMouseThenDenyThenToss() throws {
    let o = try run([prompt, ["wait", 300], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [ask touch x]"], ["key", "return"], ["card", "Needs you"], ["state"], ["press", "Deny"], ["card", "Done, not verified"], ["press", "Toss"], ["state"], ["press", "Toss for good?"], ["wait", 500], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewing"] as? Bool, false, "a click in point mode must not open the file"); XCTAssertEqual(words(o[1]), ["Done, not verified"], "one click never tosses"); XCTAssertEqual(words(o[2]), [])
  }
  func testViewerLogAndStop() throws {
    let o = try run([prompt, ["wait", 300], ["file-row", "notes.txt"], ["wait", 200], ["state"], ["key", "escape"], ["cmd", "k"], ["file-row", "app.js"], ["type", "Go [say talking] [sleep 60000]"], ["key", "return"], ["card", "Working"], ["wait", 2500], ["press", "Open log"], ["wait", 400], ["state"], ["cmd", "w"], ["press", "Stop"], ["card", "Stopped"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["viewer"] as? String, "hello"); XCTAssertTrue((o[1]["viewer"] as! String).contains("talking"), "\(o[1])"); XCTAssertEqual(o[2]["viewing"] as? Bool, false)
  }
  func testEscapeLeavesPointModeAndTypingGoesOn() throws { let o = try run([prompt, ["wait", 200], ["cmd", "k"], ["state"], ["key", "escape"], ["state"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]], agent: true, setup: shop); XCTAssertEqual(o[0]["point"] as? Bool, true); XCTAssertEqual(o[1]["point"] as? Bool, false); XCTAssertEqual(o[1]["terminal_focus"] as? Bool, true) }

  func testArrowsPickAnIdeaAndTheBoxNeverCoversTheError() throws {
    let o = try run([["size", 1000, 600], prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 150], ["state"], ["key", "escape"], ["cmd", "j"], ["wait", 300], ["type", "node tall.js"], ["key", "return"], ["until", "f29(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["wait", 300], ["state"], shotUI("tall"), ["key", "down"], ["key", "down"], ["key", "return"], ["wait", 2500], ["state"]], agent: true, setup: { h in try self.shop(h); try ("Error.stackTraceLimit = 60\n" + (0..<40).map { "function f\($0)() { " + ($0 == 39 ? "throw new Error('deep')" : "f\($0 + 1)()") + " }\n" }.joined() + "f0()\n").write(toFile: h + "/shop/tall.js", atomically: true, encoding: .utf8) })
    XCTAssertEqual(o[0]["covers"] as? Bool, false); XCTAssertEqual(o[1]["point"] as? Bool, true); XCTAssertEqual(o[1]["covers"] as? Bool, false); XCTAssertEqual((o[2]["cards"] as! [[String: Any]]).first?["request"] as? String, "Explain why this happens")
  }
  func shotUI(_ n: String) -> [Any] { ["ui", Self.root + "/build/shots/\(n).png"] }
}
