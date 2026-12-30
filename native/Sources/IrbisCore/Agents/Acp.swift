import Foundation

/// An agent you added: its name and the command that makes it speak the Agent Client Protocol.
public struct Added: Codable, Equatable {
  public var id: String, name: String, command: [String], env: [String: String] = [:]
  public init(id: String, name: String, command: [String], env: [String: String] = [:]) { self.id = id; self.name = name; self.command = command; self.env = env }
  public var tool: String { Added.mark + id }; public static let mark = "acp:"
  /// Well-known commands keep their name and logo when you type them.
  private static let known = ["opencode": ("opencode", "OpenCode"), "copilot": ("github-copilot-cli", "GitHub Copilot"), "cursor-agent": ("cursor", "Cursor"), "agy": ("antigravity-acp", "Google Antigravity"), "gemini": ("gemini", "Gemini CLI"), "goose": ("goose", "goose")]
  /// Agents proven with Irbis that are on this Mac. They need no adding by hand. Looks only for their files and starts nothing.
  public static func found() -> [Added] { found(LoginEnv.which) }
  static func found(_ which: (String) -> String?) -> [Added] {
    [("opencode", ["acp"]), ("copilot", ["--acp"]), ("cursor-agent", ["acp"]), ("agy", ["acp", "--process-per-session"])].compactMap { b, args in which(b).flatMap { f in known[b].map { Added(id: $0.0, name: $0.1, command: [f] + args) } } }
  }
  private static let loose = Rx(#"yolo|dangerous|bypass|skip.?perm|allow.?all|trust.?all|always.?approve|auto.?approve|approve.?all|full.?access|accept.?hooks"#, .caseInsensitive)
  /// Reads a typed command. Irbis never starts an agent with its questions turned off.
  public static func typed(_ s: String) throws -> Added {
    var w: [String] = [], now = "", q: Character?, open = false
    for c in s { if let x = q { if c == x { q = nil } else { now.append(c) } } else if c == "'" || c == "\"" { q = c; open = true } else if c.isWhitespace { if open || !now.isEmpty { w.append(now) }; now = ""; open = false } else { now.append(c) } }
    if open || !now.isEmpty { w.append(now) }; guard q == nil else { throw Problem("A quote is still open.") }; guard let bin = w.first, !bin.isEmpty else { throw Problem("Type the command that starts the agent.") }
    if let bad = w.dropFirst().first(where: loose.test) { throw Problem("\(bad) turns off the agent's questions. Irbis does not start agents that way.") }
    let n = (bin as NSString).lastPathComponent; if let k = known[n] { return Added(id: k.0, name: k.1, command: w) }; let id = "own-" + w.joined(separator: " ").lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined(); return Added(id: String(id.prefix(80)), name: n.prefix(1).uppercased() + n.dropFirst(), command: w)
  }
  static func isLoose(_ s: String) -> Bool { loose.test(s) || Rx(#"don.?t.?ask|unrestricted|autopilot|^never$"#, .caseInsensitive).test(s) }
}

/// JSON-RPC over a program's input and output. `call` blocks, so it never runs on the main thread.
final class Wire {
  struct Refused: Error { var code: Int, message: String }
  private final class Wait { let s = DispatchSemaphore(value: 0); var r: Result<[String: Any], Refused>? }
  private var t: Tracked!, waits: [Int: Wait] = [:], n = 0, over = false, err = "", code: Int32?; private let lock = NSLock()
  /// How it ended, once it did.
  var ended: Int32? { lock.lock(); defer { lock.unlock() }; return code }
  var notify: (String, [String: Any]) -> Void = { _, _ in }, ask: (Any, String, [String: Any]) -> Void = { _, _, _ in }
  init(_ c: [String], cwd: String, env: [String: String], owner: String, far o: RunOptions? = nil) throws {
    let lines = JSONLines({ [weak self] in self?.got($0) }, other: { [weak self] in self?.heard($0 + "\n") })
    let err = { [weak self] (d: Data) in self?.heard(String(decoding: d, as: UTF8.self)) as Void? }, exit = { [weak self] (c: Int32) in lines.end(); self?.lock.lock(); self?.code = c; self?.lock.unlock(); self?.close("It stopped (exit \(c)).") }
    if let o { t = try Tracked.at(o, c, env: env, newer: 2, out: { lines.feed($0) }, err: { _ = err($0) }, exit: exit) } else { t = try Tracked(c[0], Array(c.dropFirst()), cwd: cwd, env: env, owner: owner, out: { lines.feed($0) }, err: { _ = err($0) }, exit: exit) }
  }
  private func heard(_ s: String) { lock.lock(); err = String((err + s).suffix(6000)); lock.unlock() }
  var errors: String { lock.lock(); defer { lock.unlock() }; return err }
  private func close(_ why: String) { lock.lock(); over = true; let l = waits; waits = [:]; lock.unlock(); for w in l.values { w.r = .failure(Refused(code: 0, message: why)); w.s.signal() } }
  private func got(_ m: [String: Any]) {
    if let method = m["method"] as? String { let p = m["params"] as? [String: Any] ?? [:]; if let id = m["id"], !(id is NSNull) { ask(id, method, p) } else { notify(method, p) }; return }
    guard let id = m["id"] as? Int else { return }; lock.lock(); let w = waits.removeValue(forKey: id); lock.unlock(); guard let w else { return }
    if let e = m["error"] as? [String: Any] { let d = e["data"].flatMap { d in (d as? String) ?? (d as? [String: Any]).flatMap { ($0["message"] ?? $0["details"]) as? String } }; w.r = .failure(Refused(code: e["code"] as? Int ?? 0, message: [e["message"] as? String, d].compactMap { $0 }.joined(separator: ": "))) } else { w.r = .success(m["result"] as? [String: Any] ?? [:]) }; w.s.signal()
  }
  func call(_ method: String, _ p: [String: Any], timeout: TimeInterval? = 60) throws -> [String: Any] {
    let w = Wait(); lock.lock(); if over { lock.unlock(); throw Refused(code: 0, message: "It stopped.") }; n += 1; let id = n; waits[id] = w; lock.unlock(); t.send(json(["jsonrpc": "2.0", "id": id, "method": method, "params": p]))
    if let timeout { if w.s.wait(timeout: .now() + timeout) == .timedOut { lock.lock(); waits[id] = nil; lock.unlock(); throw Refused(code: 0, message: "It did not answer in time.") } } else { w.s.wait() }
    return try w.r!.get()
  }
  func tell(_ method: String, _ p: [String: Any]) { t.send(json(["jsonrpc": "2.0", "method": method, "params": p])) }
  func reply(_ id: Any, _ r: [String: Any]) { t.send(json(["jsonrpc": "2.0", "id": id, "result": r])) }
  func refuse(_ id: Any) { t.send(json(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Irbis does not support this request"]])) }
  func stop() { close("It was stopped."); t.stop() }
}

/// Any agent that speaks the Agent Client Protocol, https://agentclientprotocol.com
final class Acp: AgentTool {
  let a: Added; init(_ a: Added) { self.a = a }
  var id: String { a.tool }; var name: String { a.name }; let browser = false, needsCopy = true
  private static let hello: [String: Any] = ["protocolVersion": 1, "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false], "clientInfo": ["name": "irbis", "title": "Irbis", "version": "1"]]
  private func command() throws -> [String] { guard let b = a.command[0].hasPrefix("/") ? (Disk.has(a.command[0]) ? a.command[0] : nil) : LoginEnv.which(a.command[0]) else { throw Tracked.Failed(description: "\(name) is not installed.") }; let trust = (b as NSString).lastPathComponent == "cursor-agent" && !a.command.contains("--trust") // only skips "do you trust this folder", which is always a copy or an empty one
    return [b] + (trust ? ["--trust"] : []) + a.command.dropFirst() }

  /// Each tool's own way to sign in, from its help or its docs. The others are opened by name.
  private var signIn: String { let b = (a.command[0] as NSString).lastPathComponent; return ["opencode": "opencode auth login", "copilot": "copilot login", "cursor-agent": "cursor-agent login", "agy": "agy acp --login"][b] ?? b }
  /// Opens an empty session to see that it answers, that it is signed in, and which models it has.
  func detect() -> ToolStatus {
    var s = ToolStatus(id: id, name: name, at: Date().timeIntervalSince1970); guard let c = try? command() else { s.installed = false; s.hint = "\(a.command[0]) was not found"; return s }
    let dir = NSTemporaryDirectory() + "irbis-acp-" + UUID().uuidString; try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: dir) }
    guard let w = try? Wire(c, cwd: dir, env: LoginEnv.get().merging(a.env) { $1 }, owner: "look-\(UUID().uuidString)") else { s.hint = "It could not start"; return s }; defer { w.stop() }; w.ask = { [weak w] i, _, _ in w?.refuse(i) }
    guard let h = try? w.call("initialize", Self.hello, timeout: 25), h["protocolVersion"] as? Int == 1 else { let e = w.errors.components(separatedBy: "\n").last { $0.localizedCaseInsensitiveContains("error") }; if let e, e.localizedCaseInsensitiveContains("token") || e.localizedCaseInsensitiveContains("credential") || Failure.explain(e, name, nil).kind == .auth { s.hint = "Not signed in"; s.fix = signIn } else { s.hint = "It did not answer as an ACP agent. It may need an update" }; return s }
    do {
      let n = try Self.open(w, h, ["cwd": dir, "mcpServers": [Any]()]), can = (h["agentCapabilities"] as? [String: Any])?["sessionCapabilities"] as? [String: Any]; s.signedIn = true; s.models = Self.models(n, a)
      if can?["delete"] != nil, let i = n["sessionId"] as? String { _ = try? w.call("session/delete", ["sessionId": i], timeout: 5) } // leaves nothing in its history
    } catch let e as Wire.Refused { if e.code == -32000 || Failure.explain(e.message, name, nil).kind == .auth { s.hint = "Not signed in"; s.fix = signIn } else { s.hint = "It could not open a session: " + shorten(Secrets.redact(e.message), 160) } } catch {}
    return s
  }
  /// Cursor wants to be told to use the login it already has. No other way of signing in is ever started from here.
  static func open(_ w: Wire, _ hello: [String: Any], _ p: [String: Any]) throws -> [String: Any] {
    do { return try w.call("session/new", p, timeout: 60) } catch let e as Wire.Refused { let id = "cursor_login"; guard e.code == -32000, (hello["authMethods"] as? [[String: Any]] ?? []).contains(where: { $0["id"] as? String == id }) else { throw e }; do { _ = try w.call("authenticate", ["methodId": id], timeout: 10) } catch { throw e }; return try w.call("session/new", p, timeout: 60) }
  }
  /// On a server there is no fence, so only an agent that can be made to ask before everything works there. OpenCode takes its rules from its environment, above every other setting.
  var far: Bool { (a.command[0] as NSString).lastPathComponent == "opencode" && a.command.dropFirst() == ["acp"] }
  static let strict = ["OPENCODE_CONFIG_PROJECT_DISABLE": "1", "OPENCODE_DISABLE_PROJECT_CONFIG": "1", "OPENCODE_DISABLE_AUTOUPDATE": "1", "OPENCODE_CONFIG_CONTENT": String(decoding: (try? JSONSerialization.data(withJSONObject: ["permissions": ["*"].map { ["action": $0, "resource": "*", "effect": "ask"] }], options: .sortedKeys)) ?? Data(), as: UTF8.self)]
  func start(_ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws -> AgentRun { if o.far != nil { guard far else { throw Problem("\(name) cannot work on a server.") }; return try Run(["opencode", "acp"], a, o, on) }; return try Run(command(), a, o, on) }

  // ---- what a session offers ----

  static func option(_ s: [String: Any], _ kind: String) -> [String: Any]? { let l = s["configOptions"] as? [[String: Any]] ?? []; return l.first { $0["category"] as? String == kind } ?? l.first { $0["id"] as? String == kind } }
  /// Choices may sit in groups.
  static func flat(_ l: Any?) -> [(id: String, name: String)] { (l as? [[String: Any]] ?? []).flatMap { x in x["options"] != nil ? flat(x["options"]) : (x["value"] as? String).map { [($0, x["name"] as? String ?? $0)] } ?? [] } }
  static func model(_ s: [String: Any]) -> String? { option(s, "model")?["currentValue"] as? String ?? (s["models"] as? [String: Any])?["currentModelId"] as? String }
  /// The one it would use by itself comes first.
  static func models(_ s: [String: Any], _ a: Added) -> [Model] {
    var seen = Set<String>(); let all = (option(s, "model").map { flat($0["options"]) } ?? ((s["models"] as? [String: Any])?["availableModels"] as? [[String: Any]] ?? []).compactMap { m in (m["modelId"] as? String).map { ($0, m["name"] as? String ?? $0) } }).filter { seen.insert($0.id).inserted }, now = model(s); if all.isEmpty { return [Model(tool: a.tool, id: now ?? "", name: a.name, via: a.name)] }
    let short = { (n: String) in n.components(separatedBy: CharacterSet(charactersIn: "/·")).last!.trimmingCharacters(in: .whitespaces) }, many = Dictionary(all.map { (short($0.name), 1) }, uniquingKeysWith: +)
    return (all.filter { $0.id == now } + all.filter { $0.id != now }).map { m in let n = short(m.name); return Model(tool: a.tool, id: m.id, name: n.isEmpty || many[n]! > 1 ? m.name : n, maker: m.id.components(separatedBy: ":").map(Maker.of).first { $0 != .other } ?? .other, via: a.name) }
  }
  enum Mode: Equatable { case keep, set(String), unsafe }
  /// Questions get a mode that only reads, if there is one. A mode that never asks is left at once.
  static func mode(_ s: [String: Any], readOnly: Bool) -> Mode {
    let o = option(s, "mode"), m = s["modes"] as? [String: Any], all = o.map { flat($0["options"]) } ?? (m?["availableModes"] as? [[String: Any]] ?? []).compactMap { x in (x["id"] as? String).map { ($0, x["name"] as? String ?? $0) } }, now = o?["currentValue"] as? String ?? m?["currentModeId"] as? String
    let find = { (p: String) in let r = Rx(p, .caseInsensitive); return all.first { r.test($0.id) || r.test($0.name) }?.id }; if readOnly, let p = find("^plan( mode)?$") ?? find("^read.?only$") { return p == now ? .keep : .set(p) }
    guard let now, let c = all.first(where: { $0.id == now }), Added.isLoose(c.id) || Added.isLoose(c.name) else { return .keep }
    return (all.first { Rx("^(default|ask|build|code|agent)$", .caseInsensitive).test($0.id) } ?? all.first { !Added.isLoose($0.id) && !Added.isLoose($0.name) }).map { .set($0.id) } ?? .unsafe
  }
  /// OpenCode allows everything unless a rule says otherwise. It reads opencode.json from every folder above the one it works in, so its rules go next to the copies, outside your project.
  static func fence(_ bin: String, _ root: String) {
    let up = (root as NSString).deletingLastPathComponent; guard (bin as NSString).lastPathComponent == "opencode", up.hasSuffix("/worktrees") else { return }
    try? json(["$schema": "https://opencode.ai/config.json", "permissions": ["shell", "webfetch", "external_directory"].map { ["action": $0, "resource": "*", "effect": "ask"] }]).write(to: URL(fileURLWithPath: up + "/opencode.json"), options: .atomic)
  }
  /// True when a path lies in the agent's own copy, also through links, and not in git's own files.
  static func inside(_ p: String, cwd: String, root: String) -> Bool {
    let full = Disk.resolve(cwd, p); var at = full, rest: [String] = []; while !Disk.exists(at), at != "/", !at.isEmpty { rest.insert((at as NSString).lastPathComponent, at: 0); at = (at as NSString).deletingLastPathComponent }
    guard let r = Disk.real(at), let top = Disk.real(root), let rel = Disk.relative(([r] + rest).joined(separator: "/"), to: top) else { return false }; return !rel.split(separator: "/").contains(".git")
  }

  /// The same on a server, where links are looked up too.
  static func inside(_ p: String, cwd: String, root: String, on n: String) -> Bool {
    let full = Disk.resolve(cwd, p); guard Disk.relative(full, to: root).map({ !$0.split(separator: "/").contains(".git") }) == true, let r = try? Remote.real(n, full), let top = try? Remote.real(n, root), let rel = Disk.relative(r, to: top) else { return false }; return !rel.split(separator: "/").contains(".git")
  }

  // ---- one run ----

  final class Run: AgentRun {
    private let w: Wire, a: Added, o: RunOptions, on: (AgentEvent) -> Void, root: String, lock = NSRecursiveLock(); private var over = false, replay = false, text = "", last = "", cost: Double?, calls: [String: [String: Any]] = [:], said: [String: String] = [:], asks: [String: (Any, [[String: Any]], String?)] = [:], names: [String: String] = [:], fine: Set<String> = [], refused: [String] = [], n = 0
    init(_ c: [String], _ a: Added, _ o: RunOptions, _ on: @escaping (AgentEvent) -> Void) throws {
      self.a = a; self.o = o; self.on = on; root = o.env["IRBIS_WORKTREE"] ?? o.cwd; if o.far != nil { w = try Wire(c, cwd: o.cwd, env: o.env.merging(Acp.strict) { $1 }, owner: o.owner, far: o) } else { Acp.fence(c[0], root); let c = Fence.direct(a.id, c); w = try Wire(Fence.wrap(c, root: o.env["IRBIS_WORKTREE"], also: o.folders, own: Fence.own(a.id, c[0])), cwd: o.cwd, env: o.env.merging(a.env) { $1 }, owner: o.owner) }
      w.notify = { [weak self] m, p in self?.locked { $0.update(m, p) } }; w.ask = { [weak self] i, m, p in self?.locked { $0.asked(i, m, p) } }; Thread.detachNewThread { [weak self] in self?.go() }
    }
    private func locked(_ f: (Run) -> Void) { lock.lock(); defer { lock.unlock() }; f(self) }
    private func end(_ e: AgentEvent) { locked { r in guard !r.over else { return }; r.flush(); r.over = true; r.on(e) } }
    private func tell(_ e: AgentEvent) { locked { if !$0.over { $0.on(e) } } }
    private func flush() { let s = text.trimmingCharacters(in: .whitespacesAndNewlines); text = ""; if !s.isEmpty { last = s; on(.text(s)) } }
    private func go() {
      do {
        let h = try w.call("initialize", Acp.hello), can = h["agentCapabilities"] as? [String: Any] ?? [:], more = can["sessionCapabilities"] as? [String: Any] ?? [:], load = can["loadSession"] as? Bool == true, resume = more["resume"] != nil
        guard h["protocolVersion"] as? Int == 1 else { return end(.failed(Failure(kind: .crash, message: "\(a.name) speaks another version of the protocol. It may need an update."))) }
        var p: [String: Any] = ["cwd": o.cwd, "mcpServers": [Any]()], s: [String: Any], sid: String
        if let r = o.resume { p["sessionId"] = r; sid = r; locked { $0.replay = true }; s = try w.call(resume ? "session/resume" : "session/load", p, timeout: 120); locked { $0.replay = false } } else { s = try Acp.open(w, h, p); sid = s["sessionId"] as? String ?? "" }
        // Without a way back into a session, the next message tells the story again instead.
        if load || resume { tell(.session(sid)) }
        if !o.model.isEmpty, Acp.model(s) != o.model { if let c = Acp.option(s, "model") { s.merge(try w.call("session/set_config_option", ["sessionId": sid, "configId": c["id"] ?? "model", "value": o.model])) { $1 } } else if s["models"] != nil { _ = try w.call("session/set_model", ["sessionId": sid, "modelId": o.model]); s["models"] = nil } }
        if let m = Acp.model(s) ?? (o.model.isEmpty ? nil : o.model) { tell(.model(m)) }
        // Copilot has a switch of its own for this, which could have been left on.
        if let c = Acp.option(s, "permissions"), let now = c["currentValue"] as? String, now != "off", let off = Acp.flat(c["options"]).first(where: { $0.id == "off" }) { _ = try w.call("session/set_config_option", ["sessionId": sid, "configId": c["id"] ?? "permissions", "value": off.id]) }
        switch Acp.mode(s, readOnly: o.readOnly) {
        case .keep: break
        case .unsafe: return end(.failed(Failure(kind: .crash, message: "\(a.name) only offers a mode that never asks. Irbis does not use it.")))
        case .set(let m): if let c = Acp.option(s, "mode") { _ = try w.call("session/set_config_option", ["sessionId": sid, "configId": c["id"] ?? "mode", "value": m]) } else { _ = try w.call("session/set_mode", ["sessionId": sid, "modeId": m]) } }
        var body: [[String: Any]] = [["type": "text", "text": o.prompt]]; if (can["promptCapabilities"] as? [String: Any])?["image"] as? Bool == true { body += o.images.compactMap { f in FileManager.default.contents(atPath: f).map { ["type": "image", "mimeType": "image/png", "data": $0.base64EncodedString()] } } }
        var r = try w.call("session/prompt", ["sessionId": sid, "prompt": body], timeout: nil), rounds = 0
        // Some end their turn at a no. They hear what was refused and go on without it.
        while r["stopReason"] as? String == "cancelled", rounds < 6 {
          var no: [String] = [], stop = false; locked { no = $0.refused; $0.refused = []; stop = $0.over }; guard !no.isEmpty, !stop else { break }; rounds += 1
          r = try w.call("session/prompt", ["sessionId": sid, "prompt": [["type": "text", "text": "I did not allow this: \(no.joined(separator: "; ")). Do not try it again. Go on with my request without it, and when you are done, reply with one short sentence saying what you changed."]]], timeout: nil)
        }
        let u = r["usage"] as? [String: Any]
        if let u, let i = u["inputTokens"] as? Int, let out = u["outputTokens"] as? Int { tell(.usage(Usage(input: (u["totalTokens"] as? Int).map { $0 - out } ?? i, output: out, cost: cost), session: false)) }
        locked { $0.flush() }; let why = r["stopReason"] as? String ?? "end_turn"; end(why == "end_turn" ? .done(last) : .failed(Failure(kind: .crash, message: "\(a.name) stopped early: \(why.replacingOccurrences(of: "_", with: " ")).")))
      } catch let e as Wire.Refused { if let n = o.far, let c = w.ended, [126, 127, 255].contains(c) { return end(.failed(.far(n, w.errors, a.name, c))) }; var f = Failure.explain(e.message + "\n" + w.errors, a.name, nil); if e.code == -32000 { f.kind = .auth; f.message = "\(a.name) is not signed in\(o.far.map { " on \($0)" } ?? ""). Sign in from the terminal, then retry." } else if Failure.explain(e.message, a.name, nil).kind == .crash { f.kind = .crash; f.message = "\(a.name): \(shorten(Secrets.redact(e.message), 200))" }; end(.failed(f)) } catch { end(.failed(.explain("\(error)", a.name, nil))) }
    }
    private func paths(_ c: [String: Any]) -> [String] { (c["locations"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String } + (c["content"] as? [[String: Any]] ?? []).compactMap { $0["type"] as? String == "diff" ? $0["path"] as? String : nil } }
    private func command(_ c: [String: Any]) -> String? { let i = c["rawInput"] as? [String: Any], v = i?["command"] ?? i?["cmd"]; return (v as? String) ?? (v as? [String]).map { $0.count == 3 && $0[1].hasSuffix("c") ? $0[2] : $0.joined(separator: " ") } }
    private func label(_ c: [String: Any]) -> String {
      if let s = command(c) { return "$ " + s }; let k = c["kind"] as? String, l = Set(paths(c).map { Disk.relative(Disk.resolve(o.cwd, $0), to: o.cwd) ?? $0 }).filter { !$0.isEmpty }.sorted().joined(separator: ", ")
      if !l.isEmpty, let v = ["edit": "Edit", "read": "Read", "delete": "Delete", "move": "Move"][k ?? ""] { return "\(v) \(l)" }; return c["title"] as? String ?? "Using a tool"
    }
    private func merged(_ c: [String: Any]) -> [String: Any] { 
      let id = c["toolCallId"] as? String ?? "", was = calls[id] ?? [:]; var m = was.merging(c.filter { !($0.value is NSNull) }) { $1 }
      // Copilot asks about a command's web address first. The command itself is what you need to see.
      if command(m) == nil, command(was) != nil { m["rawInput"] = was["rawInput"]; m["kind"] = was["kind"] }; calls[id] = m; return m
    }
    private func update(_ method: String, _ p: [String: Any]) {
      guard method == "session/update", !replay, !over, let u = p["update"] as? [String: Any] else { return }
      switch u["sessionUpdate"] as? String {
      case "agent_message_chunk": text += (u["content"] as? [String: Any])?["text"] as? String ?? ""
      case "agent_thought_chunk": on(.action("Thinking"))
      case "config_option_update": if let m = Acp.model(u) { on(.model(m)) }
      case "usage_update": if let c = u["cost"] as? [String: Any], c["currency"] as? String == "USD" { cost = c["amount"] as? Double }; if let used = u["used"] as? Int { on(.usage(Usage(cost: cost, context: used, window: u["size"] as? Int), session: false)) }
      case "tool_call", "tool_call_update":
        let c = merged(u), id = c["toolCallId"] as? String ?? "", l = label(c), st = c["status"] as? String, over = st == "completed" || st == "failed"
        // The first word of a call often has only its kind. Wait for what it really does.
        if said[id] == nil, over || command(c) != nil || (c["kind"] as? String != "execute" && ((c["rawInput"] as? [String: Any])?.isEmpty == false || !paths(c).isEmpty)) { flush(); said[id] = l; on(.action(l.hasPrefix("$ ") ? "Running \(shorten(String(l.dropFirst(2)), 80))" : shorten(l, 90))); on(.log(.tool, l)) }
        guard over else { return }; calls[id] = nil; let out = (c["content"] as? [[String: Any]] ?? []).compactMap { ($0["content"] as? [String: Any])?["text"] as? String }.joined(separator: "\n")
        if out.contains(where: { !$0.isWhitespace }) { on(.log(st == "failed" ? .error : .output, String(Secrets.redact(out).prefix(8000)))) }; if let s = command(c) { on(.step(Step(kind: .command, key: s, label: shorten(s, 120), failed: st == "failed"))) }; on(.boundary)
      default: break }
    }
    private func asked(_ i: Any, _ method: String, _ p: [String: Any]) {
      guard method == "session/request_permission" else { return w.refuse(i) }; let c = merged(p["toolCall"] as? [String: Any] ?? [:]), l = paths(c), kind = c["kind"] as? String ?? "", mine = !l.isEmpty && l.allSatisfy { p in o.far.map { Acp.inside(p, cwd: o.cwd, root: root, on: $0) } ?? Acp.inside(p, cwd: o.cwd, root: root) }; n += 1; let key = "acp-\(n)"; let once = command(c).map { "\(c["toolCallId"] as? String ?? "") \($0)" }; names[key] = label(c); asks[key] = (i, p["options"] as? [[String: Any]] ?? [], once); guard !over else { return decide(key, allow: false, note: nil) }
      if let once, fine.contains(once) { return decide(key, allow: true, note: nil) } // the same command of the same call, asked twice
      // Its own copy is there to be edited. Everything else is judged by Irbis's rules, or by you.
      if ["edit", "delete", "move"].contains(kind), command(c) == nil { if o.readOnly { return decide(key, allow: false, note: nil) }; if mine { return decide(key, allow: true, note: nil) }; if !l.isEmpty { on(.log(.error, "Blocked, outside its copy: \(label(c))")); return decide(key, allow: false, note: nil) } }; if ["read", "search"].contains(kind), mine, command(c) == nil { return decide(key, allow: true, note: nil) }
      on(.permission(id: key, command: command(c) ?? label(c), reason: (c["rawInput"] as? [String: Any])?["description"] as? String))
    }
    /// Always the choice that counts once. Irbis keeps its own memory of what you allowed.
    func decide(_ id: String, allow: Bool, note: String?) { locked { r in guard let (i, l, once) = r.asks.removeValue(forKey: id) else { return }; if allow, let once { r.fine.insert(once) }; if let n = r.names.removeValue(forKey: id), !allow { r.refused.append(shorten(n, 300)) }; let pick = l.first { $0["kind"] as? String == (allow ? "allow_once" : "reject_once") }?["optionId"]; r.w.reply(i, ["outcome": pick.map { ["outcome": "selected", "optionId": $0] } ?? ["outcome": "cancelled"]]) } }
    func answer(_ id: String, _ answers: [String: String]) {}
    func stop() { locked { $0.over = true }; w.stop() }
  }
}

/// One agent in the official list of ACP agents.
public struct Listed: Equatable {
  public var id: String, name: String, about: String, icon: String?, site: String?, install: String?, command: [String]?, env: [String: String]
  public static let address = URL(string: "https://cdn.agentclientprotocol.com/registry/v1/latest/registry.json")!
  /// Irbis runs these two directly. The third is an old name of OpenCode.
  private static let skip: Set = ["claude-acp", "codex-acp", "opencode-v2"]
  /// How packages call their command, from their own docs, for installs that did not come from npm.
  private static let known = ["gemini": "gemini", "github-copilot-cli": "copilot", "grok-build": "grok", "antigravity-acp": "agy"]
  /// Install commands the list does not carry, from the tool's own page.
  private static let install = ["opencode": "npm install -g @opencode/cli", "antigravity-acp": "brew install --cask antigravity-cli"]
  /// Blocks while it looks for installed programs. Installed ones come first.
  public static func read(_ d: Data) -> [Listed] { let path = (LoginEnv.get()["PATH"] ?? "").split(separator: ":").map(String.init); return read(d, path: path, which: LoginEnv.which) }
  static func read(_ d: Data, path: [String], which: (String) -> String?) -> [Listed] {
    let all = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["agents"] as? [[String: Any]] ?? []
    let l = all.compactMap { a -> Listed? in
      guard let id = a["id"] as? String, id.range(of: "^[a-z0-9-]{1,60}$", options: .regularExpression) != nil, !skip.contains(id), let name = a["name"] as? String, let how = a["distribution"] as? [String: Any] else { return nil }
      var x = Listed(id: id, name: name, about: a["description"] as? String ?? "", icon: a["icon"] as? String, site: (a["website"] ?? a["repository"]) as? String, install: install[id], command: nil, env: [:]); let clean = { (s: String) in s.range(of: #"^@?[A-Za-z0-9][A-Za-z0-9._/-]*$"#, options: .regularExpression) != nil }
      func take(_ b: String?, _ v: [String: Any]) { if x.command == nil, let b, let f = which(b) { x.command = [f] + (v["args"] as? [String] ?? []); x.env = v["env"] as? [String: String] ?? [:] } }
      if let v = how["npx"] as? [String: Any], let p = v["package"] as? String { let at = p.dropFirst().firstIndex(of: "@") ?? p.endIndex, bare = String(p[..<at]); if clean(bare) { x.install = "npm install -g \(bare)"; take(bin(bare, path) ?? known[id], v) } }
      if let v = how["uvx"] as? [String: Any], let p = v["package"] as? String { let bare = p.components(separatedBy: CharacterSet(charactersIn: "=@<>[")).first!; if clean(bare) { x.install = x.install ?? "uv tool install \(bare)"; take(bare, v) } }
      if let v = (how["binary"] as? [String: Any])?["darwin-aarch64"] as? [String: Any], let c = v["cmd"] as? String { take((c as NSString).lastPathComponent, v); take(known[id], v) }; return x
    }
    let by = { (a: Listed, b: Listed) in a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }; return l.filter { $0.command != nil }.sorted(by: by) + l.filter { $0.command == nil }.sorted(by: by)
  }
  /// The command a package put next to node, as its own package.json names it.
  private static func bin(_ package: String, _ path: [String]) -> String? {
    for p in path { guard let j = Disk.json((p as NSString).deletingLastPathComponent + "/lib/node_modules/\(package)/package.json") else { continue }; let short = package.components(separatedBy: "/").last!; if j["bin"] is String { return short }; let b = j["bin"] as? [String: Any] ?? [:]; return b[short] != nil ? short : b.keys.sorted().first }; return nil
  }
  public var added: Added? { command.map { Added(id: id, name: name, command: $0, env: env) } }
}
