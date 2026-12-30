import Foundation

/// What was open when Irbis closed, so that it can all come back: windows, projects, tabs, splits, folders, and which conversation each agent was in. Nothing that was said or shown is in here.
public struct Past: Codable, Equatable {
  /// `open` means that Irbis never got to say goodbye: a crash, or the power went.
  public enum End: String, Codable { case open, quit, update, restart }
  /// An agent in one of the terminals. `id` is the number its own tool gave the conversation. Nil when it cannot be known, and empty when nothing was said yet.
  public struct Talk: Codable, Equatable {
    public var logo: String, id: String?, since: Double
    public init(logo: String, id: String?, since: Double = 0) { self.logo = logo; self.id = id; self.since = since }
    /// How the agent's own tool picks a conversation up again. Without its number you choose from the tool's own list: its newest one may belong to another folder, or to an agent of Irbis's. Never with a mode that skips your permission.
    public func command(alone: Bool) -> String? {
      let new = id == "", id = id.flatMap { Self.sound($0) ? $0 : nil }; switch logo {
      case "claude-acp": return new ? "claude" : "claude " + (id.map { "--resume \($0)" } ?? (alone ? "--continue" : "--resume"))
      case "codex-acp": return new ? "codex" : "codex resume" + (id.map { " \($0)" } ?? "")
      case "opencode": return "opencode" + (id.map { " --session \($0)" } ?? "")
      case "github-copilot-cli": return new ? "copilot" : "copilot --resume" + (id.map { "=\($0)" } ?? "")
      case "cursor": return alone ? "cursor-agent --continue" : "cursor-agent ls"
      case "antigravity-acp": return "agy agentview"
      default: return nil }
    }
    /// It goes into a shell, so it may be nothing but letters, digits, lines and underscores.
    static func sound(_ s: String) -> Bool { (8...80).contains(s.utf8.count) && s.utf8.first != 45 && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 } }
  }
  public struct Window: Codable, Equatable {
    public var frame: [Double], rooms: [String], front: String, home: Bool, tabs: [String: Tabs], talks: [String: Talk]
    public init(frame: [Double], rooms: [String], front: String, home: Bool, tabs: [String: Tabs], talks: [String: Talk]) { self.frame = frame; self.rooms = rooms; self.front = front; self.home = home; self.tabs = tabs; self.talks = talks }
  }
  /// `cards` are the agents of Irbis's own that were not done. `tries` counts how often this was brought back without a good end.
  public var at: Double, end: End, windows: [Window], cards: [String], tries = 0, /// The tabs of the quick terminal. They come back only while something in them still runs.
    quick: Tabs?
  public init(at: Double, end: End, windows: [Window], cards: [String], quick: Tabs? = nil) { self.at = at; self.end = end; self.windows = windows; self.cards = cards; self.quick = quick }
  /// You quit, so the next start is fresh, unless you want otherwise. After an update, a restart of the Mac or a crash it comes back by itself. Twice without luck, and it waits for you.
  public func returns(_ always: Bool) -> Bool { tries < 2 && (end != .quit || always) }
  public var rooms: [String] { windows.flatMap(\.rooms) }; public var talks: Int { windows.reduce(0) { $0 + $1.talks.count } }
  private func folder(_ id: String) -> String? { for w in windows { for t in w.tabs.values { for l in t.list.flatMap(\.root.leaves) where l.id == id { return l.folder.map(Self.real) } } }; return nil }
  /// One folder can be written in two ways, such as /tmp and /private/tmp. The tools note the real one.
  static func real(_ p: String) -> String { guard let r = realpath(p, nil) else { return p }; defer { free(r) }; return String(cString: r) }
  /// Whether this talk is the only one of its agent in its folder.
  public func alone(_ id: String) -> Bool { let all = windows.reduce(into: [String: Talk]()) { $0.merge($1.talks) { $1 } }, here = folder(id); return !all.contains { $0.key != id && $0.value.logo == all[id]?.logo && folder($0.key) == here } }
  /// Finds the numbers that are missing, in the lists of Codex and OpenCode: the conversations of that folder that went on after the agent was started. Asks their own commands, so never on the main thread.
  public func resolved() -> Past { resolved { Self.list($0, $1) } }
  func resolved(_ list: (String, String) -> [(id: String, at: Double)]?) -> Past {
    var p = self, groups: [[String]: [(window: Int, id: String)]] = [:]
    for (i, w) in windows.enumerated() { for (id, t) in w.talks where t.id == nil && ["codex-acp", "opencode"].contains(t.logo) { if let f = folder(id) { groups[[t.logo, f], default: []].append((i, id)) } } }
    for (k, l) in groups { guard let found = list(k[0], k[1]) else { continue }; var left = found.sorted { $0.at > $1.at }
      // The one started last takes the newest that is possible. One without any was never used.
      for x in l.sorted(by: { p.windows[$0.window].talks[$0.id]!.since > p.windows[$1.window].talks[$1.id]!.since }) { let since = p.windows[x.window].talks[x.id]!.since, i = left.firstIndex { $0.at >= since - 2 }; p.windows[x.window].talks[x.id]!.id = i.map { left.remove(at: $0).id } ?? "" } }
    return p
  }
  private static func list(_ logo: String, _ folder: String) -> [(id: String, at: Double)]? {
    let env = LoginEnv.get()
    if logo == "codex-acp" {
      guard let r = Report.codexCall([("thread/list", ["cwd": folder, "limit": 30, "sortKey": "updated_at", "sourceKinds": ["cli"]])])?.first, let l = r?["data"] as? [[String: Any]] else { return nil }
      return l.compactMap { t in guard let id = t["id"] as? String, let at = (t["updatedAt"] as? NSNumber)?.doubleValue, (t["cwd"] as? String).map(real) == folder else { return nil }; return (id, at) }
    }
    guard let bin = LoginEnv.which("opencode"), let r = try? Exec.run(bin, ["session", "list", "--format", "json", "--max-count", "50", "--standalone"], cwd: folder, env: env, timeout: 20), r.code == 0, let l = try? JSONSerialization.jsonObject(with: r.out.isEmpty ? Data("[]".utf8) : r.out) as? [[String: Any]] else { return nil }
    return l.compactMap { t in guard let id = t["id"] as? String, let at = (t["updated"] as? NSNumber)?.doubleValue, (t["directory"] as? String).map(real) == folder else { return nil }; return (id, at / 1000) }
  }
}
extension Guest {
  /// The agent's id in Irbis's own list of tools, and back.
  public static func logo(_ tool: String) -> String { tool == "claude" ? "claude-acp" : tool == "codex" ? "codex-acp" : tool.hasPrefix(Added.mark) ? String(tool.dropFirst(Added.mark.count)) : tool }
  public static func tool(_ logo: String) -> String { logo == "claude-acp" ? "claude" : logo == "codex-acp" ? "codex" : Added.mark + logo }
  /// Claude Code and Copilot leave a small file that says which program is in which conversation. Only the number is taken from it, and nothing of what was said is read.
  public func talk(claude: String, copilot: String) -> Past.Talk {
    if far { return Past.Talk(logo: logo, id: nil, since: since) }; let fm = FileManager.default, group = Self.group(getpgid(pid)); func said(_ id: String, _ ok: Bool) -> Past.Talk { Past.Talk(logo: logo, id: ok ? id : "", since: since) }
    if logo == "claude-acp" { for p in group { if let id = Disk.json("\(claude)/sessions/\(p).json")?["sessionId"] as? String, Past.Talk.sound(id) { let all = claude + "/projects"; return said(id, ((try? fm.contentsOfDirectory(atPath: all)) ?? []).contains { fm.fileExists(atPath: "\(all)/\($0)/\(id).jsonl") }) } } }
    if logo == "github-copilot-cli" { let all = copilot + "/session-state"; for id in (try? fm.contentsOfDirectory(atPath: all)) ?? [] where Past.Talk.sound(id) && group.contains(where: { fm.fileExists(atPath: "\(all)/\(id)/inuse.\($0).hold") }) { return said(id, fm.fileExists(atPath: "\(all)/\(id)/events.jsonl")) } }
    return Past.Talk(logo: logo, id: nil, since: since)
  }
}
