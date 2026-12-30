import Foundation

/// One of your open pull requests, as GitHub tells it to your own `gh`.
public struct Pull: Codable, Equatable {
  public enum Checks: String, Codable { case none, waiting, passed, failed }
  /// `repo` is where it wants to go and `from` where its branch is, both as owner and name. `open` counts the conversations nobody closed yet.
  public var link: String, number: Int, title: String, repo: String, from: String, branch: String, head: String, draft = false, checks = Checks.none, asked = false, approved = false, conflicts = false, open = 0, at = ""
  /// You have to do something about it.
  public var calls: Bool { conflicts || checks == .failed || asked }
  public var status: (tone: Card.Tone, word: String) {
    if conflicts { return (.orange, "Has conflicts") }; if checks == .failed { return (.red, "Checks failed") }; if asked { return (.orange, "Changes requested") }; if checks == .waiting { return (.blue, "Checks running") }
    if draft { return (.gray, "Draft") }; if approved { return (.green, "Approved") }; return checks == .passed ? (.green, "Checks passed") : (.gray, "Open")
  }
  public var said: String { open == 0 ? "" : open == 1 ? "1 comment" : "\(open) comments" }
}
/// What there is to read about one: its checks, and what people wrote.
public struct PullNews: Equatable {
  public struct Check: Equatable { public var name: String, state: Pull.Checks, link: String?, job: Int? }
  /// `path` and `line` are there for a comment on a line. Others wrote this, so it is shown and passed on as text, never followed.
  public struct Word: Equatable { public var who: String, text: String, path: String? = nil, line: Int? = nil, link: String? = nil, asks = false, replies: [String] = [] }
  public var state: String, checks: [Check], words: [Word]
}
public struct Issue: Equatable { public var number: Int, title: String, body: String, who: String, link: String, labels: [String], repo: String }
/// Where the work of an agent goes when it is for a pull request that is open already: `head` of `branch` on the remote `remote`.
public struct Onto: Codable, Equatable { public var link: String, number: Int, remote: String, branch: String, head: String; public init(link: String, number: Int, remote: String, branch: String, head: String) { self.link = link; self.number = number; self.remote = remote; self.branch = branch; self.head = head } }

