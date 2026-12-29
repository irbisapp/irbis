import CryptoKit
import Darwin
import Foundation

public enum KeepResult { case kept([String]), conflict([String], String) }
public enum UndoResult: Equatable { case undone, changed([String]), gone }

/// Puts an agent's change into the project folder, and takes it out again.
///
/// 1. The whole result is made in a scratch folder. Conflicts and a full disk show up here, before the project is touched.
/// 2. New contents are written to a hidden folder in the project.
/// 3. Files are swapped by renaming only. The old ones are moved aside, so going back needs no disk space.
///
/// `pending.json` is on disk during step 2 and 3. If Nokto dies, `recover` on the next launch puts the old files back.
public enum Keep {
  enum Kind: String, Codable { case file, link, folder }
  struct Entry: Codable, Equatable { var kind: Kind, hash: String, mode: UInt16 }
  struct Item: Codable { var path: String, from: Entry?, to: Entry?, aside: String, fresh: String }
  struct Pending: Codable { var root: String, undo: Bool, work: String, items: [Item], newFolders: [String] }
  struct Record: Codable { struct File: Codable { var path: String, before: Entry?, after: Entry? }; var root: String, files: [File] }
  /// Tests stop or fail Nokto at any step with these. `Died` skips all clean-up, like a power cut.
  struct Died: Error {}; static var step: ((String) throws -> Void)?
  private static let one = NSLock()

  // ---- files ----

