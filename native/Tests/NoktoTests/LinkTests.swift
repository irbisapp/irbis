import XCTest
@testable import NoktoCore

/// What may come in from Chrome, and from whom.
@MainActor final class LinkTests: XCTestCase {
  private let home = NSTemporaryDirectory() + "nokto-link-" + UUID().uuidString; private var chrome: String { home + "/Chrome" }; private var got: [(Item, Data?)] = []
  private lazy var link: Link = { let l = Link(home: home, chrome: chrome, program: "/x/Nokto", source: AppTests.root + "/Resources/chrome"); l.take = { [unowned self] i, p in got.append((i, p)); return nil }; return l }()
  override func setUp() async throws { try FileManager.default.createDirectory(atPath: home + "/Chrome", withIntermediateDirectories: true) }
  override func tearDown() async throws { link.stop(); try? FileManager.default.removeItem(atPath: home) }
  private func ask(_ m: [String: Any]) throws -> Link.Answer { link.answer(try JSONSerialization.data(withJSONObject: m)) }
  private func pair() throws -> String { try link.begin(); return try XCTUnwrap(try ask(["do": "pair", "code": link.code!]).token) }
  private let thing: [String: Any] = ["url": "http://me:pw@localhost:3000/a?b=1", "selector": "#save", "tag": "button", "label": "Save\n now", "text": "Save", "size": [1200, 800], "scroll": 40]