public enum GitHub {
  private static let mine = "query{viewer{pullRequests(first:50,states:OPEN,orderBy:{field:UPDATED_AT,direction:DESC}){nodes{number title url isDraft mergeable reviewDecision updatedAt headRefName headRefOid headRepository{nameWithOwner} baseRepository{nameWithOwner} commits(last:1){nodes{commit{statusCheckRollup{state}}}} reviewThreads(first:50){nodes{isResolved}}}}}}"
  private static let one = "query($o:String!,$n:String!,$k:Int!){repository(owner:$o,name:$n){pullRequest(number:$k){state author{login} commits(last:1){nodes{commit{statusCheckRollup{contexts(first:100){nodes{__typename ... on CheckRun{name status conclusion detailsUrl databaseId checkSuite{app{slug}}} ... on StatusContext{context state targetUrl}}}}}}} reviews(last:20){nodes{author{login} body state url}} comments(last:20){nodes{author{login} body url}} reviewThreads(first:50){nodes{isResolved path line comments(first:10){nodes{author{login} body url}}}}}}}"
  typealias Raw = [String: Any]
  private static func nodes(_ v: Any?) -> [Raw] { ((v as? Raw)?["nodes"] as? [Any] ?? []).compactMap { $0 as? Raw } }
  private static func name(_ v: Any?) -> String { (v as? Raw)?["login"] as? String ?? "somebody" }
  private static func plain(_ v: Any?) -> String { String((v as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).prefix(8000)) }
  private static func link(_ v: Any?, _ host: String) -> String? { (v as? String).flatMap { Ship.safe($0, host) ? $0 : nil } }
  /// The servers of this project that are GitHub's, the one you push to first. No question goes out for this. Blocks.
  public static func places(_ root: String) -> [Ship.Remote] {
    guard let r = try? Git.raw(root, ["remote"]), r.code == 0 else { return [] }; let all = String(decoding: r.out, as: UTF8.self).split(separator: "\n").map(String.init); return all.sorted { ($0 == "origin" ? 0 : 1) < ($1 == "origin" ? 0 : 1) }.map { Ship.remote(root, $0) }.filter(\.gitHub)
  }
  private static func ask(_ root: String, _ host: String, _ q: String, _ vars: [String] = []) -> Raw? { Ship.gh(root, ["api", "graphql", "--hostname", host, "-f", "query=" + q] + vars).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Raw }?["data"] as? Raw }

  /// All your open pull requests on this server. nil without an answer, so nobody takes silence for "merged". Blocks.
  public static func open(_ root: String, host: String) -> [Pull]? { ask(root, host, mine).flatMap { read($0, host) } }
  static func read(_ d: Raw, _ host: String) -> [Pull]? {
    guard let v = d["viewer"] as? Raw, v["pullRequests"] is Raw else { return nil }
    return nodes(v["pullRequests"]).compactMap { p in
      guard let u = link(p["url"], host), let n = p["number"] as? Int, let to = (p["baseRepository"] as? Raw)?["nameWithOwner"] as? String, let b = p["headRefName"] as? String else { return nil }
      let roll = ((nodes(p["commits"]).first?["commit"] as? Raw)?["statusCheckRollup"] as? Raw)?["state"] as? String, c: Pull.Checks = roll == nil ? .none : roll == "SUCCESS" ? .passed : ["FAILURE", "ERROR"].contains(roll!) ? .failed : .waiting, r = p["reviewDecision"] as? String
      return Pull(link: u, number: n, title: p["title"] as? String ?? "", repo: to, from: (p["headRepository"] as? Raw)?["nameWithOwner"] as? String ?? "", branch: b, head: p["headRefOid"] as? String ?? "", draft: p["isDraft"] as? Bool ?? false, checks: c, asked: r == "CHANGES_REQUESTED", approved: r == "APPROVED", conflicts: p["mergeable"] as? String == "CONFLICTING", open: nodes(p["reviewThreads"]).filter { $0["isResolved"] as? Bool == false }.count, at: p["updatedAt"] as? String ?? "")
    }
  }
  /// Its checks and comments. Blocks.
  public static func news(_ root: String, host: String, repo: String, number: Int) -> PullNews? {
    let s = repo.split(separator: "/").map(String.init); guard s.count == 2 else { return nil }; return ask(root, host, one, ["-f", "o=" + s[0], "-f", "n=" + s[1], "-F", "k=\(number)"]).flatMap { told($0, host) }
  }
  static func told(_ d: Raw, _ host: String) -> PullNews? {
    guard let p = (d["repository"] as? Raw)?["pullRequest"] as? Raw else { return nil }; let me = name(p["author"])
    var checks: [PullNews.Check] = [], at: [String: Int] = [:]
    for c in nodes(((nodes(p["commits"]).first?["commit"] as? Raw)?["statusCheckRollup"] as? Raw)?["contexts"]) {
      let run = c["__typename"] as? String == "CheckRun", n = (run ? c["name"] : c["context"]) as? String ?? "Check", done = run ? c["conclusion"] as? String : c["state"] as? String, end = run ? c["detailsUrl"] : c["targetUrl"]
      let s: Pull.Checks = run && c["status"] as? String != "COMPLETED" || done == nil || ["PENDING", "EXPECTED"].contains(done!) ? .waiting : done == "SUCCESS" ? .passed : ["NEUTRAL", "SKIPPED", "STALE"].contains(done!) ? .none : .failed
      let x = PullNews.Check(name: String(n.prefix(120)), state: s, link: (end as? String).flatMap { URL(string: $0)?.scheme == "https" ? $0 : nil }, job: run && ((c["checkSuite"] as? Raw)?["app"] as? Raw)?["slug"] as? String == "github-actions" ? c["databaseId"] as? Int : nil)
      // A check that was run again is listed twice. The last one counts.
      if let i = at[n], run { checks[i] = x } else { at[n] = checks.count; checks.append(x) }
    }
    var words: [PullNews.Word] = []
    for t in nodes(p["reviewThreads"]) where t["isResolved"] as? Bool == false { let l = nodes(t["comments"]); guard let f = l.first else { continue }; words.append(.init(who: name(f["author"]), text: plain(f["body"]), path: t["path"] as? String, line: t["line"] as? Int, link: link(f["url"], host), replies: l.dropFirst().map { "\(name($0["author"])): \(plain($0["body"]))" })) }
    // Only the last word of each reviewer counts, and your own remarks need no answer.
    var last: [String: PullNews.Word] = [:], order: [String] = []; for r in nodes(p["reviews"]) { let w = name(r["author"]), s = r["state"] as? String, b = plain(r["body"]); guard w != me, s != "PENDING", s != "DISMISSED", !b.isEmpty else { continue }; if last[w] == nil { order.append(w) }; last[w] = .init(who: w, text: b, link: link(r["url"], host), asks: s == "CHANGES_REQUESTED") }
    words += order.compactMap { last[$0] }; words += nodes(p["comments"]).filter { name($0["author"]) != me }.suffix(10).map { .init(who: name($0["author"]), text: plain($0["body"]), link: link($0["url"], host)) }
    return PullNews(state: (p["state"] as? String ?? "OPEN").lowercased(), checks: checks.sorted { ($0.state == .failed ? 0 : $0.state == .waiting ? 1 : 2) < ($1.state == .failed ? 0 : $1.state == .waiting ? 1 : 2) }, words: words.filter { !$0.text.isEmpty })
  }
  private static let stamp = Rx(#"^\d{4}-\d\d-\d\dT[\d:.]+Z ?"#, .anchorsMatchLines), codes = Rx(#"\x1b\[[0-?]*[ -/]*[@-~]"#)
  /// What a failed check printed, its interesting part. Only GitHub's own runners tell. Blocks.
  public static func log(_ root: String, host: String, repo: String, job: Int) -> String? {
    guard let d = Ship.gh(root, ["api", "--hostname", host, "repos/\(repo)/actions/jobs/\(job)/logs"], limit: 40) else { return nil }; return shorten(String(decoding: d, as: UTF8.self))
  }
  static func shorten(_ s: String) -> String {
    var l = Secrets.redact(codes.replace(stamp.replace(s, ""), "")).replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
    // What comes after the first error is cleaning up. What stands right before it says why.
    if let e = l.firstIndex(where: { $0.hasPrefix("##[error]") }) { l = Array(l[max(0, e - 160)...min(l.count - 1, e + 20)]) } else { l = Array(l.suffix(180)) }
    return l.filter { !$0.hasPrefix("##[group]") && !$0.hasPrefix("##[endgroup]") }.map { $0.hasPrefix("##[error]") ? String($0.dropFirst(9)) : $0 }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// The open issues, the newest first. Blocks.
  public static func issues(_ root: String) throws -> [Issue] {
    let all = places(root); guard let r = all.first(where: { $0.name == "upstream" }) ?? all.first, let h = r.host, let path = r.path else { throw Problem("This project is not on GitHub.") }
    guard LoginEnv.which("gh") != nil else { throw Problem("Issues need GitHub's own command line tool. Install it with brew install gh, then run gh auth login.") }
    guard let d = Ship.gh(root, ["issue", "list", "--repo", "\(h)/\(path)", "--state", "open", "--limit", "100", "--json", "number,title,url,author,labels,body"]), let l = try? JSONSerialization.jsonObject(with: d) as? [Raw] else { throw Problem("GitHub did not answer. Check your connection, or sign in with gh auth login.") }
    return l.compactMap { i in guard let n = i["number"] as? Int, let u = link(i["url"], h) else { return nil }; return Issue(number: n, title: String((i["title"] as? String ?? "").prefix(200)), body: plain(i["body"]), who: name(i["author"]), link: u, labels: (i["labels"] as? [Raw] ?? []).compactMap { $0["name"] as? String }, repo: path) }
  }
}

/// Follows your open pull requests of the projects that are open. Asks once a minute while checks run, and else every five.
@MainActor public final class Following {
  public private(set) var pulls: [Pull] = []; public var changed: () -> Void = {}, ended: (Pull, String) -> Void = { _, _ in }, turned: (Pull) -> Void = { _ in }
  private var roots: [String: [Ship.Remote]] = [:], timer: Timer?, busy = false, again = false, first = true, last = Date.distantPast; public var on = true { didSet { if on != oldValue { if on { look() } else { pulls = []; first = true; timer?.invalidate(); timer = nil; changed() } } } }
  public init() {}
  /// The projects to look at. New ones are asked about right away.
  public func watch(_ dirs: Set<String>) {
    guard dirs != Set(roots.keys) else { return }; let new = dirs.subtracting(roots.keys); roots = roots.filter { dirs.contains($0.key) }; new.forEach { roots[$0] = [] }; changed(); guard !new.isEmpty else { return }
    DispatchQueue.global(qos: .utility).async { let l = new.map { ($0, GitHub.places($0)) }; DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { guard let self else { return }; for (d, r) in l where self.roots[d] != nil { self.roots[d] = r }; self.changed(); if l.contains(where: { !$0.1.isEmpty }) { self.look() } } } }
  }
  /// Those of one project, those that need you first.
  public func of(_ dir: String) -> [Pull] { let r = Set((roots[dir] ?? []).map(Self.key)); return r.isEmpty ? [] : pulls.filter { p in guard let h = URL(string: p.link)?.host?.lowercased() else { return false }; return r.contains("\(h)/\(p.repo.lowercased())") || r.contains("\(h)/\(p.from.lowercased())") }.sorted { ($0.calls ? 0 : 1, -$0.number) < ($1.calls ? 0 : 1, -$1.number) } }
  private static func key(_ r: Ship.Remote) -> String { "\(r.host ?? "")/\(r.path?.lowercased() ?? "")" }
  /// The project and the remote a pull request belongs to.
  public func home(_ p: Pull) -> (dir: String, remote: String)? { let h = URL(string: p.link)?.host?.lowercased() ?? ""; for (d, l) in roots.sorted(by: { $0.key < $1.key }) { if let r = l.first(where: { Self.key($0) == "\(h)/\(p.from.lowercased())" }) { return (d, r.name) } }; return nil }
  /// Asks now, for example right after a push. Never more than one question at a time.
  public func look() {
    guard on else { return }; if busy { again = true; return }; var hosts: [String: String] = [:]; for (d, l) in roots { for r in l { if let h = r.host { hosts[h] = d } } }; timer?.invalidate(); timer = nil; guard !hosts.isEmpty, LoginEnv.which("gh") != nil else { return }; busy = true
    DispatchQueue.global(qos: .utility).async {
      var got: [Pull] = [], heard = Set<String>(); for (h, d) in hosts { if let l = GitHub.open(d, host: h) { got += l; heard.insert(h) } }
      DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.took(got, heard, hosts) } }
    }
  }
  private func took(_ got: [Pull], _ heard: Set<String>, _ hosts: [String: String]) {
    busy = false; last = Date(); guard on else { return }; let host = { (p: Pull) in URL(string: p.link)?.host?.lowercased() ?? "" }, was = pulls, kept = was.filter { !heard.contains(host($0)) }, now = got + kept, here = { (p: Pull) in self.roots.keys.contains { d in self.of(d).contains { $0.link == p.link } } }, gone = was.filter { p in heard.contains(host(p)) && !got.contains { $0.link == p.link } && here(p) }
    pulls = now; if now != was { changed() }
    if !first { for p in now where p.calls && here(p) { if let o = was.first(where: { $0.link == p.link }), !o.calls || o.status.word != p.status.word { turned(p) } } }; if !heard.isEmpty { first = false }
    for p in gone { let d = hosts[host(p)] ?? "/"; DispatchQueue.global(qos: .utility).async { let n = GitHub.news(d, host: host(p), repo: p.repo, number: p.number); DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { if let s = n?.state, s != "open" { self?.ended(p, s) } } } } }
    if again { again = false; return look() }; plan()
  }
  /// Somebody waits for the checks, so ask often.
  var eager: () -> Bool = { false }; static var quick = 60.0, slow = 300.0
  private func plan() { timer?.invalidate(); let live = pulls.contains { $0.checks == .waiting } || eager(), t = Timer(timeInterval: live ? Self.quick : Self.slow, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; t.tolerance = 5; RunLoop.main.add(t, forMode: .common); timer = t }
  /// Irbis came to the front. What is older than a minute is asked again.
  public func wake() { if Date().timeIntervalSince(last) > 60 { look() } }
}
