import CIrbis
import CryptoKit
import Darwin
import Foundation

/// The helper that has a second hand on every terminal. It does nothing while Irbis is open. When Irbis quits, is updated or crashes, the programs in the terminals go on, and the next Irbis gets them back.
public final class Keeper {
  private let fd: Int32, q = DispatchQueue(label: "irbis.keep", qos: .utility), exit: DispatchSourceProcess
  /// `room` is the folder where terminals wait. It starts in the background and costs one small process.
  public init?(program: String, room: String) {
    guard let door = Self.door(room) else { return nil }; var pair: [Int32] = [-1, -1], tell: [Int32] = [-1, -1], pid: pid_t = 0; guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { return nil }
    guard pipe(&tell) == 0 else { pair.forEach { close($0) }; return nil }; (pair + tell).forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }; var on: Int32 = 1; setsockopt(pair[0], SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
    var argv: [UnsafeMutablePointer<CChar>?] = [program, "hold", door, room].map { strdup($0) } + [nil], envp: [UnsafeMutablePointer<CChar>?] = [nil]; defer { argv.forEach { free($0) } }
    let none = open("/dev/null", O_WRONLY | O_CLOEXEC), r = irbis_spawn(program, &argv, &envp, "/", pair[1], tell[1], none, &pid); close(none); close(pair[1]); close(tell[1]); fd = pair[0]
    exit = DispatchSource.makeProcessSource(identifier: r == 0 ? pid : getpid(), eventMask: .exit, queue: q); exit.setEventHandler { waitpid(pid, nil, WNOHANG) }; exit.resume()
    var p = pollfd(fd: tell[0], events: Int16(POLLIN), revents: 0), b = [UInt8](repeating: 0, count: 3); let ok = r == 0 && poll(&p, 1, 3000) == 1 && read(tell[0], &b, 3) == 3; close(tell[0]); guard ok else { return nil }
  }
  deinit { close(fd) }
  /// Where the sockets of this folder are. A socket has room for 103 letters, so for a very long folder they lie in a private one under /tmp.
  static func doors(_ room: String) -> String? {
    if room.utf8.count < 88 { return room }; let base = "/tmp/\(room.contains("/" + Move.before + "/") ? "nokto" : "irbis")-keep-\(getuid())", d = base + "/" + SHA256.hash(data: Data(room.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    for p in [base, d] { mkdir(p, 0o700); guard Self.ours(p) else { return nil } }; return d
  }
  /// A real folder of this user that nobody else can look into.
  public static func ours(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR && s.st_uid == getuid() && s.st_mode & 0o077 == 0 }
  private static func door(_ room: String) -> String? { try? FileManager.default.createDirectory(atPath: room, withIntermediateDirectories: true); chmod(room, 0o700); return doors(room).map { $0 + "/" + String(UInt32.random(in: 0...UInt32.max), radix: 36) } }
  /// Whether terminals wait here.
  public static func waits(_ room: String) -> Bool { all(room).contains { d in ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).contains { !$0.hasSuffix(".wait") } } }
  /// Also the private one from when the data folder had its earlier name, because its name was made from that.
  private static func all(_ room: String) -> [String] { let up = (room as NSString).deletingLastPathComponent as NSString, was = up.deletingLastPathComponent + "/" + Move.before + "/keep"; return (doors(room).map { [$0] } ?? []) + (up.lastPathComponent == Move.folder && was.utf8.count >= 88 ? doors(was).map { [$0] } ?? [] : []) }
  /// Ends everything that waits here, when nobody wants it back.
  public static func finish(_ room: String) { for p in places(room) { if let c = Hub.reach(p) { _ = nk_head_write(c, CChar(NK_END), "", 0, -1); close(c) } else if errno == ECONNREFUSED { unlink(p) } } }
  private static func places(_ room: String) -> [String] { all(room).flatMap { d in ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).sorted().compactMap { n in let p = d + "/" + n; guard n.hasSuffix(".wait") else { return p }; if let c = Hub.reach(p) { close(c) } else if errno == ECONNREFUSED { unlink(p) }; return nil } } }
  private func send(_ k: Int, _ id: String, _ d: Data = Data(), _ with: Int32 = -1) { if nk_head_write(fd, CChar(k), id, UInt32(d.count), with) != 0 { _ = d.withUnsafeBytes { nk_all_write(fd, $0.baseAddress, $0.count) } } }

  public func add(_ id: String, _ terminal: Int32, _ note: Data) { let mine = fcntl(terminal, F_DUPFD_CLOEXEC, 0); guard mine >= 0 else { return }; q.async { [self] in send(NK_ADD, id, note, mine); close(mine) } }
  public func note(_ id: String, _ d: Data) { q.async { [self] in send(NK_NOTE, id, d) } }
  public func drop(_ id: String) { q.async { [self] in send(NK_DROP, id) } }
  /// Irbis closes and nothing is kept.
  public func end() { q.sync { send(NK_END, "") } }
  /// Irbis closes, and what was added stays. Comes back when the helper has it all.
  public func leave() { q.sync { _ = shutdown(fd, SHUT_WR) } }

  /// A terminal that went on without Irbis.
  public struct Kept { public var id: String, terminal: Int32, note: Data, printed: Data, lost: Bool, ended: Bool }
  /// Everything that waits in this folder. The helpers of earlier runs end once they have handed it over, so call `done` when you have a hand on each of them.
  public static func waiting(_ room: String) -> (all: [Kept], done: () -> Void) {
    var all: [Kept] = [], open: [Int32] = []
    for p in places(room) {
      guard let c = Hub.reach(p) else { if errno == ECONNREFUSED { unlink(p) }; continue }
      if let l = take(c) { all += l; open.append(c) } else { close(c) }
    }
    return (all, { for c in open { _ = nk_head_write(c, CChar(NK_THANKS), "", 0, -1); close(c) } })
  }
  private static func take(_ c: Int32) -> [Kept]? {
    var t = timeval(tv_sec: 5, tv_usec: 0), l: [Kept] = []; setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size)); func fail() -> [Kept]? { l.forEach { if $0.terminal >= 0 { close($0.terminal) } }; return nil }
    guard nk_head_write(c, CChar(NK_TAKE), "", 0, -1) != 0 else { return nil }
    while true {
      var h = NkHead(), with: Int32 = -1; guard nk_head_read(c, &h, &with) != 0 else { return fail() }; if Int(h.kind) == NK_DONE { return l }
      var d = Data(count: Int(h.len)); let ok = d.withUnsafeMutableBytes { nk_all_read(c, $0.baseAddress, $0.count) != 0 }, size = MemoryLayout<NkKept>.size; guard ok, Int(h.kind) == NK_KEPT, d.count >= size else { if with >= 0 { close(with) }; return fail() }
      let k = d.withUnsafeBytes { $0.loadUnaligned(as: NkKept.self) }, id = withUnsafeBytes(of: h.id) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }, a = Int(k.noted), b = Int(k.printed); guard d.count == size + a + b else { if with >= 0 { close(with) }; return fail() }
      l.append(Kept(id: id, terminal: with, note: d.subdata(in: size..<(size + a)), printed: d.subdata(in: (size + a)..<d.count), lost: k.lost != 0, ended: k.ended != 0))
    }
  }
}
