import XCTest
@testable import IrbisCore

/// Terminals that go on while Irbis is closed.
extension AppTests {
  /// A home that stays between two starts, and how to start Irbis in it.
  private func place() -> (String, (String, [[Any]]) throws -> [[String: Any]]) {
    let h = NSTemporaryDirectory() + "irbis-stay-" + UUID().uuidString; for d in ["/data", "/shop"] { try? FileManager.default.createDirectory(atPath: h + d, withIntermediateDirectories: true) }; try? "PROMPT='%% '\n".write(toFile: h + "/.zshrc", atomically: true, encoding: .utf8); addTeardownBlock { try? FileManager.default.removeItem(atPath: h) }
    return (h, { p, s in try self.run(s, env: ["HOME": h, "IRBIS_DATA": h + "/data", "IRBIS_PROJECT": p]) })
  }
  private static let count = "i=0; while [ $i -lt 400 ]; do i=$((i+1)); echo tick $i; sleep 0.1; done"
  private func last(_ o: [String: Any]) -> Int { let t = o["text"] as? String ?? ""; return t.components(separatedBy: "\n").compactMap { $0.hasPrefix("tick ") ? Int($0.dropFirst(5)) : nil }.max() ?? 0 }
  private func ticks(_ o: [String: Any]) -> [Int] { (o["text"] as? String ?? "").components(separatedBy: "\n").compactMap { $0.hasPrefix("tick ") ? Int($0.dropFirst(5)) : nil } }

