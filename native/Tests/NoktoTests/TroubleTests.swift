import XCTest
@testable import NoktoCore

final class TroubleTests: XCTestCase {
  /// A crash report as macOS writes it, with the private things that are in a real one.
  static func ips(_ bundle: String = "dev.rithik.nokto.native", id: String = "6B1C9A52-0000-4000-8000-1234567890AB", version: String = "0.6.0") -> Data {
    let head: [String: Any] = ["app_name": "Nokto", "timestamp": "2026-12-28 17:25:11.00 +0100", "app_version": version, "bundleID": bundle, "incident_id": id, "os_version": "macOS 27.3 (26D1)", "name": "Nokto"]
    let body: [String: Any] = ["userID": 501, "procPath": "/Users/someone/Applications/Nokto.app/Contents/MacOS/Nokto", "crashReporterKey": "PRIVATE-KEY-OF-THIS-MAC", "deviceIdentifierForVendor": "PRIVATE-DEVICE", "parentProc": "launchd", "exception": ["type": "EXC_BREAKPOINT", "signal": "SIGTRAP", "codes": "0x1, 0x2"], "termination": ["byProc": "someones-tool"],
      "asi": ["libswiftCore.dylib": ["Fatal error: Unexpectedly found nil while unwrapping an Optional value: /Users/someone/secret-client/plan.txt token=abc"]], "faultingThread": 1,
      "threads": [["frames": [["imageIndex": 0, "imageOffset": 5]]], ["name": "someone's thread", "frames": [["imageIndex": 0, "imageOffset": 4660, "symbol": "$s5Nokto4DeckC4dropyySSF", "symbolLocation": 8], ["imageIndex": 1, "imageOffset": 99, "symbol": "/Users/someone/evil name"], ["imageIndex": 2, "imageOffset": 7, "symbol": "closure #1 in _dispatch(_:file:)"], ["imageIndex": 9, "imageOffset": 1]]]],
      "usedImages": [["name": "Nokto", "path": "/Users/someone/Applications/Nokto.app/Contents/MacOS/Nokto"], ["name": "SecretPlugin", "path": "/Users/someone/Library/SecretPlugin.dylib"], ["name": "libdispatch.dylib", "path": "/usr/lib/system/libdispatch.dylib"]]]
    return try! JSONSerialization.data(withJSONObject: head) + Data([10]) + JSONSerialization.data(withJSONObject: body, options: .prettyPrinted)
  }
  func testACrashIsReducedToWhereItHappened() throws {
    let c = try XCTUnwrap(Trouble.crash(Self.ips(), bundle: "dev.rithik.nokto.native", at: Date())); XCTAssertEqual(c.version, "0.6.0")
    XCTAssertEqual(c.text, "Crash in Nokto 0.6.0: EXC_BREAKPOINT, SIGTRAP\nUnexpectedly found nil while unwrapping an Optional value\nOn another thread\n  Nokto +4660 $s5Nokto4DeckC4dropyySSF\n  (another library) +99\n  libdispatch.dylib +7 closure #1 in _dispatch(_:file:)\n  ? +1")
    for w in ["someone", "secret", "Secret", "PRIVATE", "/Users", "token", "evil"] { XCTAssertFalse(c.text.contains(w), w) }
  }
  func testOtherReportsAreNotUsed() throws {
    XCTAssertNil(Trouble.crash(Self.ips("com.example.other"), bundle: "dev.rithik.nokto.native", at: Date())); for d in [Data(), Data("{}".utf8), Data("{}\n{}".utf8), Data("x\ny".utf8), Self.ips().prefix(300)] { XCTAssertNil(Trouble.crash(Data(d), bundle: "dev.rithik.nokto.native", at: Date())) }
    let f = NSTemporaryDirectory() + "nokto-ips-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: f) }; let look = { (d: Date) in Trouble.newest(f, app: "Nokto", bundle: "dev.rithik.nokto.native", since: d) }; XCTAssertNil(look(.distantPast))
    try Self.ips().write(to: URL(fileURLWithPath: f + "/Safari-2026-12-28-1.ips")); XCTAssertNil(look(.distantPast), "a file of another program is not opened"); try Self.ips().write(to: URL(fileURLWithPath: f + "/Nokto-2026-12-28-1.ips")); XCTAssertNotNil(look(.distantPast)); XCTAssertNil(look(Date().addingTimeInterval(60)), "older than asked")
    try FileManager.default.createDirectory(atPath: f + "/Retired", withIntermediateDirectories: true); try FileManager.default.moveItem(atPath: f + "/Nokto-2026-12-28-1.ips", toPath: f + "/Retired/Nokto-2026-12-28-1.ips"); XCTAssertNotNil(look(.distantPast), "macOS moved it")
  }
  func testYourWordsLoseKeysAndYourName() {
    let t = Trouble.clean("  I ran /Users/someone/shop/run.sh and /private/home/me/x with ghp_\(String(repeating: "a", count: 36))\n", home: "/private/home/me", user: "someone"); XCTAssertEqual(t, "I ran ~/shop/run.sh and ~/x with [hidden]")
    XCTAssertEqual(Trouble.clean("a / b", home: "/", user: ""), "a / b"); let f = Trouble.facts("0.6.0"); XCTAssertTrue(f.hasPrefix("Nokto 0.6.0\nmacOS ")); XCTAssertEqual(f.split(separator: "\n").count, 3); XCTAssertFalse(f.contains(Host.current().localizedName ?? "?")); XCTAssertFalse(f.contains(NSUserName()))
  }
  func testTheLinkHoldsExactlyTheText() throws {
    let b = Trouble.text("a & b # c\n+ ü 🏔", facts: "Nokto 1", crash: nil), u = try XCTUnwrap(Trouble.link("It broke? & more", b)), q = try XCTUnwrap(URLComponents(string: u)?.queryItems); XCTAssertTrue(u.hasPrefix("https://github.com/nokto-app/nokto/issues/new?")); XCTAssertEqual(q.map(\.name), ["title", "body"]); XCTAssertEqual(q.map(\.value), ["It broke? & more", b])
    XCTAssertNil(Trouble.link("long", String(repeating: "ü", count: 4000)))
  }
}
