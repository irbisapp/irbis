import XCTest
@testable import NoktoCore

/// Limits, budgets, going in circles and grouped news. No agent runs here.
final class GuardTests: XCTestCase {
  private let S = 1_800_000_000.0
  private func info(_ five: Any?, _ week: Double? = nil, _ extra: [String: Any] = [:]) -> [String: Any] {
    var u: [String: Any] = [:]; if let five { u["five_hour"] = ["utilization": five, "resetsAt": S + 3600, "status": "allowed"] }; if let week { u["seven_day"] = ["utilization": week, "resetsAt": S + 90_000, "status": "allowed"] }
    return ["status": "allowed", "rateLimitType": "five_hour", "unifiedWindows": u].merging(extra) { $1 }
  }
  private func at(_ five: Double, _ week: Double? = nil) -> Limits { Limits.read(info(five, week), at: S, before: nil)! }

  func testTheMeterAtEveryLevel() {
    XCTAssertEqual(at(0.13, 0.31).rows(S).map(\.used), [0.13, 0.31]); for (u, t) in [(0.74, Limits.Tone.ok), (0.75, .warn), (0.89, .warn), (0.9, .high), (0.99, .high), (1, .reached)] { XCTAssertEqual(at(u).worst(S)?.tone, t, "\(u)") }
    let r = Limits.read(info(0.4, 0.2, ["status": "rejected"]), at: S, before: nil)!.worst(S); XCTAssertEqual(r?.name, "5h"); XCTAssertEqual(r?.tone, .reached)
  }
  /// What the installed Claude Code sent on 2026-12-25, with changed numbers.
  func testARealMessage() throws {
    let m = try JSONSerialization.jsonObject(with: Data(#"{"status":"allowed","resetsAt":1800003600,"rateLimitType":"five_hour","overageStatus":"rejected","overageDisabledReason":"out_of_credits","isUsingOverage":false,"unifiedWindows":{"five_hour":{"utilization":0.87,"resetsAt":1800003600,"status":"allowed"},"seven_day":{"utilization":0.46,"resetsAt":1800090000,"status":"allowed"}},"usageScopes":{"others":{}}}"#.utf8)) as! [String: Any]
    let l = try XCTUnwrap(Limits.read(m, at: S, before: nil)); XCTAssertEqual(l.rows(S).map(\.tone), [.warn, .ok]); XCTAssertEqual(l.five?.resetsAt, S + 3600)
  }
  func testWhatTheTerminalsSay() {
    let say = { (five: Double?, week: Double?, end: Double) -> Data in var o: [String: Any] = ["spend_limit": ["used_percentage": 5]]; if let five { o["five_hour"] = ["used_percentage": five, "resets_at": end] }; if let week { o["seven_day"] = ["used_percentage": week, "resets_at": self.S + 90_000] }; return try! JSONSerialization.data(withJSONObject: o) }
    let end = S + 3600, a = Limits.terminal(say(29, 57.5, end), at: S, before: nil)!; XCTAssertEqual(a.rows(S).map { Limits.percent($0.used!) }, ["29%", "57%"])
    XCTAssertEqual(Limits.terminal(say(20, 50, end), at: S + 9, before: a), a, "an older terminal says less, later"); XCTAssertEqual(Limits.terminal(say(99, nil, S - 1), at: S + 9, before: a), a, "a period that is over"); XCTAssertEqual(Limits.terminal(say(40, nil, end), at: S + 9, before: a)?.five?.used, 0.4); XCTAssertEqual(Limits.terminal(say(40, nil, end), at: S + 9, before: a)?.week, a.week)
    let next = Limits.terminal(say(2, nil, end + 18_000), at: end + 5, before: a)!; XCTAssertEqual(next.five?.used, 0.02, "a new period starts low"); XCTAssertEqual(Limits.terminal(say(29, nil, end), at: S + 9, before: next), next); XCTAssertEqual(Limits.terminal(say(100, nil, end), at: S, before: nil)?.worst(S)?.tone, .reached)
    for d in ["", "[]", "{}", #"{"five_hour":{"used_percentage":"9","resets_at":1900000000}}"#, #"{"five_hour":{"used_percentage":9}}"#] { XCTAssertNil(Limits.terminal(Data(d.utf8), at: S, before: nil), d) }
  }
  private func run(_ cmd: String, _ input: String, _ env: [String: String] = [:]) throws -> (String, Int32) {
    let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", cmd]; p.standardInput = i; p.standardOutput = o; p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }; try p.run(); i.fileHandleForWriting.write(Data(input.utf8)); try i.fileHandleForWriting.close(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return (String(decoding: d, as: UTF8.self), p.terminationStatus)
  }
  func testTheStatusLineStaysTheSameAndGoesBack() throws {
    let mine = #"cat > "$HOME/seen"; printf 'it'\''s "mine" %s %s\n' $((1+1)) "$X"; exit 3"#, enc = String(decoding: try JSONSerialization.data(withJSONObject: mine, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self)
    let text = "{\n\t\"b\": [1, {\"statusLine\": \"}\\\"\"}],\n  \"statusLine\": {\"type\":\"command\",  \"command\": \(enc), \"padding\": 0},\n  \"a\": 1.50\n}\n", d = try tempFolder(["claude/settings.json": text]), f = d + "/claude/settings.json"; defer { try? FileManager.default.removeItem(atPath: d) }; chmod(f, 0o600)
    let l = StatusLine(claude: d + "/claude", data: d + "/it's my data"); XCTAssertFalse(l.on); try l.connect(); try l.connect(); XCTAssertTrue(l.on); let now = Disk.read(f)!, head = text.components(separatedBy: enc); XCTAssertTrue(now.hasPrefix(head[0])); XCTAssertTrue(now.hasSuffix(head[1])); XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: f))[.posixPermissions] as? Int, 0o600)
    let c = ((Disk.json(f)!["statusLine"] as! [String: Any])["command"] as! String), limits = #"{"five_hour":{"used_percentage":23.5,"resets_at":1900000000},"seven_day":{"used_percentage":41,"resets_at":1900000000}}"#
    for gap in ["", "\n  "] { try? FileManager.default.removeItem(atPath: l.limits); let input = #"{"cwd":"/x $HOME `id` \"rate_limits\":{}","rate_limits":\#(gap)\#(limits),"z":{"y":"é 100% \\n"}}"#, r = try run(c, input, ["HOME": d, "X": "ok"]); XCTAssertEqual(r.0, "it's \"mine\" 2 ok\n"); XCTAssertEqual(r.1, 3); XCTAssertEqual(Disk.read(d + "/seen"), input + "\n"); XCTAssertEqual(Disk.read(l.limits), limits) }
    _ = try run(c, #"{"cwd":"/x"}"#, ["HOME": d]); XCTAssertEqual(Disk.read(l.limits), limits, "no limits said, nothing changed"); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d + "/it's my data/status").sorted(), ["before.json", "limits.json", "status-line.sh"])
    try l.disconnect(); XCTAssertEqual(Disk.read(f), text, "every byte"); XCTAssertFalse(l.on)
  }
  func testStatusLinesThatWereMissingOddOrChangedLater() throws {
    for text in ["{}", "{\n}\n", "{\n  \"a\": 1\n}\n", "{\"a\":{\"b\":[]}}"] { let d = try tempFolder(["settings.json": text]), l = StatusLine(claude: d, data: d + "/n"), was = Disk.json(d + "/settings.json")! as NSDictionary; try l.connect(); XCTAssertTrue(l.on, text); let c = (Disk.json(d + "/settings.json")!["statusLine"] as! [String: Any])["command"] as! String; XCTAssertEqual(try run(c, #"{"rate_limits":{"five_hour":{"used_percentage":1,"resets_at":2}}}"#).0, ""); XCTAssertNotNil(Disk.read(l.limits)); try l.disconnect(); XCTAssertEqual(Disk.json(d + "/settings.json")! as NSDictionary, was, text); try? FileManager.default.removeItem(atPath: d) }
    for text in ["{ // hi\n}", "[]", #"{"statusLine":"x"}"#, #"{"statusLine":{"type":"other","command":"x"}}"#] { let d = try tempFolder(["settings.json": text]), l = StatusLine(claude: d, data: d + "/n"); XCTAssertThrowsError(try l.connect(), text); XCTAssertEqual(Disk.read(d + "/settings.json"), text); try? FileManager.default.removeItem(atPath: d) }
    let d = try tempFolder(["real/s.json": "{}"]), l = StatusLine(claude: d, data: d + "/n"); try FileManager.default.createSymbolicLink(atPath: d + "/settings.json", withDestinationPath: d + "/real/s.json"); try l.connect(); XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: d + "/settings.json")); XCTAssertTrue(Disk.read(d + "/real/s.json")!.contains("status-line.sh"))
    let own = #"{"statusLine":{"type":"command","command":"new"}}"#; try own.write(toFile: d + "/real/s.json", atomically: true, encoding: .utf8); XCTAssertFalse(l.on); try l.disconnect(); XCTAssertEqual(Disk.read(d + "/settings.json"), own); try? FileManager.default.removeItem(atPath: d)
    XCTAssertThrowsError(try StatusLine(claude: "/nowhere", data: "/nowhere").connect())
  }
  func testMissingDataIsNeverFilledIn() {
    for x in [[:], ["status": "allowed"], ["unifiedWindows": [String: Any]()], info("x"), info(true), info(-1.0), ["unifiedWindows": ["five_hour": ["resetsAt": S]]]] as [[String: Any]] { XCTAssertNil(Limits.read(x, at: S, before: nil), "\(x)") }
    let hit = Limits.read(["status": "rejected", "rateLimitType": "five_hour", "resetsAt": S + 60], at: S, before: nil)!.rows(S); XCTAssertEqual(hit.map(\.tone), [.reached]); XCTAssertNil(hit[0].used)
    let both = Limits.read(info(0.5), at: S + 1, before: at(0.4, 0.3))!; XCTAssertEqual(both.five?.used, 0.5); XCTAssertEqual(both.week?.used, 0.3)
  }
  func testOldNumbersFadeAndGoAwayAfterAReset() {
    XCTAssertFalse(at(0.5).stale(S + 1800)); XCTAssertTrue(at(0.5).stale(S + 1801)); let l = at(1, 0.2), r = l.rows(S + 3700); XCTAssertTrue(r[0].over); XCTAssertNil(r[0].used); XCTAssertEqual(l.worst(S + 3700)?.name, "Week")
  }
  func testEachLineIsAnnouncedOnce() {
    let c = { (a: Limits?, b: Limits) in Limits.crossed(a, b).map(\.at) }; XCTAssertEqual(c(at(0.7), at(0.76)), [75]); XCTAssertEqual(c(at(0.76), at(0.8)), []); XCTAssertEqual(c(at(0.8), at(0.95)), [90]); XCTAssertEqual(c(nil, at(0.95)), [90])
    var next = at(0.8); next.five!.resetsAt! += 18_000; XCTAssertEqual(c(at(0.8), next), [75], "a new period starts over")
  }
  func testNearTheLimitOneAtATimeAndNoneAtIt() {
    XCTAssertNil(at(0.89).hold(S, others: 3)); XCTAssertNil(at(0.92).hold(S, others: 0)); XCTAssertEqual(at(0.92).hold(S, others: 1)?.reached, false); XCTAssertEqual(at(1).hold(S, others: 0)?.reached, true); XCTAssertNil(at(1).hold(S + 3700, others: 0))
  }
  func testBudgetsAndSaver() {
    XCTAssertEqual([799, 800, 999, 1000].map { Budget.step($0, 1000) }, [.ok, .near, .near, .over]); XCTAssertEqual(Budget.step(.max, 0), .ok); var s = Settings(); s.budget = 1000; s.saver = true; XCTAssertEqual(Budget.size(s), 400); s.agents = 6; XCTAssertEqual(s.limit, 2); s.agents = 1; XCTAssertEqual(s.limit, 1); s.saver = false; XCTAssertEqual(Budget.size(s), 1000)
    XCTAssertEqual(Budget.sizes.map(Budget.name), ["250k", "500k", "1M", "2M", "5M", "10M", "No limit"])
    let m = { (n: String, k: Maker) in Model(tool: "claude", id: n, name: n, maker: k) }, all = [m("Claude Opus 5.6", .claude), m("GPT mini", .openai), m("Claude Haiku 5.5", .claude)]; XCTAssertEqual(Saver.lighter(all, than: all[0])?.name, "Claude Haiku 5.5"); XCTAssertNil(Saver.lighter([all[0]], than: all[0]))
    XCTAssertTrue(Saver.simple("Explain this", .explain)); XCTAssertTrue(Saver.simple("Fix a typo", .fix)); XCTAssertFalse(Saver.simple("Fix the login race", .fix))
  }
  func testGoingInCirclesIsNoticedAndNormalRetriesAreNot() {
    var l = Loop(); let run = { (k: String, f: Bool) in Step(kind: .command, key: k, label: k, failed: f) }, edit = { (k: String, f: Bool) in Step(kind: .edit, key: k, label: "x.js", failed: f) }
    for s in [run("a", true), run("a", true), run("b", true), run("a", false), run("a", true), run("a", true)] { XCTAssertNil(l.see(s)) }; XCTAssertEqual(l.see(run("a", true))?.contains("3 times"), true)
    var e = Loop(); for s in [edit("1", false), edit("2", false), edit("1", true), edit("1", false)] { XCTAssertNil(e.see(s)) }; XCTAssertEqual(e.see(edit("1", false))?.contains("same edit"), true)
  }
  @MainActor func testNewsIsGroupedAndOnlyInTheBackground() async throws {
    var shown: [Note] = [], away = true, s = Settings(); s.muted = ["failed"]; let n = Notifier(delay: 0.05, settings: { s }, away: { away }, show: { shown.append($0) }), note = { (k: Note.Kind) in Note(k, k.rawValue, "b", card: k.rawValue) }
    func settle() async throws { try await Task.sleep(nanoseconds: 250_000_000) }
    n.add(note(.done)); n.add(note(.failed)); n.add(note(.stuck)); try await settle(); XCTAssertEqual(shown.map(\.title), ["2 updates from Nokto"]); XCTAssertEqual(shown.first?.card, "stuck", "it opens the one that waits for you")
    n.add(note(.done)); try await settle(); XCTAssertEqual(shown.last?.title, "done"); n.add(note(.done)); away = false; try await settle(); XCTAssertEqual(shown.count, 2, "you came back first"); n.add(note(.done)); away = true; s.notify = false; n.add(note(.done)); try await settle(); XCTAssertEqual(shown.count, 2)
  }
  /// Files written before step 6 have none of the new fields.
  func testOlderCardsAndSettingsStillOpen() throws {
    let h = NSTemporaryDirectory() + "nokto-t-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: h) }; try FileManager.default.createDirectory(atPath: h + "/cards/a", withIntermediateDirectories: true)
    var c = Card(id: "a", project: "/p", kind: .fix, request: "Fix", items: [], model: Model(tool: "claude", id: "m", name: "M"), requested: "m", createdAt: 1); c.usage = Usage(input: 5, output: 1); try JSONEncoder().encode(Store.Saved(card: c, more: Private(root: "/p", project: "/p", worktree: "/w"))).write(to: URL(fileURLWithPath: h + "/cards/a/card.json"))
    let text = try String(contentsOfFile: h + "/cards/a/card.json", encoding: .utf8); for k in ["budget", "near", "hold"] { XCTAssertFalse(text.contains("\"\(k)\"")) }; try #"{"see":40,"agents":3}"#.write(toFile: h + "/settings.json", atomically: true, encoding: .utf8)
    let s = Store(h); XCTAssertEqual(s.cards().count, 1); XCTAssertNil(s.limits); XCTAssertEqual(s.settings.see, 40); XCTAssertEqual(s.settings.budget, 2_000_000); XCTAssertFalse(s.settings.saver)
  }
}
