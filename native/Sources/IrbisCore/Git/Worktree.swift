import Darwin
import Foundation

public struct LeftOut: Equatable, Codable { public enum Why: String, Codable { case secret, large, nestedRepo }; public var path: String, why: Why; public init(path: String, why: Why) { self.path = path; self.why = why } }
public struct FileChange: Equatable, Codable { public enum Status: String, Codable { case added, modified, deleted, renamed }; public var path: String, oldPath: String?, status: Status, additions: Int, deletions: Int, binary: Bool }

/// Every agent works in its own copy. Making one reads the project and adds objects and refs under refs/irbis/, nothing else.
public enum Worktree {
  /// Never copied, even when a project forgot to ignore them.
  private static let generated = Rx(#"(^|/)(node_modules|\.venv|venv|__pycache__|\.pytest_cache|\.next|\.turbo)/"#)
  private static let who = ["GIT_AUTHOR_NAME": "Irbis", "GIT_AUTHOR_EMAIL": "irbis@localhost", "GIT_COMMITTER_NAME": "Irbis", "GIT_COMMITTER_EMAIL": "irbis@localhost"]
  /// It only keeps git from tidying the work away. Agents from before 0.12 have theirs under refs/nokto/ until you decided.
  static func ref(_ id: String, _ what: String) -> String { "refs/irbis/\(id)/\(what)" }

  /// A place for a temporary index, on the machine of the project.
  static func scratch(_ dir: String) throws -> String { if let f = Remote.split(dir) { return try Remote.scratch(f.server) }; let t = NSTemporaryDirectory() + "irbis-index-" + UUID().uuidString; try FileManager.default.createDirectory(atPath: t, withIntermediateDirectories: true); return t }
  static func unscratch(_ dir: String, _ t: String) { if let f = Remote.split(dir) { Remote.unscratch(f.server, t) } else { try? FileManager.default.removeItem(atPath: t) } }
  /// Writes the current files of `dir` as a tree on top of `from`, using only a temporary index.
  private static func tree(_ dir: String, from: String?, large: Int) throws -> (tree: String, leftOut: [LeftOut]) {
    let at = Remote.split(dir), tmp = try scratch(dir); defer { unscratch(dir, tmp) }
    let env = ["GIT_INDEX_FILE": tmp + "/index"]; try Git.text(dir, ["read-tree", from ?? "--empty"], env: env); _ = try Git.raw(dir, ["update-index", "-q", "--refresh"], env: env)
    let tracked = try Git.zlist(dir, ["ls-files", "-z"], env: env), changed = try Git.zlist(dir, ["diff-files", "--name-only", "-z", "--ignore-submodules=dirty"], env: env), untracked = try Git.zlist(dir, ["ls-files", "-z", "--others", "--exclude-standard"], env: env)
    let drop = tracked.filter(Secrets.isSecret); var out = drop.map { LeftOut(path: $0, why: .secret) }, add: [String] = [], seen = Set(drop)
    let big = try at.map { try large == .max ? [] : Remote.large($0.server, $0.path, changed + untracked, over: large) } ?? []
    for p in changed + untracked where seen.insert(p).inserted {
      if Secrets.isSecret(path: p) { out.append(LeftOut(path: p, why: .secret)); continue }; if generated.test(p) { continue }
      if p.hasSuffix("/") { out.append(LeftOut(path: p, why: .nestedRepo)); continue }
      if big.contains(p) { out.append(LeftOut(path: p, why: .large)); continue }; var s = stat(); if at == nil, lstat(dir + "/" + p, &s) == 0, s.st_mode & S_IFMT == S_IFREG, Int(s.st_size) > large { out.append(LeftOut(path: p, why: .large)); continue }
      add.append(p)
    }
    if !drop.isEmpty { try Git.text(dir, ["update-index", "--force-remove", "-z", "--stdin"], env: env, input: Git.joined(drop)) }
    // A file that became a folder, or the reverse, needs its old entry removed first.
    if !add.isEmpty { try Git.text(dir, ["update-index", "--add", "--remove", "--replace", "-z", "--stdin"], env: env, input: Git.joined(add)) }
    return (try Git.text(dir, ["write-tree"], env: env), out)
  }

  /// A commit of the files as they are now, held by a ref. Branch, index, stash and files stay as they were.
  public static func snapshot(_ root: String, id: String, large: Int = 50 << 20) throws -> (base: String, leftOut: [LeftOut]) {
    let h = try Git.raw(root, ["rev-parse", "--verify", "-q", "HEAD"]), parent = h.code == 0 ? String(decoding: h.out, as: UTF8.self).trimmingCharacters(in: .newlines) : nil, t = try tree(root, from: parent, large: large)
    let base = try Git.text(root, ["commit-tree", t.tree] + (parent.map { ["-p", $0] } ?? []) + ["-m", "Irbis snapshot \(id)"], env: who); try Git.text(root, ["update-ref", ref(id, "base"), base]); return (base, t.leftOut)
  }
  /// The last commit of an open pull request, fetched from its server, without files that may hold secrets. Your folder and branch are not looked at.
  static func branch(_ root: String, id: String, _ o: Onto) throws -> (base: String, leftOut: [LeftOut]) {
    let f = try Ship.run(root, ["fetch", "-q", "--no-tags", "--no-write-fetch-head", o.remote, "+refs/heads/\(o.branch):\(ref(id, "base"))"], limit: 120); guard f.code == 0 else { throw Problem("Irbis could not get \(o.branch) from \(o.remote). Check your connection, then try again.") }
    let on = try Git.text(root, ["rev-parse", "--verify", ref(id, "base") + "^{commit}"]), tmp = try scratch(root); defer { unscratch(root, tmp) }
    let env = ["GIT_INDEX_FILE": tmp + "/index"]; try Git.text(root, ["read-tree", on], env: env); let drop = try Git.zlist(root, ["ls-files", "-z"], env: env).filter(Secrets.isSecret); if !drop.isEmpty { try Git.text(root, ["update-index", "--force-remove", "-z", "--stdin"], env: env, input: Git.joined(drop)) }
    let base = try Git.text(root, ["commit-tree", Git.text(root, ["write-tree"], env: env), "-p", on, "-m", "Irbis snapshot \(id)"], env: who); try Git.text(root, ["update-ref", ref(id, "base"), base]); return (base, drop.map { LeftOut(path: $0, why: .secret) })
  }
  public static func add(_ root: String, dir: String, commit: String) throws {
    if Remote.split(root) != nil { try Git.text(root, ["worktree", "prune"]); try Git.text(root, ["worktree", "add", "--detach", "--force", dir, commit]); return }
    let new = !FileManager.default.fileExists(atPath: dir); try FileManager.default.createDirectory(atPath: (dir as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try Git.text(root, ["worktree", "prune"])
    do { try Git.text(root, ["worktree", "add", "--detach", "--force", dir, commit]) } catch { if new { try? FileManager.default.removeItem(atPath: dir); _ = try? Git.raw(root, ["worktree", "prune"]) }; throw error }
  }
  /// Commits what the agent left behind. Secrets it made stay out and are named.
  public static func capture(_ root: String, dir: String, id: String, base: String) throws -> (result: String, files: [FileChange], hidden: [String]) {
    let t = try tree(dir, from: base, large: .max), r = try Git.text(root, ["commit-tree", t.tree, "-p", base, "-m", "Irbis result \(id)"], env: who); try Git.text(root, ["update-ref", ref(id, "result"), r])
    return (r, try changes(root, base, r), t.leftOut.filter { $0.why == .secret }.map(\.path))
  }
  /// Which files differ while the agent is still working.
  public static func live(_ dir: String, base: String) throws -> [String] { Array(Set(try Git.zlist(dir, ["diff", "--name-only", "-z", "--ignore-submodules", base]) + Git.zlist(dir, ["ls-files", "-z", "--others", "--exclude-standard"]))).filter { !generated.test($0) && !Secrets.isSecret(path: $0) }.sorted() }

  private static let counts = Rx(#"^(-|\d+)\t(-|\d+)\t(.*)$"#, .dotMatchesLineSeparators)
  public static func changes(_ root: String, _ a: String, _ b: String) throws -> [FileChange] {
    let names = try Git.zlist(root, ["diff", "-M", "--name-status", "-z", a, b]), nums = try Git.data(root, ["diff", "-M", "--numstat", "-z", a, b]).split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    var stat: [String: (Int, Int, Bool)] = [:], i = 0; while i < nums.count { if let m = counts.match(nums[i]) { var p = m[3] ?? ""; if p.isEmpty { i += 2; p = nums[i] }; stat[p] = (Int(m[1]!) ?? 0, Int(m[2]!) ?? 0, m[1] == "-") }; i += 1 }
    var out: [FileChange] = []; i = 0
    while i + 1 < names.count { let code = names[i], first = names[i + 1]; i += 2; var p = first; let ren = code.first == "R" || code.first == "C"; if ren { p = names[i]; i += 1 }; let s = stat[p] ?? (0, 0, false); out.append(FileChange(path: p, oldPath: ren ? first : nil, status: ren ? .renamed : code.first == "A" ? .added : code.first == "D" ? .deleted : .modified, additions: s.0, deletions: s.1, binary: s.2)) }
    return out
  }
  /// For reading, with renames shown.
  public static func diff(_ root: String, _ a: String, _ b: String) throws -> String { String(decoding: try Git.data(root, ["diff", "-M", "--no-color", "--no-ext-diff", a, b]), as: UTF8.self) }
  /// For applying: byte exact, every change spelled out.
  public static func patch(_ root: String, _ a: String, _ b: String) throws -> Data { try Git.data(root, ["diff", "--no-renames", "--binary", "--full-index", "--no-color", "--no-ext-diff", "--no-textconv", a, b]) }

  /// Only a direct child of Irbis's own worktrees folder may ever be removed.
  public static func isOwn(_ dir: String, home: String) -> Bool { let far = Remote.split(home); if let far, !far.path.hasSuffix("/.nokto/work") { return false }; guard far != nil || home.hasPrefix("/"), home.split(separator: "/").count >= 2, dir.hasPrefix(home + "/") else { return false }; let n = dir.dropFirst(home.count + 1); return !n.isEmpty && !n.contains("/") && n != "." && n != ".." }
  public struct Refused: Error, CustomStringConvertible { public let dir: String; public var description: String { "Refusing to remove \(dir)" } }
  public static func remove(_ root: String, dir: String, home: String) throws {
    guard isOwn(dir, home: home) else { throw Refused(dir: dir) }; if let d = Remote.split(dir) { return try Remote.remove(d.server, Remote.plain(root), d.path) }; let fm = FileManager.default
    if fm.fileExists(atPath: root) { _ = try? Git.raw(root, ["worktree", "remove", "--force", "--force", dir]) }
    if fm.fileExists(atPath: dir) { try fm.removeItem(atPath: dir) }; if fm.fileExists(atPath: root) { _ = try? Git.raw(root, ["worktree", "prune"]) }
  }
  public static func dropRefs(_ root: String, id: String) { guard Remote.split(root) != nil || FileManager.default.fileExists(atPath: root) else { return }; guard !id.isEmpty, let l = try? Git.text(root, ["for-each-ref", "--format=delete %(refname)", "refs/irbis/\(id)", "refs/nokto/\(id)"]), !l.isEmpty else { return }; _ = try? Git.raw(root, ["update-ref", "--stdin"], input: Data((l + "\n").utf8)) }
}

/// Copies node_modules with APFS copy-on-write: no network and almost no disk.
public enum Clone {
  public static func modules(from: String, to: String) throws -> [String] {
    let fm = FileManager.default; var found: [String] = []
    func walk(_ rel: String, _ depth: Int) { for n in (try? fm.contentsOfDirectory(atPath: from + "/" + rel)) ?? [] { let r = rel.isEmpty ? n : rel + "/" + n; var s = stat(); guard n != ".git", lstat(from + "/" + r, &s) == 0, s.st_mode & S_IFMT == S_IFDIR else { continue }; if n == "node_modules" { found.append(r) } else if depth < 2 { walk(r, depth + 1) } } }
    walk("", 0)
    for r in found where !fm.fileExists(atPath: to + "/" + r) { let d = to + "/" + r; try fm.createDirectory(atPath: (d as NSString).deletingLastPathComponent, withIntermediateDirectories: true); if clonefile(from + "/" + r, d, 0) != 0 { try fm.copyItem(atPath: from + "/" + r, toPath: d) } }
    return found
  }
}

/// Tossed cards keep their change for 7 days.
public struct TossBin {
  public let home: String; public init(home: String) { self.home = home }
  public struct Missing: Error, CustomStringConvertible { public let description: String }
  private func folder(_ id: String) throws -> String { guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw Missing(description: "Not a card: \(id)") }; return home + "/" + id }
  public func toss(_ id: String, at: Date = Date()) throws { let d = try folder(id); guard FileManager.default.fileExists(atPath: d + "/change.patch") else { throw Missing(description: "The change of this card is not saved yet") }; try Data(String(at.timeIntervalSince1970).utf8).write(to: URL(fileURLWithPath: d + "/tossed"), options: .atomic) }
  public func tossed() -> [(id: String, at: Date)] { ((try? FileManager.default.contentsOfDirectory(atPath: home)) ?? []).compactMap { id in guard let d = try? folder(id), let s = try? String(contentsOfFile: d + "/tossed", encoding: .utf8), let t = Double(s) else { return nil }; return (id, Date(timeIntervalSince1970: t)) }.sorted { $0.at > $1.at } }
  public func recover(_ id: String) throws -> Data { let d = try folder(id); guard let p = FileManager.default.contents(atPath: d + "/change.patch") else { throw Missing(description: "This change is gone. Tossed changes are kept for 7 days") }; try? FileManager.default.removeItem(atPath: d + "/tossed"); return p }
  public func purge(now: Date = Date()) { for t in tossed() where now.timeIntervalSince(t.at) > 7 * 86400 { if let d = try? folder(t.id) { try? FileManager.default.removeItem(atPath: d) } } }
}
