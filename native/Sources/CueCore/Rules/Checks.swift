import Foundation

public enum Checks {
  static func scripts(_ d: String) -> [String: String] { (Disk.json(d + "/package.json")?["scripts"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String } }
  private static func manager(_ d: String) -> String { let h = { Disk.has(d + "/" + $0) }; return h("pnpm-lock.yaml") ? "pnpm" : h("yarn.lock") ? "yarn" : h("bun.lockb") || h("bun.lock") ? "bun" : "npm" }
  private static let noTest = Rx("no test specified"), pyTool = Rx(#"\[tool\.pytest"#), pyIni = Rx(#"\[(tool:)?pytest\]"#), makeTest = Rx(#"^test\s*:"#, .anchorsMatchLines), makeCheck = Rx(#"^check\s*:"#, .anchorsMatchLines)
  /// The project's own check command.
  public static func detect(_ d: String) -> String? {
    let s = scripts(d), pm = manager(d), read = { Disk.read(d + "/" + $0) ?? "" }
    if let t = s["test"], !noTest.test(t) { return pm == "bun" ? "bun run test" : "\(pm) test" }
    if Disk.has(d + "/pytest.ini") || Disk.has(d + "/conftest.py") || pyTool.test(read("pyproject.toml")) || pyIni.test(read("setup.cfg") + read("tox.ini")) { return "pytest" }
    if Disk.has(d + "/Cargo.toml") { return "cargo test" }; let mk = read("Makefile"); if makeTest.test(mk) { return "make test" }
    if let k = ["check", "typecheck", "lint", "build"].first(where: { s[$0] != nil }) { return "\(pm) run \(k)" }
    return makeCheck.test(mk) ? "make check" : nil
  }
  private static let testRx = Rx(#"(^|/)(test_[^/]+|[^/]+_test)\.py$|\.(test|spec)\.[cm]?[jt]sx?$|(^|/)(__tests__|tests?)/[^/]+\.[cm]?[jt]sx?$"#), jsRx = Rx(#"\.[cm]?[jt]sx?$"#), plainName = Rx(#"^[\w./@-]+$"#)
  public static func isTest(_ f: String) -> Bool { testRx.test(f) }

  /// Follows relative imports to find the JS tests that reach a changed file.
  static func related(_ d: String, _ changed: [String]) throws -> [String] {
    let files = Set(try Git.zlist(d, ["ls-files", "-z", "--cached", "--others", "--exclude-standard"])).filter { jsRx.test($0) && Disk.has(d + "/" + $0) }; if files.count > 5000 { return [] }
    var users: [String: [String]] = [:]; for f in files { for i in Rerun.imports(Disk.read(d + "/" + f) ?? "") { if let hit = Rerun.jsFile(d + "/" + f, i).flatMap({ Disk.relative($0, to: d) }), files.contains(hit) { users[hit, default: []].append(f) } } }
    var seen = Set(changed), todo = changed; while let f = todo.popLast() { for u in users[f] ?? [] where seen.insert(u).inserted { todo.append(u) } }
    return seen.filter { files.contains($0) && isTest($0) }.sorted()
  }
  private static let plainCmd = Rx("^(npm|pnpm|yarn) (run )?test$|^bun run test$"), nodeTest = Rx(#"^node --test( [\w./*"'-]+)?$"#)
  /// Narrows a plain JS test script to the tests that touch the change. Anything unusual runs in full.
  public static func narrow(_ d: String, _ cmd: String, _ changed: [String]) throws -> String? {
    guard plainCmd.test(cmd), changed.allSatisfy(jsRx.test) else { return nil }; let s = (scripts(d)["test"] ?? "").trimmingCharacters(in: .whitespaces)
    guard let run = nodeTest.test(s) ? "node --test" : s == "vitest" || s == "vitest run" ? "npx --no-install vitest run" : s == "jest" ? "npx --no-install jest" : nil else { return nil }
    let t = try related(d, changed); return t.isEmpty ? nil : run + " " + t.map { plainName.test($0) ? $0 : "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
  }
  /// The project's virtual environment, when it has one, so Python checks use the right packages.
  public static func environment(_ env: [String: String], project: String) -> [String: String] { for v in [".venv", "venv"] where Disk.exists("\(project)/\(v)/bin/python") { var e = env; e["VIRTUAL_ENV"] = project + "/" + v; e["PATH"] = "\(project)/\(v)/bin:" + (env["PATH"] ?? ""); return e }; return env }
  public static func needsModules(_ d: String) -> Bool { let p = Disk.json(d + "/package.json"); return ["dependencies", "devDependencies"].contains { !((p?[$0] as? [String: Any]) ?? [:]).isEmpty } }

  private static let old = Rx(#"^--- a/(.+)$"#, .anchorsMatchLines), new = Rx(#"^\+\+\+ b/(.+)$"#, .anchorsMatchLines), head = Rx(#" b/(.+)$"#, .anchorsMatchLines), gone = Rx("^deleted file mode", .anchorsMatchLines)
  private static let cases = Rx(#"^.\s*(?:(?:it|test)(?:\.\w+)*\s*\(|(?:async )?def test_)"#), skip = Rx(#"\b(?:it|test|describe|suite)\.(?:skip|todo)\b|\bx(?:it|describe|test)\s*\(|pytest\.(?:mark\.)?(?:skip|xfail)|@unittest\.skip|\bskip:\s*true"#), only = Rx(#"\b(?:it|test|describe)\.only\b"#), asserts = Rx(#"\bexpect\s*\(|\bassert"#)
  /// Points out deleted, skipped or weakened tests in a diff.
  public static func weakened(_ diff: String) -> [String] {
    var out: [String] = []
    for part in ("\n" + diff).components(separatedBy: "\ndiff --git ").dropFirst() {
      let name = old.match(part)?[1] ?? new.match(part)?[1] ?? head.match(part)?[1] ?? ""; guard isTest(name) else { continue }
      if gone.test(part) { out.append("Deleted test file \(name)"); continue }
      let lines = part.components(separatedBy: "\n"), add = lines.filter { $0.hasPrefix("+") && !$0.hasPrefix("+++") }, del = lines.filter { $0.hasPrefix("-") && !$0.hasPrefix("---") }, n = { (l: [String], r: Rx) in l.filter(r.test).count }
      let lost = n(del, cases) - n(add, cases); if lost > 0 { out.append("Removed \(lost) test\(lost > 1 ? "s" : "") in \(name)") }
      if n(add, skip) > n(del, skip) { out.append("Skipped tests in \(name)") }; if n(add, only) > n(del, only) { out.append("Limited the run with .only in \(name)") }; if n(del, asserts) > n(add, asserts) { out.append("Fewer assertions in \(name)") }
    }
    return out
  }
}
