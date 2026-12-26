import CryptoKit
import Foundation

/// Your phone, as a second screen for your agents. Two ways lead to it: Nokto's relay, which cannot read what it passes on, or your own Tailscale, where it listens on 127.0.0.1 only. Off means nothing runs, listens or connects.
@MainActor public final class Phone {
  public enum Phase: Equatable { case off, looking, need(Tailscale.State), consent, starting(URL?), on, failed(String) }
  public enum Way: String { case relay, tailscale }
  public struct Device: Codable, Equatable { public var id: String, name: String, hash: String, pairedAt: Double, seenAt: Double, ok = false, number: Int, mute: [String] = []; var key: Passkey.Key? = nil, push: Push.Place? = nil
    public var face: Bool { key != nil }; public var told: Bool { push != nil }; /// It comes through the relay, and is known by its key instead of a cookie.
    public var far: Bool { hash.hasPrefix("k:") } }
  private struct Saved: Codable { var devices: [Device] = [], vapid: Data? = nil, relay: Relay.Keys? = nil }

  public let manager: Manager; private let store: Store, tail: Tailscale, web: String, version: String; private var file: String { store.home + "/phone/phones.json" }
  public private(set) var phase = Phase.off { didSet { if phase != oldValue { changed() } } }
  public private(set) var look = Tailscale.Look(state: .missing)
  /// The settings page looks again, and the Mac is asked about a phone that wants in.
  public var changed: () -> Void = {}, knocked: (Device) -> Void = { _ in }
  var now: () -> Date = Date.init, post: (URLRequest) async throws -> Int = Phone.post
  private var saved: Saved, http: Http?, relay: Relay?, turn = 0, retry: DispatchWorkItem?, wait = 30.0
  /// `web` is the folder with the page. The rest is only replaced in tests.
  public init(_ m: Manager, web: String, version: String, tail: Tailscale? = nil, relay p: String? = nil) { manager = m; place = p.flatMap { let l = $0.components(separatedBy: " "); return l.count == 2 ? Relay.Place(socket: l[0], origin: l[1]) : nil } ?? Self.live; store = m.store; self.web = web; self.version = version; self.tail = tail ?? Tailscale(); self.tail.note = m.store.home + "/phone/serve"; saved = Saved(); if let d = FileManager.default.contents(atPath: file), let s = try? JSONDecoder().decode(Saved.self, from: d) { saved = s }; saved.devices.removeAll { !$0.ok } }

  // ---- on and off ----

