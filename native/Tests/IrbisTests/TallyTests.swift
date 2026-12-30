import XCTest
@testable import IrbisCore

/// The numbers about the questions Irbis tried: every end is counted once, and nothing but numbers is kept.
@MainActor final class TallyTests: TrailCase {
  private func made(_ l: [(Tried.How, Int)], minds: Int = 0) -> Tally { var t = Tally(); for (h, n) in l { for _ in 0..<n { t.tried.append(Tried(id: "x\(t.tried.count)", at: 0, end: 1800, how: h, minds: 0, used: 50_000)) } }; if minds > 0 { t.tried[0].minds = minds }; return t }
  func testTheNumbersSayItStraight() {
    XCTAssertEqual(Tally().verdict, "No question was tried yet."); XCTAssertEqual(made([(.irbis, 3), (.moot, 1)]).verdict, "You did not have to choose yet.", "what Irbis settled alone says nothing about you")
    XCTAssertEqual(made([(.one, 9)]).verdict, "You took one of the two 9 of 9 times. Too early to say if it is worth it."); XCTAssertTrue(made([(.one, 7), (.own, 3)]).verdict.hasPrefix("It works for you.")); XCTAssertTrue(made([(.one, 14), (.own, 3), (.left, 3), (.irbis, 9)]).verdict.hasPrefix("It works for you."))
    let bad = made([(.one, 6), (.own, 3), (.other, 1)]).verdict; XCTAssertEqual(bad, "It does not work for you. You took one of the two 6 of 10 times. Mostly you wrote your own answer. Think about turning it off."); XCTAssertEqual(made([(.one, 6), (.left, 4)]).verdict, "It does not work for you. You took one of the two 6 of 10 times. Think about turning it off.", "a toss is no choice either")
    var t = made([(.one, 7), (.own, 1), (.other, 2), (.left, 1), (.irbis, 1)], minds: 2); t.waited = 4; t.since = 1_798_632_000; XCTAssertTrue(t.numbers.hasSuffix(": 12 questions tried, 4 left for you. Your own answer once. An option that was not tried 2 times. Tossed once. Irbis went on by itself once. You changed your mind 2 times. From question to your answer: 5.0 hours all together. 600k extra tokens."), t.numbers)
    XCTAssertTrue(made([(.one, 1)]).numbers.contains("30 min all together")); t = made([(.one, 1)]); t.tried[0].end = 4; XCTAssertTrue(t.numbers.contains("less than a minute all together"), "never more than it was")
  }
  func testEveryEndIsCountedOnce() async throws {
    try open(plan: ["this answer: Red": "[write red.txt red]", "this answer: Blue": "[write blue.txt blue]", "this answer: Same": "[write s.txt s]", "this answer: Equal": "[write s.txt s]", "My answer": "[write own.txt x]"])
    let q = "[question Which color?|Red|Blue|Green]", end = { (id: String) in self.m.tally.tried.last { $0.id == id } }
    // One of the two, then the other: one question, one change of mind.
    let a = try await ask("Color it one \(q)"); var l = try await ready(a); XCTAssertNil(end(a)?.how); XCTAssertGreaterThan(end(a)?.used ?? 0, 0, "counted while it is open too"); m.pick(l[0].id); let first = try XCTUnwrap(end(a)); XCTAssertEqual(first.how, .one); XCTAssertEqual(first.minds, 0); XCTAssertGreaterThan(first.end!, first.at); m.pick(l[0].id); XCTAssertEqual(end(a), first, "the same one again is nothing new")
    m.pick(l[1].id); XCTAssertEqual(end(a)?.minds, 1); XCTAssertEqual(end(a)?.end, first.end, "the wait was over with your first answer"); _ = try await m.keep(l[1].id); try await until("the others to go") { m.card(a)?.state == .tossed }; XCTAssertEqual(end(a)?.how, .one)
    // Words of your own, and an option nobody tried.
    let b = try await ask("Color it two \(q)"); _ = try await ready(b); m.answer(b, m.card(b)!.ask!.id, ["Which color?": "Pink"]); XCTAssertEqual(end(b)?.how, .own); let c = try await ask("Color it three \(q)"); l = try await ready(c); m.answer(c, m.card(c)!.ask!.id, ["Which color?": "Green"]); XCTAssertEqual(end(c)?.how, .other); try await until("the way back") { m.agents[c]?.busy == false && m.card(c)?.state == .done }; m.pick(l[0].id); XCTAssertEqual(end(c)?.how, .one); XCTAssertEqual(end(c)?.minds, 1)
    // Irbis settled it, you tossed it, or a rule left it for you.
    let d = try await ask("Color it four [question Which one?|Same|Equal]"); try await until("Irbis to go on") { m.card(d)?.fork?.picked != nil }; XCTAssertEqual(end(d)?.how, .irbis); let e = try await ask("Color it five \(q)"); _ = try await ready(e); try await m.toss(e); XCTAssertEqual(end(e)?.how, .left)
    let f = try await ask("Clean it [question Should I delete the old files?|Yes|No]"); try await until("the rule") { m.card(f)?.ask?.alone != nil }; XCTAssertNil(end(f)); XCTAssertEqual(m.tally.waited, 1); XCTAssertEqual(m.tally.tried.count, 5); XCTAssertEqual(m.tally.yours, 4)
    // It is there after a restart, and holds no word of yours.
    let was = m.tally; m.shutdown(); let file = try XCTUnwrap(Disk.read(home + "/data/answers.json")); for w in ["color", "Pink", "Red", "Clean", (dir as NSString).lastPathComponent, "delete"] { XCTAssertFalse(file.contains(w), w) }; make(); XCTAssertEqual(m.tally, was)
  }
  func testAQuestionThatNobodyHadToAnswerCountsForNothing() async throws {
    try open(plan: ["this answer: Bars": "[write bars.txt x] [question How wide?|Thin|Wide]", "this answer: Thin": "[write thin.txt x]", "this answer: Wide": "[write wide.txt x]", "this answer: Line": "[write line.txt x]"]); let id = try await ask("Draw it [question Bars or a line?|Bars|Line]"); _ = try await ready(id); let l = m.ways(id); XCTAssertEqual(m.tally.tried.count, 2)
    m.pick(l[1].id); try await m.toss(l[1].id); XCTAssertEqual(m.tally.tried.map(\.how), [.one, .moot]); XCTAssertEqual(m.tally.yours, 1); XCTAssertTrue(m.tally.verdict.contains("1 of 1 times"))
    // Tossed before there was anything to choose.
    let e = try await ask("Draw it [question Slow or fast?|Slow|Fast] [sleep 1]"); try await until("its ways") { m.card(e)?.fork != nil }; if m.card(e)?.fork?.state == .trying { try await m.toss(e); XCTAssertEqual(m.tally.tried.last?.how, .moot) }
  }
}
