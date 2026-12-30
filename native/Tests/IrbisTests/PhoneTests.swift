import CryptoKit
import ImageIO
import Network
import XCTest
@testable import IrbisCore

/// The phone's way in, attacked from every side. A small relay stands in for the real one, and phones made here speak through the real lock.
@MainActor final class PhoneTests: XCTestCase {
  private var dir = "", home = "", fake = "", m: Manager!, p: Phone!, post: Post!, clock = Date(), sent: [URLRequest] = []
  private let host = "phone.nokto.test"; private var origin: String { "https://" + host }
  override func tearDown() async throws { unsetenv("IRBIS_FAKE_TRAILS"); p?.quit(); m?.shutdown(); post?.stop() }

  private func open(_ files: [String: String] = ManagerTests.buggy, on: Bool = true) async throws {
    fake = try tempFolder(); home = try tempFolder([".zshrc": ""]); dir = try tempFolder(files); post = try Post()
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, node = try XCTUnwrap(["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { Disk.has($0) } ?? LoginEnv.which("node"))
    for (k, v) in ["IRBIS_FAKE_AGENT": repo + "/tests/fake-agent.mjs", "IRBIS_FAKE_NODE": node, "IRBIS_FAKE_DIR": fake, "HOME": home, "SHELL": "/bin/zsh", "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin"] { setenv(k, v, 1) }
    for a in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x"]] { try Git.text(dir, a) }
    let s = Store(home + "/data"); s.settings.projects = [dir]; s.tools = [Fake(script: "").detect()]; m = Manager(s)
    p = Phone(m, version: "9.9", relay: "ws://127.0.0.1:\(post.port) \(origin)"); clock = Date(); p.now = { [unowned self] in clock }; p.post = { [unowned self] r in sent.append(r); return 201 }
    if on { p.turnOn(); try await until { self.p.phase == .on } }
  }
  private func until(_ what: String = "", line: UInt = #line, _ f: () -> Bool) async throws { let end = Date().addingTimeInterval(20); while Date() < end { if f() { return }; try await Task.sleep(nanoseconds: 20_000_000) }; XCTFail("too late \(what) \(p.map { "\($0.phase)" } ?? "")", line: line); throw Problem("late") }

  // ---- a phone ----

  struct Got: Sendable { var code = 0, body = Data(); var o: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }; var why: String { o["why"] as? String ?? "" }; var text: String { String(decoding: body, as: UTF8.self) } }
  /// The relay of these tests. It greets the Mac like the real one, and hands its line to phones made here.
  final class Post: @unchecked Sendable {
    private let l: NWListener, q = DispatchQueue(label: "test.relay"); private var mac: NWConnection?, guests: [UInt32: (Data?) -> Void] = [:], last: UInt32 = 0; private(set) var port: UInt16 = 0; var up: Bool { q.sync { mac != nil } }
    init() throws {
      let p = NWParameters.tcp, w = NWProtocolWebSocket.Options(); w.autoReplyPing = true; w.maximumMessageSize = 70_000; p.defaultProtocolStack.applicationProtocols.insert(w, at: 0); p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); l = try NWListener(using: p); let s = DispatchSemaphore(value: 0)
      l.stateUpdateHandler = { if case .ready = $0 { s.signal() } }; l.newConnectionHandler = { [weak self] c in guard let self else { return }; mac = c; c.stateUpdateHandler = { [weak self] in switch $0 { case .ready: self?.put(Data("prove it".utf8), .text); case .failed, .cancelled: self?.gone(c); default: break } }; c.start(queue: q); hear(c) }; l.start(queue: q); _ = s.wait(timeout: .now() + 5); port = l.port?.rawValue ?? 0
    }
    func stop() { l.cancel(); q.sync { mac?.cancel() } }
    private func gone(_ c: NWConnection) { guard mac === c else { return }; mac = nil; let g = guests.values; guests = [:]; g.forEach { $0(nil) } }
    private func put(_ d: Data, _ kind: NWProtocolWebSocket.Opcode = .binary) { mac?.send(content: d, contentContext: .init(identifier: "x", metadata: [NWProtocolWebSocket.Metadata(opcode: kind)]), completion: .contentProcessed { _ in }) }
    private func hear(_ c: NWConnection) {
      c.receiveMessage { [weak self] d, x, _, e in
        guard let self else { return }; let kind = (x?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode; if e != nil || kind == .close || kind == nil { c.cancel(); return gone(c) }
        if kind == .text { put(Data("ok".utf8), .text) } else if kind == .binary, let d, d.count >= 5 { let n = Self.int(d.dropFirst()); if d.first == 2 { guests[n]?(Data(d.dropFirst(5))) } else if d.first == 3 { guests.removeValue(forKey: n)?(nil) } }; hear(c)
      }
    }
    static func int(_ d: Data) -> UInt32 { d.prefix(4).reduce(0) { $0 << 8 | UInt32($1) } }
    static func four(_ n: UInt32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
    /// One request on a line of its own. Code 0: the Mac hung up without a word. `spoil` changes what goes out, after it was locked.
    func ask(_ k: Relay.Keys, _ me: Noise.Key, _ method: String, _ path: String, _ type: String, _ body: Data, wait: Double, spoil: @escaping (Data) -> [Data] = { [$0] }) async throws -> Got {
      let mac = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(url64: k.mac)!), a = try Noise.Asker(me: me, mac: mac, prologue: Relay.prologue(k.room)), head = try JSONSerialization.data(withJSONObject: ["m": method, "path": path, "type": type, "agent": "Mozilla/5.0 (iPhone)"]), all = Self.four(UInt32(head.count)) + head + body
      return await withCheckedContinuation { done in q.async { [self] in
        last += 1; let n = last; var s: Noise.Session?, got = Got(), parts = Data(), live = false, over = false; let put = { (kind: UInt8, d: Data) in self.put(Data([kind]) + Self.four(n) + d) }
        let end = { guard !over else { return }; over = true; self.guests[n] = nil; put(3, Data()); done.resume(returning: got) }; q.asyncAfter(deadline: .now() + wait, execute: end)
        guests[n] = { d in
          guard let d else { return end() }
          guard s != nil else { guard let t = try? a.finish(d).session else { return end() }; s = t; var at = 0; repeat { let to = min(all.count, at + 60_000); for x in spoil((try? s!.send.seal(Data([to == all.count ? 1 : 0]) + Self.four(7) + all[at..<to])) ?? Data()) { put(2, x) }; at = to } while at < all.count; return }
          guard let o = try? s!.get.open(d) else { got = Got(); return end() }; let b = Data(o); parts += b.dropFirst(5); guard b[0] & 1 == 1 else { return }; let whole = Data(parts), h = Int(Self.int(whole)); parts = Data(); let o1 = (try? JSONSerialization.jsonObject(with: whole[4..<(4 + h)])) as? [String: Any] ?? [:]
          if let c = o1["code"] as? Int { got.code = c; live = o1["live"] as? Bool == true }; got.body += whole.dropFirst(4 + h); if !live || o1["end"] as? Bool == true { end() }
        }
        put(1, Data()); put(2, a.first)
      } }
    }
  }
  /// `as` is the key of a phone. None is a phone nobody has seen before.
  private func raw(_ method: String, _ path: String, _ type: String, _ body: Data = Data(), as c: String? = nil, wait: Double = 10, spoil: @escaping (Data) -> [Data] = { [$0] }) async throws -> Got { try await post.ask(try XCTUnwrap(p.keys), c.map { try Noise.Key(rawRepresentation: Data(url64: $0)!) } ?? Noise.Key(), method, path, type, body, wait: wait, spoil: spoil) }
  private func ask(_ path: String, _ body: [String: Any]? = nil, cookie: String? = nil, type: String = "application/json", wait: Double = 10) async throws -> Got { try await raw(body == nil ? "GET" : "POST", path, body == nil ? "" : type, body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data(), as: cookie, wait: wait) }
  private func once(_ o: [String: Any] = [:]) -> [String: Any] { ["n": UUID().uuidString, "at": clock.timeIntervalSince1970].merging(o) { $1 } }
  private func act(_ what: String, _ c: String, _ o: [String: Any] = [:]) async throws -> Got { try await ask("/api/act", once(["do": what].merging(o) { $1 }), cookie: c) }
  /// Scan, Home Screen, yes on the Mac.
  private func pair(confirm: Bool = true) async throws -> String {
    if p.pairing == nil { p.newCode() }; let h = try await ask("/api/pair", ["code": try XCTUnwrap(p.pairing?.code)]); XCTAssertEqual(h.code, 200, h.why); let me = Noise.Key().rawRepresentation.url64, j = try await ask("/api/join", ["hand": h.o["hand"] ?? ""], cookie: me); XCTAssertEqual(j.code, 200, j.why); if confirm { p.confirm(try XCTUnwrap(p.devices.last?.id)) }; return me
  }
  /// An iPhone's passkey, in software.
  final class Face { let key = P256.Signing.PrivateKey(), id = Data.random(20).url64
    func auth(_ host: String, _ flags: UInt8 = 0x1D) -> Data { Data(SHA256.hash(data: Data(host.utf8))) + [flags, 0, 0, 0, 0] }
    func client(_ type: String, _ c: String, _ origin: String) -> Data { Data(#"{"type":"\#(type)","challenge":"\#(c)","origin":"\#(origin)","crossOrigin":false}"#.utf8) }
    func sign(_ c: String, _ host: String, origin: String? = nil, type: String = "webauthn.get", flags: UInt8 = 0x1D) -> [String: Any] { let a = auth(host, flags), d = client(type, c, origin ?? "https://" + host), s = try! key.signature(for: a + Data(SHA256.hash(data: d))); return ["challenge": c, "signed": ["id": id, "client": d.url64, "auth": a.url64, "sig": s.derRepresentation.url64]] } }
  private func face(_ c: String, at o: String? = nil) async throws -> Face {
    let f = Face(), r = try await ask("/api/passkey", once(), cookie: c); XCTAssertEqual(r.code, 200, r.why); let ch = try XCTUnwrap(r.o["challenge"] as? String), h = o ?? host; XCTAssertEqual(r.o["host"] as? String, h)
    let d = try await ask("/api/passkey/done", ["challenge": ch, "id": f.id, "spki": f.key.publicKey.derRepresentation.url64, "client": f.client("webauthn.create", ch, "https://" + h).url64, "auth": f.auth(h).url64], cookie: c); XCTAssertEqual(d.code, 200, d.why); return f
  }
  private func agent(_ r: String) async throws -> String { try await m.start(project: dir, request: r, items: [], model: Model(tool: "fake", id: "claude-test-1", name: "Claude Test 1")).id }
  private func state(_ id: String, _ s: Card.State, line: UInt = #line) async throws { try await until("\(s) but \(String(describing: m.card(id)?.state)) \(m.card(id)?.failure?.message ?? "")", line: line) { m.card(id)?.state == s } }

  // ---- off, on, and off again ----

  func testOffMeansNoConnectionAndOnOpensNoPort() async throws {
    try await open(on: false); p.start(); try await Task.sleep(nanoseconds: 300_000_000); XCTAssertEqual(p.phase, .off); XCTAssertFalse(post.up, "off connects to nothing"); XCTAssertFalse(Disk.exists(home + "/data/phone"))
    let ports = { () throws -> Int in String(decoding: try Exec.run("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(getpid())", "-iTCP", "-sTCP:LISTEN"], cwd: "/", env: [:], timeout: 20).out, as: UTF8.self).split(separator: "\n").count }, before = try ports()
    p.turnOn(); try await until { self.p.phase == .on }; XCTAssertTrue(post.up); XCTAssertEqual(try ports(), before, "this Mac opens no port"); p.turnOff(); XCTAssertEqual(p.phase, .off); try await until { !self.post.up }; XCTAssertFalse(m.store.settings.phoneOn); try await Task.sleep(nanoseconds: 2_500_000_000); XCTAssertFalse(post.up, "and it stays off")
  }
  /// Up to 0.1.3 the switch was a yes to Tailscale. The relay asks anew, and phones from then cannot come back.
  func testAYesToTailscaleIsNoYesToTheRelay() async throws {
    let d = try tempFolder(["settings.json": #"{"phone":true,"phoneAgreed":true,"phonePort":8443,"phoneWay":"tailscale","fontSize":17}"#, "phone/phones.json": #"{"devices":[{"id":"a","name":"iPhone","hash":"00ff","pairedAt":1,"seenAt":1,"ok":true,"number":12,"mute":[]}]}"#]), s = Store(d); XCTAssertEqual(s.settings.fontSize, 17, "the rest is kept"); XCTAssertFalse(s.settings.phoneOn)
    let m = Manager(s), p = Phone(m, version: "9.9", relay: "ws://127.0.0.1:9 http://x"); p.start(); XCTAssertEqual(p.phase, .off); XCTAssertEqual(p.devices, []); m.shutdown()
  }
  func testTheRelayIsIrbissOwn() throws {
    XCTAssertEqual(Phone.live, Relay.Place(socket: "wss://phone.onirbis.dev", origin: "https://phone.onirbis.dev")); XCTAssertEqual(Phone.first, "https://phone.noktoterm.xyz")
    // The server has to answer at all of them, or phones that were connected before are cut off.
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(), t = try String(contentsOf: u.appendingPathComponent("relay/wrangler.jsonc"), encoding: .utf8)
    for h in ["phone.onirbis.dev", "phone.onirbis.xyz", "phone.noktoterm.xyz"] { XCTAssertTrue(t.contains(#"{ "pattern": "\#(h)", "custom_domain": true }"#), h) }; XCTAssertTrue(t.contains(#""ORIGIN": "\#(Phone.live.origin) https://phone.onirbis.xyz \#(Phone.first)""#))
  }
  /// A phone from 0.11 was connected at the old address. Its Face ID only works there, so nothing about it may move.
  func testAPhoneFromTheOldAddressStaysThere() async throws {
    try await open(); let c = try await pair(), new = try await pair(), file = home + "/data/phone/phones.json", old = "phone.noktoterm.xyz"; XCTAssertEqual(p.devices.map(\.page), [origin, origin])
    p.quit(); var o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as? [String: Any]), l = try XCTUnwrap(o["devices"] as? [[String: Any]]); XCTAssertNotNil(l[0].removeValue(forKey: "page")); o["devices"] = l; try JSONSerialization.data(withJSONObject: o).write(to: URL(fileURLWithPath: file))
    p = Phone(m, version: "9.9", relay: "ws://127.0.0.1:\(post.port) \(origin)"); p.now = { [unowned self] in clock }; p.post = { [unowned self] r in sent.append(r); return 201 }; p.turnOn(); try await until { self.p.phase == .on }; XCTAssertEqual(p.devices.map(\.page), [nil, origin])
    let f = try await face(c, at: old), g = try await face(new), id = try await agent("Do it [ask npm install a]"); try await state(id, .needsMe); let seal = { (c: String) async throws -> [String: Any] in try await self.ask("/api/ask", self.once(["do": "allow", "card": id, "ask": self.mark(id)]), cookie: c).o }
    var s = try await seal(new); XCTAssertEqual(s["host"] as? String, host); var r = try await ask("/api/do", g.sign(try XCTUnwrap(s["challenge"] as? String), old), cookie: new); XCTAssertEqual(r.code, 403, "a new phone is not at the old address")
    s = try await seal(c); XCTAssertEqual(s["host"] as? String, old); r = try await ask("/api/do", f.sign(try XCTUnwrap(s["challenge"] as? String), host), cookie: c); XCTAssertEqual(r.code, 403, "and the old one is not at the new")
    s = try await seal(c); r = try await ask("/api/do", f.sign(try XCTUnwrap(s["challenge"] as? String), old), cookie: c); XCTAssertEqual(r.code, 200, r.why); try await state(id, .done)
  }

  // ---- who may ask ----

  func testStrangersAreRefused() async throws {
    try await open(); let c = try await pair(); var r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 200); r = try await ask("/api/hello"); XCTAssertEqual(r.code, 401, "not paired")
    for x in ["/api/live", "/api/diff?id=x"] { r = try await ask(x); XCTAssertEqual(r.code, 401, x) }; r = try await ask("/api/act", once(["do": "stop"])); XCTAssertEqual(r.code, 401)
    r = try await ask("/api/act", once(["do": "stop"]), cookie: c, type: "text/plain"); XCTAssertEqual(r.code, 400); r = try await ask("/api/act", once(["do": "stop", "x": String(repeating: "x", count: 200_001)]), cookie: c); XCTAssertEqual(r.code, 400, "too much"); r = try await raw("PUT", "/api/act", "application/json", as: c); XCTAssertEqual(r.code, 405)
    for x in ["/", "/app.js", "/../../etc/passwd", "/.git/config"] { r = try await ask(x, cookie: c); XCTAssertEqual(r.code, 0, "\(x): this Mac hands out no files") }; for x in ["/api/files", "/api/shell", "/api/../../etc/passwd", "/api/%2e%2e/x"] { r = try await ask(x, cookie: c); XCTAssertEqual(r.code, 404, x) }
    // Someone on the way who changes, repeats or invents a message gets silence, and the paired phone is not harmed.
    r = try await raw("GET", "/api/hello", "", as: c, spoil: { var d = $0; d[d.startIndex + 9] ^= 1; return [d] }); XCTAssertEqual(r.code, 0, "changed"); r = try await raw("GET", "/api/hello", "", as: c, spoil: { _ in [Data(repeating: 7, count: 80)] }); XCTAssertEqual(r.code, 0, "invented")
    let id = try await agent("x [write a.txt x]"); try await state(id, .done); let msg = try JSONSerialization.data(withJSONObject: once(["card": id, "text": "Once"])); _ = try await raw("POST", "/api/send", "application/json", msg, as: c, wait: 2, spoil: { [$0, $0] }); try await until { self.m.card(id)?.state == .done }; XCTAssertLessThanOrEqual(m.card(id)!.redirects.count, 1, "repeated")
    var wrong = try XCTUnwrap(p.keys); wrong.lock = Noise.Key().rawRepresentation; r = try await post.ask(wrong, Noise.Key(), "GET", "/api/hello", "", Data(), wait: 3); XCTAssertEqual(r.code, 0, "someone without the key from the picture"); r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 200)
  }
  func testThePageCannotRunWhatAnAgentWrites() async throws {
    let dir = RelayTests.repo + "/relay/", page = try XCTUnwrap(Disk.read(dir + "page/index.html")), build = try XCTUnwrap(Disk.read(dir + "build.mjs")); for x in ["default-src 'none'; script-src 'self'", "require-trusted-types-for 'script'", "frame-ancestors 'none'", "nosniff", "no-transform"] { XCTAssertTrue(build.contains(x), x) }; XCTAssertFalse(build.contains("Access-Control")); XCTAssertFalse(page.contains("<script>")); XCTAssertFalse(page.contains("onclick="))
    for f in ["app.js", "tunnel.js", "sw.js"] { let js = try XCTUnwrap(Disk.read(dir + "page/" + f)); for bad in ["innerHTML =", "outerHTML", "insertAdjacentHTML", "document.write", "eval(", "new Function", "http://", "https://"] { XCTAssertFalse(js.contains(bad), "\(f): \(bad)") } }
    try await open(); let c = try await pair(), id = try await agent(#"<img src=x onerror=alert(1)> [say </script><script>alert(2)</script>]"#); try await state(id, .done); let l = try await ask("/api/live?card=" + id, cookie: c, wait: 2); XCTAssertEqual(l.code, 200); XCTAssertTrue(l.text.contains("onerror=alert(1)"), "it arrives as it is, as data")
  }

  // ---- pairing ----

  func testACodeWorksOnceAndNotForLong() async throws {
    try await open(); let code = try XCTUnwrap(p.pairing?.code); let k = try XCTUnwrap(p.keys); XCTAssertEqual(p.pairAddress, origin + "/#k=\(k.mac).\(k.room).\(code)"); XCTAssertEqual(code.count, 28); var r = try await ask("/api/pair", ["code": code.lowercased()]); XCTAssertEqual(r.code, 200); let hand = try XCTUnwrap(r.o["hand"] as? String)
    r = try await ask("/api/pair", ["code": code]); XCTAssertEqual(r.code, 410, "used"); r = try await ask("/api/join", ["hand": "x" + hand.dropFirst()]); XCTAssertEqual(r.code, 410); let c = Noise.Key().rawRepresentation.url64; r = try await ask("/api/join", ["hand": hand], cookie: c); XCTAssertEqual(r.code, 200)
    r = try await ask("/api/join", ["hand": hand]); XCTAssertEqual(r.code, 410, "used"); r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 401, "the Mac has not said yes"); XCTAssertEqual(r.o["number"] as? Int, p.devices[0].number); p.confirm(p.devices[0].id); r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 200)
    p.newCode(); let old = try XCTUnwrap(p.pairing?.code); clock += Phone.lasts + 1; XCTAssertNil(p.pairing); r = try await ask("/api/pair", ["code": old]); XCTAssertEqual(r.code, 410, "too late")
    p.newCode(); r = try await ask("/api/pair", ["code": p.pairing!.code]); clock += Phone.handLasts + 1; r = try await ask("/api/join", ["hand": r.o["hand"]!]); XCTAssertEqual(r.code, 410, "too late for the Home Screen")
    let f = try XCTUnwrap(Disk.read(home + "/data/phone/phones.json")); XCTAssertFalse(f.contains(try Noise.Key(rawRepresentation: Data(url64: c)!).publicKey.rawRepresentation.url64), "only a hash of the key is saved"); XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: home + "/data/phone/phones.json")[.posixPermissions] as? NSNumber)?.intValue, 0o600)
  }
  func testTheRightOneOfThreeNumbersLetsItIn() async throws {
    try await open(); let c = try await pair(confirm: false), d = p.devices[0], l = p.choices(d.id); XCTAssertEqual(Set(l).count, 3); XCTAssertTrue(l.contains(d.number)); XCTAssertEqual(p.choices(d.id), l, "asked again, the same three"); XCTAssertTrue(l.allSatisfy { (10...99).contains($0) })
    XCTAssertFalse(p.choose(d.id, l.first { $0 != d.number }!)); XCTAssertEqual(p.devices, []); XCTAssertFalse(p.choose(d.id, d.number), "no second guess"); var r = try await ask("/api/hello", cookie: c); XCTAssertEqual(r.code, 401)
    let k = try await pair(confirm: false), e = p.devices[0]; XCTAssertTrue(p.choose(e.id, e.number)); r = try await ask("/api/hello", cookie: k); XCTAssertEqual(r.code, 200); XCTAssertEqual(p.choices(e.id), [], "nothing left to ask")
    _ = try await pair(confirm: false); let late = p.devices[1]; clock += 601; XCTAssertEqual(p.choices(late.id), []); XCTAssertFalse(p.choose(late.id, late.number), "too late"); XCTAssertEqual(p.devices.map(\.id), [e.id])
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
  /// Opens a project where questions are tried, and waits for both answers.
  private func forked(_ plan: [String: String], _ request: String = "Color it [question Which color?|Red|Blue|Green]") async throws -> (String, [Card]) {
    setenv("IRBIS_FAKE_TRAILS", "1", 1); try await open(TrailCase.site); try String(decoding: JSONSerialization.data(withJSONObject: plan), as: UTF8.self).write(toFile: fake + "/plan.json", atomically: true, encoding: .utf8)
    let id = try await agent(request); try await until("both answers") { self.m.card(id)?.fork?.state == .ready }; return (id, m.ways(id))
  }
  func testBothAnswersOnThePhone() async throws {
    let (id, l) = try await forked(["this answer: Red": "[write red.txt k = 'sk-ant-\(String(repeating: "x9", count: 14))'] [say Made it red]", "this answer: Blue": "[write blue.txt blue]", "My answer: Pink": "[write pink.txt pink]"]), c = try await pair(); let seen = try await card(id, c), t = try XCTUnwrap(seen["trail"] as? [String: Any]), w = try XCTUnwrap(t["ways"] as? [[String: Any]])
    XCTAssertEqual(t["ask"] as? String, "Which color?"); XCTAssertEqual(t["now"] as? String, id); XCTAssertEqual(t["picked"] as? Bool, false); XCTAssertEqual(t["untried"] as? [String], ["Green"]); XCTAssertEqual(w.map { $0["id"] as? String }, l.map(\.id)); XCTAssertEqual(w.map { $0["word"] as? String }, ["Proven", "Proven"]); XCTAssertEqual(w.map { $0["look"] as? String }, ["lines", "lines"]); XCTAssertEqual(w[0]["line"] as? String, "Made it red")
    let list = try await ask("/api/live", cookie: c, wait: 1); XCTAssertTrue(list.text.contains(#""ways":["Red","Blue"]"#), "the list names both"); XCTAssertEqual(list.text.components(separatedBy: #""request""#).count, 1)
    // What it changed, without the key in it, and only for phones that are paired.
    var r = try await ask("/api/look?id=" + l[0].id, cookie: c); XCTAssertEqual(r.code, 200); XCTAssertTrue(r.text.contains("red.txt")); XCTAssertFalse(r.text.contains("x9x9"), r.text); r = try await ask("/api/look?id=" + l[0].id); XCTAssertEqual(r.code, 401); r = try await ask("/api/look?id=" + id, cookie: c); XCTAssertEqual(r.code, 404, "only answers have one")
    // A message is no answer, and there is nothing to stop.
    r = try await ask("/api/send", once(["card": id, "text": "Red"]), cookie: c); XCTAssertEqual(r.code, 409); XCTAssertNil(m.card(id)?.outbox); r = try await act("stop", c, ["card": id]); XCTAssertEqual(r.code, 409); XCTAssertEqual(m.card(id)?.forked, true)
    // One is taken without Face ID, exactly once.
    let body = once(["do": "take", "card": id, "way": l[0].id, "seen": id]); r = try await ask("/api/act", body, cookie: c); XCTAssertEqual(r.code, 200, r.why); XCTAssertEqual(r.o["card"] as? String, l[0].id); XCTAssertEqual(m.face(id)?.id, l[0].id); XCTAssertFalse(Disk.has(dir + "/red.txt"), "nothing is in the project"); r = try await ask("/api/act", body, cookie: c); XCTAssertEqual(r.o["again"] as? Bool, true)
    // A tap that saw something older changes nothing: not after your choice, and not after one on the Mac.
    r = try await act("take", c, ["card": id, "way": l[1].id, "seen": id]); XCTAssertEqual(r.code, 409); XCTAssertEqual(r.why, "You went with “Red”."); m.pick(l[1].id); r = try await act("take", c, ["card": id, "way": l[0].id, "seen": l[0].id]); XCTAssertEqual(r.code, 409); XCTAssertEqual(m.face(id)?.id, l[1].id)
    r = try await act("answer", c, ["card": id, "ask": mark(id), "answers": ["Which color?": "Pink"]]); XCTAssertEqual(r.code, 409, "an older page that does not know about the choice"); XCTAssertEqual(m.face(id)?.id, l[1].id)
    // You change your mind, to the other one and then to words of your own.
    r = try await act("take", c, ["card": l[1].id, "way": l[0].id, "seen": l[1].id]); XCTAssertEqual(r.code, 200, r.why); let now = try await card(l[0].id, c)["trail"] as? [String: Any]; XCTAssertEqual(now?["picked"] as? Bool, true); XCTAssertEqual(now?["mark"] as? String, mark(id))
    r = try await act("answer", c, ["card": id, "ask": mark(id), "seen": l[1].id, "answers": ["Which color?": "Pink"]]); XCTAssertEqual(r.code, 409); r = try await act("answer", c, ["card": id, "ask": mark(id), "seen": l[0].id, "answers": ["Which color?": "Pink"]]); XCTAssertEqual(r.code, 200, r.why); XCTAssertEqual(r.o["card"] as? String, id); try await state(id, .done); XCTAssertEqual(m.card(id)?.files.map(\.path), ["pink.txt"])
    // Keep still needs Face ID, and after it nothing can be taken any more.
    let done = try await card(id, c); r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": done["stamp"] ?? ""]), cookie: c); XCTAssertEqual(r.o["passkey"] as? Bool, true); XCTAssertFalse(Disk.has(dir + "/pink.txt")); let f = try await face(c); r = try await ask("/api/ask", once(["do": "keep", "card": id, "stamp": done["stamp"] ?? ""]), cookie: c); r = try await ask("/api/do", f.sign(try XCTUnwrap(r.o["challenge"] as? String), host), cookie: c); XCTAssertEqual(r.code, 200, r.why); XCTAssertTrue(Disk.has(dir + "/pink.txt"))
    r = try await act("take", c, ["card": id, "way": l[0].id, "seen": id]); XCTAssertNotEqual(r.code, 200); XCTAssertEqual(m.card(id)?.state, .kept)
  }
  func testAPictureOfAnAnswerOnlyWhenItsWordsAreClean() async throws {
    let (id, l) = try await forked(["this answer: Red": "[write red.txt red]", "this answer: Blue": "[write blue.txt blue]"]), c = try await pair(), f = m.store.folder(l[0].id) + "/output/way.png"; try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try Self.png(1200, 800).write(to: URL(fileURLWithPath: f)); let a = try XCTUnwrap(m.agents[l[0].id]); a.card.picture = f
    for v in [nil, true] as [Bool?] { a.card.veiled = v; let r = try await ask("/api/look?id=" + l[0].id, cookie: c); XCTAssertEqual(r.code, 403, "never without a look at its words"); XCTAssertNotNil(r.o["mac"]) }
    a.card.veiled = false; let r = try await ask("/api/look?id=" + l[0].id, cookie: c); XCTAssertEqual(r.code, 200); XCTAssertEqual([UInt8](r.body.prefix(3)), [0xFF, 0xD8, 0xFF], "a small JPEG"); let t = try await card(id, c)["trail"] as? [String: Any]; XCTAssertEqual((t?["ways"] as? [[String: Any]])?.map { $0["look"] as? String }, ["picture", "lines"])
  }
  func testHalfAKeyIsNotShown() throws {
    let key = "sk-ant-" + String(repeating: "x9", count: 14), d = try tempFolder(), f = d + "/change.diff", head = "+++ b/a.txt\n+", start = "+k = '", at = 60_000 - start.count - 12; try (head + String(repeating: "a", count: at - head.count - 1) + "\n" + start + key + "'\n+end\n").write(toFile: f, atomically: true, encoding: .utf8)
    for hide in [true, false] { let l = Diff.brief(f, 40, hide: hide); XCTAssertEqual(l.map { $0[0] }, ["f", "a"], "the line that was cut is left out") }; try ("+++ b/a.txt\n" + start + key + "'\n+end\n").write(toFile: f, atomically: true, encoding: .utf8); let l = Diff.brief(f, 40, hide: true); XCTAssertEqual(l.count, 3); XCTAssertFalse(l[1][1].contains("x9"))
  }
  func testAnAnswerOfAnotherAgentCannotBeTaken() async throws {
    let (id, l) = try await forked(["this answer: Red": "[write red.txt red]", "this answer: Blue": "[write blue.txt blue]"]), c = try await pair(), other = try await agent("Other [write o.txt o]"); try await state(other, .done); for w in [other, id, "nope", ""] { let r = try await act("take", c, ["card": id, "way": w, "seen": id]); XCTAssertEqual(r.code, 404, w) }
    var r = try await act("take", c, ["card": other, "way": l[0].id, "seen": other]); XCTAssertEqual(r.code, 404); XCTAssertNil(m.card(id)?.fork?.picked); r = try await act("go", c, ["card": id, "way": l[0].id, "seen": id]); XCTAssertEqual(r.code, 409, "it is not stopped")
    // To keep an answer is to choose it.
    let k = try await m.keep(l[1].id); XCTAssertNil(k); XCTAssertEqual(m.card(id)?.fork?.picked, l[1].id); XCTAssertEqual(m.seen.filter { $0.id != other }.map(\.id), [l[1].id], "it stays in the list")
  }
  private static func png(_ w: Int, _ h: Int) throws -> Data {
    let g = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)); g.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: w, height: h)); let o = NSMutableData(), x = try XCTUnwrap(CGImageDestinationCreateWithData(o, "public.png" as CFString, 1, nil)); CGImageDestinationAddImage(x, try XCTUnwrap(g.makeImage()), nil); CGImageDestinationFinalize(x); return o as Data
  }
  func testANewTaskNeedsFaceIdAndAKnownProject() async throws {
    try await open(); let c = try await pair(), f = try await face(c), id = String(SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)), o: [String: Any] = ["do": "start", "project": id, "model": "fake:claude-test-1", "text": "Add [write n.txt new]"]
    var r = try await ask("/api/ask", once(o.merging(["project": dir]) { $1 }), cookie: c); XCTAssertEqual(r.code, 404, "a path opens nothing"); r = try await ask("/api/ask", once(o.merging(["project": "0123456789abcdef"]) { $1 }), cookie: c); XCTAssertEqual(r.code, 404); r = try await ask("/api/ask", once(o.merging(["model": "nope"]) { $1 }), cookie: c); XCTAssertEqual(r.code, 409); r = try await ask("/api/ask", once(o.merging(["text": "  "]) { $1 }), cookie: c); XCTAssertEqual(r.code, 400)
    r = try await ask("/api/ask", once(o), cookie: c); XCTAssertEqual(m.all.count, 0, "nothing starts before Face ID"); let go = f.sign(r.o["challenge"] as! String, host); r = try await ask("/api/do", go, cookie: c); let card = try XCTUnwrap(r.o["card"] as? String, r.why); r = try await ask("/api/do", go, cookie: c); XCTAssertEqual(r.code, 410); XCTAssertEqual(m.all.count, 1); try await state(card, .done); XCTAssertNil(Disk.read(dir + "/n.txt"), "in its own copy"); XCTAssertEqual(m.card(card)?.project, dir)
  }
  func testPhotos() async throws {
    try await open(); let c = try await pair(), g = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!, o = NSMutableData(), x = CGImageDestinationCreateWithData(o, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(x, g, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 47.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary); CGImageDestinationFinalize(x)
    let up = { (d: Data) async throws -> Got in try await self.raw("POST", "/api/photo", "application/octet-stream", d, as: c) }
    var r = try await up(Data("<svg onload=alert(1)>".utf8)); XCTAssertEqual(r.code, 400); r = try await up(o as Data); let pic = try XCTUnwrap(r.o["id"] as? String, r.why), id = try await agent("First [write a.txt one]"); try await state(id, .done); r = try await ask("/api/send", once(["card": id, "text": "Like this", "photos": ["../../x"]]), cookie: c); XCTAssertEqual(r.code, 410); r = try await ask("/api/send", once(["card": id, "text": "Like this", "photos": [pic]]), cookie: c); XCTAssertEqual(r.o["mail"] as? String, "sent", r.why); try await until { self.m.card(id)?.state == .done && self.m.card(id)?.redirects == ["Like this"] }
    let f = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: m.store.folder(id) + "/output").first { $0.hasPrefix("pointed-") }), d = try XCTUnwrap(FileManager.default.contents(atPath: m.store.folder(id) + "/output/" + f)), s = CGImageSourceCreateWithData(d as CFData, nil)!; XCTAssertEqual(CGImageSourceGetType(s) as String?, "public.png"); XCTAssertNil((CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary], "where it was taken is gone")
    let blind = try await m.start(project: dir, request: "x [write z.txt z]", items: [], model: Model(tool: "fake", id: "deepseek/deepseek-test", name: "DeepSeek Test")).id; try await state(blind, .done); r = try await up(o as Data); r = try await ask("/api/send", once(["card": blind, "text": "Look", "photos": [r.o["id"]!]]), cookie: c); XCTAssertEqual(r.code, 409); XCTAssertTrue(r.why.contains("cannot look at photos"))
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
    let id = try await agent("Secret plan [write a.txt x] [ask npm install x]"); try await state(id, .needsMe); try await until { self.sent.count == 1 }; let q = sent[0], plainText = try Self.unlock(q.httpBody!, ua, auth), t = String(decoding: plainText, as: UTF8.self); XCTAssertEqual(t, #"{"notification":{"body":"An agent has a question for you","navigate":"\#(origin)/#a=\#(id)","tag":"\#(id)","title":"Needs you"},"web_push":8030}"#); for bad in ["Secret", "npm", "a.txt", dir] { XCTAssertFalse(t.contains(bad)) }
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
  /// The example of RFC 8291, so an iPhone can open what Irbis locks.
  func testTheLockIsTheStandardOne() throws {
    let k = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(url64: "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")!), p = Push.Place(endpoint: "https://web.push.apple.com/x", p256dh: "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4", auth: "BTBZMqHH6r4Tts7J_aSIgg")
    XCTAssertEqual(try Push.seal(Data("When I grow up, I want to be a watermelon".utf8), p, key: k, salt: Data(url64: "DGv6ra1nlYgDCS1FRnbzlw")!).url64, "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN")
  }
}
