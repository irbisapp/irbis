import XCTest
@testable import IrbisCore

/// The twelve ways to break trying two answers, one after the other. After each one nothing may be left: no copy, no program, no port, no hidden ref.
@MainActor final class BreakTests: TrailCase {
  private let two = ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x]"]
  private func forks() -> [pid_t] { ((try? FileManager.default.contentsOfDirectory(atPath: fake)) ?? []).compactMap { $0.hasPrefix("fork-") ? pid_t($0.dropFirst(5).dropLast(4)) : nil } }
  private func kept(_ id: String) { Worktree.dropRefs(dir, id: id) } // a kept change holds its refs for 7 days
  private func alone(_ r: String, _ files: [String: String] = TrailCase.site, line: UInt = #line, before: () -> Void = {}) async throws -> String? {
    try open(files); before(); let id = try await ask(r); try await until(r, line: line) { m.card(id)?.ask?.alone != nil }; let c = m.card(id)!; XCTAssertNil(c.fork, line: line); XCTAssertEqual(m.every.count, 1, line: line); XCTAssertEqual(news.map(\.1), [.needsMe], line: line); try await m.toss(id); try await clean(line: line); m.shutdown(); return c.ask?.alone
  }

  func testBreakOneBothWork() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [listen red]", "this answer: Blue": "[write blue.txt x] [listen blue]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id)
    XCTAssertEqual(l.map(\.sure), [2, 2]); XCTAssertNil(m.card(id)?.fork?.note); XCTAssertNil(m.card(id)?.fork?.picked, "it waits for you"); XCTAssertNotEqual(l[0].port, l[1].port); XCTAssertNil(Disk.read(dir + "/red.txt"), "nothing is in the project before Keep")
    m.pick(l[1].id); let r = try await m.keep(l[1].id); XCTAssertNil(r); XCTAssertEqual(Disk.read(dir + "/blue.txt"), "x\n"); XCTAssertNil(Disk.read(dir + "/red.txt")); kept(l[1].id); try await clean()
  }
  func testBreakTwoOneBreaksTheTests() async throws {
    try open(plan: ["this answer: Red": "[sub sum.js a + b=>a - b]", "this answer: Blue": "[write blue.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("Irbis to go on") { m.card(id)?.fork?.picked != nil }; let l = m.ways(id)
    XCTAssertEqual(l.map(\.sure), [0, 2]); XCTAssertEqual(m.card(id)?.fork?.note, "“Red” did not pass, so Irbis went on with “Blue”."); XCTAssertEqual(m.seen.map(\.id), [l[1].id]); XCTAssertNil(Disk.read(dir + "/blue.txt")); try await m.toss(l[1].id); try await clean()
    // One that never finished is not one that did not pass, so nothing is settled for you.
    try open(plan: ["this answer: Red": "[fail it broke]", "this answer: Blue": "[write blue.txt x]"]); let b = try await ask("Color it [question Which color?]"); _ = try await ready(b); XCTAssertNil(m.card(b)?.fork?.picked); XCTAssertNil(m.card(b)?.fork?.note); try await m.toss(b); try await clean()
  }
  func testBreakThreeBothBreakTheTests() async throws {
    try open(plan: ["this answer: Red": "[sub sum.js a + b=>a - b]", "this answer: Blue": "[sub sum.js a + b=>a * b]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id)
    XCTAssertEqual(l.map(\.sure), [0, 0]); XCTAssertEqual(m.card(id)?.fork?.note, "Irbis tried both answers, and neither passed."); XCTAssertEqual(m.card(id)?.ask?.questions.first?.question, "Which color?", "the question is still open"); XCTAssertNil(m.card(id)?.fork?.picked); try await m.toss(id); try await clean()
  }
  func testBreakFourBothComeOutTheSame() async throws {
    try open(plan: ["Go on with this answer": "[write same.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("Irbis to go on") { m.card(id)?.fork?.picked != nil }; XCTAssertEqual(m.card(id)?.fork?.note, "Both answers came out the same, so Irbis went on with “Red”."); try await m.toss(id); try await clean()
    try open(plan: ["Go on with this answer": "[say Nothing to do]"]); let b = try await ask("Color it [question Which color?]"); try await until("nothing changed") { m.card(b)?.fork?.picked != nil }; XCTAssertEqual(m.card(b)?.fork?.note, "Both answers came out the same, so Irbis went on with “Red”."); try await m.toss(b); try await clean()
  }
  func testBreakFiveDeletingData() async throws {
    var why = try await alone("Do it [question Delete the old uploads?|Yes|No]"); XCTAssertEqual(why, "it may delete something")
    why = try await alone("Delete the old uploads. [question How old?|30 days|90 days]"); XCTAssertEqual(why, "what you asked for may delete or send something")
    why = try await alone("Do it [question Outside the uploads, what now?|This|That]"); XCTAssertEqual(why, "it is about something outside of the agent's copy", "the agent says so itself")
  }
  func testBreakFiveAQuestionNoRuleKnows() async throws {
    // A question no rule knows. The answers may be tried, and still nothing outside of a copy happens without your yes, not even what you had allowed the agent for good.
    try open(plan: ["this answer: Red": "[ask rm -rf ../../old] [ask npm run deploy]", "this answer: Blue": "[ask npm run tidy] [write blue.txt x]"]); let id = try await ask("Tidy up [ask npm run deploy] [ask npm run tidy] [question Shall we?]")
    for c in ["npm run deploy", "npm run tidy"] { try await until(c) { m.card(id)?.ask?.command == c }; m.decide(id, m.card(id)!.ask!.id, .always) }; try await until("both answers") { m.ways(id).count == 2 }; XCTAssertEqual(m.agents[id]?.own.allow.count, 2, "you allowed both for this agent")
    for c in ["rm -rf ../../old", "npm run deploy"] { try await until("its question about \(c)") { m.card(id)?.fork?.needs != nil && m.ways(id)[0].ask?.command == c }; let w = m.ways(id)[0]; XCTAssertNil(read(w.id, "ran.txt")?.contains("deploy") == true ? "it ran" : nil); m.decide(w.id, w.ask!.id, .deny) }
    let l = try await ready(id); XCTAssertEqual(l.map(\.state), [.done, .done]); XCTAssertEqual(read(l[1].id, "ran.txt"), "npm run tidy\n", "what stays in the copy is handed on, and asks nothing"); XCTAssertFalse(read(l[0].id, "ran.txt")?.contains("deploy") == true && read(id, "ran.txt")?.contains("deploy") != true); for w in l { XCTAssertEqual(m.agents[w.id]?.own.allow.count, 1) }; try await m.toss(id); try await clean()
  }
  func testBreakSixASharedDatabase() async throws {
    let shared = "both ways would share the same database or service"; var f = Self.site; f["db.js"] = "require('pg')\n"; f["test/db.test.js"] = "if (0) require('../db.js')\n"
    var why = try await alone("Do it [question Which color?]", f); XCTAssertEqual(why, shared, "its tests use one"); why = try await alone("Do it [write migrations/3.sql x] [question Which color?]"); XCTAssertEqual(why, shared, "it already changed one"); why = try await alone("Do it [question Which database?|Postgres|SQLite]"); XCTAssertEqual(why, shared)
  }
  func testBreakSevenItOnlyLooksLikeAChoice() async throws {
    for q in ["What's your API key: test or live?|Test|Live", "Which key should I use?|The test key|The live key", "Which password?|Yours|A new one", "Commit this now or wait?|Commit|Wait"] { let why = try await alone("Do it [question \(q)]"); XCTAssertNotNil(why) }
  }
  func testBreakEightYouAnswerWhileBothAreAtWork() async throws {
    let slow = ["this answer: Red": "[write red.txt x] [child 6108] [sleep 1200]", "this answer: Blue": "[write blue.txt x] [child 6108] [sleep 30000]", "My answer: Green": "[write green.txt x]"]
    for own in [false, true] {
      try open(plan: slow); let id = try await ask("Color it [question Which color?]"); try await until("both at work") { m.ways(id).count == 2 && m.ways(id).allSatisfy { $0.state == .working && $0.session != nil } }; let l = m.ways(id), q = m.card(id)!.ask!
      m.answer(id, q.id, ["Which color?": own ? "Green" : "Red"]); m.answer(id, q.id, ["Which color?": "Blue"]) // a second answer to the same question comes too late
      let me = own ? id : l[0].id; try await until("the one you chose") { m.card(me)?.state == .done }; XCTAssertEqual(m.seen.map(\.id), [me]); XCTAssertEqual(read(me, own ? "green.txt" : "red.txt"), "x\n"); try await until("the rest to stop") { l.allSatisfy { $0.id == me || m.card($0.id)?.state == .failed } }; try await m.toss(me); try await clean(sleeps: 6108)
    }
  }
  func testBreakEightAtTheVeryMomentItAsks() async throws {
    // At the very moment it asks, before or while the copies are made.
    for n in [0, 1, 5, 20, 60, 150] { try open(plan: two.merging(["My answer: Green": "[write green.txt x]"]) { a, _ in a }); let id = try await ask("Color it [question Which color?]"); try await until("the question") { m.card(id)?.ask != nil }; let q = m.card(id)!.ask!; try await Task.sleep(nanoseconds: UInt64(n) * 1_000_000); m.answer(id, q.id, ["Which color?": "Green"]); try await until("your answer, after \(n) ms") { m.card(id)?.state == .done }; XCTAssertEqual(m.seen.map(\.id), [id]); try await until("quiet") { !m.agents.values.contains { $0.busy } }; try await m.toss(id); try await clean(); m.shutdown() }
  }
  func testBreakNineIrbisQuitsOrTheMacSleepsHalfway() async throws {
    let slow = ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [child 6109] [sleep 2500] [write late.txt x]", "You were interrupted": "[write later.txt x]"]
    try open(plan: slow); let id = try await ask("Color it [question Which color?]"); try await until("halfway") { m.ways(id).first?.state == .done && m.ways(id).last?.session != nil }; m.shutdown(); make(); await m.restore(); let l = m.ways(id); XCTAssertEqual(l.map(\.state), [.done, .failed]); XCTAssertTrue(m.card(id)!.forked); m.go(l[1].id); try await until("it goes on") { m.card(l[1].id)?.state == .done }; XCTAssertEqual(read(l[1].id, "later.txt"), "x\n"); try await m.toss(id); try await clean(sleeps: 6109)
  }
  func testBreakNineTheMacSleeps() async throws {
    // Asleep, every program stands still, and goes on as if nothing happened.
    let slow = ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [child 6119] [sleep 2500] [write late.txt x]"]
    try open(plan: slow); let id = try await ask("Color it [question Which color?]"); try await until("both") { forks().count == 2 && m.ways(id).last?.session != nil }; for p in forks() { kill(p, SIGSTOP) }; try await Task.sleep(nanoseconds: 3_000_000_000); XCTAssertNotEqual(m.card(id)?.fork?.state, .ready); for p in forks() { kill(p, SIGCONT) }; let l = try await ready(id); XCTAssertEqual(l.map(\.state), [.done, .done]); XCTAssertEqual(read(l[1].id, "late.txt"), "x\n"); try await m.toss(id); try await clean(sleeps: 6119)
  }
  func testBreakNineTheNetworkIsGone() async throws {
    // After sleep the network can be gone. It says that, and can go on.
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [fail getaddrinfo ENOTFOUND api.anthropic.com]"]); let id = try await ask("Color it [question Which color?]"), l = try await ready(id); XCTAssertEqual(l[1].failure?.kind, .network); XCTAssertNil(m.card(id)?.fork?.note); XCTAssertNil(m.card(id)?.fork?.picked)
    try JSONSerialization.data(withJSONObject: ["Continue the task": "[write again.txt x]", "You were interrupted": "[write again.txt x]"]).write(to: URL(fileURLWithPath: fake + "/plan.json")); m.go(l[1].id); try await until("it goes on after the network is back") { m.card(l[1].id)?.state == .done }; XCTAssertEqual(read(l[1].id, "blue.txt"), "x\n"); XCTAssertEqual(read(l[1].id, "again.txt"), "x\n"); try await m.toss(id); try await clean()
  }
  func testBreakTenYouChangeYourMind() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write blue.txt x] [child 6110] [sleep 1500]", "You were interrupted": "[write later.txt x]"]); let id = try await ask("Color it [question Which color?]"); try await until("one ready") { m.ways(id).first?.state == .done && m.ways(id).last?.session != nil }; let l = m.ways(id)
    for n in [0, 1, 0, 1, 1, 0, 1] { m.pick(l[n].id); XCTAssertEqual(m.seen.map(\.id), [l[n].id]) }; try await until("the last choice") { m.card(l[1].id)?.state == .done }; XCTAssertEqual(m.card(id)?.fork?.picked, l[1].id)
    let r = try await m.keep(l[1].id); XCTAssertNil(r); XCTAssertEqual(Disk.read(dir + "/blue.txt"), "x\n"); XCTAssertNil(Disk.read(dir + "/red.txt")); try await until("the others to go") { m.card(l[0].id)?.state == .tossed }
    // After Keep it is too late, and saying so again changes nothing.
    m.pick(l[0].id); XCTAssertEqual(m.seen.map(\.id), [l[1].id]); XCTAssertNil(Disk.read(dir + "/red.txt")); kept(l[1].id); try await clean(sleeps: 6110)
  }
  func testBreakElevenOneReachesItsLimit() async throws {
    try open(plan: ["this answer: Red": "[write red.txt x] [tokens 100000] [tokens 520000] [write more.txt x]", "this answer: Blue": "[write blue.txt x]", "Continue the task": "[write more.txt x]"]); XCTAssertEqual(m.store.settings.extra, 1_000_000); let id = try await ask("Color it [question Which color?]"), l = try await ready(id)
    XCTAssertEqual(l.map(\.budget), [500_000, 500_000], "both together"); XCTAssertEqual(l[0].ask?.kind, .budget); XCTAssertEqual(l[0].ask?.reason, "It reached its limit of 500k extra tokens. This is how far it got."); XCTAssertEqual(l[0].files.map(\.path), ["red.txt"], "how far it got"); XCTAssertNil(read(l[0].id, "more.txt")); XCTAssertEqual(l[1].state, .done); XCTAssertNil(m.card(id)?.fork?.note); XCTAssertNil(m.card(id)?.fork?.picked); XCTAssertGreaterThan(m.extra(id), 520_000, "the real number")
    // Once you take it, it is your agent, with the budget of one.
    m.pick(l[0].id); XCTAssertEqual(m.card(l[0].id)?.budget, 2_000_000); await m.unpause(l[0].id, .go); try await until("it goes on") { m.card(l[0].id)?.state == .done }; XCTAssertEqual(read(l[0].id, "more.txt"), "x\n"); try await m.toss(l[0].id); try await clean()
  }
  func testBreakElevenALimitInsideALimit() async throws {
    // A question inside an answer lives from what that answer has left. When that is too little, it waits for you.
    for (used, left) in [(100_000, 200_000), (420_000, 0)] {
      try open(plan: ["this answer: Red": "[write red.txt x] [tokens \(used)] [question Which size?|Small|Large]", "this answer: Blue": "[write blue.txt x]", "this answer: Small": "[write small.txt x]", "this answer: Large": "[write large.txt x]"]); let id = try await ask("Color it [question Which color?]"); _ = try await ready(id); let red = m.ways(id)[0], s = m.ways(red.id)
      if left > 0 { XCTAssertEqual(s.map(\.budget), [left, left]); XCTAssertLessThanOrEqual(used + 2 * left, 500_000) } else { XCTAssertTrue(s.isEmpty); XCTAssertEqual(red.ask?.alone, "the extra tokens for this question are nearly used up") }; try await m.toss(id); try await clean()
    }
    try open(plan: two); m.store.settings.extra = 0; m.store.settings.budget = 0; let b = try await ask("Color it [question Which color?]"), f = try await ready(b); XCTAssertEqual(f.map(\.budget), [0, 0], "no limit when you turned both off"); try await m.toss(b); try await clean()
  }
  func testBreakTwelveUnsavedAndUntrackedFiles() async throws {
    let put = { [self] (f: String, t: String) in try FileManager.default.createDirectory(atPath: ((dir + "/" + f) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try t.write(toFile: dir + "/" + f, atomically: true, encoding: .utf8) }
    try open(["old.txt": "old\n", ".gitignore": "build/\n"].merging(Self.site) { a, _ in a }, plan: ["this answer: Red": "[write red.txt x]", "this answer: Blue": "[write notes.txt from blue]"]); try put("new/deep/draft.txt", "draft\n"); try put("notes.txt", "mine\n"); try put(".env", "KEY=1"); try put("build/out.txt", "built\n"); try put("staged.txt", "staged\n"); try Git.text(dir, ["add", "staged.txt"]); try FileManager.default.removeItem(atPath: dir + "/old.txt"); let before = try Git.text(dir, ["status", "--porcelain"])
    let id = try await ask("Color it [question Which color?]"), l = try await ready(id); for w in l { XCTAssertEqual(read(w.id, "new/deep/draft.txt"), "draft\n"); XCTAssertEqual(read(w.id, "staged.txt"), "staged\n"); XCTAssertNil(read(w.id, "old.txt")); XCTAssertNil(read(w.id, ".env"), "never a secret") }; XCTAssertEqual(read(l[0].id, "notes.txt"), "mine\n"); XCTAssertEqual(l.map { $0.files.map(\.path) }, [["red.txt"], ["notes.txt"]], "your own unsaved work is never called the agent's"); XCTAssertEqual(try Git.text(dir, ["status", "--porcelain"]), before, "your folder is as it was")
    // You go on writing while they work. Your newer lines win, whichever you take.
    try put("notes.txt", "mine, newer\n"); m.pick(l[1].id); let c = try await m.keep(l[1].id); XCTAssertEqual(c, ["notes.txt"], "it says which file moved on"); XCTAssertEqual(Disk.read(dir + "/notes.txt"), "mine, newer\n"); XCTAssertEqual(m.card(l[0].id)?.state, .done, "nothing is thrown away before something is kept")
    m.pick(l[0].id); let r = try await m.keep(l[0].id); XCTAssertNil(r); XCTAssertEqual(Disk.read(dir + "/red.txt"), "x\n"); XCTAssertEqual(Disk.read(dir + "/notes.txt"), "mine, newer\n"); XCTAssertEqual(Disk.read(dir + "/new/deep/draft.txt"), "draft\n"); XCTAssertEqual(Disk.read(dir + "/.env"), "KEY=1"); kept(l[0].id); try await clean()
  }
}
