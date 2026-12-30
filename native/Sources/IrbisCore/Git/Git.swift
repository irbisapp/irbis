import Foundation

public struct GitError: Error, CustomStringConvertible { public let args: [String], code: Int32, err: String; public var description: String { let e = err.trimmingCharacters(in: .whitespacesAndNewlines); return e.isEmpty ? "git \(args.first ?? "") failed (\(code))" : e } }

public enum Git {
  // The user's hooks and settings must not run or ask anything during Irbis's own work.
  private static let safe = ["core.hooksPath=/dev/null", "core.quotePath=false", "commit.gpgSign=false", "gc.auto=0", "core.fsmonitor=false"].flatMap { ["-c", $0] }
  public static func raw(_ cwd: String, _ args: [String], env: [String: String] = [:], input: Data = Data()) throws -> Exec {
    if let f = Remote.split(cwd) { return try Remote.git(f.server, f.path, safe + args, env: env, input: input) }
    var e = ProcessInfo.processInfo.environment.filter { !["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_EXTERNAL_DIFF", "GIT_CONFIG_COUNT"].contains($0.key) }
    e["GIT_TERMINAL_PROMPT"] = "0"; e["GIT_OPTIONAL_LOCKS"] = "0"; e["LC_ALL"] = "C"; e.merge(env) { $1 }
    return try Exec.run("/usr/bin/git", safe + args, cwd: cwd, env: e, input: input)
  }
  public static func data(_ cwd: String, _ args: [String], env: [String: String] = [:], input: Data = Data()) throws -> Data { let r = try raw(cwd, args, env: env, input: input); guard r.code == 0 else { throw GitError(args: args, code: r.code, err: r.err) }; return r.out }
  @discardableResult public static func text(_ cwd: String, _ args: [String], env: [String: String] = [:], input: Data = Data()) throws -> String { var s = String(decoding: try data(cwd, args, env: env, input: input), as: UTF8.self); if s.hasSuffix("\n") { s.removeLast() }; return s }
  static func list(_ d: Data) -> [String] { d.split(separator: 0).map { String(decoding: $0, as: UTF8.self) } }
  /// Without Apple's command line tools /usr/bin/git is only a stand-in that asks to install them, so it is not started to find out.
  public static var ready: Bool { (try? Exec.run("/usr/bin/xcode-select", ["-p"], cwd: "/", env: [:]))?.code == 0 }
  static func zlist(_ cwd: String, _ args: [String], env: [String: String] = [:]) throws -> [String] { list(try data(cwd, args, env: env)) }
  static func joined(_ p: [String]) -> Data { Data((p.joined(separator: "\0") + "\0").utf8) }
}

public struct RepoInfo {
  public var root: String, branch: String?, hasCommits: Bool, detached: Bool, submodules: Bool, operation: String?, status: [(code: String, path: String)]
  /// nil when the folder is not in a repo. Irbis never makes one without asking.
  public static func read(_ dir: String) throws -> RepoInfo? {
    if let f = Remote.split(dir) { return try Remote.repo(f.server, f.path) }
    let top = try Git.raw(dir, ["rev-parse", "--show-toplevel"]); guard top.code == 0 else { return nil }
    let root = String(decoding: top.out, as: UTF8.self).trimmingCharacters(in: .newlines), head = try Git.raw(root, ["rev-parse", "--verify", "-q", "HEAD"]), ref = try Git.raw(root, ["symbolic-ref", "-q", "--short", "HEAD"]), gd = try Git.text(root, ["rev-parse", "--absolute-git-dir"])
    let has = { FileManager.default.fileExists(atPath: gd + "/" + $0) }, detached = ref.code != 0, name = { (e: Exec) in String(decoding: e.out, as: UTF8.self).trimmingCharacters(in: .newlines) }
    let op = has("MERGE_HEAD") ? "merge" : has("rebase-merge") || has("rebase-apply") ? "rebase" : has("CHERRY_PICK_HEAD") ? "cherry-pick" : has("REVERT_HEAD") ? "revert" : nil
    var status: [(code: String, path: String)] = [], old = false
    for e in try Git.zlist(root, ["status", "--porcelain=v1", "-z", "--untracked-files=normal"]) { if old { old = false; continue }; status.append((String(e.prefix(2)), String(e.dropFirst(3)))); old = e.first == "R" || e.first == "C" } // the entry after a rename is its old name
    return RepoInfo(root: root, branch: detached ? (head.code == 0 ? String(name(head).prefix(7)) : nil) : name(ref), hasCommits: head.code == 0, detached: detached, submodules: FileManager.default.fileExists(atPath: root + "/.gitmodules"), operation: op, status: status)
  }
}
