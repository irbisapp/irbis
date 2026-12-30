import XCTest
@testable import IrbisCore

/// Several windows, closing them, and what comes back after quitting, an update and a crash.
extension AppTests {
  private func wins(_ o: [String: Any]) -> [[String: Any]] { o["windows"] as! [[String: Any]] }
  private func rooms(_ o: [String: Any]) -> [[String]] { wins(o).map { $0["rooms"] as! [String] } }

  func testAClosedWindowGoesOnAndTheDockBringsItBack() throws {
    let o = try run([prompt, ["type", "sleep 1; echo still $((40+2))"], ["key", "return"], ["cmd", "n"], ["wait", 200], ["windows"], ["press", "New terminal, In your home folder"], prompt, ["windows"], ["red"], ["window", 0], ["red"], ["windows"], ["wait", 1000], ["dock-click"], ["until", "still 42"], ["windows"], ["dock-menu", "New Window"], ["windows"], ["red"], ["windows"],
      ["window", 1], ["cmd", "H"], ["wait", 100], ["press", "shop, In another window"], ["windows"], ["red"], ["dock-menu", "Reopen shop"], ["windows"]], env: ["IRBIS_PROJECT": home()])
    XCTAssertEqual(o[0]["dock"] as? [String], ["New Window"]); XCTAssertEqual(rooms(o[0]), [["shop"], []]); XCTAssertEqual(wins(o[0])[1]["home"] as? Bool, true, "a new window has the first screen"); XCTAssertEqual(rooms(o[1]), [["shop"], ["Terminal"]])
    XCTAssertEqual(o[2]["dock"] as? [String], ["New Window", "", "Reopen shop", "Reopen Terminal"]); XCTAssertEqual(wins(o[2]).map { $0["seen"] as? Bool }, [false, false]); XCTAssertEqual(wins(o[2]).map { $0["shells"] as? Int }, [1, 1], "what runs goes on")
    XCTAssertEqual(wins(o[3]).map { $0["seen"] as? Bool }, [true, true]); XCTAssertEqual(o[3]["front"] as? Int, 0); XCTAssertEqual(rooms(o[4]).count, 3); XCTAssertEqual(rooms(o[5]), [["shop"], ["Terminal"]], "an empty window goes for good")
    XCTAssertEqual(o[6]["front"] as? Int, 0, "a project is never open twice, its window comes to the front"); XCTAssertEqual(rooms(o[6]), [["shop"], ["Terminal"]]); XCTAssertEqual(o[7]["front"] as? Int, 0); XCTAssertEqual(wins(o[7])[0]["seen"] as? Bool, true)
  }
  /// A folder called shop with a name that no other test uses.
  private func home() -> String { let d = NSTemporaryDirectory() + "irbis-win-" + UUID().uuidString + "/shop"; try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); addTeardownBlock { try? FileManager.default.removeItem(atPath: (d as NSString).deletingLastPathComponent) }; return d }

  /// Stand-ins that note their conversation like the real tools, and say how they were started.
  private static let claude = #"""
    #!/bin/bash
    D="$STANDIN_DATA/claude"; mkdir -p "$D/sessions" "$D/projects/x"; id=""; [ "$1" = --resume ] && id="$2"; [ -n "$id" ] || id=$(uuidgen | tr A-Z a-z)
    printf '{"sessionId":"%s"}' "$id" > "$D/sessions/$$.json"; echo "claude started [$*]"; while read -r l; do echo "$l" >> "$D/projects/x/$id.jsonl"; echo "heard $l"; done
    """#, codex = #"""
    #!/bin/bash
    L="$STANDIN_DATA/codex.txt"; if [ "$1" = app-server ]; then while read -r l; do n=$(echo "$l" | sed -E 's/.*"id":([0-9]+).*/\1/'); case "$l" in *initialize\"*) echo "{\"id\":$n,\"result\":{}}";; *thread*list*) echo "{\"id\":$n,\"result\":{\"data\":[$(cat "$L" 2>/dev/null | paste -sd, -)]}}";; esac; done; exit; fi
    echo "codex started [$*]"; id=$(uuidgen | tr A-Z a-z); [ "$1" = resume ] && id="$2"; while read -r l; do echo "{\"id\":\"$id\",\"cwd\":\"$PWD\",\"updatedAt\":$(date +%s)}" >> "$L"; echo "heard $l"; done
    """#
  func testAgentsComeBackAfterQuittingARestartAndACrash() throws {
    // The same home folder each time, as on a real Mac.
    let shop = home(), house = (shop as NSString).deletingLastPathComponent, data = house + "/data"; for d in [data, house + "/bin"] { try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
    for (n, t) in [("bin/claude", Self.claude), ("bin/codex", Self.codex), (".zshrc", "PROMPT='%% '\npath=($HOME/bin $path); export STANDIN_DATA='\(data)'\n")] { try t.write(toFile: house + "/" + n, atomically: true, encoding: .utf8); chmod(house + "/" + n, 0o755) }
    func go(_ project: String, _ steps: [[Any]]) throws -> [[String: Any]] { try run(steps, env: ["HOME": house, "IRBIS_DATA": data, "IRBIS_PROJECT": project]) }
    let say = { (w: String, said: String, words: String) -> [[Any]] in [["type", w], ["key", "return"], ["until", "\(w) started \\[\\]"], ["type", words], ["key", "return"], ["until", said]] }
    let a = try go(shop, [prompt] + say("claude", "heard one", "one") + [["cmd", "t"], prompt] + say("codex", "heard two", "two") + [["cmd", "t"], prompt, ["type", "claude"], ["key", "return"], ["until", "claude started \\[\\]"], ["cmd", "n"], ["press", "New terminal, In your home folder"], prompt, ["window", 0], ["wait", 1200], ["windows"]]); XCTAssertEqual(rooms(a[0]), [["shop"], ["Terminal"]])
    // You quit: a fresh start, and one button.
    let b = try go("", [["wait", 300], ["windows"], ["press", "Reopen last session, shop, Terminal, and 3 agents"], ["until", "claude started \\[\\]"], ["cmd", "{"], ["until", "codex started \\[resume [0-9a-f-]{36}\\]"], ["cmd", "{"], ["until", "claude started \\[--resume [0-9a-f-]{36}\\]"], ["type", "again"], ["key", "return"], ["until", "heard again"], ["windows"], ["ending", "restart"]])
    XCTAssertEqual(rooms(b[0]), [[]]); XCTAssertEqual(wins(b[0])[0]["home"] as? Bool, true); XCTAssertEqual(Set(rooms(b[1])), [["shop"], ["Terminal"]]); XCTAssertEqual(b[1]["again"] as? String, ""); XCTAssertEqual(wins(b[1]).first { ($0["rooms"] as? [String]) == ["shop"] }?["shells"] as? Int, 3)
    // Your Mac restarts: all of it is there again without a click. After a crash the agents never stopped.
    let c = try go("", [["until", "claude started \\[--resume [0-9a-f-]{36}\\]"], ["windows"], ["crash"]]), d = try go("", [["wait", 1500], ["type", "more"], ["key", "return"], ["until", "heard more"], ["windows"], ["crash"]]); for o in [c[0], d[0]] { XCTAssertEqual(Set(rooms(o)), [["shop"], ["Terminal"]]) }
    // Twice in a row within seconds: then it waits for you.
    let e = try go("", [["wait", 300], ["windows"]]); XCTAssertEqual(rooms(e[0]), [[]]); XCTAssertEqual(e[0]["again"] as? String, "shop, Terminal, and 3 agents")
  }
  /// A tab you closed while an agent was in it goes on with the same conversation, and another agent keeps its own.
  func testAClosedTabBringsItsConversationBack() throws {
    let shop = home(), house = (shop as NSString).deletingLastPathComponent, data = house + "/data"; for d in [data, house + "/bin"] { try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
    for (n, t) in [("bin/claude", Self.claude), ("bin/codex", Self.codex), (".zshrc", "PROMPT='%% '\npath=($HOME/bin $path); export STANDIN_DATA='\(data)'\n")] { try t.write(toFile: house + "/" + n, atomically: true, encoding: .utf8); chmod(house + "/" + n, 0o755) }
    let say = { (w: String, said: String) -> [[Any]] in [["type", w], ["key", "return"], ["until", "\(w) started \\[\\]"], ["type", said], ["key", "return"], ["until", "heard \(said)"]] }
    var steps: [[Any]] = [prompt] + say("claude", "one"); steps += [["cmd", "t"], prompt]; steps += say("codex", "two"); steps += [["wait", 1200], ["cmd", "w"], ["wait", 200], ["sheet", "Close"], ["wait", 200], ["tabs"], ["cmd", "T"], ["until", "codex started \\[resume [0-9a-f-]{36}\\]"]]
    steps += [["cmd", "{"], ["wait", 100], ["cmd", "w"], ["wait", 200], ["sheet", "Close"], ["wait", 200], ["cmd", "T"], ["until", "claude started \\[--resume [0-9a-f-]{36}\\]"], ["type", "more"], ["key", "return"], ["until", "heard more"], ["tabs"]]
    let o = try run(steps, env: ["HOME": house, "IRBIS_DATA": data, "IRBIS_PROJECT": shop]); XCTAssertEqual((o[0]["titles"] as? [String])?.count, 1); XCTAssertEqual((o.last?["titles"] as? [String])?.count, 2)
  }
  /// Irbis's own agents go on where an update stopped them. After quitting they wait for you.
  func testAnAgentOfIrbissGoesOnAfterAnUpdate() throws {
    let shop = home(), house = (shop as NSString).deletingLastPathComponent, env = ["HOME": house, "IRBIS_DATA": house + "/data"]; try self.shop(house)
    for (end, state) in [("update", "done"), ("quit", "failed")] {
      let a = try run([prompt, ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [ask touch x]"], ["key", "return"], ["card", "Needs you"], ["state"], ["ending", end]], agent: true, env: env.merging(["IRBIS_PROJECT": shop]) { $1 }); XCTAssertEqual(((a[0]["cards"] as! [[String: Any]])[0]["state"] as? String), "needsMe")
      let b = try run([prompt, ["wait", 1500], ["state"]], agent: true, env: env.merging(["IRBIS_PROJECT": end == "quit" ? shop : ""]) { $1 }), l = b.last!["cards"] as! [[String: Any]]; XCTAssertTrue(l.contains { $0["state"] as? String == state }, "\(end): \(l)"); try? FileManager.default.removeItem(atPath: house + "/data")
    }
  }
  /// The very first time the request may be written before Irbis has found an agent. It starts as soon as there is one.
  func testARequestWaitsForTheFirstModels() throws {
    let gate = NSTemporaryDirectory() + "irbis-gate-" + UUID().uuidString; addTeardownBlock { try? FileManager.default.removeItem(atPath: gate) }
    let o = try run([prompt, ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Go [write a.txt a]"], ["menu"], ["key", "return"], ["wait", 300], ["state"], ["write", gate, ""], ["card", "Done, not verified"], ["state"]], agent: true, env: ["IRBIS_FAKE_GATE": gate], setup: shop)
    XCTAssertEqual(o[0]["text"] as? [String], [], "no model is known yet"); XCTAssertEqual(o[1]["point"] as? Bool, true); XCTAssertEqual((o[1]["cards"] as! [Any]).count, 0)
    let c = o[2]["cards"] as! [[String: Any]]; XCTAssertEqual(c.count, 1, "sent once"); XCTAssertEqual(o[2]["point"] as? Bool, false); XCTAssertTrue("\(c)".contains("Go [write a.txt a]"), "\(c)")
  }
  func testEveryLogoIsOneInk() throws { for look in ["Dark", "Light"] { let o = try run([prompt, ["inks"]], look: look); XCTAssertGreaterThan(o[0]["seen"] as! Int, 170); XCTAssertEqual(o[0]["bad"] as? [String], []) } }
}
