import XCTest
@testable import NoktoCore

/// Switching, pulling and conflicts, on throwaway repositories with a local folder as the server and a second person who pushes to it.
final class BranchTests: XCTestCase {
  private var dir = "", home = "", far = "", ben = ""
  @discardableResult private func sh(_ c: String, at: String? = nil) throws -> String { let r = try Exec.run("/bin/sh", ["-c", c], cwd: at ?? dir, env: ["HOME": home, "PATH": "/usr/bin:/bin"]); return (String(decoding: r.out, as: UTF8.self) + r.err).trimmingCharacters(in: .whitespacesAndNewlines) }
  private func open() throws {
    home = try tempFolder([".zshrc": "", ".gitconfig": "[user]\n\tname = Ada\n\temail = ada@example.com\n[init]\n\tdefaultBranch = main\n"]); far = try tempFolder() + "/far.git"; ben = try tempFolder() + "/ben"; dir = try tempFolder(["app.js": "one\ntwo\nthree\n", "b.js": "b\n", "c.js": "c\n"]); setenv("HOME", home, 1); setenv("SHELL", "/bin/zsh", 1)
    try sh("git init -q --bare -b main '\(far)'", at: home); try sh("git init -q -b main && git add . && git commit -qm first && git remote add origin '\(far)' && git push -q -u origin main && git clone -q '\(far)' '\(ben)'")
  }
  private func put(_ f: String, _ t: String, at: String? = nil) throws { try t.write(toFile: (at ?? dir) + "/" + f, atomically: true, encoding: .utf8) }
  private func pushed(_ f: String, _ t: String, on: String = "main") throws { try put(f, t, at: ben); try sh("git add -A && git commit -qm ben && git push -q origin HEAD:\(on)", at: ben) }
  private func words(_ f: () throws -> Void) -> String { do { try f(); return "" } catch { return "\(error)" } }

