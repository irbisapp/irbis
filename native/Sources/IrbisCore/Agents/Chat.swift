import Foundation

/// The chat with an agent: made from its log, plus messages that still wait. The Mac and the phone show the same one.
public struct ChatLine: Equatable {
  public enum Kind: String { case you, agent, note, bad }
  /// What is true about a message of yours: given to the agent, or still waiting.
  public enum Mail: String { case sent, queued, held }
  public var kind: Kind, text: String, mail: Mail? = nil, id: String? = nil

  public static func of(_ c: Card, _ log: [LogLine]) -> [ChatLine] {
    var l = [ChatLine(kind: .you, text: c.request, mail: .sent)], notes: [String] = [], files = 0, runs = 0
    func flush() { var p = notes; if runs > 0 { p.insert(runs == 1 ? "Ran a command" : "Ran \(runs) commands", at: 0) }; if files > 0 { p.insert(files == 1 ? "Read a file" : "Read \(files) files", at: 0) }; if !p.isEmpty { l.append(ChatLine(kind: .note, text: p.joined(separator: " · "))) }; notes = []; files = 0; runs = 0 }
    func add(_ k: Kind, _ t: String) { flush(); l.append(ChatLine(kind: k, text: t, mail: k == .you ? .sent : nil)) }
    for s in LogStep.of(log, request: c.request) {
      switch s.kind {
      case .you: add(.you, s.out.first?.text ?? s.text); case .said: add(.agent, s.out.first?.text ?? s.text)
      case .read: files += max(1, s.out.count); case .run: runs += 1
      case .edit: if notes.last != s.text { notes.append(s.text) }; if notes.count >= 3 { flush() }
      case .blocked: add(.bad, s.text); case .check: flush(); l.append(ChatLine(kind: .note, text: "Irbis ran \(s.text)"))
      case .note: if s.bad { add(.bad, s.text) } else if s.text.hasPrefix("Allowed") || s.text.hasPrefix("Denied") || s.text.hasPrefix("Paused") { flush(); l.append(ChatLine(kind: .note, text: s.text)) }
      case .search, .web, .other: break }
    }
    flush()
    // Given to Irbis already, but the agent waits for a free place.
    if c.state == .queued, let last = c.redirects.last, l.last(where: { $0.kind == .you })?.text != last { l.append(ChatLine(kind: .you, text: last, mail: .queued)) }
    if c.state == .queued, c.redirects.isEmpty { l[0].mail = .queued }
    let held = ![.queued, .working, .needsMe].contains(c.state); for m in c.outbox ?? [] { l.append(ChatLine(kind: .you, text: m.text, mail: held ? .held : .queued, id: m.id)) }
    return l
  }
}

extension Manager {
  /// A message for an agent. It goes in at once when the agent is free, and waits for it otherwise. The same id is only ever taken once.
  /// It is only words for the agent: it answers no question, and allows nothing.
  @discardableResult public func send(_ id: String, _ text: String, as mid: String = UUID().uuidString, items: [Item] = []) async throws -> ChatLine.Mail {
    let a = try must(id), text = text.trimmingCharacters(in: .whitespacesAndNewlines); if a.card.sentIds?.contains(mid) == true { return a.card.outbox?.contains { $0.id == mid } == true ? .queued : .sent }
    guard !text.isEmpty else { throw Problem("The message is empty.") }; guard !a.card.forked else { throw Problem("It waits for your choice. Take one of the answers, or write your own.") }; guard ![.kept, .tossed].contains(a.card.state) else { throw Problem("This agent is finished. Start a new task instead.") }
    set(a) { $0.sentIds = Array((($0.sentIds ?? []) + [mid]).suffix(50)) }
    do {
      let more = items.isEmpty ? nil : try await context(id, items); guard ![.kept, .tossed].contains(a.card.state), agents[id] === a else { throw Problem("This agent is finished. Start a new task instead.") }
      if a.busy, a.card.state == .done { throw Problem("Irbis is busy with this agent. Try again in a moment.") }
      set(a) { $0.outbox = ($0.outbox ?? []) + [Message(id: mid, text: Secrets.redact(text), at: Date().timeIntervalSince1970, more: more, photos: items.count)] }
    } catch { set(a) { $0.sentIds?.removeAll { $0 == mid } }; throw error }
    guard !a.busy, a.card.state != .queued else { return .queued }; try deliver(a); return .sent
  }
  /// Everything that waits goes in as one message.
  func deliver(_ a: Agent) throws {
    guard let o = a.card.outbox, !o.isEmpty else { return }; let text = o.map(\.text).joined(separator: "\n\n"), more = o.compactMap(\.more).joined(separator: "\n\n"), said = o.map(\.text)
    // A paused agent goes on with what you wrote.
    if a.card.ask?.paused == true, !a.busy { if a.card.ask?.kind == .budget { self.more(a) }; a.own.message = more.isEmpty ? text : text + "\n\n" + more; a.own.resume = a.card.session; a.own.said = said; set(a) { $0.ask = nil; $0.outbox = nil; $0.redirects.append(text) }; queue(a); return pump() }
    a.own.said = said; do { try redirect(a.card.id, text, more: more) } catch { a.own.said = nil; throw error }; set(a) { $0.outbox = nil }
  }
  /// Messages that were held because the agent stopped.
  public func sendHeld(_ id: String) throws { try deliver(must(id)) }
}
