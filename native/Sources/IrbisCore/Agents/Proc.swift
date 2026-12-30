import CIrbis
import Darwin
import Foundation

/// What macOS knows about running processes, asked directly instead of starting `ps`.
enum Procs {
  struct Row { var pid, ppid, pgid: pid_t; var start: Double }
  static func table() -> [Row] {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())], n = 0; guard sysctl(&mib, 4, nil, &n, nil, 0) == 0 else { return [] }
    n += 64 * MemoryLayout<kinfo_proc>.stride; var a = [kinfo_proc](repeating: kinfo_proc(), count: n / MemoryLayout<kinfo_proc>.stride); guard sysctl(&mib, 4, &a, &n, nil, 0) == 0 else { return [] }
    return a.prefix(n / MemoryLayout<kinfo_proc>.stride).filter { Int32($0.kp_proc.p_stat) != SZOMB }.map { let t = $0.kp_proc.p_un.__p_starttime; return Row(pid: $0.kp_proc.p_pid, ppid: $0.kp_eproc.e_ppid, pgid: $0.kp_eproc.e_pgid, start: Double(t.tv_sec) + Double(t.tv_usec) / 1e6) }
  }
  /// True when the process carries this text in its arguments or environment.
  static func carries(_ pid: pid_t, _ mark: String) -> Bool {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid], n = 0; guard sysctl(&mib, 3, nil, &n, nil, 0) == 0, n > 4 else { return false }
    var b = [UInt8](repeating: 0, count: n); guard sysctl(&mib, 3, &b, &n, nil, 0) == 0 else { return false }
    return mark.withCString { m in b.withUnsafeBytes { memmem($0.baseAddress!, n, m, strlen(m)) != nil } }
  }
}

/// A program whose whole family can be stopped, including grandchildren that detached.
public final class Tracked {
  public private(set) var pid: pid_t = 0
  let mark: String; /// What else ends with it, such as its other half on a server.
  var after: (() -> Void)?
  private let lock = NSLock(), input: Int32
  private var family: [pid_t: Double] = [:], over = false, inputOpen = true, readers = DispatchGroup(), exitSource: DispatchSourceProcess?, sources: [DispatchSourceRead] = []
  private static let q = DispatchQueue(label: "irbis.proc", qos: .utility), all = NSLock()
  private static var live: [ObjectIdentifier: Tracked] = [:], timer: DispatchSourceTimer?
  public struct Failed: Error, CustomStringConvertible { public let description: String }

