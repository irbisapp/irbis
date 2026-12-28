import XCTest
@testable import NoktoCore

/// Commits, pushes and pull requests, on throwaway repositories with a local folder as the server and a stand-in for gh.
final class ShipTests: XCTestCase {
  private var dir = "", home = "", far = ""
  private func sh(_ c: String, at: String? = nil) throws -> String { let r = try Exec.run("/bin/sh", ["-c", c], cwd: at ?? dir, env: ["HOME": home, "PATH": home + "/bin:/usr/bin:/bin"]); return (String(decoding: r.out, as: UTF8.self) + r.err).trimmingCharacters(in: .whitespacesAndNewlines) }
  /// `web` names the server GitHub, while everything still goes to the local folder.
  private func open(_ files: [String: String] = ["app.js": "one\n", "b.js": "b\n"], web: String? = nil, name: Bool = true) throws {
    home = try tempFolder([".zshrc": "export PATH=$HOME/bin:/usr/bin:/bin\n", ".gitconfig": (name ? "[user]\n\tname = Ada\n\temail = ada@example.com\n" : "[user]\n\tuseConfigOnly = true\n") + "[init]\n\tdefaultBranch = main\n"]); far = try tempFolder() + "/far.git"; dir = try tempFolder(files); setenv("HOME", home, 1); setenv("SHELL", "/bin/zsh", 1); setenv("GIT_CONFIG_NOSYSTEM", "1", 1)
    _ = try sh("mkdir -p bin && git init -q --bare -b main '\(far)'", at: home); _ = try sh("git init -q -b main && git add . && git -c user.name=t -c user.email=t@t commit -qm first && git remote add origin '\(far)' && git push -q -u origin main && git remote set-head origin main")
    if let web { _ = try sh("git remote set-url origin '\(web)' && git config 'url.\(far).insteadOf' none && git config 'remote.origin.pushurl' '\(far)'") }
  }
  private func put(_ f: String, _ t: String) throws { try FileManager.default.createDirectory(atPath: ((dir + "/" + f) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try t.write(toFile: dir + "/" + f, atomically: true, encoding: .utf8) }
  private func hook(_ n: String, _ t: String) throws { try put(".git/hooks/" + n, "#!/bin/sh\n" + t + "\n"); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir + "/.git/hooks/" + n) }
  private func gh(_ t: String) throws { let f = home + "/bin/gh"; try ("#!/bin/sh\necho \"$@\" >> $HOME/gh.log\n" + t + "\n").write(toFile: f, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f) }
  private func go(_ p: Trip.Plan, _ t: Trip? = nil) throws -> Trip.Done { try (t ?? Trip(Ship.look(dir))).go(p) { _ in } }

  func testCommitsOnlyWhatYouPicked() throws {
    try open(); try put("app.js", "two\n"); try put("b.js", "staged\n"); _ = try sh("git add b.js"); try put("b.js", "later\n"); try put("new [x].js", "n\n"); try put("other.js", "o\n"); try put("a*.js", "star\n")
    let p = try Ship.look(dir); XCTAssertEqual(p.files.map(\.path).sorted(), ["a*.js", "app.js", "b.js", "new [x].js", "other.js"]); XCTAssertEqual(p.files.first { $0.path == "b.js" }?.partly, true); XCTAssertEqual(p.branch, "main"); XCTAssertEqual(p.main, "main"); XCTAssertEqual(p.ahead, 0); XCTAssertTrue(p.onMain)
    let d = try go(.init(files: ["a*.js", "new [x].js"], title: "Add two files", body: "# not a comment\nWhy", goal: .commit)); XCTAssertEqual(d.branch, "main")
    XCTAssertEqual(try sh("git show -s --format=%an%n%B HEAD"), "Ada\nAdd two files\n\n# not a comment\nWhy"); XCTAssertEqual(try sh("git show --name-only --format= HEAD"), "a*.js\nnew [x].js"); XCTAssertEqual(try sh("git diff --cached --name-only"), "b.js", "what you had staged stays staged"); XCTAssertEqual(try sh("git show :b.js"), "staged"); XCTAssertEqual(try sh("git status --porcelain app.js other.js"), "M app.js\n?? other.js")
    XCTAssertEqual(try sh("git --git-dir='\(far)' log --oneline | wc -l").trimmingCharacters(in: .whitespaces), "1", "nothing was pushed"); XCTAssertEqual(try Ship.look(dir).ahead, 1)
  }
  func testDeletedAndMovedFiles() throws {
    try open(); _ = try sh("rm app.js && git mv b.js c.js"); let p = try Ship.look(dir); XCTAssertEqual(Set(p.files.map(\.path)), ["app.js", "b.js", "c.js"]); _ = try go(.init(files: p.files.map(\.path), title: "Move", goal: .commit)); XCTAssertEqual(try sh("git ls-files"), "c.js"); XCTAssertEqual(try sh("git status --porcelain"), "")
  }
  func testTheFirstCommit() throws {
    try open(); dir = try tempFolder(["a.txt": "a", "b.txt": "b"]); _ = try sh("git init -q"); let p = try Ship.look(dir); XCTAssertNil(p.remote); XCTAssertNil(p.last); _ = try go(.init(files: ["a.txt"], title: "Start", goal: .commit)); XCTAssertEqual(try sh("git ls-files"), "a.txt"); XCTAssertEqual(try sh("git status --porcelain"), "?? b.txt")
  }
  func testAHookThatSaysNoLeavesEverythingAsItWas() throws {
    try open(); try hook("pre-commit", "echo 'lint: app.js is not tidy'; exit 1"); try put("app.js", "two\n"); try put("new.js", "n\n"); try put("b.js", "s\n"); _ = try sh("git add b.js"); let was = try sh("git status --porcelain")
    XCTAssertThrowsError(try go(.init(files: ["app.js", "new.js"], title: "Try", goal: .pull, branch: "try"))) { let e = $0 as? Ship.Stuck; XCTAssertTrue(e?.words.hasPrefix("Nothing was committed.") == true, "\($0)"); XCTAssertEqual(e?.log, "lint: app.js is not tidy") }
    XCTAssertEqual(try sh("git status --porcelain"), was); XCTAssertEqual(try sh("git branch"), "* main"); XCTAssertEqual(try sh("git log --oneline | wc -l").trimmingCharacters(in: .whitespaces), "1")
  }
  func testYourHooksRunAndMayChangeFiles() throws {
    try open(); try hook("pre-commit", "echo tidy >> app.js; git add app.js"); try put("app.js", "two\n"); _ = try go(.init(files: ["app.js"], title: "Tidy", goal: .commit)); XCTAssertEqual(try sh("git show HEAD:app.js"), "two\ntidy")
  }
  func testPushesAndSetsTheBranchUp() throws {
    try open(); _ = try sh("git switch -q -c side"); try put("app.js", "two\n"); let p = try Ship.look(dir); XCTAssertFalse(p.follows); XCTAssertEqual(p.target, "side"); XCTAssertEqual(p.over, 0)
    _ = try go(.init(files: ["app.js"], title: "Two", goal: .push)); XCTAssertEqual(try sh("git rev-parse --abbrev-ref side@{upstream}"), "origin/side"); XCTAssertEqual(try sh("git --git-dir='\(far)' log -1 --format=%s side"), "Two"); let q = try Ship.look(dir); XCTAssertTrue(q.follows); XCTAssertEqual(q.ahead, 0); XCTAssertEqual(q.over, 1)
  }
  func testAPushThatIsRefusedKeepsTheCommitAndTriesOnlyTheRest() throws {
    try open(); let twin = try tempFolder(); _ = try sh("git clone -q '\(far)' twin && cd twin && echo x > x && git add x && git commit -qm theirs && git push -q", at: twin); try put("app.js", "two\n"); let t = Trip(try Ship.look(dir)), plan = Trip.Plan(files: ["app.js"], title: "Mine", goal: .push)
    XCTAssertThrowsError(try t.go(plan) { _ in }) { XCTAssertTrue("\($0)".contains("has commits that are not here. Pull them first"), "\($0)") }; XCTAssertNotNil(t.commit); XCTAssertEqual(try sh("git log -1 --format=%s"), "Mine")
    _ = try sh("git pull -q --rebase"); var steps: [String] = []; _ = try t.go(plan) { steps.append($0) }; XCTAssertEqual(steps, ["Pushing"]); XCTAssertEqual(try sh("git --git-dir='\(far)' log --format=%s"), "Mine\ntheirs\nfirst")
  }
  func testNothingStartsInTheMiddleOfAMerge() throws {
    try open(); _ = try sh("git switch -q -c side && echo s > app.js && git commit -qam s && git switch -q main && echo m > app.js && git commit -qam m && git merge side"); let p = try Ship.look(dir); XCTAssertEqual(p.busy, "A merge is not finished here. Finish or stop it first."); XCTAssertThrowsError(try go(.init(files: ["app.js"], title: "x", goal: .commit)))
  }
  func testGitThatDoesNotKnowYou() throws { try open(name: false); try put("app.js", "two\n"); XCTAssertThrowsError(try go(.init(files: ["app.js"], title: "x", goal: .commit))) { XCTAssertTrue("\($0)".hasPrefix("Git does not know your name yet."), "\($0)") } }

  // ---- pull requests ----

  func testAPullRequestThroughGh() throws {
    try open(web: "git@github.com:ada/shop.git"); try gh(#"case "$1 $2" in "repo view") echo '{"nameWithOwner":"ada/shop","parent":null,"defaultBranchRef":{"name":"main"}}';; "pr list") echo '[]';; "pr create") cat > $HOME/body; echo "Warning: 1 uncommitted change" >&2; echo https://github.com/ada/shop/pull/12;; esac"#)
    try put("app.js", "two\n"); let p = try Ship.look(dir); XCTAssertEqual(p.remote?.shown, "github.com/ada/shop"); XCTAssertTrue(p.needsBranch(.pull)); XCTAssertFalse(p.needsBranch(.push)); let i = try XCTUnwrap(Ship.ask(p, branch: nil)); XCTAssertEqual(i, .init(repo: "ada/shop", main: "main"))
    let d = try go(.init(files: ["app.js"], title: "Two of them", body: "Why\n\n`x` passes.", goal: .pull, branch: "two-of-them", draft: true, into: i)); XCTAssertEqual(d.pull, "https://github.com/ada/shop/pull/12"); XCTAssertEqual(d.number, 12); XCTAssertEqual(Disk.read(home + "/body"), "Why\n\n`x` passes."); XCTAssertEqual(try sh("git branch --show-current"), "two-of-them"); XCTAssertEqual(try sh("git --git-dir='\(far)' log -1 --format=%s two-of-them"), "Two of them")
    XCTAssertTrue(try XCTUnwrap(Disk.read(home + "/gh.log")).contains("pr create --repo github.com/ada/shop --title Two of them --body-file - --base main --head two-of-them --draft"))
  }
  func testAForkOpensItsPullRequestAtTheOriginal() throws {
    try open(web: "https://github.com/ada/shop"); try gh(#"case "$*" in *"view github.com/ada/shop"*) echo '{"nameWithOwner":"ada/shop","parent":{"name":"shop","owner":{"login":"grace"}},"defaultBranchRef":{"name":"main"}}';; *"view github.com/grace/shop"*) echo '{"nameWithOwner":"grace/shop","parent":null,"defaultBranchRef":{"name":"trunk"}}';; "pr list"*) echo '[{"url":"https://github.com/grace/shop/pull/3","number":3,"headRepositoryOwner":{"login":"someone"}}]';; "pr create"*) echo 'a pull request for branch "ada:side" already exists:' >&2; echo https://github.com/grace/shop/pull/4 >&2; exit 1;; esac"#)
    _ = try sh("git switch -q -c side"); try put("app.js", "two\n"); let i = try XCTUnwrap(Ship.ask(Ship.look(dir), branch: "side")); XCTAssertEqual(i, .init(repo: "grace/shop", main: "trunk"), "the open one belongs to somebody else"); let d = try go(.init(files: ["app.js"], title: "T", goal: .pull, into: i)); XCTAssertEqual(d.number, 4); XCTAssertTrue(Disk.read(home + "/gh.log")!.contains("--base trunk --head ada:side"))
  }
  func testABranchWithAnOpenPullRequestOnlyGetsThePush() throws {
    try open(web: "https://github.com/ada/shop.git"); try gh(#"case "$1 $2" in "repo view") echo '{"nameWithOwner":"ada/shop","parent":null,"defaultBranchRef":{"name":"main"}}';; "pr list") echo '[{"url":"https://github.com/ada/shop/pull/7","number":7,"headRepositoryOwner":{"login":"Ada"}}]';; *) exit 1;; esac"#)
    _ = try sh("git switch -q -c side"); try put("app.js", "two\n"); let i = Ship.ask(try Ship.look(dir), branch: "side"); XCTAssertEqual(i?.open?.number, 7); XCTAssertEqual(try go(.init(files: ["app.js"], title: "T", goal: .pull, into: i)).number, 7); XCTAssertFalse(Disk.read(home + "/gh.log")!.contains("pr create"))
  }
  func testWithoutGhThePageOfTheServerOpens() throws {
    try open(web: "https://user:pass@github.com/ada/shop.git"); try put("app.js", "two\n"); let p = try Ship.look(dir); XCTAssertEqual(p.remote?.shown, "github.com/ada/shop", "no password is shown"); XCTAssertNil(Ship.ask(p, branch: nil)); let d = try go(.init(files: ["app.js"], title: "Sum & more", body: "a+b", goal: .pull, branch: "sum")); XCTAssertNil(d.pull); XCTAssertEqual(d.page, "https://github.com/ada/shop/compare/main...sum?expand=1&title=Sum%20%26%20more&body=a%2Bb")
    let gl = Ship.Remote(name: "origin", host: "gitlab.com", path: "a/b/c"); XCTAssertEqual(Ship.page(gl, nil, "main", "x", "T", ""), "https://gitlab.com/a/b/c/-/merge_requests/new?merge_request%5Bsource_branch%5D=x&merge_request%5Btarget_branch%5D=main&merge_request%5Btitle%5D=T"); XCTAssertNil(Ship.page(.init(name: "o", host: "git.example.com", path: "a/b"), nil, "main", "x", "T", ""))
    XCTAssertEqual(Ship.link("remote: \nremote: visit https://evil.example/x\nremote:   https://git.example.com/a/b/new?x=1\n", "git.example.com"), "https://git.example.com/a/b/new?x=1"); XCTAssertFalse(Ship.page(.init(name: "o", host: "github.com", path: "a/b"), .init(name: "upstream", host: "github.com", path: "c/b"), "main", "x", "T", String(repeating: "é", count: 5000))!.contains("body")); XCTAssertTrue(Ship.page(.init(name: "o", host: "github.com", path: "a/b"), .init(name: "upstream", host: "github.com", path: "c/b"), "main", "x", "T", "")!.contains("/c/b/compare/main...a:x"))
  }
  func testWhereAServerIs() {
    let r = { (u: String) in Ship.remote("o", u)?.shown }; XCTAssertEqual(r("git@github.com:a/b.git"), "github.com/a/b"); XCTAssertEqual(r("ssh://git@Example.com:2222/a/b.git/"), "example.com/a/b"); XCTAssertEqual(r("https://tok@gitlab.com/a/b/c.git"), "gitlab.com/a/b/c"); XCTAssertNil(r("/tmp/x.git")); XCTAssertNil(r("../x")); XCTAssertNil(r("file:///tmp/x"))
  }

  // ---- the change of an agent ----

  func testAnAgentsChangeGoesOutWithoutYourFolder() throws {
    try open(); _ = try sh("git switch -q -c mine && echo m > mine.js && git add . && git commit -qm mine"); try put("b.js", "half done\n"); _ = try sh("git add b.js"); try put("loose.js", "l\n"); let was = try sh("git status --porcelain; git rev-parse HEAD; git branch --show-current"), hold = try tempFolder()
    let patch = Data("diff --git a/app.js b/app.js\n--- a/app.js\n+++ b/app.js\n@@ -1 +1 @@\n-one\n+two\ndiff --git a/n.js b/n.js\nnew file mode 100644\n--- /dev/null\n+++ b/n.js\n@@ -0,0 +1 @@\n+n\n".utf8), p = try Ship.look(dir), g = try XCTUnwrap(Ship.ground(p, patch: patch)); XCTAssertTrue(g.main); try hook("pre-commit", "pwd > \(home)/where")
    let d = try go(.init(title: "Two", goal: .push, branch: "two", patch: (patch, g.ref, hold + "/c-ship", hold))); XCTAssertEqual(d.branch, "two"); XCTAssertEqual(try sh("git status --porcelain; git rev-parse HEAD; git branch --show-current"), was); XCTAssertEqual(try sh("git --git-dir='\(far)' log --format=%s two"), "Two\nfirst", "your own commit does not go along")
    XCTAssertEqual(try sh("git show --format= --name-only two"), "app.js\nn.js"); XCTAssertFalse(Disk.exists(hold + "/c-ship")); XCTAssertEqual(try sh("git worktree list | wc -l").trimmingCharacters(in: .whitespaces), "1"); XCTAssertTrue(Disk.read(home + "/where")!.contains("c-ship"), "your hooks look at the copy")
  }
  func testAChangeOnTopOfEditsCannotGoAlone() throws {
    try open(); let on = { (a: String) in Data("diff --git a/app.js b/app.js\n--- a/app.js\n+++ b/app.js\n@@ -1 +1 @@\n-\(a)\n+two\n".utf8) }; XCTAssertNil(Ship.ground(try Ship.look(dir), patch: on("edited"))); _ = try sh("echo edited > app.js && git commit -qam e"); XCTAssertEqual(Ship.ground(try Ship.look(dir), patch: on("edited"))?.main, false, "it needs your commit"); XCTAssertEqual(Ship.ground(try Ship.look(dir), patch: on("one"))?.main, true)
    try hook("pre-commit", "exit 1"); let hold = try tempFolder(); XCTAssertThrowsError(try go(.init(title: "x", goal: .push, branch: "x", patch: (on("edited"), "HEAD", hold + "/c-ship", hold)))); XCTAssertEqual(try sh("git branch"), "* main"); XCTAssertFalse(Disk.exists(hold + "/c-ship"))
    // A branch of yours that came in between is never removed.
    let t = Trip(try Ship.look(dir)); _ = try sh("git branch x"); XCTAssertThrowsError(try go(.init(title: "x", goal: .push, branch: "x", patch: (on("edited"), "HEAD", hold + "/c-ship", hold)), t)); XCTAssertTrue(try sh("git branch").contains("x"))
  }

  // ---- words and keys ----

  func testBranchNames() {
    let n = { Ship.name($0, taken: ["fix-it", "a/b", "Loud"]) }; XCTAssertEqual(n("Fix it"), "fix-it-2"); XCTAssertEqual(n("Don't crash on an empty café cart!"), "dont-crash-on-an-empty-cafe-cart"); XCTAssertEqual(n("日本"), "changes"); XCTAssertEqual(n("a"), "a-2", "a folder of branches has that name"); XCTAssertEqual(n("loud"), "loud-2"); XCTAssertLessThanOrEqual(n(String(repeating: "word ", count: 30)).count, 40)
    XCTAssertTrue(Ship.fine("a/b-c")); for b in ["", "-x", "a..b", "a b", "a.lock"] { XCTAssertFalse(Ship.fine(b), b) }
  }
  func testWordsOutOfWhatAnAgentSaid() {
    var c = Card(id: "abc", project: "/Users/ada/shop", kind: .fix, request: "Fix this error", items: [], model: .init(tool: "t", id: "claude-x", name: "Claude X"), requested: "x", createdAt: 0)
    c.summary = "I fixed the crash in **greet()**. It read `/Users/ada/shop/src/a.js` before it was there.\n\nSee /x/worktrees/abc/app.js."; c.proof = Proof(state: .fixed, command: "node app.js", folder: "", seen: .init(exitCode: 1, title: "T"), before: .init(exitCode: 1), after: .init(exitCode: 0)); c.checks.status = .passed; c.checks.command = "npm test"
    let w = Ship.words(c); XCTAssertEqual(w.title, "Fixed the crash in greet()"); XCTAssertEqual(w.body, "It read `src/a.js` before it was there.\n\nSee app.js.\n\n`node app.js` failed before this change (exit 1) and passes after it (exit 0).\n`npm test` passes."); XCTAssertFalse((w.title + w.body).contains("Claude"))
    c.proof?.state = .partly; c.checks.status = .failed; XCTAssertFalse(Ship.words(c).body.contains("passes")); c.summary = nil; XCTAssertEqual(Ship.words(c).title, "Fix this error"); c.summary = String(repeating: "long ", count: 40); XCTAssertLessThanOrEqual(Ship.words(c).title.count, 72)
  }
  func testKeysAreSeenBeforeTheyLeave() throws {
    try open(["app.js": "a\nb\nc\n", "old.js": "const k = 'ghp_\(String(repeating: "a1", count: 14))'\n"]); try put("app.js", "a\nconst t = 'sk-ant-\(String(repeating: "x9", count: 14))'\nc\nconst password = getPassword()\n"); try put("new.env.txt", "ok\npostgres://ada:hunter22@db.shop.com/x\npostgres://ada:hunter22@localhost/x\n"); try put("old.js", "\n"); try put(".env", "X=1\n")
    let f = try Ship.look(dir).files; XCTAssertEqual(f.first { $0.path == ".env" }?.flag, .secret); XCTAssertEqual(Set(Ship.keys(dir, f)), ["app.js, line 2", "new.env.txt, line 2"]); XCTAssertEqual(Ship.keys(dir, f.filter { $0.path == "old.js" }), [], "a key that goes away is fine")
  }
}
