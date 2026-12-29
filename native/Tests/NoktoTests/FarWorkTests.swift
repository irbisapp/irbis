import XCTest
@testable import NoktoCore

/// Agents of Nokto that work on a server, in the real app. The "server" is another home folder on this Mac.
extension AppTests {
  private struct Far { var home: String, server: String, go: ([[Any]]) throws -> [[String: Any]], sh: (String) throws -> String }
  private func farm() throws -> Far {
    let h = NSTemporaryDirectory() + "nokto-farwork-" + UUID().uuidString, s = "/tmp/nokto-farwork-" + UUID().uuidString.prefix(8), fm = FileManager.default; for d in [h + "/data", h + "/.ssh", h + "/bin", s] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
    try "PS1='far$ '\n".write(toFile: s + "/.profile", atomically: true, encoding: .utf8); try "Host box\n".write(toFile: h + "/.ssh/config", atomically: true, encoding: .utf8); try fm.copyItem(atPath: Self.root + "/Tests/ssh", toPath: h + "/bin/ssh"); try "PROMPT='%% '\nexport PATH=\"\(h)/bin:$PATH\" FAR_HOME=\(s)\n".write(toFile: h + "/.zshrc", atomically: true, encoding: .utf8)
    addTeardownBlock { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill"); p.arguments = ["-f", s + "/.nokto/keep-1"]; try? p.run(); p.waitUntilExit(); [h, s].forEach { try? fm.removeItem(atPath: $0) } }
    let sh = { (c: String) throws -> String in let r = try Exec.run("/bin/sh", ["-c", c], cwd: s, env: ["HOME": s, "PATH": "/usr/bin:/bin"]); XCTAssertEqual(r.code, 0, r.err); return String(decoding: r.out, as: UTF8.self) }
    _ = try sh("mkdir -p \"my shop\" && cd \"my shop\" && printf 'one\ntwo\nthree\n' > app.js && printf 'check:\n\t@grep -q TWO app.js && echo fine\n' > Makefile && echo 'API_KEY=1234' > .env && git init -q -b trunk && git add app.js Makefile && git -c user.name=t -c user.email=t@t commit -qm x && echo 'mine, not committed' > draft.txt")
    return Far(home: h, server: s, go: { try self.run($0, agent: true, env: ["HOME": h, "NOKTO_DATA": h + "/data", "NOKTO_PROJECT": "", "NOKTO_FAKE_DIR": h]) }, sh: sh)
  }
  private var enter: [[Any]] { [["wait", 300], ["choose-menu", "Connect to a Server…"], ["type", "box"], ["key", "return"], ["until", "Add it"], ["key", "return"], ["until", "far\\$ ?$"], ["type", "cd my*"], ["key", "return"], ["wait", 2500]] }
  private var back: [[Any]] { [["wait", 300], ["choose-menu", "Connect to a Server…"], ["type", "box"], ["key", "return"], ["until", "far\\$ ?$"], ["wait", 2500]] }
  private func on(_ file: String, _ t: String, _ n: Int) -> [[Any]] { [["press", "Files"], ["wait", 200], ["cmd", "k"], ["wait", 200], ["file-row", file], ["wait", 200], ["type", t], ["key", "return"], ["count", n]] }
  private func copies(_ f: Far) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: f.server + "/.nokto/work")) ?? []).filter { !$0.hasPrefix(".") } }

  /// Pointing, a question before a command, the project's own check, Keep and Undo Keep. Everything happens there.
  func testAnAgentWorksOnAServer() throws {
    let f = try farm(), a = try f.go(enter + on("app.js", "[sub app.js two=>TWO] [write new/file.txt hi] [ask touch \"$HOME/asked\"]", 1) + [["card", "Needs you"], ["wait", 300], ["agent", ""], ["wait", 300], ["details"], shotUI("far-asks"), ["press", "Allow once"], ["wait", 2500], ["details"], ["press", "Run it"], ["wait", 4000], ["state"], ["details"], shotUI("far-done")])
    XCTAssertFalse(a.contains { $0["failed"] != nil }, "\(a)"); let c = (a.first { $0["cards"] != nil }!["cards"] as! [[String: Any]])[0]; XCTAssertEqual(c["files"] as? [String], ["app.js", "new/file.txt", "ran.txt"], "\(a)")
    XCTAssertEqual(copies(f).count, 1, "its own copy, on the server"); XCTAssertEqual(try f.sh("cat 'my shop/app.js'"), "one\ntwo\nthree\n", "your folder there is untouched"); XCTAssertEqual(try f.sh("cat \"$HOME\"/.nokto/work/*/draft.txt"), "mine, not committed\n", "it starts from your files as they are"); XCTAssertEqual(try f.sh("ls \"$HOME\"/.nokto/work/*/.env 2>/dev/null; true"), "", "secrets stay out")
    let b = try f.go(back + [["press", "Agents"], ["agent", ""], ["wait", 600], ["press", "Keep"], ["card", "Kept"], ["wait", 500], ["aside"], ["shell", "cat '\(f.server)/my shop/app.js' '\(f.server)/my shop/new/file.txt'"], ["agent", ""], ["wait", 300], ["press", "Undo Keep"], ["wait", 1500], ["state"]] as [[Any]])
    XCTAssertFalse(b.contains { $0["failed"] != nil }, "\(b)"); XCTAssertTrue("\(b)".contains("TWO"), "\(b)"); XCTAssertEqual(try f.sh("cat 'my shop/app.js'; ls 'my shop/new' 2>/dev/null; true"), "one\ntwo\nthree\n", "undone"); XCTAssertEqual(copies(f), [], "its copy is gone after Keep"); XCTAssertEqual(try f.sh("cat 'my shop/draft.txt'"), "mine, not committed\n")
  }
  /// Your file there changed too, so nothing is written and Nokto says which file.
  func testAConflictOnAServer() throws {
    let f = try farm(), o = try f.go(enter + on("app.js", "[sub app.js two=>TWO]", 1) + [["card", "Needs you"], ["agent", ""], ["wait", 300], ["press", "Do not run it"], ["card", "Done, not verified"], ["wait", 300], ["shell", "printf 'one\nother\nthree\n' > '\(f.server)/my shop/app.js'"], ["press", "Keep"], ["wait", 2000], ["details"], ["notes"], shotUI("far-conflict"), ["press", "Toss"], ["wait", 200], ["press", "Really toss?"], ["wait", 1500], ["state"]])
    XCTAssertFalse(o.contains { $0["failed"] != nil }, "\(o)"); XCTAssertEqual(try f.sh("cat 'my shop/app.js'"), "one\nother\nthree\n"); XCTAssertTrue((o.first { $0["notes"] != nil }!["buttons"] as! [String]).contains { $0.hasPrefix("Resolve with an agent") }, "\(o)"); XCTAssertEqual(copies(f), [], "Toss takes the copy away")
    XCTAssertEqual(try f.sh("cd 'my shop' && git for-each-ref refs/nokto | wc -l | tr -d ' '; git worktree list | wc -l | tr -d ' '"), "0\n1\n", "nothing of it stays in the repository")
  }
  /// Without a connection an agent says so and nothing is lost. When it is back, a new run first ends what the earlier one left there.
  func testALostConnectionAndAnAgent() throws {
    let f = try farm(), left = "pgrep -f '^sleep 7[7]31' | wc -l | tr -d ' '"
    let o = try f.go(enter + on("app.js", "[write a.txt a] [child 7731] [sleep 60000]", 1) + [["card", "Working"], ["wait", 3000], ["shell", "touch \(f.server)/down"], ["agent", ""], ["wait", 200], ["press", "Stop"], ["card", "Stopped"], ["wait", 300], ["shell", left], ["press", "Retry"], ["wait", 1500], ["state"], ["shell", "grep -rl 'no connection to box' '\(f.home)/data' | wc -l | tr -d ' '"], shotUI("far-lost-agent"), ["shell", "rm \(f.server)/down"], ["wait", 3500], ["press", "Retry"], ["wait", 5000], ["state"], ["press", "Stop"], ["card", "Stopped"], ["wait", 500], ["shell", left]])
    XCTAssertFalse(o.contains { $0["failed"] != nil }, "\(o)"); let c = o.compactMap { ($0["cards"] as? [[String: Any]])?.first?["state"] as? String }; XCTAssertEqual(c, ["failed", "working"], "\(o)"); let said = o.compactMap { $0["shell"] as? String }; XCTAssertNotEqual(said.dropFirst(2).first?.trimmingCharacters(in: .whitespacesAndNewlines), "0", "it says why: \(said)")
    XCTAssertEqual(try f.sh(left), "0\n", "\(o)"); XCTAssertEqual(try f.sh("cat 'my shop/app.js'"), "one\ntwo\nthree\n")
  }
  func testWordsAboutAServer() {
    XCTAssertEqual(Failure.far("box", "mux: Connection closed", "Claude Code", 255).kind, .interrupted); XCTAssertTrue(Failure.far("box", "Nokto: not installed", "Claude Code", 127).message.contains("not installed on box")); XCTAssertNotEqual(Failure.far(nil, "x", "Claude Code", 255).kind, .interrupted)
    XCTAssertEqual(Remote.server("ssh://me@box:22/home/me/my shop"), "me@box:22"); XCTAssertEqual(Remote.plain("ssh://box/a b/c"), "/a b/c"); XCTAssertNil(Remote.server("/Users/me")); XCTAssertNil(Remote.server("ssh://box")); XCTAssertEqual(Remote.home("ssh://box/a/b"), "ssh://box")
  }
}
