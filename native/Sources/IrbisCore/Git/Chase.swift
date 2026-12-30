import Foundation

/// A pull request you handed over: an agent fixes what failed, Irbis pushes it, waits for the checks and tries again. Off until you turn it on for this one, and it stops by itself.
public struct Chase: Codable, Equatable {
  public enum End: String, Codable { case green, stopped }
  public var link: String, number: Int, title: String, dir: String, model: Model, max: Int, used = 0, budget: Int, spent = 0
  /// The commit the last try started from, and the agent that is at it.
  public var last: String? = nil, card: String? = nil, end: End? = nil, why = "", at = 0.0
  public init(_ p: Pull, dir: String, model: Model, max: Int, budget: Int) { link = p.link; number = p.number; title = p.title; self.dir = dir; self.model = model; self.max = max; self.budget = budget; at = Date().timeIntervalSince1970 }
  public var on: Bool { end == nil }
  /// Files that decide what the checks do. A change of those goes out only when you say so.
  static let rules = Rx(#"^(\.github/|\.gitlab-ci|\.circleci/|\.buildkite/|\.husky/|azure-pipelines|Jenkinsfile|\.travis)"#)
}
extension GitHub {
  /// The request that fixes a pull request, and what goes with it. `words` takes the reviewers' open comments along. Blocks.
  public static func task(_ p: Pull, _ n: PullNews, dir: String, words w: Bool) -> (request: String, items: [Item]) {
    let host = URL(string: p.link)?.host?.lowercased() ?? "", bad = n.checks.filter { $0.state == .failed }, words = w ? n.words.filter { $0.path != nil || $0.asks } : []
    var items = bad.prefix(4).map { c in Item(kind: .text, label: c.name, text: "The check \"\(c.name)\" failed on GitHub.\n\n\(c.job.flatMap { log(dir, host: host, repo: p.repo, job: $0) } ?? "What it printed is not available. Find out from the project how to run it.")") }
    items += words.prefix(30).map { w in Item(kind: .text, label: w.who, text: "A comment of the reviewer \(w.who)" + (w.path.map { " on \($0)" + (w.line.map { ", line \($0)" } ?? "") } ?? "") + ":\n\n" + ([w.text] + w.replies).joined(separator: "\n\n")) }
    let todo = [bad.isEmpty ? nil : bad.count == 1 ? "make the failed check \(bad[0].name) pass" : "make the \(bad.count) failed checks pass", words.isEmpty ? nil : "do what the open comments of the reviewers ask for where they are right"].compactMap { $0 }.joined(separator: ", and ")
    return ("Fix pull request #\(p.number): \(todo)", items)
  }
}

@MainActor public final class Chaser {
  private let manager: Manager, following: Following, store: Store; private var busy = Set<String>()
  public var changed: () -> Void = {}, told: (Chase, String, Note.Kind) -> Void = { _, _, _ in }
  public init(_ m: Manager, _ f: Following) { manager = m; store = m.store; following = f; f.eager = { [weak self] in self?.all.contains(where: \.on) == true } }
  private var all: [Chase] { Array(store.settings.chases.values) }
  public func of(_ link: String) -> Chase? { store.settings.chases[link] }
  /// The chase an agent works for.
  public func owner(_ card: String) -> Chase? { all.first { $0.on && $0.card == card } }
  public func start(_ p: Pull, model: Model, tries: Int) {
    guard let h = following.home(p) else { return }; store.settings.chases[p.link] = Chase(p, dir: h.dir, model: model, max: tries, budget: max(1_000_000, Budget.size(store.settings))); changed(); tick()
  }
  /// You take over. The agent that is at it goes on, and what it does waits for you.
  public func stop(_ link: String, _ why: String = "You stopped it.") { end(link, .stopped, why, tell: false) }
  /// It is merged or closed.
  public func over(_ link: String) { if store.settings.chases.removeValue(forKey: link) != nil { changed() } }
  private func set(_ l: String, _ f: (inout Chase) -> Void) { guard var c = of(l) else { return }; f(&c); if c != of(l) { store.settings.chases[l] = c; changed() } }
  private func end(_ l: String, _ e: Chase.End, _ why: String, tell: Bool = true) { guard of(l)?.on == true else { return }; set(l) { $0.end = e; $0.why = why; $0.at = Date().timeIntervalSince1970 }; if tell, let c = of(l) { told(c, e == .green ? "Pull request #\(c.number) is green" : "Pull request #\(c.number) needs you", e == .green ? .done : .needsMe) } }
  private func hold(_ l: String, _ f: @escaping @MainActor () async throws -> Void) { busy.insert(l); Task { do { try await f() } catch { end(l, .stopped, "\(error)") }; busy.remove(l); tick() } }

