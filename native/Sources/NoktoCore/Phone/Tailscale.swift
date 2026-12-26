import Foundation

/// Your own Tailscale, asked through its command line tool. Nokto only ever adds one private address for its own port, and takes it away again.
public final class Tailscale {
  public enum State: Equatable { case missing, off, signedOut, noHttps, noUser, ready }
  public struct Look: Equatable { public var state: State, host = "", login = "", name = "" }
  private static let places = ["/Applications/Tailscale.app/Contents/MacOS/Tailscale", "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale"]
  let bin: String?; /// Where the running `serve` is written down, for the start after a crash.
  var note: String?; private var run: Process?; private let lock = NSLock()
  public init(_ b: String? = nil) { bin = b ?? Self.places.first { FileManager.default.isExecutableFile(atPath: $0) } }
  private var env: [String: String] { ShellEnv.clean().merging(["TAILSCALE_BE_CLI": "1"]) { $1 } }
  private func ask(_ a: [String]) -> [String: Any]? { bin.flatMap { try? Exec.run($0, a, cwd: "/", env: env, timeout: 10) }.flatMap { (try? JSONSerialization.jsonObject(with: $0.out)) as? [String: Any] } }
  /// Blocks.
  public func look() -> Look { guard bin != nil else { return Look(state: .missing) }; guard let s = ask(["status", "--json"]) else { return Look(state: .off) }; return Self.read(s) }
  static func read(_ s: [String: Any]) -> Look {
    let b = s["BackendState"] as? String; if b == "NeedsLogin" || b == "NoState" { return Look(state: .signedOut) }; guard b == "Running", let me = s["Self"] as? [String: Any] else { return Look(state: .off) }
    let host = (me["DNSName"] as? String ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")), id = (me["UserID"] as? NSNumber)?.stringValue ?? "", login = ((s["User"] as? [String: Any])?[id] as? [String: Any])?["LoginName"] as? String ?? "", l = Look(state: .ready, host: host, login: login, name: me["HostName"] as? String ?? "")
    let fits = host.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)+$"#, options: .regularExpression) != nil, with = { (x: State) in var c = l; c.state = x; return c }; if login.isEmpty || login == "tagged-devices" { return with(.noUser) }; if !fits || (s["CertDomains"] as? [String] ?? []).isEmpty { return with(.noHttps) }; return l
  }
  /// What is served now. Entries of a `serve` that runs in front sit one level deeper.
  private static func parts(_ s: [String: Any]) -> [[String: Any]] { [s] + ((s["Foreground"] as? [String: Any])?.values.compactMap { $0 as? [String: Any] } ?? []) }
  static func funnel(_ s: [String: Any], _ port: Int) -> Bool { parts(s).contains { ($0["AllowFunnel"] as? [String: Any] ?? [:]).contains { $0.key.hasSuffix(":\(port)") && $0.value as? Bool == true } } }
  static func taken(_ s: [String: Any], _ port: Int) -> Bool { parts(s).contains { ($0["TCP"] as? [String: Any])?["\(port)"] != nil } }
  public static let ports = [443, 8443, 10443]
  /// The first of the usual ports nothing else uses, so your own addresses are never touched. Blocks.
  func free(_ want: Int? = nil) -> Int? { let s = ask(["serve", "status", "--json"]) ?? [:]; return (want.map { [$0] } ?? Self.ports).first { !Self.taken(s, $0) && !Self.funnel(s, $0) } }
  static func command(_ port: Int, to: UInt16) -> [String] { ["serve", "--https=\(port)", "http://127.0.0.1:\(to)"] }
  /// Runs in front, so the address goes away with it. Blocks until it is served. `page` gets a web page of Tailscale that wants your yes first.
  func serve(_ port: Int, to: UInt16, page: @escaping (URL) -> Void, ended: @escaping () -> Void) throws {
    guard let bin else { throw Problem("Tailscale is not installed.") }; sweep(); var said = "", shown = false; let l = NSLock(), t = Process(), pipe = Pipe()
    t.executableURL = URL(fileURLWithPath: bin); t.arguments = Self.command(port, to: to); t.environment = env; t.standardInput = FileHandle.nullDevice; t.standardOutput = pipe; t.standardError = pipe
    pipe.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }; l.lock(); said = String((said + String(decoding: d, as: UTF8.self)).suffix(4000)); let u = shown ? nil : Self.page(said); if u != nil { shown = true }; l.unlock(); if let u { page(u) } }
    t.terminationHandler = { _ in ended() }; try t.run(); if let note, let r = Self.row(t.processIdentifier) { try? FileManager.default.createDirectory(atPath: (note as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? "\(r.pid) \(r.start)".write(toFile: note, atomically: true, encoding: .utf8) }; lock.lock(); run = t; lock.unlock()
    for n in 0..<400 {
      if !t.isRunning { usleep(100_000); l.lock(); defer { l.unlock() }; throw Problem("Tailscale did not serve Nokto. " + shorten(said, 240)) }; let s = ask(["serve", "status", "--json"]) ?? [:]
      if Self.funnel(s, port) { stop(); throw Problem("Funnel is on for port \(port), which would put Nokto on the open internet. Turn it off in Tailscale first.") }; if Self.taken(s, port) { return }; usleep(n < 20 ? 300_000 : 2_000_000)
    }
    stop(); throw Problem("Tailscale took too long.")
  }
  private static func row(_ pid: pid_t) -> Procs.Row? { Procs.table().first { $0.pid == pid } }
  /// Ends what a crashed Nokto left behind: the same process, started at the same moment, whose Nokto is gone.
  func sweep() {
    guard let note, let w = (try? String(contentsOfFile: note, encoding: .utf8))?.split(separator: " "), w.count == 2, let pid = pid_t(w[0]), let start = Double(w[1]) else { return }
    let left = { Self.row(pid).map { $0.start == start && $0.ppid == 1 } ?? false }; if left() { kill(pid, SIGINT); for _ in 0..<40 where left() { usleep(50_000) }; if left() { kill(pid, SIGKILL) }; unlink(note) } else if Self.row(pid)?.start != start { unlink(note) }
  }
  var serving: Bool { lock.lock(); defer { lock.unlock() }; return run?.isRunning == true }
  private static let link = Rx(#"https://login\.tailscale\.com/[A-Za-z0-9/_?=&.-]+"#); private static func page(_ s: String) -> URL? { link.match(s)?[0].flatMap(URL.init(string:)) }
  /// Blocks until the address is gone.
  public func stop() { lock.lock(); let t = run; run = nil; lock.unlock(); defer { if t != nil, let note { unlink(note) } }; guard let t, t.isRunning else { return }; t.interrupt(); for n in 0..<60 where t.isRunning { usleep(50_000); if n == 40 { t.terminate() } }; if t.isRunning { kill(t.processIdentifier, SIGKILL); t.waitUntilExit() } }
}