  func testSwitchesAndTakesYourEditsAlong() throws {
    try open(); try sh("git switch -qc side && echo side > b.js && git commit -qam side && git switch -q main && git worktree add -q ../wt-$$ -b busy && cd ../wt-$$ && pwd > '\(home)/wt'"); try pushed("z.js", "z\n", on: "far-one"); var l = try Branches.look(dir); XCTAssertEqual(l.current, "main"); XCTAssertEqual(l.follows, "origin/main"); XCTAssertFalse(l.list.contains { $0.name == "far-one" })
    try Branches.fetch(l); l = try Branches.look(dir); let far1 = try XCTUnwrap(l.list.first { $0.name == "far-one" }); XCTAssertEqual(far1.from, "origin"); XCTAssertEqual(l.list.filter { $0.name == "main" }.count, 1); XCTAssertEqual(l.list.first { $0.current }?.name, "main")
    try put("app.js", "mine\n"); try Branches.go(l, to: l.list.first { $0.name == "side" }!); XCTAssertEqual(try sh("git branch --show-current"), "side"); XCTAssertEqual(try sh("cat app.js"), "mine", "it came along")
    try put("b.js", "edited\n"); l = try Branches.look(dir); XCTAssertEqual(words { try Branches.go(l, to: l.list.first { $0.name == "main" }!) }, "b.js has changes you did not commit, and would be written over. Commit them first."); XCTAssertEqual(try sh("git branch --show-current; cat b.js"), "side\nedited", "nothing moved")
    XCTAssertTrue(words { try Branches.go(l, to: l.list.first { $0.name == "busy" }!) }.hasPrefix("busy is open in another folder")); try sh("git checkout -q -- b.js"); try Branches.go(l, to: far1); XCTAssertEqual(try sh("git rev-parse --abbrev-ref '@{u}'"), "origin/far-one")
    l = try Branches.look(dir); XCTAssertEqual(words { try Branches.make(l, "side") }, "There is a branch called side already."); XCTAssertEqual(words { try Branches.make(l, "-x") }, "-x cannot be the name of a branch."); try Branches.make(l, "fresh"); XCTAssertEqual(try sh("git branch --show-current; cat app.js"), "fresh\nmine")
  }
  func testPullsWhatOthersPushed() throws {
    try open(); XCTAssertEqual(try Branches.pull(Branches.look(dir)), .nothing); try pushed("b.js", "ben\n"); try put("c.js", "open edit\n"); XCTAssertEqual(try Branches.pull(Branches.look(dir)), .commits(1)); XCTAssertEqual(try sh("cat b.js c.js"), "ben\nopen edit")
    try pushed("c.js", "ben too\n"); XCTAssertEqual(words { _ = try Branches.pull(Branches.look(dir)) }, "c.js has changes you did not commit, and would be written over. Commit them first."); XCTAssertEqual(try sh("cat c.js"), "open edit"); try sh("git checkout -q -- c.js && echo mine > app.js && git commit -qam mine")
    XCTAssertEqual(try Branches.pull(Branches.look(dir)), .commits(1)); XCTAssertEqual(try sh("git log -1 --format=%p | wc -w | tr -d ' '"), "2", "merged, because git is not told otherwise"); let l = try Branches.look(dir); XCTAssertEqual(l.behind, 0); XCTAssertEqual(l.ahead, 2)
    try sh("git switch -qc alone"); XCTAssertEqual(words { _ = try Branches.pull(Branches.look(dir)) }, "alone does not follow a branch on a server yet. Push it first."); try sh("git switch -q main && git remote set-url origin /nowhere/x.git"); XCTAssertEqual(words { _ = try Branches.pull(Branches.look(dir)) }, "The server does not answer.")
  }
  func testSolvesAMerge() throws {
    try open(); try sh("echo c2 >> c.js; git rm -q b.js; printf 'one\\nMINE\\nthree\\n' > app.js; git commit -qam mine"); try pushed("b.js", "ben b\n"); try put("app.js", "one\nBEN\nthree\n", at: ben); try pushed("c.js", "ben c\n")
    XCTAssertEqual(try Branches.pull(Branches.look(dir)), .clash); var c = try XCTUnwrap(Branches.clash(dir)); XCTAssertEqual(c.what, "merge"); XCTAssertEqual(c.files.map(\.path), ["app.js", "b.js", "c.js"]); XCTAssertEqual(c.files[0].marks, 1); XCTAssertEqual(c.files[1].lost, .mine); XCTAssertEqual(c.mine, "main"); XCTAssertEqual(c.theirs, "origin/main"); let p = try XCTUnwrap(Branches.place(c, c.files[0])); XCTAssertEqual(p.line, 2); XCTAssertEqual(p.mine, ["MINE"]); XCTAssertEqual(p.theirs, ["BEN"]); XCTAssertNil(Branches.place(c, c.files[1]))
    XCTAssertEqual(words { try Branches.solved(c, c.files[0]) }, "app.js still has marked places."); XCTAssertEqual(words { _ = try Branches.finish(c) }, "3 files are not solved yet.")
    try put("app.js", "one\nBOTH\nthree\n"); try Branches.solved(c, c.files[0]); try Branches.take(c, c.files[1], .mine); try Branches.take(c, c.files[2], .theirs); c = try XCTUnwrap(Branches.clash(dir, was: c.files)); XCTAssertEqual(c.left, 0); XCTAssertEqual(c.files.count, 3, "solved ones stay in the list")
    XCTAssertTrue(try Branches.finish(c)); XCTAssertNil(try Branches.clash(dir)); XCTAssertEqual(try sh("ls; cat app.js c.js; git status --porcelain"), "app.js\nc.js\none\nBOTH\nthree\nben c")
  }
  func testARebaseKnowsWhichIsYours() throws {
    try open(); try sh("git config pull.rebase true; echo A > b.js; git commit -qam a; echo B > c.js; git commit -qam b"); try put("b.js", "ben b\n", at: ben); try pushed("c.js", "ben c\n"); let was = try sh("git rev-parse HEAD")
    XCTAssertEqual(try Branches.pull(Branches.look(dir)), .clash); var c = try XCTUnwrap(Branches.clash(dir)); XCTAssertEqual(c.what, "rebase"); XCTAssertEqual(c.mine, "main"); XCTAssertEqual(c.files.map(\.path), ["b.js"]); XCTAssertEqual(Branches.place(c, c.files[0])?.mine, ["A"]); try Branches.take(c, c.files[0], .mine); XCTAssertEqual(try sh("cat b.js"), "A", "git would call it theirs")
    c = try XCTUnwrap(Branches.clash(dir, was: c.files)); XCTAssertFalse(try Branches.finish(c), "the second commit clashes too"); c = try XCTUnwrap(Branches.clash(dir)); XCTAssertEqual(c.files.map(\.path), ["c.js"]); try Branches.stop(c); XCTAssertNil(try Branches.clash(dir)); XCTAssertEqual(try sh("git rev-parse HEAD; git branch --show-current"), was + "\nmain")
  }
}
