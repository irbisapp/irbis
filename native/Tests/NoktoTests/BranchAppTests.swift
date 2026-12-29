import XCTest
@testable import NoktoCore

/// Branches, pulling and conflicts in the real window, on a throwaway project where somebody else pushes too.
extension AppTests {
  private func shared(_ home: String) throws {
    try shop(home); try "[user]\n\tname = Ada\n\temail = ada@example.com\n".write(toFile: home + "/.gitconfig", atomically: true, encoding: .utf8)
    let r = try Exec.run("/bin/sh", ["-c", "git branch -M main && git init -q --bare -b main ../far.git && git remote add origin ../far.git && git push -q -u origin main && git branch side && git clone -q ../far.git ../ben && cd ../ben && echo ben > notes.txt && git commit -qam ben && git push -q && cd ../shop && git config user.name Ada"], cwd: home + "/shop", env: ["HOME": home, "PATH": "/usr/bin:/bin"]); if r.code != 0 { throw Failed(why: r.err) }
  }
  func testBranchesPullAndConflicts() throws {
    let o = try run([prompt, ["wait", 300], ["chord", "opt+cmd+b"], ["wait", 700], ["palette"], shotUI("branches"), ["type", "try this"], ["wait", 100], ["key", "return"], ["wait", 900], ["type", "clear; git branch --show-current; echo o''n"], ["key", "return"], ["until", "on\n"], ["text"], ["chord", "opt+cmd+b"], ["wait", 700], ["type", "main"], ["key", "return"], ["wait", 900], ["type", "echo mine > notes.txt; git commit -qam mine; echo o''k"], ["key", "return"], ["until", "ok"], ["chord", "opt+cmd+l"], ["wait", 2500], ["clash"], shotUI("conflicts"), ["press", "Keep mine"], ["wait", 700], ["clash"], shotUI("solved"), ["press", "Finish the merge"], ["wait", 1200], ["clash"], ["type", "clear; cat notes.txt; git status --short; git log -1 --format=%p | wc -w; echo do''ne"], ["key", "return"], ["until", "done"], ["text"]], agent: true) { try self.shared($0) }
    XCTAssertEqual((o[0]["titles"] as? [String])?.prefix(2), ["Pull", "Fetch"], "\(o[0])"); XCTAssertTrue((o[0]["titles"] as! [String]).contains("side")); XCTAssertTrue((o[1]["text"] as! String).contains("try-this\non"), "\(o[1])")
    XCTAssertEqual(o[2]["files"] as? [String], ["notes.txt: 1 place"], "\(o[2])"); XCTAssertEqual(o[2]["ready"] as? Bool, false); XCTAssertEqual(o[2]["blocks"] as? [String], ["mine", "ben"]); XCTAssertEqual(o[3]["files"] as? [String], ["notes.txt: Solved"], "\(o[3])"); XCTAssertEqual(o[3]["ready"] as? Bool, true); XCTAssertEqual(o[4]["toast"] as? String, "The merge is finished", "\(o[4])"); let t = o[5]["text"] as! String; XCTAssertTrue(t.contains("mine\n       2\ndone"), t)
  }
  func testAnAgentSolvesAConflict() throws {
    let o = try run([prompt, ["wait", 300], ["type", "echo mine > notes.txt; git commit -qam mine; echo o''k"], ["key", "return"], ["until", "ok"], ["choose-menu", "Pull"], ["wait", 2500], ["press", "Ask an agent"], ["count", 1], ["card", "Done, not verified"], ["wait", 300], ["press", "Keep"], ["card", "Kept"], ["wait", 300], ["choose-menu", "Solve Conflicts…"], ["wait", 700], ["clash"], shotUI("fixed-by-agent"), ["press", "I fixed it"], ["wait", 700], ["press", "Finish the merge"], ["wait", 1200], ["clash"], ["type", "clear; cat notes.txt; git status --short; git log -1 --format=%p | wc -w; echo do''ne"], ["key", "return"], ["until", "done"], ["text"]], agent: true) { try self.shared($0); try #"{"Solve the conflicts":" [write notes.txt both]"}"#.write(toFile: $0 + "/plan.json", atomically: true, encoding: .utf8) }
    XCTAssertEqual(o[0]["files"] as? [String], ["notes.txt: No marks left"], "\(o[0])"); XCTAssertEqual(o[1]["toast"] as? String, "The merge is finished", "\(o[1])"); let t = o[2]["text"] as! String; XCTAssertTrue(t.contains("both\n       2\ndone"), t)
  }
}
