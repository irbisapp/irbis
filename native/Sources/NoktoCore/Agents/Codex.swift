import Foundation

/// OpenAI's Codex, through `codex exec --json`. Its own sandbox holds every command to the agent's copy: no network, no writes elsewhere, no commits.
/// In this mode Codex cannot ask you anything. What the sandbox does not allow simply fails.
final class Codex: AgentTool {
  let id = "codex", name = "Codex", asks = false, browser = false
  // Your config could loosen the sandbox or start other programs outside it, so it is not loaded. The login stays Codex's own.
  static let common = ["exec", "--json", "--color", "never", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check"]

  func detect() -> ToolStatus {
    var s = ToolStatus(id: id, name: name, at: Date().timeIntervalSince1970)
    guard let bin = LoginEnv.which("codex") else { s.installed = false; s.hint = "Not installed"; s.fix = "npm install -g @openai/codex"; return s }
    let env = LoginEnv.get(), home = env["HOME"] ?? "/"
    guard let a = try? Exec.run(bin, ["login", "status"], cwd: home, env: env, timeout: 15), a.code == 0 else { s.hint = "Sign in with your ChatGPT account."; s.fix = "codex login"; return s }
    let said = String(decoding: a.out, as: UTF8.self) + a.err, pays: Model.Billing = said.contains("ChatGPT") ? .subscription : said.localizedCaseInsensitiveContains("api key") ? .perUse : .unknown
    let all = (try? Exec.run(bin, ["debug", "models"], cwd: home, env: env, timeout: 20)).flatMap { try? JSONSerialization.jsonObject(with: $0.out) } as? [String: Any]
    s.models = (all?["models"] as? [[String: Any]] ?? []).filter { $0["visibility"] as? String == "list" }.compactMap { m in (m["slug"] as? String).map { Model(tool: id, id: $0, name: m["display_name"] as? String ?? $0, billing: pays) } }
    s.signedIn = true; if s.models.isEmpty { s.hint = "Codex is signed in, but its list of models could not be read." }; return s
  }
  func start(_ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws -> AgentRun {
    guard let bin = LoginEnv.which("codex") else { throw Tracked.Failed(description: "Codex is not installed.") }; return try Run(bin, o, on)
  }
  /// The sandbox goes before `resume`, which has no such option of its own.
  static func arguments(_ o: RunOptions) -> [String] {
    var a = common + ["--sandbox", o.readOnly ? "read-only" : "workspace-write"]; if !o.model.isEmpty { a += ["--model", o.model] }
    if let r = o.resume { a += ["resume", r] } else { a += o.images.map { "--image=" + $0 } }; return a + ["-"]
  }
  /// Codex wraps each command as `/bin/zsh -lc '…'`. This is what is inside.
  static func plain(_ c: String) -> String {
    guard let r = c.range(of: #"^\S*sh -l?c "#, options: .regularExpression) else { return c }; var o = "", q: Character?, skip = false
    for x in c[r.upperBound...] {
      if skip { if q == "\"", !"\"\\$`".contains(x) { o.append("\\") }; o.append(x); skip = false } else if x == "\\", q != "'" { skip = true } else if x == q { q = nil } else if q == nil, x == "'" || x == "\"" { q = x } else { o.append(x) }
    }; return o
  }

  final class Run: AgentRun {
    private var t: Tracked!, last = "", errors = "", over = false; private let cwd: String, on: (AgentEvent) -> Void, lock = NSRecursiveLock()
    init(_ bin: String, _ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws {
      cwd = o.cwd; self.on = on; let lines = JSONLines({ [weak self] m in self?.locked { $0.got(m) } }, other: { [weak self] l in self?.locked { $0.errors += l + "\n" } })
      t = try Tracked(bin, Codex.arguments(o), cwd: o.cwd, env: o.env, owner: o.owner, out: { lines.feed($0) }, err: { [weak self] d in self?.locked { $0.errors = String(($0.errors + String(decoding: d, as: UTF8.self)).suffix(8000)) } }, exit: { [weak self] c in lines.end(); self?.locked { $0.fail($0.errors, c) } })
      if !o.model.isEmpty { on(.model(o.model)) }; t.send(Data(o.prompt.utf8)); t.closeInput()
    }
    private func locked(_ f: (Run) -> Void) { lock.lock(); defer { lock.unlock() }; f(self) }
    private func fail(_ s: String, _ c: Int32?) { if !over { over = true; on(.failed(.explain(s, "Codex", c))) } }
    private func got(_ m: [String: Any]) {
      guard !over else { return }; let i = m["item"] as? [String: Any] ?? [:], kind = i["type"] as? String, done = m["type"] as? String == "item.completed"
      switch m["type"] as? String {
      case "thread.started": if let s = m["thread_id"] as? String { on(.session(s)) }
      case "item.started", "item.completed":
        switch kind {
        case "agent_message": if done, let s = i["text"] as? String, s.contains(where: { !$0.isWhitespace }) { last = s; on(.text(s)) }
        case "command_execution":
          let c = Codex.plain(i["command"] as? String ?? ""); if !done { on(.action("Running \(shorten(c, 80))")); return on(.log(.tool, "$ \(c)")) }
          let bad = i["status"] as? String == "failed" || (i["exit_code"] as? Int ?? 0) != 0, out = i["aggregated_output"] as? String ?? ""
          if out.contains(where: { !$0.isWhitespace }) || bad { on(.log(bad ? .error : .output, String(Secrets.redact(out.isEmpty ? "It did not run. Codex's sandbox may have blocked it." : out).prefix(8000)))) }
          on(.step(Step(kind: .command, key: c, label: shorten(c, 120), failed: bad))); on(.boundary)
        case "file_change":
          let f = (i["changes"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }.map { Disk.relative($0, to: cwd) ?? $0 }.joined(separator: ", "); if !done { on(.action("Editing \(shorten(f, 80))")); on(.log(.tool, "Edit \(f)")) } else { if i["status"] as? String == "failed" { on(.log(.error, "That edit did not work: \(f)")) }; on(.boundary) }
        case "reasoning": on(.action("Thinking"))
        case "web_search": if !done { on(.action("Searching the web")) } else { on(.log(.tool, "Web search: \(i["query"] as? String ?? "")")) }
        case "error": if done { on(.log(.info, i["message"] as? String ?? "")) }
        default: break }
      // Counts for the whole session, also after a resume.
      case "turn.completed":
        if let u = m["usage"] as? [String: Any] { on(.usage(Usage(input: u["input_tokens"] as? Int ?? 0, output: u["output_tokens"] as? Int ?? 0), session: true)) }; over = true; on(.done(last))
      case "error": errors += (m["message"] as? String ?? "") + "\n"
      case "turn.failed":
        let s = (m["error"] as? [String: Any])?["message"] as? String ?? errors; var f = Failure.explain(s, "Codex", nil); if f.kind == .crash, !s.isEmpty { f.message = "Codex: " + shorten(s, 200) }; over = true; on(.failed(f))
      default: break }
    }
    func decide(_ id: String, allow: Bool, note: String?) {}; func answer(_ id: String, _ answers: [String: String]) {}
    func stop() { locked { $0.over = true }; t.stop() }
  }
}
