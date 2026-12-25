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
