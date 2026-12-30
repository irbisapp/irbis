import Foundation

/// The files and changes of a folder on a server, read over the connection that is open already. It only ever reads: nothing there is written, and nothing is installed. Everything blocks.
extension Remote {
  struct Survey { var root = "", git: RepoInfo?, status: [(code: String, path: String)] = [], ignored: Set<String> = [], lists: [String: [Entry]] = [:], hosted = false }
  /// Inside single quotes nothing means anything to a shell.
  static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
  /// The script goes in as input, so that whatever shell you use there only has to start sh.
  static func sh(_ name: String, _ script: String, timeout: TimeInterval = 20) throws -> Data {
    let mark = "irbis-" + UUID().uuidString, r = try ssh(name, [], ["exec /bin/sh"], input: Data(("M=\(mark)\nexport GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 LC_ALL=C\ng() { git -c core.quotePath=false -c core.fsmonitor=false -c core.hooksPath=/dev/null \"$@\" </dev/null 2>/dev/null; }\nprintf '\\0%s\\0' $M\n" + script + "\nprintf '\\0%s\\0' $M\n").utf8), timeout: timeout)
    // Start files there may print things too, so only what is between the marks counts.
    let m = Data("\0\(mark)\0".utf8); guard let a = r.out.range(of: m), let z = r.out.range(of: m, options: .backwards), z.lowerBound >= a.upperBound else { throw Problem("\(name) did not answer." + (r.err.split(separator: "\n").last.map { " \($0.prefix(160))" } ?? "")) }
    return r.out.subdata(in: a.upperBound..<z.lowerBound)
  }
  /// The repository around `folder`, or the folder alone. `lists` are the folders that are open in the list, from the top of it.
  static func survey(_ name: String, _ folder: String, _ lists: [String]) throws -> Survey {
    let d = try sh(name, """
    cd -- \(quoted(folder)) 2>/dev/null || { printf 'gone\\0'; printf '\\0%s\\0' $M; exit; }
    r=$(g rev-parse --show-toplevel); [ -n "$r" ] && cd -- "$r"; printf 'root\\0%s\\0' "$(pwd -P)"
    if [ -n "$r" ]; then
      G=$(g rev-parse --absolute-git-dir); o=; [ -f "$G/MERGE_HEAD" ] && o=merge; [ -d "$G/rebase-merge" ] || [ -d "$G/rebase-apply" ] && o=rebase; [ -z "$o" ] && [ -f "$G/CHERRY_PICK_HEAD" ] && o=cherry-pick; [ -z "$o" ] && [ -f "$G/REVERT_HEAD" ] && o=revert
      printf 'git\\0%s\\0%s\\0%s\\0' "$(g symbolic-ref -q --short HEAD)" "$(g rev-parse --verify -q HEAD)" "$o"; [ -n "$(g remote)" ] && printf 'hosted\\0'
      printf 'status\\0'; g status --porcelain=v1 -z --untracked-files=normal | head -c 1000000; printf '\\0%s-end\\0' $M
      printf 'ignored\\0'; g ls-files -z --others --ignored --exclude-standard --directory --no-empty-directory | head -c 1000000; printf '\\0%s-end\\0' $M
    fi
    l() { printf 'list\\0%s\\0' "$1"; find "./$1" -maxdepth 1 -type d -print0 2>/dev/null | head -c 500000; printf '\\0%s-end\\0' $M; find "./$1" -maxdepth 1 ! -type d -print0 2>/dev/null | head -c 500000; printf '\\0%s-end\\0' $M; }
    \(lists.map { "l " + quoted($0) }.joined(separator: "\n"))
    """)
    var t = d.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }[...], s = Survey(), g: (branch: String, head: String, op: String)?
    func next() -> String { t.popFirst() ?? "" }; func some() -> [String] { var o: [String] = []; while let x = t.popFirst(), !(x.hasPrefix("irbis-") && x.hasSuffix("-end")) { if !x.isEmpty { o.append(x) } }; return o }
    while let k = t.popFirst() {
      switch k {
      case "gone": throw Problem("That folder is not there anymore."); case "root": s.root = next(); case "hosted": s.hosted = true; case "git": g = (next(), next(), next())
      case "status": var old = false; for e in some() { if old { old = false; continue }; guard e.count > 3 else { continue }; s.status.append((String(e.prefix(2)), String(e.dropFirst(3)))); old = e.first == "R" || e.first == "C" }
      case "ignored": s.ignored = Set(some().map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 })
      case "list":
        let at = next(), base = at.isEmpty ? "./" : "./" + at, put = { (p: String, dir: Bool) -> Entry? in guard p != base, p.hasPrefix(base) else { return nil }; let n = (p as NSString).lastPathComponent; return n == ".git" || n == ".DS_Store" ? nil : Entry(path: at.isEmpty ? n : at + "/" + n, name: n, dir: dir) }
        let dirs = some().compactMap { put($0, true) }, files = some().compactMap { put($0, false) }, order = { (a: Entry, b: Entry) in a.name.localizedStandardCompare(b.name) == .orderedAscending }; s.lists[at] = dirs.sorted(by: order) + files.sorted(by: order)
      default: break }
    }
    guard !s.root.isEmpty else { throw Problem("\(name) did not answer.") }
    if let g { let off = g.branch.isEmpty; s.git = RepoInfo(root: s.root, branch: off ? (g.head.isEmpty ? nil : String(g.head.prefix(7))) : g.branch, hasCommits: !g.head.isEmpty, detached: off, submodules: false, operation: g.op.isEmpty ? nil : g.op, status: s.status) }; return s
  }
  /// Only names below the folder.
  private static func below(_ rel: String) throws -> String { guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.components(separatedBy: "/").contains("..") else { throw Problem("That is outside the project.") }; return quoted("./" + rel) }
  static func text(_ name: String, _ root: String, _ rel: String) throws -> (text: String, note: String?) {
    let d = try sh(name, "cd -- \(quoted(root)) && f=\(try below(rel)) && [ -f \"$f\" ] && { printf '%s:' \"$(($(wc -c < \"$f\")))\"; head -c 2000001 \"$f\"; }", timeout: 60); guard let c = d.firstIndex(of: 58), let n = Int(String(decoding: d[d.startIndex..<c], as: UTF8.self)) else { throw Problem("That file is not there anymore.") }
    if n > 2_000_000 { return ("", "This file is too large to show here.") }; let t = d[(c + 1)...]; return t.prefix(8000).contains(0) ? ("", "This is a binary file.") : t.isEmpty ? ("", "This file is empty.") : (String(decoding: t, as: UTF8.self), nil)
  }
  static func change(_ name: String, _ root: String, _ rel: String) throws -> String {
    let f = try below(rel); return String(decoding: try sh(name, "cd -- \(quoted(root)) && if g ls-files --error-unmatch -- \(f) >/dev/null && g rev-parse --verify -q HEAD >/dev/null; then g diff --no-ext-diff --no-textconv --no-color HEAD -- \(f); else g diff --no-ext-diff --no-textconv --no-color --no-index -- /dev/null \(f); fi | head -c 4000000", timeout: 60), as: UTF8.self)
  }
}
