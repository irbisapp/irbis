import XCTest
@testable import IrbisCore

/// The cubs: who gets which, what they show, and the instructions of your own.
@MainActor final class CubTests: XCTestCase {
  private let a = Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1")
  private func repo() throws -> (String, Manager) {
    let home = try tempFolder([".zshrc": ""]), dir = try tempFolder(["app.js": "1\n"]); for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }; let m = Manager(Store(home + "/data")); m.setLimit(1); return (dir, m)
  }
  func testEveryAgentGetsAnotherCubUntilAllAreTaken() async throws {
    let (dir, m) = try repo(); m.store.settings.cubs = [Cub(id: "1", cat: .snow, name: "Frost")]; var l: [Cub.Cat] = []; for n in 0..<8 { l.append(try await m.start(project: dir, request: "Change \(n)", items: [], model: a).face) }
    XCTAssertEqual(Set(l).count, 8); XCTAssertEqual(l.last, .snow, "the face of your own cub is given out last"); let r = try await m.race(project: dir, request: "Change it", items: [], models: [a, Model(tool: "fake", id: "gpt-test-2", name: "GPT Test 2")]); XCTAssertNotEqual(r[0].face, r[1].face)
    m.wear(r[0].id, .puma); XCTAssertEqual(m.card(r[0].id)?.face, .puma); m.shutdown()
  }
  /// An agent in one of your terminals has a cub as well: always the same one, and not one that another agent has.
  func testAnAgentInATerminalGetsACubNobodyElseHas() async throws {
    let one = Cub.cat(of: "tab-1"); XCTAssertEqual(Cub.cat(of: "tab-1"), one); XCTAssertEqual(Cub.cat(of: "tab-1", not: []), one); var had: Set<Cub.Cat> = []; for _ in 0..<8 { had.insert(Cub.cat(of: "tab-1", not: had)) }; XCTAssertEqual(had.count, 8); XCTAssertEqual(Cub.cat(of: "tab-1", not: had), one, "all are taken")
    let (dir, m) = try repo(); m.visiting = [.snow, .panther]; let c = try await m.start(project: dir, request: "Fix it", items: [], model: a); XCTAssertFalse(m.visiting.contains(c.face)); m.shutdown()
  }
  func testYourOwnCubBringsItsInstructions() async throws {
    let (dir, m) = try repo(), c = Cub(id: "1", cat: .lynx, name: "  Frost   the  careful one of all cubs", rule: "\nAlways add a test.\nKey: sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789\n"), k = try await m.start(project: dir, request: "Fix it", items: [], model: a, cub: c)
    XCTAssertEqual(k.cub?.name, "Frost the careful one of"); XCTAssertEqual(k.face, .lynx); let p = Prompt.build(k, check: nil); XCTAssertTrue(p.contains("# My standing instructions")); XCTAssertTrue(p.contains("Always add a test.")); XCTAssertFalse(p.contains("abcdefghijklmnop"), "a key in them never reaches the agent"); XCTAssertLessThan(p.range(of: "Fix it")!.lowerBound, p.range(of: "standing")!.lowerBound)
    var plain = k; plain.cub = Cub(cat: .lynx); XCTAssertFalse(Prompt.build(plain, check: nil).contains("standing")); m.shutdown()
  }
  func testThePoseSaysWhatTheWordSays() {
    var c = Card(id: "x1", project: "/p", kind: .fix, request: "r", items: [], model: a, requested: "m", createdAt: 0); XCTAssertEqual(c.pose, .waits); c.state = .working; XCTAssertEqual(c.pose, .works); c.state = .needsMe; XCTAssertEqual(c.pose, .asks); c.state = .failed; XCTAssertEqual(c.pose, .sad)
    c.state = .done; XCTAssertEqual(c.pose, .sits, "nothing was proven, so it does not smile"); c.checks.status = .passed; XCTAssertEqual(c.pose, .happy); c.checks.status = .failed; XCTAssertEqual(c.pose, .sad); c.state = .kept; XCTAssertEqual(c.pose, .sleeps)
  }
  /// Agents and settings from before there were cubs still open, and an agent keeps the same face.
  func testOlderFilesStillOpen() throws {
    let c = Card(id: "x1", project: "/p", kind: .fix, request: "r", items: [], model: a, requested: "m", createdAt: 0); var o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]; XCTAssertNil(o["cub"]); o["cub"] = nil; let b = try JSONDecoder().decode(Card.self, from: JSONSerialization.data(withJSONObject: o)); XCTAssertEqual(b.face, c.face)
    let h = try tempFolder(["settings.json": #"{"see": 40, "look": 2}"#]), s = Store(h).settings; XCTAssertTrue(s.showsCubs); XCTAssertEqual(s.cubs, []); XCTAssertEqual(s.see, 40)
  }
}
