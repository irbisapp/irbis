import SQLite3
import XCTest
@testable import IrbisCore

/// Old conversations, in files like those the agents' own tools write.
final class TalksTests: XCTestCase {
  private func json(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) }
  private func lines(_ l: [[String: Any]]) -> String { l.map(json).joined(separator: "\n") + "\n" }
  private func claude(_ role: String, _ content: Any, _ more: [String: Any] = [:]) -> [String: Any] { ["type": role, "cwd": "/w/shop", "message": ["role": role, "content": content]].merging(more) { $1 } }
  private func load(_ h: String, skip: String = "") -> Talks { let t = Talks(.init(claude: h + "/claude", codex: h + "/codex", copilot: h + "/copilot", opencode: h + "/opencode.db"), skip: skip), e = expectation(description: "read"); t.load { if $0 { e.fulfill() } }; wait(for: [e], timeout: 10); return t }
  private func age(_ f: String, _ hours: Double) throws { try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -hours * 3600)], ofItemAtPath: f) }

  func testWhatWasSaidIsFoundAndWhatToolsDidIsNot() throws {
    let a = "11111111-aaaa-4000-8000-000000000001", b = "11111111-aaaa-4000-8000-000000000002", c = "22222222-aaaa-4000-8000-000000000003", h = try tempFolder([
      "claude/projects/-w-shop/\(a).jsonl": lines([claude("user", "Why does the checkout total jump twice?"), claude("assistant", [["type": "text", "text": "The coupon is added two times in total.ts."], ["type": "tool_use", "name": "Bash", "input": ["command": "echo hiddentool"]]]),
        claude("user", [["type": "tool_result", "content": "hiddenresult"]], ["toolUseResult": ["stdout": "hiddenresult"]]), claude("user", "<command-name>/hiddencommand</command-name>"), claude("user", "hiddenmeta", ["isMeta": true]), claude("assistant", [["type": "text", "text": "hiddenside"]], ["isSidechain": true]),
        claude("user", "Now the Füße page <system-reminder>hiddenreminder</system-reminder> please"), ["type": "ai-title", "aiTitle": "Coupon counted twice"]]) + "{ broken line \"type\":\"user\"\n",
      "claude/projects/-w-shop/\(b).jsonl": lines([claude("user", "Print a coupon"), claude("assistant", [["type": "text", "text": "In total three were printed."]])]), "claude/projects/-w-shop/notes.txt": "coupon",
      "codex/sessions/2026/01/02/rollout-2026-01-02T03-04-05-\(c).jsonl": lines([["type": "session_meta", "payload": ["id": c, "cwd": "/w/blog", "source": "cli"]], ["type": "response_item", "payload": ["type": "message", "role": "user", "content": [["type": "input_text", "text": "<environment_context>hiddenplace</environment_context>"]]]], ["type": "response_item", "payload": ["type": "message", "role": "developer", "content": [["type": "input_text", "text": "hiddendeveloper"]]]], ["type": "response_item", "payload": ["type": "message", "role": "user", "content": [["type": "input_text", "text": "Make the feed valid"]]]]]),
      "copilot/session-state/33333333-aaaa-4000-8000-000000000004/events.jsonl": lines([["type": "session.start", "data": ["context": ["cwd": "/w/app"]]], ["type": "user.message", "data": ["content": "Rename the login button"]], ["type": "assistant.message", "data": ["content": "Renamed."]]])])
    try age(h + "/claude/projects/-w-shop/\(a).jsonl", 5); let t = load(h); XCTAssertEqual(t.progress.found, 4)
    let best = t.find("coupon TOTAL"); XCTAssertEqual(best.map(\.talk.id), [a, b], "both words in one place come before the newer one"); XCTAssertEqual(best[0].talk.title, "Coupon counted twice"); XCTAssertEqual(best[0].talk.folder, "/w/shop"); XCTAssertEqual(best[0].text, "The coupon is added two times in total.ts."); XCTAssertFalse(best[0].mine); XCTAssertEqual(best[0].marks.map { String(best[0].text[$0]) }, ["coupon", "total"]); XCTAssertEqual(best[0].talk.command, "claude --resume \(a)")
    for w in ["hiddentool", "hiddenresult", "hiddencommand", "hiddenmeta", "hiddenside", "hiddenreminder", "hiddenplace", "hiddendeveloper", "nowhere"] { XCTAssertTrue(t.find(w).isEmpty, w) }
    XCTAssertEqual(t.find("FÜSSE").count, 0); XCTAssertEqual(t.find("füße").first?.talk.id, a); XCTAssertEqual(t.find("feed").first?.talk.command, "codex resume \(c)"); XCTAssertEqual(t.find("feed").first?.talk.title, "Make the feed valid"); XCTAssertEqual(t.find("blog").first?.talk.id, c, "the folder counts too"); XCTAssertEqual(t.find("login").first?.talk.logo, "github-copilot-cli")
    XCTAssertEqual(t.find("").count, 4); XCTAssertEqual(t.find("").last?.talk.id, a, "the newest first"); XCTAssertEqual(load(h, skip: "/w/shop").progress.found, 2); t.stop(); XCTAssertTrue(t.find("coupon").isEmpty, "nothing is kept")
  }
  func testOpenCodesDatabase() throws {
    let h = try tempFolder(["x": ""]), f = h + "/opencode.db"; var db: OpaquePointer?; XCTAssertEqual(sqlite3_open(f, &db), SQLITE_OK)
    let q = "create table session(id text, parent_id text, directory text, title text, time_updated integer); create table message(id text, session_id text, data text); create table part(id text, message_id text, session_id text, time_created integer, data text);" +
      "insert into session values('ses_00000001', null, '/w/shop', 'Faster search', 1760000000000), ('ses_00000002', 'ses_00000001', '/w/shop', 'Child', 1760000000000), ('ses 3; touch x', null, '/w/shop', 'Bad', 1); insert into message values('m1','ses_00000001','{\"role\":\"user\"}'),('m2','ses_00000001','{\"role\":\"assistant\"}');" +
      "insert into part values('p1','m1','ses_00000001',1,'{\"type\":\"text\",\"text\":\"Speed up the index\"}'),('p2','m2','ses_00000001',2,'{\"type\":\"tool\",\"text\":\"hiddentool\"}'),('p3','m2','ses_00000001',3,'{\"type\":\"text\",\"text\":\"Done, ten times faster\"}'),('p4','m1','ses_00000001',4,'{\"type\":\"text\",\"synthetic\":true,\"text\":\"hiddensynthetic\"}');"
    XCTAssertEqual(sqlite3_exec(db, q, nil, nil, nil), SQLITE_OK); sqlite3_close(db); let before = FileManager.default.contents(atPath: f), t = load(h), x = t.find("index faster")
    XCTAssertEqual(x.map(\.talk.title), ["Faster search"]); XCTAssertEqual(x.first?.talk.command, "opencode --session ses_00000001"); XCTAssertEqual(x.first?.talk.at ?? 0, 1_760_000_000, accuracy: 1); XCTAssertTrue(t.find("hiddentool").isEmpty); XCTAssertTrue(t.find("hiddensynthetic").isEmpty); XCTAssertEqual(FileManager.default.contents(atPath: f), before, "only read")
  }
  /// An id goes into a shell later, and a key somebody pasted does not belong on the screen.
  func testOddFilesAndSecretsDoNoHarm() throws {
    let key = "sk-ant-api03-" + String(repeating: "Ab3dE5fG", count: 8), h = try tempFolder(["claude/projects/p/a;touch x.jsonl": lines([claude("user", "evil name")]), "claude/projects/p/44444444-aaaa-4000-8000-000000000005.jsonl": lines([claude("user", "my key is \(key) for the parrot")]), "claude/projects/p/empty.jsonl": "", "opencode.db": "not a database", "codex/sessions/x.jsonl": "[]\nnull\n\"type\":\"message\"\n"]), t = load(h)
    XCTAssertEqual(t.progress.found, 1); let x = try XCTUnwrap(t.find("parrot").first); XCTAssertFalse(x.text.contains(key), x.text); XCTAssertFalse(x.talk.title.contains(key), x.talk.title); XCTAssertEqual(load(try tempFolder()).progress.found, 0)
  }
}
