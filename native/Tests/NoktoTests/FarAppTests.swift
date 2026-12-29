import XCTest
@testable import NoktoCore

/// Tabs on a server, in the real app.
extension AppTests {
  /// A home, a server, and how to start Nokto there.
  private func world() throws -> (String, String, ([[Any]]) throws -> [[String: Any]]) {
    let h = NSTemporaryDirectory() + "nokto-far-" + UUID().uuidString, s = "/tmp/nokto-far-" + UUID().uuidString.prefix(8), fm = FileManager.default; for d in [h + "/data", h + "/.ssh", h + "/bin", s] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
    try "PS1='far$ '\n".write(toFile: s + "/.profile", atomically: true, encoding: .utf8); try "Host box\n  HostName box.invalid\nHost *\n".write(toFile: h + "/.ssh/config", atomically: true, encoding: .utf8); try fm.copyItem(atPath: Self.root + "/Tests/ssh", toPath: h + "/bin/ssh"); try "PROMPT='%% '\nexport PATH=\"\(h)/bin:$PATH\" FAR_HOME=\(s)\n".write(toFile: h + "/.zshrc", atomically: true, encoding: .utf8)
    addTeardownBlock { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill"); p.arguments = ["-f", s + "/.nokto/keep-1"]; try? p.run(); p.waitUntilExit(); [h, s].forEach { try? fm.removeItem(atPath: $0) } }
    return (h, s, { try self.run($0, env: ["HOME": h, "NOKTO_DATA": h + "/data", "NOKTO_PROJECT": ""]) })
  }
  private var far: [Any] { ["until", "far\\$ ?$"] }; private var connect: [[Any]] { [["wait", 300], ["choose-menu", "Connect to a Server…"], ["palette"], ["type", "box"], ["key", "return"], ["until", "Add it"], ["key", "return"], ["until", "far\\$ ?$"]] }
  private func names(_ s: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: s + "/.nokto/run")) ?? []).filter { !$0.hasPrefix(".") } }
  private func first(_ o: [String: Any]) throws -> [String: Any] { try XCTUnwrap((o["far"] as? [[String: Any]])?.first) }

  /// Connect, run something, quit, come back: it went on there. The same after an update. Closing the tab ends it there.
  func testAServer() throws {
    let (_, s, go) = try world(), count = "i=0; while [ $i -lt 400 ]; do i=$((i+1)); echo tick $i; sleep 0.1; done"; try count.write(toFile: s + "/count.sh", atomically: true, encoding: .utf8)
    let a = try go(connect + [["type", "pwd; sh count.sh"], ["key", "return"], ["until", "tick 5"], ["wait", 700], ["far"], ["tabs"], ["cmd", "t"], far, ["type", "echo second"], ["key", "return"], ["until", "\nsecond\n"], ["tabs"], ["leave"]])
    XCTAssertEqual(a[0]["titles"] as? [String], ["box"], "names from the ssh config, without patterns"); let f = try first(a[1]); XCTAssertEqual(f["state"] as? String, "on"); XCTAssertEqual(f["program"] as? String, "sh"); XCTAssertEqual(a[2]["front"] as? String, "box"); XCTAssertEqual((a[3]["titles"] as? [String])?.count, 2); XCTAssertEqual(names(s).count, 2); Thread.sleep(forTimeInterval: 1)
    let b = try go([["wait", 300], ["choose-menu", "Connect to a Server…"], ["type", "box"], ["key", "return"], ["until", "\nsecond\n"], ["cmd", "{"], ["until", "tick [3-9][0-9]"], ["wait", 300], ["text"], ["tabs"], ["ctrl", "c"], far, ["type", "echo here"], ["key", "return"], ["until", "\nhere\n"], ["wait", 700], ["cmd", "w"], ["wait", 700], ["tabs"], ["type", "export KEEP=yes"], ["key", "return"], far, ["ending", "update"]])
    let c = try go([["until", "\nsecond\n"], ["type", "echo $KEEP again"], ["key", "return"], ["until", "yes again"], ["wait", 700], ["far"]]); XCTAssertEqual(try first(c[0])["state"] as? String, "on")
    let t = (b[0]["text"] as! String).components(separatedBy: "\n").compactMap { $0.hasPrefix("tick ") ? Int($0.dropFirst(5)) : nil }; XCTAssertEqual(t, Array(1...(t.last ?? 1)), "no line is missing or there twice"); XCTAssertEqual(b[1]["front"] as? String, "box"); XCTAssertEqual((b[2]["titles"] as? [String])?.count, 1); XCTAssertEqual(names(s).count, 1, "the closed tab ended on the server, the other goes on")
  }
  /// The connection breaks: a line says so, typing goes nowhere, and it comes back by itself.
  func testALostConnection() throws {
    let (_, s, go) = try world(); let o = try go(connect + [["wait", 400], ["shell", "touch \(s)/down; pkill -f '\(s)/.nokto/keep-1 join'; pkill -f 'keep-1 join.*'\(s)"], ["wait", 100]] + [["shell", "for p in $(pgrep -f '\(s)' | head -20); do ps -o pid=,ppid=,args= -p $p; done"], ["wait", 1600], ["far"], ["type", "echo lost"], ["key", "return"], ["wait", 200], shotUI("far-lost"), ["shell", "rm \(s)/down"], ["key", "return"], ["wait", 5000], ["far"], ["type", "echo found"], ["key", "return"], ["until", "\nfound\n"], ["text"]])
    let l = try first(o[3]); XCTAssertEqual(l["state"] as? String, "lost", "\(o[2])"); XCTAssertEqual(l["bar"] as? String, "box"); XCTAssertTrue((l["sign"] as? String ?? "").contains("is gone. Trying again"), "\(l)"); let b = try first(o.last { $0["far"] != nil }!); XCTAssertEqual(b["state"] as? String, "on"); XCTAssertEqual(b["sign"] as? String, ""); XCTAssertFalse((o.last!["text"] as! String).contains("echo lost"), "nothing typed in between was sent")
  }
  /// A click on localhost:39417 in a server's terminal, and a picture for an agent there.
  func testAPortAndAFileOfAServer() throws {
    let (h, s, go) = try world(); try Data((0..<70_000).map { UInt8($0 % 251) }).write(to: URL(fileURLWithPath: h + "/my shot's.png")); try "x".write(toFile: h + "/plain.txt", atomically: true, encoding: .utf8)
    let o = try go(connect + [["type", "clear; echo http://127.0.0.1:39417/a?b=1"], ["key", "return"], ["wait", 600], ["open-link", 12, 0], ["wait", 900], ["tabs"], ["type", "ls -l "], ["drop", h + "/my shot's.png", h + "/plain.txt"], ["until", "plain.txt"], ["key", "return"], ["until", " 70000 (.|\n)*far\\$ ?$"], ["drop", h], ["wait", 500], shotUI("far-folder")])
    XCTAssertEqual(o.compactMap { $0["opened"] as? [String] }.last, ["http://localhost:39417/a?b=1"]); XCTAssertTrue(try String(contentsOfFile: s + "/log", encoding: .utf8).contains("forward 39417:localhost:39417"))
    let l = try FileManager.default.contentsOfDirectory(atPath: s + "/.nokto/files"); XCTAssertEqual(l.count, 2); let f = try XCTUnwrap(l.first { $0.hasSuffix("-my-shot-s.png") }); XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: s + "/.nokto/files/" + f)), try Data(contentsOf: URL(fileURLWithPath: h + "/my shot's.png")))
  }
  /// An agent you start there is recognized like one on this Mac.
  func testAnAgentOnAServer() throws {
    let (_, s, go) = try world(); try "exec -a claude sleep 30\n".write(toFile: s + "/a.sh", atomically: true, encoding: .utf8); let o = try go(connect + [["type", "bash a.sh"], ["key", "return"], ["wait", 2500], ["far"], ["tabs"], ["ctrl", "c"], far, ["type", "echo x"], ["key", "return"], ["wait", 2500], ["far"]])
    let f = try first(o[1]); XCTAssertEqual(f["agent"] as? String, "Claude Code", "\(f)"); XCTAssertEqual(try first(o.last!)["agent"] as? String, "")
  }
  /// The first screen has the way in, and remembers the server.
  func testServersOnTheFirstScreen() throws {
    let (_, _, go) = try world(); _ = try go([["wait", 300], shotUI("far-home"), ["choose-menu", "Connect to a Server…"], ["wait", 200], shotUI("far-pick"), ["type", "-oProxyCommand=x"], ["key", "return"], ["wait", 200], ["type", ""]] + connect.dropFirst() + [["cmd", "H"], ["wait", 300], shotUI("far-home-2"), ["voice-home"], ["key", "escape"], far])
  }
}
