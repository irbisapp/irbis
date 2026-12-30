import CryptoKit
import Foundation

/// What only Irbis needs to know about a card.
struct Private: Codable { var root: String, project: String, worktree: String, base: String? = nil, result: String? = nil, allow: [String] = [], approved: [String] = [], paused = false, message: String? = nil, said: [String]? = nil, resume: String? = nil, past = Usage(), spent = Usage(), queued: Double? = nil, way: Way? = nil }
public struct Settings: Codable, Equatable { public var see = 50, sidebar = true, detailsWidth = 480.0, beside = false, pointed = false, agents = 4, model: String? = nil, recents: [String] = [], projects: [String] = [], sidebarWidth = 240.0, frame: [Double]? = nil
  /// Which defaults the file has seen. Without it, a `see` that was an earlier default was never your choice, and becomes the new one.
  public var look = 2
  /// The parts of the tour you have seen. Whoever used Irbis before there was one has seen it all.
  public var toured: [String] = []
  /// Looks for a newer Irbis every hour.
  public var updates = true
  /// The Irbis mark in the menu bar.
  public var tray = true
  /// Asks GitHub about your open pull requests, through your own gh.
  public var follow = true
  /// The pull requests you handed over until their checks pass, by link.
  public var chases: [String: Chase] = [:]
  /// Agents on Claude Code get your own skills, CLAUDE.md and MCP servers. Off, because MCP servers are programs of yours.
  public var personal = false
  /// Tokens per task, Saver mode, notifications with the kinds you turned off, and how much each model can keep in mind.
  public var budget = 2_000_000, saver = false, notify = true, muted: [String] = [], windows: [String: Int] = [:]; public init() {}
  /// What happens when an agent asks you something: its answers are tried at once (Always), only while you are in another app (Away), or never (Off).
  public var trails = "Always", /// Tokens for trying the answers to one question, all together. 0 is no limit.
    extra = 1_000_000
  /// Dark, as Irbis always was, or Light.
  public var theme = "Dark"; public var light: Bool { theme == "Light" }
  // The terminal. Flat, because a saved file is laid over these defaults one key at a time.
  public var font = Settings.ownFont, fontSize = 13.0, lineHeight = 1.08, colors = "Irbis", cursor = "Block", blink = false, scrollback = 10, shell = "", optionKey = "Alt", copyOnSelect = false, bell = "Off", pasteWarning = true, closeWarning = true, newTab = "Project folder", /// What happens to running commands when you quit: Ask, Keep or Stop.
    quits = "Ask", /// The crash you were told about last.
    crash = ""
  /// Colors you took over from Ghostty or iTerm2. `colors` is the name of the one in use.
  public var looks: [Look] = []
  /// Shortcuts of your own, by the name in the menu. An empty one is off.
  public var keys: [String: String] = [:]
  /// The key that drops a terminal down over any app, with its place on the keyboard. Off until you choose one. And whether a click elsewhere puts it away, and how large you made it.
  public var quick = "", quickCode: Int? = nil, quickHides = true, quickSize: [Double]? = nil
  /// What Irbis opens with, and when you were last in each project.
  public var opens = "Home", visited: [String: Double] = [:]
  /// What the Commit panel did last after the commit, and offers first the next time.
  public var after = Ship.Goal.commit.rawValue
  /// A fixed model instead of the last one you used, your own check command per project, and whether finished commands are remembered.
  public var defaultModel: String? = nil, checks: [String: String] = [:], history = true
    /// How each project's web server is started, when Irbis cannot tell, the ones you said yes to, and the page you looked at last.
  public var serves: [String: String] = [:], served: [String: [String]] = [:], pages: [String: String] = [:], browserWidth = 640.0
  /// Your phone: off until you turn it on. Up to 0.1.3 this was `phone`, a yes to Tailscale. That is no yes to the relay, so it is not read.
  public var phoneOn = false
  /// Every agent has a cub, unless you turn that off. Then your own, and the one you used last.
  public var showsCubs = true, cubs: [Cub] = [], cub: String? = nil
  /// Agents in your terminals may open tabs and projects. A command they want to run there is asked every time.
  public var agentTabs = true
  /// The limits next to the logos in the top bar. Off, because a logo alone is quieter.
  public var bars = false
  /// Agents you added, and the tools whose real run here ended with a proven fix.
  public var added: [Added] = [], passed: [String] = [], removed: [String] = []; public func experimental(_ tool: String) -> Bool { !Tools.tested.contains(tool) && !passed.contains(tool) }
  public static let ownFont = "Geist Mono", sizes = 8.0...32.0, lines = 1.0...1.8, scrollbacks = [2, 10, 50, 200]
  /// Whatever the file says, these stay usable.
  public var safeSize: Double { fontSize.isFinite ? min(32, max(8, fontSize)) : 13 }; public var safeLine: Double { lineHeight.isFinite ? min(1.8, max(1, lineHeight)) : 1.08 }; public var scrollbackBytes: Int { min(1000, max(1, scrollback)) * 1_000_000 }
  /// 1 to 8 agents at once, whatever the file says.
  public var limit: Int { min(saver ? 2 : 8, max(1, agents)) } }