  /// Looks what is next for each. Safe to call at any time, as often as you like.
  public func tick() { for c in all where c.on && !busy.contains(c.link) { step(c) } }
  private func step(_ c: Chase) {
    let l = c.link
    if let id = c.card {
      guard let a = manager.card(id) else { return set(l) { $0.card = nil } }
      switch a.state {
      case .queued, .working: return
      case .needsMe: if a.ask?.kind == .budget { end(l, .stopped, "It used the \(Budget.name(c.budget)) tokens you gave it.") }; return
      case .failed: return end(l, .stopped, a.failure?.message ?? "The agent failed.")
      case .kept: return end(l, .stopped, "You kept the change in your folder, so it was not pushed.")
      case .tossed: guard a.pull != nil else { return end(l, .stopped, "You tossed its change.") }; return set(l) { $0.card = nil; $0.spent += a.usage?.total ?? 0 }
      case .done: return hold(l) { [self] in try await push(c, a) } }
    }
    // What GitHub says about the commit the last try started from is old news.
    guard let p = following.pulls.first(where: { $0.link == l }) else { return }; if p.conflicts { return end(l, .stopped, "It has conflicts with the main branch.") }
    if p.checks == .passed { return end(l, .green, c.used == 0 ? "All checks passed." : "All checks passed after \(c.used == 1 ? "1 try" : "\(c.used) tries").") }
    guard p.checks == .failed, p.head != c.last else { return }
    hold(l) { [self] in
      guard let h = following.home(p), let host = URL(string: l)?.host?.lowercased() else { return }; let n = try await background { GitHub.news(h.dir, host: host, repo: p.repo, number: p.number) }
      // Others may still run. Fixing one failure at a time would waste tries.
      guard let n, !n.checks.contains(where: { $0.state == .waiting }), n.checks.contains(where: { $0.state == .failed }), let c = of(l), c.on, c.card == nil else { return }
      guard c.used < c.max else { return end(l, .stopped, "The checks still fail after \(c.max) tries.") }; let left = c.budget - c.spent; guard left > 20_000 else { return end(l, .stopped, "It used the \(Budget.name(c.budget)) tokens you gave it.") }
      let t = try await background { GitHub.task(p, n, dir: h.dir, words: false) }; guard of(l)?.on == true else { return }
      let a = try await manager.start(project: h.dir, request: t.request, items: t.items, model: c.model, onto: Onto(link: l, number: p.number, remote: h.remote, branch: p.branch, head: p.head), budget: left); set(l) { $0.used += 1; $0.last = p.head; $0.card = a.id }
    }
  }
  /// Out it goes, unless something about it is for you to decide.
  private func push(_ c: Chase, _ a: Card) async throws {
    let l = c.link, id = a.id; guard !a.files.isEmpty else { return end(l, .stopped, "The agent found nothing to change. \(a.summary ?? "")") }
    if a.checks.status == .failed, !a.checks.failedBefore {
      guard c.used < c.max, (a.usage?.total ?? 0) + c.spent < c.budget else { return end(l, .stopped, "The project's own check still fails, so nothing was pushed.") }
      set(l) { $0.used += 1 }; return try manager.redirect(id, "The check `\(a.checks.command ?? "")` fails with your change. Make it pass. The end of what it printed is below.", more: Prompt.context([Item(kind: .text, label: "Check", text: String((a.checks.output ?? "").suffix(12_000)))]))
    }
    if let f = a.files.first(where: { Chase.rules.test($0.path) || $0.oldPath.map(Chase.rules.test) == true }) { return end(l, .stopped, "It changed \(f.path), which decides what is checked. Look at it, then push it yourself.") }
    if let w = a.checks.warnings.first { return end(l, .stopped, "\(w). Look at it, then push it yourself.") }
    guard let x = manager.parcel(id), let o = a.onto else { return end(l, .stopped, "Its change is gone.") }; let words = Ship.words(a)
    let r = try await background { () throws -> Trip.Done? in
      let patch = FileManager.default.contents(atPath: x.patch) ?? Data(); if let k = Ship.keys(patch: patch).first { throw Problem("\(k) looks like a key or a password. Look at it, then push it yourself.") }
      let at = try Ship.look(c.dir); guard let on = try Ship.ground(at, patch: patch, onto: o, card: id) else { return nil }
      return try Trip(at).go(Trip.Plan(title: words.title, body: words.body, goal: .push, patch: (patch, on, x.dir, x.home), onto: o)) { _ in }
    }
    guard let r else { await again(id); return set(l) { $0.card = nil; $0.spent += a.usage?.total ?? 0 } }
    set(l) { $0.card = nil; $0.spent += a.usage?.total ?? 0 }; await manager.shipped(id, commit: r.commit, pull: r.pull); told(of(l) ?? c, "Pushed a fix to #\(c.number). Waiting for its checks", .done); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.following.look() }
  }
  /// Somebody else pushed in the meantime, so this change does not fit anymore. The next look starts from the new commit.
  private func again(_ id: String) async { try? await manager.toss(id); following.look() }
}
