import AppKit
import NoktoCore

/// What the panel on the right shows of something on GitHub: rows, and the buttons below them.
struct Feed { var title: String, tone: NSColor, body: [Page.Line], note = "", buttons: [(name: String, main: Bool, go: () -> Void)] = [] }

/// Your open pull requests beside your agents, and issues that become the request of one.
extension Shell {
  var following: Following { base.following }
  static func ink(_ t: Card.Tone) -> NSColor { switch t { case .green: return T.green; case .red: return T.red; case .orange: return T.orange; case .yellow: return T.yellow; case .blue: return T.blue; case .gray: return T.gray } }
  /// The list beside the terminal, and the panel if one of them is open in it.
  func followed() {
    agents.pulls = here.map { following.of($0.path) } ?? []; if case .pull(let l)? = details.what { if following.pulls.contains(where: { $0.link == l }) { if told[l]?.at != following.pulls.first(where: { $0.link == l })?.at { read(l) }; details.fed() } }; count()
  }
  /// Rows from others are text to read. Nothing in them does anything here.
  func feed(_ w: Details.What) -> Feed? {
    switch w {
    case .pull(let l):
      guard let p = following.pulls.first(where: { $0.link == l }) else { return Feed(title: "Pull request", tone: T.gray, body: [], note: "It is not open anymore.", buttons: [("See on GitHub", false, { [unowned self] in deck.outside(l) })]) }
      let n = told[l]?.news; var b = [Page.Line(kind: .note, text: p.title, color: T.text), .init(kind: .note, text: "\(p.repo), from \(p.branch)")]; if b[0].color == T.text { b[0] = Page.Line(kind: .step, text: p.title, icon: "git-pull-request") }
      let chase = chasing(p); if let c = chase { b += c.body }
      if p.conflicts { b.append(.init(kind: .step, text: "It changes the same lines as the main branch", color: T.orange, icon: "git-branch", tint: T.orange)); b.append(.init(kind: .note, text: "Switch to \(p.branch) and pull the main branch into it.")) }
      if let n {
        if !n.checks.isEmpty { let bad = n.checks.filter { $0.state == .failed }.count; b.append(.init(kind: .section, text: "Checks", open: true, detail: bad > 0 ? "\(bad) failed" : n.checks.count == 1 ? "1" : "\(n.checks.count)")); b += n.checks.map { c in .init(kind: .step, text: c.name, key: c.link, detail: c.state == .failed ? "Failed" : c.state == .waiting ? "Running" : c.state == .none ? "Skipped" : "", icon: c.state == .passed ? "check" : c.state == .failed ? "x" : c.state == .waiting ? "flask-conical" : "minus", tint: c.state == .passed ? T.green : c.state == .failed ? T.red : c.state == .waiting ? T.blue : T.gray) } }
        if !n.words.isEmpty { b.append(.init(kind: .section, text: "Comments", open: true, detail: "\(n.words.count)")); for x in n.words { let at = x.path.map { ($0 as NSString).lastPathComponent + (x.line.map { ", line \($0)" } ?? "") }; b.append(.init(kind: .step, text: x.who + (x.asks ? " asks for changes" : ""), key: x.link, detail: at ?? "", icon: "message-square")); let t = ([x.text] + x.replies).joined(separator: "\n\n"); b.append(.init(kind: .remark, text: t, remark: Remark(path: "", line: 0, text: t))) } }
        if n.checks.isEmpty, n.words.isEmpty { b.append(.init(kind: .note, text: "No checks and no comments yet.")) }
      }
      let see = ("See on GitHub", false, { [unowned self] in deck.outside(l) } as () -> Void), work = n.map { n in n.checks.contains { $0.state == .failed } || n.words.contains { $0.path != nil || $0.asks } } ?? false, mine = following.home(p) != nil
      return Feed(title: "#\(p.number)  \(p.status.word)", tone: Self.ink(p.status.tone), body: b, note: n == nil ? "Asking GitHub" : "", buttons: arming == l && chase != nil || base.chaser.of(l)?.on == true ? chase!.buttons + (arming == l ? [] : [see]) : (work && mine ? [("Ask an agent to fix it", true, { [unowned self] in mend(p) })] : []) + (mine && !p.conflicts && [.failed, .waiting].contains(p.checks) && usual != nil ? [("Keep going until green", false, { [unowned self] in arming = l; details.fed() })] : []) + [see])
    case .issue(let n):
      guard let i = issues.first(where: { $0.number == n }) else { return nil }
      var b = [Page.Line(kind: .step, text: i.title, icon: "circle-dot"), .init(kind: .note, text: "\(i.repo), by \(i.who)" + (i.labels.isEmpty ? "" : ". " + i.labels.prefix(5).joined(separator: ", ")))]; if !i.body.isEmpty { b.append(.init(kind: .remark, text: i.body, remark: Remark(path: "", line: 0, text: i.body))) }
      return Feed(title: "Issue #\(n)", tone: T.gray, body: b, buttons: [("Start an agent", true, { [unowned self] in solve(i) }), ("See on GitHub", false, { [unowned self] in deck.outside(i.link) })])
    default: return nil }
  }
  func see(pull l: String) { read(l); open(.pull(l)) }
  private func read(_ l: String) {
    guard let p = following.pulls.first(where: { $0.link == l }), let h = URL(string: l)?.host?.lowercased(), let d = here?.path ?? following.home(p)?.dir, reading.insert(l).inserted else { return }
    DispatchQueue.global(qos: .userInitiated).async { let n = GitHub.news(d, host: h, repo: p.repo, number: p.number); DispatchQueue.main.async { [weak self] in guard let self else { return }; reading.remove(l); if let n { told[l] = (p.at, n) } else if told[l] == nil, details.what == .pull(l) { say("GitHub did not answer. Check your connection, or sign in with gh auth login.", bad: true) }; if details.what == .pull(l) { details.fed() } } }
  }
  /// The model an agent gets when you did not pick one.
  private var usual: Model? { let all = store.tools.filter(\.signedIn).flatMap(\.models); return all.first { $0.key == store.settings.defaultModel ?? store.settings.model } ?? all.first }
  private func send(_ f: @escaping (Model) async throws -> Card) {
    guard let m = usual else { return say(store.tools.first { !$0.signedIn }?.hint ?? "No agent is ready", bad: true) }; guard !sending else { return }; sending = true
    Task { do { let c = try await f(m); agents.put(manager.card(c.id) ?? c); side.show(.agents); open(.agent(c.id)); count() } catch { say("\(error)", bad: true) }; sending = false }
  }
  /// An agent on the branch of the pull request, with what the failed checks printed and what the reviewers wrote.
  private func mend(_ p: Pull) {
    guard let n = told[p.link]?.news, let at = following.home(p) else { return }; say("Getting what the checks printed")
    send { [unowned self] m in
      let t = await Task.detached(priority: .userInitiated) { GitHub.task(p, n, dir: at.dir, words: true) }.value; hush()
      return try await manager.start(project: at.dir, request: t.request, items: t.items, model: m, onto: Onto(link: p.link, number: p.number, remote: at.remote, branch: p.branch, head: p.head))
    }
  }
  /// Handing one over: what will happen, before it does.
  private func chasing(_ p: Pull) -> (body: [Page.Line], buttons: [(name: String, main: Bool, go: () -> Void)])? {
    let c = base.chaser.of(p.link), l = p.link
    if arming == l, c?.on != true {
      guard let m = usual else { return nil }; let n = Budget.name(max(1_000_000, store.settings.budget)), go = { [unowned self] (k: Int) in arming = nil; base.chaser.start(p, model: m, tries: k); base.allowNews() }
      return ([.init(kind: .section, text: "Keep going until green", open: true), .init(kind: .step, text: "\(m.name) fixes what the checks complain about", icon: "wrench"), .init(kind: .step, text: "Nokto pushes each fix to \(p.branch) without asking you", icon: "git-pull-request"), .init(kind: .step, text: "It waits for the checks, and tries again if they fail", icon: "repeat"), .init(kind: .note, text: "It stops after your number of tries, or \(n) tokens."), .init(kind: .note, text: "It never merges, and never pushes changes to the checks."), .init(kind: .note, text: "Reviewers' comments are left for you.")],
        [("Start, up to 3 tries", true, { go(3) }), ("Up to 5 tries", false, { go(5) }), ("Cancel", false, { [unowned self] in arming = nil; details.fed() })])
    }
    guard let c else { return nil }; let b = [Page.Line(kind: .section, text: c.on ? "Keeps going until green" : c.end == .green ? "Green" : "It stopped", open: true, detail: c.used == 0 ? "" : "Try \(c.used) of \(c.max)")]
    if !c.on { return (b + [.init(kind: .step, text: c.why, icon: c.end == .green ? "check" : "circle-question-mark", tint: c.end == .green ? T.green : T.orange)], []) }
    let a = c.card.flatMap(manager.card), now = a.map { $0.state == .needsMe ? "The agent has a question for you" : $0.state == .done ? "Pushing the fix" : "\(c.model.name) is fixing it" } ?? (p.checks == .failed && p.head != c.last ? "Reading what failed" : "Waiting for the checks")
    var out: [(name: String, main: Bool, go: () -> Void)] = []; if let a { out.append(("See the agent", a.state == .needsMe, { [unowned self] in open(.agent(a.id)) })) }; return (b + [.init(kind: .step, text: now, icon: "repeat", tint: a?.state == .needsMe ? T.yellow : T.blue)], out + [("Stop", false, { [unowned self] in base.chaser.stop(l) })])
  }

