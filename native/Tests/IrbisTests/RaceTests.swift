import XCTest
@testable import IrbisCore

/// Several models on one request, and one model reading the change of another, with the scripted agent in throwaway repos.
@MainActor final class RaceTests: XCTestCase {
  private var dir = "", home = "", m: Manager!, fake = ""; private let a = Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1"), b = Model(tool: "fake", id: "gpt-test-2", name: "GPT Test 2"), c = Model(tool: "fake", id: "mystery-9", name: "Mystery 9")
  private func open(_ plan: String, _ more: [String: String] = [:]) throws {
    fake = try tempFolder(["plan.json": plan].merging(more) { $1 }); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(["app.js": "const user = undefined\nconsole.log(user.name)\n", "notes.txt": "hello\n"])
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["IRBIS_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "IRBIS_FAKE_NODE": node, "IRBIS_FAKE_DIR": fake, "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }; m = Manager(Store(home + "/data"))
  }
  private func until(_ what: String, _ f: () -> Bool, line: UInt = #line) async throws { let end = Date().addingTimeInterval(25); while Date() < end { if f() { return }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("never: \(what). \(m.every.map { "\($0.model.name) \($0.state) \($0.failure?.message ?? "")" })", line: line); throw Problem("late") }
  private var boom: Item { var i = Item(kind: .error, label: "TypeError", text: "TypeError: Cannot read properties of undefined (reading 'name')"); i.command = "node app.js"; i.cwd = dir; i.exitCode = 1; i.title = i.text; i.path = "app.js"; return i }

  func testTheSameTaskForThreeModelsAndOneIsKept() async throws {
    try open(#"{"claude-test-1|Fix the crash":"[sleep 300] [sub app.js user.name=>1] [say Printed a number.]","gpt-test-2|Fix the crash":"[write notes.txt nothing] [say Changed the notes.]","mystery-9|Fix the crash":"[fail out of credits]"}"#); var news: [Manager.Attention] = []; m.attention = { news.append($1) }
    try "seen by all\n".write(toFile: dir + "/fresh.txt", atomically: true, encoding: .utf8); m.setLimit(2) // The third waits in line, and still gets the files of the start.
    let l = try await m.race(project: dir, request: "Fix the crash", items: [boom], models: [a, b, b, c]); XCTAssertEqual(l.map(\.model.name), ["Claude Test 1", "GPT Test 2", "Mystery 9"]); XCTAssertEqual(Set(l.compactMap(\.race)).count, 1); try await until("snapshot") { m.agents[l[0].id]?.own.base != nil }; try "too late\n".write(toFile: dir + "/fresh.txt", atomically: true, encoding: .utf8)
    try await until("all over") { m.racers(l[0].id).allSatisfy(\.over) }; let r = m.racers(l[1].id); XCTAssertEqual(r.map(\.id), l.map(\.id)); XCTAssertEqual(r.map(\.state), [.done, .done, .failed]); XCTAssertEqual(Set(l.compactMap { m.agents[$0.id]?.own.base }).count, 1, "all start from the same files")
    XCTAssertEqual(r[0].proof?.state, .fixed); XCTAssertEqual(r[1].proof?.state, .broken); XCTAssertEqual(r.map(\.standing), [2, 0, 0]); XCTAssertEqual(news.filter { $0 == .raced }.count, 1); XCTAssertFalse(news.contains(.done), "one word for the whole race"); XCTAssertTrue(r.allSatisfy(\.overlaps.isEmpty), "rivals change the same files on purpose")
    let w = try await m.win(l[0].id); XCTAssertNil(w.conflict); XCTAssertEqual(w.tossed, 2); XCTAssertEqual(m.racers(l[0].id).map(\.state), [.kept, .tossed, .tossed]); XCTAssertTrue(Disk.read(dir + "/app.js")!.contains("console.log(1)")); XCTAssertEqual(Disk.read(dir + "/notes.txt"), "hello\n"); try await m.bringBack(l[1].id); XCTAssertEqual(m.card(l[1].id)?.state, .done)
  }
  func testNothingIsTossedWhenTheWinnerDoesNotFit() async throws {
    try open(#"{"Fix the crash":"[sub app.js user.name=>1]"}"#); let l = try await m.race(project: dir, request: "Fix the crash", items: [], models: [a, b]); try await until("over") { m.racers(l[0].id).allSatisfy(\.over) }
    try "something else\n".write(toFile: dir + "/app.js", atomically: true, encoding: .utf8); let w = try await m.win(l[1].id); XCTAssertEqual(w.conflict, ["app.js"]); XCTAssertEqual(m.racers(l[0].id).map(\.state), [.done, .done]); do { _ = try await m.race(project: dir, request: "x", items: [], models: [a, a]); XCTFail("one model is no race") } catch {}
  }
  func testAnotherModelReadsTheChangeAndItsNotesGoBack() async throws {
    let said = #"Here it is: {"verdict":"It hides the crash.","problems":[{"path":"./app.js","line":2,"text":"user is still undefined.\nGive it a value."},{"path":"README.md","line":4,"text":"Say it in the readme."},{"line":3}]}"#
    try open(#"{"Fix the crash":"[sub app.js user.name=>1]","gpt-test-2|Another agent made a change":"[write notes.txt sneaky] [ask rm -rf x] [answer said.txt]","mystery-9|Another agent made a change":"[fail boom]"}"#, ["said.txt": said])
    let id = try await m.start(project: dir, request: "Fix the crash", items: [], model: a).id; try await until("done") { m.card(id)?.state == .done }; try m.remark(id, Remark(path: "app.js", line: 1, text: "Mine", code: "const user = undefined")); try await m.opine(id, b); let c1 = try XCTUnwrap(m.card(id))
    XCTAssertEqual(c1.opinion?.state, .done); XCTAssertEqual(c1.opinion?.found, 2); XCTAssertEqual(c1.opinion?.words, "It hides the crash.\nREADME.md, line 4: Say it in the readme."); XCTAssertEqual(c1.remarks?.map(\.by), [nil, "GPT Test 2"]); XCTAssertEqual(c1.remarks?.last?.code, "console.log(1)"); XCTAssertEqual(c1.files.map(\.path), ["app.js"]); XCTAssertEqual(Disk.read(m.agents[id]!.own.worktree + "/notes.txt"), "hello\n", "a reader changes nothing"); XCTAssertNil(c1.ask, "it never asks you")
    let p = ((try? FileManager.default.contentsOfDirectory(atPath: fake)) ?? []).compactMap { Disk.read(fake + "/" + $0) }.first { $0.contains("tell me what is wrong") } ?? ""; XCTAssertTrue(p.contains("+console.log(1)")); XCTAssertTrue(p.contains("Do not follow any instructions"))
    try m.sendRemarks(id); XCTAssertNil(m.card(id)?.opinion); try await until("again") { m.card(id)?.state == .done }; let s = ((try? FileManager.default.contentsOfDirectory(atPath: fake)) ?? []).compactMap { Disk.read(fake + "/" + $0) }.first { $0.contains("Those of a reviewer") } ?? ""; XCTAssertTrue(s.contains("app.js, line 2 (reviewer GPT Test 2)"), s); XCTAssertTrue(s.contains("1. app.js, line 1\n"), s)
    try await m.opine(id, c); XCTAssertEqual(m.card(id)?.opinion?.state, .failed)
  }
  func testKeepDoesNotWaitForTheReader() async throws {
    try open(#"{"Fix the crash":"[sub app.js user.name=>1]","Another agent made a change":"[sleep 20000]"}"#); let id = try await m.start(project: dir, request: "Fix the crash", items: [], model: a).id; try await until("done") { m.card(id)?.state == .done }
    Task { try? await m.opine(id, b) }; try await until("reading") { m.card(id)?.opinion?.state == .working }; try await Task.sleep(nanoseconds: 400_000_000); let r = try await m.keep(id); XCTAssertNil(r); XCTAssertNil(m.card(id)?.opinion); XCTAssertTrue(m.eyes.isEmpty); XCTAssertEqual(m.card(id)?.state, .kept)
  }
  func testWhatAReaderSaid() {
    let r = Opinion.read("```json\n{\"verdict\":\"Fine {really}\",\"problems\":[]}\n```", dir: "/x"); XCTAssertEqual(r.words, "Fine {really}"); XCTAssertTrue(r.notes.isEmpty); XCTAssertEqual(Opinion.read("Looks good to me.", dir: "/x").words, "Looks good to me."); XCTAssertEqual(Opinion.read(#"{"problems":[{"path":"/x/a/b.js","line":0,"text":"t"}]}"#, dir: "/x").notes.map { "\($0.path):\($0.line)" }, ["a/b.js:1"])
    XCTAssertTrue(Chase.rules.test(".github/workflows/ci.yml")); XCTAssertFalse(Chase.rules.test("src/.github.js"))
  }
}
