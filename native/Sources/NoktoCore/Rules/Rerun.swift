import Foundation

enum Disk {
  static func has(_ f: String) -> Bool { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: f, isDirectory: &d) && !d.boolValue }
  static func exists(_ f: String) -> Bool { if let r = Remote.split(f) { return Remote.has(r) }; return FileManager.default.fileExists(atPath: f) }
  static func read(_ f: String, max: Int = 1_000_000) -> String? { guard has(f), let n = (try? FileManager.default.attributesOfItem(atPath: f))?[.size] as? Int, n < max, let d = FileManager.default.contents(atPath: f) else { return nil }; return String(decoding: d, as: UTF8.self) }
  /// Joins and tidies a path without touching the disk.
  static func resolve(_ dir: String, _ p: String) -> String { var o: [Substring] = []; for x in (p.hasPrefix("/") ? p : dir + "/" + p).split(separator: "/") where x != "." { if x == ".." { _ = o.popLast() } else { o.append(x) } }; return "/" + o.joined(separator: "/") }
  static func real(_ p: String) -> String? { guard let r = realpath(p, nil) else { return nil }; defer { free(r) }; return String(cString: r) }
  /// "" when they are the same, nil when `p` is not inside `root`.
  static func relative(_ p: String, to root: String) -> String? { p == root ? "" : p.hasPrefix(root + "/") ? String(p.dropFirst(root.count + 1)) : nil }
  static func json(_ f: String) -> [String: Any]? { read(f).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } }
}