  public var on: Bool { store.settings.phone }
  /// The relay everyone uses. Nil until it is live, and then only Tailscale is offered.
  static let live: Relay.Place? = nil; private let place: Relay.Place?
  public var relays: Bool { place != nil }
  public var way: Way { place == nil ? .tailscale : store.settings.phoneWay.flatMap(Way.init) ?? .relay }
  public func choose(_ w: Way) { guard w != way else { return }; let was = on; if was { turnOff() }; store.settings.phoneWay = w.rawValue; if was { turnOn() } else { changed() } }
  public var port: Int { store.settings.phonePort ?? 443 }
  public var address: String { look.host + (port == 443 ? "" : ":\(port)") }
  var origin: String { "https://" + address }
  /// At launch. Costs nothing while the phone is off.
  public func start() { if on { wait = way == .relay ? 2 : 30; check() } }
  public func turnOn() { store.settings.phone = true; wait = way == .relay ? 2 : 30; check() }
  public func check() {
    guard on, http == nil, relay == nil else { return }; turn += 1; let t = turn, tail = tail; retry?.cancel(); if way == .relay { return reach(t) }; phase = .looking
    Task { let l = (try? await background { tail.look() }) ?? Tailscale.Look(state: .off); guard turn == t else { return }; look = l; if l.state != .ready { phase = .need(l.state); if store.settings.phoneAgreed { again() } } else if store.settings.phoneAgreed { await serve(t) } else { phase = .consent } }
  }
  /// You said yes to the private address in Tailscale.
  public func agree() { guard phase == .consent else { return }; store.settings.phoneAgreed = true; let t = turn; Task { await serve(t) } }
  private func serve(_ t: Int) async {
    phase = .starting(nil); let tail = tail, want = store.settings.phonePort
    do {
      let p: Int = try await background { tail.sweep(); guard let n = tail.free(want) else { throw Problem(want.map { "Port \($0) in Tailscale is used by something else now. Free it, or turn the phone off and on for a new one." } ?? "Tailscale already uses the ports 443, 8443 and 10443 for something else.") }; return n }; guard turn == t else { return }; store.settings.phonePort = p
      let h = try await background { try Http { [weak self] r in await self?.answer(r) ?? Http.Reply(code: 503) } }; guard turn == t else { return h.stop() }; http = h
      try await background { try tail.serve(p, to: h.port, page: { u in Task { @MainActor [weak self] in if let self, self.turn == t { self.phase = .starting(u) } } }, ended: { Task { @MainActor [weak self] in self?.lost(t) } }) }
      guard turn == t else { if phase == .off { try? await background { tail.stop() } }; return }; wait = 30; phase = .on; manager.heard = { [weak self] in self?.heard($0) }; if saved.devices.isEmpty { newCode() }
    } catch { guard turn == t else { return }; close(); phase = .failed("\(error)"); again() }
  }
  /// Connects out to the relay. This Mac opens no port for it.
  private func reach(_ t: Int) {
    guard let place, !asleep else { return }; phase = .starting(nil); if saved.relay == nil { saved.relay = Relay.Keys(); save() }
    do {
      relay = try Relay(saved.relay!, place, knows: { [weak self] k in await self?.known(k) ?? false }, answer: { [weak self] r in await self?.answer(r) ?? Http.Reply(code: 503) }, up: { Task { @MainActor [weak self] in guard let self, self.turn == t else { return }; self.wait = 2; self.phase = .on; self.manager.heard = { [weak self] in self?.heard($0) }; if !self.saved.devices.contains(where: \.far) { self.newCode() } } },
        down: { why in Task { @MainActor [weak self] in guard let self, self.turn == t else { return }; self.close(); self.phase = .failed(why); self.again(60) } })
    } catch { close(); phase = .failed("\(error)") }
  }
  private func known(_ k: Data) -> Bool { saved.devices.contains { $0.hash == Self.mine(k) } }
  nonisolated private static func mine(_ k: Data) -> String { "k:" + hash(k.url64) }
  private var asleep = false
  /// The Mac goes to sleep: the relay is told at once, so your phone does not wait for an answer.
  public func sleeps() { asleep = true; guard way == .relay, relay != nil else { return }; close(); phase = .failed("This Mac was asleep.") }
  public func wakes() { asleep = false; guard on, way == .relay else { return }; wait = 2; check() }
  /// Tailscale was closed or updated. Nokto tries again, less often each time.
  private func lost(_ t: Int) { guard turn == t, phase == .on else { return }; close(); phase = .failed("Tailscale stopped serving Nokto."); again() }
  private func again(_ most: Double = 600) { let w = DispatchWorkItem { [weak self] in self?.check() }; retry = w; DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w); wait = min(most, wait * 2) }
  private func close() { turn += 1; retry?.cancel(); retry = nil; manager.heard = nil; code = nil; sealed = [:]; hand = nil; for l in lines.values { l.line.close(); store.watchLog(nil, as: l.key) }; lines = [:]; beat?.invalidate(); beat = nil; http?.stop(); http = nil; let r = relay; relay = nil; r?.stop(); photos.forEach { try? FileManager.default.removeItem(atPath: $0.value.file) }; photos = [:] }
  /// Stops listening at once, and takes the address out of Tailscale.
  public func turnOff() { store.settings.phone = false; store.settings.phoneAgreed = false; store.settings.phonePort = nil; close(); wait = 30; phase = .off; let tail = tail; DispatchQueue.global().async { tail.stop() } }
  /// When Nokto quits. Blocks until Tailscale let go.
  public func quit() { close(); tail.stop() }
  var listening: UInt16? { http?.port }

  /// One press, and every phone is out: nothing they hold works any more, and this Mac gets a new place at the relay that none of them knows.
  public func cutAll() {
    saved.devices = []; saved.relay = nil; save(); sealed = [:]; code = nil; hand = nil; for (k, l) in lines { store.watchLog(nil, as: l.key); lines[k] = nil; l.line.end("event: gone\ndata: {}\n\n") }; changed(); guard on else { return }; phase = .looking; let t = turn, tail = tail
    // Everything they send is refused from here on. The short wait only lets them read that they are out.
    Task { try? await Task.sleep(nanoseconds: 300_000_000); guard turn == t else { return }; close(); wait = 2; let t = turn; try? await background { tail.stop() }; guard turn == t else { return }; check() }
  }

  // ---- phones ----

  public var devices: [Device] { saved.devices }
  private func save() {
    guard let d = try? JSONEncoder().encode(saved) else { return }; let dir = (file as NSString).deletingLastPathComponent; try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let part = file + ".new"; if FileManager.default.createFile(atPath: part, contents: d, attributes: [.posixPermissions: 0o600]) { rename(part, file) }
  }
  private func change(_ id: String, _ f: (inout Device) -> Void) { guard let i = saved.devices.firstIndex(where: { $0.id == id }) else { return }; f(&saved.devices[i]); save(); changed() }
  public func confirm(_ id: String) { change(id) { $0.ok = true }; for l in lines.values where l.device == id { push(l) } }
  /// Cuts a phone off at once: what is open closes, and its key is worth nothing.
  public func remove(_ id: String) { let out = saved.devices.first { $0.id == id }; saved.devices.removeAll { $0.id == id }; save(); sealed = sealed.filter { $0.value.device != id }; for (k, l) in lines where l.device == id { store.watchLog(nil, as: l.key); lines[k] = nil; l.line.end("event: gone\ndata: {}\n\n") }; if let h = out?.hash, out?.far == true { relay?.drop { Self.mine($0) == h } }; changed() }

  // ---- pairing ----

  /// The code in the picture, what the first page hands to the Home Screen app, and wrong tries.
  private struct Code { var text: String, until: Date, left = 5 }; private var code: Code?, hand: (hash: String, until: Date)?, wrong: [Date] = []
  public static let lasts = 120.0, handLasts = 600.0
  public var pairing: (code: String, until: Date)? { code.flatMap { $0.until > now() ? ($0.text, $0.until) : nil } }
  public var pairAddress: String? { pairing.flatMap { p in way == .relay ? place.flatMap { w in saved.relay.map { w.origin + "/#k=\($0.mac).\($0.room).\(p.code)" } } : origin + "/#p=" + p.code } }
  /// The phone was scanned and is on its way to the Home Screen.
  public var expecting: Date? { hand.flatMap { $0.until > now() ? $0.until : nil } }
  public func newCode() { guard phase == .on else { return }; let l = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789"), c = String((0..<(way == .relay ? 28 : 8)).map { _ in l.randomElement()! }); code = Code(text: way == .relay ? c : c.prefix(4) + "-" + c.suffix(4), until: now().addingTimeInterval(Self.lasts)); hand = nil; wrong = []; changed() }
  public func cancelCode() { code = nil; hand = nil; changed() }
  nonisolated static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
  private struct No: Error { var code: Int, why: String, more: [String: Any] = [:] }
  private func spend(_ typed: String) throws {
    wrong.removeAll { now().timeIntervalSince($0) > 600 }; guard wrong.count < 10 else { throw No(code: 429, why: "Too many tries. Show a new code on your Mac.") }
    guard let c = code, c.until > now() else { code = nil; wrong.append(now()); throw No(code: 410, why: "This code no longer works. Show a new one on your Mac.") }; let plain = { (s: String) in Self.hash(s.uppercased().filter { $0.isLetter || $0.isNumber }) }
    guard plain(typed) == plain(c.text) else { wrong.append(now()); code!.left -= 1; if code!.left <= 0 { code = nil; changed(); throw No(code: 429, why: "Too many tries. Show a new code on your Mac.") }; throw No(code: 403, why: "That is not the code.") }
    code = nil; changed()
  }
  private func join(_ r: Http.Request) throws -> Http.Reply {
    let agent = r.headers["user-agent"] ?? "", key = r.peer.map(Self.mine); if let key { for d in saved.devices where d.hash == key { remove(d.id) } }
    guard saved.devices.count < 10 else { throw No(code: 409, why: "Ten phones are paired. Remove one on your Mac first.") }; let t = Data.random(32).url64, d = Device(id: Data.random(9).url64, name: agent.contains("iPad") ? "iPad" : agent.contains("iPhone") ? "iPhone" : agent.contains("Android") ? "Android phone" : "Phone", hash: key ?? Self.hash(t), pairedAt: now().timeIntervalSince1970, seenAt: now().timeIntervalSince1970, number: Int.random(in: 10...99))
    saved.devices.removeAll { !$0.ok && now().timeIntervalSince1970 - $0.pairedAt > 600 }; saved.devices.append(d); save(); changed(); knocked(d); return ok(["number": d.number], key == nil ? [cookie(t)] : [])
  }
  private func cookie(_ t: String) -> (String, String) { ("Set-Cookie", "__Host-nokto=\(t); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=34560000") }

  // ---- every request ----

  private func ok(_ o: Any = [String: Any](), _ h: [(String, String)] = []) -> Http.Reply { Http.Reply(headers: h, body: Self.out(o)) }
  /// The one way out for words: every text goes through the secret filter here, whatever it is.
  nonisolated static func out(_ o: Any) -> Data { (try? JSONSerialization.data(withJSONObject: clean(o), options: [.withoutEscapingSlashes])) ?? Data("{}".utf8) }
  nonisolated static func clean(_ o: Any) -> Any { if let s = o as? String { return Secrets.redact(s) }; if let a = o as? [Any] { return a.map(clean) }; if let d = o as? [String: Any] { return d.mapValues(clean) }; return o }

  /// What has to be right for everything that comes over Tailscale.
  private func near(_ r: Http.Request) throws {
    guard http != nil else { throw No(code: 503, why: "Nokto is starting.") }
    // The name you typed, the person Tailscale says you are, and the page that asks. All three have to be right.
    guard r.headers["host"]?.lowercased() == address else { throw No(code: 421, why: "Wrong address.") }
    guard !look.login.isEmpty, r.headers["tailscale-user-login"] == look.login else { throw No(code: 403, why: "Only your own Tailscale account can open this.") }
    if let o = r.headers["origin"], o != origin { throw No(code: 403, why: "Another website asked.") }
    if let s = r.headers["sec-fetch-site"], s != "same-origin", !(s == "none" || (r.method == "GET" && r.headers["sec-fetch-mode"] == "navigate")) { throw No(code: 403, why: "Another website asked.") }
  }
  func answer(_ r: Http.Request) async -> Http.Reply {
    do { return try await route(r) } catch let n as No { return Http.Reply(code: n.code, body: Self.out(n.more.merging(["why": n.why]) { a, _ in a })) } catch { return Http.Reply(code: 409, body: Self.out(["why": "\(error)"])) }
  }
  private func route(_ r: Http.Request) async throws -> Http.Reply {
    if r.peer != nil { guard relay != nil else { throw No(code: 503, why: "Nokto is starting.") }; guard r.path.hasPrefix("/api/") else { throw No(code: 404, why: "Not found.") } } else { try near(r) }
    guard r.path.hasPrefix("/api/") else { guard r.method == "GET" || r.method == "HEAD" else { throw No(code: 405, why: "Not allowed.") }; return try page(r) }
    let get = r.method == "GET"; guard get || r.method == "POST" else { throw No(code: 405, why: "Not allowed.") }; if !get, r.peer == nil, r.headers["origin"] == nil { throw No(code: 403, why: "Another website asked.") }
    let photo = r.path == "/api/photo"; if !get, !photo, r.headers["content-type"]?.hasPrefix("application/json") != true || r.body.count > 200_000 { throw No(code: 400, why: "Nokto did not understand that.") }
    let b = get || photo ? [:] : (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:], s = { (k: String) in b[k] as? String ?? "" }
    switch (get, r.path) {
    case (false, "/api/pair"):
      try spend(s("code")); if b["app"] as? Bool == true { return try join(r) }; let h = Data.random(24).url64; hand = (Self.hash(h), now().addingTimeInterval(Self.handLasts)); changed(); return ok(["hand": h])
    case (false, "/api/join"):
      wrong.removeAll { now().timeIntervalSince($0) > 600 }; guard wrong.count < 10 else { throw No(code: 429, why: "Too many tries. Show a new code on your Mac.") }
      guard let h = hand, h.until > now(), Self.hash(s("hand")) == h.hash else { wrong.append(now()); throw No(code: 410, why: "This link no longer works. Show a new code on your Mac.") }; hand = nil; return try join(r)
    default: break }
    guard let h = r.peer.map(Self.mine) ?? r.cookie("__Host-nokto").map(Self.hash), let d = saved.devices.first(where: { $0.hash == h }), d.ok || now().timeIntervalSince1970 - d.pairedAt < 600 else { throw No(code: 401, why: "This phone is not paired.") }
    if let i = saved.devices.firstIndex(where: { $0.id == d.id }) { saved.devices[i].seenAt = now().timeIntervalSince1970 }
    if get, r.path == "/api/live" { let card = r.query["card"]; return Http.Reply(type: "text/event-stream", headers: r.peer == nil ? [cookie(r.cookie("__Host-nokto") ?? "")] : [], live: { [weak self] l in Task { @MainActor in if let self { self.attach(l, d.id, card) } else { l.close() } } }) }
    guard d.ok else { throw No(code: 401, why: "Confirm this phone on your Mac.", more: ["number": d.number]) }
    if get { return try await read(r) }
    if photo { return ok(["id": try await take(r.body, d.id)]) }
    return try await act(r.path, b, d)
  }

  // ---- the page ----

  private static let files: [String: (String, String)] = {
    var f = ["/": ("phone/index.html", "text/html; charset=utf-8"), "/app.js": ("phone/app.js", "text/javascript; charset=utf-8"), "/app.css": ("phone/app.css", "text/css; charset=utf-8"), "/sw.js": ("phone/sw.js", "text/javascript; charset=utf-8"), "/icon-180.png": ("phone/icon-180.png", "image/png"), "/icon-512.png": ("phone/icon-512.png", "image/png")]
    for n in ["Geist-Regular", "Geist-Medium", "GeistMono-Regular"] { f["/\(n).ttf"] = ("\(n).ttf", "font/ttf") }; for n in ["claude.svg", "gemini.svg", "openai.svg", "minimax.svg", "deepseek.png"] { f["/logos/" + n] = ("logos/" + n, n.hasSuffix("png") ? "image/png" : "image/svg+xml") }; return f
  }()
  private func page(_ r: Http.Request) throws -> Http.Reply {
    let h = r.query["h"].flatMap { $0.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil ? $0 : nil }
    if r.path == "/app.webmanifest" { let o: [String: Any] = ["id": "/", "name": "Nokto", "short_name": "Nokto", "start_url": h.map { "/?h=" + $0 } ?? "/", "scope": "/", "display": "standalone", "background_color": "#000000", "theme_color": "#000000", "icons": [["src": "/icon-512.png", "sizes": "512x512", "type": "image/png"]]]; return Http.Reply(type: "application/manifest+json", body: (try? JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes)) ?? Data()) }
    guard let (f, t) = Self.files[r.path], var d = FileManager.default.contents(atPath: web + "/" + f) else { throw No(code: 404, why: "Not found.") }
    // The code for the Home Screen travels in the address the icon opens.
    if r.path == "/", let h { d = Data(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "/app.webmanifest", with: "/app.webmanifest?h=" + h).utf8) }
    let tag = "\"" + SHA256.hash(data: d).prefix(12).map { String(format: "%02x", $0) }.joined() + "\"", c = [("ETag", tag), ("Cache-Control", "no-cache")]; if r.headers["if-none-match"] == tag { return Http.Reply(code: 304, type: t, headers: c) }; return Http.Reply(type: t, headers: c, body: d)
  }

  // ---- live ----

  private struct Open { var line: Http.Line, device: String, card: String?, key: String, sent: [String: Data] = [:] }; private var lines: [String: Open] = [:], beat: Timer?, due = false, reading: Set<String> = []
  public var watching: Int { lines.count }
  private func attach(_ l: Http.Line, _ device: String, _ card: String?) {
    guard http != nil || relay != nil, saved.devices.contains(where: { $0.id == device }) else { return l.close() }; let k = "phone " + UUID().uuidString
    let mine = lines.filter { $0.value.device == device }; if mine.count > 3, let o = mine.first { o.value.line.close() }; lines[k] = Open(line: l, device: device, card: card, key: k); if let card { store.watchLog(card, as: k) { [weak self] in self?.soon(k) } }
    if beat == nil { let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.lines.values.forEach { $0.line.send("event: beat\ndata: {}\n\n") } } }; t.tolerance = 4; RunLoop.main.add(t, forMode: .common); beat = t }
    push(lines[k]!); changed()
    l.onClose { Task { @MainActor [weak self] in guard let self, self.lines.removeValue(forKey: k) != nil else { return }; self.store.watchLog(nil, as: k); if self.lines.isEmpty { self.beat?.invalidate(); self.beat = nil; self.save() }; self.changed() } }
  }
  private func heard(_ e: Manager.Event) { switch e { case .attention(let c, let a): news(c, a); default: break }; guard !lines.isEmpty, !due else { return }; due = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in guard let self else { return }; due = false; for l in lines.values { push(l) } } }
  /// The log of an open agent grew. At most three times a second.
  private func soon(_ k: String) { guard reading.insert(k).inserted else { return }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in guard let self else { return }; reading.remove(k); if let l = lines[k] { push(l) } } }
  private func push(_ l: Open) {
    guard let d = saved.devices.first(where: { $0.id == l.device }) else { return }; let k = l.key; guard d.ok else { return tell(k, "wait", Self.out(["number": d.number])) }
    let me: [String: Any] = ["mac": Self.mac, "version": version, "passkey": d.key != nil, "push": d.push != nil, "mute": d.mute, "vapid": vapid.publicKey.x963Representation.url64, "projects": projects.map { ["id": Self.short($0), "name": ($0 as NSString).lastPathComponent] }, "models": models.map(Self.model), "model": store.settings.defaultModel ?? store.settings.model ?? ""]
    let cards = shown, marks = Dictionary(uniqueKeysWithValues: (cards + [l.card.flatMap { manager.card($0) }].compactMap { $0 }).compactMap { c in manager.agents[c.id].flatMap { a in a.card.ask.map { (c.id, manager.mark(a, $0)) } } }.reduce(into: [String: String]()) { $0[$1.0] = $1.1 }.map { $0 }), card = l.card.flatMap { manager.card($0) }, stamp = card.map { self.stamp($0) } ?? "", home = store, only = l.card.flatMap { manager.agents[$0] }.flatMap { a in a.card.ask.flatMap { macOnly(a, $0) } }, folder = card.map { place($0) } ?? ""
    Task.detached(priority: .userInitiated) { [weak self] in
      let a = Self.out(me), b = Self.out(["cards": cards.map { Self.row($0, marks[$0.id]) }]), c = card.map { Self.out(Self.detail($0, home.readLog($0.id), stamp, folder, marks[$0.id], only)) } ?? (l.card == nil ? nil : Data(#"{"missing":true}"#.utf8))
      await MainActor.run { guard let self else { return }; self.tell(k, "me", a); self.tell(k, "list", b); if let c { self.tell(k, "card", c) } }
    }
  }
  /// Only what changed goes over the line.
  private func tell(_ k: String, _ name: String, _ d: Data) { guard let l = lines[k], l.sent[name] != d else { return }; lines[k]!.sent[name] = d; l.line.send("event: \(name)\ndata: \(String(decoding: d, as: UTF8.self))\n\n") }

  // ---- what the phone sees ----

  private static let mac = "Mac"
  private static func short(_ path: String) -> String { String(hash(path).prefix(16)) }
  private var projects: [String] { store.settings.projects.filter(Disk.exists) }
  private var models: [Model] { store.tools.filter(\.signedIn).flatMap(\.models) }
  /// Everything open, and the last ones that are done with.
  private var shown: [Card] { let all = manager.all, old = all.filter { [.kept, .tossed].contains($0.state) }.sorted { ($0.decidedAt ?? 0) > ($1.decidedAt ?? 0) }.prefix(20); return all.filter { ![.kept, .tossed].contains($0.state) }.sorted { ($0.doneAt ?? $0.createdAt) > ($1.doneAt ?? $1.createdAt) } + old }
  /// What a Keep would put in your folder. It changes with every new result.
  private func stamp(_ c: Card) -> String { let r = manager.agents[c.id]?.own.result ?? ""; return String(Self.hash("\(r) \(c.doneAt ?? 0) \(c.state.rawValue)").prefix(16)) }
  private func place(_ c: Card) -> String { (manager.agents[c.id].map { $0.own.base == nil ? $0.own.project : manager.folder($0) } ?? c.project).replacingOccurrences(of: LoginHome.path + "/", with: "~/") }
  nonisolated private static func model(_ m: Model) -> [String: Any] { ["key": m.key, "name": m.name, "logo": m.maker == .other ? "" : m.maker.rawValue + (m.maker == .deepseek ? ".png" : ".svg"), "via": m.via ?? "", "photos": Tools.photos(m)] }
  /// Why a question is not for the phone. Asked again at every step, never taken from the phone.
  private func macOnly(_ a: Manager.Agent, _ q: Ask) -> String? { [.permission, .rerun].contains(q.kind) ? Policy.macOnly(q.command, worktree: manager.folder(a)) : q.command.contains("[hidden]") ? "It touches secrets." : nil }
  private func onMac(_ a: Manager.Agent, _ q: Ask) throws { if let w = macOnly(a, q) { throw No(code: 403, why: "Only on your Mac. " + w, more: ["mac": w]) } }
  nonisolated static func title(_ c: Card) -> String { String((c.request.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "").prefix(200)) }
  nonisolated static func row(_ c: Card, _ mark: String?) -> [String: Any] {
    let (tone, word) = c.status, group = [.needsMe: "needs", .done: "ready", .failed: "ready", .working: "working", .queued: "working"][c.state] ?? "done"
    var o: [String: Any] = ["id": c.id, "title": title(c), "project": (c.project as NSString).lastPathComponent, "model": model(c.model), "group": group, "word": word, "tone": tone.rawValue, "files": c.files.count, "add": c.files.reduce(0) { $0 + $1.additions }, "del": c.files.reduce(0) { $0 + $1.deletions }, "state": c.state.rawValue, "action": c.state == .queued ? "Waiting for a free place" : c.action ?? ""]
    if let s = c.startedAt { o["start"] = s }; if let d = c.decidedAt ?? c.doneAt { o["end"] = d }; if let a = c.ask { o["ask"] = ["id": mark ?? "", "kind": a.kind.rawValue, "text": a.command.isEmpty ? a.questions.first?.question ?? a.reason ?? "" : a.command] }; return o
  }
  nonisolated private static func runs(_ r: RunFacts?) -> Any { r.map { ["exit": Int($0.exitCode), "late": $0.timedOut] as [String: Any] } ?? NSNull() }
  nonisolated static func detail(_ c: Card, _ log: [LogLine], _ stamp: String, _ folder: String, _ mark: String?, _ only: String? = nil) -> [String: Any] {
    var o = row(c, mark); o["keepOnMac"] = Policy.macOnly(c.files) ?? ""; o["got"] = Array((c.sentIds ?? []).suffix(20)); o["request"] = c.request; o["stamp"] = stamp; o["folder"] = folder; o["paths"] = c.files.prefix(200).map { ["path": $0.path, "add": $0.additions, "del": $0.deletions] as [String: Any] }; o["summary"] = c.summary ?? ""; o["answer"] = c.answer ?? ""; o["kind"] = c.kind.rawValue; o["conflicts"] = c.conflicts ?? []; o["overlaps"] = c.overlaps; o["notices"] = c.notices + c.checks.warnings + (c.visual == nil ? [] : ["Before and after pictures are on your Mac"])
    if let p = c.proof, p.state != .waiting { o["proof"] = ["state": p.state.rawValue, "command": p.command, "note": p.note ?? "", "before": runs(p.before), "after": runs(p.after)] as [String: Any] }
    if c.checks.status != .none || c.checks.note != nil { o["check"] = ["state": c.checks.status.rawValue, "command": c.checks.command ?? "", "note": c.checks.note ?? "", "before": c.checks.failedBefore] as [String: Any] }
    if let f = c.failure { o["failure"] = f.message }
    if let a = c.ask { o["ask"] = ["id": mark ?? "", "kind": a.kind.rawValue, "command": a.command, "reason": a.reason ?? "", "risk": a.risk ?? "", "mac": only ?? "", "questions": a.questions.map { q in ["question": q.question, "options": q.options.map { ["label": $0.label, "note": $0.description ?? ""] }] as [String: Any] }] as [String: Any] }
    o["chat"] = ChatLine.of(c, log).suffix(150).map { l in var x: [String: Any] = ["k": l.kind.rawValue, "t": String(l.text.prefix(8000))]; if let m = l.mail { x["mail"] = m.rawValue }; if let i = l.id { x["id"] = i }; return x }
    let steps = LogStep.of(log, request: c.request), from = max(0, steps.count - 200); o["steps"] = steps[from...].enumerated().map { n, s in ["n": from + n, "k": "\(s.kind)", "t": String(s.text.prefix(300)), "bad": s.bad, "more": s.more] as [String: Any] }; return o
  }
  private func read(_ r: Http.Request) async throws -> Http.Reply {
    if r.path == "/api/hello" { return ok() }
    guard let id = r.query["id"], let c = manager.card(id) else { throw No(code: 404, why: "This agent is gone.") }
    switch r.path {
    case "/api/diff":
      let d = await manager.wholeDiff(id), open = Set((r.query["open"] ?? "").split(separator: ",").compactMap { Int($0) }), stamp = stamp(c); return try await background { Http.Reply(body: Self.out(["stamp": stamp, "files": Self.changes(d, open)])) }
    case "/api/more":
      let what = r.query["what"] ?? "", s = store; if let n = Int(what) { return try await background { let l = LogStep.of(s.readLog(id), request: c.request); guard l.indices.contains(n) else { throw No(code: 404, why: "That step is gone.") }; return Http.Reply(body: Self.out(["text": String(l[n].out.map(\.text).joined(separator: "\n").prefix(40_000))])) } }
      guard let t = ["before": c.proof?.before?.output, "after": c.proof?.after?.output, "check": c.checks.output][what] else { throw No(code: 404, why: "Not found.") }; return ok(["text": t.map { $0.isEmpty ? "It printed nothing." : String($0.suffix(40_000)) } ?? "Nothing ran yet."])
    default: throw No(code: 404, why: "Not found.") }
  }
  /// A change, file by file. Secrets are hidden before it is cut into lines, so a key over several lines is found too.
  nonisolated static func changes(_ d: String, _ open: Set<Int>) -> [[String: Any]] {
    var files: [[String: Any]] = [], lines: [[Any]] = [], left = 4000; func end() { if !files.isEmpty { files[files.count - 1]["lines"] = lines }; lines = [] }
    for l in Diff.lines(DiffRow.rows(Secrets.redact(d)), beside: false, open: open) {
      if l.kind == .file { end(); files.append(["path": l.text, "add": l.added, "del": l.removed]); continue }; guard left > 0 else { if left == 0 { lines.append(["n", "The rest is on your Mac"]); left = -1 }; continue }; left -= 1
      switch l.kind { case .note: lines.append(["n", l.text]); case .fold: lines.append(["f", l.hidden, l.fold ?? -1])
      default: guard let s = l.right ?? l.left else { continue }; let long = s.text.count > 1000; lines.append([s.kind == .add ? "a" : s.kind == .del ? "d" : "s", s.number ?? 0, long ? String(s.text.prefix(1000)) + "…" : s.text, long ? [] : s.marks.map { [$0.lowerBound, $0.upperBound] }]) }
    }
    end(); return files
  }

  // ---- what the phone does ----

  /// Something that waits for Face ID. It is fixed before you are asked, works once, and ends by itself.
  private enum Deed { case passkey, allow(String, String), keep(String, String), start(String, Model, String, [String]) }
  private struct Sealed { var deed: Deed, device: String, until: Date }; private var sealed: [String: Sealed] = [:], used: [String: Date] = [:]
  public static let sealLasts = 300.0
  private func seal(_ d: Deed, _ device: Device) -> [String: Any] {
    sealed = sealed.filter { $0.value.until > now() }; if sealed.count > 50 { sealed = [:] }; let c = Data.random(32).url64, u = now().addingTimeInterval(Self.sealLasts); sealed[c] = Sealed(deed: d, device: device.id, until: u); return ["challenge": c, "key": device.key?.id ?? "", "ends": Self.sealLasts, "host": site(device).host]
  }
  /// The address this phone uses. Its passkey only works there.
  private func site(_ d: Device) -> (origin: String, host: String) { d.far ? (place?.origin ?? "", place?.host ?? "") : (origin, look.host) }
  private func open(_ c: String, _ device: Device) throws -> Deed { guard let s = sealed.removeValue(forKey: c), s.device == device.id else { throw No(code: 410, why: "This was already used, or it ran out. Nothing was done.") }; guard s.until > now() else { throw No(code: 410, why: "This ran out. Nothing was done.") }; return s.deed }
  /// Every request has a number of its own, and is only good for a few minutes.
  private func once(_ b: [String: Any], _ d: Device) throws {
    guard let n = b["n"] as? String, (8...80).contains(n.count), let at = (b["at"] as? NSNumber)?.doubleValue else { throw No(code: 400, why: "Nokto did not understand that.") }; guard abs(now().timeIntervalSince1970 - at) < 300 else { throw No(code: 410, why: "This request is too old. Nothing was done.") }
    used = used.filter { now().timeIntervalSince($0.value) < 700 }; guard used.updateValue(now(), forKey: d.id + n) == nil else { throw No(code: 409, why: "This was already sent once.", more: ["again": true]) }
  }
  private func waits(_ id: String, _ ask: String) throws -> (Manager.Agent, Ask) {
    guard let a = manager.agents[id] else { throw No(code: 404, why: "This agent is gone.") }; if let q = a.card.ask, manager.mark(a, q) == ask { return (a, q) }
    if let s = manager.settled[ask] { throw No(code: 409, why: s.yes == nil ? "It was answered." : s.yes! ? "It was allowed." : "It was denied.", more: ["answered": mine[ask] == nil ? "mac" : "phone", "when": s.at]) }; throw No(code: 409, why: "This question is over.", more: ["answered": "over"])
  }
  private var mine: [String: Bool] = [:]
  private func act(_ path: String, _ b: [String: Any], _ d: Device) async throws -> Http.Reply {
    let s = { (k: String) in b[k] as? String ?? "" }, id = s("card"), m = manager
    switch path {
    case "/api/ask":
      try once(b, d); guard d.key != nil else { throw No(code: 409, why: "Set up Face ID first.", more: ["passkey": true]) }
      switch s("do") {
      case "allow": let (a, q) = try waits(id, s("ask")); guard [.permission, .rerun, .site].contains(q.kind) else { throw No(code: 400, why: "There is nothing to allow.") }; try onMac(a, q); return ok(seal(.allow(id, s("ask")), d))
      case "keep": guard let c = m.card(id) else { throw No(code: 404, why: "This agent is gone.") }; guard c.state == .done, c.kind != .explain else { throw No(code: 409, why: c.state == .kept ? "Already kept." : "Only a finished change can be kept.", more: c.state == .kept ? ["answered": "mac", "when": c.decidedAt ?? 0] : [:]) }; guard stamp(c) == s("stamp") else { throw No(code: 409, why: "The result changed since you looked. Look at it again first.") }; if let w = Policy.macOnly(c.files) { throw No(code: 403, why: "Only on your Mac. " + w, more: ["mac": w]) }; return ok(seal(.keep(id, s("stamp")), d))
      case "start":
        guard let p = projects.first(where: { Self.short($0) == s("project") }) else { throw No(code: 404, why: "Open this project in Nokto on your Mac first.") }; guard let x = models.first(where: { $0.key == s("model") }) else { throw No(code: 409, why: "This agent is not ready on your Mac.") }
        let t = s("text").trimmingCharacters(in: .whitespacesAndNewlines), pics = b["photos"] as? [String] ?? []; guard !t.isEmpty, t.count <= 20_000 else { throw No(code: 400, why: "Say what you want first.") }; guard pics.isEmpty || Tools.photos(x) else { throw No(code: 409, why: "\(x.name) cannot look at photos.") }; _ = try items(pics, d.id, use: false); return ok(seal(.start(p, x, t, pics), d))
      default: throw No(code: 400, why: "Nokto did not understand that.") }
    case "/api/do":
      let deed = try open(s("challenge"), d); guard let k = d.key, let c = Data(url64: s("challenge")), let g = b["signed"] as? [String: String], let id = g["id"], let cl = g["client"], let au = g["auth"], let sg = g["sig"], Passkey.check(.init(id: id, client: cl, auth: au, sig: sg), k, challenge: c, origin: site(d).origin, host: site(d).host) else { throw No(code: 403, why: "Face ID did not match. Nothing was done.") }
      switch deed {
      case .allow(let id, let ask): let (a, q) = try waits(id, ask); try onMac(a, q); mine[ask] = true; m.decide(id, q.id, .once); return ok()
      case .keep(let id, let v): guard let c = m.card(id), stamp(c) == v else { throw No(code: 409, why: "The result changed since you looked. Nothing was kept.") }; if let w = Policy.macOnly(c.files) { throw No(code: 403, why: "Only on your Mac. " + w, more: ["mac": w]) }; if let f = try await m.keep(id) { throw No(code: 409, why: "Nothing was changed. These files moved on since the agent started: " + f.joined(separator: ", "), more: ["conflicts": f]) }; return ok()
      case .start(let p, let x, let t, let pics): let c = try await m.start(project: p, request: t, items: items(pics, d.id, use: true), model: x); return ok(["card": c.id])
      case .passkey: throw No(code: 400, why: "Nokto did not understand that.") }
    case "/api/passkey":
      // A phone gets one passkey. For another it has to be paired again, so a stolen login cannot add its own.
      try once(b, d); guard d.key == nil else { throw No(code: 409, why: "Face ID is already set up.") }; return ok(seal(.passkey, d).merging(["user": Data(Self.hash(d.id).utf8).prefix(32).url64]) { a, _ in a })
    case "/api/passkey/done":
      guard case .passkey = try open(s("challenge"), d), d.key == nil, let c = Data(url64: s("challenge")), let k = Passkey.made(id: s("id"), spki: s("spki"), client: s("client"), auth: s("auth"), challenge: c, origin: site(d).origin, host: site(d).host) else { throw No(code: 403, why: "The passkey could not be checked. Try again.") }; change(d.id) { $0.key = k }; refresh(d.id); return ok()
    case "/api/act":
      try once(b, d)
      switch s("do") {
      case "deny": let (_, q) = try waits(id, s("ask")); guard [.permission, .rerun, .site].contains(q.kind) else { throw No(code: 400, why: "There is nothing to deny.") }; mine[s("ask")] = true; m.decide(id, q.id, .deny)
      case "answer":
        let (_, q) = try waits(id, s("ask")); let a = b["answers"] as? [String: String] ?? [:]; guard q.kind == .question, q.questions.allSatisfy({ !(a[$0.question] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }) else { throw No(code: 400, why: "Answer every question first.") }; mine[s("ask")] = true; m.answer(id, q.id, Dictionary(uniqueKeysWithValues: q.questions.map { ($0.question, String(a[$0.question]!.prefix(4000))) }.reduce(into: [String: String]()) { $0[$1.0] = $1.1 }.map { $0 }))
      case "next": let (_, q) = try waits(id, s("ask")); guard q.paused, let n = ["go": Manager.Next.go, "wrap": .wrap, "stop": .stop][s("next")] else { throw No(code: 400, why: "This agent is not paused.") }; await m.unpause(id, n)
      case "stop": guard let c = m.card(id), [.working, .needsMe].contains(c.state) else { throw No(code: 409, why: "It had already stopped.") }; await m.stop(id)
      case "toss": guard let c = m.card(id), ![.kept, .tossed].contains(c.state) else { throw No(code: 409, why: "It was already decided on your Mac.") }; try await m.toss(id)
      case "undo": guard m.card(id)?.state == .kept else { throw No(code: 409, why: "There is no Keep to undo.") }; try await m.undo(id)
      case "held": try m.sendHeld(id)
      default: throw No(code: 400, why: "Nokto did not understand that.") }
      return ok()
    case "/api/send":
      // The number of the message stays the same when you press Retry, so it can never arrive twice.
      let n = s("n"), t = s("text"), pics = b["photos"] as? [String] ?? []; guard (8...80).contains(n.count), let at = (b["at"] as? NSNumber)?.doubleValue, abs(now().timeIntervalSince1970 - at) < 300 else { throw No(code: 410, why: "This message is too old. Send it again.") }; guard !t.isEmpty, t.count <= 20_000 else { throw No(code: 400, why: "The message is empty or too long.") }
      guard let c = m.card(id) else { throw No(code: 404, why: "This agent is gone.") }; if c.sentIds?.contains(n) == true { return ok(["mail": try await m.send(id, t, as: n).rawValue, "again": true]) }; guard pics.isEmpty || Tools.photos(c.model) else { throw No(code: 409, why: "\(c.model.name) cannot look at photos.") }
      return ok(["mail": try await m.send(id, t, as: n, items: items(pics, d.id, use: true)).rawValue])
    case "/api/push":
      try once(b, d); if let off = b["mute"] as? [String] { change(d.id) { $0.mute = off.filter { ["needs", "ready", "failed"].contains($0) } } }
      if b["off"] as? Bool == true { change(d.id) { $0.push = nil } } else if let p = b["place"] as? [String: String] { let q = Push.Place(endpoint: p["endpoint"] ?? "", p256dh: p["p256dh"] ?? "", auth: p["auth"] ?? ""); guard Push.fine(q) else { throw No(code: 400, why: "Nokto cannot send to this address.") }; change(d.id) { $0.push = q } }; refresh(d.id); return ok()
    case "/api/leave": remove(d.id); return ok([String: Any](), [("Set-Cookie", "__Host-nokto=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0")])
    default: throw No(code: 404, why: "Not found.") }
  }
  private func refresh(_ device: String) { for l in lines.values where l.device == device { push(l) } }

  // ---- photos ----

  private var photos: [String: (file: String, device: String, at: Date)] = [:]
  /// Read and written again as a plain picture, so a file that only looks like one goes no further, and where it was taken is gone.
  private func take(_ d: Data, _ device: String) async throws -> String {
    for (k, p) in photos where now().timeIntervalSince(p.at) > 3600 { try? FileManager.default.removeItem(atPath: p.file); photos[k] = nil }; guard photos.count < 20, d.count <= 12_000_000 else { throw No(code: 413, why: "That photo is too large.") }
    let dir = store.home + "/phone/photos", id = Data.random(12).url64, f = dir + "/" + id + ".png"; try await background { guard let p = Picture.clean(d) else { throw No(code: 400, why: "Nokto cannot read that photo.") }; try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try p.write(to: URL(fileURLWithPath: f)) }; photos[id] = (f, device, now()); return id
  }
  private func items(_ ids: [String], _ device: String, use: Bool) throws -> [Item] {
    guard ids.count <= 4 else { throw No(code: 400, why: "Four photos at most.") }; let l = try ids.map { i -> Item in guard let p = photos[i], p.device == device else { throw No(code: 410, why: "A photo is gone. Add it again.") }; var x = Item(kind: .element, label: "Photo from my phone", text: "A photo or screenshot I added from my phone."); x.image = p.file; return x }; if use { ids.forEach { photos[$0] = nil } }; return l
  }

  // ---- news ----

  private var key: P256.Signing.PrivateKey?, tokens: [String: (String, Date)] = [:]
  private var vapid: P256.Signing.PrivateKey { if let key { return key }; if let d = saved.vapid, let k = try? P256.Signing.PrivateKey(rawRepresentation: d) { key = k; return k }; let k = P256.Signing.PrivateKey(); key = k; saved.vapid = k.rawRepresentation; save(); return k }
  /// Fixed words only. No project, file, command or text of yours is ever in them.
  static let words = ["needs": ("Needs you", "An agent has a question for you"), "ready": ("Ready", "A result is ready to look at"), "failed": ("Failed", "An agent could not finish")]
  static func payload(_ kind: String, _ card: String, _ origin: String, _ far: Bool = false) -> Data { let (t, b) = words[kind]!; return (try? JSONSerialization.data(withJSONObject: ["web_push": 8030, "notification": ["title": t, "body": b, "navigate": origin + (far ? "/#a=" : "/?a=") + card, "tag": card]] as [String: Any], options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data() }
  private func news(_ c: Card, _ a: Manager.Attention) {
    let kind: String; switch a { case .needsMe, .stuck: kind = "needs"; case .done: kind = "ready"; case .failed: kind = "failed"; case .budget: return }
    for d in saved.devices where d.ok && !d.mute.contains(kind) { guard let p = d.push, Push.fine(p), let u = URL(string: p.endpoint), let sealed = try? Push.seal(Self.payload(kind, c.id, site(d).origin, d.far), p), let t = try? token(u) else { continue }
      var r = URLRequest(url: u); r.httpMethod = "POST"; r.httpBody = sealed; for (k, v) in ["TTL": "3600", "Urgency": "high", "Content-Encoding": "aes128gcm", "Content-Type": "application/octet-stream", "Topic": Self.short(c.id), "Authorization": "vapid t=\(t), k=\(vapid.publicKey.x963Representation.url64)"] { r.setValue(v, forHTTPHeaderField: k) }
      Task { [post] in if let n = try? await post(r), n == 404 || n == 410 { self.change(d.id) { if $0.push == p { $0.push = nil } } } } }
  }
  private func token(_ u: URL) throws -> String { let h = u.host ?? ""; if let t = tokens[h], now().timeIntervalSince(t.1) < 6 * 3600 { return t.0 }; let t = try Push.token(u, vapid, now: now()); tokens[h] = (t, now()); return t }
  private static func post(_ r: URLRequest) async throws -> Int { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 20; c.httpAdditionalHeaders = ["User-Agent": "Nokto"]; let s = URLSession(configuration: c); defer { s.finishTasksAndInvalidate() }; return ((try await s.data(for: r)).1 as? HTTPURLResponse)?.statusCode ?? 0 }
}
