import XCTest
@testable import IrbisCore

/// Not a check of a rule but a number for PERFORMANCE.md, with one that must hold: closing gives the memory back.
final class WebMemoryTests: XCTestCase {
  func testClosingThePageGivesItsMemoryBack() throws {
    let a = AppTests(), port = Int.random(in: 40_000..<48_000), o = try a.run([a.prompt, ["type", "irbis serve \(port)"], ["key", "return"], ["offered"], ["weigh"], ["cmd", "l"], ["page-until", "document.title === 'Big'"], ["wait", 3000], ["weigh"], ["cmd", "w"], ["wait", 4000], ["weigh"]], home: ["index.html": "<title>Big</title><p>Hello</p>"], env: [:])
    try "before \(o[1])\nopen \(o[2])\nclosed \(o[3])\n".write(toFile: AppTests.root + "/build/web-memory.txt", atomically: true, encoding: .utf8); XCTAssertEqual(o[1]["pages"] as? Int, 0, "no page process before you open one"); XCTAssertEqual(o[2]["pages"] as? Int, 1); XCTAssertEqual(o[3]["pages"] as? Int, 0, "the page's process is gone"); XCTAssertLessThan((o[3]["app"] as! Double) - (o[1]["app"] as! Double), 25)
  }
}
