import Foundation

/// One request for several models at once. Each works in a copy of its own from the same files, and the same proof and check decide. You keep one.
extension Card {
  /// How sure the result is: 2 when Irbis saw it pass, 1 when nothing was run, 0 when it did not work out.
  public var standing: Int { switch state { case .done, .kept, .tossed: switch status.tone { case .green: return 2; case .gray, .blue: return 1; default: return kept_ ? 1 : 0 }; default: return 0 } }
  private var kept_: Bool { state == .kept || state == .tossed }
  public var over: Bool { [.done, .failed, .kept, .tossed].contains(state) }
  public var added: Int { files.reduce(0) { $0 + $1.additions } }; public var gone: Int { files.reduce(0) { $0 + $1.deletions } }
}
extension Manager {
  public static let most = 4
  /// Starts them all, or none. They share the files of this moment, also when one has to wait in line.
  public func race(project: String, request: String, items: [Item], models: [Model]) async throws -> [Card] {
    var l: [Model] = []; for m in models where !l.contains(where: { $0.key == m.key }) { l.append(m) }; guard l.count > 1 else { throw Problem("A race needs two models.") }; l = Array(l.prefix(Self.most)); let id = UUID().uuidString.lowercased(); var out: [Card] = []
    do {
      for (n, x) in l.enumerated() {
        // Each card takes its pictures with it, so all but the last get a copy.
        let own = n == l.count - 1 ? items : try await background { try items.map { i in guard let f = i.image else { return i }; var i = i; let to = NSTemporaryDirectory() + "irbis-\(UUID().uuidString).png"; try FileManager.default.copyItem(atPath: f, toPath: to); i.image = to; return i } }
        out.append(try await start(project: project, request: request, items: own, model: x, race: id))
      }
    } catch { for c in out { try? await toss(c.id) }; throw error }
    return out.compactMap { card($0.id) }
  }
  /// The others of its race, in the order they started, this one too. Empty when it is in none.
  public func racers(_ id: String) -> [Card] { guard let r = card(id)?.race else { return [] }; return all.filter { $0.race == r }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) } }
  /// Keeps this one and tosses the others. Nothing is tossed when it does not fit your files.
  public func win(_ id: String) async throws -> (conflict: [String]?, tossed: Int) {
    if let c = try await keep(id) { return (c, 0) }; let rest = racers(id).filter { $0.id != id && ![.kept, .tossed].contains($0.state) }; for c in rest { try? await toss(c.id) }; return (nil, rest.count)
  }
  /// The files all of them start from. The first one makes it.
  func common(_ a: Agent) async throws -> (String, [LeftOut])? {
    guard let r = a.card.race, a.card.onto == nil, a.own.base == nil else { return nil }; let root = a.own.root, id = a.card.id
    if let p = agents.values.first(where: { $0 !== a && $0.card.race == r && $0.own.base != nil }) { return (p.own.base!, p.card.leftOut) }
    let t = starts[r] ?? Task { try await background { let s = try Worktree.snapshot(root, id: id); return (s.base, s.leftOut) } }; starts[r] = t; do { return try await t.value } catch { starts[r] = nil; throw error }
  }
  /// One word for a whole race, once nobody works anymore. True when this card is in one, so it says nothing by itself.
  func finished(_ a: Agent) -> Bool {
    if !shows(a.card) { return true }; guard a.card.race != nil else { return false }; let l = racers(a.card.id).filter { $0.state != .tossed }; guard l.count > 1 else { return false }; if l.allSatisfy(\.over) { tell(a, .raced) }; return true
  }
}
