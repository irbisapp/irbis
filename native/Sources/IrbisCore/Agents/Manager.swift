import CryptoKit
import Darwin
import Foundation

public struct Problem: Error, CustomStringConvertible { public let description: String; public init(_ d: String) { description = d } }
/// Runs blocking work away from the main thread.
func background<T>(_ f: @escaping () throws -> T) async throws -> T { try await withCheckedThrowingContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(with: Result { try f() }) } } }
private func now() -> Double { Date().timeIntervalSince1970 }

/// Every card and the agent behind it. State lives on the main thread, slow work does not.
@MainActor public final class Manager {
  /// The cubs of agents you started yourself in a terminal. New agents get others.
  public var visiting: Set<Cub.Cat> = []
  final class Agent { var card: Card, own: Private, run: AgentRun?, asks: [Ask] = [], busy = false, token = 0, poll: Timer?, gate: ((Bool) -> Void)?, keys: [String: String] = [:], loop = Loop(), pause: Ask?, force = false, gates: [String: (Bool) -> Void] = [:], parking: Task<Void, Never>?, wanted = true; let web = Web(); init(_ c: Card, _ p: Private) { card = c; own = p } }
  public enum Attention { case done, failed, needsMe, stuck, budget, raced, ways }
  /// The files each race starts from, and the models that read a change right now.
  var starts: [String: Task<(String, [LeftOut]), Error>] = [:], eyes: [String: Eye] = [:]
  public let store: Store
  public var changed: ((Card) -> Void)?, removed: ((String) -> Void)?, attention: ((Card, Attention) -> Void)?, filesChanged: (() -> Void)?, limitsChanged: (() -> Void)?, note: ((Note) -> Void)?
  /// The same news for your phone, only set while that is on.
  public enum Event { case changed(Card), removed(String), attention(Card, Attention) }; var heard: ((Event) -> Void)?
  /// How each question was answered, so an answer that comes too late can say so.
  struct Settled { let yes: Bool?, at: Double }; var settled: [String: Settled] = [:]
  /// One question of one run. Tools count their questions from 1 again, so their own number could name another command later.
  func mark(_ a: Agent, _ q: Ask) -> String { Self.sum("\(a.card.id) \(a.token) \(q.id) \(q.kind) \(q.command) \(q.questions.map(\.question))") }
  private static func sum(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
  private func note(_ a: Agent, _ q: Ask, _ yes: Bool?) { if settled.count > 300 { settled = [:] }; settled[mark(a, q)] = Settled(yes: yes, at: now()) }
  /// What a way does on its own is no news, unless it needs a yes. Then the agent you see says so.
  func tell(_ a: Agent, _ x: Attention) { var c = a.card; if !shows(c) { guard x == .needsMe, c.ask?.rests != true, c.ask?.kind != .question, let r = root(c.id), shows(r) else { return }; c = r; c.ask = a.card.ask }; attention?(c, x); heard?(.attention(c, x)) }; private func drop(_ id: String) { removed?(id); heard?(.removed(id)) }
  /// Makes the page an agent looks at, and the folder with the `irbis` command. Without them agents have no browser.
  public var makePage: (() -> AgentPage)?, bin: String?; private var hub: Hub?; var tries: [String: String] = [:]; var closed: Bool { closing }
  var agents: [String: Agent] = [:]; private var closing = false, baselines: [String: Int32] = [:]
  /// True when macOS is short of memory. Tests replace it.
  var short: () -> Bool = Memory.short
  /// True while you are in another app.
  public var away: () -> Bool = { false }
  private var retry: Timer?
  public init(_ s: Store) { store = s; watchReset() }

  /// Brings every card back. A Keep that was cut off is finished or undone first, and work that was cut off is marked.
  public func restore() async {
    let bin = TossBin(home: store.home + "/cards"); try? await background { bin.purge() }
    for s in store.cards() {
      let a = Agent(s.card, s.more), id = s.card.id, dir = store.folder(id); a.card.notices = a.card.notices.map { $0.replacingOccurrences(of: "Nokto closed", with: "Irbis closed") }; let recovered = try? await background { try Keep.recover(dir) }
      // The files on disk decide whether a change is kept, not what the card last said.
      let kept = Disk.exists(dir + "/keep.json"); if a.card.state == .done, kept { a.card.state = .kept } else if a.card.state == .kept, !kept { a.card.state = .done }
      if let r = recovered, !kept { a.card.notices.append(r.isEmpty ? "Irbis closed during Keep, so nothing was kept. Your files are as they were" : "Irbis closed during Keep. You edited \(r.joined(separator: ", ")) since, so Irbis left that alone") }
      if a.card.state == .kept, now() - (a.card.decidedAt ?? now()) > 7 * 86400 { let r = a.own.root; try? await background { Worktree.dropRefs(r, id: id); if Disk.exists(dir + "/change.patch") { try bin.toss(id) } }; continue }
      if a.card.state == .working || (a.card.state == .needsMe && a.card.ask?.rests != true) || (a.card.state == .queued && a.card.trail != nil && a.card.session == nil) { try? await background { Tracked.stop(owner: id); Tracked.stop(owner: id + "-web") }; a.card.state = .failed; a.card.ask = nil; a.card.action = nil; a.card.doneAt = now(); a.card.failure = Failure(kind: .interrupted, message: "Irbis closed while this was running.") }
      if a.card.state == .queued { a.own.paused = true; if !a.card.notices.contains(Self.paused) { a.card.notices.append(Self.paused) } }
      if let p = a.card.proof, [.waiting, .before, .after].contains(p.state) { a.card.proof!.state = .unproven; a.card.proof!.note = "Irbis closed before the rerun finished" }
      if let v = a.card.visual, [.before, .after].contains(v.state) { a.card.visual!.state = .unproven; a.card.visual!.note = "Irbis closed before the pictures were taken" }
      if a.card.opinion?.state == .working { a.card.opinion = nil }
      if a.card.checks.status == .running { a.card.checks = CheckResult(); a.card.checks.note = "Irbis closed before the check finished" }
      agents[id] = a; save(a)
    }
    // A crash can leave the server of a tried version running.
    let tried = agents.values.filter { $0.card.state == .done }.compactMap { a in a.card.port.map { (a.card.id, $0) } }; Task.detached(priority: .utility) { for (id, p) in tried where Self.taken(p) { Tracked.stop(owner: id + "-web") } }
    woken(); for a in agents.values { overlaps(a) }; for s in store.tossed() { gone[s.card.id] = s }
  }
  static let paused = "Paused when Irbis closed"
  public func cards(_ project: String) -> [Card] { (agents.values.map(\.card) + gone.values.map(\.card)).filter { ($0.project == project || Remote.name(project) != nil && Remote.server($0.project) == Remote.name(project)) && shows($0) } }
  /// Tossed cards, kept for 7 days.
  private(set) var gone: [String: Store.Saved] = [:]
  /// How the questions ended that Irbis tried.
  var counted: Tally?
  var all: [Card] { agents.values.map(\.card) + gone.values.map(\.card) }
  /// Irbis's own agents of every project, tossed ones too.
  public var every: [Card] { agents.values.map(\.card) + gone.values.map(\.card) }
  /// The same, but several ways through one question count as the one agent you see.
  public var seen: [Card] { every.filter(shows) }
  /// It waited in line when Irbis closed, and may wait in line again.
  public func unpause(_ id: String) { guard let a = agents[id], a.card.state == .queued, a.own.paused else { return }; a.own.paused = false; set(a) { $0.notices.removeAll { $0 == Self.paused } }; pump() }
  public func card(_ id: String) -> Card? { agents[id]?.card ?? gone[id]?.card }
  func must(_ id: String) throws -> Agent { guard let a = agents[id] else { throw Problem("That card is gone.") }; return a }
  func save(_ a: Agent) { store.save(a.card, a.own); if !closing { changed?(a.card); heard?(.changed(a.card)) } }
  func set(_ a: Agent, _ f: (inout Card) -> Void) { let was = a.card; f(&a.card); if a.card != was { save(a); if a.card.state != was.state || a.card.ask != was.ask, let t = a.card.trail { weigh(t.parent) } } }
  func log(_ a: Agent, _ k: LogLine.Kind, _ t: String) { store.log(a.card.id, k, t) }

  // ---- starting ----

  /// Hides secrets, and moves long output and pictures into the card's folder.
  private nonisolated static func tidy(_ items: [Item], _ dir: String) throws -> [Item] {
    let out = dir + "/output"; return try items.enumerated().map { n, i in
      var i = i; i.text = Secrets.redact(i.text); i.tail = Secrets.redact(i.tail); i.html = i.html.map(Secrets.redact); i.url = i.url.map(Secrets.redact); i.steps = i.steps?.map { PageStep(click: $0.click, field: $0.field, text: $0.text.map(Secrets.redact)) }
      if i.log != nil || i.image != nil { try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) }
      if let l = i.log.map(Secrets.redact) { let f = out + "/output-\(n + 1).txt"; try l.write(toFile: f, atomically: true, encoding: .utf8); i.log = nil; i.tail = Trim.output(l); i.logFile = f }
      if let from = i.image { let f = out + "/pointed-\(UUID().uuidString.prefix(6)).png"; i.image = (try? FileManager.default.moveItem(atPath: from, toPath: f)) == nil ? nil : f }; return i }
  }
  public func start(project: String, request: String, items: [Item], model: Model, issue: Int? = nil, onto: Onto? = nil, race: String? = nil, budget: Int? = nil, cub: Cub? = nil) async throws -> Card {
    let kind = onto == nil ? Suggest.kind(request) : .fix, id = String(UInt64.random(in: 1 << 40...UInt64.max), radix: 36), dir = store.folder(id)
    let info = try await background { try RepoInfo.read(project) }; if info == nil, kind != .explain { throw Problem("Agents that edit files need a git repository.") }
    let ready = try await background { try Self.tidy(items, dir) }
    let far = Remote.server(project), work = try await background { try far.map(Remote.work) } ?? store.worktrees; if far != nil, info == nil { throw Problem("Agents on a server need a git repository.") }; if let far, Tools.find(model.tool)?.far != true { throw Problem("\(model.via ?? model.name) cannot work on \(far). Pick a model of Claude Code, Codex or OpenCode.") }
    let s = store.settings, model = s.saver && race == nil && Saver.simple(request, kind) ? Saver.lighter(store.tools.filter(\.signedIn).flatMap(\.models), than: model) ?? model : model
    let a = Agent(Card(id: id, project: project, kind: kind, request: Secrets.redact(request), items: ready, model: model, requested: model.id, createdAt: now()), Private(root: info?.root ?? project, project: project, worktree: work + "/" + id)); a.card.budget = budget ?? Budget.size(s); a.card.race = race; a.card.cub = cub.map { var c = $0.tidy; c.rule = Secrets.redact(c.rule); return c } ?? Cub(cat: freeCat()); a.card.issue = issue; a.card.onto = onto; agents[id] = a; save(a); pump(); return a.card
  }
  func pump() {
    guard !closing else { return }; retry?.invalidate(); retry = nil; let waiting = agents.values.filter { $0.card.state == .queued && !$0.own.paused }.sorted { ($0.own.queued ?? $0.card.createdAt) < ($1.own.queued ?? $1.card.createdAt) }; var held = false
    // One agent may always run, so low memory slows the queue down but never stops it.
    for a in waiting {
      let others = agents.values.filter { holds($0) && Self.onPlan($0.card) }.count, h = Self.onPlan(a.card) && !a.force ? store.limits?.hold(now(), others: others) : nil; set(a) { $0.hold = h }
      if h == nil, !held, running < store.settings.limit { if running > 0, short() { held = true } else { launch(a) } }
    }
    for (i, a) in waiting.filter({ $0.card.state == .queued }).enumerated() { set(a) { $0.position = i + 1; $0.waitsForMemory = held && $0.hold == nil } }
    if held { retry = Timer.scheduledTimer(withTimeInterval: Self.again, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.pump() } }; retry?.tolerance = 1 }
  }
  static var again = 5.0
  /// Agents that hold a place. One that waits for your answer still does.
  private var running: Int { agents.values.filter(holds).count }
  /// A paused one runs nothing, so it gives its place up.
  private func holds(_ a: Agent) -> Bool { a.card.state == .working || (a.card.state == .needsMe && a.card.ask?.rests != true) }
  /// Claude's limits say nothing about other makers' models, or about Claude through another provider.
  static func onPlan(_ c: Card) -> Bool { c.model.maker == .claude && c.model.via == nil }
  /// More places start waiting agents at once. Fewer never stop one that runs.
  public func setLimit(_ n: Int) { store.settings.agents = n; pump() }
  func queue(_ a: Agent) { a.own.queued = now(); set(a) { $0.state = .queued } }
  public func startNow(_ id: String) { if let a = agents[id], a.card.state == .queued { a.own.paused = false; a.force = true; launch(a) } }

  private struct Stale: Error {}
  func fresh(_ a: Agent, _ token: Int) throws { if a.token != token || closing { throw Stale() } }
  private func launch(_ a: Agent) {
    a.token += 1; let token = a.token, message = a.own.message, resume = a.own.resume; a.own.message = nil; a.own.resume = nil; a.own.paused = false; a.busy = true; a.asks = []; a.keys = [:]; a.loop = Loop(); a.pause = nil; a.force = false
    // A resumed session keeps counting. A new one starts from zero on top of what earlier ones used.
    if resume == nil { a.own.past = a.card.usage ?? Usage(); a.own.spent = Usage() }; before[a.card.id] = a.own.spent
    set(a) { $0.state = .working; $0.action = "Copying your files"; $0.position = nil; $0.waitsForMemory = nil; $0.hold = nil; $0.startedAt = now(); $0.doneAt = nil; $0.failure = nil; $0.conflicts = nil; $0.ask = nil; $0.notices.removeAll { $0 == Self.paused } }
    Task { do { try await work(a, token, message, resume) } catch is Stale {} catch { if a.token == token { let lost = error is Remote.Lost; if lost { a.own.message = message }; fail(a, Failure(kind: lost ? .interrupted : .git, message: "\(error)")) } } }
  }
  private var before: [String: Usage] = [:]
  private func work(_ a: Agent, _ token: Int, _ message: String?, _ resume: String?) async throws {
    await endWeb(a); let own = a.own, info = try await background { try RepoInfo.read(own.project) }; try fresh(a, token); if info == nil, Tools.find(a.card.model.tool)?.needsCopy == true { throw Problem("\(a.card.model.via ?? a.card.model.name) works only in a git project, where it gets its own copy.") }; let far = Remote.server(own.project); if far == nil || info != nil { } else { throw Problem("That folder has no git repository anymore.") }; let cwd = info == nil ? own.project : try await prepare(a, info, token)
    if let far { try await deps(a, far, token) }
    if far == nil, a.card.kind != .explain, info != nil { let m = try await background { Checks.needsModules(cwd) && !Disk.exists(cwd + "/node_modules") }; try fresh(a, token); if m { set(a) { $0.action = "Copying dependencies" }; _ = try await background { try Clone.modules(from: own.root, to: own.worktree) }; try fresh(a, token) } }
    let moved = far != nil ? nil : try await reservePort(a, token)
    if info != nil, a.card.proof == nil, a.card.files.isEmpty { try await proveBefore(a, token) }
    if far == nil, info != nil, a.card.visual == nil, a.card.files.isEmpty { try await lookBefore(a, token) }
    let sees = browser(a)
    let env = try await environment(a), mine = store.settings.checks[a.card.project], check = try await background { try mine ?? (far == nil ? Checks.detect(cwd) : nil) }; try fresh(a, token); let asks = Tools.find(a.card.model.tool)?.asks ?? true; let seen = try await sent(a.card, far); try fresh(a, token); var prompt = Prompt.build(seen, check: check, browser: sees, asks: asks, chooses: tries(a))
    if let message {
      let c = seen; prompt = resume != nil ? message + (moved.map { "\n\nIf you start a dev server, use port \($0) now. The earlier port is taken." } ?? "") : Prompt.build(c, request: message, check: check, browser: sees, asks: asks) + "\n\nEarlier request, already worked on in this folder: \(c.request)" + (c.summary.map { "\nWhat was done so far: \($0)" } ?? "") + (c.files.isEmpty ? "" : "\nFiles changed so far: \(c.files.prefix(40).map(\.path).joined(separator: ", "))")
    }
    for t in a.own.said ?? [message ?? a.card.request] { log(a, .you, t) }; a.own.said = nil; set(a) { $0.action = "Starting" }; guard let tool = Tools.find(a.card.model.tool) else { throw Problem("\(a.card.model.name) is no longer available.") }
    let out = store.folder(a.card.id) + "/output"; if sees { try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) }; let o = RunOptions(owner: a.card.id, cwd: Remote.plain(cwd), prompt: prompt, model: a.card.requested, readOnly: a.card.kind == .explain, resume: resume, folders: far != nil ? Array(Set(seen.items.flatMap { [$0.image, $0.logFile].compactMap { $0 } }.map { ($0 as NSString).deletingLastPathComponent })) : Disk.exists(out) ? [out] : [], env: env, images: far != nil ? [] : a.card.items.compactMap(\.image).filter(Disk.exists), personal: far == nil && store.settings.personal, far: far, fork: resume != nil && resume == a.own.way?.session)
    let run = try await background { try tool.start(o) { e in DispatchQueue.main.async { [weak self, weak a] in MainActor.assumeIsolated { if let self, let a, a.token == token { self.handle(a, e, cwd, token) } } } } }
    guard a.token == token, !closing else { try? await background { run.stop() }; return }; a.run = run; for e in early.removeValue(forKey: a.card.id) ?? [] { answerEarly(a, e) }
    if info != nil, a.card.kind != .explain { a.poll = Timer.scheduledTimer(withTimeInterval: far == nil ? 2 : 5, repeats: true) { [weak self, weak a] _ in MainActor.assumeIsolated { if let self, let a { self.look(a, token) } } }; a.poll?.tolerance = 0.5 }
  }
  /// Decisions made before the tool's handle arrived.
  private var early: [String: [(String, Bool, String?)]] = [:]
  private func answerEarly(_ a: Agent, _ e: (String, Bool, String?)) { a.run?.decide(e.0, allow: e.1, note: e.2) }
  private func reply(_ a: Agent, _ id: String, _ yes: Bool, _ note: String? = nil) { if a.run != nil { a.run?.decide(id, allow: yes, note: note) } else { early[a.card.id, default: []].append((id, yes, note)) } }

  /// Makes the agent's own copy, or finds the one it already has. Returns the folder to work in.
  func prepare(_ a: Agent, _ info: RepoInfo?, _ token: Int) async throws -> String {
    let own = a.own, id = a.card.id, onto = a.card.onto, saved = store.folder(id) + "/change.patch", shared = Disk.has(own.worktree + "/.git") ? nil : try await common(a)
    let made = try await background { () throws -> (String, [LeftOut])? in
      if Disk.exists(own.worktree + "/.git") { return nil }
      if let b = own.base, try Git.raw(own.root, ["cat-file", "-e", b]).code == 0 { try Worktree.add(own.root, dir: own.worktree, commit: own.result ?? b); return nil }
      let s = try onto.map { try Worktree.branch(own.root, id: id, $0) } ?? shared.map { try Git.text(own.root, ["update-ref", Worktree.ref(id, "base"), $0.0]); return (base: $0.0, leftOut: $0.1) } ?? Worktree.snapshot(own.root, id: id); try Worktree.add(own.root, dir: own.worktree, commit: s.base)
      if let p = FileManager.default.contents(atPath: saved), !p.isEmpty, try Git.raw(own.worktree, ["apply", "--binary", "--whitespace=nowarn", "-"], input: p).code != 0 { throw Problem("The saved change no longer fits your current files.") }
      return s
    }
    try fresh(a, token)
    if let made {
      a.own.base = made.0; a.own.result = nil; var n = a.card.notices; func note(_ s: String) { if !n.contains(s) { n.append(s) } }
      if let o = info?.operation { note("Started during a \(o), so files may hold conflict markers") }; if info?.submodules == true { note("Submodules are empty in this copy") }; if info?.detached == true { note("Your repository is on a detached HEAD") }
      a.card.leftOut = made.1; a.card.notices = n; save(a)
    }
    return folder(a)
  }
  /// Dependencies on a server, and first the copies of agents you were done with while there was no connection.
  func deps(_ a: Agent, _ far: String, _ token: Int) async throws {
    let own = a.own, home = Self.home(own, store), old = (agents.values.filter { [.kept, .tossed].contains($0.card.state) }.map(\.own) + gone.values.map(\.more)).filter { Remote.server($0.worktree) == far && $0.worktree != own.worktree }
    let had = try await background { () throws -> Bool in
      if !old.isEmpty { let there = Set(String(decoding: try Remote.must(far, "ls -1 \(Remote.quoted(Remote.plain(home)))"), as: UTF8.self).split(separator: "\n").map(String.init)); for o in old where there.contains((o.worktree as NSString).lastPathComponent) { try? Worktree.remove(o.root, dir: o.worktree, home: home) } }
      return try Remote.modules(far, from: Remote.plain(own.root), to: Remote.plain(own.worktree)) }; try fresh(a, token)
    if !had { let n = "Dependencies are too large to copy, so checks may not run"; if !a.card.notices.contains(n) { set(a) { $0.notices.append(n) } } }
  }
  /// What you pointed at, with its files where the agent can open them.
  private func sent(_ c: Card, _ far: String?) async throws -> Card {
    guard let far, c.items.contains(where: { $0.image != nil || $0.logFile != nil }) else { return c }; var c = c, l = c.items; l = try await background { try l.map { i in var i = i; i.image = try i.image.map { try Remote.send($0, to: far) }; i.logFile = try i.logFile.map { try Remote.send($0, to: far) }; return i } }; c.items = l; return c
  }
  /// The only folder whose children Irbis may remove: its own here, or the one it made on that server.
  nonisolated static func home(_ o: Private, _ mine: String) -> String { Remote.split(o.worktree).map { Remote.room($0.server) + ($0.path as NSString).deletingLastPathComponent } ?? mine }
  static func home(_ o: Private, _ s: Store) -> String { home(o, s.worktrees) }
  func folder(_ a: Agent) -> String { if let f = Remote.split(a.own.project) { let r = Disk.relative(f.path, to: Remote.plain(a.own.root)) ?? ""; return r.isEmpty ? a.own.worktree : a.own.worktree + "/" + r }; let p = Disk.real(a.own.project) ?? a.own.project, r = Disk.relative(p, to: a.own.root) ?? ""; return r.isEmpty ? a.own.worktree : a.own.worktree + "/" + r }
  /// Commands and servers run in the copy of an agent that lives inside the fence stay inside it too. It could have written them.
  func fence(_ a: Agent) -> String? { Tools.find(a.card.model.tool)?.needsCopy != false ? a.own.worktree : nil }
  func environment(_ a: Agent) async throws -> [String: String] {
    if a.own.project.hasPrefix("ssh://") { return Policy.noPush.merging(["GIT_TERMINAL_PROMPT": "0", "IRBIS_WORKTREE": Remote.plain(a.own.worktree)]) { $1 } }
    let own = a.own, port = a.card.port, bin = bin, key = a.web.key, at = browser(a) ? hub?.path : nil; return try await background { var e = Checks.environment(LoginEnv.get(), project: own.project); e.merge(Policy.noPush) { $1 }; e["GIT_TERMINAL_PROMPT"] = "0"; e["IRBIS_WORKTREE"] = own.worktree; if let port { e["PORT"] = String(port) }; if let at, let bin { e["PATH"] = bin + ":" + (e["PATH"] ?? "/usr/bin:/bin"); e["IRBIS_BROWSER"] = at; e["IRBIS_BROWSER_KEY"] = key }; return e }
  }
  /// True when this agent can use `irbis browser`.
  private func browser(_ a: Agent) -> Bool { guard Remote.server(a.own.project) == nil, makePage != nil, bin != nil, a.card.kind != .explain, a.own.base != nil, Tools.find(a.card.model.tool)?.browser != false else { return false }; if hub == nil { hub = Hub { [weak self] q in await self?.answer(q) ?? .init(false, "Irbis is closing.") } }; return hub != nil }
  /// Every unfinished card has a port of its own. Returns the new port when an earlier one had to change.
  func reservePort(_ a: Agent, _ token: Int) async throws -> Int? {
    let was = a.card.port; func others() -> Set<Int> { Set(agents.values.filter { $0 !== a && $0.card.state != .kept }.compactMap(\.card.port)) }
    while true {
      let used = others(), p = try await background { () throws -> Int in if let was, !used.contains(was), !Self.taken(was) { return was }; return try Self.freePort(used) }; try fresh(a, token)
      // Another agent may have taken it while this one was looking.
      if !others().contains(p) { a.card.port = p; save(a); return was != nil && was != p ? p : nil }
    }
  }
  /// Asks by connecting, so Irbis itself never listens.
  private nonisolated static func freePort(_ used: Set<Int>) throws -> Int {
    for p in 4310..<4900 where !used.contains(p) && !taken(p) { return p }
    throw Problem("No free port was found.")
  }
  /// Dev servers listen on 127.0.0.1, on ::1, or on both. One that is too busy to answer lets the connection time out, and still has the port.
  nonisolated static func taken(_ p: Int) -> Bool {
    var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = UInt16(p).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var b = sockaddr_in6(); b.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); b.sin6_family = sa_family_t(AF_INET6); b.sin6_port = UInt16(p).bigEndian; b.sin6_addr = in6addr_loopback
    func open<T>(_ family: Int32, _ v: inout T) -> Bool { let s = socket(family, SOCK_STREAM, 0); guard s >= 0 else { return false }; defer { close(s) }; return withUnsafePointer(to: &v) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<T>.size)) } } == 0 || errno == ETIMEDOUT }
    return open(AF_INET, &a) || open(AF_INET6, &b)
  }

  // ---- proof and checks: the agent's word is never used ----

  /// True when this command may run now. Asks you when it could reach something real.
  private func allowed(_ a: Agent, _ command: String, _ cwd: String, _ why: String, _ token: Int) async throws -> Bool {
    let root = a.own.worktree, env = try await environment(a), risk = try await background { Remote.server(root).map { "It runs on \($0)" } ?? Rerun.risk(command, cwd: cwd, root: root, env: env) }; try fresh(a, token)
    guard let risk, !a.own.approved.contains(command) else { return true }
    a.asks = [Ask(id: "rerun-\(UUID().uuidString)", kind: .rerun, command: Secrets.redact(command), reason: why, risk: Secrets.redact(risk))]
    let yes = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in a.gate = { a.gate = nil; c.resume(returning: $0) }; show(a) }; try fresh(a, token)
    log(a, .info, "\(yes ? "Allowed" : "Skipped") running: \(command)"); if yes { a.own.approved.append(command); save(a) }; return yes
  }
  /// Runs the pointed-at command before any edit, so there is something to compare the fix with.
  private func proveBefore(_ a: Agent, _ token: Int) async throws {
    guard a.card.kind != .explain, let e = a.card.items.first(where: { $0.kind == .error && !($0.command ?? "").isEmpty }), let typed = e.command else { return }
    let own = a.own, seen = Proof.Seen(exitCode: e.exitCode ?? -1, title: e.title ?? e.text.components(separatedBy: "\n")[0], test: e.test, file: e.path), at = Remote.split(own.root), home = at == nil ? LoginHome.path : Remote.plain(own.worktree).components(separatedBy: "/.nokto/work/")[0]; let inside: String?
    if let at, let f = e.cwd { inside = try await background { try Remote.real(at.server, f) }.flatMap { Disk.relative($0, to: at.path) }; try fresh(a, token) } else { inside = e.cwd.flatMap(Disk.real).flatMap { Disk.relative($0, to: own.root) } }
    let command = Rerun.retarget(Rerun.retarget(typed, root: Remote.plain(own.project), worktree: Remote.plain(folder(a)), home: home), root: Remote.plain(own.root), worktree: Remote.plain(own.worktree), home: home); var p = Proof(state: .waiting, command: command, folder: inside ?? "", seen: seen)
    func skip(_ n: String) { p.state = .unproven; p.note = n; set(a) { $0.proof = p } }
    guard let inside else { return skip("This command ran outside the project, so Irbis did not run it again") }; guard let c = e.exitCode else { return skip("The command was still running, so Irbis did not run it again") }; if c == 130 { return skip("You stopped this command, so Irbis did not run it again") }
    let cwd = inside.isEmpty ? own.worktree : own.worktree + "/" + inside; guard try await background({ Disk.exists(cwd) }) else { return skip("That folder is not part of the agent's copy") }
    set(a) { $0.proof = p }; guard try await allowed(a, command, cwd, "Run your command again to prove the fix?", token) else { return skip("You chose not to run this command again") }
    p.state = .before; set(a) { $0.action = "Reproducing the error"; $0.proof = p }; let (facts, whole) = try await rerun(a, p, token)
    // Whatever that run wrote is not the agent's work.
    try await background { try Self.reset(own.worktree, to: "HEAD") }; try fresh(a, token)
    p.before = facts; (p.state, p.note) = Proof.judge(before: facts, output: whole, seen: seen); set(a) { $0.proof = p }
  }
  /// Puts the copy back to a known state. Dependencies stay.
  nonisolated static func reset(_ dir: String, to commit: String, keep: [String] = []) throws { try Git.text(dir, ["read-tree", "--reset", "-u", commit]); try Git.text(dir, ["clean", "-fdq", "-e", "node_modules"] + keep.flatMap { ["-e", "/" + $0] }) }
  private func proveAfter(_ a: Agent, _ token: Int) async throws {
    guard var p = a.card.proof, let b = p.before, p.state != .notReproduced else { return }; p.after = nil; p.note = nil
    if a.card.files.isEmpty { p.state = .broken; p.note = "No files were changed"; set(a) { $0.proof = p }; return }
    let cwd = p.folder.isEmpty ? a.own.worktree : a.own.worktree + "/" + p.folder
    // The change may have turned a harmless command into one that is not.
    guard try await allowed(a, p.command, cwd, "Run your command again after the change?", token) else { p.state = .unproven; p.note = "You chose not to run it after the change"; set(a) { $0.proof = p }; return }
    p.state = .after; set(a) { $0.action = "Rerunning your command"; $0.proof = p }; let (facts, whole) = try await rerun(a, p, token)
    p.after = facts; (p.state, p.note) = Proof.judge(after: facts, output: whole, before: b, seen: p.seen); set(a) { $0.proof = p }
  }
  private func rerun(_ a: Agent, _ p: Proof, _ token: Int) async throws -> (RunFacts, String) {
    let cwd = p.folder.isEmpty ? a.own.worktree : a.own.worktree + "/" + p.folder, env = try await environment(a), fence = fence(a), id = a.card.id, t = now(); try fresh(a, token); log(a, .info, "Irbis is running again: \(p.command)")
    let r = try await background { Shell.run(p.command, cwd: cwd, env: env, owner: id, shell: "/bin/zsh", timeout: 120, fence: fence) }; try fresh(a, token)
    let o = String(Trim.output(Secrets.redact(r.output), max: 400).prefix(60_000)); log(a, r.code == 0 ? .output : .error, "\(o)\nExit code \(r.code)"); return (RunFacts(exitCode: r.code, output: o, ms: Int((now() - t) * 1000), timedOut: r.timedOut), r.output) // judged on everything, saved short
  }
  private func check(_ a: Agent, _ cwd: String, _ token: Int) async throws {
    let id = a.card.id, own = a.own, diff = store.folder(id) + "/change.diff", files = a.card.files; var c = CheckResult(); c.warnings = try await background { Checks.weakened(Disk.read(diff, max: 20_000_000) ?? "") }; try fresh(a, token)
    func none(_ n: String) { c.status = .none; c.note = n; set(a) { $0.checks = c } }; if files.isEmpty { return none("No files changed") }
    let sub = Disk.relative(cwd, to: own.worktree) ?? "", changed = files.filter { $0.status != .deleted }.compactMap { Disk.relative($0.path, to: sub).flatMap { $0.isEmpty ? nil : $0 } ?? (sub.isEmpty ? $0.path : nil) }
    let mine = store.settings.checks[a.card.project]; let found = try await background { () -> (String, Bool)? in if let f = Remote.split(cwd) { let d = try Remote.check(f.server, f.path); return mine.map { ($0, true) } ?? d.map { ($0.command, $0.ready) } }; if let mine { return (mine, true) }; guard let all = Checks.detect(cwd) else { return nil }; let ready = !Checks.needsModules(cwd) || Disk.exists(cwd + "/node_modules") || !["npm", "pnpm", "yarn", "bun", "npx"].contains(all.components(separatedBy: " ")[0]); return ((try? Checks.narrow(cwd, all, changed)) ?? all, ready) }; try fresh(a, token)
    guard let (command, ready) = found else { return none("No check command found for this project") }; guard ready else { return none("Dependencies are not installed in your project, so the check could not run") }
    guard try await allowed(a, command, cwd, "Run this check on the change?", token) else { return none("You chose not to run \(command)") }
    c.status = .running; c.command = command; set(a) { $0.action = "Running \(command)"; $0.checks = c }; log(a, .info, "Irbis is checking: \(command)"); let env = try await environment(a), fence = fence(a)
    let r = try await background { Shell.run(command, cwd: cwd, env: env, owner: id, fence: fence) }; try fresh(a, token)
    let o = String(Secrets.redact(r.output).suffix(60_000)); log(a, r.code == 0 ? .output : .error, "\(o)\nExit code \(r.code)"); c.status = r.code == 0 ? .passed : .failed; c.exitCode = r.code; c.output = o
    if r.code != 0, let base = own.base {
      set(a) { $0.action = "Checking whether it failed before" }; let key = base + "\0" + command, home = Self.home(own, store), dir = home + "/" + id + "-before"
      if baselines[key] == nil { baselines[key] = try await background { defer { try? Worktree.remove(own.root, dir: dir, home: home) }; try Worktree.add(own.root, dir: dir, commit: base); let at = sub.isEmpty ? dir : dir + "/" + sub; if let n = Remote.server(own.root) { _ = try Remote.modules(n, from: Remote.plain(own.root), to: Remote.plain(dir)) } else if Checks.needsModules(at) { _ = try Clone.modules(from: own.root, to: dir) }; return Shell.run(command, cwd: at, env: env, owner: id, timeout: 180, fence: fence == nil ? nil : dir).code }; try fresh(a, token) }
      c.failedBefore = baselines[key] != 0
    }
    set(a) { $0.checks = c }
  }

  // ---- while running ----

  private func handle(_ a: Agent, _ e: AgentEvent, _ cwd: String, _ token: Int) {
    switch e {
    case .session(let s): a.card.session = s; save(a)
    case .model(let id):
      let was = a.card.model, known = store.tools.flatMap(\.models).first { $0.tool == was.tool && $0.id == id }, m = known ?? (id == was.id ? was : Model(tool: was.tool, id: id, name: id.components(separatedBy: "/").last!, via: was.via, billing: was.billing))
      if a.card.reported, was.id != id { log(a, .info, "Model changed from \(was.name) to \(m.name)") }; set(a) { $0.model = m; $0.reported = true }
    case .action(let t): if a.card.state == .working { set(a) { $0.action = Secrets.redact(t) } }
    case .text(let t): log(a, .text, t); case .log(let k, let t): log(a, k, t)
    case .usage(let u, let session):
      let b = before[a.card.id] ?? Usage(), s = session ? u : Usage(input: b.input + u.input, output: b.output + u.output, cost: b.cost), p = a.own.past; a.own.spent = s
      set(a) { let w = $0.usage; $0.usage = Usage(input: max(w?.input ?? 0, p.input + s.input), output: max(w?.output ?? 0, p.output + s.output), cost: s.cost.map { $0 + (p.cost ?? 0) } ?? w?.cost, context: u.context ?? w?.context, window: u.window ?? w?.window ?? store.settings.windows[$0.model.id]) }; if let w = u.window, store.settings.windows[a.card.model.id] != w { store.settings.windows[a.card.model.id] = w }; spend(a)
    case .limits(let i): got(i)
    case .step(let s): if a.pause == nil, let why = a.loop.see(s) { a.pause = Ask(id: "pause-\(token)", kind: .stuck, reason: Secrets.redact(why)) }
    case .boundary: if a.pause != nil, a.asks.isEmpty, a.run != nil { Task { await pause(a) } }
    case .permission(let id, let command, let reason):
      let tree = Remote.plain(a.own.worktree), far = Remote.server(a.own.project)
      if browser(a), Browse.plain(bareCommand(command, cwd)) { return reply(a, id, true) }
      let v = Policy.judge(command, worktree: tree), bare = bareCommand(command, cwd)
      if v.blocked { log(a, .error, "Blocked: \(command)\n\(v.reason ?? "")"); set(a) { let n = "Blocked \(bare.prefix(80))"; if !$0.notices.contains(n) { $0.notices.append(n) } }; return reply(a, id, false, v.reason) }
      if store.settings.personal || far != nil, Policy.reads(bare, worktree: tree) { log(a, .info, "Allowed: \(command)"); return reply(a, id, true) }
      let key = Policy.repeatable(command, worktree: tree); if let key, a.own.allow.contains(key) { log(a, .info, "Allowed: \(command)"); return reply(a, id, true) }
      let own = a.own, proof = a.card.proof
      Task { // the project's own check, and the proven command, need no question when they are harmless
        let env = try await environment(a), mine = store.settings.checks[a.card.project], sees = browser(a), free = far != nil ? false : try await background {
          let check = mine ?? Checks.detect(cwd), own1 = { (c: String) in (c == check || (c == proof?.command && Disk.resolve(own.worktree, proof!.folder) == cwd)) && (own.approved.contains(c) || Rerun.risk(c, cwd: cwd, root: own.worktree, env: env) == nil) }; if own1(bare) { return true }
          // Several of them in one line are as harmless as each one alone: its own check, looking at files of its copy, and its own page.
          return v == Verdict(blocked: false) && Policy.parts(bare)?.allSatisfy { own1($0) || sees && Browse.plain($0) || Policy.reads($0, worktree: tree) } == true
        }; guard a.token == token else { return }
        if let key, a.own.allow.contains(key) { log(a, .info, "Allowed: \(command)"); return reply(a, id, true) } // allowed while this one was being looked at
        if free { log(a, .info, "Allowed: \(command)"); return reply(a, id, true) }
        a.asks.append(Ask(id: id, kind: .permission, command: Secrets.redact(command), reason: reason, risk: v.risk ?? far.map { "It runs on \($0), as you" }, canAlwaysAllow: key != nil)); a.keys[id] = key; show(a)
      }
    case .own(let id, let key, let text, let reason):
      if a.own.allow.contains(key) { log(a, .info, "Allowed: \(text)"); return reply(a, id, true) }
      a.asks.append(Ask(id: id, kind: .permission, command: Secrets.redact(text), reason: reason, risk: key.hasPrefix("mcp__") ? "It runs as you, outside the worktree" : nil, canAlwaysAllow: true, own: true)); a.keys[id] = key; show(a)
    case .question(let id, let q): a.asks.append(Ask(id: id, kind: .question, questions: q)); if a.asks.count == 1, tries(a) { show(a, quiet: true); Task { await split(a, id, token) } } else { show(a) }
    case .failed(let f): let t = token; a.poll?.invalidate(); Task { try? await take(a, t); guard a.token == t else { return }; log(a, .error, f.message); fail(a, Failure(kind: f.kind, message: f.message, output: f.output.map(Secrets.redact))) }
    case .done(let s): Task { do { try await finish(a, s, cwd, token) } catch is Stale {} catch { if a.token == token { fail(a, Failure(kind: error is Remote.Lost ? .interrupted : .git, message: "\(error)")) } } }
    }
  }
  private func bareCommand(_ c: String, _ cwd: String) -> String { c.replacingOccurrences(of: "cd \(Remote.plain(cwd)) && ", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }

  // ---- guardrails ----

  func got(_ info: [String: Any]) { took(Limits.read(info, at: now(), before: store.limits)) }
  /// The same limits, heard from Claude Code in one of your terminals.
  public func terminal(_ d: Data, at: Double) { took(Limits.terminal(d, at: at, before: store.limits)) }
  private func took(_ l: Limits?) {
    let was = store.limits; guard let l, l != was else { return }; store.limits = l; limitsChanged?(); watchReset()
    for c in Limits.crossed(was, l) { note?(Note(.limits, "Claude's \(c.name) is \(c.now)", c.at == 75 && !store.settings.saver ? "Saver mode can make it last longer." : "New Claude agents start one at a time.")) }; pump()
  }
  private var reset: Timer?
  /// The next moment a limit starts over. Looks again every 10 minutes, because a Mac that slept wakes up late.
  private func watchReset() {
    reset?.invalidate(); reset = nil; let t = now(), rows = store.limits?.rows(t).filter { !$0.over && $0.resetsAt != nil } ?? []; guard let next = rows.min(by: { $0.resetsAt! < $1.resetsAt! }), !closing else { return }
    reset = Timer.scheduledTimer(withTimeInterval: min(600, next.resetsAt! - t + 1), repeats: false) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; if now() >= next.resetsAt! { self.limitsChanged?(); if next.tone >= .warn { self.note?(Note(.limits, "Claude's \(next.long.lowercased()) has reset", "Waiting agents can start again.")) }; self.pump() }; self.watchReset() } }; reset?.tolerance = 1
  }
  private func spend(_ a: Agent) {
    guard let b = a.card.budget, a.run != nil else { return }; let s = Budget.step(a.card.usage?.total ?? 0, b); guard s != .ok else { return }
    if a.card.near != true { set(a) { $0.near = true }; if s == .near { tell(a, .budget) } }
    if s == .over, a.pause == nil { a.pause = Ask(id: "pause-\(a.token)", kind: .budget, reason: a.card.trail != nil && !shows(a.card) ? "It reached its limit of \(Budget.name(b)) extra tokens. This is how far it got." : "It used its budget of \(Budget.name(b)) tokens. Its work so far is safe.") }
  }
  /// Stops between tool calls. Files and the session stay, so it can pick up again.
  private func pause(_ a: Agent) async {
    guard let p = a.pause, let r = a.run else { return }; a.pause = nil; a.token += 1; let token = a.token, id = a.card.id; a.run = nil; a.poll?.invalidate(); a.poll = nil; set(a) { $0.action = "Pausing" }
    try? await background { r.stop(); Tracked.stop(owner: id) }; try? await take(a, token); guard a.token == token, !closing else { return }
    settle(a); log(a, .info, "Paused. \(p.reason ?? "")"); set(a) { $0.state = .needsMe; $0.action = nil; $0.doneAt = now(); $0.ask = p }; overlaps(a); tell(a, p.kind == .stuck ? .stuck : .needsMe); pump()
  }
  public enum Next { case go, wrap, stop }
  /// What you chose for a paused agent.
  public func unpause(_ id: String, _ n: Next) async {
    guard let a = agents[id], !a.busy, let p = a.card.ask, p.paused else { return }
    if n == .stop {
      a.busy = true; a.token += 1; let t = a.token; set(a) { $0.state = .working; $0.action = "Finishing up"; $0.ask = nil }
      do { try await finish(a, "Stopped early. This is what it had so far.", a.own.base == nil ? a.own.project : folder(a), t) } catch is Stale {} catch { if a.token == t { fail(a, Failure(kind: .git, message: "\(error)")) } }; return
    }
    if p.kind == .budget { more(a, wrap: n == .wrap) }; a.own.resume = a.card.session
    a.own.message = n == .wrap ? "Wrap up now. Do not start anything new. Leave the files in a working state, then reply with one short sentence on what is done and what is left." : p.kind == .stuck ? "I paused you because you were repeating the same step. Do not repeat it. Step back and try a different approach, or say plainly what is blocking you." : "Continue the task from where you stopped."
    set(a) { $0.ask = nil }; queue(a); pump()
  }
  /// A fresh budget on top of what was used.
  func more(_ a: Agent, wrap: Bool = false) { let n = shows(a.card) ? Budget.size(store.settings) : a.own.way?.limit ?? Budget.size(store.settings), used = a.card.usage?.total ?? 0; a.card.near = nil; if a.card.budget != 0 { a.card.budget = n == 0 ? 0 : used + (wrap ? n / 4 : n) } }
  public func setBudget(_ id: String, _ n: Int) { guard let a = agents[id] else { return }; set(a) { $0.budget = n; $0.near = Budget.step($0.usage?.total ?? 0, n) == .ok ? nil : true }; if a.pause?.kind == .budget { a.pause = nil }; spend(a) }
  public func setSaver(_ on: Bool) { store.settings.saver = on; pump() }
  /// Moves waiting or failed work to another model. Files so far stay.
  public func move(_ id: String, to m: Model) throws {
    let a = try must(id); guard !a.busy, a.card.state == .queued || a.card.state == .failed else { throw Problem("Only waiting or failed work can change models.") }
    if a.card.session != nil || a.card.state == .failed { a.own.message = a.own.message ?? "Continue the task. Another model started it, and its files are already here." }; a.own.resume = nil
    set(a) { $0.model = m; $0.requested = m.id; $0.reported = false; $0.session = nil; $0.failure = nil; $0.hold = nil }; if a.card.state != .queued { queue(a) }; pump()
  }
  /// The next message starts a new session that is told the request and what was done, not the whole history.
  public func freshSession(_ id: String) throws { let a = try must(id); guard !a.busy else { return }; a.own.resume = nil; set(a) { $0.session = nil; $0.usage?.context = nil } }
  /// Asks the tool to shorten its own memory of the session. Only when you ask for it.
  public func compact(_ id: String) async throws {
    let a = try must(id); guard !a.busy, a.card.state == .done || a.card.state == .needsMe, let s = a.card.session, Self.onPlan(a.card), let tool = Tools.find(a.card.model.tool) else { throw Problem("This agent cannot be compacted right now.") }
    let was = a.card; a.token += 1; let token = a.token; a.busy = true; before[id] = a.own.spent; set(a) { $0.state = .working; $0.action = "Compacting"; $0.ask = nil }
    func back() { set(a) { $0.state = was.state; $0.action = was.action; $0.ask = was.ask; $0.doneAt = was.doneAt } }
    do {
      let own = a.own, info = try await background { try RepoInfo.read(own.project) }, cwd = info == nil || a.card.kind == .explain ? own.project : try await prepare(a, info, token), env = try await environment(a); try fresh(a, token)
      let o = RunOptions(owner: id, cwd: Remote.plain(cwd), prompt: "/compact", model: a.card.requested, readOnly: true, resume: s, folders: [], env: env, far: Remote.server(own.project))
      try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
        var open = true; func end(_ e: Error?) { guard open else { return }; open = false; if let e { c.resume(throwing: e) } else { c.resume() } }
        a.gate = { _ in end(Stale()) }; DispatchQueue.main.asyncAfter(deadline: .now() + 180) { end(Problem("Compacting took too long.")) }
        DispatchQueue.global(qos: .userInitiated).async {
          let r = Result { try tool.start(o) { e in DispatchQueue.main.async { MainActor.assumeIsolated { guard a.token == token else { return }; switch e { case .usage: self.handle(a, e, cwd, token); case .limits(let i): self.got(i); case .permission(let q, _, _): self.reply(a, q, false); case .done: end(nil); case .failed(let f): end(Problem(f.message)); default: break } } } } }
          DispatchQueue.main.async { MainActor.assumeIsolated { switch r { case .success(let v): if a.token == token, open { a.run = v } else { DispatchQueue.global().async { v.stop() } }; case .failure(let e): end(e) } } }
        }
      }
      a.gate = nil; let r = a.run; a.run = nil; try? await background { r?.stop() }; try fresh(a, token); a.busy = false; a.card.usage?.context = nil; log(a, .info, "Compacted the session"); back(); pump()
    } catch { a.gate = nil; let r = a.run; a.run = nil; try? await background { r?.stop() }; if a.token == token { a.busy = false; back(); pump() }; if !(error is Stale) { throw error } }
  }

  /// Done. Messages that waited for this go out now, so there is nothing to look at yet.
  private func landed(_ a: Agent) { if a.card.outbox?.isEmpty == false, (try? deliver(a)) != nil { return }; if !finished(a) { tell(a, .done) } }

  func show(_ a: Agent, quiet: Bool = false) { let first = a.card.ask == nil && !a.asks.isEmpty; set(a) { if let q = a.asks.first { $0.state = .needsMe; $0.ask = q } else { $0.state = .working; $0.ask = nil; $0.action = "Working" } }; if first, !quiet { tell(a, .needsMe) } }
  public enum Decision { case once, always, deny }
  public func decide(_ id: String, _ ask: String, _ d: Decision) {
    guard let a = agents[id], let q = a.asks.first(where: { $0.id == ask }) else { return }; a.asks.removeAll { $0.id == ask }; a.card.ask = nil; note(a, q, d != .deny)
    if q.kind == .rerun || q.kind == .site { let g = a.gates.removeValue(forKey: ask) ?? a.gate; show(a); g?(d != .deny); return }
    let key = a.keys.removeValue(forKey: ask); log(a, .info, "\(d == .deny ? "Denied" : d == .always ? "Allowed for this agent" : "Allowed"): \(q.command)"); reply(a, ask, d != .deny)
    if d == .always, q.canAlwaysAllow, let key {
      if !a.own.allow.contains(key) { a.own.allow.append(key) }; save(a)
      // The same kind of command may already be waiting behind this one.
      for o in a.asks where o.kind == .permission && o.canAlwaysAllow && a.keys[o.id] == key { a.asks.removeAll { $0.id == o.id }; a.keys[o.id] = nil; log(a, .info, "Allowed: \(o.command)"); reply(a, o.id, true) }
    }
    show(a)
  }
  /// The first answer counts. One that comes later, such as from a phone that still shows the question, changes nothing, unless you changed your mind on purpose.
  public func answer(_ id: String, _ ask: String, _ answers: [String: String], again: Bool = false) { if let a = agents[id], let q = a.card.ask, q.id == ask, q.parked == true { guard again || a.card.fork?.picked == nil else { return }; note(a, q, nil); return answered(a, q, answers) }; guard let a = agents[id], let q = a.asks.first(where: { $0.id == ask }) else { return }; a.asks.removeAll { $0.id == ask }; a.card.ask = nil; note(a, q, nil); log(a, .you, answers.values.joined(separator: ", ")); a.run?.answer(ask, answers); show(a) }

  private func look(_ a: Agent, _ token: Int) {
    guard let b = a.own.base else { return }; let d = a.own.worktree
    Task { guard let n = try? await background({ try Worktree.live(d, base: b) }), a.token == token, a.busy, a.poll != nil else { return }; if n != a.card.files.map(\.path) { set(a) { $0.files = n.map { FileChange(path: $0, oldPath: nil, status: .modified, additions: 0, deletions: 0, binary: false) } } }; overlaps(a) }
  }
  /// Marks cards that edit the same file of the same repository. A finished card counts until it is kept or tossed.
  private func overlaps(_ of: Agent) {
    let all = agents.values.filter { $0.own.root == of.own.root }, live = all.filter { [.working, .needsMe, .done].contains($0.card.state) }; var n: [String: Set<String>] = [:] // the models of one race change the same files on purpose
    let touched = { (a: Agent) in Set(a.card.files.flatMap { [$0.path, $0.oldPath].compactMap { $0 } }) }
    for a in live { for f in touched(a) { n[f, default: []].insert(a.card.race ?? a.card.trail?.root ?? a.card.id) } }
    for a in all { let o = live.contains { $0 === a } ? touched(a).filter { n[$0]!.count > 1 }.sorted() : []; set(a) { $0.overlaps = o } }
  }
  func settle(_ a: Agent) { a.poll?.invalidate(); a.poll = nil; a.busy = false; a.asks = []; early[a.card.id] = nil; a.gate?(false); closeWeb(a); if let r = a.run { a.run = nil; DispatchQueue.global().async { r.stop() } } }
  private func fail(_ a: Agent, _ f: Failure) { settle(a); set(a) { $0.state = .failed; $0.action = nil; $0.ask = nil; $0.doneAt = now(); $0.failure = f }; overlaps(a); if !finished(a) { tell(a, .failed) }; pump() }

  public func stop(_ id: String) async {
    guard let a = agents[id], a.busy else { return }; if a.card.action == "Compacting" { a.gate?(false); return }; a.token += 1; let token = a.token, r = a.run; a.run = nil; set(a) { $0.action = "Stopping" }
    try? await background { r?.stop(); Tracked.stop(owner: id) }; try? await take(a, token); guard a.token == token else { return }; if a.card.proof.map({ [.waiting, .before, .after].contains($0.state) }) == true { a.card.proof = nil }; if [.before, .after].contains(a.card.visual?.state) { a.card.visual = nil }
    settle(a); set(a) { $0.state = .failed; $0.action = nil; $0.ask = nil; $0.doneAt = now(); $0.checks = CheckResult(); $0.failure = Failure(kind: .stopped, message: "You stopped this.") }; overlaps(a); pump()
  }

  // ---- finishing ----

  /// Saves what the agent changed, as a commit in Irbis's own refs and as files next to the card.
  func take(_ a: Agent, _ token: Int) async throws {
    guard let base = a.own.base, a.card.kind != .explain else { return }; let own = a.own, id = a.card.id, dir = store.folder(id)
    let c = try await background { () throws -> (result: String, files: [FileChange], hidden: [String])? in
      guard Disk.exists(own.worktree) else { return nil }; let c = try Worktree.capture(own.root, dir: own.worktree, id: id, base: base); try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      try Worktree.patch(own.root, base, c.result).write(to: URL(fileURLWithPath: dir + "/change.patch"), options: .atomic); try Data(Worktree.diff(own.root, base, c.result).utf8).write(to: URL(fileURLWithPath: dir + "/change.diff"), options: .atomic); return c }
    try fresh(a, token); guard let c else { return }; a.own.result = c.result; let made = c.hidden.filter { h in !a.card.leftOut.contains { $0.path == h } }
    set(a) { $0.files = c.files; if !made.isEmpty { let n = "Not included in the change: \(made.joined(separator: ", "))"; if !$0.notices.contains(n) { $0.notices.append(n) } } }
  }
  private func finish(_ a: Agent, _ summary: String, _ cwd: String, _ token: Int) async throws {
    a.poll?.invalidate(); a.poll = nil; let r = a.run, own = a.own, id = a.card.id, home = Self.home(own, store); a.run = nil; try await background { r?.stop() }; await endWeb(a); try fresh(a, token)
    if a.card.kind == .explain {
      if own.base != nil { try await background { try Worktree.remove(own.root, dir: own.worktree, home: home); Worktree.dropRefs(own.root, id: id) }; try fresh(a, token); a.own.base = nil }
      a.busy = false; set(a) { $0.state = .done; $0.action = nil; $0.ask = nil; $0.answer = Secrets.redact(summary); $0.doneAt = now() }; landed(a); return pump()
    }
    let far = Remote.server(own.project) != nil; try await take(a, token); set(a) { $0.state = .working; $0.ask = nil; $0.summary = Secrets.redact(Self.first(summary)) }; overlaps(a)
    try await proveAfter(a, token); if !far { try await lookAfter(a, token); try await portray(a, token) }; try await check(a, cwd, token)
    // What those runs wrote is not the agent's work, so a later Redirect must not pick it up.
    if a.card.proof?.after != nil || a.card.visual?.after != nil || a.card.picture != nil || a.card.checks.command != nil, let res = a.own.result { let keep = a.card.leftOut.map(\.path); try? await background { try Self.reset(own.worktree, to: res, keep: keep) }; try fresh(a, token) }
    if a.card.proof?.state == .fixed, store.settings.experimental(a.card.model.tool) { store.settings.passed.append(a.card.model.tool) }
    a.busy = false; set(a) { $0.state = .done; $0.action = nil; $0.doneAt = now() }; overlaps(a); landed(a); pump()
  }
  private static let lead = Rx(#"^[#>*\-\s]+|\*\*|`"#)
  static func first(_ s: String) -> String { let l = s.components(separatedBy: "\n").map { lead.replace($0, "").trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "Finished without a summary"; return l.count > 240 ? String(l.prefix(239)) + "…" : l }

  // ---- your decisions ----

  /// Puts the change in your folder, or names the files that moved on.
  public func keep(_ id: String) async throws -> [String]? {
    let a = try must(id); guard a.card.state == .done, a.card.kind != .explain, !a.busy else { throw Problem("Only a finished change can be kept.") }; let all = tree(id); endOpinion(id); a.busy = true; defer { a.busy = false }; await endWeb(a); let dir = store.folder(id), own = a.own, home = Self.home(own, store)
    let r = try await background { try Keep.keep(own.root, patch: FileManager.default.contents(atPath: dir + "/change.patch") ?? Data(), backup: dir) }
    switch r {
    case .conflict(let f, _): set(a) { $0.conflicts = f.isEmpty ? ["unknown files"] : f }; return a.card.conflicts
    case .kept: if !shows(a.card) { choose(a, nil) } // to keep an answer is to choose it
      try? await background { if Disk.exists(own.worktree) { try Worktree.remove(own.root, dir: own.worktree, home: home) } }; set(a) { $0.state = .kept; $0.decidedAt = now(); $0.conflicts = nil; $0.overlaps = [] }; overlaps(a); filesChanged?(); if all.count > 1 { Task { await leave(id, all) } }; return nil }
  }
  public func undo(_ id: String) async throws {
    let a = try must(id), dir = store.folder(id); guard a.card.state == .kept, !a.busy else { return }; a.busy = true; defer { a.busy = false }
    switch try await background({ try Keep.undo(dir) }) { case .undone: set(a) { $0.state = .done; $0.decidedAt = nil }; overlaps(a); filesChanged?(); case .changed(let f): throw Problem("Nothing was undone. You changed \(f.joined(separator: ", ")) after keeping."); case .gone: throw Problem("The earlier files are no longer saved.") }
  }
  /// Stops everything and puts the card away. Its change can come back for 7 days.
  public func toss(_ id: String) async throws { let all = tree(id); try await putAway(id); await leave(id, all) }
  func putAway(_ id: String) async throws {
    let a = try must(id); if let f = a.card.fork, f.picked == nil { ended(id, a.card.trail == nil && f.state == .ready ? .left : .moot) }; endOpinion(id); a.token += 1; let token = a.token, r = a.run, own = a.own, home = Self.home(own, store), dir = store.folder(id); a.run = nil
    if a.busy { try? await background { r?.stop(); Tracked.stop(owner: id) }; try? await take(a, token) }; settle(a); set(a) { if $0.ask?.parked != true { $0.ask = nil }; $0.action = nil; $0.position = nil; $0.waitsForMemory = nil; $0.conflicts = nil; $0.overlaps = [] }; store.save(a.card, a.own); store.flush()
    try? await background { if Disk.exists(own.worktree) { try Worktree.remove(own.root, dir: own.worktree, home: home) }; Worktree.dropRefs(own.root, id: id); if Disk.exists(dir + "/change.patch") { try TossBin(home: (dir as NSString).deletingLastPathComponent).toss(id) } else { try Data(String(now()).utf8).write(to: URL(fileURLWithPath: dir + "/tossed")) } }
    agents[id] = nil; if a.card.startedAt == nil { drop(id) } else { a.card.state = .tossed; a.card.decidedAt = now(); gone[id] = Store.Saved(card: a.card, more: a.own); changed?(a.card); heard?(.changed(a.card)) }; overlaps(a); pump()
  }
  /// Every agent of every project, its copy of the files and its saved change. What you kept stays in your projects.
  public func clear(_ away: @escaping (URL) throws -> Void) async throws {
    guard !agents.values.contains(where: \.busy), eyes.isEmpty else { throw Problem("Stop the agents that are working first.") }; store.flush(); let mine = store.worktrees, all = agents.values.map { ($0.card.id, $0.own) } + gone.values.map { ($0.card.id, $0.more) }; for a in agents.values { a.token += 1; settle(a); a.busy = true }
    for (id, own) in all { let dir = store.folder(id); do { try await background { if Disk.exists(own.worktree) { try Worktree.remove(own.root, dir: own.worktree, home: Self.home(own, mine)) }; Worktree.dropRefs(own.root, id: id); if Disk.exists(dir) { try away(URL(fileURLWithPath: dir)) } } } catch { for a in agents.values { a.busy = false }; throw error }; agents[id] = nil; gone[id] = nil; drop(id) }
  }
  /// A tossed card returns with its change, ready to review again.
  public func bringBack(_ id: String) async throws { let all = tree(id); try await back(id); for x in all where x != id && gone[x] != nil { try? await back(x) } }
  private func back(_ id: String) async throws {
    guard let s = gone[id] else { throw Problem("That card is gone.") }; let dir = store.folder(id); guard s.card.kind == .explain ? s.card.answer != nil : Disk.exists(dir + "/change.patch") else { throw Problem("This agent left no change to bring back.") }
    try await background { try FileManager.default.removeItem(atPath: dir + "/tossed") }; let a = Agent(s.card, s.more); a.own.base = nil; a.own.result = nil; a.own.message = nil; a.own.resume = nil
    gone[id] = nil; a.card.state = a.card.ask?.parked == true && a.card.fork?.picked == nil ? .needsMe : .done; a.card.decidedAt = nil; a.card.failure = nil; agents[id] = a; save(a); overlaps(a)
  }
  /// The change with every unchanged line, for folding. The short one when that is too large, or its commits are gone.
  public func wholeDiff(_ id: String) async -> String {
    let own = agents[id]?.own ?? gone[id]?.more, f = store.folder(id) + "/change.diff"
    return (try? await background { if let b = own?.base, let r = own?.result, let d = try? Git.raw(own!.root, ["diff", "-M", "--no-color", "--no-ext-diff", "-U100000", b, r]), d.code == 0, d.out.count < 1_500_000 { return String(decoding: d.out, as: UTF8.self) }; return FileManager.default.contents(atPath: f).map { String(decoding: $0, as: UTF8.self) } ?? "" }) ?? ""
  }
  /// The same, with something you pointed at in this agent's own version.
  func context(_ id: String, _ items: [Item]) async throws -> String { let dir = store.folder(id), i = try await background { try Self.tidy(items, dir) }; return Prompt.context(i) }
  public func redirect(_ id: String, _ message: String, _ items: [Item]) async throws { let dir = store.folder(id), i = try await background { try Self.tidy(items, dir) }; try redirect(id, message, more: Prompt.context(i)) }
  /// Notes that wait on the change go with every message, because its lines are others after it.
  public func redirect(_ id: String, _ message: String, more: String = "") throws {
    let a = try must(id); guard !a.busy, a.card.state == .done || a.card.state == .failed else { throw Problem("Wait for this agent to finish first.") }
    endOpinion(id); let l = a.card.remarks ?? [], mine = Remark.said(l), full = { (p: [String]) in p.filter { !$0.isEmpty } }, said = full([message, mine]).joined(separator: "\n")
    a.own.message = full([message, l.isEmpty ? "" : Remark.message(l, code: false), l.isEmpty ? "" : Prompt.context([Remark.item(l)]), more]).joined(separator: "\n\n"); if let s = a.own.said { a.own.said = full(s + [mine]) } else { a.own.said = [said] }; a.own.resume = a.card.session; self.more(a); set(a) { $0.remarks = nil; $0.opinion = nil; $0.redirects.append(Secrets.redact(said)); $0.checks = CheckResult(); $0.answer = nil }; queue(a); pump()
  }
  public func resume(_ id: String) throws { let a = try must(id); guard !a.busy, let s = a.card.session else { return }; a.own.message = a.own.message ?? "You were interrupted. Continue the task from where you stopped."; a.own.resume = s; queue(a); pump() }
  /// Starts over from your current files.
  public func retry(_ id: String) async throws {
    let a = try must(id), own = a.own, home = Self.home(own, store), dir = store.folder(id); guard !a.busy, a.card.state == .failed else { return }; a.busy = true
    // Cleared before the queue moves on. Clearing it on the way out would mark the new run as not running.
    do { try await background { if Disk.exists(own.worktree) { try Worktree.remove(own.root, dir: own.worktree, home: home) }; Worktree.dropRefs(own.root, id: id); for f in ["change.patch", "change.diff"] where Disk.exists(dir + "/" + f) { try FileManager.default.removeItem(atPath: dir + "/" + f) } } } catch { a.busy = false; throw error }
    a.busy = false; a.own.base = nil; a.own.result = nil; a.own.message = nil; a.own.resume = nil; if let w = own.way, let b = own.base { a.own.base = b; a.own.result = w.from; a.own.message = w.message; a.own.resume = w.session }; more(a); set(a) { $0.files = []; $0.proof = nil; $0.visual = nil; $0.session = nil; $0.checks = CheckResult(); $0.summary = nil; $0.remarks = nil }; queue(a); pump()
  }
  /// A second agent fits the change onto the files as they are now.
  public func resolve(_ id: String) async throws -> Card {
    let a = try must(id), f = store.folder(id) + "/change.diff"; var i = Item(kind: .card, label: a.card.request, text: try await background { Disk.read(f, max: 5_000_000) ?? "" }); i.card = id; i.request = a.card.request
    return try await start(project: a.card.project, request: "Fix the conflict: apply the change from the agent I pointed at to the current files. It no longer applies cleanly in: \((a.card.conflicts ?? []).joined(separator: ", ")). Keep my newer edits and the intent of that change.", items: [i], model: a.card.model)
  }
  public func give(_ id: String, _ file: String) async throws {
    let a = try must(id), own = a.own; guard a.card.leftOut.contains(where: { $0.path == file }) else { return }
    try await background { if let r = Remote.split(own.root) { let to = Remote.plain(own.worktree) + "/" + file; _ = try Remote.must(r.server, "mkdir -p -- \(Remote.quoted((to as NSString).deletingLastPathComponent)) && cp -p -- \(Remote.quoted(r.path + "/" + file)) \(Remote.quoted(to))"); return }; let to = own.worktree + "/" + file; try FileManager.default.createDirectory(atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try FileManager.default.copyItem(atPath: own.root + "/" + file, toPath: to) }
    log(a, .info, "You gave this agent \(file)"); set(a) { $0.leftOut.removeAll { $0.path == file }; $0.notices.append("You shared \(file)") }
  }
  /// Called once, when Irbis quits. Blocks until every agent process is gone.
  public func shutdown() { closing = true; let g = DispatchGroup(); for a in agents.values where a.busy { a.token += 1; a.poll?.invalidate(); let r = a.run, id = a.card.id; DispatchQueue.global().async(group: g) { r?.stop(); Tracked.stop(owner: id) } }; for a in agents.values { if let s = a.web.server { a.web.server = nil; DispatchQueue.global().async(group: g) { s.stop() } }; closeWeb(a) }; hub?.stop(); hub = nil
    _ = g.wait(timeout: .now() + 6); store.flush() }
}
enum LoginHome { static let path = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }

extension Manager {
  /// What you made of a change. One that went out without your folder is settled, and can come back like any other.
  public func ended(_ link: String, _ how: String) { for a in agents.values where a.card.pull == link { set(a) { $0.ended = how } } }
  public func shipped(_ id: String, commit: String?, pull: String?) async { guard let a = agents[id] else { return }; set(a) { $0.commit = commit ?? $0.commit; $0.pull = pull ?? $0.pull }; if a.card.state == .done { try? await toss(id) } }
  /// The change of a finished agent as it is on disk, and where a copy for its commit may stand. Nil while it still works.
  public func parcel(_ id: String) -> (patch: String, dir: String, home: String)? { guard let a = agents[id], a.card.state == .done, !a.busy, !a.card.files.isEmpty else { return nil }; let h = Self.home(a.own, store); return (store.folder(id) + "/change.patch", h + "/" + id + "-ship", h) }
}
