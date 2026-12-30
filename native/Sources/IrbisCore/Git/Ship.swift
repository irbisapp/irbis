import Foundation

/// Commits your work, pushes it and opens a pull request, the way you would by hand: your git, your name, your hooks, your signing key. Only a click on this Mac starts it, and nothing is ever forced.
public enum Ship {
  /// What happens after the commit.
  public enum Goal: String, CaseIterable { case commit = "Nothing", push = "Push", pull = "Push and open a pull request" }
  public struct File: Equatable {
    public enum Flag: Equatable { case secret, large(Int), generated }
    /// The two letters of git status. `partly` is staged once and changed again since.
    public var path: String, code: String, flag: Flag? = nil; public var staged: Bool { !" ?".contains(code.first ?? " ") }; public var partly: Bool { staged && !code.hasSuffix(" ") }; var new: Bool { code == "??" }
    public init(path: String, code: String, flag: Flag? = nil) { self.path = path; self.code = code; self.flag = flag }
  }
  /// Where your work goes. `path` is owner and name.
  public struct Remote: Equatable { public var name: String, host: String?, path: String?; public var shown: String { host.map { "\($0)/\(path ?? "")" } ?? name }; var gitHub: Bool { host?.contains("github") == true && path?.split(separator: "/").count == 2 } }
  public struct Place {
    public var root: String, branch: String?, main: String?, remote: Remote?, target: String, files: [File], busy: String?
    /// Commits that are not on the remote yet, those a pull request would hold, the last one, and the names of all branches.
    public var ahead = 0, over = 0, last: (title: String, body: String)? = nil, taken: Set<String> = [], follows = false, other: Remote? = nil
    public var onMain: Bool { branch == nil || branch == main || main == nil && ["main", "master"].contains(branch!) }
    /// A push needs a branch, and a pull request one of its own.
    public func needsBranch(_ g: Goal) -> Bool { g == .pull && onMain || g == .push && branch == nil }
  }
  /// What GitHub says about the other end, through your own `gh`.
  public struct Into: Equatable { public struct Pull: Equatable { public var link: String, number: Int }; public var repo: String, main: String, open: Pull? = nil }
  public struct Stuck: Error, Equatable, CustomStringConvertible { public var words: String, log = ""; public var description: String { words } }

  // ---- your git ----

  /// `Remote` is the other end of a push in here. The server a project is on goes by this name.
  typealias Far = IrbisCore.Remote
  /// Where a program of this Mac starts. `gh` is asked here, with the full name of the repository, also for a project on a server.
  static func near(_ root: String) -> String { Far.split(root) == nil ? root : NSHomeDirectory() }

