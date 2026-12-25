import CoreServices
import Foundation

public struct Entry: Equatable { public var path: String, name: String, dir: Bool }
/// The open folder: its files, its git state, and a call when either changes.
public final class Project {
  public let path: String; public var name: String { (path as NSString).lastPathComponent }
  /// Set on the main thread. nil until first read, or when there is no repository.
  public private(set) var git: RepoInfo?, ready = false
  /// Changed files with paths relative to this folder.
  public private(set) var status: [(code: String, path: String)] = []
  public var changed: (() -> Void)?
  private var stream: FSEventStreamRef?, reading = false, again = false; private let q = DispatchQueue(label: "cue.project", qos: .userInitiated)
  public init(_ dir: String) throws { var d: ObjCBool = false; guard let r = Disk.real(dir), FileManager.default.fileExists(atPath: r, isDirectory: &d), d.boolValue else { throw Problem("That folder is not there anymore.") }; path = r; watch() }
  deinit { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) } }

  private static let quiet = Rx(#"/node_modules/|/\.git/(objects|logs|refs/cue|worktrees)(/|$)|\.lock$"#)
  private func watch() {
    var c = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
    let f: FSEventStreamCallback = { _, me, n, paths, _, _ in let p = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []; if p.contains(where: { !Project.quiet.test($0) }) { Unmanaged<Project>.fromOpaque(me!).takeUnretainedValue().refresh() } }
    stream = FSEventStreamCreate(nil, f, &c, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)); if let stream { FSEventStreamSetDispatchQueue(stream, .main); FSEventStreamStart(stream) }
  }
  /// Reads git again. Many calls while one read runs cost one more read.
  public func refresh() {
    if reading { again = true; return }; reading = true; let p = path
    q.async { [weak self] in
      let r = try? RepoInfo.read(p), sub = r.flatMap { Disk.relative(p, to: $0.root) } ?? "", s = (r?.status ?? []).compactMap { e in (sub.isEmpty ? e.path : Disk.relative(e.path, to: sub)).map { (code: e.code.trimmingCharacters(in: .whitespaces), path: $0) } }
      DispatchQueue.main.async { guard let self else { return }; self.git = r; self.status = s; self.ready = true; self.reading = false; self.changed?(); if self.again { self.again = false; self.refresh() } }
    }
  }
  private func inside(_ rel: String) throws -> String { guard let r = Disk.real(rel.isEmpty ? path : path + "/" + rel), Disk.relative(r, to: path) != nil else { throw Problem("That is outside the project.") }; return r }
  public func list(_ rel: String) throws -> [Entry] {
    let d = try inside(rel); return try FileManager.default.contentsOfDirectory(atPath: d).filter { $0 != ".git" && $0 != ".DS_Store" }.map { n in var s = stat(); let dir = lstat(d + "/" + n, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR; return Entry(path: rel.isEmpty ? n : rel + "/" + n, name: n, dir: dir) }.sorted { $0.dir != $1.dir ? $0.dir : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  /// The text, or a plain reason why it is not shown. Blocks.
  public func read(_ rel: String) throws -> (text: String, note: String?) {
    let p = try inside(rel), n = (try FileManager.default.attributesOfItem(atPath: p))[.size] as? Int ?? 0; if n > 2_000_000 { return ("", "This file is too large to show here.") }; let d = FileManager.default.contents(atPath: p) ?? Data()
    return d.prefix(8000).contains(0) ? ("", "This is a binary file.") : d.isEmpty ? ("", "This file is empty.") : (String(decoding: d, as: UTF8.self), nil)
  }
  /// The change of one file since the last commit. Blocks.
  public func diff(_ rel: String) throws -> String {
    guard let g = try RepoInfo.read(path) else { return "" }; let abs = Disk.resolve(path, rel); guard Disk.relative(abs, to: path) != nil, let r = Disk.relative(abs, to: g.root) else { throw Problem("That is outside the project.") }
    let tracked = try Git.raw(g.root, ["ls-files", "--error-unmatch", "--", r]).code == 0; return String(decoding: try Git.raw(g.root, tracked && g.hasCommits ? ["diff", "--no-ext-diff", "HEAD", "--", r] : ["diff", "--no-ext-diff", "--no-index", "--", "/dev/null", r]).out, as: UTF8.self)
  }
  /// Only ever called after you press the button that says so.
  public func setUpGit() throws { try Git.text(path, ["init"]) }
}

/// One row of a diff, ready to show.
public struct DiffRow: Equatable { public enum Kind { case file, hunk, add, del, same }; public var kind: Kind, number: Int? = nil, text: String
  private static let hunk = Rx(#"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)"#), name = Rx(#" "?b/(.+?)"?$"#)
  public static func rows(_ d: String) -> [DiffRow] {
    var out: [DiffRow] = [], a = 0, b = 0, body = false; var lines = d.components(separatedBy: "\n"); if lines.last == "" { lines.removeLast() }
    for l in lines {
      if l.hasPrefix("diff ") { body = false; out.append(DiffRow(kind: .file, text: name.match(l)?[1] ?? l)) } else if let h = hunk.match(l) { body = true; a = Int(h[1]!)!; b = Int(h[2]!)!; let t = h[3]!.trimmingCharacters(in: .whitespaces); out.append(DiffRow(kind: .hunk, text: t.isEmpty ? "⋯" : t)) }
      else if !body { for (p, t) in [("new file", "New file"), ("deleted file", "Deleted file"), ("Binary", "Binary file changed"), ("rename from ", "Renamed from " + l.dropFirst(12)), ("rename to ", "Renamed to " + l.dropFirst(10))] where l.hasPrefix(p) { out.append(DiffRow(kind: .hunk, text: t)) } }
      else if l.hasPrefix("+") { out.append(DiffRow(kind: .add, number: b, text: String(l.dropFirst()))); b += 1 } else if l.hasPrefix("-") { out.append(DiffRow(kind: .del, number: a, text: String(l.dropFirst()))); a += 1 } else if l.hasPrefix(" ") { out.append(DiffRow(kind: .same, number: b, text: String(l.dropFirst()))); a += 1; b += 1 }
    }
    return out
  }
}