/// Plain files in one folder: settings, and one folder per card with its state, change and log.
public final class Store {
  public let home: String; private let disk = DispatchQueue(label: "irbis.store", qos: .utility)
  struct Saved: Codable { var card: Card, more: Private }
  public init(_ home: String) { self.home = home; try? FileManager.default.createDirectory(atPath: home + "/cards", withIntermediateDirectories: true); settings = Self.settings(home + "/settings.json"); tools = Self.load(home + "/tools.json") ?? []; limits = Self.load(home + "/limits.json"); reports = Self.load(home + "/reports.json") ?? [:]; Tools.use(settings.added); Theme.own = settings.looks }
  /// Saved values on top of the defaults, so a new setting never loses the old ones.
  private static func settings(_ f: String) -> Settings { var was = Disk.json(f) ?? [:]; if was["colors"] as? String == "Nokto" { was["colors"] = "Irbis" }; if was["look"] == nil, let s = was["see"] as? Int, [65, 75, 85].contains(s) { was["see"] = nil }; if was["toured"] == nil, (was["visited"] as? [String: Any])?.isEmpty == false || (was["projects"] as? [Any])?.isEmpty == false { was["toured"] = ["home", "work"] }; let d = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings()))) as? [String: Any] ?? [:], all = d.merging(was) { $1 }; return (try? JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: all))) ?? Settings() }
  private static func load<T: Decodable>(_ f: String) -> T? { FileManager.default.contents(atPath: f).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
  private func write(_ v: some Encodable, _ f: String) { guard let d = try? JSONEncoder().encode(v) else { return }; disk.async { try? FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try? d.write(to: URL(fileURLWithPath: f), options: .atomic) } }
  public var settings: Settings { didSet { if settings.looks != oldValue.looks { Theme.own = settings.looks }; if settings.added != oldValue.added { Tools.use(settings.added) }; if settings != oldValue { write(settings, home + "/settings.json") } } }
  public var tools: [ToolStatus] { didSet { write(tools, home + "/tools.json") } }
  public var limits: Limits? { didSet { if let l = limits, l != oldValue { write(l, home + "/limits.json") } } }
  /// What the other agents said last about your plan, by tool.
  public var reports: [String: Report] { didSet { if reports != oldValue { write(reports, home + "/reports.json") } } }
  func tally() -> Tally? { disk.sync {}; return Self.load(home + "/answers.json") }; func save(_ t: Tally) { write(t, home + "/answers.json") }
  public func folder(_ id: String) -> String { home + "/cards/" + id }
  var worktrees: String { home + "/worktrees" }

  private var waiting: [String: Saved] = [:]
  /// Written a moment later, so many small changes cost one write.
  func save(_ c: Card, _ p: Private) { let first = waiting.isEmpty; waiting[c.id] = Saved(card: c, more: p); if first { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.push() } } }
  private func push() { let w = waiting; waiting = [:]; for (id, s) in w { write(s, folder(id) + "/card.json") } }
  public func flush() { push(); disk.sync { writeLines() } }
  /// Tossed in the last 7 days, and once started. They can still come back.
  func tossed() -> [Saved] { TossBin(home: home + "/cards").tossed().compactMap { t in guard var s: Saved = Self.load(folder(t.id) + "/card.json"), s.card.startedAt != nil else { return nil }; s.card.state = .tossed; s.card.decidedAt = t.at.timeIntervalSince1970; return s } }
  func cards() -> [Saved] { ((try? FileManager.default.contentsOfDirectory(atPath: home + "/cards")) ?? []).filter { !Disk.exists(folder($0) + "/tossed") }.compactMap { Self.load(folder($0) + "/card.json") }.sorted { $0.card.createdAt < $1.card.createdAt } }

  // ---- terminal tabs, one file per project ----

  /// Tabs on servers lie in a folder of their own: what runs there goes on, so they are never forgotten.
  private func tabFile(_ project: String, _ folder: String? = nil) -> String { home + "/" + (folder ?? (Remote.name(project) == nil ? "tabs" : "servers")) + "/" + SHA256.hash(data: Data(project.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".json" }
  func noteFile(_ project: String) -> String { tabFile(project, "notes") }
  public func tabs(_ project: String) -> Tabs? { disk.sync {}; let t: Tabs? = Self.load(tabFile(project)); return t?.sound == true ? t : nil }
  public func save(_ t: Tabs, _ project: String) { write(t, tabFile(project)) }

  // ---- what was open, see Past ----

  private var running: String { home + "/session.json" }; private var older: String { home + "/last.json" }
  /// Written while you work, so that it is there after a crash too.
  public func note(_ p: Past) { write(p, running) }
  /// Once, at the start: what was open last time. It stays on offer until something newer takes its place.
  public func past() -> Past? {
    disk.sync {}; if let p: Past = Self.load(running) { try? FileManager.default.removeItem(atPath: running); if !p.windows.isEmpty { write(p, older) } }
    disk.sync {}; return Self.load(older)
  }
  /// Just before it is brought back. If that ends badly twice, it no longer happens by itself.
  public func trying(_ p: Past) { var p = p; p.tries += 1; write(p, older) }
  public func forget() { disk.async { [older] in try? FileManager.default.removeItem(atPath: older) } }
  /// A fresh start: projects open with one tab again. Servers keep theirs.
  public func fresh() { disk.sync { try? FileManager.default.removeItem(atPath: home + "/tabs") } }

  // ---- logs: straight to disk, read only while one is open ----

  /// Lines are collected for a moment and written together, so a chatty agent costs little.
  func log(_ id: String, _ kind: LogLine.Kind, _ text: String) {
    let at = Date().timeIntervalSince1970
    disk.async { [weak self] in guard let self else { return }; let first = self.lines.isEmpty; self.lines[id, default: []].append(LogLine(at: at, kind: kind, text: text)); if first { self.disk.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.writeLines() } } }
  }
  private var lines: [String: [LogLine]] = [:]
  private func writeLines() {
    let all = lines, j = JSONEncoder(); lines = [:]
    for (id, l) in all where !Disk.exists(folder(id) + "/tossed") {
      let f = folder(id) + "/log.jsonl"; var d = Data(); for var x in l { x.text = Secrets.redact(x.text); if let e = try? j.encode(x) { d.append(e); d.append(10) } }
      if let h = FileHandle(forWritingAtPath: f) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: d) } else { try? FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try? d.write(to: URL(fileURLWithPath: f)) }
      for w in watching.values where w.0 == id { DispatchQueue.main.async(execute: w.1) }
    }
  }
  private var watching: [String: (String, () -> Void)] = [:]
  /// Calls back on the main thread after each new line of this card. Each place that looks has its own `as`.
  public func watchLog(_ id: String?, as who: String = "mac", _ f: @escaping () -> Void = {}) { disk.async { self.watching[who] = id.map { ($0, f) } } }
  /// The newest lines, at most `max` bytes of them. Blocks.
  public func readLog(_ id: String, max: UInt64 = 1_000_000) -> [LogLine] {
    guard let h = FileHandle(forReadingAtPath: folder(id) + "/log.jsonl") else { return [] }; defer { try? h.close() }; let n = (try? h.seekToEnd()) ?? 0, from = n > max ? n - max : 0; try? h.seek(toOffset: from); guard let d = try? h.readToEnd() else { return [] }
    let j = JSONDecoder(); return d.split(separator: 10).dropFirst(from > 0 ? 1 : 0).compactMap { try? j.decode(LogLine.self, from: $0) }
  }
}
