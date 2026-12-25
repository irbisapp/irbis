import Darwin
import Foundation

/// The app was called Cue until 2026-12-25. Its data folder, and the refs that hold agents' work, move over once.
public enum Move {
  public static let oldApp = "dev.rithik.cue.native"
  /// Something is there to move, so Cue must not be running.
  public static func needed(_ old: String, _ new: String) -> Bool { Disk.exists(old) && !Disk.exists(new) }

  /// Safe to stop at any point: the folder moves in one step, and the note inside it stays until every agent is done.
  public static func run(_ old: String, _ new: String) throws {
    let note = "/moving", fm = FileManager.default
    if needed(old, new) { try Data(old.utf8).write(to: URL(fileURLWithPath: old + note)); if rename(old, new) != 0 { throw Problem("Could not move \(old): \(String(cString: strerror(errno)))") } }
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
    s.card.notices = s.card.notices.map { $0.replacingOccurrences(of: "Cue closed", with: "Nokto closed") }
    try JSONEncoder().encode(s).write(to: f, options: .atomic)
  }
}
