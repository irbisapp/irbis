import XCTest
@testable import NoktoCore

/// The first steps, once, and the summary when you are back.
extension AppTests {
  func testTheTourComesOnceAndEndsWhereYouWere() throws {
    let o = try run([["wait", 1500], ["tour"], ["ui", Self.root + "/build/shots/tour-home.png"], ["key", "return"], ["wait", 400], ["tour"], ["ui", Self.root + "/build/shots/tour-agents.png"], ["press", "Done"], ["wait", 200], ["tour"]], env: ["NOKTO_TOUR": "1", "NOKTO_PROJECT": ""])
    XCTAssertEqual(o[0]["title"] as? String, "Start anywhere"); XCTAssertEqual(o[0]["of"] as? Int, 2); XCTAssertEqual(o[1]["title"] as? String, "Your own agents"); XCTAssertTrue(o.prefix(2).allSatisfy { $0["inside"] as? Bool == true }, "\(o)"); XCTAssertEqual(o[2]["none"] as? Bool, true)
    let p = try run([prompt, ["wait", 2600], ["tour"], ["ui", Self.root + "/build/shots/tour-terminal.png"], ["press", "Next"], ["wait", 400], ["tour"], ["ui", Self.root + "/build/shots/tour-point.png"], ["key", "return"], ["wait", 400], ["tour"], ["ui", Self.root + "/build/shots/tour-side.png"], ["key", "return"], ["wait", 400], ["tour"], ["ui", Self.root + "/build/shots/tour-limits.png"], ["key", "return"], ["type", "echo typed"], ["key", "return"], ["until", "\ntyped"], ["wait", 1200], ["tour"], ["choose-menu", "Show the Tour"], ["wait", 300], ["tour"], ["cmd", "k"], ["wait", 200], ["tour"], ["state"]], agent: true, env: ["NOKTO_TOUR": "1"], setup: shop)
    XCTAssertEqual(p.prefix(4).map { $0["title"] as? String }, ["This is your terminal", "Press ⌘K", "Agents show up here", "What is left"]); XCTAssertTrue(p.prefix(4).allSatisfy { $0["inside"] as? Bool == true }, "\(p)"); XCTAssertEqual(p[4]["none"] as? Bool, true, "only once"); XCTAssertEqual(p[5]["step"] as? Int, 1); XCTAssertEqual(p[6]["none"] as? Bool, true); XCTAssertEqual(p[7]["point"] as? Bool, true, "⌘K does what the tour says")
  }
  func testNobodyWhoKnowsNoktoGetsTheTour() throws {
    let o = try run([["wait", 1500], ["tour"]], env: ["NOKTO_TOUR": "1", "NOKTO_PROJECT": ""]) { h in let d = h + "/Library/Application Support/dev.rithik.nokto.native"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try #"{"look":2,"visited":{"/tmp":1}}"#.write(toFile: d + "/settings.json", atomically: true, encoding: .utf8) }; XCTAssertEqual(o[0]["none"] as? Bool, true)
  }
  func testWhatHappenedWhileYouWereAway() throws {
    let ask = { (t: String) -> [[Any]] in [["press", "Files"], ["cmd", "k"], ["wait", 150], ["file-row", "notes.txt"], ["type", t], ["key", "return"]] }
    let o = try run([prompt, ["look-away"]] + ask("Greet [write notes.txt hey]") + [["count", 1]] + ask("Break [fail out of credits]") + [["count", 2]] + ask("Clean up [ask rm -rf x]") + [["count", 3], ["card", "Needs you"], ["wait", 1500], ["look-back", 60], ["recap"], ["look-away"], ["look-back", 7500], ["recap"], ["ui", Self.root + "/build/shots/recap.png"], ["press", "Close"], ["recap"], ["look-back", 7500], ["press", "Break [fail out of credits], shop, Failed"], ["wait", 300], ["recap"], ["details"], ["state"]], agent: true, setup: shop)
    XCTAssertEqual(o[0]["none"] as? Bool, true, "a minute is not worth a word"); XCTAssertEqual(o[1]["span"] as? String, "2 hours"); let r = o[1]["rows"] as! [String]; XCTAssertTrue(r.contains("Greet [write notes.txt hey] | shop | Done, not verified"), "\(r)"); XCTAssertTrue(r.contains { $0.hasSuffix("| shop | Failed") }); XCTAssertFalse(r.contains { $0.hasPrefix("Clean up") }, "that already waited when you left")
    XCTAssertEqual(o[2]["none"] as? Bool, true); XCTAssertEqual(o[3]["none"] as? Bool, true); XCTAssertEqual(o.last!["agent"] as? String, "Break [fail out of credits]", "\(o.last!)")
  }
}
