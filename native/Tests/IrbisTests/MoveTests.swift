import XCTest
@testable import IrbisCore

/// The app's earlier name was Cue. Its data and agents come along.
final class MoveTests: GitCase {
  private func old() throws -> (home: String, repo: String, base: String, card: String) {
    let h = tmp() + "/dev.rithik.cue.native", r = repo(), id = "abc123", (base, _) = try Worktree.snapshot(r, id: id); g(r, "update-ref", "refs/cue/\(id)/base", base); g(r, "update-ref", "-d", "refs/nokto/\(id)/base")
    let dir = h + "/worktrees/" + id; try Worktree.add(r, dir: dir, commit: base); write(dir, "new.txt", "from the agent\n"); write(h, "settings.json", #"{"see":40}"#)
    var c = Card(id: id, project: r, kind: .fix, request: "Fix it", items: [], model: Model(tool: "fake", id: "m", name: "M"), requested: "m", createdAt: 1); c.state = .done; c.session = "s1"; c.summary = "Did it"; c.notices = ["Paused when Cue closed"]
    let f = h + "/cards/" + id + "/card.json"; write(h, "cards/\(id)/card.json", String(decoding: try JSONEncoder().encode(Store.Saved(card: c, more: Private(root: r, project: r, worktree: dir, base: base, resume: "s1"))), as: UTF8.self)); return (h, r, base, f)
  }
  private func check(_ o: (home: String, repo: String, base: String, card: String), _ n: String) throws {
    XCTAssertFalse(Disk.exists(o.home)); XCTAssertFalse(Disk.exists(n + "/moving")); let s = Store(n); XCTAssertEqual(s.settings.see, 40)
    let c = try XCTUnwrap(s.cards().first), dir = n + "/worktrees/abc123"; XCTAssertEqual(c.more.worktree, dir); XCTAssertNil(c.card.session); XCTAssertNil(c.more.resume); XCTAssertEqual(c.card.summary, "Did it"); XCTAssertEqual(c.card.notices, ["Paused when Irbis closed"])
    XCTAssertEqual(try Git.text(o.repo, ["for-each-ref", "--format=%(refname) %(objectname)", "refs/cue", "refs/nokto"]), "refs/nokto/abc123/base \(o.base)")
    // git knows the copy at its new place, in both directions, and it can still be captured and removed.
    XCTAssertTrue(try Git.text(o.repo, ["worktree", "list", "--porcelain"]).contains(dir)); try Git.text(o.repo, ["worktree", "prune"])
    XCTAssertEqual(try Worktree.capture(o.repo, dir: dir, id: "abc123", base: o.base).files.map(\.path), ["new.txt"]); try Worktree.remove(o.repo, dir: dir, home: n + "/worktrees"); XCTAssertFalse(Disk.exists(dir))
  }
  func testOldDataAndAgentsMoveOver() throws { let o = try old(), n = (o.home as NSString).deletingLastPathComponent + "/new", before = files(o.repo); XCTAssertTrue(Move.needed(o.home, n)); try Move.run(o.home, n); XCTAssertEqual(files(o.repo), before); try Move.run(o.home, n); try check(o, n) }
  func testAMoveCutOffHalfwayIsFinishedNextTime() throws {
    let o = try old(), n = (o.home as NSString).deletingLastPathComponent + "/new"; write(o.home, "moving", o.home); try FileManager.default.moveItem(atPath: o.home, toPath: n); g(o.repo, "update-ref", "refs/nokto/abc123/base", o.base)
    try Move.run(o.home, n); try check(o, n)
  }
  func testExistingNewDataIsNeverReplaced() throws { let o = try old(), n = tmp(); write(n, "settings.json", #"{"see":90}"#); XCTAssertFalse(Move.needed(o.home, n)); try Move.run(o.home, n); XCTAssertTrue(Disk.exists(o.card)); XCTAssertEqual(Store(n).settings.see, 90) }
}
