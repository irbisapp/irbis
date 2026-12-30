import Foundation

/// What another model thinks of a finished change. It reads and never writes. Its notes stand on the lines, and only you send them on.
public struct Opinion: Codable, Equatable {
  public enum State: String, Codable { case working, done, failed }
  public var model: Model, state = State.working, words = "", found = 0, tokens = 0
  static func ask(_ c: Card, _ diff: String) -> String {
    var i = Item(kind: .card, label: c.request, text: diff.count > 120_000 ? String(diff.prefix(120_000)) + "\n[cut]" : diff); i.request = c.request
    return """
    # My request

    Another agent made a change in this folder. Read the change and whatever around it you need, and tell me what is wrong with it. You only read: do not edit files, and do not run commands that write.

    \(Prompt.context([i]))

    # How to answer

    - Name real problems only: bugs, cases it misses, things it breaks, parts of the request it did not do. No praise, no style, no guesses. At most 8.
    - Use the line numbers of the files as they are now, after the change, and pick lines that the change touched when you can.
    - Reply with only this JSON and nothing around it: {"verdict": "one short plain sentence", "problems": [{"path": "file in this folder", "line": 12, "text": "what is wrong, and what to do"}]}
    - If you found nothing, "problems" is empty and the verdict says so.
    """
  }
  /// The answer, also when the model wrapped it in words. Without any JSON its words are all there is.
  static func read(_ s: String, dir: String) -> (words: String, notes: [Remark]) {
    let plain = s.trimmingCharacters(in: .whitespacesAndNewlines), short = { (t: String, n: Int) in let t = Remark.clean(Secrets.redact(t)); return t.count > n ? String(t.prefix(n)) + "…" : t }
    var at = plain.startIndex, o: [String: Any]?; while o == nil, let a = plain.range(of: "{", range: at..<plain.endIndex), let z = plain.range(of: "}", options: .backwards, range: a.lowerBound..<plain.endIndex) { let x = try? JSONSerialization.jsonObject(with: Data(plain[a.lowerBound..<z.upperBound].utf8)) as? [String: Any]; if x?["verdict"] != nil || x?["problems"] != nil { o = x } else { at = a.upperBound } }
    guard let o else { return (short(plain, 600), []) }
    let l = (o["problems"] as? [[String: Any]] ?? []).prefix(12).compactMap { p -> Remark? in
      guard let t = p["text"] as? String, var f = p["path"] as? String else { return nil }; let w = short(t, 1200); guard !w.isEmpty else { return nil }; if f.hasPrefix(dir + "/") { f = String(f.dropFirst(dir.count + 1)) }; while f.hasPrefix("./") { f = String(f.dropFirst(2)) }
      return Remark(path: f, line: max(1, (p["line"] as? NSNumber)?.intValue ?? 1), text: w) }
    return (short(o["verdict"] as? String ?? "", 400), l)
  }
}
extension Manager {
  final class Eye { var run: AgentRun?, over = false, end: (Result<String, Error>) -> Void = { _ in } }
  public func canOpine(_ c: Card) -> Bool { c.state == .done && c.kind != .explain && !c.files.isEmpty && c.opinion?.state != .working }
  public func opine(_ id: String, _ m: Model) async throws {
    let a = try must(id); guard canOpine(a.card), !a.busy, eyes[id] == nil else { throw Problem("Only a finished change can be looked at.") }; guard let tool = Tools.find(m.tool) else { throw Problem("\(m.name) is no longer available.") }
    let far = Remote.server(a.own.project); if let far, !tool.far { throw Problem("\(m.name) cannot work on \(far).") }
    let e = Eye(), token = a.token, dir = store.folder(id); eyes[id] = e; set(a) { $0.opinion = Opinion(model: m); $0.remarks = ($0.remarks ?? []).filter { $0.by == nil }.nonempty }
    func done(_ o: Opinion?) { if eyes[id] === e { eyes[id] = nil; if agents[id] === a { set(a) { $0.opinion = o } } } }
    do {
      let info = try await background { try RepoInfo.read(a.own.project) }, cwd = try await prepare(a, info, token), base = Remote.plain(cwd); if let far { try await deps(a, far, token) }; let env = try await environment(a), diff = try await background { Disk.read(dir + "/change.diff", max: 5_000_000) ?? "" }; guard !e.over else { return done(nil) }
      let o = RunOptions(owner: id + "-eye", cwd: base, prompt: Opinion.ask(a.card, diff), model: m.id, readOnly: true, resume: nil, folders: [], env: env, far: far); var used = 0, last = ""
      let said: String = try await withCheckedThrowingContinuation { c in
        var open = true; e.end = { r in guard open else { return }; open = false; c.resume(with: r) }; DispatchQueue.main.asyncAfter(deadline: .now() + 900) { e.end(.failure(Problem("It took longer than 15 minutes."))) }
        DispatchQueue.global(qos: .userInitiated).async {
          let r = Result { try tool.start(o) { v in DispatchQueue.main.async { MainActor.assumeIsolated {
            switch v { case .text(let t): last = t; case .usage(let u, _): used = max(used, u.total); case .permission(let q, _, _): e.run?.decide(q, allow: false, note: "Only read. Answer with what you know."); case .own(let q, _, _, _): e.run?.decide(q, allow: false, note: nil); case .question(let q, _): e.run?.answer(q, [:]); case .limits(let i): self.got(i)
            case .done(let s): e.end(.success(s.contains("{") || last.isEmpty ? s : last)); case .failed(let f): e.end(.failure(Problem(f.message))); default: break } } } } }
          DispatchQueue.main.async { MainActor.assumeIsolated { switch r { case .success(let v): if e.over || !open { DispatchQueue.global().async { v.stop() } } else { e.run = v }; case .failure(let x): e.end(.failure(x)) } } }
        }
      }
      let r = e.run; e.run = nil; try? await background { r?.stop() }; guard !e.over, a.token == token, a.card.state == .done else { return done(nil) }
      // Whatever it wrote after all is not part of the change.
      if let res = a.own.result { let keep = a.card.leftOut.map(\.path), w = a.own.worktree; try? await background { try Self.reset(w, to: res, keep: keep) } }
      var (words, notes) = Opinion.read(said, dir: base); let mine = Set(a.card.files.map(\.path)), other = notes.filter { !mine.contains($0.path) }; notes.removeAll { !mine.contains($0.path) }
      if !other.isEmpty { words = ([words] + other.map { "\($0.path), line \($0.line): \($0.text)" }).filter { !$0.isEmpty }.joined(separator: "\n") }
      if far == nil { let l = notes; notes = (try? await background { l.map { r in var r = r; if let t = Disk.read(cwd + "/" + r.path) { let s = t.components(separatedBy: "\n"); r.line = min(r.line, max(1, s.count)); r.code = s[r.line - 1] }; return r } }) ?? l }
      guard !e.over, a.token == token, a.card.state == .done else { return done(nil) }
      for var n in notes { n.by = m.name; set(a) { $0.remarks = Remark.put(n, in: $0.remarks ?? []) } }; log(a, .info, "\(m.name) read the change. \(words)"); done(Opinion(model: m, state: .done, words: words, found: notes.count + other.count, tokens: used))
    } catch { let r = e.run; e.run = nil; try? await background { r?.stop() }; done(e.over ? nil : Opinion(model: m, state: .failed, words: "\(error)")) }
  }
  /// Ends the reading. Before Keep, Toss and every new message, because they change what it reads.
  public func endOpinion(_ id: String) { guard let e = eyes[id] else { return }; e.over = true; let r = e.run; e.run = nil; DispatchQueue.global().async { r?.stop(); Tracked.stop(owner: id + "-eye") }; e.end(.failure(Problem("Stopped"))); eyes[id] = nil; if let a = agents[id] { set(a) { $0.opinion = nil } } }
}
extension Array { var nonempty: [Element]? { isEmpty ? nil : self } }
