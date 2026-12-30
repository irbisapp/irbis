import CIrbis
import Darwin
import Foundation

/// A login shell on its own pseudo terminal. Reads are event driven, nothing polls.
public final class Pty {
  public private(set) var pid: pid_t = 0
  let master: Int32
  private let reads = DispatchQueue(label: "irbis.pty.read", qos: .userInteractive), writes = DispatchQueue(label: "irbis.pty.write", qos: .userInteractive)
  private var source: DispatchSourceRead?, exitSource: DispatchSourceProcess?
  public struct Failed: Error { public let what: String; public let code: Int32 }

  public init(shell: String, words: [String]? = nil, cwd: String, env: [String: String], cols: UInt16, rows: UInt16, data: @escaping (UnsafeRawBufferPointer) -> Void, exit: @escaping (Int32) -> Void) throws {
    var m: Int32 = -1, failed: Int32 = 0, size = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
    var argv: [UnsafeMutablePointer<CChar>?] = (words ?? ["-" + (shell as NSString).lastPathComponent]).map { strdup($0) } + [nil], envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0)=\($1)") } + [nil]
    defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
    pid = irbis_spawn_pty(shell, &argv, &envp, cwd, &size, &m, &failed); master = m
    guard pid > 0 else { throw Failed(what: "forkpty", code: errno) }
    guard failed == 0 else { close(m); waitpid(pid, nil, 0); throw Failed(what: shell, code: failed) }; run(data, exit)
  }
  /// A terminal that an earlier Irbis started. Its shell is not a child of this one, so how it ended stays unknown.
  init(kept m: Int32, shell: pid_t, data: @escaping (UnsafeRawBufferPointer) -> Void, exit: @escaping (Int32) -> Void) { master = m; pid = shell; run(data, exit) }
  private func run(_ data: @escaping (UnsafeRawBufferPointer) -> Void, _ exit: @escaping (Int32) -> Void) {
    let m = master; _ = fcntl(m, F_SETFL, O_NONBLOCK)
    let child = pid, buf = UnsafeMutableRawPointer.allocate(byteCount: 65_536, alignment: 16)
    let src = DispatchSource.makeReadSource(fileDescriptor: m, queue: reads); source = src
    src.setEventHandler { [weak src] in
      for _ in 0..<16 { // up to 1 MB, then give the queue a turn
        let n = read(m, buf, 65_536)
        if n > 0 { data(UnsafeRawBufferPointer(start: buf, count: n)); if n < 1024 { return } } else { if n == 0 || (errno != EAGAIN && errno != EINTR) { src?.cancel() }; return }
      }
    }
    src.setCancelHandler { close(m); buf.deallocate() }; src.resume()
    let ex = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: reads); exitSource = ex
    ex.setEventHandler { var st: Int32 = 0; waitpid(child, &st, 0); ex.cancel(); exit((st & 0x7f) == 0 ? (st >> 8) & 0xff : 128 + (st & 0x7f)) }; ex.resume()
  }
  /// Lets go of the terminal without ending what runs in it. Everything read up to here has been passed on when this comes back.
  func release() { reads.sync { source?.cancel(); exitSource?.cancel() }; let g = DispatchGroup(); writes.async(group: g) {}; _ = g.wait(timeout: .now() + 0.2); pid = 0 }
  /// When a program began, to tell it from a later one with the same number.
  static func born(_ p: pid_t) -> Double? { var i = proc_bsdinfo(); return p > 0 && proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 ? Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6 : nil }
  public func write(_ d: Data) {
    guard !d.isEmpty else { return }
    writes.async { [master] in
      d.withUnsafeBytes { b in var at = 0; while at < b.count { let n = Darwin.write(master, b.baseAddress! + at, b.count - at); if n > 0 { at += n } else if errno == EAGAIN { var p = pollfd(fd: master, events: Int16(POLLOUT), revents: 0); if poll(&p, 1, 5000) <= 0 { return } } else if errno != EINTR { return } } }
    }
  }
  public func resize(cols: UInt16, rows: UInt16, width: UInt16, height: UInt16) { var s = winsize(ws_row: rows, ws_col: cols, ws_xpixel: width, ws_ypixel: height); _ = ioctl(master, TIOCSWINSZ, &s) }
  /// The group of programs that has the terminal now: the shell itself, or what it runs.
  public var front: pid_t { tcgetpgrp(master) }
  /// Only for the program itself, which knows what this one means.
  func signal(_ s: Int32) { if pid > 0 { kill(pid, s) } }
  /// Hangs up the whole session, like closing a terminal window.
  public func hangUp() { if pid > 0 { kill(-pid, SIGHUP); kill(pid, SIGHUP) } }
}

public enum ShellEnv {
  static let foreign = ["CLAUDE", "CMUX", "CODEX_", "ANTHROPIC_", "OPENAI_", "GEMINI_", "ELECTRON_", "npm_", "VSCODE_", "TERM_PROGRAM", "TERM_SESSION", "ITERM", "GHOSTTY", "__CF", "XPC_", "IRBIS_", "NOKTO_", "MTL_", "DYLD_"]
  /// What macOS gave Irbis, without variables that belong to whatever launched it.
  public static func clean(_ e: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
    var o = e.filter { k, _ in !foreign.contains { k.hasPrefix($0) } && !["ZDOTDIR", "SHLVL", "OLDPWD", "_", "NODE_OPTIONS", "TERMINFO"].contains(k) }
    o["PATH"] = (o["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").filter { !$0.contains("cmux-cli-shims") && !$0.contains("rm-guard") }.joined(separator: ":"); return o
  }
  /// For a terminal. `integration` is the folder with Irbis's own zsh files, which load yours first.
  public static func make(_ e: [String: String] = ProcessInfo.processInfo.environment, integration: String? = nil, bin: String? = nil) -> [String: String] {
    var o = clean(e); o["TERM"] = "xterm-256color"; o["COLORTERM"] = "truecolor"; o["TERM_PROGRAM"] = "Irbis"; o["LANG"] = o["LANG"] ?? "en_US.UTF-8"
    if let bin { o["PATH"]! += ":" + bin; o["IRBIS_BIN"] = bin }
    if let d = integration, (o["SHELL"] ?? "/bin/zsh").hasSuffix("/zsh"), Disk.has(d + "/.zshrc") { if let z = e["ZDOTDIR"], !z.contains("/ghostty/"), !z.contains("cmux") { o["IRBIS_USER_ZDOTDIR"] = z }; o["ZDOTDIR"] = d }
    return o
  }
}
