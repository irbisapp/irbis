import Foundation
import Network

/// A small web server that only this Mac can reach. Tailscale stands in front of it.
final class Http {
  struct Request { var method: String, path: String, query: [String: String], headers: [String: String], body: Data
    /// Only set by the relay's side: the key the phone proved it has.
    var peer: Data? = nil
    func cookie(_ n: String) -> String? { (headers["cookie"] ?? "").components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix(n + "=") }.map { String($0.dropFirst(n.count + 1)) } } }
  struct Reply { var code = 200, type = "application/json", headers: [(String, String)] = [], body = Data()
    /// Set for a reply that stays open. It gets the line to write to.
    var live: ((Line) -> Void)? = nil }
  /// An open reply. `closed` is called once, from any side.
  final class Line {
    private let out: (Data, @escaping (Error?) -> Void) -> Void, cut: () -> Void; private var closed: () -> Void = {}; private let lock = NSLock(); private var over = false, waiting = 0
    init(out o: @escaping (Data, @escaping (Error?) -> Void) -> Void, cut c: @escaping () -> Void) { out = o; cut = c }
    /// Called once, at once when it is closed already.
    func onClose(_ f: @escaping () -> Void) { lock.lock(); let was = over; if !was { closed = f }; lock.unlock(); if was { f() } }
    /// A phone that stopped reading is let go instead of piling up memory.
    func send(_ s: String) { let d = Data(s.utf8); lock.lock(); waiting += d.count; let full = waiting > 4_000_000; lock.unlock(); if full { return close() }; out(d) { [weak self] e in guard let self else { return }; self.lock.lock(); self.waiting -= d.count; self.lock.unlock(); if e != nil { self.close() } } }
    /// The last words, then nothing more.
    func end(_ s: String) { out(Data(s.utf8)) { [self] _ in close() } }
    func close() { lock.lock(); let was = over; over = true; let f = closed; closed = {}; lock.unlock(); if !was { cut(); f() } }
  }
  static let mostHead = 32_000, mostBody = 16_000_000, most = 64
  private let listener: NWListener, q = DispatchQueue(label: "nokto.phone"), answer: (Request) async -> Reply; private var open: [ObjectIdentifier: NWConnection] = [:]; private(set) var port: UInt16 = 0
  /// Blocks until it listens on 127.0.0.1, on a free port.
  init(_ f: @escaping (Request) async -> Reply) throws {
    answer = f; let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); p.acceptLocalOnly = true; listener = try NWListener(using: p); let s = DispatchSemaphore(value: 0); var bad: NWError?
    listener.stateUpdateHandler = { switch $0 { case .ready: s.signal(); case .failed(let e): bad = e; s.signal(); default: break } }; listener.newConnectionHandler = { [weak self] in self?.take($0) }; listener.start(queue: q)
    guard s.wait(timeout: .now() + 5) == .success, bad == nil, let n = listener.port?.rawValue else { listener.cancel(); throw Problem("Nokto could not open a port on this Mac.") }; port = n
  }
  func stop() { listener.cancel(); q.sync { for c in open.values { c.cancel() }; open = [:] } }
  private func take(_ c: NWConnection) {
    guard open.count < Self.most else { return c.cancel() }; let k = ObjectIdentifier(c); open[k] = c; c.stateUpdateHandler = { [weak self] in switch $0 { case .failed, .cancelled: self?.open[k] = nil; default: break } }
    c.start(queue: q); let late = DispatchWorkItem { c.cancel() }; q.asyncAfter(deadline: .now() + 30, execute: late); read(c, Data(), late)
  }
  private func read(_ c: NWConnection, _ had: Data, _ late: DispatchWorkItem) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 256_000) { [weak self] d, _, end, e in
      guard let self, e == nil else { return c.cancel() }; let all = had + (d ?? Data())
      switch Self.parse(all) {
      case .more: if end { c.cancel() } else { self.read(c, all, late) }
      case .bad(let n): self.send(c, Reply(code: n))
      case .ok(let r): late.cancel(); Task { let a = await self.answer(r); self.q.async { self.send(c, a) } }
      }
    }
  }
  enum Parsed { case more, bad(Int), ok(Request) }
  static func parse(_ d: Data) -> Parsed {
    guard let e = d.range(of: Data("\r\n\r\n".utf8)) else { return d.count > mostHead ? .bad(431) : .more }; guard e.lowerBound - d.startIndex <= mostHead, let head = String(data: d[d.startIndex..<e.lowerBound], encoding: .utf8) else { return .bad(400) }
    var l = head.components(separatedBy: "\r\n"); let first = l.removeFirst().components(separatedBy: " "); guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { return .bad(400) }; var h: [String: String] = [:]
    // A header sent twice could mean one thing to Tailscale and another here.
    for x in l { guard let i = x.firstIndex(of: ":"), i != x.startIndex, !x.hasPrefix(" "), !x.hasPrefix("\t") else { return .bad(400) }; let k = x[..<i].lowercased(), v = x[x.index(after: i)...].trimmingCharacters(in: .whitespaces); if let o = h[k] { if k == "cookie" { h[k] = o + "; " + v } else if ["host", "origin", "content-length", "tailscale-user-login"].contains(k) { return .bad(400) } else { h[k] = o + ", " + v } } else { h[k] = v } }
    guard h["transfer-encoding"] == nil else { return .bad(411) }; let size = h["content-length"] ?? "0"; guard let n = Int(size), n >= 0, size.allSatisfy(\.isNumber) else { return .bad(400) }; guard n <= mostBody else { return .bad(413) }; let have = d.endIndex - e.upperBound; if have < n { return .more }; guard have == n else { return .bad(400) }
    guard let u = URLComponents(string: "http://x" + first[1]) else { return .bad(400) }; return .ok(Request(method: first[0], path: u.path, query: Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }, headers: h, body: d.subdata(in: e.upperBound..<d.endIndex)))
  }
  private static let words = [200: "OK", 304: "Not Modified", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 409: "Conflict", 410: "Gone", 411: "Length Required", 413: "Content Too Large", 421: "Misdirected Request", 429: "Too Many Requests", 431: "Headers Too Large", 503: "Unavailable"]
  /// Sent with everything. No outside script, style, picture or connection, no frame around it, and no text that could become code.
  static let guards = [("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob:; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; require-trusted-types-for 'script'; trusted-types nokto"), ("X-Content-Type-Options", "nosniff"), ("X-Frame-Options", "DENY"), ("Referrer-Policy", "no-referrer"), ("Cross-Origin-Opener-Policy", "same-origin"), ("Cross-Origin-Resource-Policy", "same-origin"), ("Permissions-Policy", "camera=(), microphone=(), geolocation=()"), ("Strict-Transport-Security", "max-age=31536000")]
  private func send(_ c: NWConnection, _ r: Reply) {
    var h = "HTTP/1.1 \(r.code) \(Self.words[r.code] ?? "Error")\r\nContent-Type: \(r.type)\r\nConnection: close\r\n"; for (k, v) in Self.guards + r.headers { h += "\(k): \(v)\r\n" }; if !r.headers.contains(where: { $0.0 == "Cache-Control" }) { h += "Cache-Control: no-store\r\n" }
    guard let live = r.live else { return c.send(content: Data((h + "Content-Length: \(r.body.count)\r\n\r\n").utf8) + r.body, isComplete: true, completion: .contentProcessed { _ in c.cancel() }) }
    let l = Line(out: { d, done in c.send(content: d, completion: .contentProcessed { done($0) }) }, cut: { c.cancel() }), k = ObjectIdentifier(c); c.stateUpdateHandler = { [weak self] in switch $0 { case .failed, .cancelled: self?.open[k] = nil; l.close(); default: break } }
    // Notices when the other side goes away.
    func watch() { c.receive(minimumIncompleteLength: 1, maximumLength: 1000) { _, _, end, e in if end || e != nil { l.close() } else { watch() } } }; watch(); l.send(h + "X-Accel-Buffering: no\r\n\r\n"); live(l)
  }
}