  /// `out` and `err` are called on background threads, one call at a time each. `exit` comes last, after all output.
  public init(_ path: String, _ args: [String], cwd: String, env: [String: String], owner: String, out: @escaping (Data) -> Void, err: @escaping (Data) -> Void, exit: @escaping (Int32) -> Void) throws {
    // Unique per run. A card's next run must survive the cleanup of its last one.
    let tag = owner + ":" + String(UInt64.random(in: 0...UInt64.max), radix: 36); mark = "IRBIS_OWNER=" + tag; var e = env; e["IRBIS_OWNER"] = tag
    var fds = [Int32](repeating: -1, count: 6); for i in 0..<3 { guard pipe(&fds[i * 2]) == 0 else { throw Failed(description: "Too many files are open") }; _ = fcntl(fds[i * 2], F_SETFD, FD_CLOEXEC); _ = fcntl(fds[i * 2 + 1], F_SETFD, FD_CLOEXEC) }
    var argv = ([path] + args).map { strdup($0) } + [nil], envp = e.map { strdup("\($0)=\($1)") } + [nil]; defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
    let r = irbis_spawn(path, &argv, &envp, cwd, fds[0], fds[3], fds[5], &pid); close(fds[0]); close(fds[3]); close(fds[5]); input = fds[1]; _ = fcntl(input, F_SETNOSIGPIPE, 1)
    guard r == 0 else { close(fds[1]); close(fds[2]); close(fds[4]); throw Failed(description: "\((path as NSString).lastPathComponent) could not start: \(String(cString: strerror(r)))") }
    let done = DispatchGroup()
    for (fd, f) in [(fds[2], out), (fds[4], err)] {
      _ = fcntl(fd, F_SETFL, O_NONBLOCK); done.enter(); let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "irbis.proc.read"))
      s.setEventHandler { [weak s] in var b = [UInt8](repeating: 0, count: 65_536); while true { let n = read(fd, &b, b.count); if n > 0 { f(Data(b[..<n])) } else { if n == 0 || (errno != EAGAIN && errno != EINTR) { s?.cancel() }; return } } }
      s.setCancelHandler { close(fd); done.leave() }; sources.append(s); s.resume()
    }
    readers = done; let me = pid, x = DispatchSource.makeProcessSource(identifier: me, eventMask: .exit, queue: Self.q); exitSource = x
    x.setEventHandler { [self] in
      var st: Int32 = 0; waitpid(me, &st, 0); x.cancel(); exitSource = nil; lock.lock(); over = true; lock.unlock(); let code = (st & 0x7f) == 0 ? (st >> 8) & 0xff : 128 + (st & 0x7f)
      // A leftover child may hold the output open, so waiting for the end has a limit.
      DispatchQueue.global().async { _ = done.wait(timeout: .now() + 0.3); exit(code) }
    }; x.resume()
    Self.all.lock(); Self.live[ObjectIdentifier(self)] = self; if Self.timer == nil { let t = DispatchSource.makeTimerSource(queue: Self.q); t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(300)); t.setEventHandler { Self.scanAll() }; Self.timer = t; t.resume() }; Self.all.unlock()
  }
  deinit { if inputOpen { close(input) } }
  public var exited: Bool { lock.lock(); defer { lock.unlock() }; return over }
  private static let writes = DispatchQueue(label: "irbis.proc.write")
  public func send(_ d: Data) { Self.writes.async { [self] in guard inputOpen else { return }; d.withUnsafeBytes { b in var at = 0; while at < b.count { let n = write(input, b.baseAddress! + at, b.count - at); if n > 0 { at += n } else if errno != EINTR { return } } } } }
  public func closeInput() { Self.writes.async { [self] in if inputOpen { inputOpen = false; close(input) } } }

  private static func scanAll() {
    all.lock(); let l = Array(live.values); if l.isEmpty { timer?.cancel(); timer = nil }; all.unlock(); guard !l.isEmpty else { return }
    let rows = Procs.table(); for t in l { t.scan(rows) }
  }
  private func scan(_ rows: [Procs.Row]) {
    lock.lock(); defer { lock.unlock() }; guard !over else { return }; var known = Set(family.keys); known.insert(pid)
    var grew = true; while grew { grew = false; for r in rows where !known.contains(r.pid) && (known.contains(r.ppid) || r.pgid == pid) { known.insert(r.pid); grew = true } }
    for r in rows where known.contains(r.pid) { family[r.pid] = r.start }
  }
  /// Ends every process this one started. Blocks until they are gone, so never call it on the main thread.
  public func stop() { scan(Procs.table()); lock.lock(); let f = family; lock.unlock(); Self.end(f, group: pid, mark: mark); Self.all.lock(); Self.live[ObjectIdentifier(self)] = nil; Self.all.unlock(); after?(); after = nil }
  /// When Irbis quits: a program that was only being asked something must not stay behind.
  public static func stopAll() { all.lock(); let l = Array(live.values); all.unlock(); let g = DispatchGroup(); for t in l { DispatchQueue.global().async(group: g) { t.stop() } }; _ = g.wait(timeout: .now() + 4) }
  /// After a crash of Irbis itself: ends whatever an earlier run of this card left behind.
  public static func stop(owner: String) { for n in ["IRBIS", "NOKTO"] { end([:], group: nil, mark: "\(n)_OWNER=\(owner):") } }

  private static func end(_ known: [pid_t: Double], group: pid_t?, mark: String) {
    var family = known, clean = Set<pid_t>() // processes already seen without the mark
    func targets() -> [pid_t] {
      let rows = Procs.table(); var out = Set<pid_t>()
      for r in rows { if family[r.pid] == r.start || (group != nil && r.pgid == group) { out.insert(r.pid) } else if !clean.contains(r.pid) { if Procs.carries(r.pid, mark) { out.insert(r.pid) } else if Date().timeIntervalSince1970 - r.start > 5 { clean.insert(r.pid) } } } // same start time, so not a recycled pid
      var grew = true; while grew { grew = false; for r in rows where !out.contains(r.pid) && (out.contains(r.ppid) || (out.contains(r.pgid) && r.pgid != r.pid)) { out.insert(r.pid); family[r.pid] = r.start; grew = true } }
      out.remove(getpid()); return Array(out)
    }
    // Freeze first. Otherwise a process started between looking and ending would get away.
    var t = targets(), frozen = Set<pid_t>(); for _ in 0..<8 { let fresh = t.filter { !frozen.contains($0) }; if fresh.isEmpty { break }; for p in fresh { kill(p, SIGSTOP); frozen.insert(p) }; t = targets() }
    for p in t { kill(p, SIGTERM) }; for p in t { kill(p, SIGCONT) }
    for i in 0..<40 where !t.isEmpty { usleep(50_000); t = targets(); if i == 12 { for p in t { kill(p, SIGKILL) } } }
  }
}

