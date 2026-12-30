import Darwin
import Foundation

/// The app had two earlier names: Cue until 2026-12-25, and Nokto until 2026-12-30. What it saved comes along once.
public enum Move {
  /// The data folder in Application Support, now and with the last name.
  public static let folder = "Irbis", before = "dev.rithik.nokto.native", oldApp = "dev.rithik.cue.native"
  private static func kind(_ p: String) -> mode_t { var s = stat(); return lstat(p, &s) == 0 ? s.st_mode & S_IFMT : 0 }
  /// Where the data is, also while the app that moves it has not run yet.
  public static func data(_ support: String) -> String { let n = support + "/" + folder, o = support + "/" + before; return kind(n) != S_IFDIR && kind(o) == S_IFDIR ? o : n }

  /// The folder gets its new name, and in the same step a link takes the old one. Terminals that went on during the update look every 30 seconds whether their folder is still there, and would end without it.
  /// Safe to stop at any point: the note inside stays until every agent knows its new place.
  public static func rename(_ old: String, _ new: String) throws {
    let note = "/moved", fm = FileManager.default
    if kind(old) == S_IFDIR, kind(new) == 0 || kind(new) == S_IFLNK {
      try Data(old.utf8).write(to: URL(fileURLWithPath: old + note)); unlink(new); let name = (new as NSString).lastPathComponent; var e: Int32 = 0
      if symlink(name, new) != 0 || renamex_np(old, new, UInt32(RENAME_SWAP)) != 0 { e = errno; unlink(new); if e == ENOTSUP || e == EINVAL { e = Darwin.rename(old, new) == 0 && symlink(name, old) == 0 ? 0 : errno } }
      guard e == 0 else { throw Problem("Could not move \(old): \(String(cString: strerror(e)))") }
    }
    guard kind(new) == S_IFDIR, Disk.exists(new + note) else { return }
    for id in (try? fm.contentsOfDirectory(atPath: new + "/cards")) ?? [] {
      let f = URL(fileURLWithPath: new + "/cards/" + id + "/card.json"); guard let d = try? Data(contentsOf: f), var s = try? JSONDecoder().decode(Store.Saved.self, from: d), s.more.worktree.hasPrefix(old + "/") else { continue }
      // Claude finds a session by its folder, which has moved. Without one, the next message brings the earlier request and summary along.
      s.more.worktree = new + s.more.worktree.dropFirst(old.count); s.more.resume = nil; s.card.session = nil; try JSONEncoder().encode(s).write(to: f, options: .atomic)
    }
    try fm.removeItem(atPath: new + note)
  }
  /// Claude Code learns the new place. Then the link goes, once nothing uses the old path: no terminal waits from before, Chrome has not loaded its extension from there, and git knows every copy by its new path. Chrome remembers its path itself. A project on a drive that is away is told another time.
  /// Asks git, so not on the main thread.
  public static func tidy(_ new: String, _ line: StatusLine) {
    let old = (new as NSString).deletingLastPathComponent + "/" + before; guard (new as NSString).lastPathComponent == folder, kind(old) == S_IFLNK, (try? line.follow(old)) != nil, !line.mentions(old), kind(new) == S_IFDIR, !Disk.exists(new + "/moved"), !Keeper.waits(new + "/keep") else { return }
    if ((try? FileManager.default.contentsOfDirectory(atPath: new + "/chrome")) ?? []).contains(where: { $0.hasSuffix(" for Chrome") }) { return }
    for id in (try? FileManager.default.contentsOfDirectory(atPath: new + "/cards")) ?? [] {
      guard let d = FileManager.default.contents(atPath: new + "/cards/" + id + "/card.json"), let m = try? JSONDecoder().decode(Store.Saved.self, from: d).more, m.worktree.hasPrefix(new + "/"), Disk.exists(m.worktree + "/.git") else { continue }
      guard (try? Git.raw(m.root, ["worktree", "repair", m.worktree]))?.code == 0 else { return }
    }
    unlink(old)
  }

  // ---- from Cue ----

  /// Something is there to move, so Cue must not be running.
  public static func needed(_ old: String, _ new: String) -> Bool { Disk.exists(old) && !Disk.exists(new) }

  /// Safe to stop at any point: the folder moves in one step, and the note inside it stays until every agent is done.
  public static func run(_ old: String, _ new: String) throws {
    let note = "/moving", fm = FileManager.default
    if needed(old, new) { try Data(old.utf8).write(to: URL(fileURLWithPath: old + note)); if Darwin.rename(old, new) != 0 { throw Problem("Could not move \(old): \(String(cString: strerror(errno)))") } }
    guard Disk.exists(new + note) else { return }; var all = true
    for id in (try? fm.contentsOfDirectory(atPath: new + "/cards")) ?? [] { do { try card(id, old, new) } catch { all = false } }
    if all { try fm.removeItem(atPath: new + note) }
  }

  private static func card(_ id: String, _ old: String, _ new: String) throws {
    let f = URL(fileURLWithPath: new + "/cards/" + id + "/card.json"); guard let d = try? Data(contentsOf: f), var s = try? JSONDecoder().decode(Store.Saved.self, from: d) else { return }
    let root = s.more.root, dir = new + "/worktrees/" + id
    if Disk.exists(root), try Git.raw(root, ["rev-parse", "--git-dir"]).code == 0 {
      // The new ref is there before the old one goes, so git never sees the work as garbage.
      for w in ["base", "result"] {
        let from = "refs/cue/\(id)/\(w)", r = try Git.raw(root, ["rev-parse", "--verify", "-q", from]); guard r.code == 0 else { continue }
        let c = String(decoding: r.out, as: UTF8.self).trimmingCharacters(in: .newlines); try Git.text(root, ["update-ref", Worktree.ref(id, w), c]); try Git.text(root, ["update-ref", "-d", from, c])
      }
      if Disk.exists(dir + "/.git") { try Git.text(root, ["worktree", "repair", dir]) }
    }
    if s.more.worktree.hasPrefix(old + "/") {
      // Claude finds a session by its folder, which has moved. Without one, the next message brings the earlier request and summary along.
      s.more.worktree = dir; s.more.resume = nil; s.card.session = nil
    }
    s.card.notices = s.card.notices.map { $0.replacingOccurrences(of: "Cue closed", with: "Irbis closed") }
    try JSONEncoder().encode(s).write(to: f, options: .atomic)
  }
}
