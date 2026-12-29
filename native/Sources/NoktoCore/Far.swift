import Foundation

/// A server that you reach with ssh. In the lists it is a place like a project, written as ssh://name.
public enum Remote {
  public static func room(_ name: String) -> String { "ssh://" + name }
  public static func name(_ room: String) -> String? { room.hasPrefix("ssh://") ? String(room.dropFirst(6)) : nil }
  /// What ssh takes as a name: `box`, `me@box.example.com`, `me@box:2222`. Never something that looks like an option. link.c has the same rule.
  public static func fine(_ s: String) -> Bool { !s.isEmpty && s.utf8.count < 256 && s.first != "-" && s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || "._-@:[]%".utf8.contains($0) } }
  /// The names in your ssh config. Only the lines that begin with Host are used. Patterns are no servers.
  public static func known(_ config: String) -> [String] {
    var out: [String] = []; for l in config.components(separatedBy: .newlines) { let w = l.split(whereSeparator: { " \t=\"".contains($0) }).map(String.init); guard w.first?.lowercased() == "host" else { continue }; for n in w.dropFirst().prefix(while: { !$0.hasPrefix("#") }) where fine(n) && !out.contains(n) { out.append(n) } }; return out
  }
}
/// Two things besides the terminal itself, over the connection that is open already. Both only after you did something: a click, or a file you dropped. They block, so never on the main thread.
extension Remote {
  static func target(_ n: String) -> String { let p = n.components(separatedBy: ":"); return p.last?.isEmpty == false && p.last!.allSatisfy(\.isNumber) && (p.count == 2 || p.count > 2 && n.contains("]")) ? "ssh://" + n : n }
  private static func ssh(_ name: String, _ options: [String], _ words: [String] = [], input: Data = Data(), timeout: TimeInterval) throws -> Exec {
    guard fine(name), let s = LoginEnv.which("ssh") else { throw Problem("ssh was not found.") }; return try Exec.run(s, ["-o", "BatchMode=yes", "-o", "ControlPath=/tmp/nokto-ssh-\(getuid())/%C"] + options + [target(name)] + words, cwd: NSHomeDirectory(), env: ShellEnv.make(LoginEnv.get()), input: input, timeout: timeout)
  }
  /// A web server there answers under the same port here, for this Mac only, as long as the connection lasts.
  public static func lend(_ port: Int, of name: String, plain: Bool = true) throws {
    guard (1...65535).contains(port) else { throw Problem("That is not a port.") }; let r = try ssh(name, ["-O", "forward", "-L", "\(port):localhost:\(port)"], timeout: 15)
    if r.code == 0 { if plain, silent(port) { throw Problem("Nothing answers on port \(port) of \(name), or its ssh does not allow forwarding (AllowTcpForwarding).") }; return }
    throw Problem(r.err.contains("Control socket") ? "There is no connection to \(name) right now." : "Port \(port) of \(name) cannot open here. Maybe something on this Mac uses that port already.")
  }
  /// ssh closes at once what the server does not take. Asked for the top of a page, a web server says something.
  private static func silent(_ port: Int) -> Bool {
    let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { return false }; defer { close(s) }; var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = UInt16(port).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1"); var t = timeval(tv_sec: 4, tv_usec: 0), on: Int32 = 1, b: UInt8 = 0
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size)); setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4); guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }) == 0 else { return false }
    let q = Array("HEAD / HTTP/1.0\r\nHost: localhost\r\n\r\n".utf8); _ = write(s, q, q.count); let n = read(s, &b, 1); return n == 0 || n < 0 && errno == ECONNRESET
  }
  public static let most = 50_000_000
  /// Copies one file to the server and gives back where it is there. What Nokto put there is deleted after a week.
  public static func send(_ file: String, to name: String) throws -> String {
    let n = (file as NSString).lastPathComponent; var dir: ObjCBool = false; guard FileManager.default.fileExists(atPath: file, isDirectory: &dir) else { throw Problem("\(n) is gone.") }; guard !dir.boolValue else { throw Problem("\(n) is a folder. Only files can go to a server.") }
    let size = (try? FileManager.default.attributesOfItem(atPath: file)[.size] as? Int) ?? 0; guard size <= most else { throw Problem("\(n) is larger than \(most / 1_000_000) MB. Copy it with scp.") }; let d = try Data(contentsOf: URL(fileURLWithPath: file))
    let safe = String(String.UnicodeScalarView(n.unicodeScalars.map { $0.value < 128 && (CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)) ? $0 : "-" }).suffix(80)), to = String(format: "%06x-", UInt32.random(in: 0..<0x1000000)) + safe
    let c = "umask 077; d=\"$HOME/.nokto/files\"; mkdir -p \"$d\" && cd \"$d\" || exit 1; find . -type f -mtime +7 -exec rm -f {} +; cat > \(to) && echo \"nokto:$(wc -c < \(to) | tr -d \" \"):$PWD/\(to)\""
    let r = try ssh(name, [], ["exec /bin/sh -c '\(c)'"], input: d, timeout: 300), l = String(decoding: r.out, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix("nokto:") }?.split(separator: ":", maxSplits: 2)
    guard r.code == 0, let l, l.count == 3, Int(l[1]) == d.count else { throw Problem("\(n) did not arrive on \(name)." + (r.err.split(separator: "\n").last.map { " \($0.prefix(160))" } ?? "")) }; return String(l[2])
  }
}

