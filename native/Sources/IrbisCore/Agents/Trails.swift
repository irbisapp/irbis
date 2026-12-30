import Foundation

/// One way through a question: the same agent, going on with one of the answers in a copy of its own.
public struct Trail: Codable, Equatable { public var root: String, parent: String, question: String, answer: String, detail: String?, depth: Int
  public var name: String { Crossing.tidy(answer) } }
/// What stands on the agent that asked: the ways Irbis tries, and the one you took. `picked` is the agent itself when you wrote an answer of your own.
public struct Fork: Codable, Equatable { public enum State: String, Codable { case trying, ready }
  public var ways: [String], state = State.trying, picked: String? = nil, /// What Irbis found, in one sentence.
    note: String? = nil, /// A way that waits for a yes of yours.
    needs: String? = nil }
/// How a way starts, so that it can start again.
struct Way: Codable { var message: String, session: String, from: String, limit: Int? = nil }

extension Question {
  /// Agents like to explain first and ask at the end. The part that asks, and what comes before it.
  public static func short(_ question: String) -> (lead: String, ask: String) { let t = question.trimmingCharacters(in: .whitespacesAndNewlines); guard t.count > 60, let r = t.range(of: #"[.!?:]\s+(?=[^.!?]*\?$)"#, options: .regularExpression) else { return ("", t) }; return (t[..<r.upperBound].trimmingCharacters(in: .whitespaces), String(t[r.upperBound...])) }
}
extension Card {
  /// What Irbis saw for one of several ways: 2 it passed, 1 nothing could be run, 0 it did not pass. That the page looks different is what you asked for, and no doubt about the tests.
  public var sure: Int { standing == 1 && checks.status == .passed ? 2 : standing }
  /// Nobody waits for you yet: its answers are being tried.
  public var trying: Bool { state == .needsMe && fork?.state == .trying && fork?.picked == nil && fork?.needs == nil }
  /// Its question is answered in more than one way, and you have not chosen.
  public var forked: Bool { state == .needsMe && fork != nil && ask?.parked == true }
  /// It asks for a yes that only you can give.
  public var wantsYes: Bool { state == .needsMe && ask?.kind != .question && ask?.rests != true }
  /// What Irbis saw itself of one answer, the same words on the Mac and on the phone. "Proven" is only ever said about something it ran.
  public var verdict: (tone: Tone, icon: String?, word: String) {
    switch state {
    case .queued: return (.gray, nil, "Waits in line"); case .working: return (.blue, nil, action ?? "Working")
    case .needsMe: return trying ? (.blue, nil, "Trying both answers") : ask?.kind == .budget ? (.orange, "circle-question-mark", "Stopped at its limit") : (.yellow, "circle-question-mark", ask?.kind == .question ? "Asks one more thing" : "Needs a yes from you")
    case .failed: return failure?.kind == .stopped ? (.gray, "x", "Stopped") : (.red, "x", "Did not finish")
    default: return sure == 2 ? (.green, "check", "Proven") : sure == 0 ? (.red, "x", "Did not pass") : (.gray, "circle-question-mark", "Could not check") }
  }
  /// One sentence about it: what went wrong, what it asks, or what the agent says it did.
  public var line: String? { state == .failed ? failure?.message : state == .needsMe ? ask.map { $0.command.isEmpty ? $0.questions.first?.question ?? $0.reason ?? "" : $0.command } : state == .done ? summary : trail?.detail }
}
extension Diff {
  /// The first lines that changed, from a saved change: "f" is a file, "a" came and "d" went. `hide` takes secrets out before it is cut into lines.
  static func brief(_ file: String, _ n: Int, hide: Bool) -> [[String]] {
    guard let h = FileHandle(forReadingAtPath: file) else { return [] }; defer { try? h.close() }; let d = (try? h.read(upToCount: 60_000)) ?? Data(), t = String(decoding: d, as: UTF8.self); var l: [[String]] = []
    // The last line may be cut in the middle, and half a key does not look like one.
    for x in (hide ? Secrets.redact(t) : t).components(separatedBy: "\n").dropLast(d.count < 60_000 ? 0 : 1) where l.count < n { if x.hasPrefix("+++ b/") { l.append(["f", String(x.dropFirst(6))]) } else if x.hasPrefix("+"), !x.hasPrefix("+++") { l.append(["a", String(x.prefix(400))]) } else if x.hasPrefix("-"), !x.hasPrefix("---") { l.append(["d", String(x.prefix(400))]) } }; return l
  }
}

extension Manager {
  // ---- which cards you see ----

  /// A tree of ways is one agent to you. Only the one you follow is shown: the one that asked, and after you chose the way you took.
  public func shows(_ c: Card) -> Bool {
    if let p = c.fork?.picked, p != c.id, card(p) != nil { return false }; var c = c, n = 0
    while let t = c.trail, let up = card(t.parent), n < 9 { guard up.fork?.picked == c.id else { return false }; c = up; n += 1 }; return true
  }
  /// The way taken from here on, or this one.
  public func face(_ id: String) -> Card? { var c = card(id), n = 0; while let p = c?.fork?.picked, p != c?.id, let x = card(p), n < 9 { c = x; n += 1 }; return c }
  /// Where the tree of this card starts, when it is in one.
  public func root(_ id: String) -> Card? { guard let c = card(id) else { return nil }; if let r = c.trail?.root { return card(r) }; return c.fork == nil ? nil : c }
  /// The ways from one agent, in the order of the answers.
  public func ways(_ id: String) -> [Card] { card(id)?.fork?.ways.compactMap { card($0) } ?? [] }
  /// The answers worth looking at: the end of every trail. What was settled on the way stays out, unless you want all of them.
  public func ends(_ id: String, all: Bool = false) -> [Card] { ends(id, from: id, all) }
  private func ends(_ up: String, from id: String, _ all: Bool) -> [Card] { ways(up).flatMap { w -> [Card] in if up != id, !all, let p = card(up)?.fork?.picked, p != up, p != w.id { return [] }; return w.fork != nil && w.fork?.picked != w.id ? ends(w.id, from: id, all) : [w] } }
  /// Where it stands with the answers of this agent, in one sentence.
  public func stands(_ id: String, _ l: [Card]) -> String {
    guard let f = card(id)?.fork else { return "" }; if let n = f.note { return n }; if f.picked != nil { return "The others stay until you keep or toss." }; if f.needs != nil { return "One of them needs a yes from you." }
    return l.contains { [.queued, .working].contains($0.state) } ? "Irbis is trying both. You can take one at any time." : "\(l.count == 2 ? "Both" : "They") are ready. Nothing is in your project until you keep one."
  }
  /// The first lines one answer changed.
  public func changed(_ c: Card, _ n: Int) -> [[String]] { Diff.brief(store.folder(c.id) + "/change.diff", n, hide: false) }
  func tree(_ id: String) -> [String] { guard let r = root(id)?.id ?? card(id)?.trail?.root else { return [] }; return (agents.values.map(\.card) + all.filter { agents[$0.id] == nil }).filter { $0.id == r || $0.trail?.root == r }.map(\.id) }
  /// The answers nobody tried.
  public func untried(_ id: String) -> [String] { guard let c = card(id), c.ask?.questions.count == 1, let q = c.ask?.questions.first else { return [] }; let l = ways(id).compactMap { $0.trail?.answer }; return q.options.map(\.label).filter { !l.contains($0) } }
  /// What the ways of this tree used, next to the agent itself.
  public func extra(_ id: String) -> Int { tree(id).compactMap { card($0) }.filter { $0.trail != nil }.reduce(0) { $0 + ($1.usage?.total ?? 0) } }

  // ---- starting ----

  /// Whether questions of this agent may be tried at all. The question itself is looked at after that.
  func tries(_ a: Agent) -> Bool {
    guard Tools.find(a.card.model.tool)?.forks == true, a.card.kind != .explain, a.card.race == nil, a.card.onto == nil, a.own.base != nil, Remote.server(a.own.project) == nil else { return false }
    switch store.settings.trails { case "Off": return false; case "Away": return away(); default: return true }
  }
  /// What stops it that has nothing to do with the question.
  private func crowded(_ a: Agent) -> String? {
    if (a.card.trail?.depth ?? 0) >= Crossing.deep { return "Irbis tries two questions in a row, and this is the third" }
    var mine = Set([a.card.id]), c = a.card; while let t = c.trail, let up = card(t.parent), mine.insert(up.id).inserted { c = up }
    if agents.values.filter({ $0.card.trying && !mine.contains($0.card.id) }).count >= Crossing.crowd { return "Irbis is trying two other questions right now" }
    if let n = share(a.card), n < Budget.least { return "the extra tokens for this question are nearly used up" }
    let t = Date().timeIntervalSince1970; if Self.onPlan(a.card), let l = store.limits, [l.five, l.week].contains(where: { w in w.map { ($0.resetsAt ?? .infinity) > t && ($0.reached || ($0.used ?? 0) > 0.8) } ?? false }) { return "less than 20% of your Claude limit is left" }
    return nil
  }
  /// What one answer may use, or nil without a limit: half of the tokens for this question, and never more than half of what the agent has. A question inside an answer lives from what that answer has left, so the whole tree stays under the one limit.
  private func share(_ c: Card) -> Int? {
    if c.trail != nil, !shows(c) { return (c.budget ?? 0) > 0 ? max(0, c.budget! - (c.usage?.total ?? 0)) / 2 : nil }
    return [Budget.extra(store.settings), c.budget ?? 0].filter { $0 > 0 }.min().map { max(1, $0 / 2) }
  }
  /// The way you follow is your agent from now on, with the budget of one.
  private func raise(_ a: Agent) { guard a.card.trail != nil, shows(a.card), let r = root(a.card.id) else { return }; let b = r.budget ?? Budget.size(store.settings), was = a.card.budget ?? 0; if b == 0 || was != 0 && was < b { set(a) { $0.budget = b; $0.near = Budget.step($0.usage?.total ?? 0, b) == .ok ? nil : true } } }
  /// An agent asked something. Unless a rule says no, it goes on with two of the answers at once, each in a copy of its own, and the one that asked rests.
  func split(_ a: Agent, _ ask: String, _ token: Int) async {
    let id = a.card.id, asked = Date().timeIntervalSince1970; func open() -> Bool { a.token == token && a.card.ask?.id == ask && !closed }
    func alone(_ why: String) { guard open() else { return }; if let i = a.asks.firstIndex(where: { $0.id == ask }) { a.asks[i].alone = why }; set(a) { $0.ask?.alone = why }; self.alone(); log(a, .info, "Irbis waits for your answer, because \(why)."); if a.card.trail != nil { rest(a) }; tell(a, .needsMe) }
    guard let q = a.card.ask?.questions, let first = q.first else { return }; if let why = Crossing.why(q) ?? Crossing.why(request: [a.card.request] + a.card.redirects) ?? crowded(a) { return alone(why) }
    do {
      try await take(a, token); guard open() else { return }; let own = a.own, card = a.card, mine = store.settings.checks[card.project], cwd = folder(a), env = try await environment(a)
      let why = try await background { () -> String? in let k = mine ?? Checks.detect(cwd), r = k.flatMap { Rerun.risk($0, cwd: cwd, root: own.worktree, env: env) }; return Crossing.why(files: card.files.flatMap { [$0.path, $0.oldPath].compactMap { $0 } }, commands: own.allow + own.approved + [k ?? ""], risk: r) }; guard open() else { return }
      if let why = why ?? crowded(a) { return alone(why) }; guard let session = card.session, let base = own.base, let result = own.result else { return alone("its work so far could not be copied") }
      var made: [Agent] = []; for o in Crossing.best(first.options) { made.append(try await side(a, o, q, session, base, result, not: made.map(\.card.face))) }
      guard open() else { for m in made { let x = m.card.id, dir = store.folder(x); try? await background { Worktree.dropRefs(own.root, id: x); try FileManager.default.removeItem(atPath: dir) } }; return }
      // From here on nothing waits, so an answer of yours finds either the agent or its ways, never half of them.
      for m in made { agents[m.card.id] = m }; a.card.fork = Fork(ways: made.map(\.card.id)); began(id, asked); rest(a); log(a, .info, "Irbis tries both: \(made.map { $0.card.trail!.name }.joined(separator: ", "))")
      for m in made { queue(m) }; pump()
    } catch { alone("its copies could not be made") }
  }
  /// Its program ends, and gives its place to others. The session and the files stay, so any answer can go on from here.
  private func rest(_ a: Agent) {
    a.token += 1; let id = a.card.id, token = a.token, r = a.run; a.run = nil; a.asks = []; a.poll?.invalidate(); a.poll = nil; set(a) { $0.ask?.parked = true; $0.action = nil; $0.doneAt = Date().timeIntervalSince1970 }
    a.parking = Task { try? await background { r?.stop(); Tracked.stop(owner: id) }; if a.token == token { settle(a) }; a.parking = nil; pump() }
  }
  /// The same agent with one answer. It may do exactly what the agent that asked was allowed to, and nothing more.
  private func side(_ a: Agent, _ o: Question.Option, _ q: [Question], _ session: String, _ base: String, _ result: String, not taken: [Cub.Cat]) async throws -> Agent {
    let c = a.card, own = a.own, id = String(UInt64.random(in: 1 << 40...UInt64.max), radix: 36), from = store.folder(c.id), to = store.folder(id), dir = (own.worktree as NSString).deletingLastPathComponent + "/" + id, at = { (f: String?) in f.map { $0.hasPrefix(from + "/") ? to + $0.dropFirst(from.count) : $0 } }
    try await background {
      try FileManager.default.createDirectory(atPath: to, withIntermediateDirectories: true); if Disk.exists(from + "/output") { try FileManager.default.copyItem(atPath: from + "/output", toPath: to + "/output") }
      for (n, v) in [("base", base), ("result", result)] { try Git.text(own.root, ["update-ref", Worktree.ref(id, n), v]) }
    }
    var n = Card(id: id, project: c.project, kind: c.kind, request: c.request, items: c.items.map { var i = $0; i.image = at(i.image); i.logFile = at(i.logFile); return i }, model: c.model, requested: c.requested, createdAt: Date().timeIntervalSince1970)
    n.reported = c.reported; n.files = c.files; n.leftOut = c.leftOut; n.redirects = c.redirects; n.issue = c.issue; n.proof = c.proof; n.visual = c.visual; n.visual?.before = at(c.visual?.before); n.port = c.port; n.budget = share(c) ?? 0
    var cub = c.cub ?? Cub(cat: c.face); cub.cat = freeCat(not: taken); n.cub = cub; n.trail = Trail(root: c.trail?.root ?? c.id, parent: c.id, question: q[0].question, answer: o.label, detail: o.description, depth: (c.trail?.depth ?? 0) + 1)
    let more = q.dropFirst().map(\.question), words = "Your question was: \(q[0].question)\nGo on with this answer: \(o.label)\(o.description.map { $0.isEmpty ? "" : ". \($0)" } ?? "")\n\nI let you try this answer in a copy of its own, \(dir), and I will look at the result before I decide. Everything you did so far is in that copy, and it is your current folder now. Work only there. Never read or change \(own.worktree) or \(c.project).\n\nFinish my request with this answer. Do not ask about this choice again."
      + (more.isEmpty ? "" : " You also asked: \(more.joined(separator: " ")) Ask that again, one question at a time, if you still need it.") + " Do nothing that cannot be taken back. When finished, reply with one short sentence saying what you changed. Do not claim tests pass."
    var p = own; p.allow = own.allow.filter { !Crossing.again($0) }; p.worktree = dir; p.base = base; p.result = result; p.message = words; p.said = ["\(q[0].question)\n\(Crossing.tidy(o.label))"]; p.resume = session; p.past = Usage(); p.spent = Usage(); p.queued = nil; p.way = Way(message: words, session: session, from: result, limit: n.budget); return Agent(n, p)
  }

  // ---- what came out ----

  /// Looks at the ways of one agent again, each time one of them moved on.
  func weigh(_ id: String) {
    guard let p = agents[id], let f = p.card.fork, !closed else { return }; defer { if let t = p.card.trail { weigh(t.parent) } }; guard f.picked == nil, p.card.ask?.parked == true else { return }
    let l = f.ways.compactMap { face($0) }.filter { agents[$0.id] != nil }, needs = l.first { $0.fork?.needs != nil || ($0.state == .needsMe && $0.ask?.rests != true && $0.ask?.kind != .question) }.map { $0.fork?.needs ?? $0.id }
    if needs != f.needs { set(p) { $0.fork?.needs = needs } }
    if l.contains(where: { [.queued, .working].contains($0.state) || $0.trying || $0.fork?.needs != nil }) || needs != nil { if f.state != .trying { set(p) { $0.fork?.state = .trying; $0.fork?.note = nil } }; return }
    guard f.state == .trying, !l.isEmpty else { return }; let a = l.compactMap { agents[$0.id] }, root = p.own.root, stamp = a.map(\.token)
    Task {
      let done = l.count == f.ways.count && l.allSatisfy { $0.state == .done }, r = a.compactMap(\.own.result), same = done && r.count == l.count ? (try? await background { Set(try r.map { try Git.text(root, ["rev-parse", $0 + "^{tree}"]) }).count == 1 }) ?? false : false
      guard agents[id] === p, p.card.fork?.picked == nil, p.card.fork?.state == .trying, a.map(\.token) == stamp, a.allSatisfy({ !$0.busy || $0.parking != nil }), !closed else { return }
      let good = l.filter { $0.state == .done && $0.sure == 2 }, bad = l.filter { $0.state == .done && $0.sure == 0 }, name = { (c: Card) in "“\(self.answer(of: c, under: id))”" }
      if same { return went(a[0], "Both answers came out the same, so Irbis went on with \(name(l[0])).") }
      if done, good.count == 1, bad.count == l.count - 1, let g = agents[good[0].id] { return went(g, "\(name(bad[0])) did not pass, so Irbis went on with \(name(good[0])).") }
      set(p) { $0.fork?.state = .ready; $0.fork?.note = done && bad.count == l.count ? "Irbis tried both answers, and neither passed." : nil }; tell(p, .ways)
      if let t = p.card.trail { weigh(t.parent) }
    }
  }
  /// The answer that leads to this card from one of the agents above it.
  private func answer(of c: Card, under id: String) -> String { var c = c, n = 0; while let t = c.trail, t.parent != id, let up = card(t.parent), n < 9 { c = up; n += 1 }; return c.trail?.name ?? c.request }
  /// Irbis itself goes on, because there is nothing left to choose.
  private func went(_ a: Agent, _ why: String) { choose(a, why); tell(a, .done) }

  // ---- your choice ----

  /// Takes this way. The others stop, and stay until you keep or toss, so you can still change your mind.
  public func pick(_ id: String) {
    guard let a = agents[id] else { return }; if let f = a.card.fork, a.card.ask == nil, f.picked != id { ended(id, .own); set(a) { $0.fork?.picked = id }; for w in f.ways { halt(w) } } // back to an answer you wrote yourself
    choose(a, nil); go(a, all: false)
  }
  func choose(_ w: Agent, _ why: String?) {
    var x = w
    while let t = x.card.trail, let p = agents[t.parent] {
      let me = x.card.id, others = p.card.fork?.ways.filter { $0 != me } ?? []; if p.card.fork?.picked != me { ended(p.card.id, why == nil ? .one : .irbis) }; set(p) { $0.fork?.picked = me; $0.fork?.state = .ready; $0.fork?.needs = nil; $0.fork?.note = why }
      for o in others { halt(o) }; halt(p.card.id, whole: false); x = p
      // What Irbis settles by itself is this one question. The one before it stays yours.
      if let why { log(p, .info, why); if let t = p.card.trail { weigh(t.parent) }; break }
    }
    raise(w)
    // Another one may stand for all of them in the list now, so each is told.
    for x in tree(w.card.id) { if let a = agents[x] { save(a) } }
  }
  /// Stops an agent and every way under it, because you went another way.
  private func halt(_ id: String, whole: Bool = true) {
    guard let a = agents[id] else { return }; a.wanted = false; if whole { for w in a.card.fork?.ways ?? [] { halt(w) } }; let off = Failure(kind: .stopped, message: "Stopped, because you went another way.")
    if a.card.state == .queued { set(a) { $0.state = .failed; $0.position = nil; $0.failure = off } } else if a.busy, a.parking == nil { Task { await stop(id); if a.card.failure?.kind == .stopped { set(a) { $0.failure = off } }; pump() } }
  }
  /// Goes on with a way that was stopped before it was finished.
  public func go(_ id: String) { if let a = agents[id] { go(a, all: true) } }
  /// One that broke by itself only goes on when you say so.
  private func go(_ a: Agent, all: Bool) {
    let was = a.wanted; a.wanted = true; guard a.card.state == .failed || (!was && a.busy) else { return }
    Task {
      while a.busy, !closed { try? await Task.sleep(nanoseconds: 20_000_000) }; guard a.wanted, !a.busy, a.card.state == .failed, let k = a.card.failure?.kind, all || [.stopped, .interrupted].contains(k) else { return }
      if let s = a.card.session { a.own.message = a.own.message ?? "You were interrupted. Continue the task from where you stopped."; a.own.resume = s } else if let w = a.own.way { a.own.message = w.message; a.own.resume = w.session }; queue(a); pump()
    }
  }
  /// An answer to an agent that rests. One of its ways, or words of your own that it goes on with itself.
  func answered(_ a: Agent, _ q: Ask, _ answers: [String: String]) {
    let id = a.card.id, one = q.questions.count == 1 ? answers[q.questions[0].question] : nil; if let one, let w = a.card.fork?.ways.first(where: { card($0)?.trail?.answer == one }) { return pick(w) }
    guard let s = a.card.session else { return }; ended(id, q.questions.allSatisfy { x in x.options.contains { $0.label == answers[x.question] } } ? .other : .own); let l = q.questions.compactMap { x in answers[x.question].map { (x.question, $0) } }; for w in a.card.fork?.ways ?? [] { halt(w) }
    set(a) { $0.ask = nil; $0.fork?.picked = id; $0.fork?.state = .ready; $0.fork?.needs = nil; $0.fork?.note = nil }; if a.card.trail != nil { choose(a, nil) }
    a.own.message = l.map { "Your question was: \($0.0)\nMy answer: \($0.1)" }.joined(separator: "\n\n") + "\n\nContinue the task with \(l.count == 1 ? "this answer" : "these answers")."; a.own.said = [l.map(\.1).joined(separator: ", ")]; a.own.resume = s
    Task { await a.parking?.value; guard agents[id] === a, !a.busy, !closed else { return }; queue(a); pump() }
  }

  // ---- afterwards ----

  /// The ways you did not take, once you kept or tossed the one you did.
  func leave(_ id: String, _ all: [String]) async { for x in all where x != id && agents[x] != nil && agents[x]?.card.state != .kept { try? await putAway(x) } }
  /// After a restart. What was being tried has stopped, and says so.
  func woken() { for a in agents.values where a.card.fork != nil && a.card.fork?.picked == nil { a.card.fork?.state = .ready; a.card.fork?.needs = nil; save(a) } }
}
