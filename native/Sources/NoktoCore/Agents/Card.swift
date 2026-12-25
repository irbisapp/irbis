import Foundation

public enum TaskKind: String, Codable { case fix, build, test, explain }
public struct Model: Codable, Equatable {
  public enum Billing: String, Codable { case subscription, perUse, unknown }
  /// The command line tool that runs it, and the id that tool knows.
  public var tool: String, id: String, name: String, maker: Maker, via: String? = nil, billing: Billing
  public init(tool: String, id: String, name: String, maker: Maker? = nil, via: String? = nil, billing: Billing = .unknown) { self.tool = tool; self.id = id; self.name = name; self.maker = maker ?? .of(id); self.via = via; self.billing = billing }
  public var key: String { tool + ":" + id }
}
/// Something you pointed at.
public struct Item: Codable, Equatable {
  public enum Kind: String, Codable { case error, text, path, card, element, console }
  public var kind: Kind, label: String, text = "", path: String? = nil, dir = false, line: Int? = nil, command: String? = nil, cwd: String? = nil, exitCode: Int32? = nil, title: String? = nil, test: String? = nil, tail = "", card: String? = nil, request: String? = nil
  /// Everything the command printed. Saved to `logFile` when the agent starts, then dropped.
  public var log: String? = nil, logFile: String? = nil
  /// Something on a web page: where it is, how the page was shown, what you did there first, and a picture of it.
  public var url: String? = nil, selector: String? = nil, html: String? = nil, size: [Int]? = nil, scroll: Int? = nil, steps: [PageStep]? = nil, image: String? = nil, styles: String? = nil
  public init(kind: Kind, label: String, text: String = "", path: String? = nil, dir: Bool = false) { self.kind = kind; self.label = label; self.text = text; self.path = path; self.dir = dir }
}
public struct CheckResult: Codable, Equatable { public enum Status: String, Codable { case none, running, passed, failed }; public var status = Status.none, command: String?, exitCode: Int32?, output: String?, failedBefore = false, warnings: [String] = [], note: String?; public init() {} }
public struct Question: Codable, Equatable { public struct Option: Codable, Equatable { public var label: String, description: String? = nil }; public var question: String, options: [Option] }
/// Something only you can decide.
public struct Ask: Codable, Equatable { public enum Kind: String, Codable { case permission, rerun, question, stuck, budget, site }; public var id: String, kind: Kind, command = "", reason: String? = nil, risk: String? = nil, canAlwaysAllow = false, questions: [Question] = []
  /// Nokto stopped the agent between two steps. Nothing runs until you choose.
  public var paused: Bool { kind == .stuck || kind == .budget } }
public struct Usage: Codable, Equatable { public var input = 0, output = 0, cost: Double? = nil, context: Int? = nil, window: Int? = nil; public var total: Int { input + output }
  /// How full the agent's memory is, when both numbers are known.
  public var full: Double? { guard let c = context, let w = window, w > 0 else { return nil }; return Double(c) / Double(w) } }
public struct Failure: Codable, Equatable { public enum Kind: String, Codable { case crash, auth, limit, network, interrupted, stopped, git }; public var kind: Kind, message: String, output: String? = nil }
public struct LogLine: Codable, Equatable { public enum Kind: String, Codable { case info, text, tool, output, error, you }; public var at: Double, kind: Kind, text: String }

public struct Card: Codable, Equatable {
  public enum State: String, Codable { case queued, working, needsMe, done, failed, kept, tossed }
  public var id: String, project: String, state = State.queued, kind: TaskKind, request: String, items: [Item], model: Model
  /// The model the tool reported. Until then the card shows the one you asked for.
  public var reported = false, requested: String, action: String? = nil, files: [FileChange] = [], overlaps: [String] = [], leftOut: [LeftOut] = [], notices: [String] = [], summary: String? = nil, answer: String? = nil, usage: Usage? = nil, checks = CheckResult(), proof: Proof? = nil, ask: Ask? = nil, failure: Failure? = nil, conflicts: [String]? = nil, position: Int? = nil, waitsForMemory: Bool? = nil
  /// Tokens this task may use, whether 80% was announced, and the plan limit it waits for.
  public var budget: Int? = nil, near: Bool? = nil, hold: Hold? = nil
  public var visual: Visual? = nil
  public var session: String? = nil, port: Int? = nil, createdAt: Double, startedAt: Double? = nil, doneAt: Double? = nil, decidedAt: Double? = nil, redirects: [String] = []
}
