import XCTest

/// Writing notes on lines in the real window.
extension AppTests {
  private func notes(_ o: [String: Any]) -> [String] { o["notes"] as! [String] }; private func buttons(_ o: [String: Any]) -> [String] { o["buttons"] as! [String] }
  func testANoteOnALineGoesBackToTheAgent() throws {
    let o = try run([prompt, ["wait", 300], ["cmd", "k"], ["file-row", "app.js"], ["type", "Change it [sub app.js undefined=>null]"], ["key", "return"], ["count", 1], ["ready", 1], ["agent", "Change it"], ["wait", 400], ["notes"], ["line", "app.js", 1], ["type", "Make it a real user"], ["notes"], ["key", "return"], ["notes"],
      ["line", "app.js", 1, "old"], ["type", "never"], ["key", "escape"], ["notes"], ["line", "app.js", 1, "old"], ["type", "Why?"], ["press", "Add note"], ["notes"], ["note-row", "Make it"], ["type", " [sub app.js null=>1]"], ["key", "return"], ["note-row", "Why?", "x"], ["notes"],
      ["press", "Send 1 note"], ["wait", 300], ["ready", 1], ["agent", "Change it"], ["wait", 400], ["notes"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(notes(o[0]), []); XCTAssertTrue(buttons(o[0]).contains("Keep!"), "\(buttons(o[0]))"); XCTAssertEqual(notes(o[1]), ["write 1 after 1: "]); XCTAssertEqual(notes(o[2]), ["remark 1 after 1: Make it a real user"]); XCTAssertTrue(buttons(o[2]).contains("Send 1 note!"), "\(buttons(o[2]))"); XCTAssertTrue(buttons(o[2]).contains("Keep"), "Keep steps back: \(buttons(o[2]))")
    XCTAssertEqual(notes(o[3]).count, 1, "Escape writes nothing"); XCTAssertEqual(Set(notes(o[4])), ["remark 1 old after 0: Why?", "remark 1 after 1: Make it a real user"]); XCTAssertTrue(buttons(o[4]).contains("Send 2 notes!"), "\(buttons(o[4]))"); XCTAssertEqual(notes(o[5]), ["remark 1 after 1: Make it a real user [sub app.js null=>1]"])
    XCTAssertEqual(notes(o[6]), []); XCTAssertTrue(buttons(o[6]).contains("Keep!"), "\(buttons(o[6]))"); XCTAssertTrue((o[7]["viewer"] as! String).contains("const user = 1"), "\(o[7]["viewer"]!)")
  }
  func testNotesOnYourOwnFilesWaitInTheAgentOfYourTerminal() throws {
    let o = try run([["until", "% ?$"], ["type", "claude"], ["key", "return"], ["guest", "Claude Code, Claude Code, your turn"], ["press", "Files"], ["wait", 300], ["file-row", "app.js"], ["wait", 500], ["line", "app.js", 2], ["type", "Not in the log"], ["key", "return"], ["notes"], ["press", "Send 1 note to Claude Code"], ["wait", 400], ["notes"], ["update-state"], ["text"]], home: [".zshrc": "export PATH=$HOME/bin:$PATH\n"], agent: true) { h in
      try self.shop(h); try "const user = undefined\nconsole.log(user.name, 1)\n".write(toFile: h + "/shop/app.js", atomically: true, encoding: .utf8); try FileManager.default.createDirectory(atPath: h + "/bin", withIntermediateDirectories: true); let f = h + "/bin/claude"
      try "#!/bin/sh\nprintf '\\033]0;Claude Code\\007\\033[?2004hready\\n'; read a; echo \"sent\"; read b\n".write(toFile: f, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f)
    }
    XCTAssertEqual(notes(o[0]), ["remark 2 after 2: Not in the log"]); XCTAssertTrue(buttons(o[0]).contains("Send 1 note to Claude Code!"), "\(buttons(o[0]))"); XCTAssertEqual(notes(o[1]), []); XCTAssertTrue((o[2]["toast"] as! String).contains("Press Return there")); let t = o[3]["text"] as! String
    XCTAssertTrue(t.contains("app.js, line 2"), t); XCTAssertTrue(t.contains("Not in the log")); XCTAssertFalse(t.contains("\nsent"), "you press Return yourself")
  }
}
