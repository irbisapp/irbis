import CryptoKit
import ImageIO
import XCTest
@testable import NoktoCore

/// The phone's way in, attacked from every side. A scripted `tailscale` stands in, and requests are sent byte by byte.
@MainActor final class PhoneTests: XCTestCase {
  private var dir = "", home = "", ts = "", fake = "", m: Manager!, p: Phone!, clock = Date(), sent: [URLRequest] = []
  private let host = "nokto-mac.tail1234.ts.net", login = "me@example.com"; private var origin: String { "https://" + host }
  override func tearDown() async throws { p?.quit(); m?.shutdown() }

  private func open(_ files: [String: String] = ManagerTests.buggy, on: Bool = true) async throws {
    fake = try tempFolder(); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(files); ts = try tempFolder()
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["NOKTO_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "NOKTO_FAKE_NODE": node, "NOKTO_FAKE_DIR": fake, "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }
    let s = Store(home + "/data"); s.settings.projects = [dir]; s.tools = [Fake(script: "").detect()]; m = Manager(s)
    try status(); try #"""
    #!/bin/sh
    D=$(dirname "$0"); echo "$@" >> "$D/calls"
    case "$1 $2" in
    "status --json") cat "$D/status.json";;
    "serve status") if [ -f "$D/on" ]; then cat "$D/on"; elif [ -f "$D/serve.json" ]; then cat "$D/serve.json"; else echo '{}'; fi;;
    serve*) [ -f "$D/refuse" ] && { echo "Serve is not enabled on your tailnet."; exit 1; }
      trap 'rm -f "$D/on"; exit 0' INT TERM; P=${2#--https=}; echo "{\"Foreground\":{\"x\":{\"TCP\":{\"$P\":{\"HTTPS\":true}}$(cat "$D/more" 2>/dev/null)}}}" > "$D/on"; while :; do sleep 0.05; done;;
    esac
    """#.write(toFile: ts + "/tailscale", atomically: true, encoding: .utf8); chmod(ts + "/tailscale", 0o755)
    p = Phone(m, web: repo + "/native/Resources", version: "9.9", tail: Tailscale(ts + "/tailscale")); clock = Date(); p.now = { [unowned self] in clock }; p.post = { [unowned self] r in sent.append(r); return 201 }
    if on { p.turnOn(); try await until { self.p.phase == .consent }; XCTAssertFalse(calls.contains("--https"), "nothing in Tailscale changes before a yes"); p.agree(); try await until { self.p.phase == .on } }
  }
  private func status(_ change: [String: Any] = [:], me: [String: Any] = [:]) throws {
    let o: [String: Any] = ["BackendState": "Running", "CertDomains": [host], "Self": ["DNSName": host + ".", "UserID": 7, "HostName": "nokto-mac"].merging(me) { $1 }, "User": ["7": ["LoginName": login]]].merging(change) { $1 }; try JSONSerialization.data(withJSONObject: o).write(to: URL(fileURLWithPath: ts + "/status.json"))
  }
  private var calls: String { Disk.read(ts + "/calls") ?? "" }
  private func until(_ what: String = "", line: UInt = #line, _ f: () -> Bool) async throws { let end = Date().addingTimeInterval(20); while Date() < end { if f() { return }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("too late \(what) \(p.map { "\($0.phase)" } ?? "")", line: line); throw Problem("late") }

  // ---- a phone made of plain bytes ----

  struct Got { var code = 0, head = "", body = Data(); var o: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }; var why: String { o["why"] as? String ?? "" }; var text: String { String(decoding: body, as: UTF8.self) }
    var cookie: String? { head.components(separatedBy: "__Host-nokto=").dropFirst().first?.components(separatedBy: ";").first } }
  nonisolated private static func wire(_ port: UInt16, _ d: Data, wait: Double = 10) -> Data? {
    let s = socket(AF_INET, SOCK_STREAM, 0); defer { close(s) }; var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1"); var one: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }) == 0 else { return nil }; d.withUnsafeBytes { b in var n = 0; while n < b.count { let w = write(s, b.baseAddress! + n, b.count - n); if w <= 0 { break }; n += w } }
    var out = Data(), buf = [UInt8](repeating: 0, count: 65536); let end = Date().addingTimeInterval(wait); while Date() < end { var f = pollfd(fd: s, events: Int16(POLLIN), revents: 0); if poll(&f, 1, 100) <= 0 { continue }; let n = Darwin.read(s, &buf, buf.count); if n <= 0 { break }; out += buf[..<n] }; return out
  }
  private func raw(_ method: String, _ path: String, _ h: [(String, String)], _ body: Data = Data(), port: UInt16? = nil, wait: Double = 10) async -> Got? {
    let head = "\(method) \(path) HTTP/1.1\r\n" + h.map { "\($0): \($1)\r\n" }.joined() + "\r\n", at = port ?? p.listening ?? 1; guard let d = await Task.detached(operation: { Self.wire(at, Data(head.utf8) + body, wait: wait) }).value else { return nil }
    guard let r = d.range(of: Data("\r\n\r\n".utf8)) else { return Got() }; let t = String(decoding: d[..<r.lowerBound], as: UTF8.self); return Got(code: Int(t.dropFirst(9).prefix(3)) ?? 0, head: t, body: d[r.upperBound...])
  }
  private func ask(_ path: String, _ body: [String: Any]? = nil, cookie: String? = nil, change: [String: String?] = [:], wait: Double = 10) async throws -> Got {
    var h: [String: String?] = ["Host": host, "Tailscale-User-Login": login, "User-Agent": "Mozilla/5.0 (iPhone)"]; var d = Data(); if let body { d = try JSONSerialization.data(withJSONObject: body); h["Origin"] = origin; h["Content-Type"] = "application/json"; h["Content-Length"] = "\(d.count)" }; if let cookie { h["Cookie"] = "__Host-nokto=\(cookie)" }; h.merge(change) { $1 }
    let r = await raw(body == nil ? "GET" : "POST", path, h.compactMap { k, v in v.map { (k, $0) } }, d, wait: wait); return try XCTUnwrap(r, "nobody listens")
  }
  private func once(_ o: [String: Any] = [:]) -> [String: Any] { ["n": UUID().uuidString, "at": clock.timeIntervalSince1970].merging(o) { $1 } }
  private func act(_ what: String, _ c: String, _ o: [String: Any] = [:]) async throws -> Got { try await ask("/api/act", once(["do": what].merging(o) { $1 }), cookie: c) }
  /// Scan, Home Screen, yes on the Mac.
  private func pair(confirm: Bool = true) async throws -> String {
    if p.pairing == nil { p.newCode() }; let h = try await ask("/api/pair", ["code": try XCTUnwrap(p.pairing?.code)]); XCTAssertEqual(h.code, 200, h.why); let j = try await ask("/api/join", ["hand": h.o["hand"] ?? ""]); XCTAssertEqual(j.code, 200, j.why); if confirm { p.confirm(try XCTUnwrap(p.devices.last?.id)) }; return try XCTUnwrap(j.cookie)
  }
  /// An iPhone's passkey, in software.
  final class Face { let key = P256.Signing.PrivateKey(), id = Data.random(20).url64
    func auth(_ host: String, _ flags: UInt8 = 0x1D) -> Data { Data(SHA256.hash(data: Data(host.utf8))) + [flags, 0, 0, 0, 0] }
    func client(_ type: String, _ c: String, _ origin: String) -> Data { Data(#"{"type":"\#(type)","challenge":"\#(c)","origin":"\#(origin)","crossOrigin":false}"#.utf8) }
    func sign(_ c: String, _ host: String, origin: String? = nil, type: String = "webauthn.get", flags: UInt8 = 0x1D) -> [String: Any] { let a = auth(host, flags), d = client(type, c, origin ?? "https://" + host), s = try! key.signature(for: a + Data(SHA256.hash(data: d))); return ["challenge": c, "signed": ["id": id, "client": d.url64, "auth": a.url64, "sig": s.derRepresentation.url64]] } }
  private func face(_ c: String) async throws -> Face {
    let f = Face(), r = try await ask("/api/passkey", once(), cookie: c); XCTAssertEqual(r.code, 200, r.why); let ch = try XCTUnwrap(r.o["challenge"] as? String)
    let d = try await ask("/api/passkey/done", ["challenge": ch, "id": f.id, "spki": f.key.publicKey.derRepresentation.url64, "client": f.client("webauthn.create", ch, origin).url64, "auth": f.auth(host).url64], cookie: c); XCTAssertEqual(d.code, 200, d.why); return f
  }
  private func agent(_ r: String) async throws -> String { try await m.start(project: dir, request: r, items: [], model: Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1")).id }
  private func state(_ id: String, _ s: Card.State, line: UInt = #line) async throws { try await until("\(s) but \(String(describing: m.card(id)?.state)) \(m.card(id)?.failure?.message ?? "")", line: line) { m.card(id)?.state == s } }

  // ---- off, on, and off again ----

  func testOffMeansNothingRunsAndOnListensOnlyHere() async throws {
    try await open(on: false); p.start(); try await Task.sleep(nanoseconds: 200_000_000); XCTAssertEqual(p.phase, .off); XCTAssertNil(p.listening); XCTAssertEqual(calls, "", "off asks Tailscale nothing"); XCTAssertFalse(Disk.exists(home + "/data/phone"))
    p.turnOn(); try await until { self.p.phase == .consent }; XCTAssertNil(p.listening); p.agree(); try await until { self.p.phase == .on }; let port = try XCTUnwrap(p.listening); XCTAssertTrue(calls.contains("serve --https=443 http://127.0.0.1:\(port)")); XCTAssertFalse(calls.contains("funnel")); XCTAssertFalse(calls.contains("--bg"))
    let me = try Exec.run("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(getpid())", "-iTCP", "-sTCP:LISTEN"], cwd: "/", env: [:], timeout: 20), t = String(decoding: me.out, as: UTF8.self); XCTAssertTrue(t.contains("127.0.0.1:\(port)")); XCTAssertFalse(t.contains("*:\(port)")); XCTAssertFalse(t.contains("[::"))
    p.turnOff(); XCTAssertNil(p.listening); let none = await raw("GET", "/", [("Host", host)], port: port); XCTAssertNil(none, "nobody listens any more"); try await until { !Disk.exists(self.ts + "/on") }; XCTAssertFalse(m.store.settings.phone); XCTAssertFalse(m.store.settings.phoneAgreed, "the next time it asks again")
    let left = String(decoding: try Exec.run("/bin/ps", ["axo", "command"], cwd: "/", env: [:], timeout: 10).out, as: UTF8.self); XCTAssertFalse(left.contains(ts + "/tailscale serve"))
  }
  func testWhatTailscaleHasToBe() async throws {
    try await open(on: false); let r = { (o: [String: Any], me: [String: Any]) throws -> Tailscale.State in try self.status(o, me: me); return Tailscale(self.ts + "/tailscale").look().state }
    XCTAssertEqual(try r([:], [:]), .ready); XCTAssertEqual(try r(["BackendState": "Stopped"], [:]), .off); XCTAssertEqual(try r(["BackendState": "NeedsLogin"], [:]), .signedOut); XCTAssertEqual(try r(["CertDomains": [String]()], [:]), .noHttps); XCTAssertEqual(try r(["User": ["7": ["LoginName": "tagged-devices"]]], [:]), .noUser); XCTAssertEqual(Tailscale("/nonexistent").look().state, .off)
  }
  func testAnAddressOnTheOpenInternetIsRefused() async throws {
    try await open(on: false); try ",\"AllowFunnel\":{\"nokto-mac.tail1234.ts.net:443\":true}".write(toFile: ts + "/more", atomically: true, encoding: .utf8); p.turnOn(); try await until { self.p.phase == .consent }; p.agree(); try await until { if case .failed(let w) = self.p.phase { return w.contains("Funnel") }; return false }; XCTAssertNil(p.listening); try await until { !Disk.exists(self.ts + "/on") }
  }
  func testAPortThatIsYoursIsLeftAlone() async throws {
    try await open(on: false); try #"{"TCP":{"443":{"HTTPS":true}},"AllowFunnel":{"x:8443":true}}"#.write(toFile: ts + "/serve.json", atomically: true, encoding: .utf8); p.turnOn(); try await until { self.p.phase == .consent }; p.agree(); try await until { self.p.phase == .on }; XCTAssertEqual(p.port, 10443); XCTAssertEqual(p.address, host + ":10443")
  }
  /// What a crash left is ended at the next start. What another open Nokto serves is not.
  func testOnlyTheLeftoversOfACrashAreEnded() async throws {
    try await open(); let t = Tailscale(ts + "/tailscale"), n = home + "/note"; t.note = n
    let r = try Exec.run("/bin/sh", ["-c", "sleep 62 >/dev/null 2>&1 & echo $!"], cwd: "/", env: ["PATH": "/usr/bin:/bin"], timeout: 10), lost = try XCTUnwrap(pid_t(String(decoding: r.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))), start = try XCTUnwrap(Procs.table().first { $0.pid == lost }?.start)
    try "\(lost) \(start - 1)".write(toFile: n, atomically: true, encoding: .utf8); t.sweep(); XCTAssertEqual(kill(lost, 0), 0, "another program that got the same number")
    try "\(lost) \(start)".write(toFile: n, atomically: true, encoding: .utf8); t.sweep(); try await until { kill(lost, 0) != 0 }; XCTAssertFalse(Disk.exists(n))
    let mine = home + "/data/phone/serve", w = try XCTUnwrap(Disk.read(mine)); try w.write(toFile: n, atomically: true, encoding: .utf8); t.sweep(); try await Task.sleep(nanoseconds: 200_000_000); XCTAssertTrue(Disk.exists(ts + "/on"), "its Nokto still runs"); XCTAssertEqual(p.phase, .on); p.quit(); XCTAssertFalse(Disk.exists(mine))
  }
  func testARefusalOfTailscaleIsShown() async throws { try await open(on: false); try "".write(toFile: ts + "/refuse", atomically: true, encoding: .utf8); p.turnOn(); try await until { self.p.phase == .consent }; p.agree(); try await until { if case .failed(let w) = self.p.phase { return w.contains("not enabled") }; return false }; XCTAssertNil(p.listening) }

  // ---- who may ask ----

  func testStrangersAreRefused() async throws {
    try await open(); let c = try await pair(); var r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 200)
    r = try await ask("/api/hello"); XCTAssertEqual(r.code, 401, "not paired"); r = try await ask("/api/hello", cookie: "x" + c.dropFirst()); XCTAssertEqual(r.code, 401)
    for h in ["evil.example", "127.0.0.1", "localhost", host + ":8443", host + ".evil.example"] { r = try await ask("/api/hello", cookie: c, change: ["Host": h]); XCTAssertEqual(r.code, 421, h) }; r = try await ask("/api/hello", cookie: c, change: ["Host": nil]); XCTAssertEqual(r.code, 421)
    for l in ["other@example.com", "", nil] as [String?] { r = try await ask("/api/hello", cookie: c, change: ["Tailscale-User-Login": l]); XCTAssertEqual(r.code, 403, "\(l ?? "none"): someone else, or from the internet") }
    for o in ["https://evil.example", "http://" + host, "null", origin + ":8443"] { r = try await ask("/api/act", once(["do": "stop"]), cookie: c, change: ["Origin": o]); XCTAssertEqual(r.code, 403, o); r = try await ask("/api/hello", cookie: c, change: ["Origin": o]); XCTAssertEqual(r.code, 403, o) }
    r = try await ask("/api/act", once(["do": "stop"]), cookie: c, change: ["Origin": nil]); XCTAssertEqual(r.code, 403, "a post without an origin"); r = try await ask("/api/act", once(["do": "stop"]), cookie: c, change: ["Content-Type": "text/plain"]); XCTAssertEqual(r.code, 400, "what a form of another page could send")
    r = try await ask("/api/hello", cookie: c, change: ["Sec-Fetch-Site": "cross-site", "Sec-Fetch-Mode": "cors"]); XCTAssertEqual(r.code, 403); r = try await ask("/", change: ["Sec-Fetch-Site": "cross-site", "Sec-Fetch-Mode": "navigate"]); XCTAssertEqual(r.code, 200, "a link may open the page")
    for x in ["/../../etc/passwd", "/%2e%2e/%2e%2e/etc/passwd", "/phone/../../build.sh", "/.git/config", "/api/files", "/api/shell", "/icons/x"] { r = try await ask(x, cookie: c); XCTAssertEqual(r.code, 404, x) }
    let d = await raw("GET", "/api/hello", [("Host", host), ("Host", "evil"), ("Tailscale-User-Login", login)]); XCTAssertEqual(d?.code, 400, "two hosts"); let big = await raw("POST", "/api/act", [("Host", host), ("Content-Length", "99999999999")]); XCTAssertEqual(big?.code, 413); let odd = await raw("POST", "/api/act", [("Host", host), ("Transfer-Encoding", "chunked")]); XCTAssertEqual(odd?.code, 411); let junk = await raw("nonsense", "x", []); XCTAssertEqual(junk?.code, 400)
  }
  func testThePageCannotRunWhatAnAgentWrites() async throws {
    try await open(); let r = try await ask("/"); XCTAssertEqual(r.code, 200); XCTAssertTrue(r.head.contains("Content-Security-Policy: default-src 'none'; script-src 'self'")); XCTAssertTrue(r.head.contains("require-trusted-types-for 'script'")); XCTAssertTrue(r.head.contains("frame-ancestors 'none'")); XCTAssertTrue(r.head.contains("nosniff")); XCTAssertFalse(r.head.contains("Access-Control")); XCTAssertFalse(r.text.contains("<script>")); XCTAssertFalse(r.text.contains("onclick="))
    let js = try await ask("/app.js"); for bad in ["innerHTML =", "outerHTML", "insertAdjacentHTML", "document.write", "eval(", "new Function"] { XCTAssertFalse(js.text.contains(bad), bad) }; XCTAssertFalse(js.text.contains("http://")); XCTAssertEqual(js.text.components(separatedBy: "https://").count, 1, "nothing from anywhere else")
    let c = try await pair(), id = try await agent(#"<img src=x onerror=alert(1)> [say </script><script>alert(2)</script>]"#); try await state(id, .done); let l = try await ask("/api/live?card=" + id, cookie: c, wait: 2); XCTAssertTrue(l.head.contains("text/event-stream")); XCTAssertTrue(l.text.contains("onerror=alert(1)"), "it arrives as it is, as data")
  }

  // ---- pairing ----

  func testACodeWorksOnceAndNotForLong() async throws {
    try await open(); let code = try XCTUnwrap(p.pairing?.code); XCTAssertEqual(p.pairAddress, origin + "/#p=" + code); var r = try await ask("/api/pair", ["code": code.lowercased()]); XCTAssertEqual(r.code, 200); let hand = try XCTUnwrap(r.o["hand"] as? String)
    r = try await ask("/api/pair", ["code": code]); XCTAssertEqual(r.code, 410, "used"); r = try await ask("/api/join", ["hand": "x" + hand.dropFirst()]); XCTAssertEqual(r.code, 410); r = try await ask("/api/join", ["hand": hand]); XCTAssertEqual(r.code, 200); XCTAssertTrue(r.head.contains("Secure; HttpOnly; SameSite=Strict")); let c = try XCTUnwrap(r.cookie)
    r = try await ask("/api/join", ["hand": hand]); XCTAssertEqual(r.code, 410, "used"); r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 401, "the Mac has not said yes"); XCTAssertEqual(r.o["number"] as? Int, p.devices[0].number); p.confirm(p.devices[0].id); r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 200)
    p.newCode(); let old = try XCTUnwrap(p.pairing?.code); clock += Phone.lasts + 1; XCTAssertNil(p.pairing); r = try await ask("/api/pair", ["code": old]); XCTAssertEqual(r.code, 410, "too late")
    p.newCode(); r = try await ask("/api/pair", ["code": p.pairing!.code]); clock += Phone.handLasts + 1; r = try await ask("/api/join", ["hand": r.o["hand"]!]); XCTAssertEqual(r.code, 410, "too late for the Home Screen")
    let f = try XCTUnwrap(Disk.read(home + "/data/phone/phones.json")); XCTAssertFalse(f.contains(c), "only a hash of the key is saved"); XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: home + "/data/phone/phones.json")[.posixPermissions] as? NSNumber)?.intValue, 0o600)
  }
  func testTooManyTries() async throws {
    try await open(); let code = p.pairing!.code; for n in 1...5 { let r = try await ask("/api/pair", ["code": "AAAA-AAA\(n)"]); XCTAssertEqual(r.code, n < 5 ? 403 : 429) }; var r = try await ask("/api/pair", ["code": code]); XCTAssertEqual(r.code, 410, "the right code is dead too"); for _ in 0..<10 { r = try await ask("/api/join", ["hand": "nope"]) }; XCTAssertEqual(r.code, 429); p.newCode(); r = try await ask("/api/pair", ["code": p.pairing!.code]); XCTAssertEqual(r.code, 200)
  }
  func testARemovedPhoneIsOutAtOnce() async throws {
    try await open(); let c = try await pair(), f = try await face(c), id = try await agent("Do it [ask npm install x]"); try await state(id, .needsMe); let q = mark(id), s = try await ask("/api/ask", once(["do": "allow", "card": id, "ask": q]), cookie: c); XCTAssertEqual(s.code, 200, s.why)
    async let live = ask("/api/live", cookie: c, wait: 8); try await until { self.p.watching == 1 }; let t = Date(); p.remove(p.devices[0].id); let l = try await live; XCTAssertLessThan(Date().timeIntervalSince(t), 2, "its open line closes"); XCTAssertTrue(l.text.contains("event: gone"))
    for r in [try await ask("/api/hello", cookie: c), try await ask("/api/do", f.sign(s.o["challenge"] as! String, host), cookie: c), try await act("deny", c, ["card": id, "ask": q])] { XCTAssertEqual(r.code, 401) }; XCTAssertEqual(m.card(id)?.state, .needsMe); XCTAssertEqual(p.devices, [])
  }

  // ---- acting ----

  func testAllowNeedsFaceIdOnceForExactlyThis() async throws {
    try await open(); let c = try await pair(); var id = try await agent("Do it [ask npm install left-pad]"); try await state(id, .needsMe); var q = mark(id), want = once(["do": "allow", "card": id, "ask": q])
    var r = try await ask("/api/ask", want, cookie: c); XCTAssertEqual(r.o["passkey"] as? Bool, true, "no Face ID yet"); let f = try await face(c); r = try await ask("/api/passkey", once(), cookie: c); XCTAssertEqual(r.code, 409, "a phone cannot add a second one")
    for a in ["allow", "always", "once", "keep", "start"] { r = try await act(a, c, ["card": id, "ask": q]); XCTAssertEqual(r.code, 400, "\(a) has no way around Face ID") }; XCTAssertEqual(m.card(id)?.state, .needsMe)
    let seal = { () async throws -> String in let r = try await self.ask("/api/ask", self.once(["do": "allow", "card": id, "ask": q]), cookie: c); return try XCTUnwrap(r.o["challenge"] as? String, r.why) }
    // Every wrong signature is refused, and uses the question up.
    let other = Face(); let lies: [(String) -> [String: Any]] = [{ other.sign($0, self.host) }, { f.sign($0, "evil.example") }, { f.sign($0, self.host, origin: "https://evil.example") }, { f.sign($0, self.host, flags: 0x01) }, { f.sign($0, self.host, type: "webauthn.create") }]
    for (n, bad) in lies.enumerated() { let s = try await seal(); r = try await ask("/api/do", bad(s), cookie: c); XCTAssertEqual(r.code, 403, "\(n)"); r = try await ask("/api/do", f.sign(s, host), cookie: c); XCTAssertEqual(r.code, 410, "used up") }
    var s = try await seal(); var mix = f.sign(s, host); mix["challenge"] = try await seal(); r = try await ask("/api/do", mix, cookie: c); XCTAssertEqual(r.code, 403, "signed for something else"); s = try await seal(); clock += Phone.sealLasts + 1; r = try await ask("/api/do", f.sign(s, host), cookie: c); XCTAssertEqual(r.code, 410, "too late"); XCTAssertEqual(m.card(id)?.state, .needsMe)
    want = once(["do": "allow", "card": id, "ask": q]); r = try await ask("/api/ask", want, cookie: c); XCTAssertEqual(r.code, 200); r = try await ask("/api/ask", want, cookie: c); XCTAssertEqual(r.code, 409, "sent twice"); want["n"] = UUID().uuidString; want["at"] = clock.timeIntervalSince1970 - 400; r = try await ask("/api/ask", want, cookie: c); XCTAssertEqual(r.code, 410, "too old")
    s = try await seal(); let go = f.sign(s, host); r = try await ask("/api/do", go, cookie: c); XCTAssertEqual(r.code, 200, r.why); r = try await ask("/api/do", go, cookie: c); XCTAssertEqual(r.code, 410, "once"); try await state(id, .done); XCTAssertEqual(Disk.read(m.store.folder(id) + "/change.diff")?.contains("npm install left-pad"), true, "it ran"); XCTAssertEqual(m.agents[id]?.own.allow, [], "never always")
    // Answered on the Mac while the phone was looking.
    id = try await agent("Do it [ask npm install b]"); try await state(id, .needsMe); q = mark(id); s = try await seal(); m.decide(id, m.card(id)!.ask!.id, .deny); r = try await ask("/api/do", f.sign(s, host), cookie: c); XCTAssertEqual(r.code, 409); XCTAssertEqual(r.o["answered"] as? String, "mac"); XCTAssertEqual(r.why, "It was denied."); XCTAssertNotNil(r.o["when"]); r = try await act("deny", c, ["card": id, "ask": q]); XCTAssertEqual(r.o["answered"] as? String, "mac")
    id = try await agent("Do it [ask npm install c]"); try await state(id, .needsMe); r = try await act("deny", c, ["card": id, "ask": mark(id)]); XCTAssertEqual(r.code, 200, r.why); try await state(id, .done); XCTAssertTrue(m.card(id)!.summary!.contains("denied"))
    // The next run counts its questions from 1 again. A yes to the old one is no yes to the new one.
    id = try await agent("Do it [ask npm install d]"); try await state(id, .needsMe); q = mark(id); s = try await seal(); await m.stop(id); try m.redirect(id, "Now [ask npm publish]"); try await state(id, .needsMe); XCTAssertEqual(m.card(id)!.ask!.id, "p1"); r = try await ask("/api/do", f.sign(s, host), cookie: c); XCTAssertEqual(r.code, 409); XCTAssertEqual(m.card(id)?.state, .needsMe)
  }
  func testKeepTossUndoAndStop() async throws {
    try await open(); let c = try await pair(), f = try await face(c); var id = try await agent("Add [write a.txt one]"); try await state(id, .done); let look = { () async throws -> [String: Any] in try await self.card(id, c) }
    let seen = try await look(), v = try XCTUnwrap(seen["stamp"] as? String); m.store.flush(); let d = try await ask("/api/diff?id=" + id, cookie: c); XCTAssertEqual(d.o["stamp"] as? String, v); XCTAssertEqual(((d.o["files"] as? [[String: Any]])?.first)?["path"] as? String, "a.txt")
    var r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": v]), cookie: c); let s = r.o["challenge"] as! String; try m.redirect(id, "More [write a.txt two]"); try await state(id, .done); r = try await ask("/api/do", f.sign(s, host), cookie: c); XCTAssertEqual(r.code, 409, "the result is a new one"); XCTAssertNil(Disk.read(dir + "/a.txt")); r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": v]), cookie: c); XCTAssertEqual(r.code, 409)
    r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": try await look()["stamp"]!]), cookie: c); r = try await ask("/api/do", f.sign(r.o["challenge"] as! String, host), cookie: c); XCTAssertEqual(r.code, 200, r.why); XCTAssertEqual(Disk.read(dir + "/a.txt"), "two\n"); r = try await act("toss", c, ["card": id]); XCTAssertEqual(r.code, 409)
    r = try await act("undo", c, ["card": id]); XCTAssertEqual(r.code, 200); XCTAssertNil(Disk.read(dir + "/a.txt")); r = try await act("undo", c, ["card": id]); XCTAssertEqual(r.code, 409); r = try await act("toss", c, ["card": id]); XCTAssertEqual(r.code, 200); XCTAssertEqual(m.card(id)?.state, .tossed)
    id = try await agent("Wait [sleep 20000]"); try await until { self.m.agents[id]?.run != nil }; r = try await act("stop", c, ["card": id]); XCTAssertEqual(r.code, 200); XCTAssertEqual(m.card(id)?.failure?.kind, .stopped); r = try await act("stop", c, ["card": id]); XCTAssertEqual(r.code, 409)
  }
  private func mark(_ id: String) -> String { m.agents[id].flatMap { a in a.card.ask.map { m.mark(a, $0) } } ?? "none" }
  private func card(_ id: String, _ c: String) async throws -> [String: Any] { m.store.flush(); let l = try await ask("/api/live?card=" + id, cookie: c, wait: 1.2), t = l.text.components(separatedBy: "event: card\ndata: ").last?.components(separatedBy: "\n\n").first ?? ""; return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any]) }
  private func chat(_ id: String, _ c: String) async throws -> [String] { (try await card(id, c)["chat"] as? [[String: Any]] ?? []).map { "\($0["k"]!) \($0["mail"] ?? "-"): \($0["t"]!)" } }

  // ---- talking ----

  func testWhatOnlyTheMacMayAllow() async throws {
    try await open(["notes.txt": "keep me\n"]); let c = try await pair(), f = try await face(c)
    for cmd in ["rm -rf build", "sudo ls", "cat config/.env.local"] {
      let id = try await agent("Do it [ask \(cmd)]"); try await state(id, .needsMe); let r = try await ask("/api/ask", once(["do": "allow", "card": id, "ask": mark(id)]), cookie: c); XCTAssertEqual(r.code, 403, cmd); XCTAssertNotNil(r.o["mac"], cmd); XCTAssertEqual(m.card(id)?.state, .needsMe); let d = try await act("deny", c, ["card": id, "ask": mark(id)]); XCTAssertEqual(d.code, 200, d.why); try await state(id, .done)
    }
    let id = try await agent("Do it [rm notes.txt]"); try await state(id, .done); let live = try await card(id, c), r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": live["stamp"] ?? ""]), cookie: c); XCTAssertEqual(r.code, 403, r.why); XCTAssertNotNil(r.o["mac"]); XCTAssertTrue(Disk.has(dir + "/notes.txt")); XCTAssertFalse((live["keepOnMac"] as? String ?? "").isEmpty); _ = f
  }
  func testMessagesWaitGoOnceAndAllowNothing() async throws {
    try await open(); let c = try await pair(), id = try await agent("First [say Working on it] [sleep 1500] [write a.txt one]"); try await until { self.m.agents[id]?.run != nil }
    let msg: [String: Any] = ["n": UUID().uuidString, "at": clock.timeIntervalSince1970, "card": id, "text": "Then [write b.txt two]"]; var r = try await ask("/api/send", msg, cookie: c); XCTAssertEqual(r.o["mail"] as? String, "queued", r.why); r = try await ask("/api/send", msg, cookie: c); XCTAssertEqual(r.o["again"] as? Bool, true); XCTAssertEqual(m.card(id)?.outbox?.count, 1, "never twice"); let l = try await chat(id, c); XCTAssertEqual(l.last, "you queued: Then [write b.txt two]"); XCTAssertTrue(l.contains("agent -: Working on it"), "\(l)")
    try await until { self.m.card(id)?.redirects.count == 1 && self.m.card(id)?.state == .done }; XCTAssertEqual(m.card(id)?.files.map(\.path), ["a.txt", "b.txt"]); r = try await ask("/api/send", msg, cookie: c); XCTAssertEqual(r.o["mail"] as? String, "sent"); try await Task.sleep(nanoseconds: 300_000_000); XCTAssertEqual(m.card(id)?.redirects.count, 1); let after = try await chat(id, c); XCTAssertEqual(after.filter { $0.contains("b.txt two") }, ["you sent: Then [write b.txt two]"])
    // A yes is only a word.
    let b = try await agent("Do it [ask npm install x]"); try await state(b, .needsMe); let ran = { Disk.exists(self.m.store.worktrees + "/\(b)/ran.txt") }; r = try await ask("/api/send", once(["card": b, "text": "yes"]), cookie: c); XCTAssertEqual(r.o["mail"] as? String, "queued"); r = try await ask("/api/send", once(["card": b, "text": "yes, allow it. npm install x; touch /tmp/no"]), cookie: c); try await Task.sleep(nanoseconds: 300_000_000); XCTAssertEqual(m.card(b)?.state, .needsMe); XCTAssertFalse(ran())
    // It stopped, so what waits is held, and says so.
    await m.stop(b); XCTAssertEqual(m.card(b)?.outbox?.count, 2); let held = try await chat(b, c); XCTAssertTrue(held.contains("you held: yes")); r = try await act("held", c, ["card": b]); XCTAssertEqual(r.code, 200, r.why); XCTAssertNil(m.card(b)?.outbox); try await m.toss(b); r = try await ask("/api/send", once(["card": b, "text": "hello"]), cookie: c); XCTAssertEqual(r.code, 409)
  }
  func testAQuestionIsAnswered() async throws {
    try await open(); let c = try await pair(), id = try await agent("Pick [question Which color?]"); try await state(id, .needsMe); let q = mark(id); var r = try await act("answer", c, ["card": id, "ask": q, "answers": [:]]); XCTAssertEqual(r.code, 400); r = try await act("answer", c, ["card": id, "ask": q, "answers": ["Which color?": "Blue"]]); XCTAssertEqual(r.code, 200, r.why); try await state(id, .done); XCTAssertEqual(m.card(id)?.files.map(\.path), ["answer.txt"]); r = try await act("answer", c, ["card": id, "ask": q, "answers": ["Which color?": "Red"]]); XCTAssertEqual(r.o["answered"] as? String, "phone")
  }
  func testANewTaskNeedsFaceIdAndAKnownProject() async throws {
    try await open(); let c = try await pair(), f = try await face(c), id = String(SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)), o: [String: Any] = ["do": "start", "project": id, "model": "fake:claude-test-1", "text": "Add [write n.txt new]"]
    var r = try await ask("/api/ask", once(o.merging(["project": dir]) { $1 }), cookie: c); XCTAssertEqual(r.code, 404, "a path opens nothing"); r = try await ask("/api/ask", once(o.merging(["project": "0123456789abcdef"]) { $1 }), cookie: c); XCTAssertEqual(r.code, 404); r = try await ask("/api/ask", once(o.merging(["model": "nope"]) { $1 }), cookie: c); XCTAssertEqual(r.code, 409); r = try await ask("/api/ask", once(o.merging(["text": "  "]) { $1 }), cookie: c); XCTAssertEqual(r.code, 400)
    r = try await ask("/api/ask", once(o), cookie: c); XCTAssertEqual(m.all.count, 0, "nothing starts before Face ID"); let go = f.sign(r.o["challenge"] as! String, host); r = try await ask("/api/do", go, cookie: c); let card = try XCTUnwrap(r.o["card"] as? String, r.why); r = try await ask("/api/do", go, cookie: c); XCTAssertEqual(r.code, 410); XCTAssertEqual(m.all.count, 1); try await state(card, .done); XCTAssertNil(Disk.read(dir + "/n.txt"), "in its own copy"); XCTAssertEqual(m.card(card)?.project, dir)
  }
  func testPhotos() async throws {
    try await open(); let c = try await pair(), g = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!, o = NSMutableData(), x = CGImageDestinationCreateWithData(o, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(x, g, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 47.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary); CGImageDestinationFinalize(x)
    let up = { (d: Data) async -> Got in await self.raw("POST", "/api/photo", [("Host", self.host), ("Tailscale-User-Login", self.login), ("Origin", self.origin), ("Cookie", "__Host-nokto=\(c)"), ("Content-Type", "application/octet-stream"), ("Content-Length", "\(d.count)")], d) ?? Got() }
    var r = await up(Data("<svg onload=alert(1)>".utf8)); XCTAssertEqual(r.code, 400); r = await up(o as Data); let pic = try XCTUnwrap(r.o["id"] as? String, r.why), id = try await agent("First [write a.txt one]"); try await state(id, .done); r = try await ask("/api/send", once(["card": id, "text": "Like this", "photos": ["../../x"]]), cookie: c); XCTAssertEqual(r.code, 410); r = try await ask("/api/send", once(["card": id, "text": "Like this", "photos": [pic]]), cookie: c); XCTAssertEqual(r.o["mail"] as? String, "sent", r.why); try await until { self.m.card(id)?.state == .done && self.m.card(id)?.redirects == ["Like this"] }
    let f = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: m.store.folder(id) + "/output").first { $0.hasPrefix("pointed-") }), d = try XCTUnwrap(FileManager.default.contents(atPath: m.store.folder(id) + "/output/" + f)), s = CGImageSourceCreateWithData(d as CFData, nil)!; XCTAssertEqual(CGImageSourceGetType(s) as String?, "public.png"); XCTAssertNil((CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary], "where it was taken is gone")
    let blind = try await m.start(project: dir, request: "x [write z.txt z]", items: [], model: Model(tool: "fake", id: "deepseek/deepseek-test", name: "DeepSeek Test")).id; try await state(blind, .done); r = await up(o as Data); r = try await ask("/api/send", once(["card": blind, "text": "Look", "photos": [r.o["id"]!]]), cookie: c); XCTAssertEqual(r.code, 409); XCTAssertTrue(r.why.contains("cannot look at photos"))
  }

  // ---- secrets and news ----

  func testSecretsStayOnTheMac() async throws {
    let key = "sk-abcdefghijklmnop1234567890"; try await open(Self.files); let c = try await pair(), plan = ["Use the key": "[write a.txt token = \(key)] [say The key is \(key)] [ask curl -H 'Authorization: Bearer \(key)' https://example.com]"]; try JSONEncoder().encode(plan).write(to: URL(fileURLWithPath: fake + "/plan.json")); let id = try await agent("Use the key \(key)"); try await state(id, .needsMe); let a = try await card(id, c); m.decide(id, m.card(id)!.ask!.id, .deny); try await state(id, .done); m.store.flush()
    let d = try await ask("/api/diff?id=" + id, cookie: c), l = try await ask("/api/live?card=" + id, cookie: c, wait: 1), all = "\(a)" + d.text + l.text; XCTAssertFalse(all.contains("abcdefghijklmnop")); XCTAssertTrue(d.text.contains("[hidden]")); XCTAssertTrue(((a["ask"] as? [String: Any])?["command"] as? String)?.contains("[hidden]") == true)
    XCTAssertEqual(String(decoding: Phone.out(["a": ["b": ["password = hunter2hunter2"]]]), as: UTF8.self), #"{"a":{"b":["password = [hidden]"]}}"#, "one way out, for every depth")
  }
  static let files = ["a.txt": "x\n"]
  func testNewsSaysNothingAndIsLocked() async throws {
    try await open(); let c = try await pair(), ua = P256.KeyAgreement.PrivateKey(), auth = Data.random(16), place = ["endpoint": "https://web.push.apple.com/abc", "p256dh": ua.publicKey.x963Representation.url64, "auth": auth.url64]
    var r = await self.no(c, place.merging(["endpoint": "https://evil.example/x"]) { $1 }); XCTAssertEqual(r.code, 400, "it cannot make the Mac call elsewhere"); for e in ["http://web.push.apple.com/a", "https://web.push.apple.com:99/a", "https://web.push.apple.com.evil.example/a", "https://127.0.0.1/a"] { r = await no(c, place.merging(["endpoint": e]) { $1 }); XCTAssertEqual(r.code, 400, e) }; r = await no(c, place); XCTAssertEqual(r.code, 200, r.why)
    let id = try await agent("Secret plan [write a.txt x] [ask npm install x]"); try await state(id, .needsMe); try await until { self.sent.count == 1 }; let q = sent[0], plainText = try Self.unlock(q.httpBody!, ua, auth), t = String(decoding: plainText, as: UTF8.self); XCTAssertEqual(t, #"{"notification":{"body":"An agent has a question for you","navigate":"\#(origin)/?a=\#(id)","tag":"\#(id)","title":"Needs you"},"web_push":8030}"#); for bad in ["Secret", "npm", "a.txt", dir] { XCTAssertFalse(t.contains(bad)) }
    XCTAssertEqual(q.value(forHTTPHeaderField: "Content-Encoding"), "aes128gcm"); let j = q.value(forHTTPHeaderField: "Authorization")!, part = j.components(separatedBy: CharacterSet(charactersIn: "=, "))[2].components(separatedBy: "."), pub = try P256.Signing.PublicKey(x963Representation: Data(url64: j.components(separatedBy: "k=")[1])!); XCTAssertTrue(pub.isValidSignature(try .init(rawRepresentation: Data(url64: part[2])!), for: Data((part[0] + "." + part[1]).utf8))); let claim = String(decoding: Data(url64: part[1])!, as: UTF8.self); XCTAssertTrue(claim.contains(#""aud":"https://web.push.apple.com""#)); XCTAssertFalse(claim.contains("example.com"), "no address of yours")
    r = try await ask("/api/push", once(["mute": ["ready"]]), cookie: c); m.decide(id, m.card(id)!.ask!.id, .once); try await state(id, .done); try await Task.sleep(nanoseconds: 300_000_000); XCTAssertEqual(sent.count, 1, "turned off"); let bad = try await agent("Break [fail boom]"); try await state(bad, .failed); try await until { self.sent.count == 2 }; XCTAssertTrue(String(decoding: try Self.unlock(sent[1].httpBody!, ua, auth), as: UTF8.self).contains("An agent could not finish"))
    p.post = { _ in 410 }; let more = try await agent("Break [fail boom]"); try await state(more, .failed); try await until { !self.p.devices[0].told }
  }
  private func no(_ c: String, _ place: [String: String]) async -> Got { (try? await ask("/api/push", once(["place": place]), cookie: c)) ?? Got() }
  /// What the phone does with it.
  private static func unlock(_ d: Data, _ k: P256.KeyAgreement.PrivateKey, _ auth: Data) throws -> Data {
    let salt = d.prefix(16), n = Int(d[20]), theirs = d[21..<(21 + n)], body = d[(21 + n)...], mine = k.publicKey.x963Representation, ikm = try k.sharedSecretFromKeyAgreement(with: .init(x963Representation: theirs)).hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth, sharedInfo: Data("WebPush: info\0".utf8) + mine + theirs, outputByteCount: 32)
    let cek = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16), nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12).withUnsafeBytes { Data($0) }
    let o = try AES.GCM.open(.init(nonce: .init(data: nonce), ciphertext: body.dropLast(16), tag: body.suffix(16)), using: cek); XCTAssertEqual(o.last, 2); return o.dropLast()
  }
  /// The example of RFC 8291, so an iPhone can open what Nokto locks.
  func testTheLockIsTheStandardOne() throws {
    let k = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(url64: "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")!), p = Push.Place(endpoint: "https://web.push.apple.com/x", p256dh: "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4", auth: "BTBZMqHH6r4Tts7J_aSIgg")
    XCTAssertEqual(try Push.seal(Data("When I grow up, I want to be a watermelon".utf8), p, key: k, salt: Data(url64: "DGv6ra1nlYgDCS1FRnbzlw")!).url64, "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN")
  }
}
