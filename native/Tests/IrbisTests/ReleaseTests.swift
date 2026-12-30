import XCTest
@testable import IrbisCore

/// The app you use must not contain the test driver.
final class ReleaseTests: XCTestCase {
  /// Long words only: Swift stores text of 15 letters or fewer inside the code, where a search cannot see it.
  static let marks = ["_TtC5Irbis6Script", "_TtC9IrbisCore4Fake", "CGWindowListCreateImage", "the command did not end", "deepseek/deepseek-test"]
  private func app(_ n: String) -> String { AppTests.root + "/build/\(n).app/Contents/MacOS/Irbis" }
  /// The test build is searched too. If the words were not found there, this search would prove nothing.
  func testTheDriverIsNotInTheApp() throws {
    let real = try Data(contentsOf: URL(fileURLWithPath: app("Irbis"))), test = try Data(contentsOf: URL(fileURLWithPath: app("IrbisDriver")))
    for m in Self.marks { XCTAssertNotNil(test.range(of: Data(m.utf8)), "the check itself is broken for \(m)") }; for m in Self.marks { XCTAssertNil(real.range(of: Data(m.utf8)), "\(m) is in the app") }
  }
  /// The scripted agent answers to its variable in the test build, and to nothing in the app.
  func testTheAppIgnoresTheScriptedAgent() throws {
    let h = NSTemporaryDirectory() + "irbis-release-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: h, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: h) }
    func tools(_ n: String) throws -> String { let d = h + "/" + n, p = Process(); p.executableURL = URL(fileURLWithPath: app(n)); p.environment = ["HOME": h, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin", "USER": NSUserName(), "NOKTO_DATA": d, "NOKTO_PROJECT": h, "NOKTO_FAKE_AGENT": h + "/agent.mjs", "NOKTO_OPAQUE": "1"]; try p.run(); defer { p.terminate(); p.waitUntilExit() }; let end = Date().addingTimeInterval(15); while p.isRunning, Date() < end { if let t = Disk.read(d + "/tools.json") { return t }; Thread.sleep(forTimeInterval: 0.05) }; throw Problem("\(n) never looked for agents") }
    let real = try tools("Irbis"), test = try tools("IrbisDriver"); XCTAssertTrue(real.contains("\"claude\""), real); XCTAssertFalse(real.contains("fake"), real); XCTAssertTrue(test.contains("\"fake\""), test)
  }
  /// Crashes on purpose, only when the test below asks for it.
  func testCrashOnPurpose() { if ProcessInfo.processInfo.environment["NOKTO_CRASH"] != nil { let none: [Int] = []; print(none[Int(getpid())]) } }
  func testACrashIsShownAndCounted() throws {
    let logs = NSTemporaryDirectory() + "irbis-crash-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: logs, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: logs) }
    var env = ProcessInfo.processInfo.environment; env["NOKTO_CRASH"] = "1"; env["L"] = logs; env["X"] = Bundle.main.executablePath!; env["B"] = Bundle(for: ReleaseTests.self).bundlePath; let r = try Exec.run("/bin/sh", [AppTests.root + "/test.sh", "--one", "ReleaseTests/testCrashOnPurpose"], cwd: AppTests.root, env: env), out = String(decoding: r.out, as: UTF8.self)
    XCTAssertTrue(out.contains("CRASH (signal 5, Trace/BPT trap"), out); XCTAssertTrue(out.contains("Index out of range"), out); XCTAssertFalse(out.contains("pass ReleaseTests"))
  }
  func testTheAppHasItsIconAndWordmark() throws {
    let b = try XCTUnwrap(Bundle(path: AppTests.root + "/build/Irbis.app")); XCTAssertEqual(b.infoDictionary?["CFBundleIconFile"] as? String, "AppIcon"); XCTAssertEqual(b.infoDictionary?["CFBundleIconName"] as? String, "AppIcon")
    for f in ["AppIcon.icns", "Assets.car", "brand/wordmark.svg", "brand/Inter-LICENSE.txt"] { XCTAssertTrue(FileManager.default.fileExists(atPath: b.resourcePath! + "/" + f), f) }
  }
  /// The real app is started with a script that would write a file, run a shell command, take a picture and quit.
  func testTheAppIgnoresAScript() throws {
    let h = NSTemporaryDirectory() + "irbis-release-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: h, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: h) }
    try #"["write","\#(h)/wrote","x"]"# .appending("\n[\"shell\",\"touch \(h)/ran\"]\n[\"seen\",\"\(h)/seen.png\"]\n[\"quit\"]\n").write(toFile: h + "/steps", atomically: true, encoding: .utf8)
    func go(_ n: String) throws -> Bool { let p = Process(); p.executableURL = URL(fileURLWithPath: app(n)); p.environment = ["HOME": h, "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin", "USER": NSUserName(), "NOKTO_DATA": h + "/data-" + n, "NOKTO_PROJECT": h, "NOKTO_SCRIPT": h + "/steps", "NOKTO_OUT": h + "/out"]; try p.run(); let end = Date().addingTimeInterval(4); while p.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.05) }; let on = p.isRunning; if on { p.terminate(); p.waitUntilExit() }; return on }
    let made = { ["wrote", "ran", "seen.png", "out"].filter { fm.fileExists(atPath: h + "/" + $0) } }
    XCTAssertTrue(try go("Irbis"), "the app stays open"); XCTAssertEqual(made(), []); XCTAssertFalse(try go("IrbisDriver")); XCTAssertEqual(made(), ["wrote", "ran", "seen.png", "out"], "the script itself works")
  }
}