/// How a terminal on a server stands, as told by the helper that holds the connection.
public struct Far: Codable, Equatable {
  /// `ask`: it wants to know if the helper may be added. `signin`: it cannot go on without you. `plain`: without the helper.
  public enum State: String, Codable { case connecting, ask, on, lost, signin, refused, plain, ended }
  public var state = State.connecting, why = "", been = false
  /// The number of the program in front, 0 when the shell waits for you. The folder, and the words of each program in front.
  public var front: Int32 = 0, folder = "", programs: [[String]] = []
  public init() {}
  /// One message, without the key. True when something changed.
  mutating func hear(_ m: Substring) -> Bool {
    let was = self, p = m.split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false)
    if p.first == "state", p.count > 1, let s = State(rawValue: String(p[1])) { state = s; why = p.count > 2 ? String(p[2].prefix(200)) : ""; if s == .on { been = true } }
    else if p.first == "runs", p.count > 1, let d = Data(base64Encoded: String(p[1])) { let l = d.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }; guard l.count > 1 else { return false }; front = Int32(l[0]) ?? 0; folder = l[1]; programs = l.dropFirst(2).filter { !$0.isEmpty }.map { $0.components(separatedBy: "\u{1f}") } }
    return self != was
  }
  /// What runs in front, in a word.
  public var program: String? { front == 0 ? nil : (programs.first?.first as NSString?)?.lastPathComponent ?? "A program" }
  /// One line for the edge of the terminal, or nil when all is well.
  public func sign(_ server: String) -> String? {
    switch state { case .lost: return "The connection to **\(server)** is gone. Trying again" + (why.isEmpty ? "" : ". \(why)"); case .connecting: return been ? "Connecting to **\(server)** again" : nil; case .signin: return "**\(server)** wants you to sign in again. Press **Return**."; default: return nil }
  }
}
extension Guest {
  /// The agent in a terminal on a server. What it does there cannot be read from files on this Mac.
  public static func find(_ f: Far, before: Guest?) -> Guest? {
    guard f.front != 0, let k = f.programs.lazy.compactMap(told).first else { return nil }; if let b = before, b.far, b.pid == f.front, b.logo == k.logo { return b }; var g = Guest(logo: k.logo, name: k.name, pid: f.front, since: Date().timeIntervalSince1970); g.far = true; return g
  }
}
