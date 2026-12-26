import CryptoKit
import Foundation

/// The other way to your phone: both sides connect out to a relay, which passes on what it cannot read. This Mac opens no port, and while the phone is off there is no connection at all.
final class Relay: NSObject, URLSessionWebSocketDelegate {
  /// Where the relay is, and the address of the phone's page.
  struct Place: Equatable { var socket: String, origin: String; var host: String { URL(string: origin)?.host ?? "" } }
  /// This Mac's two keys: one the phone knows it by, and one the room at the relay is named after.
  struct Keys: Codable, Equatable {
    var lock = Noise.Key().rawRepresentation, name = Curve25519.Signing.PrivateKey().rawRepresentation
    var mac: String { (try? Noise.Key(rawRepresentation: lock).publicKey.rawRepresentation.url64) ?? "" }
    private var signer: Curve25519.Signing.PrivateKey? { try? .init(rawRepresentation: name) }
    var room: String { signer.map { Data(SHA256.hash(data: $0.publicKey.rawRepresentation)).url64 } ?? "" }
    func proof(_ said: String) -> String? { signer.flatMap { k in (try? k.signature(for: Data("nokto-relay-1\n\(room)\n\(said)".utf8))).map { #"{"key":"\#(k.publicKey.rawRepresentation.url64)","sig":"\#($0.url64)"}"# } } }
  }
  static func prologue(_ room: String) -> Data { Data("nokto-phone-1\n\(room)".utf8) }
  /// One phone on the line. `session` is there once the lock is set.
  private final class Guest { var session: Noise.Session?, parts: [UInt32: Data] = [:], size = 0, lines: [UInt32: Http.Line] = [:], known = false }
  private static let chunk = Noise.most - 16 - 5, guests = 16, asks = 32
  private let keys: Keys, place: Place, answer: (Http.Request) async -> Http.Reply, knows: (Data) async -> Bool, up: () -> Void, down: (String) -> Void
  private let q = DispatchQueue(label: "nokto.relay"), lock: Noise.Key; private var net: URLSession!, task: URLSessionWebSocketTask?, open: [UInt32: Guest] = [:], over = false, ready = false, pulse: DispatchSourceTimer?, waiting = 0
  /// `up` and `down` come at most once each, on any thread. After `down` this one is done.
  init(_ k: Keys, _ p: Place, knows n: @escaping (Data) async -> Bool, answer f: @escaping (Http.Request) async -> Http.Reply, up u: @escaping () -> Void, down d: @escaping (String) -> Void) throws {
    keys = k; place = p; answer = f; knows = n; up = u; down = d; lock = try Noise.Key(rawRepresentation: k.lock); super.init(); guard let url = URL(string: p.socket + "/mac/" + k.room), url.scheme == "wss" || url.host == "127.0.0.1" else { throw Problem("The address of the relay is wrong.") }
    let c = URLSessionConfiguration.ephemeral; c.httpCookieStorage = nil; c.httpAdditionalHeaders = ["User-Agent": "Nokto"]; c.timeoutIntervalForRequest = 15; let o = OperationQueue(); o.underlyingQueue = q; o.maxConcurrentOperationCount = 1; net = URLSession(configuration: c, delegate: self, delegateQueue: o)
    let t = net.webSocketTask(with: url); t.maximumMessageSize = Noise.most + 64; task = t; t.resume(); listen(); q.asyncAfter(deadline: .now() + 20) { [weak self] in if let self, !self.ready { self.end("The relay did not answer.") } }
  }
  /// Hangs up on everyone at once.
  func stop() { q.sync { finish() } }
  private func finish() { guard !over else { return }; over = true; pulse?.cancel(); pulse = nil; let l = open.values.flatMap { Array($0.lines.values) }; open = [:]; for x in l { x.close() }; task?.cancel(with: .goingAway, reason: nil); task = nil; net.finishTasksAndInvalidate() }
  private func end(_ why: String) { guard !over else { return }; finish(); down(why) }
  /// Lets go of one phone, once its last words are out.
  func drop(_ who: @escaping (Data) -> Bool) { q.asyncAfter(deadline: .now() + 0.4) { [weak self] in guard let self else { return }; for (n, g) in self.open where g.session.map({ who($0.peer) }) == true { self.cut(n) } } }
  /// Asks if the line still works, and gives up when nothing comes back.
  func poke(_ wait: Double = 5) { q.async { [weak self] in self?.ping(wait) } }
  private func ping(_ wait: Double) { guard let t = task else { return }; var back = false; t.sendPing { [weak self] e in self?.q.async { if e == nil { back = true } } }; q.asyncAfter(deadline: .now() + wait) { [weak self] in if let self, !back, self.task === t { self.end("The relay stopped answering.") } } }

  func urlSession(_ s: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith c: URLSessionWebSocketTask.CloseCode, reason: Data?) { end(c.rawValue == 4409 ? "Another Nokto took this place at the relay." : "The relay hung up.") }
  func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { end("The relay cannot be reached. Is this Mac online?") }
  private func listen() { task?.receive { [weak self] r in self?.q.async { guard let self, !self.over else { return }; switch r { case .failure: self.end("The relay cannot be reached. Is this Mac online?"); case .success(let m): self.hear(m); self.listen() } } } }
  private func hear(_ m: URLSessionWebSocketTask.Message) {
    switch m {
    case .string(let s):
      if s == "ok" { guard !ready else { return }; ready = true; let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now() + 50, repeating: 50, leeway: .seconds(10)); t.setEventHandler { [weak self] in self?.ping(20) }; t.resume(); pulse = t; up() }
      else if !ready, s.count < 100, let p = keys.proof(s) { task?.send(.string(p)) { _ in } } else { end("The relay said something strange.") }
    case .data(let d):
      guard ready, d.count >= 5 else { return }; let d = Data(d), n = d[1..<5].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
      switch d[0] {
      case 1: guard open[n] == nil, open.count < Self.guests else { return cut(n) }; let g = Guest(); open[n] = g; q.asyncAfter(deadline: .now() + 30) { [weak self, weak g] in if let self, let g, self.open[n] === g, !g.known { self.cut(n) } }
      case 2: guard let g = open[n] else { return cut(n) }; if !take(Data(d.dropFirst(5)), n, g) { cut(n) }
      case 3: leave(n)
      default: break }
    @unknown default: break }
  }
  private func leave(_ n: UInt32) { guard let g = open.removeValue(forKey: n) else { return }; for l in g.lines.values { l.close() } }
  private func cut(_ n: UInt32) { put(3, n, Data()); leave(n) }
  private func put(_ kind: UInt8, _ n: UInt32, _ d: Data, _ done: @escaping (Error?) -> Void = { _ in }) { guard let task else { return done(Problem("closed")) }; task.send(.data(Data([kind]) + Self.four(n) + d), completionHandler: done) }
  private static func four(_ n: UInt32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }

  // ---- inside the lock ----

  /// False means it did not open. Then this phone is let go, and has to begin again.
  private func take(_ d: Data, _ n: UInt32, _ g: Guest) -> Bool {
    guard g.session != nil else { guard let a = try? Noise.answer(d, me: lock, prologue: Self.prologue(keys.room)), a.said.isEmpty else { return false }; g.session = a.session; put(2, n, a.reply); let p = a.session.peer; Task { let k = await knows(p); q.async { if k { g.known = true } } }; return true }
    guard let p = try? g.session!.get.open(d), p.count >= 5 else { return false }; let id = p[1..<5].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }, last = p[0] & 1 == 1
    // A phone that hangs up one of its open lines.
    if p[0] & 2 == 2 { g.lines.removeValue(forKey: id)?.close(); return true }
    g.size += p.count - 5; guard g.size <= Http.mostBody + 70_000, g.parts[id] != nil || g.parts.count < Self.asks else { return false }; g.parts[id, default: Data()].append(p.dropFirst(5)); guard last, let all = g.parts.removeValue(forKey: id) else { return true }; g.size -= all.count
    guard let (h, body) = Self.split(all), let m = h["m"] as? String, let path = h["path"] as? String, path.hasPrefix("/api/"), path.count < 4000, let u = URLComponents(string: "http://x" + path) else { return false }
    var r = Http.Request(method: m, path: u.path, query: Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }, headers: ["content-type": h["type"] as? String ?? "", "user-agent": String((h["agent"] as? String ?? "").prefix(300))], body: body); r.peer = g.session!.peer
    Task { let a = await answer(r); q.async { self.reply(a, id, n, g) } }; return true
  }
  private func reply(_ a: Http.Reply, _ id: UInt32, _ n: UInt32, _ g: Guest) {
    guard open[n] === g else { return }; if a.code == 200 { g.known = true }; guard let live = a.live else { return say(["code": a.code], a.body, id, n, g) }
    guard g.lines.count < 8 else { return say(["code": 429], Data(), id, n, g) }; say(["code": 200, "live": true], Data(), id, n, g)
    let l = Http.Line(out: { [weak self] d, done in self?.q.async { guard let self, self.open[n] === g else { return done(Problem("closed")) }; self.say([:], d, id, n, g, done) } }, cut: { [weak self] in self?.q.async { guard let self, self.open[n] === g else { return }; g.lines[id] = nil; self.say(["end": true], Data(), id, n, g) } }); g.lines[id] = l; live(l)
  }
  /// A message is a short head and a body, cut into pieces that fit the lock.
  private func say(_ head: [String: Any], _ body: Data, _ id: UInt32, _ n: UInt32, _ g: Guest, _ done: @escaping (Error?) -> Void = { _ in }) {
    let h = (try? JSONSerialization.data(withJSONObject: head)) ?? Data("{}".utf8), all = Self.four(UInt32(h.count)) + h + body; var at = 0
    repeat { let to = min(all.count, at + Self.chunk), last = to == all.count; guard let s = try? g.session!.send.seal(Data([last ? 1 : 0]) + Self.four(id) + all[at..<to]) else { cut(n); return done(Problem("closed")) }; put(2, n, s, last ? done : { _ in }); at = to } while at < all.count
  }
  private static func split(_ d: Data) -> ([String: Any], Data)? { let d = Data(d); guard d.count >= 4 else { return nil }; let n = Int(d[0..<4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }); guard n <= 8000, d.count >= 4 + n, let h = (try? JSONSerialization.jsonObject(with: d[4..<(4 + n)])) as? [String: Any] else { return nil }; return (h, Data(d[(4 + n)...])) }
}
