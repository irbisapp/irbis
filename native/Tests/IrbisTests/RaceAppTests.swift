import XCTest
@testable import IrbisCore

/// A race and a second opinion, the way you use them.
extension AppTests {
  func testARaceInTheWindow() throws {
    let plan = "{\"claude-test-1|the crash\":\"[sub app.js user.name=>1] [say Prints a number instead of reading a name that is not there.]\",\"gpt-test-2|the crash\":\"[write notes.txt nothing] [say Changed the notes.]\",\"mystery-9|the crash\":\"[sub app.js undefined=>{name:1}] [write more.txt a] [say Gave the user a name.]\",\"gpt-test-2|Another agent made a change\":\"[answer said.txt]\"}", said = "{\"verdict\":\"It hides the crash and never gives the user a name.\",\"problems\":[{\"path\":\"app.js\",\"line\":2,\"text\":\"This prints a number. The user is still missing.\"}]}"
    let o = try run([prompt, ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["race", "Claude Test 1", "GPT Test 2", "Mystery 9"], ["type", "Fix the crash"], ["wait", 200], ["ui", Self.root + "/build/shots/race-say.png"], ["key", "return"], ["count", 3], ["ready", 3], ["agent", ""], ["wait", 500], ["ui", Self.root + "/build/shots/race-card.png"], ["press", "Side by side"], ["wait", 300], ["race-sheet"], ["ui", Self.root + "/build/shots/race.png"], ["press", "Look closer, Claude Test 1"], ["wait", 300], ["opine", "GPT Test 2"], ["ui", Self.root + "/build/shots/opinion.png"], ["details"], ["press", "Side by side"], ["press", "Keep this one, Claude Test 1"], ["wait", 900], ["race-sheet"], ["state"]], home: ["plan.json": plan, "said.txt": said], agent: true, setup: shop)
    let w = (o[0]["words"] as! [String]).joined(separator: "\n"); XCTAssertTrue(w.contains("GPT Test 2"), w); XCTAssertTrue(w.contains("node app.js  Exit 1 → 0"), w); XCTAssertEqual(o[0]["proven"] as? Int, 2); XCTAssertTrue((o[0]["buttons"] as! [String]).contains("Keep this one, Mystery 9"))
    XCTAssertEqual(o[o.count - 2]["closed"] as? Bool, true, "\(o[o.count - 2])"); XCTAssertEqual(o.last!["changes"] as? [String], ["app.js"]); XCTAssertEqual((o.last!["cards"] as! [[String: Any]]).compactMap { $0["word"] as? String }.sorted(), ["Kept", "Tossed", "Tossed"])
  }
}
