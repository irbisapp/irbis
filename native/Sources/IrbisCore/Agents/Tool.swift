import Foundation

public enum AgentEvent {
  case session(String), model(String), action(String), text(String), log(LogLine.Kind, String)
  /// Totals so far, for this run or for everything the session ever used.
  case usage(Usage, session: Bool)
  case permission(id: String, command: String, reason: String?), /// Something of your own setup: a tool of an MCP server, or a skill.
    own(id: String, key: String, text: String, reason: String), question(id: String, [Question]), done(String), failed(Failure)
  /// What the tool said about your plan, a finished tool call, and the moment between calls when it can be paused.
  case limits([String: Any]), step(Step), boundary
}
public struct RunOptions { public var owner: String, cwd: String, prompt: String, model: String, readOnly: Bool, resume: String?, folders: [String], env: [String: String], images: [String] = [], /// With your own Claude setup: skills, CLAUDE.md and MCP servers.
    personal = false, /// The server it runs on.
    far: String? = nil, /// Goes on from the session, but as one of its own. The earlier one stays as it is.
    fork = false }
public protocol AgentRun: AnyObject {
  func decide(_ id: String, allow: Bool, note: String?)
  func answer(_ id: String, _ answers: [String: String])
  /// Blocks until every process is gone.
  func stop()
}
public struct ToolStatus: Codable, Equatable { public var id: String, name: String, signedIn = false, hint: String? = nil, fix: String? = nil, models: [Model] = [], at: Double = 0, installed: Bool? = nil, plan: String? = nil }
public extension ToolStatus { init(id: String, name: String, waiting: String) { self.init(id: id, name: name, hint: waiting, at: Date().timeIntervalSince1970) } }
/// Adding another agent means adding one type like this. Events may arrive on any thread, one at a time.
public protocol AgentTool {
  /// Whether it can ask you before a command, and whether it can use `irbis browser`.
  var asks: Bool { get }; var browser: Bool { get }
  /// Whether it may only ever work in a copy, because nothing else holds it back.
  var needsCopy: Bool { get }
  /// Whether it can work on a server. It has to ask before every command there, or bring a sandbox of its own, because Irbis's fence is only on this Mac.
  var far: Bool { get }
  /// Whether a session can go on in two places at once, so that more than one answer can be tried.
  var forks: Bool { get }
  var id: String { get }; var name: String { get }; func detect() -> ToolStatus; func start(_ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws -> AgentRun
}
public extension AgentTool { var asks: Bool { true }; var browser: Bool { true }; var needsCopy: Bool { false }; var far: Bool { false }; var forks: Bool { false } }

public enum Tools {
  /// Models of these makers can look at pictures. The others get none, instead of a picture they would only pretend to see.
  /// Whether it can work on a server.
  public static func far(_ m: Model) -> Bool { find(m.tool)?.far == true }
  public static func photos(_ m: Model) -> Bool { [.claude, .openai, .gemini].contains(m.maker) }
  #if IRBIS_DRIVER
  /// A scripted agent, only in the test build and only when IRBIS_FAKE_AGENT points at its script.
  private static let own: [AgentTool] = ProcessInfo.processInfo.environment["IRBIS_FAKE_AGENT"].map { [Fake(script: $0)] } ?? real
  #else
  private static let own: [AgentTool] = real
  #endif
  private static let real: [AgentTool] = [Claude(), Codex()]
  /// False with the scripted agent, which must stay alone.
  public static var looks: Bool {
    #if IRBIS_DRIVER
    return ProcessInfo.processInfo.environment["IRBIS_FAKE_AGENT"] == nil
    #else
    return true
    #endif
  }
  /// Worked in a full run with the real tool: fix, proof, Keep, Undo, Stop. Everything else says Experimental until a real run of yours passes.
  public static let tested: Set<String> = ["claude", "codex", "acp:opencode", "acp:github-copilot-cli", "acp:cursor", "acp:antigravity-acp"]
  private static let lock = NSLock(); nonisolated(unsafe) private static var more: [AgentTool] = []
  /// The ones that come with Irbis, then the ones you added.
  public static var all: [AgentTool] { lock.lock(); defer { lock.unlock() }; return own + more }
  static func use(_ l: [Added]) { lock.lock(); more = l.map(Acp.init); lock.unlock() }
  public static func find(_ id: String) -> AgentTool? { all.first { $0.id == id } }
}

/// Splits a stream into JSON lines. Anything that is not JSON goes to `other`.
final class JSONLines {
  private var buf = Data(); let on: ([String: Any]) -> Void, other: (String) -> Void
  init(_ on: @escaping ([String: Any]) -> Void, other: @escaping (String) -> Void) { self.on = on; self.other = other }
  func feed(_ d: Data) { buf.append(d); while let i = buf.firstIndex(of: 10) { take(buf[buf.startIndex..<i]); buf = Data(buf[(i + 1)...]) } }
  func end() { take(buf); buf = Data() }
  private func take(_ l: Data) { autoreleasepool { guard l.contains(where: { $0 > 32 }) else { return }; if let m = try? JSONSerialization.jsonObject(with: l) as? [String: Any] { on(m) } else { other(String(decoding: l, as: UTF8.self)) } } }
}
/// Secrets are hidden before the cut. Half a secret would no longer be recognized.
func shorten(_ s: String, _ n: Int = 100) -> String { let o = Secrets.redact(s).split(whereSeparator: \.isWhitespace).joined(separator: " "); return o.count > n ? String(o.prefix(n - 1)) + "…" : o }
func json(_ o: Any) -> Data { ((try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)) + Data("\n".utf8) }

#if IRBIS_DRIVER
final class Fake: AgentTool {
  let id = "fake", name = "Fake agent", script: String; init(script: String) { self.script = script }
  func detect() -> ToolStatus {
    // Holds the answer back until a test lets it go, like tools that take their time.
    if let f = ProcessInfo.processInfo.environment["IRBIS_FAKE_GATE"] { let end = Date().addingTimeInterval(25); while !FileManager.default.fileExists(atPath: f), Date() < end { usleep(20_000) } }
    let m = [("claude-test-1", "Claude Test 1", nil), ("gpt-test-2", "GPT Test 2", nil), ("deepseek/deepseek-test", "DeepSeek Test", "OpenCode"), ("mystery-9", "Mystery 9", nil)] as [(String, String, String?)]
    return ToolStatus(id: id, name: name, signedIn: true, models: m.map { Model(tool: id, id: $0.0, name: $0.1, via: $0.2) }, at: Date().timeIntervalSince1970)
  }
  var far: Bool { true }; var forks: Bool { ProcessInfo.processInfo.environment["IRBIS_FAKE_TRAILS"] != nil }
  func start(_ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws -> AgentRun { try Run(script, o, on) }
  final class Run: AgentRun {
    private var t: Tracked!, over = false, err = ""; private let lock = NSLock()
    init(_ script: String, _ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws {
      let lines = JSONLines({ [weak self] m in if let self, !self.over { self.got(m, on) } }, other: { _ in }); var env = o.env; if let d = ProcessInfo.processInfo.environment["IRBIS_FAKE_DIR"] { env["IRBIS_FAKE_DIR"] = d }
      t = try Tracked.at(o, [ProcessInfo.processInfo.environment["IRBIS_FAKE_NODE"] ?? LoginEnv.which("node") ?? "/usr/bin/false", script, o.model, (o.fork ? "fork:" : "") + (o.resume ?? ""), o.readOnly ? "ro" : "rw"], env: env, out: { d in lines.feed(d) }, err: { [weak self] d in self?.err += String(decoding: d, as: UTF8.self) }, exit: { [weak self] c in guard let self, !self.over else { return }; self.over = true; on(.failed(.far(o.far, self.err, "Fake agent", c))) })
      t.send(json(["prompt": o.prompt]))
    }
    private func got(_ m: [String: Any], _ on: (AgentEvent) -> Void) {
      let s = { (k: String) in m[k] as? String ?? "" }
      switch s("type") {
      case "session": on(.session(s("id"))); case "model": on(.model(s("id"))); case "action": on(.action(s("text"))); case "text": on(.text(s("text"))); case "log": on(.log(LogLine.Kind(rawValue: s("kind")) ?? .info, s("text")))
      case "usage": let u = m["usage"] as? [String: Any] ?? [:]; on(.usage(Usage(input: u["inputTokens"] as? Int ?? 0, output: u["outputTokens"] as? Int ?? 0, context: u["contextTokens"] as? Int, window: u["contextWindow"] as? Int), session: false))
      case "permission": on(.permission(id: s("id"), command: s("command"), reason: nil))
      case "own": on(.own(id: s("id"), key: s("key"), text: s("text"), reason: s("reason")))
      case "question": on(.question(id: s("id"), (m["questions"] as? [[String: Any]] ?? []).map(Claude.question)))
      case "limits": on(.limits(m["info"] as? [String: Any] ?? [:])); case "boundary": on(.boundary)
      case "step": let x = m["step"] as? [String: Any] ?? [:], k = x["key"] as? String ?? ""; on(.step(Step(kind: x["kind"] as? String == "edit" ? .edit : .command, key: k, label: x["label"] as? String ?? k, failed: x["failed"] as? Bool ?? false)))
      case "done": over = true; on(.done(s("summary")))
      default: break }
    }
    func decide(_ id: String, allow: Bool, note: String?) { t.send(json(["id": id, "decision": allow ? "allow" : "deny"])) }
    func answer(_ id: String, _ a: [String: String]) { t.send(json(["id": id, "answers": a])) }
    func stop() { over = true; t.stop() }
  }
}
#endif