  static func entry(_ f: String) throws -> Entry? {
    var s = stat(); guard lstat(f, &s) == 0 else { if errno == ENOENT || errno == ENOTDIR { return nil }; throw posix() }
    switch s.st_mode & S_IFMT { case S_IFLNK: return Entry(kind: .link, hash: try FileManager.default.destinationOfSymbolicLink(atPath: f), mode: 0); case S_IFREG: return Entry(kind: .file, hash: try hash(f), mode: s.st_mode & 0o7777); default: return Entry(kind: .folder, hash: "", mode: 0) }
  }
  /// A file that is gone may have become a folder with other files of the change in it.
  private static func unchanged(_ f: String, _ e: Entry?) throws -> Bool { let n = try entry(f); return n == e || (e == nil && n?.kind == .folder) }
  private static func hash(_ f: String) throws -> String { let h = try FileHandle(forReadingFrom: URL(fileURLWithPath: f)); defer { try? h.close() }; var sha = SHA256(); while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { sha.update(data: d) }; return sha.finalize().map { String(format: "%02x", $0) }.joined() }
  static func posix() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  private static func up(_ p: String) -> String { (p as NSString).deletingLastPathComponent }
  private static func copy(_ a: String, _ b: String) throws { if copyfile(a, b, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_NOFOLLOW | COPYFILE_CLONE)) != 0 { throw posix() } }
  private static func save<T: Encodable>(_ v: T, _ f: String) throws { let t = f + ".new"; let d = try JSONEncoder().encode(v); guard FileManager.default.createFile(atPath: t, contents: nil), let h = FileHandle(forWritingAtPath: t) else { throw posix() }; do { try h.write(contentsOf: d); try h.synchronize(); try h.close() } catch { unlink(t); throw error }; if rename(t, f) != 0 { let e = posix(); unlink(t); throw e } }
  private static func load<T: Decodable>(_ t: T.Type, _ f: String) -> T? { FileManager.default.contents(atPath: f).flatMap { try? JSONDecoder().decode(t, from: $0) } }

  // ---- keep ----

  private static let header = Rx(#"^diff --git (?:"a/(.*)" "b/.*"|a/(.*) b/\2)$"#)
  static func paths(_ patch: Data) -> [String] {
    var out: [String] = [], seen = Set<String>()
    for l in patch.split(separator: 10) where l.starts(with: Array("diff --git ".utf8)) { guard let m = header.match(String(decoding: l, as: UTF8.self)), let p = m[2] ?? m[1].map(unquote) else { continue }; if seen.insert(p).inserted { out.append(p) } }
    return out
  }
  /// Git quotes names with quotes, backslashes or control characters.
  private static func unquote(_ s: String) -> String {
    var o: [UInt8] = [], b = Array(s.utf8)[...]; let named: [UInt8: UInt8] = [110: 10, 116: 9, 114: 13, 97: 7, 98: 8, 118: 11, 102: 12, 34: 34, 92: 92]
    while let c = b.popFirst() { guard c == 92, let n = b.first else { o.append(c); continue }; if let r = named[n] { o.append(r); b.removeFirst() } else { o.append(UInt8(truncatingIfNeeded: Int(String(decoding: b.prefix(3), as: UTF8.self), radix: 8) ?? 63)); b = b.dropFirst(3) } }
    return String(decoding: o, as: UTF8.self)
  }
  private static let failed = Rx(#"^error: patch failed: (.+):\d+$"#), refused = Rx(#"^error: (.+): (?:patch does not apply|already exists in working directory|No such file or directory|does not (?:exist|match).*|wrong type|is a directory.*)$"#)

  public static func keep(_ root: String, patch: Data, backup: String) throws -> KeepResult {
    if let f = Remote.split(root) {
      try FileManager.default.createDirectory(atPath: backup, withIntermediateDirectories: true); let all = paths(patch); guard !Disk.exists(backup + "/keep.json") else { throw Problem("This change is already kept") }; if patch.isEmpty { return .kept([]) }; guard !all.isEmpty else { throw Problem("The saved change can't be read") }
      if let c = try Remote.apply(f.server, f.path, patch, back: false) { return .conflict(c, "These files changed since the agent started, so its changes no longer fit.") }; try save(Record(root: root, files: []), backup + "/keep.json"); return .kept(all)
    }
    one.lock(); defer { one.unlock() }; let fm = FileManager.default, all = paths(patch); try fm.createDirectory(atPath: backup + "/blobs", withIntermediateDirectories: true); guard !fm.fileExists(atPath: backup + "/keep.json") else { throw GitError(args: ["apply"], code: 1, err: "This change is already kept") }; if all.isEmpty { if patch.isEmpty { return .kept([]) }; throw GitError(args: ["apply"], code: 1, err: "The saved change can't be read") }
    // A path that leaves the project, or goes through a file or link of mine, never gets further.
    var blocked = Set<String>(); let gone = Set(try all.filter { let e = try entry(root + "/" + $0); return e?.kind != .folder && patchDeletes(patch, $0) })
    for p in all { let parts = p.split(separator: "/", omittingEmptySubsequences: false); guard !p.hasPrefix("/"), !parts.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." || $0.lowercased() == ".git" }) else { throw GitError(args: ["apply"], code: 1, err: "This change names a path outside the project: \(p)") }
      for n in 1..<max(1, parts.count) { let q = parts[..<n].joined(separator: "/"); if let e = try entry(root + "/" + q), e.kind != .folder, !gone.contains(q) { blocked.insert(q) } } }
    if !blocked.isEmpty { return .conflict(blocked.sorted(), "A file is where the agent made a folder.") }

    // 1. Make the result in a scratch folder.
    let stage = backup + "/stage"; try? fm.removeItem(atPath: stage); try step?("stage"); try fm.createDirectory(atPath: stage, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: stage) }
    var before: [String: Entry] = [:]; var copies = Set(all); for p in all { var d = up(p); while true { copies.insert(d.isEmpty ? ".gitattributes" : d + "/.gitattributes"); if d.isEmpty { break }; d = up(d) } }
    for p in copies.sorted() { let e = try entry(root + "/" + p); if all.contains(p) { before[p] = e }; guard let e else { continue }; try step?("copy"); try fm.createDirectory(atPath: up(stage + "/" + p), withIntermediateDirectories: true); if e.kind == .folder { try fm.createDirectory(atPath: stage + "/" + p, withIntermediateDirectories: true) } else { try copy(root + "/" + p, stage + "/" + p) } }
    let gd = try Git.text(root, ["rev-parse", "--absolute-git-dir"]), r = try Git.raw(stage, ["apply", "--binary", "--whitespace=nowarn", "-"], env: ["GIT_DIR": gd, "GIT_WORK_TREE": stage], input: patch)
    if r.code != 0 {
      var c: [String] = []; for l in r.err.split(separator: "\n") { if let p = (failed.match(String(l)) ?? refused.match(String(l)))?[1], !c.contains(p) { c.append(p) } }
      if c.isEmpty { throw GitError(args: ["apply"], code: r.code, err: r.err) }; return .conflict(c, "These files changed since the agent started, so its changes no longer fit.")
    }
    var files: [Record.File] = []
    for p in all { var a = try entry(stage + "/" + p); let b = before[p]; if a?.kind == .folder { a = nil }; if let x = a, let y = b, x.kind == .file, y.kind == .file, (x.mode ^ y.mode) & 0o100 == 0 { a!.mode = y.mode }; if a != b { files.append(.init(path: p, before: b, after: a)) } }
    // The old contents, for Undo Keep.
    for f in files { if let b = f.before, b.kind == .file, !fm.fileExists(atPath: backup + "/blobs/" + b.hash) { try step?("blob"); let t = backup + "/blobs/new"; unlink(t); try copy(root + "/" + f.path, t); if rename(t, backup + "/blobs/" + b.hash) != 0 { throw posix() } } }
    let fresh = Set(try swap(root, backup, undo: false, files.map { ($0.path, $0.before, $0.after) }, contents: { p, _ in stage + "/" + p }) { try step?("record"); try save(Record(root: root, files: files), backup + "/keep.json") } ?? [])
    if !fresh.isEmpty { return .conflict(fresh.sorted(), "These files changed while Nokto was keeping the change.") }
    return .kept(files.map(\.path))
  }
  private static func patchDeletes(_ patch: Data, _ p: String) -> Bool { patch.range(of: Data("diff --git a/\(p) b/\(p)\ndeleted file mode".utf8)) != nil }

  /// Takes the change out again, unless one of its files changed since.
  public static func undo(_ backup: String) throws -> UndoResult {
    one.lock(); defer { one.unlock() }; guard let r = load(Record.self, backup + "/keep.json") else { return .gone }
    if let f = Remote.split(r.root) { guard let p = FileManager.default.contents(atPath: backup + "/change.patch") else { return .gone }; if let c = try Remote.apply(f.server, f.path, p, back: true) { return .changed(c) }; if unlink(backup + "/keep.json") != 0 { throw posix() }; return .undone }
    let moved = try r.files.filter { try !unchanged(r.root + "/" + $0.path, $0.after) }.map(\.path); if !moved.isEmpty { return .changed(moved) }
    for f in r.files { if let b = f.before, b.kind == .file, !FileManager.default.fileExists(atPath: backup + "/blobs/" + b.hash) { return .gone } }
    if let c = try swap(r.root, backup, undo: true, r.files.map { ($0.path, $0.after, $0.before) }, contents: { _, e in backup + "/blobs/" + e.hash }, done: { try step?("record"); if unlink(backup + "/keep.json") != 0 { throw posix() } }) { return .changed(c) }
    return .undone
  }

  // ---- the swap ----

  /// Returns the files that changed in the meantime, in which case nothing was done.
  private static func swap(_ root: String, _ backup: String, undo: Bool, _ files: [(String, Entry?, Entry?)], contents: (String, Entry) -> String, done: () throws -> Void) throws -> [String]? {
    if files.isEmpty { try done(); return nil }
    let fm = FileManager.default, tag = ".nokto-" + UUID().uuidString.prefix(8).lowercased(); var folders: [String] = [], known = Set<String>()
    // One hidden folder in the project, so moving a file there is always a rename on the same disk.
    let work = root + "/" + tag, items = files.enumerated().map { i, f in Item(path: f.0, from: f.1, to: f.2, aside: "\(work)/\(i)-old", fresh: "\(work)/\(i)-new") }
    for f in files where f.2 != nil { var d = up(f.0), chain: [String] = []; while !d.isEmpty, !known.contains(d), try entry(root + "/" + d)?.kind != .folder { chain.append(d); known.insert(d); d = up(d) }; folders += chain.reversed() }
    let p = Pending(root: root, undo: undo, work: work, items: items, newFolders: folders); try step?("pending"); try save(p, backup + "/pending.json")
    do {
      try step?("work"); try fm.createDirectory(atPath: work, withIntermediateDirectories: false)
      for i in items { if let to = i.to { // 2. Contents first, all of them.
        try step?("write"); if to.kind == .link { if symlink(to.hash, i.fresh) != 0 { throw posix() } } else {
          let old = i.from?.kind == .file; if old { try copy(root + "/" + i.path, i.fresh) } // brings tags, dates and rights along
          if old { try step?("fill"); guard let w = FileHandle(forWritingAtPath: i.fresh) ?? { chmod(i.fresh, 0o600); return FileHandle(forWritingAtPath: i.fresh) }() else { throw posix() }; defer { try? w.close() }; let r = try FileHandle(forReadingFrom: URL(fileURLWithPath: contents(i.path, to))); defer { try? r.close() }; while let d = try r.read(upToCount: 1 << 20), !d.isEmpty { try w.write(contentsOf: d) }; try w.truncate(atOffset: w.offsetInFile) } else { try copy(contents(i.path, to), i.fresh) }
          if chmod(i.fresh, to.mode) != 0 { throw posix() }; utimes(i.fresh, nil)
          guard try hash(i.fresh) == to.hash else { throw POSIXError(.EIO) } } } }
      let moved = try items.filter { try !unchanged(root + "/" + $0.path, $0.from) }.map(\.path); if !moved.isEmpty { _ = try back(p, backup); return moved }
      for i in items where i.from != nil { try step?("aside"); if rename(root + "/" + i.path, i.aside) != 0 { throw posix() } } // 3. Only renames from here.
      try step?("folders"); for i in items where i.to == nil { empty(up(i.path), root) }
      for i in items where i.to != nil { try step?("place"); let f = root + "/" + i.path; try fm.createDirectory(atPath: up(f), withIntermediateDirectories: true); if renamex_np(i.fresh, f, UInt32(RENAME_EXCL)) != 0 { throw posix() } }
      try done()
    } catch is Died { throw Died() } catch { _ = try back(p, backup); throw error }
    try finish(p, backup); return nil
  }
  /// Removes folders that are empty now, from the inside out.
  private static func empty(_ rel: String, _ root: String) { var d = rel; while !d.isEmpty, rmdir(root + "/" + d) == 0 { d = up(d) } }
  /// The change is in by now, so nothing here may count as a failure.
  private static func finish(_ p: Pending, _ backup: String) throws { for i in p.items { do { try step?("tidy") } catch is Died { throw Died() } catch {}; unlink(i.aside); unlink(i.fresh) }; rmdir(p.work); unlink(backup + "/pending.json") }
  /// Undoes a swap that did not finish. Returns files that were edited since, which are left as they are.
  private static func back(_ p: Pending, _ backup: String) throws -> [String] {
    var kept: [String] = []
    for i in p.items { let f = p.root + "/" + i.path, now = try entry(f), left = try entry(i.fresh), wasPlaced = i.to != nil && left == nil
      let aside = try entry(i.aside) != nil
      if aside || (i.from == nil && wasPlaced), let n = now, n.kind != .folder { if n == i.to { if unlink(f) != 0 { throw posix() } } else { kept.append(i.path) } } }
    for d in p.newFolders.reversed() { rmdir(p.root + "/" + d) } // only goes when empty
    for i in p.items { let f = p.root + "/" + i.path; if try entry(i.aside) != nil, !kept.contains(i.path) { try FileManager.default.createDirectory(atPath: up(f), withIntermediateDirectories: true); if renamex_np(i.aside, f, UInt32(RENAME_EXCL)) != 0 { throw posix() } } }
    for i in p.items { unlink(i.fresh); if kept.contains(i.path) { unlink(i.aside) } }; rmdir(p.work); unlink(backup + "/pending.json"); return kept
  }
  /// Call on launch for every card. nil means there was nothing to repair. Otherwise the files that were edited since and left alone.
  public static func recover(_ backup: String) throws -> [String]? {
    one.lock(); defer { one.unlock() }; try? FileManager.default.removeItem(atPath: backup + "/stage"); guard let p = load(Pending.self, backup + "/pending.json") else { return nil }
    if p.undo != FileManager.default.fileExists(atPath: backup + "/keep.json") { try finish(p, backup); return [] } // it had finished, only the tidying was missing
    return try back(p, backup)
  }
}
