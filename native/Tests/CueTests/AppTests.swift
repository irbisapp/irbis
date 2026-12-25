import XCTest

/// Runs the built app (build.sh first) in a real window with real key and mouse events, a throwaway home and its own clipboard.
final class AppTests: XCTestCase {
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  func run(_ steps: [[Any]], home extra: [String: String] = [:]) throws -> [[String: Any]] {
    let home = NSTemporaryDirectory() + "cue-app-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: home, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: home) }
    var files = extra; files[".zshrc"] = "PROMPT='%% '\n" + (extra[".zshrc"] ?? ""); files["steps"] = try (steps + [["quit"]]).map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
    for (n, t) in files { try t.write(toFile: home + "/" + n, atomically: true, encoding: .utf8) }
    let p = Process(); p.executableURL = URL(fileURLWithPath: Self.root + "/build/Cue.app/Contents/MacOS/Cue"); p.environment = ["HOME": home, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "CUE_SCRIPT": home + "/steps", "CUE_OUT": home + "/out", "USER": NSUserName()]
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
}
