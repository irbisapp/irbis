import XCTest
@testable import IrbisCore

/// The app's earlier name was Cue. Its data and agents come along.
final class MoveTests: GitCase {
  private func old() throws -> (home: String, repo: String, base: String, card: String) {
    let h = tmp() + "/dev.rithik.cue.native", r = repo(), id = "abc123", (base, _) = try Worktree.snapshot(r, id: id); g(r, "update-ref", "refs/cue/\(id)/base", base); g(r, "update-ref", "-d", "refs/irbis/\(id)/base")
    let dir = h + "/worktrees/" + id; try Worktree.add(r, dir: dir, commit: base); write(dir, "new.txt", "from the agent\n"); write(h, "settings.json", #"{"see":40}"#)
    var c = Card(id: id, project: r, kind: .fix, request: "Fix it", items: [], model: Model(tool: "fake", id: "m", name: "M"), requested: "m", createdAt: 1); c.state = .done; c.session = "s1"; c.summary = "Did it"; c.notices = ["Paused when Cue closed"]
    let f = h + "/cards/" + id + "/card.json"; write(h, "cards/\(id)/card.json", String(decoding: try JSONEncoder().encode(Store.Saved(card: c, more: Private(root: r, project: r, worktree: dir, base: base, resume: "s1"))), as: UTF8.self)); return (h, r, base, f)
  }
  private func check(_ o: (home: String, repo: String, base: String, card: String), _ n: String) throws {
    XCTAssertFalse(Disk.exists(o.home)); XCTAssertFalse(Disk.exists(n + "/moving")); let s = Store(n); XCTAssertEqual(s.settings.see, 40)
    let c = try XCTUnwrap(s.cards().first), dir = n + "/worktrees/abc123"; XCTAssertEqual(c.more.worktree, dir); XCTAssertNil(c.card.session); XCTAssertNil(c.more.resume); XCTAssertEqual(c.card.summary, "Did it"); XCTAssertEqual(c.card.notices, ["Paused when Irbis closed"])
    XCTAssertEqual(try Git.text(o.repo, ["for-each-ref", "--format=%(refname) %(objectname)", "refs/cue", "refs/irbis"]), "refs/irbis/abc123/base \(o.base)")
    // git knows the copy at its new place, in both directions, and it can still be captured and removed.
    XCTAssertTrue(try Git.text(o.repo, ["worktree", "list", "--porcelain"]).contains(dir)); try Git.text(o.repo, ["worktree", "prune"])
    XCTAssertEqual(try Worktree.capture(o.repo, dir: dir, id: "abc123", base: o.base).files.map(\.path), ["new.txt"]); try Worktree.remove(o.repo, dir: dir, home: n + "/worktrees"); XCTAssertFalse(Disk.exists(dir))
  }
  func testOldDataAndAgentsMoveOver() throws { let o = try old(), n = (o.home as NSString).deletingLastPathComponent + "/new", before = files(o.repo); XCTAssertTrue(Move.needed(o.home, n)); try Move.run(o.home, n); XCTAssertEqual(files(o.repo), before); try Move.run(o.home, n); try check(o, n) }
  func testAMoveCutOffHalfwayIsFinishedNextTime() throws {
    let o = try old(), n = (o.home as NSString).deletingLastPathComponent + "/new"; write(o.home, "moving", o.home); try FileManager.default.moveItem(atPath: o.home, toPath: n); g(o.repo, "update-ref", "refs/irbis/abc123/base", o.base)
    try Move.run(o.home, n); try check(o, n)
  }
  func testExistingNewDataIsNeverReplaced() throws { let o = try old(), n = tmp(); write(n, "settings.json", #"{"see":90}"#); XCTAssertFalse(Move.needed(o.home, n)); try Move.run(o.home, n); XCTAssertTrue(Disk.exists(o.card)); XCTAssertEqual(Store(n).settings.see, 90) }

  // ---- from Nokto ----

  private struct World { var support: String, claude: String, repo: String, old: String, new: String }
  private func nokto(_ at: String? = nil) throws -> World {
    let s = at ?? tmp(), r = repo(), old = s + "/" + Move.before, id = "def456", (base, _) = try Worktree.snapshot(r, id: id); g(r, "update-ref", "refs/nokto/\(id)/base", base); g(r, "update-ref", "-d", "refs/irbis/\(id)/base")
    let dir = old + "/worktrees/" + id; try Worktree.add(r, dir: dir, commit: base); write(dir, "new.txt", "from the agent\n"); write(old, "settings.json", #"{"see":40}"#)
    var c = Card(id: id, project: r, kind: .fix, request: "Fix it", items: [], model: Model(tool: "fake", id: "m", name: "M"), requested: "m", createdAt: 1); c.state = .done; c.session = "s1"
    write(old, "cards/\(id)/card.json", String(decoding: try JSONEncoder().encode(Store.Saved(card: c, more: Private(root: r, project: r, worktree: dir, base: base, resume: "s1"))), as: UTF8.self))
    return World(support: s, claude: tmp(), repo: r, old: old, new: s + "/" + Move.folder)
  }
  private func link(_ p: String) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: p)) != nil }
  private func line(_ w: World) -> StatusLine { StatusLine(claude: w.claude, data: w.new) }

  func testTheFolderGetsTheNewNameAndNothingIsLost() throws {
    let w = try nokto(), before = files(w.repo); XCTAssertEqual(Move.data(w.support), w.old, "until the app has moved it"); try Move.rename(w.old, w.new); XCTAssertEqual(Move.data(w.support), w.new)
    XCTAssertTrue(link(w.old)); XCTAssertFalse(link(w.new)); XCTAssertFalse(Disk.exists(w.new + "/moved")); XCTAssertEqual(files(w.repo), before); let s = Store(w.new), c = try XCTUnwrap(s.cards().first), dir = w.new + "/worktrees/def456"
    XCTAssertEqual(s.settings.see, 40); XCTAssertEqual(c.more.worktree, dir); XCTAssertNil(c.more.resume); XCTAssertNil(c.card.session); XCTAssertEqual(c.card.request, "Fix it")
    Move.tidy(w.new, line(w)); XCTAssertFalse(link(w.old), "nothing needs the old name"); try Move.rename(w.old, w.new); XCTAssertEqual(Store(w.new).settings.see, 40)
    // The agent goes on with its files, and what held them in git goes when you decided, under both names.
    try Git.text(w.repo, ["worktree", "prune"]); XCTAssertEqual(try Worktree.capture(w.repo, dir: dir, id: "def456", base: c.more.base!).files.map(\.path), ["new.txt"]); XCTAssertEqual(try Git.text(w.repo, ["for-each-ref", "--format=%(refname)", "refs/irbis", "refs/nokto"]), "refs/irbis/def456/result\nrefs/nokto/def456/base")
    try Worktree.remove(w.repo, dir: dir, home: w.new + "/worktrees"); Worktree.dropRefs(w.repo, id: "def456"); XCTAssertEqual(try Git.text(w.repo, ["for-each-ref", "refs/irbis", "refs/nokto"]), "")
  }
  /// The helper looks at its folder and ends the terminals when it is gone. It must be there at every moment, and the door must open under both names.
  func testTerminalsThatWaitAreNotLost() throws { let short = "/tmp/irbis-t\(getpid())"; mkdir(short, 0o700); defer { try? FileManager.default.removeItem(atPath: short) }; try wait(try nokto(short), long: false) }
  /// A socket has little room for its name, so with a long home folder the door lies elsewhere.
  func testTerminalsThatWaitInALongFolderAreNotLost() throws { let d = tmp() + "/a-home-folder-with-a-very-long-name-of-its-own"; mkdir(d, 0o700); try wait(try nokto(d), long: true) }
  private func wait(_ w: World, long: Bool) throws {
    XCTAssertEqual((w.old + "/keep").utf8.count >= 88, long); let room = w.old + "/keep", helper = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path + "/build/IrbisDriver.app/Contents/MacOS/irbis-keep"
    var k: Keeper? = try XCTUnwrap(Keeper(program: helper, room: room)); let s = Session(cols: 80, rows: 10); try s.start(shell: "/bin/sh", cwd: "/", env: ["PS1": "$ ", "PATH": "/bin:/usr/bin"]); let end = Date().addingTimeInterval(8); while !s.allText.contains("$"), Date() < end { usleep(20_000) }
    k!.add("one", s.terminal!, s.note()); k!.leave(); k = nil; while !Keeper.waits(room), Date() < end { usleep(20_000) }; XCTAssertTrue(Keeper.waits(room))
    final class Eye: @unchecked Sendable { var gone = 0, looks = 0, stop = false }; let e = Eye(), over = DispatchSemaphore(value: 0), old = w.old; Thread { while !e.stop { var s = stat(); if lstat(old, &s) != 0 { e.gone += 1 }; e.looks += 1 }; over.signal() }.start(); usleep(20_000); try Move.rename(w.old, w.new); usleep(20_000); e.stop = true; over.wait()
    XCTAssertGreaterThan(e.looks, 100); XCTAssertEqual(e.gone, 0, "the old path was never missing"); Move.tidy(w.new, line(w)); XCTAssertTrue(link(w.old), "a terminal still waits")
    let (all, done) = Keeper.waiting(w.new + "/keep"); XCTAssertEqual(all.map(\.id), ["one"]); XCTAssertTrue(all.first.map { $0.terminal >= 0 && !$0.ended } ?? false, "and it still runs"); done(); all.forEach { close($0.terminal) }; while Keeper.waits(w.new + "/keep"), Date() < end { usleep(20_000) }; Move.tidy(w.new, line(w)); XCTAssertFalse(link(w.old))
  }
  func testAMoveFromNoktoCutOffHalfwayIsFinished() throws {
    // Before the step: only the link to nowhere is there.
    let a = try nokto(); XCTAssertEqual(symlink(Move.folder, a.new), 0); XCTAssertEqual(Move.data(a.support), a.old); try Move.rename(a.old, a.new); XCTAssertEqual(Store(a.new).cards().first?.more.worktree, a.new + "/worktrees/def456")
    // After the step: the agents do not know yet, so the link has to wait.
    let b = try nokto(); write(b.old, "moved", b.old); XCTAssertEqual(symlink(Move.folder, b.new), 0); XCTAssertEqual(renamex_np(b.old, b.new, UInt32(RENAME_SWAP)), 0); Move.tidy(b.new, line(b)); XCTAssertTrue(link(b.old)); try Move.rename(b.old, b.new); XCTAssertEqual(Store(b.new).cards().first?.more.worktree, b.new + "/worktrees/def456"); Move.tidy(b.new, line(b)); XCTAssertFalse(link(b.old))
  }
  /// A project on a drive that is not plugged in. Tidying up in git would throw away what belongs to a path that is gone.
  func testAProjectThatIsAwayKeepsTheOldPath() throws {
    let w = try nokto(), away = w.repo + "-away"; defer { try? FileManager.default.removeItem(atPath: away) }; try FileManager.default.moveItem(atPath: w.repo, toPath: away); try Move.rename(w.old, w.new); Move.tidy(w.new, line(w)); XCTAssertTrue(link(w.old), "git does not know the new path yet")
    try FileManager.default.moveItem(atPath: away, toPath: w.repo); try Git.text(w.repo, ["worktree", "prune"]); Move.tidy(w.new, line(w)); XCTAssertFalse(link(w.old)); try Git.text(w.repo, ["worktree", "prune"]); XCTAssertEqual(try Git.text(w.new + "/worktrees/def456", ["status", "--porcelain"]), "?? new.txt")
  }
  func testNewDataIsNeverReplacedByOldData() throws { let w = try nokto(); write(w.new, "settings.json", #"{"see":90}"#); try Move.rename(w.old, w.new); XCTAssertFalse(link(w.old)); XCTAssertEqual(Store(w.new).settings.see, 90); XCTAssertEqual(Store(w.old).settings.see, 40); XCTAssertEqual(Move.data(w.support), w.new) }
  /// Claude Code runs the step by its full path, and Chrome loads its extension from the folder.
  func testClaudeAndChromeFindTheirFiles() throws {
    let mine = #"{ "model": "opus", "statusLine": { "type": "command", "command": "echo mine" } }"#, w = try nokto(); write(w.claude, "settings.json", mine); try StatusLine(claude: w.claude, data: w.old).connect(); try Move.rename(w.old, w.new); let l = line(w); XCTAssertFalse(l.on); Move.tidy(w.new, l); XCTAssertTrue(l.on); XCTAssertFalse(link(w.old))
    let t = try String(contentsOfFile: w.claude + "/settings.json", encoding: .utf8); XCTAssertTrue(t.contains(#""model": "opus""#)); XCTAssertFalse(t.contains("nokto.native")); try l.disconnect(); XCTAssertEqual(try String(contentsOfFile: w.claude + "/settings.json", encoding: .utf8), mine)
    let c = try nokto(); write(c.old, "chrome/Irbis for Chrome/manifest.json", "{}"); try Move.rename(c.old, c.new); Move.tidy(c.new, line(c)); XCTAssertTrue(link(c.old), "Chrome still loads it from the old path"); XCTAssertTrue(Disk.exists(c.old + "/chrome/Irbis for Chrome/manifest.json"))
    // The old path in a place Irbis does not know: it must go on working.
    let d = try nokto(); write(d.claude, "settings.json", #"{ "x": "\#(d.old)/status/status-line.sh" }"#); try Move.rename(d.old, d.new); Move.tidy(d.new, line(d)); XCTAssertTrue(link(d.old))
  }
}
