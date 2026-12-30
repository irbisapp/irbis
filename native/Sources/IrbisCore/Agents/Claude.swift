import Foundation

/// Claude Code, driven through its streamed JSON in both directions.
final class Claude: AgentTool {
  let id = "claude", name = "Claude Code", far = true, forks = true
  private static let tools = "Bash,Read,Edit,Write,NotebookEdit,WebFetch,WebSearch,AskUserQuestion,TodoWrite", readTools = "Read,Grep,Glob"
  // Settings files are not loaded, so an allow rule or hook in one cannot get around Irbis's approvals.
  static let common = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--setting-sources", "", "--strict-mcp-config", "--permission-prompt-tool", "stdio"]
  /// With your own setup. What it brings may never answer in your place: hooks are off, because one could say yes, and so are commands inside skills.
  /// A rule to ask beats every rule to allow, wherever that one stands, so each command, web page and MCP tool still comes to Irbis.
  static let guarded = #"{"disableAllHooks":true,"disableSkillShellExecution":true,"permissions":{"ask":["Bash","WebFetch","WebSearch","mcp__*"]},"sandbox":{"autoAllowBashIfSandboxed":false}}"#
  static func arguments(_ o: RunOptions) -> [String] {
    let mine = o.personal && !o.readOnly, home = (o.env["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? (o.env["HOME"] ?? "/") + "/.claude"), read = { (f: String) in Disk.read(f).map { String($0.prefix(40_000)) } }
    let memory = o.far.map { Remote.memory($0, o.cwd) } ?? ["CLAUDE.md", ".claude/CLAUDE.md"].compactMap { read(o.cwd + "/" + $0) }.joined(separator: "\n\n"), own = o.personal ? read(home + "/CLAUDE.md") ?? "" : ""
    var a = mine ? ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--setting-sources", "user", "--settings", guarded, "--permission-prompt-tool", "stdio"] : o.far != nil ? common + ["--settings", guarded] : common // On a server nothing else stands around its copy, so no command goes without Irbis.
    a += ["--tools", o.readOnly ? readTools : tools + (mine ? ",Skill" : ""), "--permission-mode", o.readOnly ? "manual" : "acceptEdits", "--disallowedTools", "Bash(git push *)"]
    if !o.model.isEmpty, o.model != "default" { a += ["--model", o.model] }; if let r = o.resume { a += ["--resume", r] + (o.fork ? ["--fork-session"] : []) }; if !o.folders.isEmpty { a += ["--add-dir"] + o.folders }
    let say = [own.isEmpty ? nil : "The user's own instructions from ~/.claude/CLAUDE.md:\n\n" + own, memory.isEmpty ? nil : "Project instructions from CLAUDE.md:\n\n" + memory].compactMap { $0 }.joined(separator: "\n\n"); return say.isEmpty ? a : a + ["--append-system-prompt", say]
  }
  /// Who asks, when it is something of your own setup: what "Allow for this agent" remembers, what you read, and why.
  static func own(_ tool: String, _ i: [String: Any]) -> (key: String, text: String, reason: String)? {
    let raw = String(decoding: json(i), as: UTF8.self), most = 20_000, all = shorten(raw, most) + (raw.count > most ? "\n\nThis is only the first part. The whole request has \(raw.count) characters." : ""); if tool == "Skill" { let n = i["skill"] as? String ?? "", a = i["args"] as? String ?? ""; return ("skill:" + n, n + (a.isEmpty ? "" : " " + shorten(a, 600)), "It wants to use your skill:") }
    guard tool.hasPrefix("mcp__") else { return nil }; let p = tool.dropFirst(5).components(separatedBy: "__"); return (tool, (p.count > 1 ? p.dropFirst().joined(separator: "__") : tool) + (i.isEmpty ? "" : " " + all), "It wants to use your MCP server \(p[0]):")
  }
  static let hello: [String: Any] = ["type": "control_request", "request_id": "init", "request": ["subtype": "initialize"]]
  static func question(_ q: [String: Any]) -> Question { Question(question: q["question"] as? String ?? "", options: (q["options"] as? [[String: Any]] ?? []).map { .init(label: $0["label"] as? String ?? "", description: $0["description"] as? String) }, multiple: q["multiSelect"] as? Bool == true ? true : nil, outside: (q["header"] as? String)?.lowercased().contains("permission") == true ? true : nil) }

  func detect() -> ToolStatus {
    var s = ToolStatus(id: id, name: name, at: Date().timeIntervalSince1970)
    guard let bin = LoginEnv.which("claude") else { s.hint = "Install Claude Code, then sign in."; s.fix = "curl -fsSL https://claude.ai/install.sh | bash"; return s }
    let env = LoginEnv.get(), home = env["HOME"] ?? "/", a = try? Exec.run(bin, ["auth", "status"], cwd: home, env: env, timeout: 15), auth = (a.flatMap { try? JSONSerialization.jsonObject(with: $0.out) } as? [String: Any]) ?? [:]
    guard auth["loggedIn"] as? Bool == true else { s.hint = "Sign in with your Claude account."; s.fix = "claude auth login"; return s }
    s.signedIn = true; s.plan = (auth["subscriptionType"] as? String).flatMap { $0.isEmpty ? nil : "Claude " + $0.prefix(1).uppercased() + $0.dropFirst().prefix(30) }; s.models = models(bin, env, auth["subscriptionType"] is String ? .subscription : auth["authMethod"] is String ? .perUse : .unknown); if s.models.isEmpty { s.hint = "Claude Code is signed in, but its list of models could not be read." }; return s
  }
  /// The tool lists its models in the reply to `initialize`, without using any of the plan.
  private func models(_ bin: String, _ env: [String: String], _ billing: Model.Billing) -> [Model] {
    let done = DispatchSemaphore(value: 0); var out: [Model] = []
    let lines = JSONLines({ m in
      guard m["type"] as? String == "control_response" else { return }; var seen = Set<String>()
      for x in ((m["response"] as? [String: Any])?["response"] as? [String: Any])?["models"] as? [[String: Any]] ?? [] { let v = x["value"] as? String ?? "", id = x["resolvedModel"] as? String ?? v, n = x["displayName"] as? String ?? id; guard v != "default", seen.insert(id).inserted else { continue }; out.append(Model(tool: "claude", id: id, name: n.lowercased().hasPrefix("claude") ? n : "Claude \(n)", maker: .claude, billing: billing)) }
      done.signal()
    }, other: { _ in })
    guard let t = try? Tracked(bin, Self.common, cwd: env["HOME"] ?? "/", env: env, owner: "detect-claude", out: { lines.feed($0) }, err: { _ in }, exit: { _ in done.signal() }) else { return [] }
    t.send(json(Self.hello)); _ = done.wait(timeout: .now() + 20); t.stop(); return out
  }
  func start(_ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws -> AgentRun {
    if o.far != nil { return try Run("claude", o, on) }; guard let bin = LoginEnv.which("claude") else { throw Tracked.Failed(description: "Claude Code is not installed.") }; return try Run(bin, o, on)
  }

  final class Run: AgentRun {
    private var t: Tracked!, pending: [String: [String: Any]] = [:], seen: [String: (Int, Int)] = [:], calls: [String: Step?] = [:], last = "", model = "", errors = "", over = false; private let cwd: String, server: String?, on: (AgentEvent) -> Void, lock = NSRecursiveLock()
    init(_ bin: String, _ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws {
      cwd = o.cwd; server = o.far; self.on = on; var env = o.env; if o.personal { env["CLAUDE_CODE_DISABLE_CLAUDE_MDS"] = "1" } // Irbis hands them over itself, so none comes twice.
      let lines = JSONLines({ [weak self] m in self?.locked { $0.got(m) } }, other: { [weak self] l in self?.locked { $0.errors += l + "\n" } })
      t = try Tracked.at(o, [bin] + Claude.arguments(o), env: env, out: { lines.feed($0) }, err: { [weak self] d in self?.locked { $0.errors += String(decoding: d, as: UTF8.self) } }, exit: { [weak self] c in lines.end(); self?.locked { $0.fail($0.last + "\n" + $0.errors, c) } })
      t.send(json(Claude.hello)); t.send(json(["type": "user", "message": ["role": "user", "content": [["type": "text", "text": o.prompt]]]]))
    }
    private func locked(_ f: (Run) -> Void) { lock.lock(); defer { lock.unlock() }; f(self) }
    private func fail(_ s: String, _ c: Int32?) { if !over { over = true; on(.failed(.far(server, s, "Claude Code", c))) } }
    private static func tokens(_ u: [String: Any]) -> (Int, Int) { let n = { (k: String) in u[k] as? Int ?? 0 }; return (n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens"), n("output_tokens")) }

    private func got(_ m: [String: Any]) {
      guard !over else { return }; let type = m["type"] as? String, sub = m["subtype"] as? String, msg = m["message"] as? [String: Any]
      if type == "system", sub == "init" { if let s = m["session_id"] as? String { on(.session(s)) } }
      else if type == "assistant", m["parent_tool_use_id"] as? String == nil {
        if let i = msg?["model"] as? String, i != "<synthetic>", i != model { model = i; on(.model(i)) }
        // Parallel tool calls repeat the same message, so each id counts once.
        if let i = msg?["id"] as? String, let u = msg?["usage"] as? [String: Any] { let now = Self.tokens(u); seen[i] = now; on(.usage(Usage(input: seen.values.reduce(0) { $0 + $1.0 }, output: seen.values.reduce(0) { $0 + $1.1 }, context: now.0 + now.1), session: false)) }
        for b in msg?["content"] as? [[String: Any]] ?? [] {
          if b["type"] as? String == "text", let s = b["text"] as? String, s.contains(where: { !$0.isWhitespace }) { last = s; on(.text(s)) }
          if b["type"] as? String == "tool_use" { let d = describe(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:]); on(.action(d.0)); on(.log(.tool, d.1)); if let i = b["id"] as? String { calls[i] = .some(Self.step(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:], d.1)) } }
        }
      } else if type == "user" {
        for b in msg?["content"] as? [[String: Any]] ?? [] where b["type"] as? String == "tool_result" { let s = b["content"] as? String ?? (b["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n"); if s.contains(where: { !$0.isWhitespace }) { on(.log(b["is_error"] as? Bool == true ? .error : .output, String(Secrets.redact(s).prefix(8000)))) }
          if let i = b["tool_use_id"] as? String, let c = calls.removeValue(forKey: i), var c { c.failed = b["is_error"] as? Bool == true; on(.step(c)) } }
        if m["parent_tool_use_id"] as? String == nil, calls.isEmpty { on(.boundary) }
      } else if type == "rate_limit_event" { if let i = m["rate_limit_info"] as? [String: Any] { on(.limits(i)) }
      } else if type == "control_request", let r = m["request"] as? [String: Any], r["subtype"] as? String == "can_use_tool", let i = m["request_id"] as? String {
        pending[i] = r; let tool = r["tool_name"] as? String ?? "", input = r["input"] as? [String: Any] ?? [:]
        if tool == "AskUserQuestion" { on(.question(id: i, (input["questions"] as? [[String: Any]] ?? []).map(Claude.question))) } else if let w = Claude.own(tool, input) { on(.own(id: i, key: w.key, text: w.text, reason: w.reason)) } else { on(.permission(id: i, command: tool == "Bash" ? input["command"] as? String ?? "" : describe(tool, input).1, reason: r["description"] as? String ?? input["description"] as? String)) }
      } else if type == "control_cancel_request" { if let i = m["request_id"] as? String { pending[i] = nil } }
      else if type == "result" {
        // modelUsage and the cost cover the whole session, even after a resume. usage covers only this run.
        let per = m["modelUsage"] as? [String: [String: Any]] ?? [:], n = { (x: [String: Any], k: String) in x[k] as? Int ?? 0 }
        if !per.isEmpty { on(.usage(Usage(input: per.values.reduce(0) { $0 + n($1, "inputTokens") + n($1, "cacheReadInputTokens") + n($1, "cacheCreationInputTokens") }, output: per.values.reduce(0) { $0 + n($1, "outputTokens") }, cost: m["total_cost_usd"] as? Double, window: (per[model] ?? per.values.first)?["contextWindow"] as? Int), session: true)) }
        let s = m["result"] as? String ?? last
        if m["is_error"] as? Bool == true || (sub != nil && sub != "success") { fail(s + "\n" + (m["errors"] as? [String] ?? []).joined(separator: "\n"), nil) } else { over = true; on(.done(s)) }
        t.closeInput()
      }
    }
    private func reply(_ id: String, _ r: [String: Any]) { pending[id] = nil; t.send(json(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": r] as [String: Any]])) }
    func decide(_ id: String, allow: Bool, note: String?) { locked { s in if let r = s.pending[id] { s.reply(id, allow ? ["behavior": "allow", "updatedInput": r["input"] ?? [:]] : ["behavior": "deny", "message": note ?? "The user denied this. Continue without it."]) } } }
    func answer(_ id: String, _ a: [String: String]) { locked { s in if let r = s.pending[id] { var i = r["input"] as? [String: Any] ?? [:]; i["answers"] = a; s.reply(id, ["behavior": "allow", "updatedInput": i]) } } }
    func stop() { locked { $0.over = true }; t.stop() }

    /// What counts as doing the same thing again.
    private static func step(_ tool: String, _ i: [String: Any], _ label: String) -> Step? {
      switch tool { case "Bash": return Step(kind: .command, key: (i["command"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), label: shorten(i["command"] as? String ?? "", 120), failed: false)
      case "Edit", "Write", "NotebookEdit": return Step(kind: .edit, key: tool + String(decoding: (try? JSONSerialization.data(withJSONObject: i, options: .sortedKeys)) ?? Data(), as: UTF8.self), label: label, failed: false); default: return nil }
    }
    /// What the card shows, and what the log says.
    private func describe(_ tool: String, _ i: [String: Any]) -> (String, String) {
      let s = { (k: String) in i[k] as? String ?? "" }, p = i["file_path"] as? String ?? i["notebook_path"] as? String ?? s("path"), f = Disk.relative(p, to: cwd) ?? p
      switch tool {
      case "Bash": return ("Running \(shorten(s("command"), 80))", "$ \(s("command"))"); case "Read": return ("Reading \(f)", "Read \(f)"); case "Edit", "NotebookEdit": return ("Editing \(f)", "Edit \(f)"); case "Write": return ("Writing \(f)", "Write \(f)")
      case "Grep", "Glob": return ("Searching for \(shorten(s("pattern"), 60))", "Search \(s("pattern"))"); case "WebFetch": return ("Reading \(shorten(s("url"), 80))", "Fetch \(s("url"))"); case "WebSearch": return ("Searching the web for \(shorten(s("query"), 60))", "Web search: \(s("query"))")
      case "Skill": return ("Using the skill \(s("skill"))", "Skill \(s("skill"))")
      default: if let w = Claude.own(tool, i) { return ("Using \(shorten(w.text, 60))", "\(tool) \(shorten(String(decoding: json(i), as: UTF8.self), 300))") }; return (tool, "\(tool) \(shorten(String(decoding: json(i), as: UTF8.self), 300))") }
    }
  }
}
