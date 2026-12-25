import XCTest
@testable import NoktoCore

/// The whole life of a card, with the scripted agent in throwaway repos.
@MainActor final class ManagerTests: XCTestCase {
  static let buggy = ["app.js": "const user = undefined\n\nfunction greet() {\n  return user.name\n}\ngreet()\n", "notes.txt": "hello\n", "src/util.js": "export const x = 1\n"]
  private var dir = "", home = "", m: Manager!, fake = ""
  private func open(_ files: [String: String] = buggy) throws {
    fake = try tempFolder(); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(files)
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["NOKTO_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "NOKTO_FAKE_NODE": node, "NOKTO_FAKE_DIR": fake, "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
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
    XCTAssertTrue(prompts.contains("saw the same error, exit code 1")); XCTAssertTrue(prompts.contains("Full output, if you need more:")); XCTAssertEqual(c.model.name, "Claude Test 1"); XCTAssertEqual(c.usage?.output, 80); m.store.flush(); XCTAssertTrue(m.store.readLog(id).contains { $0.text.contains("Nokto is running again") })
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
    m.decide(id, c.ask!.id, .deny); c = try await until(id, .done); XCTAssertEqual(c.proof?.note, "You chose not to run this command again"); XCTAssertEqual(ran(), 0); try await m.toss(id); XCTAssertEqual(m.card(id)?.state, .tossed)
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
    try await m.retry(id); end = Date().addingTimeInterval(15); while m.card(id)?.session == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }; XCTAssertEqual(m.card(id)?.state, .working); await m.stop(id); XCTAssertEqual(m.card(id)?.failure?.kind, .stopped, "a retried agent can be stopped too")
  }
  func testCardsComeBackAfterARestart() async throws {
    try open(); let a = try await ask("One [write a.txt x]"); try await until(a, .done); let b = try await ask("Two [sleep 60000]"); let end = Date().addingTimeInterval(15); while m.card(b)?.session == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
    m.shutdown(); m = Manager(Store(home + "/data")); await m.restore(); XCTAssertEqual(m.card(a)?.state, .done); XCTAssertEqual(m.card(b)?.failure?.kind, .interrupted); let r = try await m.keep(a); XCTAssertNil(r); XCTAssertEqual(file("a.txt"), "x\n"); try m.resume(b); try await until(b, .done); XCTAssertTrue(prompts.contains("You were interrupted"))
  }
  func testQuestionsChangeNothing() async throws { try open(); let c = try await until(try await ask("Explain this [write notes.txt no] [say Because it does]"), .done); XCTAssertEqual(c.answer, "Because it does"); XCTAssertEqual(c.files, []); XCTAssertEqual(file("notes.txt"), "hello\n") }
  private func wait(_ why: String, line: UInt = #line, _ f: () throws -> Bool) async throws { let end = Date().addingTimeInterval(20); while Date() < end { if try f() { return }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("waited too long: \(why)", line: line); throw Problem(why) }
  private func states(_ ids: [String]) -> [Card.State?] { ids.map { m.card($0)?.state } }

  func testFourRunAFifthWaitsAndPortsDiffer() async throws {
    try open(); var ids: [String] = []; for i in 0..<6 { ids.append(try await ask("Job \(i) [sleep 60000]")) }
    try await wait("four running") { ids.prefix(4).allSatisfy { m.card($0)?.session != nil } }; XCTAssertEqual(states(ids), [.working, .working, .working, .working, .queued, .queued]); XCTAssertEqual(m.card(ids[4])?.position, 1); XCTAssertEqual(m.card(ids[5])?.position, 2)
    let ports = ids.prefix(4).compactMap { m.card($0)?.port }; XCTAssertEqual(Set(ports).count, 4, "started in the same moment, still a port each: \(ports)")
    await m.stop(ids[1]); XCTAssertEqual(states(ids)[4], .working, "the first in line takes the free place"); XCTAssertEqual(m.card(ids[5])?.position, 1)
    m.setLimit(2); XCTAssertEqual(states(ids).filter { $0 == .working }.count, 4, "a lower limit stops nobody"); await m.stop(ids[0]); await m.stop(ids[2]); XCTAssertEqual(states(ids)[5], .queued); m.setLimit(3); XCTAssertEqual(states(ids)[5], .working); m.shutdown()
  }
  func testTheLimitStaysBetweenOneAndEight() throws { try open(); m.setLimit(99); XCTAssertEqual(m.store.settings.limit, 8); m.setLimit(0); XCTAssertEqual(m.store.settings.limit, 1) }
  func testAWaitingAgentKeepsItsPlaceAndARedirectGoesToTheEnd() async throws {
    try open(); m.setLimit(1); let a = try await ask("One [write a.txt x]"); try await until(a, .done); let b = try await ask("Two [ask touch x]"), c = try await ask("Three [write c.txt x]"); try await until(b, .needsMe); XCTAssertEqual(states([c]), [.queued], "waiting for you still takes a place")
    try m.redirect(a, "More [write d.txt x]"); XCTAssertEqual(m.card(a)?.position, 2, "older card, later in line"); m.decide(b, m.card(b)!.ask!.id, .deny); try await until(c, .done); try await until(a, .done)
  }
  func testLowMemoryQueuesInsteadOfStarting() async throws {
    try open(); var low = true; m.short = { low }; Manager.again = 0.2; defer { Manager.again = 5 }; let a = try await ask("One [sleep 60000]"), b = try await ask("Two [sleep 60000]"), c = try await ask("Three [sleep 60000]"); XCTAssertEqual(states([a, b, c]), [.working, .queued, .queued], "one may always run"); XCTAssertEqual(m.card(b)?.waitsForMemory, true)
    m.startNow(c); XCTAssertEqual(states([b, c]), [.queued, .working], "Start now is your choice"); XCTAssertNil(m.card(c)?.waitsForMemory); low = false; try await wait("memory is back") { states([b]) == [.working] }; m.shutdown()
  }
  func testAllowForThisAgentIsOnlyForThisAgent() async throws {
    try open(); let a = try await ask("One [ask touch one] [ask touch one more] [ask cp notes.txt ~/x] [write a.txt x]"), b = try await ask("Two [ask touch one]"); try await until(a, .needsMe); try await until(b, .needsMe); XCTAssertEqual(m.card(a)!.ask!.id, m.card(b)!.ask!.id, "both agents number their questions the same way")
    m.decide(a, m.card(a)!.ask!.id, .always); try await wait("the third question") { m.card(a)?.ask?.command == "cp notes.txt ~/x" }; XCTAssertFalse(m.card(a)!.ask!.canAlwaysAllow, "never remembered outside its own copy"); XCTAssertEqual(m.card(b)?.state, .needsMe); m.decide(a, m.card(a)!.ask!.id, .deny); try await until(a, .done)
    try m.redirect(a, "Again [ask touch one again]"); try await until(a, .done); m.decide(b, m.card(b)!.ask!.id, .deny); try await until(b, .done)
  }
  func testOverlapsAreNamedAndGoAway() async throws {
    try open(); let a = try await ask("One [write notes.txt a] [write a.txt x]"); try await until(a, .done); let b = try await ask("Two [write notes.txt b] [sleep 60000]"); try await wait("both warned") { m.card(b)?.overlaps == ["notes.txt"] && m.card(a)?.overlaps == ["notes.txt"] }; XCTAssertEqual(m.card(b)?.state, .working, "nobody is stopped")
    await m.stop(b); XCTAssertEqual(m.card(a)?.overlaps, []); XCTAssertEqual(m.card(b)?.overlaps, []); let c = try await ask("Three [write notes.txt c]"); try await until(c, .done); XCTAssertEqual(m.card(a)?.overlaps, ["notes.txt"]); m.shutdown(); m = Manager(Store(home + "/data")); await m.restore(); XCTAssertEqual(m.card(a)?.overlaps, ["notes.txt"]); try await m.toss(c); XCTAssertEqual(m.card(a)?.overlaps, [])
  }
  func testAPortInUseIsNotGivenOut() async throws {
    try open(); func listen(_ v6: Bool, _ port: Int) throws -> Int32 { let s = socket(v6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0); var r: Int32; if v6 { var a = sockaddr_in6(); a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); a.sin6_family = sa_family_t(AF_INET6); a.sin6_port = UInt16(port).bigEndian; a.sin6_addr = in6addr_loopback; r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) } } } else { var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = UInt16(port).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1"); r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } }; guard r == 0, Darwin.listen(s, 4) == 0 else { close(s); throw Problem("could not listen on \(port)") }; return s }
    let id = try await ask("One [write a.txt x]"), one = try await until(id, .done), first = try XCTUnwrap(one.port); for v6 in [false, true] { let now = m.card(id)!.port!, s = try listen(v6, now); defer { close(s) }; XCTAssertTrue(Manager.taken(now)); try m.redirect(id, "Again [write a.txt \(v6)]"); let c = try await until(id, .done); XCTAssertNotEqual(c.port, now); XCTAssertTrue(prompts.contains("use port \(c.port!) now")) }; XCTAssertGreaterThanOrEqual(first, 4310)
  }
  func testASecretInTwoPiecesNeverReachesTheLogOnDisk() async throws {
    try open(); let id = try await ask("Print [halves PASSWORD=hunter22x and ghp_Abcdefgh1234567890Abcd]"); try await until(id, .done); m.store.flush(); let raw = try XCTUnwrap(Disk.read(m.store.folder(id) + "/log.jsonl")); XCTAssertTrue(raw.contains("PASSWORD=[hidden] and [hidden]"), raw); XCTAssertFalse(raw.contains("hunt") || raw.contains("ghp_"), raw)
  }
  func testATossedAgentCanComeBackAlsoAfterARestart() async throws {
    try open(); let id = try await ask("Go [write notes.txt new]"); try await until(id, .done); let whole = await m.wholeDiff(id); XCTAssertTrue(whole.contains("+new"), whole); try await m.toss(id); XCTAssertEqual(m.cards(dir).map(\.state), [.tossed]); XCTAssertEqual(file("notes.txt"), "hello\n")
    m.shutdown(); m = Manager(Store(home + "/data")); await m.restore(); XCTAssertEqual(m.card(id)?.state, .tossed); let later = await m.wholeDiff(id); XCTAssertTrue(later.contains("+new"), later)
    try await m.bringBack(id); XCTAssertEqual(m.card(id)?.state, .done); let r = try await m.keep(id); XCTAssertNil(r); XCTAssertEqual(file("notes.txt")?.trimmingCharacters(in: .newlines), "new")
    let q = try await ask("Remove me [sleep 60000]"); m.setLimit(1); let w = try await ask("Never started"); try await m.toss(w); XCTAssertNil(m.card(w), "an agent that never ran leaves nothing behind"); await m.stop(q)
  }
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
