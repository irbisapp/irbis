import Foundation

/// The environment of your login shell, so agents are found when Irbis is opened from the Finder. Read once.
public enum LoginEnv {
  private static let lock = NSLock(); private static var saved: [String: String]?
  /// Blocks on the first call. Never call it on the main thread.
  public static func get() -> [String: String] {
    lock.lock(); defer { lock.unlock() }; if let saved { return saved }
    let base = ShellEnv.clean(), mark = "__IRBIS_ENV_\(getpid())__"; var e = base; e["TERM"] = "dumb"
    let r = try? Exec.run(base["SHELL"] ?? "/bin/zsh", ["-ilc", "printf %s \(mark); /usr/bin/env -0; printf %s \(mark)"], cwd: base["HOME"] ?? "/", env: e, timeout: 8)
    let parts = String(decoding: r?.out ?? Data(), as: UTF8.self).components(separatedBy: mark); var got: [String: String] = [:]
    if parts.count > 2 { for l in parts[1].split(separator: "\0") { if let i = l.firstIndex(of: "=") { got[String(l[..<i])] = String(l[l.index(after: i)...]) } } }
    saved = got.isEmpty ? base : ShellEnv.clean(got); return saved!
  }
  /// The real program. cmux puts wrappers of the same name in front, some for tools that are not even installed.
  public static func which(_ bin: String) -> String? { (get()["PATH"] ?? "").split(separator: ":").filter { !$0.contains("/cmux.app/") }.map { "\($0)/\(bin)" }.first { Disk.has($0) && access($0, X_OK) == 0 } }
}