/// Runs a shell command as part of a card, with everything it starts.
public enum Shell {
  public struct Result { public var code: Int32, output: String, timedOut: Bool }
  /// Blocks. Never call it on the main thread. `fence` is the copy it may not reach out of, see Fence.
  public static func run(_ cmd: String, cwd: String, env: [String: String], owner: String, shell: String = "/bin/sh", timeout: TimeInterval = 600, fence: String? = nil, started: ((Tracked) -> Void)? = nil) -> Result {
    if let f = Remote.split(cwd) {
      let c = "cd -- \(Remote.quoted(f.path)) || exit 1; export CI=1 NO_COLOR=1 FORCE_COLOR=0 IRBIS_OWNER=\(Remote.quoted(owner + ":check")) " + env.sorted { $0.key < $1.key }.map { "\($0.key)=\(Remote.quoted($0.value))" }.joined(separator: " ") + "; P=$(\"${SHELL:-/bin/sh}\" -lc 'printf \"IRBIS_PATH=%s\\n\" \"$PATH\"' </dev/null 2>/dev/null | sed -n 's/^IRBIS_PATH=//p' | tail -n 1); PATH=\"${P:-$PATH}\"; exec /bin/sh -c \(Remote.quoted(cmd)) </dev/null 2>&1"
      do { let r = try Remote.run(f.server, c, timeout: timeout); return Result(code: r.code, output: String(String(decoding: r.out, as: UTF8.self).suffix(300_000)), timedOut: false) } catch { Remote.kill(f.server, owner: owner + ":check"); return Result(code: 124, output: "\(error)", timedOut: true) }
    }
    var e = env; e["CI"] = "1"; e["FORCE_COLOR"] = "0"; e["NO_COLOR"] = "1"; let lock = NSLock(), done = DispatchSemaphore(value: 0); var out = Data(), code: Int32 = 1, late = false
    let add = { (d: Data) in lock.lock(); out.append(d); if out.count > 400_000 { let s = out.suffix(300_000); out = Data(s[(s.firstIndex(of: 10) ?? s.startIndex)...]) }; lock.unlock() }
    guard let c = try? Fence.wrap([shell, "-c", cmd], root: fence, also: []), let t = try? Tracked(c[0], Array(c.dropFirst()), cwd: cwd, env: e, owner: owner, out: add, err: add, exit: { code = $0; done.signal() }) else { return Result(code: 127, output: "This command could not start.", timedOut: false) }
    t.closeInput(); started?(t); if done.wait(timeout: .now() + timeout) == .timedOut { late = true }
    t.stop(); lock.lock(); let s = String(decoding: out, as: UTF8.self); lock.unlock()
    return Result(code: late ? 124 : code, output: s + (late ? "\nIrbis stopped this because it ran too long." : ""), timedOut: late)
  }
}
