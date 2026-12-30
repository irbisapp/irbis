import Foundation

/// What Claude Code last said about your plan. Only numbers it really sent are in here.
public struct Limits: Codable, Equatable {
  public struct Window: Codable, Equatable { /// 0 to 1. Missing when it was not said.
    public var used: Double?, resetsAt: Double?, reached = false }
  public var at: Double, five: Window?, week: Window?

  private static func number(_ x: Any?) -> Double? { guard let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }; let d = n.doubleValue; return d.isFinite && d >= 0 ? d : nil }
  /// Reads a rate_limit_event. It is undocumented, so every field is optional and nothing is filled in.
  static func read(_ info: [String: Any], at: Double, before: Limits?) -> Limits? {
    let u = info["unifiedWindows"] as? [String: Any]
    func window(_ name: String) -> Window? {
      let w = u?[name] as? [String: Any], used = number(w?["utilization"]), hit = info["status"] as? String == "rejected" && info["rateLimitType"] as? String == name, no = w?["status"] as? String == "rejected"
      guard used != nil || no || hit else { return nil }; return Window(used: used, resetsAt: number(w?["resetsAt"]) ?? (hit ? number(info["resetsAt"]) : nil), reached: hit || no || (used ?? 0) >= 1)
    }
    let five = window("five_hour"), week = window("seven_day"); guard five != nil || week != nil else { return before }; return Limits(at: at, five: five ?? before?.five, week: week ?? before?.week)
  }

  /// Reads `rate_limits` from Claude Code's status line. Several terminals each tell what they last heard, some of it old,
  /// so within one period only a higher number is news, and an earlier period never is.
  static func terminal(_ d: Data, at: Double, before: Limits?) -> Limits? {
    guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return before }; var news = false
    func window(_ name: String, _ was: Window?) -> Window? {
      guard let w = o[name] as? [String: Any], let u = number(w["used_percentage"]).map({ $0 / 100 }), let end = number(w["resets_at"]), end > at else { return was }
      if let was, let e = was.resetsAt { if end < e - 300 { return was }; if end <= e + 300, u < (was.used ?? 0) || (was.reached && u < 1) { return was } }
      news = true; return Window(used: u, resetsAt: end, reached: u >= 1)
    }
    let five = window("five_hour", before?.five), week = window("seven_day", before?.week); return news ? Limits(at: max(at, before?.at ?? 0), five: five, week: week) : before
  }

  public enum Tone: Int, Comparable { case ok, warn, high, reached; public static func < (a: Tone, b: Tone) -> Bool { a.rawValue < b.rawValue } }
  public struct Row: Equatable { public var name: String, long: String, used: Double?, resetsAt: Double?, tone: Tone, /// The reset time has passed, so the last number no longer holds.
    over: Bool }
  static func row(_ name: String, _ long: String, used: Double?, resetsAt: Double?, reached: Bool, _ now: Double) -> Row {
    let over = (resetsAt ?? .infinity) <= now, u = used ?? 0; return Row(name: name, long: long, used: over ? nil : used, resetsAt: resetsAt, tone: over ? .ok : reached ? .reached : u >= 0.9 ? .high : u >= 0.75 ? .warn : .ok, over: over)
  }
  public func rows(_ now: Double) -> [Row] { [("5h", "5 hour limit", five), ("Week", "Weekly limit", week)].compactMap { n, l, w in w.map { Self.row(n, l, used: $0.used, resetsAt: $0.resetsAt, reached: $0.reached, now) } } }
  /// The limit closest to stopping you.
  public func worst(_ now: Double) -> Row? { rows(now).filter { !$0.over }.max { ($0.tone, $0.used ?? 0, $0.resetsAt ?? 0) < ($1.tone, $1.used ?? 0, $1.resetsAt ?? 0) } }
  /// 0.29 times 100 is a hair under 29, and must still say 29%.
  public static func percent(_ u: Double) -> String { "\(Int((u * 100 + 1e-6).rounded(.down)))%" }
  public func stale(_ now: Double) -> Bool { now - at > 1800 }
  /// Lines crossed since the last reading, so each is announced once per period.
  static func crossed(_ a: Limits?, _ b: Limits) -> [(name: String, at: Int, now: String)] {
    let level = { (w: Window?) in w.map { $0.reached ? 1 : $0.used ?? 0 } ?? 0 }
    return [("5 hour limit", a?.five, b.five), ("weekly limit", a?.week, b.week)].compactMap { n, x, y in let was = x?.resetsAt == y?.resetsAt ? level(x) : 0, now = level(y); let say = y?.reached == true ? "reached" : "\(percent(now)) used"; return now >= 0.9 && was < 0.9 ? (n, 90, say) : now >= 0.75 && was < 0.75 ? (n, 75, say) : nil }
  }
  /// Whether a new Claude agent should wait. Near a limit, one at a time is fine.
  func hold(_ now: Double, others: Int) -> Hold? { guard let w = worst(now), w.tone == .reached || (w.tone == .high && others > 0) else { return nil }; return Hold(reached: w.tone == .reached, name: w.long.lowercased(), used: w.used, resetsAt: w.resetsAt) }
}
public struct Hold: Codable, Equatable { public var reached: Bool, name: String, used: Double?, resetsAt: Double? }

