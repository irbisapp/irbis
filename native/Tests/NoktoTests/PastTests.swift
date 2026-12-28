import XCTest
@testable import NoktoCore

final class PastTests: XCTestCase {
  private let a = "904bf072-3759-406d-98a0-fd1248c12c25", b = "ses_d426e36f4ffeYufhWk1H7DOiPJ"
  private func past(_ l: [(id: String, folder: String, talk: Past.Talk)], end: Past.End = .quit) -> Past {
    let tabs = l.map { Tab(title: "t", root: .term(id: $0.id, folder: $0.folder)) }, w = Past.Window(frame: [0, 0, 900, 600], rooms: ["/shop"], front: "/shop", home: false, tabs: ["/shop": Tabs(list: tabs, active: tabs[0].id, pane: l[0].id)], talks: Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0.talk) })); return Past(at: 1, end: end, windows: [w], cards: [])
  }

  func testEachAgentIsAskedInItsOwnWords() {
    func said(_ l: String, _ id: String?, alone: Bool = true) -> String? { Past.Talk(logo: l, id: id).command(alone: alone) }
    XCTAssertEqual(said("claude-acp", a), "claude --resume \(a)"); XCTAssertEqual(said("claude-acp", nil), "claude --continue"); XCTAssertEqual(said("claude-acp", nil, alone: false), "claude --resume"); XCTAssertEqual(said("claude-acp", ""), "claude")
    XCTAssertEqual(said("codex-acp", a), "codex resume \(a)"); XCTAssertEqual(said("codex-acp", nil), "codex resume"); XCTAssertEqual(said("opencode", b), "opencode --session \(b)"); XCTAssertEqual(said("opencode", nil), "opencode", "its newest one may be another agent's")
    XCTAssertEqual(said("github-copilot-cli", a), "copilot --resume=\(a)"); XCTAssertEqual(said("github-copilot-cli", nil), "copilot --resume"); XCTAssertEqual(said("cursor", nil), "cursor-agent --continue"); XCTAssertEqual(said("cursor", nil, alone: false), "cursor-agent ls"); XCTAssertNil(said("goose", nil))
    for l in ["claude-acp", "codex-acp", "opencode", "github-copilot-cli"] { for bad in ["x; rm -rf ~", "$(touch x)", "--dangerously-skip-permissions", "a b c d e f g h", "`id`aaaaaaaa", "1234567", String(repeating: "a", count: 81), "aaaaaaaa\nrm"] { XCTAssertEqual(said(l, bad), said(l, nil), "only a plain number goes into a shell") } }
    for l in ["claude-acp", "codex-acp", "opencode", "github-copilot-cli", "cursor", "antigravity-acp"] { for i in [a, nil, ""] { for o in [true, false] { XCTAssertNil(said(l, i, alone: o)?.range(of: "skip|yolo|bypass|allow-all|--force|full-auto", options: .regularExpression)) } } }
  }
  func testOnlyWhatYouQuitStaysClosed() {
    var p = past([("one", "/shop", .init(logo: "codex-acp", id: nil))]); XCTAssertFalse(p.returns(false)); XCTAssertTrue(p.returns(true)); for e in [Past.End.open, .update, .restart] { p.end = e; XCTAssertTrue(p.returns(false)) }; p.tries = 2; XCTAssertFalse(p.returns(false)); XCTAssertFalse(p.returns(true), "it never comes back by itself for ever")
  }
  /// Two Codex in one folder each get their own conversation, one that was never used starts anew, and other folders are none of its business.
  func testMissingNumbersComeFromTheToolsOwnList() {
    let c = { (since: Double) in Past.Talk(logo: "codex-acp", id: nil, since: since) }, p = past([("one", "/shop", c(100)), ("two", "/shop", c(300)), ("three", "/shop", c(900)), ("four", "/site", c(100)), ("five", "/shop", .init(logo: "claude-acp", id: a))]); var asked: [String] = []
    let q = p.resolved { l, f in asked.append(l + f); return f == "/shop" ? [("old00000", 50), ("first000", 200), ("second00", 400)] : nil }, t = q.windows[0].talks
    XCTAssertEqual(asked.sorted(), ["codex-acp/shop", "codex-acp/site"]); XCTAssertEqual(t["one"]?.id, "first000"); XCTAssertEqual(t["two"]?.id, "second00"); XCTAssertEqual(t["three"]?.id, "", "nothing was said to it"); XCTAssertNil(t["four"]?.id, "the tool did not answer"); XCTAssertEqual(t["five"]?.id, a)
    XCTAssertFalse(p.alone("one")); XCTAssertTrue(p.alone("four")); XCTAssertTrue(p.alone("five"))
  }
  /// /tmp is a link to /private/tmp. Tools note the real folder, a terminal may know it by the other name.
  func testAFolderWrittenInTwoWaysIsOneFolder() {
    let c = { (since: Double) in Past.Talk(logo: "opencode", id: nil, since: since) }; var asked: [String] = []; let q = past([("one", "/tmp", c(100)), ("two", "/private/tmp", c(300))]).resolved { _, f in asked.append(f); return [("first000", 200), ("second00", 400)] }
    XCTAssertEqual(asked, ["/private/tmp"]); XCTAssertEqual(q.windows[0].talks["one"]?.id, "first000"); XCTAssertEqual(q.windows[0].talks["two"]?.id, "second00"); XCTAssertFalse(q.alone("one"))
  }
  func testItIsKeptUntilSomethingNewerTakesItsPlace() throws {
    let d = NSTemporaryDirectory() + "nokto-past-" + UUID().uuidString; defer { try? FileManager.default.removeItem(atPath: d) }; let p = past([("one", "/shop", .init(logo: "claude-acp", id: a))])
    let s = Store(d); s.note(p); s.flush(); XCTAssertEqual(Store(d).past(), p); XCTAssertEqual(Store(d).past(), p, "still on offer when you did not want it"); s.note(Past(at: 2, end: .quit, windows: [], cards: [])); s.flush(); XCTAssertEqual(Store(d).past(), p, "a start without anything open does not replace it")
    s.trying(p); s.flush(); XCTAssertEqual(Store(d).past()?.tries, 1); s.forget(); s.flush(); XCTAssertNil(Store(d).past()); try "{oops".write(toFile: d + "/session.json", atomically: true, encoding: .utf8); XCTAssertNil(Store(d).past())
    s.save(p.windows[0].tabs["/shop"]!, "/shop"); s.flush(); XCTAssertNotNil(s.tabs("/shop")); s.fresh(); XCTAssertNil(s.tabs("/shop"))
  }

  // ---- what the tools say about your plan ----

  func testCodexSaysItsLimits() throws {
    let now = 1_800_000_000.0, l = #"{"rateLimits":{"primary":{"usedPercent":16,"windowDurationMins":300,"resetsAt":1800003600},"secondary":{"usedPercent":93,"windowDurationMins":10080,"resetsAt":1800400000},"planType":"plus","rateLimitReachedType":null}}"#, u = #"{"summary":{"lifetimeTokens":243749717,"currentStreakDays":22},"dailyUsageBuckets":[{"startDate":"2020-01-01","tokens":9000000},{"startDate":"2027-01-14","tokens":1200000},{"startDate":"2027-01-15","tokens":300000}]}"#
    func o(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }; let r = Report.codex(o(l), o(u), at: now), rows = r.rows(now)
    XCTAssertEqual(r.plan, "ChatGPT Plus"); XCTAssertEqual(rows.map(\.long), ["5 hour limit", "Weekly limit"]); XCTAssertEqual(rows.map(\.tone), [.ok, .high]); XCTAssertEqual(rows[0].used, 0.16); XCTAssertTrue(r.rows(now + 4000)[0].over, "a number from before the reset no longer holds"); XCTAssertEqual(r.facts.map(\.value), ["1.5M tokens", "243.7M tokens", "22"])
    XCTAssertEqual(Report.codex(o(l.replacingOccurrences(of: #""rateLimitReachedType":null"#, with: #""rateLimitReachedType":"rate_limit_reached""#)), [:], at: now).rows(now).map(\.tone), [.ok, .reached])
    let odd = Report.codex(o(#"{"rateLimits":{"primary":{"usedPercent":"many","windowDurationMins":300},"secondary":{"usedPercent":-4,"windowDurationMins":0},"planType":"hc_x"}}"#), o(#"{"summary":7,"dailyUsageBuckets":"none"}"#), at: now); XCTAssertEqual(odd.windows, []); XCTAssertNil(odd.plan, "nothing is made up"); XCTAssertEqual(odd.facts, [])
  }
  func testOpenCodeAndNames() {
    let r = Report.opencode(["sessions": 14, "tokens": ["input": 157_979, "output": 48_008, "reasoning": 794, "cache": ["read": 4_618_665, "write": 250_970]], "cost": 0], at: 5); XCTAssertEqual(r.facts.map(\.value), ["5.1M tokens", "14"]); XCTAssertEqual(r.rows(5), [])
    XCTAssertEqual([300, 10_080, 43_200, 1440, 45].map { Report.called($0).1 }, ["5 hour limit", "Weekly limit", "Monthly limit", "1 day limit", "45 minute limit"]); XCTAssertEqual([80, 3400, 1_250_000, 2_100_000_000].map(tokens), ["80", "3k", "1.2M", "2.1B"]); XCTAssertEqual([0, 0.004, 1.5].map(money), ["$0.00", "<$0.01", "$1.50"])
    for t in ["claude", "codex", "acp:cursor"] { XCTAssertEqual(Guest.tool(Guest.logo(t)), t) }
  }
}
