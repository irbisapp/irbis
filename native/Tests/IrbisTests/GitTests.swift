import CryptoKit
import XCTest
@testable import IrbisCore

/// Every repo here is a throwaway in the temporary folder. Nothing outside it is written or removed.
class GitCase: XCTestCase {
  // ---- helpers ----
  private var made: [String] = []
  private static let base = String(cString: realpath(NSTemporaryDirectory(), nil))
  override func tearDown() { Keep.step = nil; for t in made where t.hasPrefix(Self.base + "/irbis-t-") { try? FileManager.default.removeItem(atPath: t) } }
  @discardableResult func g(_ d: String, _ a: String...) -> String {
    let env = ProcessInfo.processInfo.environment.merging(["GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_EDITOR": "true"]) { $1 }
    let r = try! Exec.run("/usr/bin/git", a, cwd: d, env: env); return String(decoding: r.out, as: UTF8.self)
  }
  func tmp() -> String { let d = Self.base + "/irbis-t-" + UUID().uuidString; try! FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); made.append(d); return d }
  @nonobjc func write(_ d: String, _ p: String, _ t: String) { write(d, p, Data(t.utf8)) }
  func write(_ d: String, _ p: String, _ t: Data) { let f = d + "/" + p; try! FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! t.write(to: URL(fileURLWithPath: f)) }
  func read(_ d: String, _ p: String) -> String { (try? String(contentsOfFile: d + "/" + p, encoding: .utf8)) ?? "missing" }
  func rm(_ d: String, _ p: String) { precondition(d.hasPrefix(Self.base + "/irbis-t-") && !p.isEmpty); try! FileManager.default.removeItem(atPath: d + "/" + p) }
  func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }
  func repo(_ files: [String: String] = ["a.txt": "one\ntwo\nthree\n", "b.txt": "b\n"], commit: Bool = true, at: String? = nil) -> String { let d = at ?? tmp(); g(d, "init", "-q", "-b", "main"); for (p, t) in files { write(d, p, t) }; if commit { g(d, "add", "-A"); g(d, "commit", "-q", "-m", "first") }; return d }
  /// Every working file by content and mode, without .git.
  func files(_ d: String) -> [String: String] {
    var o: [String: String] = [:]; let e = FileManager.default.enumerator(atPath: d)!
    for case let p as String in e {
      if (p as NSString).lastPathComponent == ".git" { e.skipDescendants(); continue }
      var s = stat(); lstat(d + "/" + p, &s)
      switch s.st_mode & S_IFMT {
      case S_IFDIR: o[p + "/"] = "dir"
      case S_IFLNK: o[p] = "link " + (try! FileManager.default.destinationOfSymbolicLink(atPath: d + "/" + p))
      default: o[p] = SHA256.hash(data: FileManager.default.contents(atPath: d + "/" + p)!).description + String(s.st_mode & 0o777, radix: 8)
      }
    }
    return o
  }
  /// Everything that must not move when an agent starts.
  func mark(_ d: String) -> [String: String] {
    var o = files(d); o["#head"] = read(d, ".git/HEAD"); o["#index"] = FileManager.default.contents(atPath: d + "/.git/index").map { SHA256.hash(data: $0).description } ?? "none"
    o["#refs"] = g(d, "for-each-ref").split(separator: "\n").filter { !$0.contains("refs/nokto/") }.joined(separator: "\n"); o["#stash"] = g(d, "stash", "list"); return o
  }
  struct Agent { var root, home, wt, id, base: String; var leftOut: [LeftOut] }
  func start(_ r: String, _ id: String = "x1") throws -> Agent { let home = tmp(), s = try Worktree.snapshot(r, id: id), wt = home + "/" + id; try Worktree.add(r, dir: wt, commit: s.base); return Agent(root: r, home: home, wt: wt, id: id, base: s.base, leftOut: s.leftOut) }
  func finish(_ a: Agent) throws -> (files: [FileChange], patch: Data) { let c = try Worktree.capture(a.root, dir: a.wt, id: a.id, base: a.base); return (c.files, try Worktree.patch(a.root, a.base, c.result)) }
  func ok(_ r: KeepResult, _ l: UInt = #line) { if case .kept = r {} else { XCTFail("\(r)", line: l) } }
  func edits() throws -> (root: String, agent: Agent, patch: Data, files: [FileChange]) {
    let bin = Data([0, 1, 2, 255, 0, 9]), r = repo(["edit.txt": "one\ntwo\n", "del.txt": "bye\n", "old.txt": "rename me\nplease\nok\n", "run.sh": "#!/bin/sh\n", "thing": "a file", "only/one.txt": "last in its folder\n"])
    write(r, "pic.bin", bin); g(r, "add", "-A"); g(r, "commit", "-qm", "bin"); write(r, "mine.txt", "my own work\n")
    let a = try start(r); write(a.wt, "edit.txt", "one\nTWO\n"); write(a.wt, "deep/dir/né w.txt", "hi"); rm(a.wt, "del.txt"); rm(a.wt, "old.txt"); write(a.wt, "renamed.txt", "rename me\nplease\nok\n"); write(a.wt, "pic.bin", Data([9, 0, 0, 200, 1])); write(a.wt, "new.bin", bin)
    chmod(a.wt + "/run.sh", 0o755); symlink("edit.txt", a.wt + "/link"); rm(a.wt, "thing"); write(a.wt, "thing/inside.txt", "folder now"); rm(a.wt, "only"); let f = try finish(a); return (r, a, f.patch, f.files)
  }

}

