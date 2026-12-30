import Darwin
import Foundation

/// `irbis browser` talks to the app through a private socket file. Nothing listens on the network.
public final class Hub {
  public let path: String; private let fd: Int32, source: DispatchSourceRead, q = DispatchQueue(label: "irbis.hub", attributes: .concurrent)
  public struct Ask: Codable { public var key: String, args: [String], cwd: String? = nil }; public struct Reply: Codable { public var ok: Bool, text: String; public init(_ ok: Bool, _ text: String) { self.ok = ok; self.text = text } }
  /// `again` is a socket path that terminals from before still have. It is taken only when it lies in a private folder of this user.
  public convenience init?(again: String? = nil, leaves: Bool = false, _ answer: @escaping (Ask) async -> Reply) { if let again { guard again.hasPrefix("/tmp/irbis."), again.hasSuffix("/s"), !again.contains(".."), Keeper.ours((again as NSString).deletingLastPathComponent) else { return nil } }; self.init(at: again, most: 200_000, leaves: leaves) { d in guard let a = try? JSONDecoder().decode(Ask.self, from: d) else { return nil }; return (try? JSONEncoder().encode(await answer(a))) ?? Data() } }
  private let own: Bool
  /// A socket path has room for 103 letters. Where the wanted place is too long, or none is given, it goes into a new private folder.
  /// With `leaves`, a caller that goes away before the answer ends its request: the task is cancelled.
  init?(at want: String?, most: Int, leaves: Bool = false, _ answer: @escaping (Data) async -> Data?) {
    if let want, want.utf8.count < 100 { unlink(want); path = want; own = want.hasPrefix("/tmp/irbis.") } else { var t = Array("/tmp/irbis.XXXXXXXX".utf8CString); guard mkdtemp(&t) != nil else { return nil }; path = String(cString: t) + "/s"; own = true }
    let me = socket(AF_UNIX, SOCK_STREAM, 0); fd = me; guard me >= 0, var a = Self.name(path), withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(me, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0, chmod(path, 0o600) == 0, listen(me, 16) == 0 else { return nil }
    _ = fcntl(me, F_SETFD, FD_CLOEXEC); let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: q); source = s
    s.setEventHandler { [q] in
      let c = accept(me, nil, nil); guard c >= 0 else { return }; _ = fcntl(c, F_SETFD, FD_CLOEXEC); var on: Int32 = 1; setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4); var uid: uid_t = 0, gid: gid_t = 0; guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); return }
      var wait = timeval(tv_sec: 5, tv_usec: 0); setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
      q.async {
        guard let d = Self.line(c, most) else { close(c); return }; let work = Task { await answer(d) }
        func end() { Task { let r = await work.value; q.async { if let r { Self.send(c, r) }; close(c) } } }
        // A caller says one line and waits. Anything more from it, and its end too, means that it no longer does.
        guard leaves else { return end() }; let eye = DispatchSource.makeReadSource(fileDescriptor: c, queue: q)
        eye.setEventHandler { work.cancel(); eye.cancel() }; eye.setCancelHandler { end() }; eye.resume(); Task { _ = await work.value; eye.cancel() }
      }
    }
    s.resume()
  }
  deinit { stop() }
  /// With `keep`, the path stays free for the next Irbis.
  public func stop(keep: Bool = false) { if !source.isCancelled { source.cancel(); close(fd); unlink(path); if own, !keep { rmdir((path as NSString).deletingLastPathComponent) } } }
  private static func name(_ p: String) -> sockaddr_un? { var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); let b = Array(p.utf8CString), room = MemoryLayout.size(ofValue: a.sun_path); guard b.count <= room else { return nil }; withUnsafeMutableBytes(of: &a.sun_path) { r in b.withUnsafeBytes { r.copyMemory(from: $0) } }; return a }
  private static func line(_ c: Int32, _ max: Int) -> Data? { var d = Data(), b = [UInt8](repeating: 0, count: 16_384); while d.last != 10 { let n = read(c, &b, b.count); if n < 0, errno == EINTR { continue }; guard n > 0, d.count < max else { return d.isEmpty || n > 0 ? nil : d }; d.append(contentsOf: b[..<n]) }; return d }
  private static func send(_ c: Int32, _ d: Data) { (d + [10]).withUnsafeBytes { b in var at = 0; while at < b.count { let n = write(c, b.baseAddress! + at, b.count - at); if n > 0 { at += n } else if errno != EINTR { return } } } }

  /// One line to the socket at this path, and the line it answers.
  static func send(_ d: Data, to p: String) -> Data? {
    guard let c = reach(p) else { return nil }; defer { close(c) }; send(c, d); return line(c, 4_000_000)
  }
  /// An open connection to the socket at this path, or nil and errno.
  static func reach(_ p: String) -> Int32? {
    let c = socket(AF_UNIX, SOCK_STREAM, 0); guard c >= 0 else { return nil }; _ = fcntl(c, F_SETFD, FD_CLOEXEC); var on: Int32 = 1; setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
    guard var a = name(p), withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(c, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 else { let e = errno; close(c); errno = e; return nil }; return c
  }
  /// The other end: what runs when an agent types `irbis browser …`, or `irbis tab …` in a terminal. Returns the exit code.
  /// An agent in a sandbox, such as Codex, may not reach Irbis until you say so. Then it has to ask you, and not think that Irbis is broken.
  static func unreachable(_ e: Int32) -> String { [EPERM, EACCES].contains(e) ? "Your sandbox does not let you reach Irbis. Ask the user to let this command run outside the sandbox." : "Irbis is not answering." }
  public static func client(_ args: [String], terminal: Bool = false) -> Int32 {
    func say(_ s: String, _ h: FileHandle) { try? h.write(contentsOf: Data((s + "\n").utf8)) }
    if args.isEmpty || ["help", "-h", "--help"].contains(args[0]) || (terminal && args.contains { ["-h", "--help"].contains($0) }) { say(terminal ? Order.help : Browse.help, .standardOutput); return 0 }
    let e = ProcessInfo.processInfo.environment; let v = terminal ? "IRBIS_TERMINAL" : "IRBIS_BROWSER"; let was = v.replacingOccurrences(of: "IRBIS", with: "NOKTO"); guard let p = e[v] ?? e[was], let k = e[v + "_KEY"] ?? e[was + "_KEY"] else { say(terminal ? "irbis \(args[0]) works in the terminals of Irbis." : "irbis browser works for agents that run inside Irbis.", .standardError); return 2 }
    let c = socket(AF_UNIX, SOCK_STREAM, 0); guard c >= 0, var a = name(p), withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(c, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 else { say(Self.unreachable(errno), .standardError); return 2 }; defer { close(c) }
    send(c, (try? JSONEncoder().encode(Ask(key: k, args: args, cwd: FileManager.default.currentDirectoryPath))) ?? Data()); guard let d = line(c, 4_000_000), let r = try? JSONDecoder().decode(Reply.self, from: d) else { say("Irbis closed the connection.", .standardError); return 2 }
    say(r.text, r.ok ? .standardOutput : .standardError); return r.ok ? 0 : 1
  }
}
