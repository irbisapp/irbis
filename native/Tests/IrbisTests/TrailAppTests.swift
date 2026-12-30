import XCTest
@testable import IrbisCore

/// A question with two answers, the way you see it and choose.
extension AppTests {
  private func shopSite(_ home: String) throws {
    let d = home + "/shop"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    try "<!doctype html><title>Shop</title><style>body{font:16px -apple-system;margin:40px;background:#fff}li{padding:14px 0;border-bottom:1px solid #ddd}ul{list-style:none;padding:0}</style><h1>Coffee shop</h1><ul id=\"l\"><li>Beans</li><li>Filter</li><li>Kettle</li></ul>\n".write(toFile: d + "/index.html", atomically: true, encoding: .utf8); try "hello\n".write(toFile: d + "/notes.txt", atomically: true, encoding: .utf8)
    try #"{"scripts":{"test":"node --test"}}"#.write(toFile: d + "/package.json", atomically: true, encoding: .utf8); try "const t = require('node:test'), a = require('assert'), fs = require('fs')\nt('three things', () => a.equal(fs.readFileSync('index.html', 'utf8').split('<li>').length, 4))\n".write(toFile: d + "/shop.test.js", atomically: true, encoding: .utf8)
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(d, a) }
  }
  private var question: [[Any]] { [prompt, ["wait", 300], ["cmd", "k"], ["file-row", "notes.txt"], ["type", "Make the list easier to scan"], ["key", "return"]] }
  private static let ways = #"{"easier to scan":"[question How should the list look?|Cards (Recommended):Each thing in a box|Table:Lines close together|Only names]","this answer: Cards":"[sub index.html li{padding:14px 0;border-bottom:1px solid #ddd}=>li{padding:26px;border-radius:14px;margin:12px 0;background:#e8eef6}] [say Each thing has a box of its own.]","this answer: Table":"[sub index.html li{padding:14px 0;=>li{padding:3px 0;font-size:13px;] [say The lines stand close together.]"}"#

  func testBothAnswersInTheWindow() throws {
    let o = try run(question + [["forked"], shotUI("trails-list"), ["tray"], ["agent", "Make"], ["wait", 1200], ["trails"], ["press", "Show their pages"], ["pictured"], ["trails"], shotUI("trails"), ["key", "right"], ["trails"], ["key", "space"], ["trails"], shotUI("trails-full"), ["key", "space"], ["key", "return"], ["wait", 500], ["trails"], ["state"], shotUI("trails-took"), ["press", "Change my mind"], ["wait", 300], ["trails"], ["key", "left"], ["key", "return"], ["wait", 400], ["state"], ["press", "Keep"], ["wait", 900], ["state"]], home: ["plan.json": Self.ways], agent: true, env: ["IRBIS_FAKE_TRAILS": "1"], setup: shopSite)
    XCTAssertEqual(o[0]["calls"] as? Int, 1, "two answers are one thing to look at"); let w = (o[1]["words"] as! [String]).joined(separator: "\n"); XCTAssertTrue(w.contains("How should the list look?")); XCTAssertEqual(w.components(separatedBy: "Proven").count, 3, w); XCTAssertEqual((o[1]["words"] as! [String]).filter { $0.contains("tokens") && !$0.contains("extra") }.count, 2, "what each of them used: " + w); XCTAssertTrue(w.contains("Cards\n") && !w.contains("Recommended"), w); XCTAssertEqual(o[1]["at"] as? String, "Cards"); XCTAssertEqual(o[1]["shots"] as? Int, 0, "no server runs without your yes")
    XCTAssertTrue((o[1]["buttons"] as! [String]).contains("Only names"), "what nobody tried can still be chosen"); XCTAssertEqual(o[2]["shots"] as? Int, 2); XCTAssertEqual(o[3]["at"] as? String, "Table"); XCTAssertEqual(o[4]["full"] as? Bool, true); XCTAssertEqual(o[5]["closed"] as? Bool, true); XCTAssertEqual((o[6]["cards"] as! [[String: Any]]).count, 1, "still one agent"); XCTAssertTrue((o[7]["words"] as! [String]).contains { $0.contains("you follow this one") }, "\(o[7])")
    XCTAssertEqual((o[8]["cards"] as! [[String: Any]]).count, 1, "the one you left does not stay in the list"); XCTAssertEqual(o[9]["changes"] as? [String], ["index.html"]); XCTAssertEqual((o[9]["cards"] as! [[String: Any]]).map { $0["word"] as? String }, ["Kept"])
  }
  func testYourOwnAnswerInTheWindow() throws {
    let plan = Self.ways.dropLast() + #","My answer: Two columns":"[sub index.html ul{list-style:none;=>ul{columns:2;list-style:none;]"}"#
    let o = try run(question + [["forked"], ["agent", "Make"], ["wait", 300], ["key", "escape"], ["wait", 200], ["trails"], ["agent", "Make"], ["wait", 300], ["type", "t"], ["wait", 100], ["trails"], shotUI("trails-own"), ["type", "Two columns"], ["key", "return"], ["card", "Done"], ["trails"], ["state"]], home: ["plan.json": String(plan)], agent: true, env: ["IRBIS_FAKE_TRAILS": "1"], setup: shopSite)
    XCTAssertEqual(o[0]["closed"] as? Bool, true, "later means later"); XCTAssertEqual(o[1]["typing"] as? Bool, true); XCTAssertEqual(o[2]["closed"] as? Bool, true); XCTAssertEqual((o[3]["cards"] as! [[String: Any]]).count, 1)
  }
  func testAQuestionInAQuestionInTheWindow() throws {
    let plan = #"{"easier to scan":"[question How should the list look?|Cards|Table]","this answer: Cards":"[write a.txt x] [question How should the boxes be sorted?|By name|By price]","this answer: Table":"[write b.txt x] [sleep 2500]","this answer: By name":"[write c.txt x]","this answer: By price":"[sub index.html <li>Kettle</li>=>]"}"#
    let o = try run(question + [["count", 1], ["wait", 1300], ["agent", "Make"], ["wait", 500], ["trails"], shotUI("trails-working"), ["key", "escape"], ["forked"], ["agent", "Make"], ["wait", 1200], ["trails"], shotUI("trails-deep"), ["press", "Show all 3"], ["trails"], ["key", "right"], ["key", "return"], ["wait", 400], ["press", "Change my mind"], ["wait", 200], ["trails"]], home: ["plan.json": plan], agent: true, env: ["IRBIS_FAKE_TRAILS": "1"], setup: shopSite)
    let w = (o[1]["words"] as! [String]).joined(separator: "\n"); XCTAssertTrue(w.contains("Table"), w); XCTAssertTrue(w.contains("By name"), w)
    // "By price" broke the test, so Irbis went on with "By name". It is still there when you want it.
    let r = (o[1]["words"] as! [String]).joined(separator: "\n"); XCTAssertTrue(r.contains("“By price” did not pass, so Irbis went on with “By name”."), r); XCTAssertFalse(r.contains("Did not pass"), r); let all = (o[2]["words"] as! [String]).joined(separator: "\n"); XCTAssertTrue(all.contains("Did not pass"), all); XCTAssertEqual(o[3]["at"] as? String, "By price", "and you can still take it")
  }
  func testTheLimitForExtraTokensInTheWindow() throws {
    let o = try run([prompt, ["size", 1200, 900], ["wait", 200], ["cmd", ","], ["wait", 150], ["press", "Agents"], ["settings"], ["press", "Fewer extra tokens"], ["press", "Fewer extra tokens"], ["settings"], ["press", "More extra tokens"], ["settings"], shotUI("settings-trails"), ["choose", "When an agent asks you something", "Off"], ["press", "Smaller budget"], ["settings"]], agent: true, setup: shopSite)
    let v = o.compactMap { ($0["settings"] as? [String: Any])?["extra"] as? Int }; XCTAssertEqual(v, [1_000_000, 250_000, 500_000, 500_000]); XCTAssertEqual((o.last?["settings"] as? [String: Any])?["trails"] as? String, "Off")
  }
  func testTheNumbersInTheWindow() throws {
    let o = try run(question + [["forked"], ["agent", "Make"], ["wait", 800], ["key", "return"], ["wait", 300], ["size", 1200, 900], ["cmd", ","], ["wait", 150], ["press", "Agents"], ["wait", 200], shotUI("settings-numbers"), ["settings"]], home: ["plan.json": Self.ways], agent: true, env: ["IRBIS_FAKE_TRAILS": "1"], setup: shopSite)
    let seen = (o.last?["words"] as? [String] ?? []).joined(separator: "\n"); XCTAssertTrue(seen.contains("You took one of the two 1 of 1 times. Too early to say if it is worth it."), seen); XCTAssertTrue(seen.contains("1 question tried.")); XCTAssertTrue(seen.contains("less than a minute")); XCTAssertTrue(seen.contains("These numbers stay on this Mac."))
  }
}
