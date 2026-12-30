import XCTest
@testable import IrbisCore

/// "Report a problem" in the app.
extension AppTests {
  private func crashed(_ h: String, _ id: String) throws { let d = Trouble.folder(h); try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try TroubleTests.ips("dev.rithik.nokto.driver", id: id).write(to: URL(fileURLWithPath: d + "/IrbisDriver-2026-12-28-172511.ips")); try TroubleTests.ips("dev.rithik.nokto.driver", id: id).write(to: URL(fileURLWithPath: d + "/Irbis-2026-12-28-172511.ips")) }
  /// Nothing opens before the click, and what opens is what was shown.
  func testAReportShowsAllOfItFirst() throws {
    let o = try run([prompt, ["choose-menu", "Report a Problem…"], ["wait", 400], ["report"], ["type", "Tabs vanish"], ["key", "tab"], ["type", "I closed ~/a & b"], ["wait", 100], shotUI("report"), ["report"], ["press", "Open on GitHub"], ["wait", 200], ["report"], ["choose-menu", "Report a Problem…"], ["wait", 400], ["key", "escape"], ["wait", 100], ["report"], ["type", "echo back"], ["key", "return"], ["until", "\nback\n"]])
    XCTAssertEqual(o[0]["ready"] as? Bool, false); XCTAssertEqual(o[0]["crash"] as? Bool, false); let all = try XCTUnwrap(o[1]["all"] as? String); XCTAssertEqual(o[1]["ready"] as? Bool, true); XCTAssertTrue(all.hasPrefix("Tabs vanish\n\nI closed ~/a & b\n\nIrbis "), all); XCTAssertFalse(all.contains(NSUserName()))
    let l = try XCTUnwrap(o[2]["opened"] as? [String]); XCTAssertEqual(l.count, 1); let q = try XCTUnwrap(URLComponents(string: l[0])?.queryItems); XCTAssertEqual(q[0].value! + "\n\n" + q[1].value!, all, "exactly what was shown"); XCTAssertEqual((o[3]["opened"] as? [String])?.count, 1, "Escape sends nothing")
  }
  /// After a crash there is one quiet line, once.
  func testACrashIsMentionedOnce() throws {
    let h = NSTemporaryDirectory() + "irbis-crash-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: h + "/data", withIntermediateDirectories: true); try "PROMPT='%% '\n".write(toFile: h + "/.zshrc", atomically: true, encoding: .utf8); addTeardownBlock { try? FileManager.default.removeItem(atPath: h) }; let env = ["HOME": h, "IRBIS_DATA": h + "/data", "IRBIS_PROJECT": h]
    _ = try run([prompt, ["wait", 2500], ["crash"]], env: env); try crashed(h, "6B1C9A52-0000-4000-8000-1234567890AB")
    let b = try run([prompt, ["offered"], ["report"], ["press", "See the report: Irbis closed unexpectedly"], ["wait", 300], shotUI("report-crash"), ["report"], ["press", "Add the crash"], ["wait", 100], ["report"], ["key", "escape"], ["wait", 100], ["crash"]], env: env)
    XCTAssertEqual(b[1]["offer"] as? Bool, true); XCTAssertEqual(b[2]["title"] as? String, "Irbis closed unexpectedly"); XCTAssertTrue((b[2]["all"] as! String).contains("EXC_BREAKPOINT, SIGTRAP")); XCTAssertFalse((b[2]["all"] as! String).contains("someone")); XCTAssertFalse((b[3]["all"] as! String).contains("EXC_"), "left out")
    let c = try run([["wait", 4900], ["report"]], env: env); XCTAssertEqual(c[0]["offer"] as? Bool, false, "not again for the same crash")
  }
}
