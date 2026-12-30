import XCTest
@testable import IrbisCore

/// The app was called Nokto until 2026-12-29. What people saved then goes on working.
final class RenameTests: GitCase {
  func testTheOwnColorsKeepTheirPlace() throws {
    let h = try tempFolder(["settings.json": #"{"colors":"Nokto","see":40}"#]); defer { try? FileManager.default.removeItem(atPath: h) }; let s = Store(h).settings; XCTAssertEqual(s.colors, "Irbis"); XCTAssertEqual(s.see, 40); XCTAssertNotNil(Theme.all.first { $0.0 == s.colors })
  }
  func testTheSkillGetsTheNewName() throws {
    let old = "---\nname: nokto\n---\n<!-- Written by Nokto. Turn it off in Nokto: Settings, Agents. -->\n", d = try tempFolder(["claude/skills/nokto/SKILL.md": old, "agents/skills/nokto/SKILL.md": "my own"]); defer { try? FileManager.default.removeItem(atPath: d) }
    let g = Guide(claude: d + "/claude", agents: d + "/agents"); XCTAssertTrue(g.on); g.renew(); XCTAssertFalse(Disk.exists(d + "/claude/skills/nokto")); XCTAssertEqual(Disk.read(d + "/claude/skills/irbis/SKILL.md"), Guide.text); XCTAssertEqual(Disk.read(d + "/agents/skills/nokto/SKILL.md"), "my own", "a file of yours stays")
    try g.remove(); XCTAssertFalse(g.on); g.renew(); XCTAssertFalse(g.on, "off stays off")
  }
  @MainActor func testChromeKeepsItsFolder() throws {
    let h = try tempFolder(["chrome/Nokto for Chrome/worker.js": "old"]); defer { try? FileManager.default.removeItem(atPath: h) }
    XCTAssertEqual(Link(home: h, chrome: nil, program: "", source: "").extensionFolder, h + "/chrome/Nokto for Chrome"); XCTAssertEqual(Link(home: h + "/new", chrome: nil, program: "", source: "").extensionFolder, h + "/new/chrome/Irbis for Chrome")
  }
  /// The command has one name. Terminals that were open during the update still carry the earlier variables, and it understands them.
  func testTheCommandHasOneName() throws { let bin = (#filePath as NSString).deletingLastPathComponent + "/../../Resources/bin/"; XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: bin), ["irbis"]); XCTAssertTrue(FileManager.default.isExecutableFile(atPath: bin + "irbis")); XCTAssertTrue(try String(contentsOfFile: bin + "irbis", encoding: .utf8).contains("$IRBIS_TERMINAL$NOKTO_TERMINAL")) }
}
