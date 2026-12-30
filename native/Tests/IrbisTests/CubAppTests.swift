import XCTest
@testable import IrbisCore

/// Making a cub of your own and giving it work, the way you do it.
extension AppTests {
  func testYourOwnCubInTheWindow() throws {
    let plan = #"{"the crash":"[sub app.js user.name=>1] [say Printed a number.]"}"#, o = try run([prompt, ["cmd", ","], ["wait", 150], ["press", "Cubs"], ["press", "Make one"], ["press", "Save the cub"], ["press", "Tiger"], ["into", "Name of the cub"], ["type", "Ember"], ["choose", "Model of the cub", "fake:gpt-test-2"], ["into", "Instructions of the cub"], ["type", "Always add a test."], ["ui", Self.root + "/build/shots/cub-make.png"], ["press", "Save the cub"], ["wait", 200], ["ui", Self.root + "/build/shots/cubs.png"], ["settings"], ["key", "escape"],
      ["type", "node app.js"], ["key", "return"], ["until", "Node.js v.*\n(.|\n)*% ?$"], ["wait", 200], ["cmd", "k"], ["key", "return"], ["model", "Ember"], ["type", "Fix the crash"], ["wait", 100], ["ui", Self.root + "/build/shots/cub-say.png"], ["key", "return"], ["count", 1], ["ready", 1], ["agent", ""], ["wait", 300], ["state"], ["ui", Self.root + "/build/shots/cub-card.png"], ["settings"]], home: ["plan.json": plan], agent: true) { h in
      try FileManager.default.createDirectory(atPath: h + "/shop", withIntermediateDirectories: true); try "const user = undefined\nconsole.log(user.name)\n".write(toFile: h + "/shop/app.js", atomically: true, encoding: .utf8); for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(h + "/shop", a) } }
    let s = o[0]["settings"] as! [String: Any], c = (s["cubs"] as! [[String: Any]]); XCTAssertEqual(c.count, 1, "the first press without a name saved nothing"); XCTAssertEqual(c[0]["name"] as? String, "Ember"); XCTAssertEqual(c[0]["cat"] as? String, "tiger"); XCTAssertEqual(c[0]["rule"] as? String, "Always add a test."); XCTAssertTrue((o[0]["words"] as! [String]).contains("Ember"))
    let k = (o[1]["cards"] as! [[String: Any]])[0]; XCTAssertEqual(k["named"] as? String, "Ember"); XCTAssertEqual(k["cub"] as? String, "tiger"); XCTAssertEqual(k["pose"] as? String, "happy"); XCTAssertEqual((o[2]["settings"] as! [String: Any])["cub"] as? String, c[0]["id"] as? String, "the next request offers it again")
  }
}