  func testWhatRunsGoesOnAfterAnUpdate() throws {
    let (h, go) = place(); try Self.count.write(toFile: h + "/shop/count.sh", atomically: true, encoding: .utf8)
    let a = try go(h + "/shop", [prompt, ["type", "export KEEP=yes; echo first"], ["key", "return"], ["until", "\nfirst\n"], ["cmd", "t"], prompt, ["type", "sh count.sh"], ["key", "return"], ["until", "tick 5"], ["text"], ["ending", "update"]]); Thread.sleep(forTimeInterval: 1)
    let b = try go("", [["until", "tick 1"], ["wait", 400], ["text"], ["tabs"], ["ctrl", "c"], ["until", "% ?$"], ["cmd", "{"], ["wait", 200], ["type", "echo $KEEP again"], ["key", "return"], ["until", "yes again"], ["text"]])
    let t = ticks(b[0]); XCTAssertGreaterThan(t.last ?? 0, last(a[0]) + 8, "it went on while Irbis was closed"); XCTAssertEqual(t, Array(1...(t.last ?? 1)), "and no line is missing or there twice")
    XCTAssertEqual((b[1]["titles"] as? [String])?.count, 2); XCTAssertTrue((b[2]["text"] as! String).contains("\nfirst\n"), "the other tab is as it was"); let r = History(h + "/data/history.jsonl").read(); XCTAssertEqual(r.first { $0.command == "sh count.sh" }?.exit == nil, true)
  }
  func testWhatRunsGoesOnAfterACrash() throws {
    let (h, go) = place(); try Self.count.write(toFile: h + "/shop/count.sh", atomically: true, encoding: .utf8)
    _ = try go(h + "/shop", [prompt, ["type", "sh count.sh"], ["key", "return"], ["until", "tick 25"], ["crash"]]); let b = try go("", [["until", "tick [3-9][0-9]"], ["text"], ["ctrl", "c"], ["until", "% ?$"], ["type", "echo fine"], ["key", "return"], ["until", "\nfine\n"]]); XCTAssertGreaterThan(last(b[0]), 25)
  }
  /// After a crash a terminal at its prompt looks as before, with what you were typing, and an editor draws itself again.
  func testAPromptAndAnEditorComeBackAfterACrash() throws {
    let (h, go) = place(); try "alpha\nbeta\n".write(toFile: h + "/shop/a.txt", atomically: true, encoding: .utf8)
    _ = try go(h + "/shop", [prompt, ["type", "vim -u NONE a.txt"], ["key", "return"], ["until", "alpha\nbeta"], ["cmd", "t"], prompt, ["type", "echo earlier"], ["key", "return"], ["until", "\nearlier\n"], ["wait", 2600], ["type", "echo half"], ["wait", 200], ["crash"]])
    let b = try go("", [["until", "earlier(.|\n)*% echo half"], ["wait", 400], ["text"], ["type", "way"], ["key", "return"], ["until", "\nhalfway\n"], ["cmd", "{"], ["until", "alpha\nbeta"], ["type", "onew"], ["key", "escape"], ["type", ":wq"], ["key", "return"], ["until", "% ?$"]])
    let t = b[0]["text"] as! String; XCTAssertEqual(t.components(separatedBy: "echo half").count, 2, "the prompt is there once: \(t)"); XCTAssertEqual(try String(contentsOfFile: h + "/shop/a.txt", encoding: .utf8), "alpha\nnew\nbeta\n")
  }
  /// You quit: Irbis asks, and does what you say.
  func testQuittingAsks() throws {
    let (h, go) = place(), mark = "72.\(getpid())\(Int.random(in: 1000...9999))", alive = ["shell", "pgrep -xf 'sleep \(mark)' | wc -l"]; func n(_ o: [String: Any]) -> Int { Int((o["shell"] as! String).trimmingCharacters(in: .whitespacesAndNewlines))! }
    _ = try go(h + "/shop", [prompt, ["type", "sleep \(mark)"], ["key", "return"], ["wait", 1500], ["leave"], ["sheet", "Cancel"], ["wait", 200], ["leave"], ["sheet", "Keep Running"]])
    let b = try go("", [["wait", 500], alive, ["tabs"], ["leave"], ["sheet", "Stop It"]]); XCTAssertEqual(n(b[0]), 1); XCTAssertEqual((b[1]["titles"] as? [String]), ["sleep \(mark)"])
    let c = try go(h + "/shop", [prompt, alive]); XCTAssertEqual(n(c[0]), 0); XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: Keeper.doors(h + "/data/keep")!))?.filter { !$0.hasSuffix(".wait") }, [])
  }
  /// A program that fills the screen, the way back to the shell behind it, and the irbis command of a terminal from before.
  func testAnEditorAndTheIrbisCommandGoOn() throws {
    let (h, go) = place(); try "alpha\nbeta\n".write(toFile: h + "/shop/a.txt", atomically: true, encoding: .utf8)
    _ = try go(h + "/shop", [prompt, ["type", "echo behind; vim -u NONE a.txt"], ["key", "return"], ["until", "alpha\nbeta"], ["wait", 200], ["type", "onew line"], ["until", "new line"], ["ending", "update"]])
    let b = try go("", [["until", "alpha\nnew line\nbeta"], ["text"], ["type", " more"], ["key", "escape"], ["type", ":wq"], ["key", "return"], ["until", "behind(.|\n)*% ?$"], ["type", "irbis list"], ["key", "return"], ["until", "this terminal|This terminal|shop"], ["wait", 500], ["text"]])
    XCTAssertEqual(try String(contentsOfFile: h + "/shop/a.txt", encoding: .utf8), "alpha\nnew line more\nbeta\n"); XCTAssertFalse((b[1]["text"] as! String).contains("not answering"), b[1]["text"] as! String); XCTAssertFalse((b[1]["text"] as! String).contains("closed"), b[1]["text"] as! String)
  }
  /// More output than the helper keeps: the program is never held up.
  func testAFloodWhileIrbisIsClosed() throws {
    let (h, go) = place(); _ = try go(h + "/shop", [prompt, ["type", "sleep 2; seq -f 'row %.0f of a very long list of numbers' 1 400000; touch done.txt"], ["key", "return"], ["wait", 1300], ["ending", "update"]])
    let end = Date().addingTimeInterval(15); while !FileManager.default.fileExists(atPath: h + "/shop/done.txt"), Date() < end { usleep(50_000) }; XCTAssertTrue(FileManager.default.fileExists(atPath: h + "/shop/done.txt"), "it ended by itself while Irbis was closed")
    let b = try go("", [["until", "row 400000 of(.|\n)*% ?$"], ["text"], ["type", "echo ok"], ["key", "return"], ["until", "\nok\n"]]), t = b[0]["text"] as! String
    let n = t.components(separatedBy: "\n").compactMap { l in l.hasPrefix("row ") ? Int(l.split(separator: " ")[1]) : nil }; XCTAssertEqual(n, Array((n.first ?? 0)...400000), "what is there has no holes")
  }
}