/// Says why running a command again needs a yes first, or nil when it plainly only reads, builds or tests.
/// Anything Nokto does not know is asked about.
public enum Rerun {
  private static let words = Rx(#"(^|[^a-z])(deploy\w*|release\w*|publish\w*|migrat\w*|seed\w*|drop|delet\w*|destroy\w*|reset\w*|truncat\w*|prun\w*|clean\w*|purge\w*|wipe\w*|push\w*|sync\w*|upload\w*|send\w*|import\w*|provision\w*|rollback|restore|prod|production|live|staging|remote)(?![a-z])"#, .caseInsensitive)
  /// Code that talks to a database or another service.
  static let service = Rx(#"\b(?:DROP\s+(?:TABLE|DATABASE)|DELETE\s+FROM|TRUNCATE\s+TABLE|INSERT\s+INTO|UPDATE\s+\w+\s+SET)\b|\bfetch\s*\(|\b(?:axios|requests|httpx|urllib|aiohttp|boto3|paramiko|smtplib|psycopg2?|asyncpg|pymongo|pymysql|sqlalchemy|redis|nodemailer|stripe|mongoose|mongodb|prisma|knex|sequelize|typeorm|drizzle-orm|ioredis|mysql2?|pg|supabase|firebase-admin|twilio|sendgrid)\b|aws-sdk|\bhttps?\.(?:request|get)\s*\("#)
  /// Code that deletes files or starts programs.
  private static let harm = Rx(#"\b(?:unlink|unlinkSync|rmSync|rmdir|rmdirSync|rmtree|removedirs)\s*\(|\bfs(?:p|\.promises)?\.rm\s*\(|\bos\.(?:remove|unlink|system)\b|\bshutil\b|\b(?:subprocess|child_process|sqlite3)\b|node:sqlite"#)
  private static let jsImport = Rx(#"(?:from\s*|import\s*\(?\s*|require\(\s*)['"](\.{1,2}/[^'"]+)['"]"#), pyImport = Rx(#"^\s*(?:from\s+\.*([\w.]*)\s+import|import\s+([\w.]+))"#, .anchorsMatchLines), jsEnd = Rx(#"\.[cm]?jsx?$"#), code = Rx(#"\.[cm]?[jt]sx?$"#), call = Rx(#"\s*\($"#)
  static func jsFile(_ from: String, _ spec: String) -> String? {
    let p = Disk.resolve((from as NSString).deletingLastPathComponent, spec), stem = jsEnd.replace(p, "")
    return ([p] + [".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".mts"].flatMap { [stem + $0, p + "/index" + $0] }).first { Disk.has($0) && code.test($0) }
  }
  static func imports(_ s: String) -> [String] { jsImport.all(s).compactMap { $0[1] } }

  /// Looks through files and what they import from the same project.
  private static func reaches(_ entries: [String], root: String, strict: Bool) -> String? {
    var seen = Set<String>(), todo = entries; let name = { (f: String) in Disk.relative(f, to: root) ?? f }
    while let f = todo.popLast() {
      guard seen.insert(f).inserted else { continue }; if seen.count > (strict ? 200 : 2000) { return "It loads too many files for Nokto to look through" }
      guard let s = Disk.read(f) else { if strict { return "Nokto could not read \(name(f))" }; continue }
      if let h = service.match(s)?[0] ?? (strict ? harm.match(s)?[0] : nil) { return "\(name(f)) uses \(call.replace(h, ""))" }
      if f.hasSuffix(".py") { for m in pyImport.all(s) { let n = (m[1] ?? m[2] ?? "").replacingOccurrences(of: ".", with: "/"); guard !n.isEmpty else { continue }; for d in [(f as NSString).deletingLastPathComponent, root] { if let x = ["\(n).py", "\(n)/__init__.py"].map({ d + "/" + $0 }).first(where: Disk.has) { todo.append(x) } } } }
      else { todo += imports(s).compactMap { jsFile(f, $0) } }
    }
    return nil
  }

  // ---- signs of a real database or service ----

  private static let urlKey = Rx(#"^(?:export\s+)?([A-Z][A-Z0-9_]*(?:DATABASE|DB|POSTGRES|PG|MYSQL|MONGO|REDIS|SUPABASE|KAFKA|AMQP|RABBITMQ|ELASTIC)[A-Z0-9_]*|(?:DATABASE|DB|POSTGRES|PG|MYSQL|MONGO|REDIS|SUPABASE|KAFKA|AMQP|RABBITMQ|ELASTIC)[A-Z0-9_]*|[A-Z][A-Z0-9_]*_(?:API_URL|ENDPOINT))\s*=\s*["']?([^"'\s#]+)"#, .anchorsMatchLines)
  private static let points = Rx(#"(?:URL|URI|HOST|DSN|ENDPOINT|SERVER|CONNECTION\w*)$"#), harmless = Rx(#"^(?:sqlite|file:|:memory:|$)"#), hostRx = Rx(#"^(?:[a-z][\w+.-]*://)?(?:[^@/\s]*@)?([\w.-]+)"#, .caseInsensitive)
  /// "DATABASE_URL points at db.example.com". Only the host is ever shown.
  static func setting(_ key: String, _ value: String) -> String? { guard points.test(key), !harmless.test(value) else { return nil }; let h = hostRx.match(value)?[1] ?? "a server"; return "\(key) points at \(["localhost", "127.0.0.1", "0.0.0.0"].contains(h) ? "a service on this Mac" : h)" }
  private static let config = ["config/database.yml", "ormconfig.json", "knexfile.js", "knexfile.ts", "alembic.ini", "docker-compose.test.yml", "docker-compose.test.yaml"]
  private static let settingsRx = Rx(#"DATABASES\s*=\s*\{[\s\S]{0,400}?ENGINE['"]\s*:\s*['"][\w.]*(postgresql|mysql|oracle)"#)
  private static let compiled = Rx(#"\b(?:sqlx|diesel|tokio_postgres|postgres|rusoto\w*|aws_sdk\w*|reqwest|mongodb|redis|ureq|hyper)::|"(?:database/sql|net/http|github\.com/(?:jackc/pgx|lib/pq|go-redis|redis|aws)[^"]*|go\.mongodb\.org[^"]*|gorm\.io[^"]*)"|\bURLSession\b"#)

  /// Looks at settings, config files, and the tests with everything they import. Reads only, runs nothing.
  static func signs(cwd: String, root: String, env: [String: String], tests: String) -> String? {
    for (k, v) in env.sorted(by: { $0.key < $1.key }) { if urlKey.test("\(k)=\(v)"), let r = setting(k, v) { return "In your shell, \(r)" } }
    for d in Set([cwd, root]) {
      for f in ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).sorted() where f.hasPrefix(".env") && !f.hasSuffix(".example") && !f.hasSuffix(".sample") && !f.hasSuffix(".template") { for m in urlKey.all(Disk.read(d + "/" + f) ?? "") { if let r = setting(m[1]!, m[2]!) { return "In \(f), \(r)" } } }
      if let f = config.first(where: { Disk.has(d + "/" + $0) }) { return "\(f) sets up a database" }
    }
    let listed = (try? Git.zlist(cwd, ["ls-files", "-z", "--cached", "--others", "--exclude-standard"])) ?? [], files = Set(listed).filter { Disk.has(cwd + "/" + $0) }.sorted()
    if let f = files.first(where: { $0.hasSuffix("settings.py") && settingsRx.test(Disk.read(cwd + "/" + $0) ?? "") }) { return "\(f) sets up a database" }
    if tests == "compiled" { return files.filter { $0.hasSuffix(".rs") || $0.hasSuffix(".go") || $0.hasSuffix(".swift") }.prefix(3000).lazy.compactMap { f in compiled.match(Disk.read(cwd + "/" + f) ?? "")?[0].map { "\(f) uses \($0.trimmingCharacters(in: CharacterSet(charactersIn: "\":")))" } }.first }
    let py = tests == "python", mine = files.filter { Checks.isTest($0) || ($0 as NSString).lastPathComponent == "conftest.py" || $0.contains("vitest.config") || $0.contains("jest.config") || $0.contains("setupTests") }.filter { $0.hasSuffix(".py") == py }
    return reaches(mine.map { cwd + "/" + $0 }, root: root, strict: false)
  }

  // ---- the command itself ----

  private static let quiet = Rx(#"^(tsc|vue-tsc|eslint|biome|ruff|mypy|pyright|flake8|pylint|cat|ls|echo|true|false|test|\[|grep|rg|head|tail|wc|sort|uniq|diff|pwd|export|set|sleep|exit)$"#), jsTests: Set = ["jest", "vitest", "mocha", "ava", "tap"], rewrites: Set = ["--fix", "--write", "-w", "-u", "--updateSnapshot", "--update", "-i"], inline: Set = ["-e", "-c", "-p", "--eval", "--print", "-r", "--require", "--import"]
  private static let runner = Rx(#"^(node|python3?(\.\d+)?|tsx|ts-node|bun|deno)$"#), managers: Set = ["npm", "pnpm", "yarn", "bun"]
  private static let unknown = "Nokto does not know what this runs"

  public static func risk(_ command: String, cwd: String, root: String, env: [String: String] = [:], depth: Int = 0) -> String? {
    // With --no-install, npx only runs what the project already has.
    let v = Policy.judge(command.replacingOccurrences(of: "npx --no-install ", with: ""), worktree: root); if v.blocked { return v.reason }; if let r = v.risk { return r }
    if let w = words.match(command)?[2] { return "The command mentions \"\(w)\"" }
    let cmds = Policy.commands(command).map(Policy.strip).filter { !$0.isEmpty }; guard !cmds.isEmpty else { return "Nokto could not read this command" }
    var here = cwd; let look = { (t: String) in signs(cwd: here, root: root, env: env, tests: t) }
    for w in cmds {
      var prog = Policy.base(w[0]), a = Array(w.dropFirst()); if prog == "npx", a.first == "--no-install" { prog = a.count > 1 ? a[1] : ""; a = Array(a.dropFirst(2)) }
      if prog == "cd" { guard a.count == 1, let to = a.first, !"~$-".contains(to.first ?? "-") else { return "It leaves the project folder" }; let t = Disk.resolve(here, to); guard Disk.relative(t, to: root) != nil else { return "It leaves the project folder" }; here = t; continue }
      if managers.contains(prog) {
        let run = a.first == "run" || a.first == "run-script", name = run ? (a.count > 1 ? a[1] : nil) : a.first == "t" ? "test" : a.first; if prog == "bun", !run { return unknown }
        let s = Disk.json(here + "/package.json")?["scripts"] as? [String: String] ?? [:]; guard let name, s[name] != nil, depth <= 4 else { return unknown }
        for k in ["pre" + name, name, "post" + name] { if let c = s[k], let r = risk(c, cwd: here, root: root, env: env, depth: depth + 1) { return r.hasPrefix("The \"") ? r : "The \"\(k)\" script: \(r)" } }
        continue
      }
      if runner.test(prog) {
        if prog == "node", a.contains("--test") { if let r = look("js") { return r }; continue }
        if prog.hasPrefix("python"), a.first == "-m" { let m = a.count > 1 ? a[1] : ""; if ["pytest", "unittest"].contains(m) { if let r = look("python") { return r }; continue }; if ["mypy", "ruff", "py_compile", "compileall"].contains(m) { continue }; return unknown }
        guard !a.contains(where: inline.contains), let f = a.first(where: { !$0.hasPrefix("-") }) else { return "It runs code Nokto has not looked at" }
        let full = Disk.resolve(here, f); guard Disk.has(full) else { return "Nokto could not find \(f)" }; if let r = reaches([full], root: root, strict: true) { return r }; continue
      }
      if jsTests.contains(prog) { if a.contains(where: rewrites.contains) { return "It rewrites files" }; if let r = look("js") { return r }; continue }
      if prog == "pytest" { if let r = look("python") { return r }; continue }
      if ["cargo", "go", "swift"].contains(prog) { guard let s = a.first, ["test", "build", "check", "clippy", "vet"].contains(s) else { return unknown }; if s == "test", let r = look("compiled") { return r }; continue }
      if prog == "make" { guard a.count == 1, ["test", "check", "lint"].contains(a[0]), depth <= 4 else { return "Nokto does not know what this make target does" }; if let r = make(a[0], here, root, env, depth) { return r }; continue }
      if quiet.test(prog) { if a.contains(where: rewrites.contains) { return "It rewrites files" }; continue }
      if prog == "next" || prog == "vite", a.first == "build" { continue }
      return "Nokto does not know what \"\(prog)\" does"
    }
    return nil
  }
  /// Reads the recipe of a make target and judges every line in it.
  private static func make(_ target: String, _ cwd: String, _ root: String, _ env: [String: String], _ depth: Int) -> String? {
    guard let text = ["Makefile", "makefile", "GNUmakefile"].lazy.compactMap({ Disk.read(cwd + "/" + $0) }).first else { return "Nokto could not find a Makefile" }
    let lines = text.replacingOccurrences(of: "\\\n", with: " ").components(separatedBy: "\n"); guard let at = lines.firstIndex(where: { $0.hasPrefix(target) && $0.dropFirst(target.count).trimmingCharacters(in: .whitespaces).hasPrefix(":") }) else { return "Nokto does not know what this make target does" }
    if lines[at].components(separatedBy: ":").dropFirst().joined().split(separator: " ").contains(where: { !$0.hasPrefix("#") }) { return "The make target \"\(target)\" needs other targets first" }
    for l in lines[(at + 1)...] { guard l.hasPrefix("\t") else { if l.isEmpty || l.hasPrefix("#") { continue }; break }; let c = String(l.drop { "\t@-+ ".contains($0) }); if c.contains("$(") || c.contains("${") { return "The make target \"\(target)\" uses variables Nokto cannot read" }; if !c.isEmpty, let r = risk(c, cwd: cwd, root: root, env: env, depth: depth + 1) { return "The make target \"\(target)\": \(r)" } }
    return nil
  }
  /// Points a command at the agent's copy when it names the real folder.
  public static func retarget(_ command: String, root: String, worktree: String, home: String) -> String {
    var c = command.replacingOccurrences(of: root, with: worktree)
    if let r = Disk.relative(root, to: home), !r.isEmpty { c = c.replacingOccurrences(of: "~/" + r, with: worktree).replacingOccurrences(of: "$HOME/" + r, with: worktree) }
    return c
  }
}
