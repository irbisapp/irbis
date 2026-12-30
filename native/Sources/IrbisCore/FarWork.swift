import Foundation

/// Agents on a server. Their folder, their copy and their git are there, written as ssh://name/path, and only their messages come here.
/// Nothing connects by itself: everything goes over the connection you opened, and says so when that is gone. Everything blocks.
extension Remote {
  /// The server and the folder on it, or nil for a folder on this Mac.
  static func split(_ p: String) -> (server: String, path: String)? { guard p.hasPrefix("ssh://"), let s = p.dropFirst(6).firstIndex(of: "/") else { return nil }; return (String(p[p.index(p.startIndex, offsetBy: 6)..<s]), String(p[s...])) }
  /// The path as the machine it is on knows it.
  static func plain(_ p: String) -> String { split(p)?.path ?? p }
  /// The server of a project there.
  public static func server(_ project: String) -> String? { split(project)?.server }

  /// The room of a project: itself, or its server.
  public static func home(_ project: String) -> String { server(project).map(room) ?? project }

  struct Lost: Error, CustomStringConvertible { let server: String; var description: String { "There is no connection to \(server) right now. Open a terminal there, then try again." } }
  static func gone(_ n: String) -> Lost { Lost(server: n) }
  static func open(_ n: String) -> Bool { (try? ssh(n, ["-O", "check"], timeout: 10))?.code == 0 }
  /// Runs a short script and gives back what it wrote, what went wrong, and how it ended. Whatever start files print is left out.
  static func run(_ n: String, _ script: String, input: Data = Data(), timeout: TimeInterval = 120) throws -> Exec {
    guard open(n) else { throw gone(n) }; let m = "irbis-" + UUID().uuidString, all = "export GIT_TERMINAL_PROMPT=0 GIT_OPTIONAL_LOCKS=0 LC_ALL=C; unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_EXTERNAL_DIFF GIT_CONFIG_COUNT; printf '\\0%s\\0' \(m)\n(\n\(script)\n)\nc=$?; printf '\\0%s\\0%s' \(m) $c"
    var r = try ssh(n, [], ["exec /bin/sh -c " + quoted(all)], input: input, timeout: timeout); let k = Data("\0\(m)\0".utf8)
    guard let a = r.out.range(of: k), let z = r.out.range(of: k, options: .backwards), z.lowerBound >= a.upperBound, let c = Int32(String(decoding: r.out[z.upperBound...], as: UTF8.self)) else { guard open(n) else { throw gone(n) }; throw Problem("\(n) did not answer." + (r.err.split(separator: "\n").last.map { " \($0.prefix(160))" } ?? "")) }
    r.out = r.out.subdata(in: a.upperBound..<z.lowerBound); r.code = c; return r
  }
  static func must(_ n: String, _ script: String, input: Data = Data(), timeout: TimeInterval = 120) throws -> Data { let r = try run(n, script, input: input, timeout: timeout); guard r.code == 0 else { throw Problem(r.err.split(separator: "\n").last.map { String($0.prefix(300)) } ?? "Something went wrong on \(n).") }; return r.out }
  /// Git there, as `Git.raw` does it here. Paths that name the server lose that part.
  static func git(_ n: String, _ dir: String, _ args: [String], env: [String: String], input: Data) throws -> Exec {
    let e = env.sorted { $0.key < $1.key }.map { "export \($0.key)=\(quoted(plain($0.value)))\n" }.joined(); return try run(n, "cd -- \(quoted(dir)) || exit 128\n" + e + "exec git " + args.map { quoted(plain($0)) }.joined(separator: " "), input: input)
  }
  /// Git there the way you would use it: your settings, hooks, name and key on that server. Nothing may ask, because there is nobody to answer.
  static func yours(_ n: String, _ dir: String, _ args: [String], input: Data, limit: TimeInterval) throws -> Exec {
    try run(n, "cd -- \(quoted(dir)) || exit 128\nunset LC_ALL; export LC_MESSAGES=C GIT_EDITOR=true; unset GIT_OPTIONAL_LOCKS\nP=$(\"${SHELL:-/bin/sh}\" -lc 'printf \"IRBIS_PATH=%s\\n\" \"$PATH\"' </dev/null 2>/dev/null | sed -n 's/^IRBIS_PATH=//p' | tail -n 1); PATH=\"${P:-$PATH}\"\n[ -n \"$GIT_SSH_COMMAND$GIT_SSH$(git config core.sshCommand)\" ] || export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=20'\nexec git " + args.map { quoted(plain($0)) }.joined(separator: " "), input: input, timeout: limit)
  }
  /// Where a folder or a file there really is, or nil. What does not exist yet counts by the folder it would be in.
  static func real(_ n: String, _ p: String) throws -> String? {
    let r = try run(n, "p=\(quoted(p)); r=; while [ ! -e \"$p\" ] && [ ! -L \"$p\" ] && [ -n \"$p\" ]; do r=\"/${p##*/}$r\"; p=${p%/*}; done; q=$(readlink -f -- \"${p:-/}\") && [ -n \"$q\" ] && printf '%s%s' \"$q\" \"$r\"", timeout: 30); let s = String(decoding: r.out, as: UTF8.self); return r.code == 0 && s.hasPrefix("/") ? s : nil
  }
  /// The sizes of a few files, in bytes.
  static func size(_ n: String, _ dir: String, _ f: String) -> Int { (try? must(n, "cd -- \(quoted(dir)) && wc -c < \(quoted("./" + f))")).flatMap { Int(String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0 }
  /// Puts a short text next to a temporary index there.
  static func put(_ n: String, _ d: Data, _ file: String) throws { _ = try must(n, "umask 077; cat > \(quoted(file))", input: d) }
  /// New files as a change, so that their lines can be read the way changed lines are. Large ones and links are left out.
  static func fresh(_ n: String, _ root: String, _ files: [String]) throws -> Data { files.isEmpty ? Data() : try must(n, "cd -- \(quoted(root)) || exit 1; xargs -0 sh -c 'find \"$@\" -maxdepth 0 -type f -size -2048k -print0' sh | xargs -0 -n 1 sh -c '[ -z \"$1\" ] || git -c core.quotePath=false diff --no-index --no-ext-diff --no-color -U0 -- /dev/null \"${1#./}\"; true' sh; true", input: Git.joined(files.map { "./" + $0 })) }
  static func has(_ p: (server: String, path: String)) -> Bool { (try? run(p.server, "test -e \(quoted(p.path))", timeout: 30))?.code == 0 }

  // ---- places there ----

  private static var homes: [String: String] = [:]; private static let one = NSLock()
  /// Where the copies of agents are, for you alone. Made when the first agent starts.
  static func work(_ n: String) throws -> String {
    one.lock(); let h = homes[n]; one.unlock(); if let h { return h }
    let p = String(decoding: try must(n, "umask 077; mkdir -p \"$HOME/.nokto/work\" && cd \"$HOME/.nokto/work\" && printf %s \"$(pwd -P)\""), as: UTF8.self); guard p.hasPrefix("/"), p.hasSuffix("/.nokto/work") else { throw Problem("Irbis could not make a folder on \(n).") }
    let d = room(n) + p; one.lock(); homes[n] = d; one.unlock(); return d
  }
  static func scratch(_ n: String) throws -> String { let p = String(decoding: try must(n, "umask 077; mktemp -d \"${TMPDIR:-/tmp}/irbis-index.XXXXXX\""), as: UTF8.self).trimmingCharacters(in: .newlines); guard p.contains("/irbis-index.") else { throw Problem("Irbis could not make a folder on \(n).") }; return p }
  static func unscratch(_ n: String, _ p: String) { if p.contains("/irbis-index."), !p.contains("..") { _ = try? run(n, "rm -rf -- \(quoted(p))") } }
  static func repo(_ n: String, _ folder: String) throws -> RepoInfo? { guard open(n) else { throw gone(n) }; var g = try survey(n, folder, []).git; if let r = g?.root { g!.root = room(n) + r }; return g }
  /// Those of these files that are larger than Irbis copies.
  static func large(_ n: String, _ dir: String, _ files: [String], over: Int) throws -> Set<String> {
    guard !files.isEmpty else { return [] }; return Set(Git.list(try must(n, "cd -- \(quoted(dir)) && xargs -0 sh -c 'find \"$@\" -maxdepth 0 -type f -size +\(over / 1024)k -print0' sh 2>/dev/null; true", input: Git.joined(files.map { "./" + $0 }))).map { String($0.dropFirst(2)) })
  }
  static func remove(_ n: String, _ root: String, _ dir: String) throws { _ = try must(n, "cd -- \(quoted(root)) 2>/dev/null && git worktree remove --force --force \(quoted(dir)) >/dev/null 2>&1; rm -rf -- \(quoted(dir)); cd -- \(quoted(root)) 2>/dev/null && git worktree prune >/dev/null 2>&1; [ ! -e \(quoted(dir)) ]") }
  /// Dependencies come along when the disk can share them, or when they are not too many. Says when they did not.
  static func modules(_ n: String, from: String, to: String) throws -> Bool {
    String(decoding: try must(n, "cd -- \(quoted(from)) || exit 1; ok=1; for d in node_modules */node_modules */*/node_modules; do [ -d \"$d\" ] && [ ! -L \"$d\" ] || continue; case $d in node_modules/*|*/node_modules/*) continue;; esac; t=\(quoted(to))/$d; [ -e \"$t\" ] && continue; [ -d \"${t%/*}\" ] || continue; cp -a --reflink=always \"$d\" \"$t\" 2>/dev/null && continue; rm -rf -- \"$t\"; k=$(du -sk \"$d\" 2>/dev/null | cut -f1); if [ \"${k:-9999999}\" -lt 800000 ]; then cp -R -p \"$d\" \"$t\" 2>/dev/null || { rm -rf -- \"$t\"; ok=0; }; else ok=0; fi; done; echo $ok", timeout: 600), as: UTF8.self).contains("1")
  }
  /// The project's own check, found the same way as here, from a copy of the few files that name it.
  static func check(_ n: String, _ dir: String) throws -> (command: String, ready: Bool)? {
    let names = ["package.json", "pnpm-lock.yaml", "yarn.lock", "bun.lockb", "bun.lock", "package-lock.json", "pytest.ini", "conftest.py", "pyproject.toml", "setup.cfg", "tox.ini", "Cargo.toml", "Makefile"], d = try must(n, "cd -- \(quoted(dir)) || exit 1; for f in \(names.joined(separator: " ")); do [ -f $f ] && { printf '%s\\0' $f; case $f in *lock*) ;; *) head -c 300000 $f | tr -d '\\0';; esac; printf '\\0'; }; done; [ -d node_modules ] && printf 'node_modules\\0\\0'; true")
    let p = d.split(separator: 0, omittingEmptySubsequences: false).map { Data($0) }, t = NSTemporaryDirectory() + "irbis-check-" + UUID().uuidString, fm = FileManager.default; try fm.createDirectory(atPath: t, withIntermediateDirectories: true); defer { try? fm.removeItem(atPath: t) }; var deps = false
    for i in stride(from: 0, to: p.count - 1, by: 2) { let f = String(decoding: p[i], as: UTF8.self); if f == "node_modules" { deps = true } else if names.contains(f) { fm.createFile(atPath: t + "/" + f, contents: p[i + 1]) } }
    return Checks.detect(t).map { ($0, deps || !Checks.needsModules(t) || !["npm", "pnpm", "yarn", "bun", "npx"].contains($0.components(separatedBy: " ")[0])) }
  }
  /// The CLAUDE.md files of a project there.
  static func memory(_ n: String, _ dir: String) -> String { (try? must(n, "cd -- \(quoted(dir)) && for f in CLAUDE.md .claude/CLAUDE.md; do [ -f $f ] && head -c 40000 $f && printf '\\n\\n'; done; true")).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? "" }

  // ---- keep ----

  private static let misses = Rx(#"^error: (?:patch failed: (.+):\d+|(.+): (?:patch does not apply|already exists in (?:working directory|index)|No such file or directory|does not (?:exist|match).*|wrong type|is a directory.*))$"#)
  /// Git looks at the whole change before it writes the first file, and refuses a path outside the project or behind a link.
  static func apply(_ n: String, _ root: String, _ patch: Data, back: Bool) throws -> [String]? {
    let r = try run(n, "cd -- \(quoted(root)) || exit 128; f=$(mktemp \"${TMPDIR:-/tmp}/irbis-patch.XXXXXX\") || exit 128; trap 'rm -f \"$f\"' EXIT; cat > \"$f\"; [ $(($(wc -c < \"$f\"))) -eq \(patch.count) ] || { echo 'The change did not arrive whole.' >&2; exit 128; }; a='-c core.hooksPath=/dev/null -c core.quotePath=false apply --binary --whitespace=nowarn\(back ? " -R" : "")'; git $a --check \"$f\" && git $a \"$f\"", input: patch, timeout: 180)
    if r.code == 0 { return nil }; var c: [String] = []; for l in r.err.split(separator: "\n") { if let m = misses.match(String(l)), let p = m[1] ?? m[2], !c.contains(p) { c.append(p) } }; guard !c.isEmpty else { throw Problem(r.err.split(separator: "\n").last.map { String($0.prefix(300)) } ?? "The change could not be kept.") }; return c
  }

  // ---- programs ----

  static func kill(_ n: String, owner: String) {
    let k = "l() { if [ -r /proc/self/environ ]; then for p in /proc/[0-9]*; do tr '\\0' '\\n' < $p/environ 2>/dev/null | grep -qE '^(IRBIS|NOKTO)_OWNER='\(quoted(owner)) && echo ${p#/proc/}; done; else ps -xEww -o pid=,command= 2>/dev/null | grep -E ' (IRBIS|NOKTO)_OWNER='\(quoted(owner)) | grep -v grep | sed 's/^ *//;s/ .*//'; fi; }"
    _ = try? run(n, k + "\np=$(l); [ -n \"$p\" ] && kill $p 2>/dev/null; i=0; while [ -n \"$(l)\" ] && [ $i -lt 5 ]; do sleep 1; i=$((i+1)); [ $i -ge 2 ] && kill -9 $(l) 2>/dev/null; done; true", timeout: 25)
  }
  /// What starts there: your own way to find programs, the folder, and only the variables Irbis means to set. The script removes itself.
  static func launch(_ n: String, _ words: [String], cwd: String, env: [String: String], owner: String, newer: Int? = nil) throws -> [String] {
    guard let s = LoginEnv.which("ssh"), fine(n) else { throw Problem("ssh was not found.") }; guard open(n) else { throw gone(n) }
    let name = "run-" + UUID().uuidString.lowercased(), script = """
    rm -f -- "$0"; cd -- \(quoted(plain(cwd))) || exit 1
    P=$("${SHELL:-/bin/sh}" -lc 'printf "IRBIS_PATH=%s\\n" "$PATH"' </dev/null 2>/dev/null | sed -n 's/^IRBIS_PATH=//p' | tail -n 1)
    PATH="${P:-$PATH}:$HOME/.local/bin:$HOME/.claude/local:$HOME/.npm-global/bin:$HOME/.bun/bin:/usr/local/bin:/opt/homebrew/bin"
    for d in "$HOME"/.nvm/versions/node/*/bin; do [ -x "$d/\((words[0] as NSString).lastPathComponent)" ] && PATH="$d:$PATH"; done
    export PATH IRBIS_OWNER=\(quoted(owner))
    \(env.sorted { $0.key < $1.key }.map { "export \($0.key)=\(quoted($0.value))" }.joined(separator: "\n"))
    command -v \(quoted(words[0])) >/dev/null 2>&1 || { echo "Irbis: not installed" >&2; exit 127; }
    \(newer.map { "v=$(\(quoted(words[0])) --version 2>/dev/null | grep -oE '[0-9]+[.][0-9]+' | head -n 1); [ \"${v%%.*}\" -ge \($0) ] 2>/dev/null || { echo \"Irbis: too old\" >&2; exit 126; }" } ?? "")
    exec \(words.map(quoted).joined(separator: " "))
    """
    _ = try must(n, "umask 077; mkdir -p \"$HOME/.nokto\" && cat > \"$HOME/.nokto/\(name)\"", input: Data(script.utf8))
    return [s, "-o", "BatchMode=yes", "-o", "ControlPath=/tmp/nokto-ssh-\(getuid())/%C", target(n), "exec /bin/sh \"$HOME/.nokto/\(name)\""]
  }
}
extension Tracked {
  /// The same program here or on a server. There it is found the way your own shell finds it.
  static func at(_ o: RunOptions, _ words: [String], env: [String: String], newer: Int? = nil, out: @escaping (Data) -> Void, err: @escaping (Data) -> Void, exit: @escaping (Int32) -> Void) throws -> Tracked {
    guard let n = o.far else { return try Tracked(words[0], Array(words.dropFirst()), cwd: o.cwd, env: env, owner: o.owner, out: out, err: err, exit: exit) }
    // What a lost connection left behind would write into the same copy.
    Remote.kill(n, owner: o.owner + ":"); let w = try Remote.launch(n, words, cwd: o.cwd, env: env, owner: o.owner + ":far", newer: newer), t = try Tracked(w[0], Array(w.dropFirst()), cwd: NSHomeDirectory(), env: ShellEnv.make(LoginEnv.get()), owner: o.owner, out: out, err: err, exit: exit)
    t.after = { Remote.kill(n, owner: o.owner + ":") }; return t
  }
}
extension Failure {
  /// A server has two more ways to fail.
  static func far(_ server: String?, _ text: String, _ tool: String, _ code: Int32?) -> Failure {
    if let n = server, code == 127, text.contains("Irbis: not installed") { return Failure(kind: .auth, message: "\(tool) is not installed on \(n). Install it there in a terminal and sign in, then retry.") }
    if let n = server, code == 126, text.contains("Irbis: too old") { return Failure(kind: .crash, message: "\(tool) on \(n) is too old for Irbis. Update it there, then retry.") }
    if let n = server, code == 255 { return Failure(kind: .interrupted, message: "The connection to \(n) was lost. Its files are safe there. Resume when you are connected again.") }; return explain(text, tool, code)
  }
}
