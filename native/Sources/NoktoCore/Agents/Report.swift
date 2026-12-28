import Foundation

/// What an agent's own tool says about your plan and what you used. Nokto runs the tool's own command for it and never sees a login. Tools that say nothing get no numbers.
public struct Report: Codable, Equatable {
  public struct Window: Codable, Equatable { public var minutes: Int, used: Double, resetsAt: Double? }
  public struct Fact: Codable, Equatable { public var name: String, value: String }
  public var at: Double, plan: String?, windows: [Window], facts: [Fact]
  public init(at: Double, plan: String? = nil, windows: [Window] = [], facts: [Fact] = []) { self.at = at; self.plan = plan; self.windows = windows; self.facts = facts }
  public func rows(_ now: Double) -> [Limits.Row] { windows.map { w in let (n, l) = Self.called(w.minutes); return Limits.row(n, l, used: w.used, resetsAt: w.resetsAt, reached: w.used >= 1, now) } }
  static func called(_ m: Int) -> (String, String) {
    switch m { case 10_080: return ("Week", "Weekly limit"); case 40_000...45_000: return ("Month", "Monthly limit"); case let m where m >= 1440 && m % 1440 == 0: return ("\(m / 1440)d", "\(m / 1440) day limit"); case let m where m >= 60: return ("\(m / 60)h", "\(m / 60) hour limit"); default: return ("\(m)m", "\(m) minute limit") }
  }
  /// The tools that have a command for this.
  public static func can(_ tool: String) -> Bool { ["codex", Added.mark + "opencode", Added.mark + "cursor"].contains(tool) }

  /// Asks the tool. Takes a second or two, so never on the main thread.
  public static func ask(_ tool: String) -> Report? {
    let env = LoginEnv.get(), home = env["HOME"] ?? "/", now = Date().timeIntervalSince1970
    func said(_ program: String, _ a: [String]) -> [String: Any]? { LoginEnv.which(program).flatMap { try? Exec.run($0, a, cwd: home, env: env, timeout: 30) }.flatMap { $0.code == 0 ? try? JSONSerialization.jsonObject(with: $0.out) as? [String: Any] : nil } }
    switch tool {
    case "codex":
      guard let r = codexCall([("account/rateLimits/read", [:]), ("account/usage/read", [:])]), r.contains(where: { $0 != nil }) else { return nil }; return codex(r[0] ?? [:], r[1] ?? [:], at: now)
    case Added.mark + "opencode": return said("opencode", ["stats", "--days", "7", "--json", "--standalone"]).map { opencode($0, at: now) }
    case Added.mark + "cursor": return said("cursor-agent", ["about", "--format", "json"]).map { Report(at: now, plan: ($0["subscriptionTier"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(30)) }) }
    default: return nil }
  }

  /// Questions to Codex's own app-server, which starts no conversation. Nil when it does not start, and nil for each question it refuses.
  static func codexCall(_ l: [(String, [String: Any])]) -> [[String: Any]?]? {
    let env = LoginEnv.get(); guard let bin = LoginEnv.which("codex"), let w = try? Wire([bin, "app-server"], cwd: env["HOME"] ?? "/", env: env, owner: "look-\(UUID().uuidString)") else { return nil }; defer { w.stop() }; w.ask = { [weak w] i, _, _ in w?.refuse(i) }
    guard (try? w.call("initialize", ["clientInfo": ["name": "nokto", "title": "Nokto", "version": "1"]], timeout: 20)) != nil else { return nil }; w.tell("initialized", [:]); return l.map { try? w.call($0.0, $0.1, timeout: 20) }
  }

  // ---- what they answer ----

  private static func number(_ x: Any?) -> Double? { guard let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite, n.doubleValue >= 0 else { return nil }; return n.doubleValue }
  private static let plans = ["free": "Free", "go": "Go", "plus": "Plus", "pro": "Pro", "team": "Team", "business": "Business", "enterprise": "Enterprise", "edu": "Edu"]
  static func codex(_ limits: [String: Any], _ usage: [String: Any], at: Double) -> Report {
    let l = limits["rateLimits"] as? [String: Any] ?? [:], full = l["rateLimitReachedType"] is String
    var r = Report(at: at, plan: (l["planType"] as? String).flatMap { plans[$0] }.map { "ChatGPT \($0)" }, windows: ["primary", "secondary"].compactMap { k in guard let w = l[k] as? [String: Any], let u = number(w["usedPercent"]), let m = number(w["windowDurationMins"]), m >= 1, m < 1e7 else { return nil }; return Window(minutes: Int(m), used: u / 100, resetsAt: number(w["resetsAt"])) })
    // "Reached" names no window, so it belongs to the fuller one.
    if full, let i = r.windows.indices.max(by: { r.windows[$0].used < r.windows[$1].used }) { r.windows[i].used = max(1, r.windows[i].used) }
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); let from = f.string(from: Date(timeIntervalSince1970: at - 6 * 86400)), days = usage["dailyUsageBuckets"] as? [[String: Any]], all = usage["summary"] as? [String: Any]
    if let days { r.facts.append(Fact(name: "Last 7 days", value: tokens(Int(days.filter { ($0["startDate"] as? String ?? "") >= from }.reduce(0) { $0 + min(1e15, number($1["tokens"]) ?? 0) })) + " tokens")) }
    if let n = number(all?["lifetimeTokens"]), n < 1e15 { r.facts.append(Fact(name: "In total", value: tokens(Int(n)) + " tokens")) }; if let n = number(all?["currentStreakDays"]), n > 1, n < 1e6 { r.facts.append(Fact(name: "Days in a row", value: "\(Int(n))")) }; return r
  }
  static func opencode(_ o: [String: Any], at: Double) -> Report {
    let t = o["tokens"] as? [String: Any] ?? [:], c = t["cache"] as? [String: Any] ?? [:], n = [t["input"], t["output"], t["reasoning"], c["read"], c["write"]].reduce(0) { $0 + min(1e14, number($1) ?? 0) }, s = Int(min(1e9, number(o["sessions"]) ?? 0)), cost = number(o["cost"]) ?? 0
    return Report(at: at, facts: [Fact(name: "Last 7 days", value: "\(tokens(Int(n))) tokens"), Fact(name: "Sessions", value: "\(s)")] + (cost > 0 ? [Fact(name: "Cost", value: money(cost))] : []))
  }
}
/// "1.2M", "340k", "80"
public func tokens(_ n: Int) -> String { n >= 1_000_000_000 ? String(format: "%.1fB", Double(n) / 1e9) : n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6) : n >= 1000 ? "\(n / 1000)k" : "\(n)" }
public func money(_ n: Double) -> String { n > 0 && n < 0.01 ? "<$0.01" : String(format: "$%.2f", n) }