/// How much one task may use, in tokens read and written. 0 is no limit.
public enum Budget {
  public static let sizes = [250_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000, 0]
  public static func name(_ n: Int) -> String { n == 0 ? "No limit" : n >= 1_000_000 ? (n % 1_000_000 == 0 ? "\(n / 1_000_000)" : String(format: "%.1f", Double(n) / 1e6)) + "M" : "\(n / 1000)k" }
  /// Saver mode uses 40% of the normal budget.
  static func size(_ s: Settings) -> Int { s.saver ? (s.budget == 0 ? 1_000_000 : s.budget) * 2 / 5 : s.budget }
  /// What both answers to one question may use together, with the questions inside them.
  static func extra(_ s: Settings) -> Int { s.saver ? (s.extra == 0 ? 1_000_000 : s.extra) * 2 / 5 : s.extra }
  /// Below this an answer does not get far enough to show anything.
  static let least = 50_000
  enum Step { case ok, near, over }
  static func step(_ used: Int, _ budget: Int) -> Step { budget <= 0 ? .ok : used >= budget ? .over : Double(used) >= Double(budget) * 0.8 ? .near : .ok }
}

/// Notices an agent that goes in circles.
public struct Step { public enum Kind { case command, edit }; public var kind: Kind, key: String, label: String, failed: Bool }
struct Loop {
  private var fails: [String: Int] = [:], edits: [String: Int] = [:]
  /// A plain reason once the agent has repeated itself three times.
  mutating func see(_ s: Step) -> String? {
    if s.kind == .command { guard s.failed else { fails[s.key] = nil; return nil }; let n = fails[s.key, default: 0] + 1; fails[s.key] = n; return n >= 3 ? "It ran the same command \(n) times and it failed each time: \(s.label)" : nil }
    guard !s.failed else { return nil }; let n = edits[s.key, default: 0] + 1; edits[s.key] = n; return n >= 3 ? "It made the same edit \(n) times: \(s.label)" : nil
  }
}

/// Saver mode: fewer agents, smaller budgets, and a lighter model for simple tasks. Only you turn it on.
enum Saver {
  private static let small = Rx(#"\b(rename|typo|spelling|comment|wording|reformat|format|sort the imports)\b"#, .caseInsensitive), light = Rx(#"\b(haiku|mini|flash|lite|nano)\b"#, .caseInsensitive)
  static func simple(_ t: String, _ k: TaskKind) -> Bool { t.count <= 200 && (k == .explain || small.test(t)) }
  /// The tools do not report prices, so this goes by the names makers give their lighter models.
  static func lighter(_ all: [Model], than m: Model) -> Model? { all.first { $0.tool == m.tool && $0.maker == m.maker && $0.via == m.via && light.test($0.name.replacingOccurrences(of: "-", with: " ")) } }
}

/// Something worth telling you while you are in another app.
public struct Note: Equatable {
  public enum Kind: String, CaseIterable { case done, failed, needsMe, stuck, budget, limits }
  public var kind: Kind, title: String, body: String, card: String?
  public init(_ k: Kind, _ t: String, _ b: String, card c: String? = nil) { kind = k; title = t; body = b; card = c }
  /// Several things at once become one. It opens the one that waits for you, if any.
  static func group(_ n: [Note]) -> Note {
    guard n.count > 1, let f = n.first else { return n[0] }; let first = n.first { [.needsMe, .stuck].contains($0.kind) } ?? n.first { $0.card != nil } ?? f
    return Note(first.kind, "\(n.count) updates from Irbis", n.prefix(4).map { String("\($0.title): \($0.body)".prefix(90)) }.joined(separator: "\n") + (n.count > 4 ? "\nand \(n.count - 4) more" : ""), card: first.card)
  }
}
@MainActor public final class Notifier {
  private var waiting: [Note] = []; private let settings: () -> Settings, away: () -> Bool, show: (Note) -> Void, delay: Double
  public init(delay d: Double = 1.2, settings s: @escaping () -> Settings, away a: @escaping () -> Bool, show f: @escaping (Note) -> Void) { delay = d; settings = s; away = a; show = f }
  /// Only while Irbis is in the background, and only the kinds you left on.
  public func add(_ n: Note) {
    let s = settings(); guard s.notify, !s.muted.contains(n.kind.rawValue), away() else { return }; waiting.append(n); guard waiting.count == 1 else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { let w = self.waiting; self.waiting = []; if self.away() { self.show(Note.group(w)) } } }
  }
}
