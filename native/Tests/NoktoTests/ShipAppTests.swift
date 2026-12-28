import XCTest
@testable import NoktoCore

/// The Commit panel in the real window, on a throwaway project with a local folder as its server.
extension AppTests {
  /// `gh` is a stand-in that says yes.
  private func served(_ home: String, gh: Bool = true) throws {
    try shop(home); let sh = { (c: String) in let r = try Exec.run("/bin/sh", ["-c", c], cwd: home + "/shop", env: ["HOME": home, "PATH": "/usr/bin:/bin"]); if r.code != 0 { throw Failed(why: r.err) } }
    try "[user]\n\tname = Ada\n\temail = ada@example.com\n".write(toFile: home + "/.gitconfig", atomically: true, encoding: .utf8); try sh("git branch -M main && git init -q --bare -b main ../far.git && git remote add origin https://github.com/ada/shop.git && git config remote.origin.pushurl ../far.git && git push -q ../far.git main && git update-ref refs/remotes/origin/main main && git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main && mkdir -p ../bin")
    try "#!/bin/sh\n\(gh ? "" : "exit 1")\ncase \"$1 $2\" in \"repo view\") echo '{\"nameWithOwner\":\"ada/shop\",\"parent\":null,\"defaultBranchRef\":{\"name\":\"main\"}}';; \"pr list\") echo '[]';; \"pr create\") cat > $HOME/body; echo https://github.com/ada/shop/pull/12;; esac\n".write(toFile: home + "/bin/gh", atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/gh")
  }
  private var path: [String: String] { [".zshrc": "export PATH=$HOME/bin:$PATH\n"] }; private func words(_ o: [String: Any]) -> String { (o["words"] as? [String] ?? []).joined(separator: "\n") }
  private func fix(_ t: String = "Fix it") -> [[Any]] { [prompt, ["wait", 300], ["cmd", "k"], ["file-row", "app.js"], ["type", t + " [sub app.js user.name=>1] [say Guarded the greeting. It read a name that was not there.]"], ["key", "return"], ["count", 1], ["ready", 1], ["agent", t], ["wait", 400]] }

  func testCommitFromTheFileList() throws {
    let o = try run([prompt, ["press", "Files"], ["wait", 300], ["press", "Commit"], ["shipped"], ["ship"], ["tick", "notes.txt"], ["type", "Greet everybody"], ["ship"], ["key", "return"], ["type", "Also the ones without a name"], ["press", "Commit"], ["shipped"], ["wait", 200], ["ship"], ["wait", 700], ["type", "clear; git log -1 --format='%an: %s. %b' --name-only; git status --short"], ["key", "return"], ["until", "\\?\\? .env"], ["text"], ["chord", "opt+cmd+c"], ["shipped"], ["ship"], ["key", "escape"], ["ship"]], home: path, agent: true) { h in
      try self.served(h); for (f, t) in ["app.js": "x\n", "notes.txt": "y\n", "new/a.txt": "n\n", ".env": "A=1\n"] { try FileManager.default.createDirectory(atPath: ((h + "/shop/" + f) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try t.write(toFile: h + "/shop/" + f, atomically: true, encoding: .utf8) } }
    XCTAssertEqual(o[0]["files"] as? [String], ["+app.js", "+notes.txt", "-.env", "+new/a.txt"]); XCTAssertEqual(o[0]["ready"] as? Bool, false, "it needs a title"); XCTAssertEqual(o[0]["goal"] as? String, "Nothing"); XCTAssertTrue(words(o[0]).contains("The commit goes on main, only on this Mac."), words(o[0])); XCTAssertEqual(o[1]["ready"] as? Bool, true); XCTAssertTrue(words(o[1]).contains("2 of 4 files"))
    XCTAssertEqual(o[2]["none"] as? Bool, true); XCTAssertTrue((o[2]["toast"] as! String).hasPrefix("Committed 2 files as "), "\(o[2])"); let t = o[3]["text"] as! String; XCTAssertTrue(t.contains("Ada: Greet everybody. Also the ones without a name"), t); XCTAssertTrue(t.contains("app.js\nnew/a.txt")); XCTAssertTrue(t.contains(" M notes.txt"))
    XCTAssertEqual(o[4]["files"] as? [String], ["+notes.txt", "-.env"]); XCTAssertEqual(o[5]["none"] as? Bool, true)
  }
  func testAKeptChangeBecomesAPullRequest() throws {
    let o = try run(fix() + [["press", "Keep"], ["card", "Kept"], ["agent", "Fix it"], ["wait", 300], ["press", "Commit"], ["shipped"], ["ship"], ["choose", "After the commit", "Push and open a pull request"], ["shipped"], ["ship"], ["press", "Open pull request"], ["shipped"], ["ship"], ["press", "Done"], ["card", "Pull request"], ["notes"], ["type", "clear; git branch --show-current; git --git-dir=../far.git log --format=%s guarded-the-greeting; cat ~/body"], ["key", "return"], ["until", "not there"], ["text"], ["press", "Files"], ["choose-menu", "Commit…"], ["shipped"], ["ship"]], home: path, agent: true) { try self.served($0) }
    XCTAssertEqual(o[0]["title"] as? String, "Guarded the greeting"); XCTAssertEqual(o[0]["body"] as? String, "It read a name that was not there."); XCTAssertEqual(o[0]["files"] as? [String], ["+app.js"]); XCTAssertEqual(o[1]["branch"] as? String, "guarded-the-greeting")
    XCTAssertTrue(words(o[1]).contains("Pushes the new branch guarded-the-greeting to github.com/ada/shop and asks to merge it into main of ada/shop."), words(o[1])); XCTAssertEqual(o[2]["act"] as? String, "See it"); XCTAssertTrue(words(o[2]).contains("Pull request #12 is open")); XCTAssertTrue((o[3]["buttons"] as! [String]).contains("See pull request"))
    XCTAssertTrue((o[4]["text"] as! String).contains("guarded-the-greeting\nGuarded the greeting\nx\nIt read a name"), o[4]["text"] as! String); XCTAssertEqual(o[5]["files"] as? [String], []); XCTAssertTrue(words(o[5]).contains("Everything here is committed"))
  }
  func testAFinishedChangeGoesOutByItself() throws {
    let o = try run(fix() + [["notes"], ["press", "Pull request"], ["shipped"], ["ship"], ["press", "Open pull request"], ["shipped"], ["wait", 300], ["ship"], ["card", "Pushed"], ["wait", 600], ["type", "clear; git branch --show-current; git status --short; cat app.js; git --git-dir=../far.git show guarded-the-greeting:app.js; git worktree list | wc -l"], ["key", "return"], ["until", "1\n% ?$"], ["text"]], home: path, agent: true) { try self.served($0, gh: false) }
    XCTAssertTrue((o[0]["buttons"] as! [String]).contains("Pull request"), "\(o[0])"); XCTAssertEqual(o[1]["title"] as? String, "Guarded the greeting"); XCTAssertTrue(words(o[1]).contains("Your browser opens to finish it there. Your folder, branch and staged files stay as they are."), words(o[1])); XCTAssertEqual(o[2]["toast"] as? String, "Pushed. Finish the pull request in your browser.", "\(o[2])")
    XCTAssertTrue((o[3]["text"] as! String).contains("main\nconst user = undefined\nconsole.log(user.name)\nconst user = undefined\nconsole.log(1)"), o[3]["text"] as! String)
  }
  func testAHookOrAKeyStopsTheCommit() throws {
    let o = try run([prompt, ["press", "Files"], ["wait", 300], ["press", "Commit"], ["shipped"], ["type", "Try"], ["press", "Commit"], ["shipped"], ["ship"], ["press", "Really commit?"], ["shipped"], ["ship"], ["type", "!"], ["ship"]], home: path, agent: true) { h in
      try self.served(h); try "k = 'sk-ant-\(String(repeating: "x9", count: 14))'\n".write(toFile: h + "/shop/app.js", atomically: true, encoding: .utf8); let f = h + "/shop/.git/hooks/pre-commit"; try "#!/bin/sh\necho 'lint: 1 problem'\nexit 1\n".write(toFile: f, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f) }
    XCTAssertTrue(words(o[0]).contains("app.js, line 1 looks like a key or a password."), words(o[0])); XCTAssertEqual(o[0]["act"] as? String, "Really commit?"); XCTAssertTrue(words(o[1]).contains("Nothing was committed. Git or a hook of this project said no.\nlint: 1 problem"), words(o[1])); XCTAssertEqual(o[1]["act"] as? String, "Commit"); XCTAssertEqual(o[1]["ready"] as? Bool, true)
  }
}
