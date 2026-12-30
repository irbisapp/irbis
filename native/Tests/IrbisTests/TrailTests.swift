import XCTest
@testable import IrbisCore

/// Questions that Irbis answers in two ways at once, with the scripted agent in throwaway repos.
@MainActor class TrailCase: XCTestCase {
  var dir = "", home = "", fake = "", m: Manager!, news: [(String, Manager.Attention)] = []
  static let site = ["package.json": #"{"scripts":{"test":"node --test"}}"#, "sum.js": "module.exports = (a, b) => a + b\n", "notes.txt": "hello\n", "test/sum.test.js": "const t = require('node:test'), a = require('assert')\nt('adds', () => a.equal(require('../sum.js')(1, 2), 3))\n"]
  final func open(_ files: [String: String] = site, plan: [String: String] = [:], dirty: Bool = false) throws {
    fake = try tempFolder(["plan.json": String(decoding: try JSONSerialization.data(withJSONObject: plan), as: UTF8.self)]); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(files); news = []
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["IRBIS_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "IRBIS_FAKE_NODE": node, "IRBIS_FAKE_DIR": fake, "IRBIS_FAKE_TRAILS": "1", "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }; make()
  }
  final func make() { m = Manager(Store(home + "/data")); m.attention = { [unowned self] c, a in news.append((c.id, a)) } }
  override func tearDown() async throws { unsetenv("IRBIS_FAKE_TRAILS"); m?.shutdown(); m = nil }
  final func ask(_ r: String) async throws -> String { try await m.start(project: dir, request: r, items: [Item(kind: .path, label: "notes.txt", path: "notes.txt")], model: Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1")).id }
  @nonobjc final func until(_ what: String, _ n: Double = 25, line: UInt = #line, _ f: () -> Bool) async throws { let end = Date().addingTimeInterval(n); while Date() < end { if f() { return }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("waited for \(what): " + m.every.map { "\($0.trail?.answer ?? "root") \($0.state) \($0.ask?.alone ?? "") \($0.failure?.message ?? "")" }.joined(separator: " | "), line: line); throw Problem("late") }
  final func ready(_ id: String, line: UInt = #line) async throws -> [Card] { try await until("both ways", line: line) { m.card(id)?.fork?.state == .ready }; return m.ways(id) }
  final func read(_ id: String, _ f: String) -> String? { Disk.read((m.agents[id]?.own.worktree ?? "") + "/" + f) }
  /// No copy, port, program or ref is left behind.
  final func clean(sleeps: Int? = nil, line: UInt = #line) async throws {
    let ports = m.every.compactMap(\.port); try await until("the ports to be free", line: line) { !ports.contains { Manager.taken($0) } }
    if let sleeps { try await until("the children to stop", line: line) { let r = try? Exec.run("/usr/bin/pgrep", ["-f", "sleep \(sleeps)"], cwd: "/", env: [:]); return (r?.out ?? Data()).isEmpty } }
    try await until("the copies to go", line: line) { ((try? FileManager.default.contentsOfDirectory(atPath: home + "/data/worktrees")) ?? []).isEmpty }; try await until("the refs to go", line: line) { (try? Git.text(dir, ["for-each-ref", "refs/irbis"])) == "" }; XCTAssertEqual(try Git.text(dir, ["worktree", "list"]).split(separator: "\n").count, 1, line: line)
    let mine = home; try await until("the programs to stop", line: line) { let r = try? Exec.run("/usr/bin/pgrep", ["-f", mine], cwd: "/", env: [:]); return String(decoding: r?.out ?? Data(), as: UTF8.self).isEmpty }
  }
}
@MainActor final class TrailTests: TrailCase {
  // ---- the rules ----

  func testWhichQuestionsWaitForYou() {
    func q(_ s: String, _ o: [String] = ["Yes", "No"], _ d: [String] = []) -> [Question] { [Question(question: s, options: o.enumerated().map { .init(label: $1, description: d.indices.contains($0) ? d[$0] : nil) })] }
    for (s, w) in ["Should I delete the old uploads?": "delete", "Clear all your data first?": "delete", "Drop the users table?": "delete", "What's your API key: test or live?": "key", "Which password should the test user have?": "key", "Buy the larger plan?": "money", "Run it with sudo?": "rights", "Send the newsletter now or later?": "send", "Push to main or open a branch?": "send", "Deploy it to production?": "send", "Which database should it use?": "share", "Start it in Docker?": "share", "Run the migration now?": "share"] { XCTAssertNotNil(Crossing.why(q(s)), "\(s) (\(w))") }
    XCTAssertEqual(Crossing.why(q("How should it look?", ["Quiet", "Loud"], ["Nothing changes", "Deletes the old styles"])), "it may delete something", "the small print counts too")
    for s in ["Should the button be blue?", "How should the chart treat the spike?", "Truncate long names or wrap them?", "Remove the border or keep it?", "Drop shadow or flat?", "Which design tokens fit better?", "Compact rows or cards?", "Round to seconds or show milliseconds?"] { XCTAssertNil(Crossing.why(q(s)), s) }
    XCTAssertNotNil(Crossing.why(q("Which color?", ["Red"]))); XCTAssertNotNil(Crossing.why([])); var any = q("Which columns?"); any[0].multiple = true; XCTAssertNotNil(Crossing.why(any))
    XCTAssertEqual(Crossing.best(q("Which?", ["A", "B", "C (Recommended)"])[0].options).map(\.label), ["C (Recommended)", "A"]); XCTAssertEqual(Crossing.tidy("C (Recommended)"), "C")
    XCTAssertNotNil(Crossing.why(files: ["db/migrations/3.sql"], commands: [], risk: nil)); XCTAssertNotNil(Crossing.why(files: [], commands: ["docker compose up"], risk: nil)); XCTAssertNotNil(Crossing.why(files: [], commands: [], risk: "db.js uses pg")); XCTAssertNil(Crossing.why(files: ["src/chart.js"], commands: ["npm test"], risk: "app.test.js uses fetch"))
  }
  func testAForkGetsNothingNew() {
    let o = RunOptions(owner: "x", cwd: "/tmp", prompt: "", model: "claude-test-1", readOnly: false, resume: "abc", folders: [], env: [:]); var f = o; f.fork = true; XCTAssertFalse(Claude.arguments(o).contains("--fork-session")); XCTAssertEqual(Claude.arguments(f).filter { $0 != "--fork-session" }, Claude.arguments(o)); XCTAssertTrue(Claude.arguments(f).contains("--fork-session"))
  }

  // ---- both work ----

  func testBothAnswersAreTriedAndYouTakeOne() async throws {
    try open(plan: ["this answer: Red": "[sub sum.js a + b=>b + a] [write red.txt red] [say Made it red]", "this answer: Blue": "[write blue.txt blue]"])
    try "not saved yet\n".write(toFile: dir + "/draft.txt", atomically: true, encoding: .utf8); try "changed\n".write(toFile: dir + "/notes.txt", atomically: true, encoding: .utf8); try "KEY=1".write(toFile: dir + "/.env", atomically: true, encoding: .utf8)
    let id = try await ask("Color it [write common.txt x] [question Which color?]"), l = try await ready(id), root = try XCTUnwrap(m.card(id)); XCTAssertEqual(l.map { $0.trail?.answer }, ["Red", "Blue"]); XCTAssertEqual(l.map(\.state), [.done, .done]); XCTAssertEqual(l.map(\.checks.status), [.passed, .passed]); XCTAssertEqual(root.state, .needsMe); XCTAssertTrue(root.forked); XCTAssertNil(root.fork?.note)
    XCTAssertEqual(news.map(\.1), [.ways], "one word, and only once there is something to choose"); XCTAssertEqual(news.first?.0, id); XCTAssertEqual(m.seen.map(\.id), [id], "one agent to you"); XCTAssertEqual(m.cards(dir).map(\.id), [id])
    for w in l { XCTAssertEqual(read(w.id, "common.txt"), "x\n", "what it had done"); XCTAssertEqual(read(w.id, "draft.txt"), "not saved yet\n", "your unsaved work"); XCTAssertEqual(read(w.id, "notes.txt"), "changed\n"); XCTAssertNil(read(w.id, ".env"), "never a secret") }
    XCTAssertNil(read(l[0].id, "blue.txt")); XCTAssertNil(read(l[1].id, "red.txt")); XCTAssertNil(read(id, "red.txt")); XCTAssertEqual(Set([root.port, l[0].port, l[1].port]).count, 3); XCTAssertEqual(Set(([root] + l).map(\.face)).count, 3); XCTAssertNil(Disk.read(dir + "/red.txt"))
    let forks = try FileManager.default.contentsOfDirectory(atPath: fake).filter { $0.hasPrefix("fork-") }.compactMap { Disk.read(fake + "/" + $0) }; XCTAssertEqual(forks.count, 2); XCTAssertTrue(forks.allSatisfy { $0.hasPrefix("fork:" + root.session!) }); XCTAssertGreaterThan(m.extra(id), 0); XCTAssertNil(m.agents[id]?.run, "the one that asked rests")
    // You take one, change your mind, and keep.
    m.pick(l[0].id); XCTAssertEqual(m.seen.map(\.id), [l[0].id]); m.pick(l[1].id); XCTAssertEqual(m.seen.map(\.id), [l[1].id]); XCTAssertEqual(m.root(l[1].id)?.fork?.picked, l[1].id); let r = try await m.keep(l[1].id); XCTAssertNil(r)
    XCTAssertEqual(Disk.read(dir + "/blue.txt"), "blue\n"); XCTAssertEqual(Disk.read(dir + "/common.txt"), "x\n"); XCTAssertNil(Disk.read(dir + "/red.txt")); try await until("the others to go") { m.card(l[0].id)?.state == .tossed && m.card(id)?.state == .tossed }; XCTAssertEqual(m.seen.map(\.id), [l[1].id])
    Worktree.dropRefs(dir, id: l[1].id); try await clean() // a kept change holds its refs for 7 days
  }

  // ---- when there is nothing to choose ----

  func testOneAnswerBreaksTheTests() async throws {
    try open(plan: ["this answer: Red": "[sub sum.js a + b=>a - b]", "this answer: Blue": "[sub sum.js a + b=>b + a]"]); let id = try await ask("Color it [question Which color?]"); try await until("Irbis to go on") { m.card(id)?.fork?.picked != nil }
    let l = m.ways(id); XCTAssertEqual(m.card(id)?.fork?.picked, l[1].id); XCTAssertEqual(m.card(id)?.fork?.note, "“Red” did not pass, so Irbis went on with “Blue”."); XCTAssertEqual(m.seen.map(\.id), [l[1].id]); XCTAssertEqual(news.map(\.1), [.done]); XCTAssertEqual(news.first?.0, l[1].id)
    try await m.toss(l[1].id); try await clean(); XCTAssertEqual(m.seen.map(\.state), [.tossed], "one line for all of it")
  }
  func testBothAnswersBreakTheTests() async throws {
    try open(plan: ["this answer: Red": "[sub sum.js a + b=>a - b]", "this answer: Blue": "[sub sum.js a + b=>a * b]", "My answer: Green": "[sub sum.js a + b=>b + a] [write green.txt x]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id)
    XCTAssertEqual(l.map(\.checks.status), [.failed, .failed]); XCTAssertEqual(m.card(id)?.fork?.note, "Irbis tried both answers, and neither passed."); XCTAssertNil(m.card(id)?.fork?.picked); XCTAssertEqual(news.map(\.1), [.ways])
    // The one that asked still knows everything, and goes on with words of your own.
    let s = m.card(id)?.session, q = try XCTUnwrap(m.card(id)?.ask); m.answer(id, q.id, [q.questions[0].question: "Green"]); try await until("its own answer") { m.card(id)?.state == .done }; XCTAssertEqual(m.card(id)?.session, s); XCTAssertEqual(read(id, "green.txt"), "x\n"); XCTAssertEqual(m.card(id)?.checks.status, .passed); XCTAssertEqual(m.seen.map(\.id), [id])
    m.pick(l[0].id); XCTAssertEqual(m.seen.map(\.id), [l[0].id]); m.pick(id); XCTAssertEqual(m.seen.map(\.id), [id], "and back"); try await m.toss(id); try await clean()
  }
  func testBothAnswersComeOutTheSame() async throws {
    try open(plan: ["Go on with this answer": "[write same.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("Irbis to go on") { m.card(id)?.fork?.picked != nil }
    XCTAssertEqual(m.card(id)?.fork?.note, "Both answers came out the same, so Irbis went on with “Red”."); XCTAssertEqual(news.map(\.1), [.done])
  }

  // ---- when Irbis has to wait ----

  func testQuestionsThatAreNotTried() async throws {
    let all = ["Delete the old uploads?": "it may delete something", "What's your API key|Test|Live": "it is about a password or a key", "Any columns|Name|Size": "you can choose more than one answer"]
    for (q, why) in all { try open(); let id = try await ask("Do it [question \(q)]"); try await until(q) { m.card(id)?.ask?.alone != nil }; let c = try XCTUnwrap(m.card(id)); XCTAssertEqual(c.ask?.alone, why); XCTAssertNil(c.fork); XCTAssertEqual(m.every.count, 1); XCTAssertEqual(news.map(\.1), [.needsMe]); XCTAssertNotNil(m.agents[id]?.run, "it waits as before"); m.answer(id, c.ask!.id, [c.ask!.questions[0].question: "Yes"]); try await until("done") { m.card(id)?.state == .done }; m.shutdown() }
    var f = Self.site; f["db.js"] = "require('pg')\n"; f["test/db.test.js"] = "if (0) require('../db.js')\n"; try open(f); var id = try await ask("Do it [question Which color?]"); try await until("the shared database") { m.card(id)?.ask?.alone != nil }; XCTAssertEqual(m.card(id)?.ask?.alone, "both ways would share the same database or service"); m.shutdown()
    try open(); m.store.settings.trails = "Off"; id = try await ask("Do it [question Which color?]"); try await until("off") { news.count == 1 }; XCTAssertNil(m.card(id)?.fork); XCTAssertNil(m.card(id)?.ask?.alone); m.shutdown()
    try open(); m.store.settings.trails = "Away"; id = try await ask("Do it [question Which color?]"); try await until("here") { news.count == 1 }; XCTAssertNil(m.card(id)?.fork); m.away = { true }; id = try await ask("Do it [question Which color?]"); _ = try await ready(id); m.shutdown()
    try open(); m.store.limits = Limits(at: Date().timeIntervalSince1970, five: .init(used: 0.85, resetsAt: Date().timeIntervalSince1970 + 3600), week: nil); id = try await ask("Do it [question Which color?]"); try await until("the limit") { m.card(id)?.ask?.alone != nil }; XCTAssertEqual(m.card(id)?.ask?.alone, "less than 20% of your Claude limit is left")
  }
  func testAWayThatNeedsAYesStopsAndAsks() async throws {
    try open(plan: ["this answer: Red": "[ask npm install left-pad] [write red.txt x]", "this answer: Blue": "[write blue.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("the question of a way") { m.card(id)?.fork?.needs != nil }; let w = m.ways(id)[0]
    XCTAssertEqual(m.card(id)?.fork?.needs, w.id); XCTAssertEqual(w.ask?.command, "npm install left-pad"); XCTAssertEqual(m.card(id)?.status.word, "Needs you"); XCTAssertEqual(news.map(\.1), [.needsMe]); XCTAssertEqual(news.first?.0, id, "the agent you see says it"); m.decide(w.id, w.ask!.id, .deny); let l = try await ready(id); XCTAssertEqual(l.map(\.state), [.done, .done]); XCTAssertNil(m.card(id)?.fork?.needs)
  }

  // ---- while it runs ----

  func testYouAnswerWhileBothAreAtWork() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [sleep 1500]", "this answer: Blue": "[write blue.txt x] [child 60] [sleep 30000]"]); let id = try await ask("Color it [question Which color?]"); try await until("both at work") { m.ways(id).count == 2 && m.ways(id).allSatisfy { $0.state == .working && $0.session != nil } }
    XCTAssertTrue(m.card(id)!.trying); XCTAssertEqual(m.card(id)?.status.word, "Trying both answers"); let q = try XCTUnwrap(m.card(id)?.ask), l = m.ways(id); m.answer(id, q.id, ["Which color?": "Red"]); XCTAssertEqual(m.seen.map(\.id), [l[0].id]); try await until("the other to stop") { m.card(l[1].id)?.state == .failed }
    XCTAssertEqual(m.card(l[1].id)?.failure?.message, "Stopped, because you went another way."); try await until("the way you took") { m.card(l[0].id)?.state == .done }; XCTAssertEqual(news.map(\.1), [.done]); try await m.toss(l[0].id); try await clean()
  }
  func testAStoppedWayGoesOnWhenYouChangeYourMind() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [sleep 30000]", "You were interrupted": "[write later.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("one ready") { m.ways(id).first?.state == .done && m.ways(id).last?.session != nil }; let l = m.ways(id)
    m.pick(l[0].id); m.pick(l[1].id); try await until("the other to go on") { m.card(l[1].id)?.state == .done }; XCTAssertEqual(read(l[1].id, "blue.txt"), "x\n"); XCTAssertEqual(read(l[1].id, "later.txt"), "x\n"); XCTAssertEqual(m.seen.map(\.id), [l[1].id])
  }
  func testAWayThatFailedStartsAgainFromTheQuestion() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [fail it broke]", "this answer: Blue": "[write blue.txt x]"]); let id = try await ask("Color it [write common.txt x] [question Which color?]"), l = try await ready(id); XCTAssertEqual(l[0].state, .failed); XCTAssertNil(m.card(id)?.fork?.note, "it did not finish, which says nothing about the answer"); XCTAssertNil(m.card(id)?.fork?.picked)
    try JSONSerialization.data(withJSONObject: ["this answer: Red": "[write again.txt x]"]).write(to: URL(fileURLWithPath: fake + "/plan.json")); m.pick(l[0].id); XCTAssertEqual(m.card(l[0].id)?.state, .failed, "one that broke waits for you"); try await m.retry(l[0].id)
    try await until("the second try") { m.card(l[0].id)?.state == .done }; XCTAssertEqual(read(l[0].id, "common.txt"), "x\n"); XCTAssertEqual(read(l[0].id, "again.txt"), "x\n"); XCTAssertNil(read(l[0].id, "red.txt"))
  }
  func testAWayReachesItsLimit() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [tokens 200000] [write more.txt x]", "this answer: Blue": "[write blue.txt x]"]); m.store.settings.budget = 250_000; let id = try await ask("Color it [question Which color?]"), l = try await ready(id); XCTAssertEqual(l[0].budget, 125_000, "each may use half of what the agent had"); XCTAssertEqual(l[0].ask?.kind, .budget); XCTAssertEqual(l[1].state, .done); XCTAssertNil(m.card(id)?.fork?.note); XCTAssertEqual(news.map(\.1), [.ways])
  }
  func testAQuestionInsideAQuestion() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [question Which size?|Small|Large]", "this answer: Blue": "[write blue.txt x]", "this answer: Small": "[write small.txt x] [question Which font?|Serif|Sans]", "this answer: Large": "[write large.txt x]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id), red = l[0]
    XCTAssertEqual(m.every.count, 5); XCTAssertTrue(red.forked); let s = m.ways(red.id); XCTAssertEqual(s.map { $0.trail?.answer }, ["Small", "Large"]); XCTAssertEqual(s.map { $0.trail?.depth }, [2, 2]); XCTAssertEqual(s[0].ask?.alone, "Irbis tries two questions in a row, and this is the third"); XCTAssertEqual(read(s[1].id, "red.txt"), "x\n", "it has everything from both answers before it"); XCTAssertEqual(m.seen.map(\.id), [id]); XCTAssertEqual(news.map(\.1), [.ways], "one word for the whole tree")
    m.pick(s[1].id); XCTAssertEqual(m.seen.map(\.id), [s[1].id]); XCTAssertEqual(m.card(id)?.fork?.picked, red.id); XCTAssertEqual(m.card(red.id)?.fork?.picked, s[1].id); m.pick(l[1].id); XCTAssertEqual(m.seen.map(\.id), [l[1].id]); XCTAssertEqual(s[0].ask?.parked, true, "it rests until you come to it")
    m.pick(s[0].id); XCTAssertEqual(m.seen.map(\.status.word), ["Needs you"]); m.answer(s[0].id, s[0].ask!.id, ["Which font?": "Sans"]); try await until("the third question") { m.card(s[0].id)?.state == .done }
    m.pick(s[1].id); _ = try await m.keep(s[1].id); XCTAssertEqual(Disk.read(dir + "/large.txt"), "x\n"); XCTAssertEqual(Disk.read(dir + "/red.txt"), "x\n"); XCTAssertNil(Disk.read(dir + "/blue.txt")); try await until("the rest to go") { m.every.filter { $0.state == .tossed }.count == 4 }; Worktree.dropRefs(dir, id: s[1].id); try await clean()
  }
  func testTheShortQuestion() {
    let q = Question.short("The spike in the Response time chart is checkout and webhooks slowing down together, and the board doesn't say so. How should it tell you?"); XCTAssertEqual(q.ask, "How should it tell you?"); XCTAssertTrue(q.lead.hasSuffix("doesn't say so."))
    for whole in ["Which color?", "Red. Or blue?", "One long question without any full stop in it that goes on and on, and still is only one question?", "It is not even a question. It is only a very long statement that ends with a full stop."] { XCTAssertEqual(Question.short(whole).ask, whole); XCTAssertEqual(Question.short(whole).lead, "") }
  }
  /// The page looks different, as asked, and the tests pass. That is proven, not a doubt.
  func testANewLookWithPassingTestsCounts() {
    var c = Card(id: "a", project: "/p", kind: .fix, request: "x", items: [], model: Model(tool: "fake", id: "m", name: "m"), requested: "m", createdAt: 0); c.state = .done; c.visual = Visual(state: .changed); XCTAssertEqual(c.sure, 1); c.checks.status = .passed; XCTAssertEqual(c.standing, 1); XCTAssertEqual(c.sure, 2); c.checks.status = .failed; XCTAssertEqual(c.sure, 0); c.checks.status = .passed; c.visual = Visual(state: .broken); XCTAssertEqual(c.sure, 0)
  }
  func testAnInnerQuestionThatSettlesItselfLeavesTheOuterOneToYou() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [question Which size?|Small|Large]", "this answer: Blue": "[write blue.txt x] [sleep 1500]", "this answer: Small": "[sub sum.js a + b=>a - b]", "this answer: Large": "[write large.txt x]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id)
    XCTAssertNil(m.card(id)?.fork?.picked); XCTAssertEqual(l[0].fork?.note, "“Small” did not pass, so Irbis went on with “Large”."); XCTAssertEqual(l[1].state, .done); XCTAssertEqual(m.seen.map(\.id), [id]); XCTAssertEqual(news.map(\.1), [.ways]); m.pick(l[0].id); XCTAssertEqual(m.seen.map { $0.trail?.answer }, ["Large"], "the way you took goes on where it already is")
  }
  func testTwoQuestionsAtOnceAreTriedOneAfterTheOther() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x]"]); let id = try await ask("Color it [question Which color? && Which size?|Small|Large]"); _ = try await ready(id); let all = try FileManager.default.contentsOfDirectory(atPath: fake).compactMap { Disk.read(fake + "/" + $0) }; XCTAssertEqual(all.filter { $0.contains("You also asked: Which size?") }.count, 2)
  }
  func testNoMoreThanTwoQuestionsAtOnce() async throws {
    try open(plan: ["Go on with this answer": "[sleep 20000]"]); m.store.settings.agents = 8; var l: [String] = []; for _ in 0..<2 { l.append(try await ask("Color it [question Which color?]")) }; try await until("two") { l.allSatisfy { m.card($0)?.trying == true } }; let c = try await ask("Color it [question Which color?]"); try await until("the third") { m.card(c)?.ask?.alone != nil }; XCTAssertEqual(m.card(c)?.ask?.alone, "Irbis is trying two other questions right now")
  }

  // ---- afterwards ----

  func testIrbisQuitsHalfway() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [sleep 30000]", "You were interrupted": "[write later.txt x]", "My answer: Green": "[write green.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("halfway") { m.ways(id).first?.state == .done && m.ways(id).last?.session != nil }
    m.shutdown(); make(); await m.restore(); var c = try XCTUnwrap(m.card(id)); XCTAssertEqual(c.state, .needsMe); XCTAssertTrue(c.forked); XCTAssertEqual(c.fork?.state, .ready); XCTAssertNil(c.fork?.note); let l = m.ways(id); XCTAssertEqual(l.map(\.state), [.done, .failed]); XCTAssertEqual(l[1].failure?.kind, .interrupted); XCTAssertEqual(m.seen.map(\.id), [id]); XCTAssertEqual(news.count, 0)
    m.go(l[1].id); try await until("it goes on") { m.card(l[1].id)?.state == .done }; XCTAssertEqual(read(l[1].id, "later.txt"), "x\n"); try await until("ready again") { m.card(id)?.fork?.state == .ready }; c = m.card(id)!; XCTAssertEqual(news.map(\.1), [.ways]); m.answer(id, c.ask!.id, ["Which color?": "Green"]); try await until("your own answer") { m.card(id)?.state == .done }; XCTAssertEqual(read(id, "green.txt"), "x\n")
  }
  func testTossingAndBringingBackAWholeTree() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id); try await m.toss(id); XCTAssertEqual(m.seen.map(\.state), [.tossed]); try await clean(); try await m.bringBack(id); XCTAssertEqual(m.seen.map(\.id), [id]); XCTAssertTrue(m.card(id)!.forked); XCTAssertEqual(m.ways(id).map(\.state), [.done, .done]); m.pick(l[0].id); _ = try await m.keep(l[0].id); XCTAssertEqual(Disk.read(dir + "/red.txt"), "x\n")
  }
  func testAgentsAreToldToAsk() {
    let c = Card(id: "x", project: "/p", kind: .build, request: "Do it", items: [], model: Model(tool: "claude", id: "x", name: "X"), requested: "x", createdAt: 0); XCTAssertTrue(Prompt.build(c, check: nil, chooses: true).contains("AskUserQuestion")); XCTAssertFalse(Prompt.build(c, check: nil).contains("AskUserQuestion"))
  }
}
