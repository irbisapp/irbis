import Foundation

/// Your branches, what is new on the server, and what two people changed at once. Your git, on your click, and nothing is ever forced: when git would lose something of yours, it stays where it is and you read why.
public enum Branches {
  public struct Branch: Equatable {
    public var name: String, current = false, /// Only on this server so far, such as "origin".
      from: String? = nil, when = 0.0, /// Open in another folder of the same repository.
      place: String? = nil
  }
  public struct Look { public var root: String, current: String?, list: [Branch], /// What the branch follows, such as "origin/main", and how far apart they are, as of the last time anybody asked the server.
    follows: String?, ahead = 0, behind = 0, dirty = 0, remote: String?, taken: Set<String> = [] }
  static func line(_ root: String, _ a: [String]) -> String? { guard let r = try? Git.raw(root, a), r.code == 0 else { return nil }; let s = String(decoding: r.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines); return s.isEmpty ? nil : s }
  static func git(_ root: String, _ a: [String], limit: TimeInterval = 900) throws { let r = try Ship.run(root, a, limit: limit); if r.code != 0 { throw stuck(r, a) } }

  /// Reads only. Blocks.
  public static func look(_ dir: String) throws -> Look {
    guard let g = try RepoInfo.read(dir) else { throw Problem("There is no git repository here.") }; let root = g.root, now = g.detached ? nil : g.branch
    var l = Look(root: root, current: now, list: [], follows: now.flatMap { line(root, ["rev-parse", "--abbrev-ref", "\($0)@{upstream}"]) }, dirty: g.status.count, remote: nil), rest: [Branch] = []
    let remotes = (line(root, ["remote"]) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }; l.remote = remotes.contains("origin") ? "origin" : remotes.first
    for r in (line(root, ["for-each-ref", "--sort=-committerdate", "--format=%(refname)%09%(committerdate:unix)%09%(worktreepath)%09%(symref)", "refs/heads", "refs/remotes"]) ?? "").components(separatedBy: "\n") {
      let p = r.components(separatedBy: "\t"); guard p.count == 4, p[3].isEmpty else { continue }; let at = Double(p[1]) ?? 0
      if p[0].hasPrefix("refs/heads/") { let n = String(p[0].dropFirst(11)); l.list.append(Branch(name: n, current: n == now, when: at, place: p[2].isEmpty || n == now ? nil : p[2])) }
      else if let m = remotes.filter({ p[0].hasPrefix("refs/remotes/\($0)/") }).max(by: { $0.count < $1.count }) { rest.append(Branch(name: String(p[0].dropFirst(14 + m.count)), from: m, when: at)) }
    }
    let mine = Set(l.list.map(\.name)); l.taken = mine.union(rest.map(\.name)); var seen = mine
    // The same name on two servers: the first server wins, as with git itself.
    for b in rest.sorted(by: { ($0.from == l.remote ? 0 : 1, -$0.when) < ($1.from == l.remote ? 0 : 1, -$1.when) }) where seen.insert(b.name).inserted { l.list.append(b) }
    if l.follows != nil, let c = line(root, ["rev-list", "--left-right", "--count", "HEAD...@{upstream}"])?.split(whereSeparator: \.isWhitespace).compactMap({ Int($0) }), c.count == 2 { l.ahead = c[0]; l.behind = c[1] }; return l
  }
  /// Asks the server what is new. Only what is known about it changes, none of your files. Blocks.
  public static func fetch(_ l: Look) throws { let r = l.current.flatMap { line(l.root, ["config", "branch.\($0).remote"]) }.flatMap { $0 == "." ? nil : $0 } ?? l.remote; guard let r else { throw Ship.Stuck(words: "This project has no server.") }; try git(l.root, ["fetch", "--quiet", "--", r], limit: 180) }
  /// Changes that are not committed come along when they fit. When they do not, git says no and so does this.
  public static func go(_ l: Look, to b: Branch) throws {
    if let p = b.place { throw Ship.Stuck(words: "\(b.name) is open in another folder: \((p as NSString).abbreviatingWithTildeInPath)") }; guard Ship.fine(b.name) else { throw Ship.Stuck(words: "\(b.name) cannot be the name of a branch.") }
    try git(l.root, b.from.map { ["switch", "--quiet", "--track", "-c", b.name, "\($0)/\(b.name)"] } ?? ["switch", "--quiet", "--no-guess", b.name])
  }
  /// A new branch from where you are, with everything you have open.
  public static func make(_ l: Look, _ n: String) throws {
    guard Ship.fine(n) else { throw Ship.Stuck(words: "\(n) cannot be the name of a branch.") }; if l.taken.contains(n) { throw Ship.Stuck(words: "There is a branch called \(n) already.") }; try git(l.root, ["switch", "--quiet", "-c", n])
  }
  public enum Pulled: Equatable { case nothing, commits(Int), clash }
  /// Gets what others pushed. Merged or replayed as your git is set up, and merged when it does not say. Blocks.
  public static func pull(_ l: Look) throws -> Pulled {
    guard let b = l.current else { throw Ship.Stuck(words: "No branch is checked out, so there is nothing to pull into.") }; guard l.follows != nil else { throw Ship.Stuck(words: "\(b) does not follow a branch on a server yet. Push it first.") }
    let was = line(l.root, ["rev-parse", "HEAD"]), said = line(l.root, ["config", "branch.\(b).rebase"]) ?? line(l.root, ["config", "pull.rebase"]) ?? line(l.root, ["config", "pull.ff"]), r = try Ship.run(l.root, ["pull", "--quiet"] + (said == nil ? ["--no-rebase", "--no-edit"] : []))
    if r.code != 0 { if let c = try? clash(l.root), !c.files.isEmpty { return .clash }; throw stuck(r, ["pull"]) }
    // Edits of yours that git put aside for the pull can clash when they come back.
    if let c = try? clash(l.root), !c.files.isEmpty { return .clash }
    guard let was, line(l.root, ["rev-parse", "HEAD"]) != was else { return .nothing }; return .commits(line(l.root, ["rev-list", "--count", "\(was)..@{upstream}"]).flatMap(Int.init) ?? 1)
  }