  static func env(_ root: String) -> [String: String] {
    var e = LoginEnv.get().filter { !["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_EDITOR"].contains($0.key) }; e["GIT_TERMINAL_PROMPT"] = "0"; e["GIT_EDITOR"] = "true"; e["LC_ALL"] = nil; e["LC_MESSAGES"] = "C"; if e["LANG"] == nil { e["LANG"] = "en_US.UTF-8" }
    // Without a terminal, ssh may not ask for anything.
    if e["GIT_SSH_COMMAND"] == nil, e["GIT_SSH"] == nil, (try? Git.raw(root, ["config", "core.sshCommand"]))?.code != 0 { e["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=20" }; return e
  }
  static func run(_ root: String, _ args: [String], input: Data = Data(), limit: TimeInterval = 900) throws -> Exec { if let f = Far.split(root) { return try Far.yours(f.server, f.path, args, input: input, limit: limit) }; return try Exec.run(LoginEnv.which("git") ?? "/usr/bin/git", args, cwd: root, env: env(root), input: input, timeout: limit) }
  static func pathspec(_ p: [String]) -> Data { Git.joined(p.map { ":(top,literal)" + $0 }) }
  private static func line(_ root: String, _ a: [String]) -> String? { guard let r = try? Git.raw(root, a), r.code == 0 else { return nil }; let s = String(decoding: r.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines); return s.isEmpty ? nil : s }

  // ---- looking ----

  private static let generated = Rx(#"(^|/)(node_modules|\.venv|venv|__pycache__|\.pytest_cache|\.next|\.turbo|DerivedData)/|(^|/)\.DS_Store$"#), scp = Rx(#"^(?:[^@/\s]+@)?([^:/\s]+):(?!//)(.+)$"#), url = Rx(#"^\w+://(?:[^@/]*@)?([^:/]+)(?::\d+)?/(.+)$"#)
  public static func files(_ root: String) throws -> [File] {
    let all = try Git.zlist(root, ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames", "--ignore-submodules=dirty"]), at = Far.split(root), big = try at.map { try Far.large($0.server, $0.path, all.map { String($0.dropFirst(3)) }.filter { !$0.isEmpty && !$0.hasSuffix("/") }, over: 50 << 20) } ?? []
    return all.compactMap { e in
      let p = String(e.dropFirst(3)); guard !p.hasSuffix("/"), !p.isEmpty else { return nil }; var f = File(path: p, code: String(e.prefix(2))), s = stat()
      if Secrets.isSecret(path: p) { f.flag = .secret } else if f.new, generated.test(p) { f.flag = .generated } else if let at { if big.contains(p) { f.flag = .large(Far.size(at.server, at.path, p) >> 20) } } else if lstat(root + "/" + p, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 50 << 20 { f.flag = .large(Int(s.st_size >> 20)) }; return f }
  }
  static func remote(_ name: String, _ u: String?, on far: String? = nil) -> Remote? {
    guard let u, let m = (u.hasPrefix("/") || u.hasPrefix(".") || u.hasPrefix("file:") ? nil : url.match(u) ?? scp.match(u)), var h = m[1], var p = m[2] else { return nil }
    // A name of your own from ~/.ssh/config.
    if !h.contains("."), h != "localhost", let r = far.map({ n in try? Far.run(n, "ssh -G -- \(Far.quoted(h)) 2>/dev/null", timeout: 15) }) ?? (try? Exec.run("/usr/bin/ssh", ["-G", "--", h], cwd: "/", env: ShellEnv.clean(), timeout: 5)), let l = String(decoding: r.out, as: UTF8.self).components(separatedBy: "\n").first(where: { $0.hasPrefix("hostname ") }) { h = String(l.dropFirst(9)) }
    while p.hasPrefix("/") { p.removeFirst() }; if p.hasSuffix("/") { p.removeLast() }; if p.hasSuffix(".git") { p.removeLast(4) }; return Remote(name: name, host: h.lowercased(), path: p)
  }
  static func remote(_ root: String, _ n: String) -> Remote { let f = Far.split(root)?.server; return remote(n, line(root, ["remote", "get-url", "--push", n]), on: f) ?? remote(n, line(root, ["remote", "get-url", n]), on: f) ?? Remote(name: n, host: nil, path: nil) }
  /// Reads everything the panel shows. Nothing is fetched, and nothing changes. Blocks.
  public static func look(_ dir: String) throws -> Place {
    guard let g = try RepoInfo.read(dir) else { throw Problem("There is no git repository here.") }; let root = g.root, f = try files(root), branch = g.detached ? nil : g.branch, all = (line(root, ["remote"]) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }
    let own = branch.flatMap { b in line(root, ["config", "branch.\(b).pushRemote"]) ?? line(root, ["config", "remote.pushDefault"]) ?? line(root, ["config", "branch.\(b).remote"]) }, name = own.flatMap { all.contains($0) ? $0 : nil } ?? (all.contains("origin") ? "origin" : all.first)
    var p = Place(root: root, branch: branch, main: nil, remote: name.map { remote(root, $0) }, target: branch ?? "", files: f, busy: g.operation.map { "A \($0) is not finished here. Finish or stop it first." } ?? (f.contains { FileRow.letter($0.code) == "!" } ? "Some files still have conflicts. Resolve them first." : nil))
    p.taken = Set((line(root, ["for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes"]) ?? "").components(separatedBy: "\n").map { r in r.hasPrefix("refs/heads/") ? String(r.dropFirst(11)) : r.dropFirst(13).split(separator: "/", maxSplits: 1).dropFirst().joined() })
    if g.hasCommits, let l = line(root, ["log", "-1", "--format=%s%x00%b"]) { let s = l.components(separatedBy: "\0"); p.last = (s[0], s.count > 1 ? s[1].trimmingCharacters(in: .whitespacesAndNewlines) : "") }
    if let n = name {
      let has = { (b: String) in (try? Git.raw(root, ["show-ref", "--verify", "-q", "refs/remotes/\(n)/\(b)"]))?.code == 0 }
      p.main = line(root, ["symbolic-ref", "-q", "refs/remotes/\(n)/HEAD"]).map { String($0.dropFirst("refs/remotes/\(n)/".count)) } ?? ["main", "master", "trunk", "develop"].first(where: has)
      if let b = branch { p.follows = line(root, ["config", "branch.\(b).merge"]) != nil; if let t = line(root, ["rev-parse", "--abbrev-ref", "\(b)@{push}"]), t.hasPrefix(n + "/") { p.target = String(t.dropFirst(n.count + 1)) } }
      if g.hasCommits { p.ahead = line(root, ["rev-list", "--count", "HEAD", "--not", "--remotes=\(n)"]).flatMap(Int.init) ?? 0; p.over = p.main.flatMap { m in has(m) ? line(root, ["rev-list", "--count", "refs/remotes/\(n)/\(m)..HEAD"]).flatMap(Int.init) : nil } ?? p.ahead }
      if n != "upstream", all.contains("upstream") { let u = remote(root, "upstream"); if u.host == p.remote?.host { p.other = u } }
    }
    return p
  }
  /// Asks GitHub where a pull request would go. nil without `gh`, or when it is not signed in. Blocks.
  public static func ask(_ p: Place, branch: String?) -> Into? {
    guard let r = p.remote, r.gitHub, let h = r.host, let path = r.path else { return nil }; struct Repo: Decodable { struct Up: Decodable { struct Who: Decodable { var login: String }; var name: String, owner: Who }; struct Ref: Decodable { var name: String }; var nameWithOwner: String, parent: Up?, defaultBranchRef: Ref? }
    let read = { (n: String) in gh(p.root, ["repo", "view", "\(h)/\(n)", "--json", "nameWithOwner,parent,defaultBranchRef"]).flatMap { try? JSONDecoder().decode(Repo.self, from: $0) } }
    guard let one = read(path), let to = one.parent.map({ read("\($0.owner.login)/\($0.name)") }) ?? one, let main = to.defaultBranchRef?.name else { return nil }; var i = Into(repo: to.nameWithOwner, main: main)
    struct Pull: Decodable { struct Who: Decodable { var login: String }; var url: String, number: Int, headRepositoryOwner: Who? }
    if let b = branch, let d = gh(p.root, ["pr", "list", "--repo", "\(h)/\(i.repo)", "--head", b, "--state", "open", "--json", "url,number,headRepositoryOwner"]), let l = try? JSONDecoder().decode([Pull].self, from: d), let x = l.first(where: { $0.headRepositoryOwner?.login.lowercased() == one.nameWithOwner.split(separator: "/")[0].lowercased() }), safe(x.url, h) { i.open = .init(link: x.url, number: x.number) }
    return i
  }
  static func gh(_ root: String, _ a: [String], limit: TimeInterval = 20) -> Data? { guard let g = LoginEnv.which("gh"), let r = try? Exec.run(g, a, cwd: near(root), env: quiet(near(root)), timeout: limit), r.code == 0 else { return nil }; return r.out }
  private static func quiet(_ root: String) -> [String: String] { env(root).merging(["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"]) { $1 } }
  static func safe(_ u: String, _ host: String) -> Bool { guard let x = URL(string: u) else { return false }; return x.scheme == "https" && x.host?.lowercased() == host && x.user == nil }

  // ---- keys that should not leave ----

  /// Added lines that look like a real key or password, such as "app.js, line 4".
  public static func keys(_ root: String, _ files: [File]) -> [String] {
    var out: [String] = []; let new = files.filter { $0.new || $0.code.first == "A" || $0.code == " A" }, rest = Set(files.map(\.path)).subtracting(new.map(\.path))
    if let at = Far.split(root) { if let d = try? Far.fresh(at.server, at.path, new.map(\.path)) { out += keys(String(decoding: d, as: UTF8.self)) } } else { for f in new { var s = stat(); guard lstat(root + "/" + f.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size < 2 << 20, let t = Disk.read(root + "/" + f.path) else { continue }; for (n, l) in t.components(separatedBy: "\n").enumerated() where Secrets.looksReal(l) { out.append("\(f.path), line \(n + 1)") } } }
    if !rest.isEmpty, let d = try? Git.data(root, ["diff", "HEAD", "-U0", "--no-renames", "--no-ext-diff", "--no-color"]) { out += keys(String(decoding: d, as: UTF8.self)) { rest.contains($0) } }; return out
  }
  private static let hunk = Rx(#"^@@ -\S+ \+(\d+)"#)
  public static func keys(patch: Data) -> [String] { keys(String(decoding: patch, as: UTF8.self)) }
  static func keys(_ diff: String, _ on: (String) -> Bool = { _ in true }) -> [String] {
    var out: [String] = [], path = "", n = 0, body = false
    for l in diff.components(separatedBy: "\n") {
      if l.hasPrefix("diff --git ") { body = false } else if !body, l.hasPrefix("+++ ") { path = l.hasPrefix("+++ b/") ? String(l.dropFirst(6)).trimmingCharacters(in: CharacterSet(charactersIn: "\t")) : "" } else if let m = l.hasPrefix("@@ ") ? hunk.match(l) : nil { body = true; n = Int(m[1]!) ?? 0 }
      else if body, l.hasPrefix("+") { if on(path), Secrets.looksReal(String(l.dropFirst())) { out.append("\(path), line \(n)") }; n += 1 } else if body, l.hasPrefix(" ") { n += 1 }
    }; return out
  }

  // ---- words ----

  /// A branch name out of a title, that no branch has yet.
  public static func name(_ title: String, taken: Set<String>) -> String {
    var s = "", low = Set<String>(); for c in title.lowercased().folding(options: .diacriticInsensitive, locale: nil) { if c.isASCII, c.isLetter || c.isNumber { s.append(c) } else if !s.isEmpty, !s.hasSuffix("-"), c != "'" && c != "`" { s.append("-") } }
    if s.count > 40 { s = String(s.prefix(41)); s = s.lastIndex(of: "-").map { String(s[..<$0]) } ?? String(s.prefix(40)) }; while s.hasSuffix("-") { s.removeLast() }; if s.isEmpty { s = "changes" }
    taken.forEach { low.insert($0.lowercased()) }; var n = 2, o = s; while low.contains(o) || low.contains(where: { $0.hasPrefix(o + "/") }) { o = "\(s)-\(n)"; n += 1 }; return o
  }
  public static func fine(_ branch: String) -> Bool { !branch.isEmpty && !branch.hasPrefix("-") && (try? Git.raw("/", ["check-ref-format", "--branch", branch]))?.code == 0 }
  private static let first = Rx(#"^(.+?[.!?])(?:\s|$)"#), me = Rx(#"^(?:I['’]ve|I have|I) (?:now |just |also )?(?=[a-z])"#), marks = Rx(#"\*\*|__|^#+\s*"#, .anchorsMatchLines)
  /// A title and a description from what an agent said and what Irbis saw. No path of this Mac and nothing about who made it.
  public static func words(_ c: Card) -> (title: String, body: String) {
    let here = { (s: String) in Rx(#"/[^\s`'"]*/(?:worktrees|\.nokto/work)/[a-z0-9-]+/"#).replace(s, "").replacingOccurrences(of: c.project + "/", with: "").replacingOccurrences(of: Far.plain(c.project) + "/", with: "").replacingOccurrences(of: NSHomeDirectory(), with: "~") }
    let all = marks.replace(here(Secrets.redact(c.summary ?? "")), "").trimmingCharacters(in: .whitespacesAndNewlines), top = all.components(separatedBy: "\n")[0].trimmingCharacters(in: .whitespaces), one = first.match(top + " ")?[1] ?? top
    var t = me.replace(one, ""), body = all; if t != one { t = t.prefix(1).uppercased() + t.dropFirst() }; while let l = t.last, ".:!,;".contains(l) { t.removeLast() }
    if t.isEmpty { t = here(c.request).components(separatedBy: "\n")[0] } else if t.count <= 72, let r = all.range(of: one) { body = String(all[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) }
    if t.count > 72 { t = String(t.prefix(73)); t = t.lastIndex(of: " ").map { String(t[..<$0]) } ?? String(t.prefix(72)) }
    return (t, [body, c.issue.map { "Closes #\($0)" } ?? "", proof(c).map(here).joined(separator: "\n")].filter { !$0.isEmpty }.joined(separator: "\n\n"))
  }
  /// Only what Irbis ran itself.
  static func proof(_ c: Card) -> [String] {
    var out: [String] = []; if let p = c.proof, p.state == .fixed, let a = p.before, let b = p.after { out.append("`\(p.command)` failed before this change (exit \(a.exitCode)) and passes after it (exit \(b.exitCode)).") }
    if c.checks.status == .passed, let k = c.checks.command, k != c.proof?.command || out.isEmpty { out.append("`\(k)` passes.") }; return out.map(Secrets.redact)
  }

  // ---- the change of an agent, without your folder ----

  /// Where such a change fits: on the main branch, or else on yours. nil when it builds on edits that are not committed. Blocks.
  public static func ground(_ p: Place, patch: Data) -> (ref: String, main: Bool)? {
    for (r, m) in [(p.remote.flatMap { r in p.main.map { "refs/remotes/\(r.name)/\($0)" } }, true), ("HEAD", false)] { if let r, let sha = line(p.root, ["rev-parse", "--verify", "-q", r + "^{commit}"]), fits(p.root, sha, patch) { return (sha, m) } }; return nil
  }
  /// The same for an open pull request: its branch as it is on the server right now. Blocks.
  public static func ground(_ p: Place, patch: Data, onto o: Onto, card: String) throws -> String? {
    let r = Worktree.ref(card, "onto"), f = try run(p.root, ["fetch", "-q", "--no-tags", "--no-write-fetch-head", o.remote, "+refs/heads/\(o.branch):\(r)"], limit: 120); guard f.code == 0 else { throw Stuck(words: "Irbis could not get \(o.branch) from \(o.remote). Check your connection, then try again.") }
    guard let sha = line(p.root, ["rev-parse", "--verify", "-q", r + "^{commit}"]) else { return nil }; return fits(p.root, sha, patch) ? sha : nil
  }
  private static func fits(_ root: String, _ sha: String, _ patch: Data) -> Bool {
    guard let t = try? Worktree.scratch(root) else { return false }; defer { Worktree.unscratch(root, t) }; let e = ["GIT_INDEX_FILE": t + "/index"]
    return (try? Git.raw(root, ["read-tree", sha], env: e))?.code == 0 && (try? Git.raw(root, ["apply", "--cached", "--check", "--whitespace=nowarn"], env: e, input: patch))?.code == 0
  }
}

/// One way from your files to the server. What is done stays done, so a second try only does the rest.
public final class Trip {
  /// `patch` is the change of an agent. It is committed in a copy of its own, and your folder, branch and index stay as they are.
  public struct Plan {
    public var files: [String], title: String, body: String, goal: Ship.Goal, branch: String?, draft = false, into: Ship.Into? = nil, patch: (data: Data, on: String, dir: String, home: String)? = nil, onto: Onto? = nil
    public init(files: [String] = [], title: String, body: String = "", goal: Ship.Goal, branch: String? = nil, draft: Bool = false, into: Ship.Into? = nil, patch: (data: Data, on: String, dir: String, home: String)? = nil, onto: Onto? = nil) { self.onto = onto; self.files = files; self.title = title; self.body = body; self.goal = goal; self.branch = branch; self.draft = draft; self.into = into; self.patch = patch }
  }
  public struct Done { public var branch: String; public var commit: String?, pull: String?, number: Int?, page: String? }
  public let place: Ship.Place; public private(set) var commit: String?, branch: String?, pushed = false; private var target = "", offered: String?
  public init(_ p: Ship.Place) { place = p }
  private var root: String { place.root }
  private func git(_ a: [String], _ input: Data = Data()) throws { let r = try Ship.run(root, a, input: input); if r.code != 0 { throw Ship.stuck(r, a[0], place, target) } }

  /// Blocks, for as long as your hooks take. `say` tells which step it is at.
  public func go(_ p: Plan, say: @escaping (String) -> Void) throws -> Done {
    if branch == nil {
      if p.patch != nil || !p.files.isEmpty { say("Committing") }; if p.patch != nil { try apart(p) } else { try here(p) }
      target = p.patch == nil && p.branch == nil ? place.target : branch!
    }
    if let o = p.onto {
      if !pushed { say("Pushing"); target = o.branch; let x = try Ship.run(root, ["push", o.remote, "\(commit!):refs/heads/\(o.branch)"]); guard x.code == 0 else { throw Ship.stuck(x, "push", place, target) }; pushed = true }
      return Done(branch: o.branch, commit: commit, pull: o.link, number: o.number)
    }
    var out = Done(branch: branch!, commit: commit); guard p.goal != .commit, let r = place.remote else { return out }
    if !pushed {
      say("Pushing"); let new = p.patch != nil || p.branch != nil || !place.follows, x = try Ship.run(root, ["push"] + (new ? ["-u"] : []) + [r.name, "refs/heads/\(branch!):refs/heads/\(target)"]); guard x.code == 0 else { throw Ship.stuck(x, "push", place, target) }
      pushed = true; offered = Ship.link(x.err, r.host)
    }
    guard p.goal == .pull else { return out }; if let o = p.into?.open, p.branch == nil, p.patch == nil { out.pull = o.link; out.number = o.number; return out }
    say("Opening the pull request"); if let i = p.into { let l = try Ship.pull(place, p, i, target); out.pull = l.link; out.number = l.number } else { out.page = Ship.page(r, place.other, place.main ?? "main", target, p.title, p.body) ?? offered }; return out
  }
  private func here(_ p: Plan) throws {
    let now = try Ship.look(root); if let b = now.busy { throw Ship.Stuck(words: b) }; guard now.branch == place.branch else { throw Ship.Stuck(words: "This project is on another branch now. Close this and look again.") }
    let want = Set(p.files), l = now.files.filter { want.contains($0.path) }; if !p.files.isEmpty, l.isEmpty { throw Ship.Stuck(words: "These files have no changes anymore.") }
    let from = try? Git.text(root, ["rev-parse", "--verify", "-q", "HEAD"]); if let b = p.branch { try git(["switch", "-q", "-c", b]) }
    if !l.isEmpty {
      let new = l.filter(\.new).map(\.path), t = try Worktree.scratch(root), f = t + "/message"; defer { Worktree.unscratch(root, t) }
      do {
        let m = Data(Self.message(p).utf8); if let at = Remote.split(root) { try Remote.put(at.server, m, f) } else { try m.write(to: URL(fileURLWithPath: f)) }; let stdin = ["--pathspec-from-file=-", "--pathspec-file-nul"]
        if !new.isEmpty { try git(["add", "--intent-to-add"] + stdin, Ship.pathspec(new)) }; try git(["commit", "-q", "--only", "--cleanup=whitespace", "-F", f] + stdin, Ship.pathspec(l.map(\.path)))
      } catch {
        // Back to how it was. What you had staged was never touched.
        if !new.isEmpty { _ = try? Git.raw(root, ["update-index", "--force-remove", "-z", "--stdin"], input: Git.joined(new)) }
        if let b = p.branch { let back = place.branch.map { ["switch", "-q", $0] } ?? ["switch", "-q", "--detach", from ?? "HEAD"]; if (try? Ship.run(root, back))?.code == 0 { _ = try? Git.raw(root, ["branch", "-D", b]) } }; throw error
      }
      commit = try? Git.text(root, ["rev-parse", "HEAD"])
    }
    branch = p.branch ?? place.branch ?? ""
  }
  private func apart(_ p: Plan) throws {
    let x = p.patch!, b = p.onto?.branch ?? p.branch!; var made = false; if Disk.exists(x.dir) { try Worktree.remove(root, dir: x.dir, home: x.home) }; do {
      try git(p.onto == nil ? ["worktree", "add", "-q", "-b", b, x.dir, x.on] : ["worktree", "add", "-q", "--detach", x.dir, x.on]); made = p.onto == nil; if let at = Remote.split(root) { _ = try? Remote.modules(at.server, from: at.path, to: Remote.plain(x.dir)) } else { _ = try? Clone.modules(from: root, to: x.dir) }; try Git.text(x.dir, ["apply", "--index", "--whitespace=nowarn"], input: x.data)
      let r = try Ship.run(x.dir, ["commit", "-q", "--cleanup=whitespace", "-F", "-"], input: Data(Self.message(p).utf8)); if r.code != 0 { throw Ship.stuck(r, "commit", place, b) }; commit = try Git.text(x.dir, ["rev-parse", "HEAD"])
    } catch { try? Worktree.remove(root, dir: x.dir, home: x.home); if made { _ = try? Git.raw(root, ["branch", "-D", b]) }; throw error }
    try? Worktree.remove(root, dir: x.dir, home: x.home); branch = b
  }
  private static func message(_ p: Plan) -> String { p.title.trimmingCharacters(in: .whitespacesAndNewlines) + (p.body.isEmpty ? "" : "\n\n" + p.body.trimmingCharacters(in: .whitespacesAndNewlines)) + "\n" }
}

extension Ship {
  private static let mark = Rx(#"\x1b\[[0-?]*[ -/]*[@-~]"#), links = Rx(#"https://[^\s"'<>]+"#), number = Rx(#"/pull/(\d+)"#)
  /// What went wrong, in plain words, with the last lines git or a hook wrote.
  static func stuck(_ r: Exec, _ step: String, _ p: Place, _ target: String) -> Stuck {
    let all = mark.replace(r.err + "\n" + String(decoding: r.out, as: UTF8.self), "").replacingOccurrences(of: "\r", with: "\n"), low = all.lowercased(), log = Secrets.redact(all.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(14).joined(separator: "\n")), has = { (w: [String]) in w.contains { low.contains($0) } }, to = p.remote?.shown ?? "the server"
    if r.code == 137 { return Stuck(words: "This took longer than 15 minutes, so Irbis stopped it.", log: log) }
    if has(["index.lock"]) { return Stuck(words: "Another program is using git in this project. Try again in a moment.") }
    if has(["please tell me who you are", "empty ident name", "unable to auto-detect email"]) { return Stuck(words: "Git does not know your name yet. Set user.name and user.email with git config, then try again.") }
    guard step == "push" else { return step == "switch" || step == "worktree" ? Stuck(words: "Git could not make the branch.", log: log) : has(["failed to sign", "gpg failed"]) ? Stuck(words: "Git could not sign the commit.", log: log) : Stuck(words: "Nothing was committed. Git or a hook of this project said no.", log: log) }
    if has(["(fetch first)", "(non-fast-forward)"]) { return Stuck(words: "\(target) on \(to) has commits that are not here. Pull them first, then try again.") }
    if has(["protected branch", "gh006"]) { return Stuck(words: "\(target) is protected on \(to). Open a pull request instead.", log: log) }
    if has(["permission denied (", "authentication failed", "could not read username", "could not read password", "terminal prompts disabled", "host key verification failed", "403"]) { return Stuck(words: "\(to) did not let you in. Push once in a terminal to sign in, then try again.", log: log) }
    if has(["could not resolve host", "timed out", "network is unreachable", "couldn't connect", "failed to connect"]) { return Stuck(words: "There is no connection to \(to).", log: log) }; return Stuck(words: "The push did not go through.", log: log)
  }
  static func pull(_ p: Place, _ x: Trip.Plan, _ i: Into, _ head: String) throws -> (link: String, number: Int?) {
    guard let r = p.remote, let h = r.host, let path = r.path, let g = LoginEnv.which("gh") else { throw Stuck(words: "The GitHub command line tool is gone.") }; let mine = path.lowercased() == i.repo.lowercased()
    let e = try Exec.run(g, ["pr", "create", "--repo", "\(h)/\(i.repo)", "--title", x.title, "--body-file", "-", "--base", i.main, "--head", mine ? head : "\(path.split(separator: "/")[0]):\(head)"] + (x.draft ? ["--draft"] : []), cwd: near(p.root), env: quiet(near(p.root)), input: Data(x.body.utf8), timeout: 90)
    let said = String(decoding: e.out, as: UTF8.self) + "\n" + e.err; if e.code == 0 || said.contains("already exists"), let l = links.all(said).compactMap({ $0[0] }).last(where: { number.test($0) && safe($0, h) }) { return (l, number.match(l)?[1].flatMap(Int.init)) }
    throw Stuck(words: "The branch is pushed, but GitHub did not open the pull request.", log: Secrets.redact(mark.replace(said, "").trimmingCharacters(in: .whitespacesAndNewlines)))
  }
  private static func enc(_ s: String, slash: Bool = false) -> String { s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~" + (slash ? "/" : ""))) ?? "" }
  /// The server's own page for a new pull request, filled in. Too long for a link, the description is left out.
  static func page(_ r: Remote, _ other: Remote?, _ main: String, _ head: String, _ title: String, _ body: String) -> String? {
    guard let h = r.host, let p = r.path else { return nil }; let made: (String) -> String?
    if r.gitHub { let to = other?.gitHub == true ? other!.path! : p, who = to == p ? "" : p.split(separator: "/")[0] + ":"; made = { "https://\(h)/\(enc(to, slash: true))/compare/\(enc(main, slash: true))...\(who)\(enc(head, slash: true))?expand=1&title=\(enc(title))" + ($0.isEmpty ? "" : "&body=\(enc($0))") } }
    else if h.contains("gitlab") { made = { "https://\(h)/\(enc(p, slash: true))/-/merge_requests/new?merge_request%5Bsource_branch%5D=\(enc(head))&merge_request%5Btarget_branch%5D=\(enc(main))&merge_request%5Btitle%5D=\(enc(title))" + ($0.isEmpty ? "" : "&merge_request%5Bdescription%5D=\(enc($0))") } } else { return nil }
    return made(body).flatMap { $0.count > 7000 ? made("") : $0 }
  }
  /// The link a server writes when you push a new branch.
  static func link(_ said: String, _ host: String?) -> String? { guard let host else { return nil }; return said.components(separatedBy: "\n").filter { $0.hasPrefix("remote:") }.compactMap { links.match($0)?[0] }.first { safe($0, host) } }
}
extension Secrets {
  private static let real = [Rx(#"-----BEGIN [A-Z ]*PRIVATE KEY-----"#), Rx(#"\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|xox[abprs]-[\w-]{10,}|AKIA[0-9A-Z]{16}|AIza[\w-]{30,}|glpat-[\w-]{16,}|npm_[A-Za-z0-9]{30,}|[rs]k_live_\w{16,}|hf_\w{20,})"#), Rx(#"\beyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{8,}"#), Rx(#"\b[a-z][a-z0-9+.-]*://[^\s:/@]+:[^\s@/$\{<]{4,}@(?!localhost|127\.|example\.)"#)]
  /// Looks like a key that opens something, and not only like the word for one.
  static func looksReal(_ l: String) -> Bool { l.utf8.count >= 16 && real.contains { $0.test(l) } }
}