final class GitTests: GitCase {
  // ---- the prototype's tests ----

  func testStartingAnAgentTouchesNothing() throws {
    let r = repo(); write(r, "a.txt", "stashed\n"); g(r, "stash"); write(r, "a.txt", "staged\n"); g(r, "add", "a.txt"); write(r, "a.txt", "staged then edited\n"); write(r, "new.txt", "untracked")
    let before = mark(r), a = try start(r); XCTAssertEqual(mark(r), before); XCTAssertEqual(read(a.wt, "a.txt"), "staged then edited\n"); XCTAssertEqual(read(a.wt, "new.txt"), "untracked")
  }
  func testAgentSeesMyFilesButNotSecrets() throws {
    let r = repo(["a.txt": "a\n", ".gitignore": "ignored.txt\n", ".env.local": "TRACKED=secret\n", "gone.txt": "x"])
    for (p, t) in ["a.txt": "edited\n", "src/new file ü.ts": "new", ".env": "KEY=1", "certs/server.pem": "k", "config/credentials.json": "{}", ".env.example": "KEY=", "ignored.txt": "i", "node_modules/x/i.js": "1"] { write(r, p, t) }; rm(r, "gone.txt")
    let a = try start(r); XCTAssertEqual(files(a.wt).keys.filter { !$0.hasSuffix("/") }.map(\.precomposedStringWithCanonicalMapping).sorted(), [".env.example", ".gitignore", "a.txt", "src/new file ü.ts"]); XCTAssertEqual(read(a.wt, "a.txt"), "edited\n")
    XCTAssertEqual(a.leftOut.map(\.path).sorted(), [".env", ".env.local", "certs/server.pem", "config/credentials.json"]); XCTAssertTrue(a.leftOut.allSatisfy { $0.why == .secret }); XCTAssertEqual(try finish(a).files, [])
  }
  func testKeepHandlesEveryKindOfChangeWithoutStaging() throws {
    let e = try edits(), index = mark(e.root)["#index"], head = g(e.root, "rev-parse", "HEAD"); XCTAssertEqual(e.files.first { $0.path == "renamed.txt" }?.oldPath, "old.txt"); XCTAssertEqual(e.files.first { $0.path == "pic.bin" }?.binary, true)
    ok(try Keep.keep(e.root, patch: e.patch, backup: tmp())); XCTAssertEqual(files(e.root), files(e.agent.wt)); XCTAssertEqual(mark(e.root)["#index"], index); XCTAssertEqual(g(e.root, "rev-parse", "HEAD"), head)
  }
  func testKeepMergesWithMyEditsElsewhere() throws {
    let r = repo(["a.txt": (0..<30).map { "line \($0)" }.joined(separator: "\n") + "\n"]), a = try start(r); write(a.wt, "a.txt", read(a.wt, "a.txt").replacingOccurrences(of: "line 25", with: "agent")); write(r, "a.txt", read(r, "a.txt").replacingOccurrences(of: "line 2\n", with: "me\n"))
    ok(try Keep.keep(r, patch: finish(a).patch, backup: tmp())); XCTAssertTrue(read(r, "a.txt").contains("agent")); XCTAssertTrue(read(r, "a.txt").contains("me\n"))
  }
  func testConflictingKeepChangesNothing() throws {
    let r = repo(), a = try start(r); write(a.wt, "a.txt", "one\nAGENT\nthree\n"); write(a.wt, "fresh.txt", "agent"); write(a.wt, "b.txt", "fits\n"); write(r, "a.txt", "one\nME\nthree\n"); write(r, "fresh.txt", "mine")
    let before = mark(r); guard case .conflict(let f, _) = try Keep.keep(r, patch: finish(a).patch, backup: tmp()) else { return XCTFail("kept") }; XCTAssertEqual(f.sorted(), ["a.txt", "fresh.txt"]); XCTAssertEqual(mark(r), before)
  }
  func testUndoRestoresExactlyAndRefusesAfterLaterEdits() throws {
    let e = try edits(), before = mark(e.root), b = tmp(); ok(try Keep.keep(e.root, patch: e.patch, backup: b)); XCTAssertNotEqual(mark(e.root), before); XCTAssertEqual(try Keep.undo(b), .undone); XCTAssertEqual(mark(e.root), before)
    ok(try Keep.keep(e.root, patch: e.patch, backup: b)); write(e.root, "edit.txt", "later\n"); let now = mark(e.root); XCTAssertEqual(try Keep.undo(b), .changed(["edit.txt"])); XCTAssertEqual(mark(e.root), now); XCTAssertEqual(try Keep.undo(tmp()), .gone)
  }
  func testTossRemovesOnlyItsOwnWorktree() throws {
    let r = repo(), a = try start(r, "one"), b = try start(r, "two"), before = mark(r); _ = try finish(a); _ = try finish(b); try Worktree.remove(r, dir: a.wt, home: a.home); Worktree.dropRefs(r, id: "one"); XCTAssertFalse(exists(a.wt)); XCTAssertTrue(exists(b.wt + "/a.txt"))
    XCTAssertEqual(g(r, "for-each-ref", "--format=%(refname)", "refs/nokto"), "refs/nokto/two/base\nrefs/nokto/two/result\n"); XCTAssertEqual(mark(r), before)
  }
  /// Only asks the rule. Nothing is removed here.
  func testOnlyIrbissOwnWorktreesMayEverBeRemoved() {
    let h = "/tmp/irbis-home/worktrees"; XCTAssertTrue(Worktree.isOwn(h + "/x1", home: h))
    for bad in ["/", "", ".", h, h + "/", h + "/..", h + "/../other", h + "/x1/../..", h + "/x1/inside", "/tmp/irbis-home", h + "-other/x1", "x1", "/Users/me/project"] { XCTAssertFalse(Worktree.isOwn(bad, home: h), bad) }
    for home in ["", "/", "worktrees"] { XCTAssertFalse(Worktree.isOwn(home + "/x1", home: home), home) }
  }
  func testNotARepoAndNoCommits() throws {
    let d = tmp(); XCTAssertNil(try RepoInfo.read(d)); XCTAssertThrowsError(try Worktree.snapshot(d, id: "n")); XCTAssertFalse(exists(d + "/.git"), "Irbis never runs git init")
    let r = repo(["a.txt": "hi\n"], commit: false), i = try XCTUnwrap(RepoInfo.read(r)); XCTAssertFalse(i.hasCommits); XCTAssertEqual(i.branch, "main")
    let a = try start(r); write(a.wt, "a.txt", "changed\n"); ok(try Keep.keep(r, patch: finish(a).patch, backup: tmp())); XCTAssertEqual(read(r, "a.txt"), "changed\n"); XCTAssertFalse(try XCTUnwrap(RepoInfo.read(r)).hasCommits)
  }
  func testDetachedHeadLargeFilesAndNestedRepos() throws {
    let d = repo(); g(d, "checkout", "-q", "--detach"); XCTAssertTrue(try XCTUnwrap(RepoInfo.read(d)).detached); let a = try start(d); write(a.wt, "a.txt", "x\n"); ok(try Keep.keep(d, patch: finish(a).patch, backup: tmp())); XCTAssertTrue(try XCTUnwrap(RepoInfo.read(d)).detached)
    write(d, "big.dat", Data(count: 2000)); try FileManager.default.createDirectory(atPath: d + "/inner", withIntermediateDirectories: true); _ = repo(at: d + "/inner"); let l = try Worktree.snapshot(d, id: "big", large: 1000).leftOut; XCTAssertTrue(l.contains(LeftOut(path: "big.dat", why: .large))); XCTAssertTrue(l.contains(LeftOut(path: "inner/", why: .nestedRepo)))
  }