  func testTheIdBelongsToTheKeyInTheExtension() throws {
    let m = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: AppTests.root + "/Resources/chrome/manifest.json"))) as! [String: Any], p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "printf %s \"$0\" | base64 -d | shasum -a 256 | cut -c1-32 | tr 0-9a-f a-p", m["key"] as! String]; p.standardOutput = o; try p.run(); p.waitUntilExit()
    XCTAssertEqual(String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), Link.id + "\n"); XCTAssertEqual(Set(m["permissions"] as! [String]), ["activeTab", "scripting", "nativeMessaging", "storage"]); XCTAssertNil(m["host_permissions"], "it can read no page until you press its button")
  }
  func testACodeWorksOnce() throws {
    try link.begin(); let c = link.code!; let a = try ask(["do": "pair", "code": c.lowercased().replacingOccurrences(of: "-", with: " ")]); XCTAssertTrue(a.ok); XCTAssertTrue(link.paired); XCTAssertNil(link.code); XCTAssertFalse(try ask(["do": "pair", "code": c]).ok)
    XCTAssertTrue(try ask(["do": "hello", "token": a.token!]).ok); XCTAssertFalse(try String(contentsOfFile: home + "/chrome/key", encoding: .utf8).contains(a.token!), "only a fingerprint of the key is kept")
    XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: home + "/chrome/key")[.posixPermissions] as? Int, 0o600)
  }
  func testWrongCodesRunOut() throws { try link.begin(); let c = link.code!; for _ in 0..<5 { XCTAssertFalse(try ask(["do": "pair", "code": "AAAA-AAA0"]).ok) }; XCTAssertFalse(try ask(["do": "pair", "code": c]).ok); XCTAssertFalse(link.paired) }
  func testAnOldCodeStopsWorking() throws { var t = Date(); link.now = { t }; try link.begin(); let c = link.code!; t += Link.lasts + 1; XCTAssertNil(link.code); XCTAssertFalse(try ask(["do": "pair", "code": c]).ok) }
  func testNothingIsTakenWithoutTheKey() throws {
    XCTAssertEqual(try ask(["do": "send", "token": "", "element": thing]).why, "pair"); let k = try pair(); XCTAssertEqual(try ask(["do": "send", "element": thing]).why, "pair"); XCTAssertEqual(try ask(["do": "send", "token": "x", "element": thing]).why, "pair"); XCTAssertTrue(got.isEmpty)
    XCTAssertTrue(try ask(["do": "send", "token": k, "element": thing]).ok); XCTAssertEqual(got.count, 1); link.forget(); XCTAssertEqual(try ask(["do": "send", "token": k, "element": thing]).why, "pair"); XCTAssertEqual(got.count, 1)
  }
  /// A page or a changed extension can name no file, no command and no agent.
  func testOnlyKnownFieldsGetIn() throws {
    let k = try pair(); var e = thing; for f in ["path", "image", "logFile", "log", "command", "cwd", "card", "test", "steps"] { e[f] = "/etc/passwd" }; e["html"] = String(repeating: "x", count: 90_000)
    XCTAssertTrue(try ask(["do": "send", "token": k, "element": e, "image": Data("not a picture".utf8).base64EncodedString()]).ok); let (i, p) = got[0]; XCTAssertNil(p)
    XCTAssertEqual(i.url, "http://localhost:3000/a?b=1", "no password goes along"); XCTAssertEqual(i.label, "<button> Save now on localhost:3000/a"); XCTAssertEqual(i.selector, "#save"); XCTAssertEqual(i.size, [1200, 800]); XCTAssertEqual(i.scroll, 40); XCTAssertEqual(i.html?.count, 1500)
    XCTAssertNil(i.path); XCTAssertNil(i.image); XCTAssertNil(i.logFile); XCTAssertNil(i.log); XCTAssertNil(i.command); XCTAssertNil(i.cwd); XCTAssertNil(i.card); XCTAssertNil(i.test); XCTAssertNil(i.steps)
    for u in ["file:///etc/passwd", "javascript:alert(1)", "chrome://settings", "http://", ""] { e = thing; e["url"] = u; XCTAssertFalse(try ask(["do": "send", "token": k, "element": e]).ok, u) }; XCTAssertFalse(link.answer(Data("[]".utf8)).ok); XCTAssertEqual(got.count, 1)
  }
  func testChromeIsToldAndForgotten() throws {
    try "other".write(toFile: chrome + "/keep", atomically: true, encoding: .utf8); _ = try pair(); let f = chrome + "/NativeMessagingHosts/\(Link.name).json", m = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: f))) as! [String: Any]; XCTAssertEqual(m["allowed_origins"] as? [String], [Link.origin]); XCTAssertEqual(m["path"] as? String, "/x/Nokto")
    XCTAssertTrue(FileManager.default.fileExists(atPath: link.extensionFolder + "/worker.js")); let s = try String(contentsOfFile: home + "/chrome/socket", encoding: .utf8); XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: s)[.posixPermissions] as? Int, 0o600)
    link.forget(); for x in [f, home + "/chrome/key", s] { XCTAssertFalse(FileManager.default.fileExists(atPath: x), x) }; XCTAssertTrue(FileManager.default.fileExists(atPath: chrome + "/keep"))
  }
  func testNoChromeNoFiles() throws { try FileManager.default.removeItem(atPath: chrome); XCTAssertThrowsError(try link.begin()); XCTAssertFalse(FileManager.default.fileExists(atPath: chrome)); XCTAssertFalse(link.paired) }
  /// The program Chrome starts, with Chrome's way of writing a message.
  func testTheProgramChromeStarts() async throws {
    let k = try pair(), app = AppTests.root + "/build/NoktoDriver.app/Contents/MacOS/Nokto", home = home
    func run(_ from: String, _ m: [String: Any]) async throws -> [String: Any]? {
      let d = try JSONSerialization.data(withJSONObject: m); return try await Task.detached { let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: app); p.arguments = [from]; p.environment = ["NOKTO_DATA": home, "NOKTO_SCRIPT": "none", "HOME": home]; p.standardInput = i; p.standardOutput = o; try p.run(); var n = UInt32(d.count); try? i.fileHandleForWriting.write(contentsOf: Data(bytes: &n, count: 4) + d); try? i.fileHandleForWriting.close(); let r = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return r.count > 4 ? try JSONSerialization.jsonObject(with: r.dropFirst(4)) as? [String: Any] : nil }.value
    }
    signal(SIGPIPE, SIG_IGN); let send: [String: Any] = ["do": "send", "token": k, "element": thing, "image": String(repeating: "A", count: 3_000_000)]; var a = try await run(Link.origin, send); XCTAssertEqual(a?["ok"] as? Bool, true); XCTAssertEqual(got.count, 1)
    a = try await run("chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/", send); XCTAssertNil(a, "another extension gets nothing"); link.stop(); a = try await run(Link.origin, send); XCTAssertEqual(a?["why"] as? String, "closed"); XCTAssertEqual(got.count, 1)
  }
}
