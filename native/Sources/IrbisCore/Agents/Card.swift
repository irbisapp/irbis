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
public struct Question: Codable, Equatable { public struct Option: Codable, Equatable { public var label: String, description: String? = nil }; public var question: String, options: [Option], multiple: Bool? = nil, /// The agent says that this is about something outside of its copy.
    outside: Bool? = nil }
/// Something only you can decide.
public struct Ask: Codable, Equatable { public enum Kind: String, Codable { case permission, rerun, question, stuck, budget, site }; public var id: String, kind: Kind, command = "", reason: String? = nil, risk: String? = nil, canAlwaysAllow = false, questions: [Question] = [], /// Something of your own setup asks, not a command.
    own: Bool? = nil, /// Its answers are being tried, so the agent that asked rests. And why Irbis tries none.
    parked: Bool? = nil, alone: String? = nil
  /// Irbis stopped the agent between two steps. Nothing runs until you choose.
  public var paused: Bool { kind == .stuck || kind == .budget }; public var rests: Bool { paused || parked == true } }
public struct Usage: Codable, Equatable { public var input = 0, output = 0, cost: Double? = nil, context: Int? = nil, window: Int? = nil; public var total: Int { input + output }
  /// How full the agent's memory is, when both numbers are known.
  public var full: Double? { guard let c = context, let w = window, w > 0 else { return nil }; return Double(c) / Double(w) } }
public struct Failure: Codable, Equatable { public enum Kind: String, Codable { case crash, auth, limit, network, interrupted, stopped, git }; public var kind: Kind, message: String, output: String? = nil }
public struct LogLine: Codable, Equatable { public enum Kind: String, Codable { case info, text, tool, output, error, you }; public var at: Double, kind: Kind, text: String }

/// Something you wrote to an agent. `more` holds the pictures that go with it.
public struct Message: Codable, Equatable { public var id: String, text: String, at: Double, more: String? = nil, photos = 0 }

public struct Card: Codable, Equatable {
  public enum State: String, Codable { case queued, working, needsMe, done, failed, kept, tossed }
  public var id: String, project: String, state = State.queued, kind: TaskKind, request: String, items: [Item], model: Model
  /// The model the tool reported. Until then the card shows the one you asked for.
  public var reported = false, requested: String, action: String? = nil, files: [FileChange] = [], overlaps: [String] = [], leftOut: [LeftOut] = [], notices: [String] = [], summary: String? = nil, answer: String? = nil, usage: Usage? = nil, checks = CheckResult(), proof: Proof? = nil, ask: Ask? = nil, failure: Failure? = nil, conflicts: [String]? = nil, position: Int? = nil, waitsForMemory: Bool? = nil
  /// Tokens this task may use, whether 80% was announced, and the plan limit it waits for.
  public var budget: Int? = nil, near: Bool? = nil, hold: Hold? = nil
  public var visual: Visual? = nil
  public var session: String? = nil, port: Int? = nil, createdAt: Double, startedAt: Double? = nil, doneAt: Double? = nil, decidedAt: Double? = nil, redirects: [String] = []
  /// Messages that wait until the agent can take them, and the ids of the last ones it was given, so none is given twice.
  public var outbox: [Message]? = nil, sentIds: [String]? = nil
  /// Notes you wrote on lines of the change and did not send yet.
  public var remarks: [Remark]? = nil
  /// The commit you made of it, and the pull request it is in.
  public var commit: String? = nil, pull: String? = nil
  /// The issue it started from, and the open pull request its work goes to.
  public var issue: Int? = nil, onto: Onto? = nil
  /// How its pull request ended: merged or closed.
  public var ended: String? = nil
  /// The race it is in with other models, and what another model said about its change.
  public var race: String? = nil, opinion: Opinion? = nil
  /// The answer it tries, and the answers that are tried for it.
  public var trail: Trail? = nil, fork: Fork? = nil
  /// A picture of its page, when it is one of several ways.
  public var picture: String? = nil
  /// A word on that page looked like a secret, or Irbis could not read all of it. Then the picture never leaves this Mac.
  public var veiled: Bool? = nil
  /// Its cub, as it was when the agent started. Changing the cub later changes nothing about a running agent.
  public var cub: Cub? = nil
}
extension Card {
  /// What a card is called in one or two words, and its color.
  public enum Tone: String { case green, red, orange, yellow, blue, gray }
  public var status: (tone: Tone, word: String) {
    if [.kept, .tossed].contains(state), pull != nil, let e = ended { return (.gray, e == "merged" ? "Merged" : "Closed") }
    switch state { case .needsMe: if trying { return (.blue, "Trying both answers") }; if forked, fork?.needs == nil { return (.yellow, "Choose a way") }; return (.yellow, ask?.kind == .stuck ? "May be stuck" : ask?.kind == .budget ? "Budget used" : "Needs you"); case .failed: return (.red, failure?.kind == .stopped ? "Stopped" : "Failed"); case .working: return (.blue, "Working"); case .queued: return (.gray, "Queued"); case .kept: return (.gray, pull != nil ? "Pull request" : commit != nil ? "Committed" : "Kept"); case .tossed: return (.gray, pull != nil ? "Pull request" : commit != nil ? "Pushed" : kind == .explain ? "Read" : "Tossed"); case .done: break }
    if conflicts != nil { return (.orange, "Conflict") }; if kind == .explain { return (.gray, "Answered") }; if proof?.state == .broken { return (.red, "Still broken") }; if proof?.state == .partly { return (.orange, "Partly fixed") }; if visual?.state == .broken { return (.red, "Still broken") }
    if checks.status == .failed { return (.red, "Check failed") }; if proof?.state == .fixed || visual?.state == .fixed { return (.green, "Fixed") }; if visual?.state == .changed { return (.blue, "Check the look") }; return checks.status == .passed ? (.green, "Done") : (.gray, "Done, not verified")
  }
}