  // ---- new for the native app ----

  func testMergeAndRebaseInProgress() throws {
    for op in ["merge", "rebase"] {
      let r = repo(); g(r, "checkout", "-q", "-b", "other"); write(r, "a.txt", "other\n"); g(r, "commit", "-qam", "o"); g(r, "checkout", "-q", "main"); write(r, "a.txt", "main\n"); g(r, "commit", "-qam", "m"); g(r, op, "other"); XCTAssertEqual(try RepoInfo.read(r)?.operation, op)
      let before = mark(r), a = try start(r); XCTAssertTrue(read(a.wt, "a.txt").contains("<<<<<<<")); XCTAssertEqual(mark(r), before); write(a.wt, "b.txt", "agent\n"); let b = tmp(); ok(try Keep.keep(r, patch: finish(a).patch, backup: b))
      XCTAssertEqual(read(r, "b.txt"), "agent\n"); XCTAssertEqual(try RepoInfo.read(r)?.operation, op); XCTAssertEqual(mark(r)["#index"], before["#index"]); XCTAssertEqual(try Keep.undo(b), .undone); XCTAssertEqual(mark(r), before)
    }
  }
  func testSubmodules() throws {
    let inner = repo(["lib.txt": "lib\n"]), s = repo(); g(s, "-c", "protocol.file.allow=always", "submodule", "add", "-q", inner, "sub"); g(s, "commit", "-qm", "sub"); write(s, "sub/lib.txt", "my edit inside\n"); XCTAssertTrue(try XCTUnwrap(RepoInfo.read(s)).submodules)
    let before = mark(s), a = try start(s); XCTAssertEqual(mark(s), before); XCTAssertEqual(try finish(a).files, []); write(a.wt, "a.txt", "agent\n"); let b = tmp(); ok(try Keep.keep(s, patch: finish(a).patch, backup: b)); XCTAssertEqual(read(s, "a.txt"), "agent\n"); XCTAssertEqual(read(s, "sub/lib.txt"), "my edit inside\n"); XCTAssertEqual(try Keep.undo(b), .undone); XCTAssertEqual(mark(s), before)
  }
  /// Stops dead before every single change Keep and Undo make, then recovers like a new launch would.
  func testQuittingHalfwayThroughKeep() throws {
    let e = try edits(), before = mark(e.root); var n = 0
    while true {
      let b = tmp(); var i = 0; Keep.step = { _ in if i == n { throw Keep.Died() }; i += 1 }
      do { ok(try Keep.keep(e.root, patch: e.patch, backup: b)); break } catch is Keep.Died {}
      Keep.step = nil; _ = try Keep.recover(b); if exists(b + "/keep.json") { XCTAssertEqual(files(e.root), files(e.agent.wt)); XCTAssertEqual(try Keep.undo(b), .undone) }
      XCTAssertEqual(mark(e.root), before, "stopped at change \(n)"); XCTAssertNil(try Keep.recover(b)); n += 1
    }
    XCTAssertGreaterThan(n, 20)
  }
  func testQuittingHalfwayThroughUndo() throws {
    let e = try edits(), before = mark(e.root); var n = 0
    while true {
      let b = tmp(); ok(try Keep.keep(e.root, patch: e.patch, backup: b)); let after = mark(e.root); var i = 0; Keep.step = { _ in if i == n { throw Keep.Died() }; i += 1 }
      do { let u = try Keep.undo(b); XCTAssertEqual(u, .undone); break } catch is Keep.Died {}
      Keep.step = nil; _ = try Keep.recover(b); if exists(b + "/keep.json") { XCTAssertEqual(mark(e.root), after, "stopped at \(n)"); XCTAssertEqual(try Keep.undo(b), .undone) }; XCTAssertEqual(mark(e.root), before, "stopped at \(n)"); n += 1
    }
    XCTAssertGreaterThan(n, 10)
  }
  /// A full disk is simulated: every step in turn fails with "No space left on device".
  func testFullDiskAtAnyPointPutsEverythingBack() throws {
    let e = try edits(), before = mark(e.root); var n = 0
    while true { let b = tmp(); var i = 0; Keep.step = { _ in i += 1; if i - 1 == n { throw POSIXError(.ENOSPC) } }; do { ok(try Keep.keep(e.root, patch: e.patch, backup: b)); break } catch let x as POSIXError { XCTAssertEqual(x.code, .ENOSPC) }; XCTAssertEqual(mark(e.root), before, "failed at \(n)"); XCTAssertFalse(exists(b + "/pending.json")); XCTAssertFalse(exists(b + "/keep.json")); n += 1 }
    XCTAssertGreaterThan(n, 20)
  }
  func testMyEditAfterACrashIsNotOverwritten() throws {
    let r = repo(), a = try start(r); write(a.wt, "a.txt", "agent\n"); write(a.wt, "b.txt", "agent\n"); let p = try finish(a).patch, b = tmp(); Keep.step = { if $0 == "record" { throw Keep.Died() } }; XCTAssertThrowsError(try Keep.keep(r, patch: p, backup: b)); Keep.step = nil; XCTAssertEqual(read(r, "a.txt"), "agent\n")
    write(r, "a.txt", "typed after the crash\n"); XCTAssertEqual(try Keep.recover(b), ["a.txt"]); XCTAssertEqual(read(r, "a.txt"), "typed after the crash\n"); XCTAssertEqual(read(r, "b.txt"), "b\n"); XCTAssertEqual(Set(files(r).keys), ["a.txt", "b.txt"])
  }
  func testAWorktreeThatFailsIsCleanedUp() throws { let r = repo(), h = tmp(), s = try Worktree.snapshot(r, id: "w"); write(h, "w/in the way.txt", "x"); XCTAssertThrowsError(try Worktree.add(r, dir: h + "/w", commit: s.base)); XCTAssertEqual(read(h, "w/in the way.txt"), "x"); XCTAssertThrowsError(try Worktree.add(r, dir: h + "/v", commit: "0000000000000000000000000000000000000001")); XCTAssertFalse(exists(h + "/v")); XCTAssertFalse(g(r, "worktree", "list").contains(h)) }
  func testTossIsRecoverableForSevenDays() throws {
    let r = repo(), a = try start(r), bin = TossBin(home: tmp()); write(a.wt, "a.txt", "agent\n"); let p = try finish(a).patch; try FileManager.default.createDirectory(atPath: bin.home + "/x1", withIntermediateDirectories: true); XCTAssertThrowsError(try bin.toss("x1"), "nothing is tossed before its change is saved")
    write(bin.home, "x1/change.patch", p); let now = Date(); try bin.toss("x1", at: now); try Worktree.remove(r, dir: a.wt, home: a.home); Worktree.dropRefs(r, id: "x1"); XCTAssertEqual(bin.tossed().map(\.id), ["x1"]); bin.purge(now: now.addingTimeInterval(6.9 * 86400)); let back = try bin.recover("x1"); XCTAssertEqual(bin.tossed().count, 0); ok(try Keep.keep(r, patch: back, backup: tmp())); XCTAssertEqual(read(r, "a.txt"), "agent\n")
    write(bin.home, "active/change.patch", p); try bin.toss("x1", at: now); bin.purge(now: now.addingTimeInterval(7.1 * 86400)); XCTAssertThrowsError(try bin.recover("x1")); XCTAssertFalse(exists(bin.home + "/x1")); XCTAssertTrue(exists(bin.home + "/active/change.patch"), "only tossed cards expire"); XCTAssertThrowsError(try bin.toss("../x1"))
  }
  func testDependenciesAreClonedNotShared() throws { let r = repo(), w = tmp(); write(r, "node_modules/x/i.js", "1"); write(r, "node_modules/big.bin", Data(count: 3_000_000)); write(r, "packages/app/node_modules/y/i.js", "2"); symlink("x/i.js", r + "/node_modules/link"); XCTAssertEqual(try Clone.modules(from: r, to: w).sorted(), ["node_modules", "packages/app/node_modules"]); XCTAssertEqual(read(w, "packages/app/node_modules/y/i.js"), "2"); write(w, "node_modules/x/i.js", "changed"); XCTAssertEqual(read(r, "node_modules/x/i.js"), "1") }
  func testWindowsLineEndings() throws { let r = repo(["a.txt": "one\ntwo\nthree\n"]); g(r, "config", "core.autocrlf", "true"); write(r, "a.txt", "one\r\ntwo\r\nthree\r\n"); let a = try start(r); write(a.wt, "a.txt", "one\r\nAGENT\r\nthree\r\n"); let before = files(r), b = tmp(); ok(try Keep.keep(r, patch: finish(a).patch, backup: b)); XCTAssertEqual(read(r, "a.txt"), "one\r\nAGENT\r\nthree\r\n"); XCTAssertEqual(try Keep.undo(b), .undone); XCTAssertEqual(files(r), before) }
  func testMyFileOrLinkWhereTheAgentMadeAFolder() throws {
    let r = repo(), a = try start(r); write(a.wt, "x/y.txt", "agent"); write(a.wt, "a.txt", "agent\n"); let p = try finish(a).patch; write(r, "x", "my file"); let before = mark(r); guard case .conflict(let f, _) = try Keep.keep(r, patch: p, backup: tmp()) else { return XCTFail("kept") }; XCTAssertEqual(f, ["x"]); XCTAssertEqual(mark(r), before)
    rm(r, "x"); let out = tmp(); symlink(out, r + "/x"); guard case .conflict = try Keep.keep(r, patch: p, backup: tmp()) else { return XCTFail("wrote through a link") }; XCTAssertEqual(files(out), [:])
  }
  func testPrivateModeAndTagsSurviveKeep() throws { let r = repo(); chmod(r + "/a.txt", 0o600); setxattr(r + "/a.txt", "irbis.test", "hi", 2, 0, 0); let a = try start(r); write(a.wt, "a.txt", "agent\n"); ok(try Keep.keep(r, patch: finish(a).patch, backup: tmp())); var s = stat(); lstat(r + "/a.txt", &s); XCTAssertEqual(s.st_mode & 0o777, 0o600); XCTAssertEqual(getxattr(r + "/a.txt", "irbis.test", nil, 0, 0, 0), 2) }
  func testMyGitHooksDoNotRun() throws { let r = repo(), t = tmp(); for h in ["post-checkout", "pre-commit", "reference-transaction", "post-index-change"] { write(r, ".git/hooks/" + h, "#!/bin/sh\ntouch '\(t)/ran-\(h)'\n"); chmod(r + "/.git/hooks/" + h, 0o755) }; let a = try start(r); write(a.wt, "a.txt", "x\n"); ok(try Keep.keep(r, patch: finish(a).patch, backup: tmp())); try Worktree.remove(r, dir: a.wt, home: a.home); XCTAssertEqual(files(t), [:]) }
}
