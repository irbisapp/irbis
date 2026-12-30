import CoreServices
import Foundation

public struct Entry: Equatable { public var path: String, name: String, dir: Bool }
/// The open folder: its files, its git state, and a call when either changes.
public final class Project {
  public private(set) var path: String; public var name: String { guard let far else { return (path as NSString).lastPathComponent }; return git == nil ? far : "\((root as NSString).lastPathComponent) on \(far)" }
  /// The server this folder is on, and the folder there. nil and empty on this Mac.
  public let far: String?; public private(set) var root = "", /// Why the server says nothing, when it does not.
    trouble: String?
  private var lists: [String: [Entry]] = [:], open: Set<String> = [""], asked = ""
  /// Set on the main thread. nil until first read, or when there is no repository.
  public private(set) var git: RepoInfo?, ready = false
  /// Changed files with paths relative to this folder.
  public private(set) var status: [(code: String, path: String)] = []
  /// Folders and files git ignores. A whole ignored folder is one entry.
  public private(set) var ignored: Set<String> = []
  /// There is a server to push to.
  public private(set) var hosted = false
  /// Commits on the server that are not here, as of the last time anybody asked it.
  public private(set) var behind = 0
  public var changed: (() -> Void)?
  private var stream: FSEventStreamRef?, reading = false, again = false; private let q = DispatchQueue(label: "irbis.project", qos: .userInitiated)
  public init(_ dir: String) throws { var d: ObjCBool = false; guard let r = Disk.real(dir), FileManager.default.fileExists(atPath: r, isDirectory: &d), d.boolValue else { throw Problem("That folder is not there anymore.") }; path = r; far = nil; watch() }
  /// A folder on a server. Nobody tells when something changes there, so whoever shows it asks again from time to time.
  public init(_ folder: String, on server: String) { far = server; asked = folder; root = folder; path = Remote.room(server) + folder }
  /// You went to another folder there.
  public func move(to folder: String) { guard far != nil, !folder.isEmpty, folder != asked else { return }; asked = folder; refresh() }
  deinit { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) } }

  private static let quiet = Rx(#"/node_modules/|/\.git/(objects|logs|refs/(irbis|nokto)|worktrees)(/|$)|\.lock$"#)
  private func watch() {
    var c = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
    let f: FSEventStreamCallback = { _, me, n, paths, _, _ in let p = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []; if p.contains(where: { !Project.quiet.test($0) }) { Unmanaged<Project>.fromOpaque(me!).takeUnretainedValue().refresh() } }
    stream = FSEventStreamCreate(nil, f, &c, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)); if let stream { FSEventStreamSetDispatchQueue(stream, .main); FSEventStreamStart(stream) }
  }
  /// Reads git again. Many calls while one read runs cost one more read.
  public func refresh() {
    if reading { again = true; return }; reading = true; let p = path; if let far { return look(far) }
    q.async { [weak self] in
      let r = try? RepoInfo.read(p), sub = r.flatMap { Disk.relative(p, to: $0.root) } ?? "", s = (r?.status ?? []).compactMap { e in (sub.isEmpty ? e.path : Disk.relative(e.path, to: sub)).map { (code: e.code.trimmingCharacters(in: .whitespaces), path: $0) } }
      let ig = r == nil ? [] : Set(((try? Git.zlist(p, ["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory", "--no-empty-directory"])) ?? []).map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 })
      let far = r != nil && (try? Git.data(p, ["remote"]))?.isEmpty == false, late = far ? Branches.line(p, ["rev-list", "--count", "HEAD..@{upstream}"]).flatMap(Int.init) ?? 0 : 0
      DispatchQueue.main.async { guard let self else { return }; self.git = r; self.hosted = far; self.behind = late; self.ignored = ig; self.status = s; self.ready = true; self.reading = false; self.changed?(); if self.again { self.again = false; self.refresh() } }
    }
  }
  private func look(_ server: String) {
    let f = asked, l = open.sorted(); q.async { [weak self] in
      let r = Result { try Remote.survey(server, f, l) }
      DispatchQueue.main.async { guard let self else { return }; self.reading = false; let more = self.again; self.again = false
        if case .success(let s) = r, f == self.asked {
          self.trouble = nil; if s.root != self.root || !self.ready { if s.root != self.root { self.open = [""] }; self.root = s.root; self.path = Remote.room(server) + s.root }
          self.git = s.git; self.hosted = s.hosted; self.status = s.status.map { (code: $0.code.trimmingCharacters(in: .whitespaces), path: $0.path) }; self.ignored = s.ignored; self.lists = s.lists; self.ready = true
        } else if case .failure(let e) = r { self.trouble = "\(e)" }
        self.changed?(); if more || !self.open.isSubset(of: self.lists.keys) && self.trouble == nil { self.refresh() } }
    }
  }
  private func inside(_ rel: String) throws -> String { guard let r = Disk.real(rel.isEmpty ? path : path + "/" + rel), Disk.relative(r, to: path) != nil else { throw Problem("That is outside the project.") }; return r }
  public func list(_ rel: String) throws -> [Entry] {
    if far != nil { if let l = lists[rel] { return l }; if let trouble, !ready { throw Problem(trouble) }; if open.insert(rel).inserted { refresh() }; return [] }
    let d = try inside(rel); return try FileManager.default.contentsOfDirectory(atPath: d).filter { $0 != ".git" && $0 != ".DS_Store" }.map { n in var s = stat(); let dir = lstat(d + "/" + n, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR; return Entry(path: rel.isEmpty ? n : rel + "/" + n, name: n, dir: dir) }.sorted { $0.dir != $1.dir ? $0.dir : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  /// The text, or a plain reason why it is not shown. Blocks.
  public func read(_ rel: String) throws -> (text: String, note: String?) {
    if let far { return try Remote.text(far, root, rel) }
    let p = try inside(rel), n = (try FileManager.default.attributesOfItem(atPath: p))[.size] as? Int ?? 0; if n > 2_000_000 { return ("", "This file is too large to show here.") }; let d = FileManager.default.contents(atPath: p) ?? Data()
    return d.prefix(8000).contains(0) ? ("", "This is a binary file.") : d.isEmpty ? ("", "This file is empty.") : (String(decoding: d, as: UTF8.self), nil)
  }
  /// The change of one file since the last commit. Blocks.
  public func diff(_ rel: String) throws -> String {
    if let far { return try Remote.change(far, root, rel) }
    guard let g = try RepoInfo.read(path) else { return "" }; let abs = Disk.resolve(path, rel); guard Disk.relative(abs, to: path) != nil, let r = Disk.relative(abs, to: g.root) else { throw Problem("That is outside the project.") }
    let tracked = try Git.raw(g.root, ["ls-files", "--error-unmatch", "--", r]).code == 0; return String(decoding: try Git.raw(g.root, tracked && g.hasCommits ? ["diff", "--no-ext-diff", "HEAD", "--", r] : ["diff", "--no-ext-diff", "--no-index", "--", "/dev/null", r]).out, as: UTF8.self)
  }
  /// Only ever called after you press the button that says so.
  public func setUpGit() throws { try Git.text(path, ["init"]) }
}

/// One row of the file list.
public struct FileRow: Equatable {
  public enum Kind: Equatable { case changed(String), entry(String?), hidden(Int), gap }
  public var kind: Kind, entry: Entry, depth = 0
  /// The letter git status is shown with.
  public static func letter(_ code: String) -> String { let c = code.replacingOccurrences(of: " ", with: ""); if ["UU", "AA", "DD", "AU", "UA", "DU", "UD"].contains(c) { return "!" }; if c.hasPrefix("?") || c.hasPrefix("A") { return "A" }; if c.hasPrefix("R") || c.hasPrefix("C") { return "R" }; return c.contains("D") ? "D" : "M" }
}
extension Project {
  /// Changed files first, then the folders, each under its name. Before the first commit there is nothing to compare with, so there are only the folders. In each folder, dotfiles and ignored folders wait behind one row.
  public func rows(open: Set<String>, shown: Set<String>) throws -> [FileRow] {
    let status = git?.hasCommits == false ? [] : self.status.filter { ($0.path as NSString).lastPathComponent != ".DS_Store" }, head = { (n: String) in FileRow(kind: .gap, entry: Entry(path: "", name: n, dir: false)) }, codes = Dictionary(status.map { ($0.path, FileRow.letter($0.code)) }, uniquingKeysWith: { a, _ in a })
    var out = status.prefix(300).map { s in let d = s.path.hasSuffix("/"), p = d ? String(s.path.dropLast()) : s.path; return FileRow(kind: .changed(FileRow.letter(s.code)), entry: Entry(path: p, name: (p as NSString).lastPathComponent, dir: d)) }
    if !out.isEmpty { out.insert(head("Changed"), at: 0); out.append(head("All files")) }
    func go(_ dir: String, _ n: Int) throws {
      let all = try list(dir), quiet = { (e: Entry) in e.name.hasPrefix(".") || (e.dir && self.ignored.contains(e.path)) }; func put(_ e: Entry) { out.append(FileRow(kind: .entry(codes[e.path] ?? codes[e.path + "/"]), entry: e, depth: n)); if e.dir, open.contains(e.path) { try? go(e.path, n + 1) } }
      all.filter { !quiet($0) }.forEach(put); let q = all.filter(quiet); if !q.isEmpty { out.append(FileRow(kind: .hidden(q.count), entry: Entry(path: dir, name: "\(q.count) hidden", dir: true), depth: n)); if shown.contains(dir) { q.forEach(put) } }
    }
    try go("", 0); return out
  }
}

/// One row of a diff, ready to show.
public struct DiffRow: Equatable { public enum Kind { case file, hunk, add, del, same }; public var kind: Kind, number: Int? = nil, old: Int? = nil, text: String
  private static let hunk = Rx(#"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)"#), name = Rx(#" "?b/(.+?)"?$"#)
  public static func rows(_ d: String) -> [DiffRow] {
    var out: [DiffRow] = [], a = 0, b = 0, body = false; var lines = d.components(separatedBy: "\n"); if lines.last == "" { lines.removeLast() }
    for l in lines {
      if l.hasPrefix("diff ") { body = false; out.append(DiffRow(kind: .file, text: name.match(l)?[1] ?? l)) } else if let h = hunk.match(l) { body = true; a = Int(h[1]!)!; b = Int(h[2]!)!; let t = h[3]!.trimmingCharacters(in: .whitespaces); out.append(DiffRow(kind: .hunk, number: b, text: t.isEmpty ? "⋯" : t)) }
      else if !body { for (p, t) in [("new file", "New file"), ("deleted file", "Deleted file"), ("Binary", "Binary file changed"), ("rename from ", "Renamed from " + l.dropFirst(12)), ("rename to ", "Renamed to " + l.dropFirst(10))] where l.hasPrefix(p) { out.append(DiffRow(kind: .hunk, text: t)) } }
      else if l.hasPrefix("+") { out.append(DiffRow(kind: .add, number: b, text: String(l.dropFirst()))); b += 1 } else if l.hasPrefix("-") { out.append(DiffRow(kind: .del, number: a, text: String(l.dropFirst()))); a += 1 } else if l.hasPrefix(" ") { out.append(DiffRow(kind: .same, number: b, old: a, text: String(l.dropFirst()))); a += 1; b += 1 }
    }
    return out
  }
}
