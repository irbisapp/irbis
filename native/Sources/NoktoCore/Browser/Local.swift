import Foundation

/// Web addresses: what counts as this Mac, and what you meant when you typed one.
public enum Address {
  private static let bare = Rx(#"^(\d{2,5})(/.*)?$"#), scheme = Rx(#"^[a-zA-Z][a-zA-Z0-9+.-]*://"#), odd = Rx(#"^(javascript|data|file|blob|about|vbscript):"#, .caseInsensitive)
  /// "5173", "localhost:3000/cart" and full addresses. Only web pages, never files or scripts.
  public static func parse(_ typed: String, base: URL? = nil) -> URL? {
    let s = typed.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty, !s.contains(where: \.isWhitespace), !odd.test(s) else { return nil }
    if s.hasPrefix("/"), !s.hasPrefix("//") { return base.flatMap { URL(string: s, relativeTo: $0)?.absoluteURL } }
    var t = s; if let m = bare.match(s) { t = "http://localhost:\(m[1]!)\(m[2] ?? "")" } else if !scheme.test(s) { let host = s.split(separator: "/")[0].split(separator: ":")[0].lowercased(); t = (local(String(host)) || s.hasPrefix("[::1]") ? "http://" : "https://") + s }
    guard var c = URLComponents(string: t), ["http", "https"].contains(c.scheme?.lowercased() ?? ""), let h = c.host, !h.isEmpty else { return nil }; if h == "0.0.0.0" { c.host = "localhost" }; if c.path.isEmpty { c.path = "/" }; c.user = nil; c.password = nil; return c.url
  }
  public static func local(_ host: String) -> Bool { let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")); return ["localhost", "127.0.0.1", "::1", "0.0.0.0"].contains(h) || h.hasSuffix(".localhost") }
  public static func local(_ u: URL) -> Bool { u.host.map(local) ?? false }
  /// True when a server on this Mac answers there. Blocks for a moment.
  public static func answers(_ port: Int) -> Bool { Manager.taken(port) }
  /// What a yes is remembered for: a site, or one port on this Mac.
  public static func place(_ u: URL) -> String { let h = u.host?.lowercased() ?? ""; return local(h) ? "localhost:\(u.port ?? (u.scheme == "https" ? 443 : 80))" : (h.contains(":") && !h.hasPrefix("[") ? "[\(h)]" : h) + (u.port.map { ":\($0)" } ?? "") }
  /// Short enough for a button.
  public static func short(_ u: URL) -> String { place(u).replacingOccurrences(of: ":80", with: "", options: [.anchored, .backwards]) + (u.path == "/" ? "" : u.path) }
  private static let server = Rx(#"https?://(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1?\]):(\d{2,5})[^\s"'<>)\]|│]*"#)
  /// The servers a program says it started, newest last.
  public static func servers(_ text: String) -> [URL] { guard text.contains("://") else { return [] }; var out: [URL] = []; for m in server.all(text) { if let u = parse(m[0]!.replacingOccurrences(of: "[::]", with: "localhost").trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))) { out.removeAll { place($0) == place(u) }; out.append(u) } }; return out }
}

/// How a project's own web server is started, on a port Nokto chooses.
public enum Serve {
  private static let takesPort = Rx(#"\b(vite|astro|svelte-kit|webpack(-dev-server| serve)|ng serve|ng s|storybook|parcel|serve|http-server|remix vite:dev|nuxi?|vue-cli-service)\b"#), next = Rx(#"\bnext (dev|start)\b"#), fixed = Rx(#"(--port|\s-p)[ =]?\d+"#)
  /// `$PORT` stays a word in it, because the port differs from run to run.
  public static func detect(_ d: String) -> String? {
    let s = Checks.scripts(d); if let k = ["dev", "start", "serve", "preview"].first(where: { s[$0] != nil }), let body = s[k] {
      let pm = Checks.manager(d), run = pm == "npm" ? "npm run \(k)" : "\(pm) run \(k)", dash = pm == "npm" ? " --" : ""
      if fixed.test(body) || next.test(body) { return "\(run)\(dash) \(next.test(body) ? "-p" : "--port") $PORT" }
      return takesPort.test(body) ? "\(run)\(dash) --port $PORT" : run }
    if Disk.has(d + "/manage.py") { return "python3 manage.py runserver $PORT" }
    return Disk.has(d + "/index.html") ? "nokto serve $PORT" : nil
  }
  /// The command with what it really runs, so a yes does not cover a script that was changed later.
  static func key(_ command: String, _ d: String) -> String { let s = Checks.scripts(d); return command + "\n" + ["dev", "start", "serve", "preview"].filter { command.contains("run \($0)") }.compactMap { s[$0] }.joined(separator: "\n") }
}

/// One running web server of an agent's copy.
final class Server {
  let port: Int; private let t: Tracked, lock = NSLock(); private var out = Data()
  init(_ command: String, cwd: String, env: [String: String], owner: String, port: Int, fence: String? = nil) throws {
    self.port = port; var e = env; e["PORT"] = String(port); e["HOST"] = "127.0.0.1"; e["BROWSER"] = "none"; e["NO_COLOR"] = "1"; e["FORCE_COLOR"] = "0"; var add: (Data) -> Void = { _ in }
    let c = try Fence.wrap(["/bin/zsh", "-c", command], root: fence, also: []); t = try Tracked(c[0], Array(c.dropFirst()), cwd: cwd, env: e, owner: owner, out: { add($0) }, err: { add($0) }, exit: { _ in }); t.closeInput(); add = { [weak self] d in guard let self else { return }; self.lock.lock(); self.out.append(d); if self.out.count > 60_000 { self.out = Data(self.out.suffix(40_000)) }; self.lock.unlock() }
  }
  var tail: String { lock.lock(); defer { lock.unlock() }; return Secrets.redact(String(decoding: out, as: UTF8.self)).components(separatedBy: "\n").suffix(12).joined(separator: "\n") }
  var alive: Bool { !t.exited }
  /// Blocks until something answers on the port.
  func ready(_ seconds: Double = 60) throws {
    let end = Date().addingTimeInterval(seconds); while Date() < end { if Manager.taken(port) { return }; if t.exited { usleep(200_000); throw Problem("The server ended by itself.\n\(tail)") }; usleep(80_000) }
    throw Problem("The server did not answer on port \(port) in \(Int(seconds)) seconds.\n\(tail)")
  }
  func stop() { t.stop() }
}
