import Foundation

/// Decides what an agent's command request means before you ever see it.
public struct Verdict: Equatable {
  public var blocked: Bool, reason: String? = nil, risk: String? = nil
  public var canAlwaysAllow: Bool { !blocked && risk == nil }
}
public enum Policy {
  /// Splits shell text into simple commands. Quoted text stays together. $(...), backticks and `sh -c` are opened up.
  public static func commands(_ cmd: String) -> [[String]] {
    let c = Array(cmd.unicodeScalars); func text(_ a: Int, _ b: Int) -> String { var s = String.UnicodeScalarView(); if a < b { s.append(contentsOf: c[a..<b]) }; return String(s) }
    var out: [[String]] = [], words: [String] = [], cur = String.UnicodeScalarView(), has = false, q: Unicode.Scalar?, nested: [String] = [], i = 0
    func word() { if has { words.append(String(cur)) }; cur = .init(); has = false }
    func end() { word(); if !words.isEmpty { out.append(words) }; words = [] }
    while i < c.count {
      let x = c[i], next = i + 1 < c.count ? c[i + 1] : nil
      if q != "'", x == "`" || (x == "$" && next == "(") {
        var j: Int
        if x == "`" { j = c[(i + 1)...].firstIndex(of: "`") ?? c.count; nested.append(text(i + 1, j)) } else { var d = 1; j = i + 2; while j < c.count, d > 0 { if c[j] == "(" { d += 1 } else if c[j] == ")" { d -= 1 }; j += 1 }; if d == 0 { j -= 1 }; nested.append(text(i + 2, j)) }
        cur.append("$"); has = true; i = j + 1; continue
      }
      if let open = q { if x == open { q = nil } else if x == "\\", open == "\"" { i += 1; if i < c.count { cur.append(c[i]) } } else { cur.append(x) }; i += 1; continue }
      if x == "\"" || x == "'" { q = x; has = true } else if x == "\\" { if next != "\n" { if let next { cur.append(next) }; has = true }; i += 1 }
      else if ";&|\n(){}".unicodeScalars.contains(x) { end() } else if x.properties.isWhitespace { word() } else { cur.append(x); has = true }
      i += 1
    }
    end(); for n in nested { out += commands(n) }
    var more: [[String]] = []
    for w in out {
      let s = strip(w); guard let f = s.first else { continue }; let b = base(f)
      if f == "eval" { more += commands(s.dropFirst().joined(separator: " ")) } else if shell.test(b), let k = s.indices.dropFirst().first(where: { dashC.test(s[$0]) }), k + 1 < s.count { more += commands(s[k + 1]) }
      if b == "xargs", let n = s.indices.dropFirst().first(where: { !s[$0].hasPrefix("-") }) { more.append(Array(s[n...])) }
      if b == "find", let n = s.firstIndex(where: { ["-exec", "-execdir", "-ok"].contains($0) }) { more.append(Array(s[(n + 1)...])) }
    }
    return out + more
  }
  private static let shell = Rx("^(ba|z|da|k)?sh$"), dashC = Rx(#"^-\w*c\w*$"#), assign = Rx(#"^[A-Za-z_]\w*="#), wrap: Set = ["env", "sudo", "command", "builtin", "exec", "time", "nohup", "nice", "caffeinate", "then", "do", "else", "!"]
  static func base(_ s: String) -> String { s.components(separatedBy: "/").last ?? "" }
  /// Drops leading VAR=x, env, sudo, time and similar.
  static func strip(_ w: [String]) -> [String] {
    var i = 0
    while i < w.count { if assign.test(w[i]) { i += 1; continue }; if wrap.contains(base(w[i])) { i += 1; while i < w.count, w[i].hasPrefix("-") { i += 1 }; continue }; return Array(w[i...]) }
    return []
  }
  private static let takes: Set = ["-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"]
  private static func gitSub(_ w: [String]) -> [String] { var i = 1; while i < w.count, w[i].hasPrefix("-") { i += takes.contains(w[i]) ? 2 : 1 }; return i < w.count ? Array(w[i...]) : [] }
  private static let install: [(Rx, Rx?)] = [
    (Rx("^(npm|pnpm|yarn|bun)$"), Rx("^(i|install|add|ci|update|upgrade|up|dlx|create|init|link|exec|x)$")), (Rx("^(npx|bunx|pnpx|uvx|pipx)$"), nil), (Rx(#"^pip3?(\.\d+)?$"#), Rx("^(install|download)$")), (Rx("^uv$"), Rx("^(add|sync|pip|tool|run|lock)$")),
    (Rx("^(poetry|pdm|pipenv|conda|mamba)$"), Rx("^(install|add|update|create|sync|lock)$")), (Rx("^(brew|port|apt|apt-get|gem|bundle|composer|pod|mas)$"), Rx("^(install|update|upgrade|add|require|tap|reinstall)$")), (Rx("^cargo$"), Rx("^(install|add|update|fetch|publish)$")), (Rx("^go$"), Rx("^(get|install|mod)$")), (Rx("^deno$"), Rx("^(install|add)$")),
  ]
  private static let network = Rx("^(curl|wget|ssh|scp|sftp|rsync|ftp|nc|ncat|telnet|gh|glab|aws|gcloud|az|vercel|netlify|fly|flyctl|heroku|kubectl|docker|terraform|supabase|firebase|wrangler)$")
  private static let remote: Set = ["fetch", "pull", "clone", "remote", "ls-remote", "submodule"], real: Set = ["stash", "branch", "tag", "update-ref", "reflog", "gc", "prune", "worktree", "config", "symbolic-ref", "filter-branch", "replace", "notes"]
  private static let deletes: Set = ["rm", "rmdir", "unlink", "shred", "trash", "mv"], mac: Set = ["sudo", "su", "doas", "osascript", "launchctl", "defaults", "killall", "pkill", "kill", "chown", "diskutil"]
  private static let sudo = Rx(#"(^|\s)sudo\s"#), writes = Rx(#">{1,2}\s*["']?(/(?!dev/null)|~|\$HOME|\.\./)"#), bareManagers: Set = ["yarn", "bun", "pnpm"]

  public static func judge(_ command: String, worktree: String) -> Verdict {
    var risks: [String] = []; func add(_ r: String) { if !risks.contains(r) { risks.append(r) } }
    for w in commands(command).map(strip) where !w.isEmpty {
      let prog = base(w[0]), a = Array(w.dropFirst())
      if prog == "git" {
        let sub = gitSub(w), s = sub.first ?? ""
        if ["push", "send-pack", "http-push"].contains(s) || (s == "subtree" && sub.contains("push")) || (s == "svn" && sub.contains("dcommit")) || (s == "lfs" && sub.contains("push")) { return Verdict(blocked: true, reason: "Irbis never lets an agent run git push.") }
        if w.contains(where: { $0.hasPrefix("alias.") }) { return Verdict(blocked: true, reason: "Git aliases can hide a push, so Irbis blocks them.") }
        if remote.contains(s) { add("Touches a remote") }; if real.contains(s) { add("Changes your real repository, not only the worktree") }
        continue
      }
      if install.contains(where: { p, s in p.test(prog) && (s.map { s in a.contains(where: s.test) } ?? true || (bareManagers.contains(prog) && a.isEmpty)) }) { add("Network install") }
      if prog.hasPrefix("python"), a.count > 1, a[0] == "-m", ["pip", "ensurepip"].contains(a[1]) { add("Network install") }
      if network.test(prog) { add("Uses the network") }
      if deletes.contains(prog), a.contains(where: { !$0.hasPrefix("-") && outside($0, worktree) }) { add("Deletes or moves files outside the worktree") }
      if mac.contains(prog) { add("Affects your whole Mac") }
    }
    if sudo.test(command) { add("Affects your whole Mac") }
    if writes.test(command), !command.contains(">" + worktree), !command.contains("> " + worktree) { add("Writes outside the worktree") }
    return Verdict(blocked: false, risk: risks.isEmpty ? nil : risks.joined(separator: ". "))
  }
  private static func outside(_ p: String, _ w: String) -> Bool { if p.hasPrefix("~") || p.hasPrefix("$") { return true }; if p.hasPrefix("/") { return (p != w && !p.hasPrefix(w + "/")) || p.contains("/../") }; return p.components(separatedBy: "/").contains("..") }
  /// What "Allow for this agent" remembers: the same program and subcommand. Code typed into the command itself is remembered whole.
  public static func allowKey(_ c: String) -> String {
    commands(c).map(strip).filter { !$0.isEmpty && $0[0] != "cd" }.map { w in
      let p = base(w[0]); if p == "git" { return "git " + (gitSub(w).first ?? "") }
      if runsCode.test(p), w.dropFirst().contains(where: inline.test) { return w.joined(separator: " ") }
      return w.prefix(["npm", "pnpm", "yarn", "bun"].contains(p) && w.count > 1 && w[1].hasPrefix("run") ? 3 : 2).joined(separator: " ")
    }.sorted().joined(separator: " && ")
  }
  private static let runsCode = Rx(#"^((ba|z|da|k)?sh|python[\d.]*|node|deno|bun|ruby|perl|php|osascript|awk|gawk)$"#), inline = Rx(#"^(-\w*[cepErR]\w*|--eval|--print|eval)$"#), pathFlag = Rx(#"^-[^=]*="#)
  /// The key to remember, or nil when this must be asked every time: it is risky, or names a place outside the worktree.
  public static func repeatable(_ c: String, worktree: String) -> String? {
    let v = judge(c, worktree: worktree), key = allowKey(c); guard v.canAlwaysAllow, !key.isEmpty else { return nil }
    let out = commands(c).map(strip).contains { $0.dropFirst().contains { w in let p = pathFlag.replace(w, ""); return p != "/dev/null" && outside(p, worktree) } }; return out ? nil : key
  }
  private static let readers: Set = ["ls", "pwd", "cat", "head", "tail", "wc", "grep", "egrep", "fgrep", "cut", "tr", "basename", "dirname", "nl", "stat", "echo", "true"], gitReads: Set = ["status", "log", "diff", "show", "blame", "ls-files", "rev-parse"]
  /// Only looks at files in the worktree. Short on purpose: what is not plainly harmless is asked. With your own setup Claude Code asks about every command, and nobody wants to be asked about `ls`.
  public static func reads(_ c: String, worktree: String) -> Bool {
    guard !c.contains(where: { "$`<>(){}~\\\n\r".contains($0) }), judge(c, worktree: worktree) == Verdict(blocked: false) else { return false }; let all = commands(c); guard !all.isEmpty else { return false }
    return all.allSatisfy { w in
      guard let p = w.first, !w.dropFirst().contains(where: { outside(pathFlag.replace($0, ""), worktree) || Secrets.isSecret(path: $0) }) else { return false }; if p != "git" { return readers.contains(p) }
      // Options before the word can run programs, and so can these after it.
      return w.count > 1 && gitReads.contains(w[1]) && !w.contains { $0.hasPrefix("--output") || $0.hasPrefix("--ext") || $0.hasPrefix("--textconv") || $0.hasPrefix("-O") }
    }
  }
  /// The simple commands of one line, joined by && || ; or |, each as it was written. Nil when the shell would do anything more with the line than run them one by one: expand, redirect to a file, group, or run in the background.
  public static func parts(_ c: String) -> [String]? {
    var out: [String] = [], cur = "", q: Character?, i = c.startIndex; func rest(_ s: String) -> Bool { c[i...].hasPrefix(s) }; func end() -> Bool { let t = cur.trimmingCharacters(in: .whitespaces); cur = ""; if t.isEmpty { return false }; out.append(t); return true }
    while i < c.endIndex {
      let x = c[i]; if x == "$" || x == "`" || x == "\\" || x.isNewline { return nil }
      if let open = q { if x == open { q = nil }; cur.append(x); i = c.index(after: i); continue }
      if x == "'" || x == "\"" { q = x; cur.append(x); i = c.index(after: i); continue }
      // Errors into the same output, or thrown away. The only redirections that write nowhere.
      if let r = ["2>&1", "2>/dev/null"].first(where: rest), cur.last?.isWhitespace == true { let n = c.index(i, offsetBy: r.count); guard n == c.endIndex || c[n].isWhitespace || ";|&".contains(c[n]) else { return nil }; i = n; continue }
      if let j = ["&&", "||", "|", ";"].first(where: rest) { if j == "|", rest("|&") { return nil }; i = c.index(i, offsetBy: j.count); if !end() { return nil }; continue }
      if "<>&(){}[]*?~!#".contains(x) { return nil }; cur.append(x); i = c.index(after: i)
    }
    guard q == nil else { return nil }; if !end(), out.isEmpty || !c.trimmingCharacters(in: .whitespaces).hasSuffix(";") { return nil }; return out
  }
  /// Makes git itself refuse to push, whatever command line gets there.
  public static let noPush = ["GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "url.irbis-push-blocked://.pushInsteadOf", "GIT_CONFIG_VALUE_0": ""]
}