  // ---- issues ----

  func startFromIssue() {
    guard palette == nil else { return closePalette() }; guard !looking, let dir = here?.path else { if away != nil { say("Issues work for projects on this Mac") }; return }; closePoint(); looking = true; say("Asking GitHub")
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try GitHub.issues(dir) }; DispatchQueue.main.async { [weak self] in self?.offer(r, dir) } }
  }
  private func offer(_ r: Result<[Issue], Error>, _ dir: String) {
    looking = false; hush(); guard here?.path == dir, palette == nil else { return }; switch r { case .failure(let e): return say("\(e)", bad: true); case .success(let l): issues = l }; guard let one = issues.first else { return say("There are no open issues") }
    let all = issues.map { i in Palette.Entry(title: i.title, detail: (["#\(i.number)"] + i.labels.prefix(3)).joined(separator: ", "), icon: "circle-dot") { [unowned self] in open(.issue(i.number)) } }
    let find = { [unowned self] (q: String) -> Palette.Entry in Palette.Entry(title: "Search GitHub for \(q)", icon: "globe") { if let u = URL(string: one.link)?.deletingLastPathComponent(), var c = URLComponents(url: u, resolvingAgainstBaseURL: false) { c.queryItems = [.init(name: "q", value: "is:open is:issue " + q)]; if let s = c.url?.absoluteString { self.deck.outside(s) } } } }
    open(Palette(all, hint: "Start from an issue", load: { [] }, last: find) { _ in })
  }
  private func solve(_ i: Issue) {
    guard let p = here?.path else { return }; send { [unowned self] m in try await manager.start(project: p, request: "Solve issue #\(i.number): \(i.title)", items: i.body.isEmpty ? [] : [Item(kind: .text, label: "Issue #\(i.number)", text: "Issue #\(i.number), written by \(i.who) on GitHub:\n\n\(i.body)")], model: m, issue: i.number) }
  }
}