  // ---- when two changed the same lines ----

  /// Something git started and could not finish.
  public struct Clash: Equatable {
    public struct File: Equatable { public var path: String, code: String; /// Places still marked in the file.
      public var marks = 0; public var open: Bool; /// Gone on one side: yours, or theirs.
      public var lost: Side? = nil }
    public var root: String, /// merge, rebase, cherry-pick or revert. nil when only edits put aside came back badly.
      what: String?, files: [File], mine: String, theirs: String
    public var left: Int { files.filter(\.open).count }
  }
  public enum Side: String { case mine, theirs }
  private static let marks = Rx(#"^<{7}( |$)"#, .anchorsMatchLines)
  /// nil when nothing is unfinished here. `was` are the files that clashed when you began, so those you solved stay in the list. Blocks.
  public static func clash(_ dir: String, was: [Clash.File] = []) throws -> Clash? {
    guard let g = try RepoInfo.read(dir) else { return nil }; let codes: Set = ["UU", "AA", "DD", "AU", "UA", "DU", "UD"], now = g.status.filter { codes.contains($0.code) }; guard g.operation != nil || !now.isEmpty else { return nil }
    let flip = g.operation == "rebase", read = { (p: String) in Disk.read(g.root + "/" + p).map { t in marks.all(t).count } ?? 0 }
    var f = now.map { e -> Clash.File in let us = e.code == "DU", them = e.code == "UD"; return .init(path: e.path, code: e.code, marks: read(e.path), open: true, lost: us || them ? (us != flip ? .mine : .theirs) : nil) }; let still = Set(f.map(\.path)); f += was.filter { !still.contains($0.path) }.map { var x = $0; x.open = false; x.marks = 0; return x }
    let b = flip ? line(g.root, ["rev-parse", "--git-path", "rebase-merge/head-name"]).flatMap { Disk.read($0.hasPrefix("/") ? $0 : g.root + "/" + $0) }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "refs/heads/", with: "") } : g.detached ? nil : g.branch
    let head = ["merge": "MERGE_HEAD", "cherry-pick": "CHERRY_PICK_HEAD", "revert": "REVERT_HEAD"][g.operation ?? ""], other = flip ? line(g.root, ["name-rev", "--name-only", "--exclude=*/HEAD", "--always", "HEAD"]) : head.flatMap { line(g.root, ["name-rev", "--name-only", "--exclude=*/HEAD", "--always", $0]) }
    return Clash(root: g.root, what: g.operation, files: f.sorted { $0.path < $1.path }, mine: b ?? "yours", theirs: (other ?? "theirs").replacingOccurrences(of: "remotes/", with: ""))
  }
  /// The first marked place of a file: the line it starts at, what you have there and what they have.
  public static func place(_ c: Clash, _ f: Clash.File) -> (line: Int, mine: [String], theirs: [String])? {
    guard f.open, let t = Disk.read(c.root + "/" + f.path) else { return nil }; let l = t.components(separatedBy: "\n"); guard let a = l.firstIndex(where: { $0.hasPrefix("<<<<<<<") }), let m = l[a...].firstIndex(where: { $0.hasPrefix("=======") }), let z = l[m...].firstIndex(where: { $0.hasPrefix(">>>>>>>") }) else { return nil }
    // With merge.conflictStyle diff3 the old lines stand between the two.
    let o = l[a..<m].firstIndex { $0.hasPrefix("|||||||") } ?? m, one = Array(l[(a + 1)..<o]), two = Array(l[(m + 1)..<z]); return c.what == "rebase" ? (a + 1, two, one) : (a + 1, one, two)
  }
  /// The whole file as one side has it. In a rebase git calls your own commit "theirs", so this turns it around.
  public static func take(_ c: Clash, _ f: Clash.File, _ s: Side) throws {
    if let l = f.lost, l == s { return try git(c.root, ["rm", "--quiet", "--force", "--", ":(top,literal)" + f.path]) }
    if f.code == "DD" { return try git(c.root, ["rm", "--quiet", "--force", "--", ":(top,literal)" + f.path]) }
    let ours = (s == .mine) != (c.what == "rebase"); if f.lost == nil, f.code == "UU" || f.code == "AA" { try git(c.root, ["checkout", ours ? "--ours" : "--theirs", "--", ":(top,literal)" + f.path]) }; try git(c.root, ["add", "--", ":(top,literal)" + f.path])
  }
  /// You put the file right yourself.
  public static func solved(_ c: Clash, _ f: Clash.File) throws { if let t = Disk.read(c.root + "/" + f.path), marks.test(t) { throw Ship.Stuck(words: "\(f.path) still has marked places.") }; try git(c.root, ["add", "--all", "--", ":(top,literal)" + f.path]) }
  /// Goes on once every file is solved. True when everything is done, false when the next commit of a rebase clashes too.
  public static func finish(_ c: Clash) throws -> Bool {
    guard c.left == 0 else { throw Ship.Stuck(words: "\(c.left) file\(c.left == 1 ? " is" : "s are") not solved yet.") }; guard let w = c.what else { return true }
    let r = try Ship.run(c.root, w == "merge" ? ["commit", "--quiet", "--no-edit"] : [w, "--continue"]); if let n = try clash(c.root), !n.files.isEmpty { return false }; if r.code != 0 { throw stuck(r, [w]) }; return true
  }
  /// Back to how it was before it started.
  public static func stop(_ c: Clash) throws { guard let w = c.what else { throw Ship.Stuck(words: "There is nothing to go back to.") }; try git(c.root, [w, "--abort"]) }

  // ---- words ----

  static func stuck(_ r: Exec, _ a: [String]) -> Ship.Stuck {
    let raw = Secrets.redact((r.err + "\n" + String(decoding: r.out, as: UTF8.self)).trimmingCharacters(in: .whitespacesAndNewlines)), has = { (s: String) in raw.range(of: s, options: .caseInsensitive) != nil }, names = raw.components(separatedBy: "\n").filter { $0.hasPrefix("\t") }.map { $0.trimmingCharacters(in: .whitespaces) }, few = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : ""), are = names.count == 1 ? "has" : "have"
    if has("untracked working tree files would be") { return .init(words: "\(few) \(names.count == 1 ? "is" : "are") not in git here, and would be written over. Commit or move \(names.count == 1 ? "it" : "them") first.") }
    if has("would be overwritten") { return .init(words: "\(few) \(are) changes you did not commit, and would be written over. Commit them first.") }
    if has("you have unstaged changes") || has("your index contains uncommitted") || has("uncommitted changes") { return .init(words: "You have changes that are not committed. Commit them first.") }
    if has("Not possible to fast-forward") || has("divergent branches") { return .init(words: "You and the server both have new commits, and your git is set to never merge them by itself.", log: raw) }
    if has("could not read Username") || has("Permission denied") || has("Authentication failed") || has("terminal prompts disabled") { return .init(words: "The server did not let you in. Sign in once in a terminal with git pull.", log: raw) }
    if has("Could not resolve host") || has("unable to access") || has("Connection timed out") || has("Could not read from remote") || has("Connection refused") { return .init(words: "The server does not answer.", log: raw) }
    if has("resolve your current index first") || has("you need to resolve") || has("not concluded your merge") { return .init(words: "Something is not finished here. Solve the conflicts first.") }
    if has("couldn't find remote ref") || has("no such ref was fetched") { return .init(words: "The branch is gone on the server.", log: raw) }
    return .init(words: "git \(a[0]) did not work.", log: raw)
  }
}
