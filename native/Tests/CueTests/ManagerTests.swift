import XCTest
@testable import CueCore

/// The whole life of a card, with the scripted agent in throwaway repos.
@MainActor final class ManagerTests: XCTestCase {
  static let buggy = ["app.js": "const user = undefined\n\nfunction greet() {\n  return user.name\n}\ngreet()\n", "notes.txt": "hello\n", "src/util.js": "export const x = 1\n"]
  private var dir = "", home = "", m: Manager!, fake = ""
  private func open(_ files: [String: String] = buggy) throws {
    fake = try tempFolder(); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(files)
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["CUE_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "CUE_FAKE_NODE": node, "CUE_FAKE_DIR": fake, "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }; m = Manager(Store(home + "/data"))
  }
  private func file(_ f: String) -> String? { Disk.read(dir + "/" + f) }
  private func ask(_ r: String, _ items: [Item] = [Item(kind: .path, label: "notes.txt", path: "notes.txt")]) async throws -> String { try await m.start(project: dir, request: r, items: items, model: Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1")).id }
  private func error(_ cmd: String, _ title: String, exit: Int32 = 1) -> Item { var i = Item(kind: .error, label: title, text: title); i.command = cmd; i.cwd = dir; i.exitCode = exit; i.title = title; i.path = "app.js"; i.log = "all of it\n" + title; return i }
  @discardableResult private func until(_ id: String, _ s: Card.State, line: UInt = #line) async throws -> Card { let end = Date().addingTimeInterval(25); while Date() < end { if let c = m.card(id) { if c.state == s { return c }; if c.state == .failed { break } }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("\(String(describing: m.card(id)?.state)) \(m.card(id)?.failure?.message ?? "") \(m.card(id)?.ask?.risk ?? "")", line: line); throw Problem("late") }
  private var prompts: String { ((try? FileManager.default.contentsOfDirectory(atPath: fake)) ?? []).sorted().compactMap { Disk.read(fake + "/" + $0) }.joined(separator: "\n") }
  private let boom = "TypeError: Cannot read properties of undefined (reading 'name')"

  func testFixedNeedsBeforeAndAfter() async throws {
    try open(); let id = try await ask(#"Fix it [sub app.js user.name=>"hi"]"#, [error("node app.js", boom)]), c = try await until(id, .done)
    XCTAssertEqual(c.proof?.state, .fixed); XCTAssertEqual(c.proof?.before?.exitCode, 1); XCTAssertEqual(c.proof?.after?.exitCode, 0); XCTAssertEqual(c.files.map(\.path), ["app.js"]); XCTAssertEqual(file("app.js"), Self.buggy["app.js"], "your files stay as they are until Keep")
    XCTAssertTrue(prompts.contains("saw the same error, exit code 1")); XCTAssertTrue(prompts.contains("Full output, if you need more:")); XCTAssertEqual(c.model.name, "Claude Test 1"); XCTAssertEqual(c.usage?.output, 80); m.store.flush(); XCTAssertTrue(m.store.readLog(id).contains { $0.text.contains("Cue is running again") })
    let r = try await m.keep(id); XCTAssertNil(r); XCTAssertTrue(file("app.js")!.contains("return \"hi\"")); XCTAssertEqual(try Git.text(dir, ["diff", "--cached", "--name-only"]), "", "Keep never stages"); try await m.undo(id); XCTAssertEqual(file("app.js"), Self.buggy["app.js"])
  }
  func testStillBrokenThenPartlyThenFixedByRedirect() async throws {
    try open(); let id = try await ask("Fix it [write other.txt x]", [error("node app.js", boom)]); var c = try await until(id, .done); XCTAssertEqual(c.proof?.state, .broken)
    try m.redirect(id, "Again [sub app.js user.name=>nope]"); c = try await until(id, .done); XCTAssertEqual(c.proof?.state, .partly); try m.redirect(id, "Again [sub app.js nope=>1]"); c = try await until(id, .done); XCTAssertEqual(c.proof?.state, .fixed)
  }
  func testAnErrorThatDoesNotHappenInTheCopy() async throws {
    try open(Self.buggy.merging([".gitignore": "local.flag\n", "flaky.js": "const fs = require('fs')\nif (fs.existsSync('local.flag')) throw new Error('only here')\nfs.writeFileSync('trace.log', 'x')\n"]) { $1 }); try "1".write(toFile: dir + "/local.flag", atomically: true, encoding: .utf8)
    let c = try await until(try await ask("Fix it [write a.txt x]", [error("node flaky.js", "Error: only here")]), .done); XCTAssertEqual(c.proof?.state, .notReproduced); XCTAssertEqual(c.files.map(\.path), ["a.txt"], "what the first run wrote is not the agent's work"); XCTAssertTrue(prompts.contains("could not reproduce"))
  }
  func testACommandThatMayReachAServiceWaitsForAYes() async throws {
    try open(Self.buggy.merging(["load.js": "require('fs').appendFileSync(process.env.HOME + '/ran.txt', 'x')\nif (0) fetch('https://example.com')\nthrow new Error('load broke')\n"]) { $1 }); let e = error("node load.js", "Error: load broke"), ran = { [self] in Disk.read(home + "/ran.txt")?.count ?? 0 }
    var id = try await ask("Fix it [write a.txt x]", [e]), c = try await until(id, .needsMe); XCTAssertEqual(c.ask?.kind, .rerun); XCTAssertTrue(c.ask!.risk!.contains("load.js uses fetch")); XCTAssertEqual(ran(), 0); XCTAssertEqual(prompts, "")
    m.decide(id, c.ask!.id, .deny); c = try await until(id, .done); XCTAssertEqual(c.proof?.note, "You chose not to run this command again"); XCTAssertEqual(ran(), 0); try await m.toss(id); XCTAssertNil(m.card(id))
    id = try await ask("Fix it [write a.txt x]", [e]); c = try await until(id, .needsMe); m.decide(id, c.ask!.id, .once); c = try await until(id, .done); XCTAssertEqual(c.proof?.state, .broken); XCTAssertEqual(ran(), 2, "one yes covers before and after")
  }
  func testAFalseClaimShowsAsFailed() async throws {
    try open(["package.json": #"{"scripts":{"test":"node --test"}}"#, "sum.js": "module.exports = (a, b) => a + b\n", "test/sum.test.js": "const t = require('node:test'), a = require('assert')\nt('adds', () => a.equal(require('../sum.js')(1, 2), 3))\n"])
    let id = try await ask("Break it [sub sum.js a + b=>a - b] [say All tests pass]"); var c = try await until(id, .done); XCTAssertEqual(c.checks.status, .failed); XCTAssertEqual(c.checks.command, "node --test test/sum.test.js"); XCTAssertFalse(c.checks.failedBefore); c = try await until(try await ask("Tidy [sub sum.js a + b=>b + a]"), .done); XCTAssertEqual(c.checks.status, .passed)
  }
  func testACheckThatMayReachADatabaseAsksFirst() async throws {
    try open(["package.json": #"{"scripts":{"test":"node --test"}}"#, "db.js": "// uses pg\nexports.go = 1\nif (0) require('pg')\n", "test/db.test.js": "require('../db.js')\n"]); let id = try await ask("Tidy [write a.txt x]"); var c = try await until(id, .needsMe); XCTAssertTrue(c.ask!.risk!.contains("db.js uses pg")); XCTAssertEqual(c.ask?.command, "npm test")
    m.decide(id, c.ask!.id, .deny); c = try await until(id, .done); XCTAssertEqual(c.checks.status, .none); XCTAssertEqual(c.checks.note, "You chose not to run npm test")
  }
  func testPermissionsAndQuestions() async throws {
    try open(); let id = try await ask("Build [ask git push origin main] [ask touch one] [ask touch two] [ask curl x.com] [question Which color?]"); var c = try await until(id, .needsMe); XCTAssertTrue(c.notices.contains("Blocked git push origin main")); XCTAssertEqual(c.ask?.command, "touch one"); XCTAssertTrue(c.ask!.canAlwaysAllow)
    m.decide(id, c.ask!.id, .once); let end = Date().addingTimeInterval(10); while m.card(id)?.ask?.command != "touch two", Date() < end { try await Task.sleep(nanoseconds: 10_000_000) }; m.decide(id, m.card(id)!.ask!.id, .always)
    while m.card(id)?.ask?.command != "curl x.com", Date() < end { try await Task.sleep(nanoseconds: 10_000_000) }; c = m.card(id)!; XCTAssertEqual(c.ask?.risk, "Uses the network"); XCTAssertFalse(c.ask!.canAlwaysAllow); m.decide(id, c.ask!.id, .deny)
    while m.card(id)?.ask?.kind != .question, Date() < end { try await Task.sleep(nanoseconds: 10_000_000) }; XCTAssertEqual(m.card(id)?.ask?.questions.first?.options.map(\.label), ["Red", "Blue"]); m.answer(id, m.card(id)!.ask!.id, ["Which color?": "Blue"]); c = try await until(id, .done); XCTAssertEqual(c.files.map(\.path), ["answer.txt", "ran.txt"])
  }
  func testConflictsAreNamedAndNothingChanges() async throws {
    try open(); let id = try await ask("Change [write notes.txt agent]"); try await until(id, .done); try "mine\n".write(toFile: dir + "/notes.txt", atomically: true, encoding: .utf8); let r = try await m.keep(id); XCTAssertEqual(r, ["notes.txt"]); XCTAssertEqual(file("notes.txt"), "mine\n"); XCTAssertEqual(m.card(id)?.conflicts, ["notes.txt"])
    let two = try await m.resolve(id); try await until(two.id, .done); XCTAssertTrue(prompts.contains("Its diff:")); XCTAssertTrue(prompts.contains("+agent"))
  }
  func testStopAndRetry() async throws {
    try open(); let id = try await ask("Slow [write a.txt x] [sleep 60000]"); var end = Date().addingTimeInterval(15); while m.card(id)?.files.isEmpty != false, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }; let pid = pid_t((try XCTUnwrap(m.card(id)?.session)).dropFirst(5))!; XCTAssertEqual(kill(pid, 0), 0)
    await m.stop(id); XCTAssertEqual(m.card(id)?.failure?.kind, .stopped); XCTAssertEqual(kill(pid, 0), -1); XCTAssertEqual(m.card(id)?.files.map(\.path), ["a.txt"], "what it made so far is kept on the card")
    try await m.retry(id); end = Date().addingTimeInterval(15); while m.card(id)?.session == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }; XCTAssertEqual(m.card(id)?.state, .working); await m.stop(id)
  }
  func testCardsComeBackAfterARestart() async throws {
    try open(); let a = try await ask("One [write a.txt x]"); try await until(a, .done); let b = try await ask("Two [sleep 60000]"); let end = Date().addingTimeInterval(15); while m.card(b)?.session == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
    m.shutdown(); m = Manager(Store(home + "/data")); await m.restore(); XCTAssertEqual(m.card(a)?.state, .done); XCTAssertEqual(m.card(b)?.failure?.kind, .interrupted); let r = try await m.keep(a); XCTAssertNil(r); XCTAssertEqual(file("a.txt"), "x\n"); try m.resume(b); try await until(b, .done); XCTAssertTrue(prompts.contains("You were interrupted"))
  }
  func testQuestionsChangeNothing() async throws { try open(); let c = try await until(try await ask("Explain this [write notes.txt no] [say Because it does]"), .done); XCTAssertEqual(c.answer, "Because it does"); XCTAssertEqual(c.files, []); XCTAssertEqual(file("notes.txt"), "hello\n") }
  func testFailuresSayWhy() async throws { try open(); let c = try await until(try await ask("Go [fail You have hit your usage limit]"), .failed); XCTAssertEqual(c.failure?.kind, .limit) }

  /// Everything this test looks for was started by its own agent, and carries a number no other program uses.
  private func alive(_ mark: String) throws -> Int { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "sleep \(mark)"]; p.standardOutput = o; try p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).split(separator: "\n").count }
  func testStopEndsEverythingTheAgentStarted() async throws {
    try open(); let mark = "61.\(getpid())\(Int.random(in: 1000...9999))", id = try await ask("Serve [child \(mark)] [sleep 60000]"); let end = Date().addingTimeInterval(15); while try alive(mark) < 3, Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
    XCTAssertGreaterThanOrEqual(try alive(mark), 3, "a detached shell with two sleeps"); await m.stop(id); XCTAssertEqual(m.card(id)?.failure?.kind, .stopped); XCTAssertEqual(try alive(mark), 0)
  }
  func testTossAndQuitAlsoEndThem() async throws {
    try open(); let a = "62.\(getpid())\(Int.random(in: 1000...9999))", b = "63.\(getpid())\(Int.random(in: 1000...9999))", one = try await ask("Serve [child \(a)] [sleep 60000]"); _ = try await ask("Serve [child \(b)] [sleep 60000]"); let end = Date().addingTimeInterval(15); while try alive(a) < 3 || alive(b) < 3, Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
    XCTAssertGreaterThanOrEqual(try alive(b), 3); try await m.toss(one); XCTAssertEqual(try alive(a), 0); XCTAssertGreaterThanOrEqual(try alive(b), 3, "the other agent goes on"); m.shutdown(); XCTAssertEqual(try alive(b), 0)
  }
  func testFinishingEndsWhatTheAgentLeftRunning() async throws { try open(); let a = "64.\(getpid())\(Int.random(in: 1000...9999))", id = try await ask("Serve [child \(a)] [write a.txt x]"); try await until(id, .done); XCTAssertEqual(try alive(a), 0) }
}
