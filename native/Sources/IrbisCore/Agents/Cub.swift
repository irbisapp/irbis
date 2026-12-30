import Foundation

/// The face of an agent. Every agent gets one, so you can tell them apart and see from afar how each is doing.
/// One of your own also has a name, a model, and instructions it follows every time.
public struct Cub: Codable, Equatable, Identifiable {
  public enum Cat: String, Codable, CaseIterable {
    case snow = "snow-leopard", panther = "black-panther", tiger, lynx, clouded = "clouded-leopard", cheetah, puma, white = "white-tiger"
    public var name: String { let s = rawValue.replacingOccurrences(of: "-", with: " "); return s.prefix(1).uppercased() + s.dropFirst() }
  }
  /// Empty for the ones Irbis gives out. `model` is the key of a model, and empty means the one you use.
  public var id = "", cat: Cat, name = "", model = "", rule = ""
  public init(id: String = "", cat: Cat, name: String = "", model: String = "", rule: String = "") { self.id = id; self.cat = cat; self.name = name; self.model = model; self.rule = rule }
  /// What it does, which the picture shows and the word beside it says too.
  public enum Pose: String { case waits, works, asks, happy, sad, sits, sleeps }
  /// The same words always lead to the same cat.
  public static func cat(of id: String) -> Cat { Cat.allCases[id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % Cat.allCases.count] }
  /// That cat, or the next one nobody has.
  public static func cat(of id: String, not taken: Set<Cat>) -> Cat { let a = Cat.allCases, n = a.firstIndex(of: cat(of: id))!; return a.indices.lazy.map { a[(n + $0) % a.count] }.first { !taken.contains($0) } ?? a[n] }
  public static let longest = 4000
  /// A name fits in a row, and instructions stay short enough to be read with every task.
  public var tidy: Cub { var c = self; c.name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(24)); c.rule = String(rule.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longest)); return c }
}
extension Card {
  public var pose: Cub.Pose {
    switch state { case .queued: return .waits; case .working: return .works; case .needsMe: return trying ? .works : .asks; case .failed: return .sad; case .kept, .tossed: return .sleeps
    case .done: switch status.tone { case .green: return .happy; case .red, .orange: return .sad; default: return .sits } }
  }
  /// Agents from before there were cubs always show the same one, too.
  public var face: Cub.Cat { cub?.cat ?? Cub.cat(of: id) }
}
extension Manager {
  /// The cat the fewest agents have that you still look at. Those of your own cubs come last, so theirs stay theirs.
  func freeCat(not taken: [Cub.Cat] = []) -> Cub.Cat {
    var n: [Cub.Cat: Int] = [:]; for c in store.settings.cubs { n[c.cat, default: 0] += 1 }; for a in agents.values where ![.kept, .tossed].contains(a.card.state) { n[a.card.face, default: 0] += 10 }; for c in visiting + taken { n[c, default: 0] += 10 }
    return Cub.Cat.allCases.min { n[$0, default: 0] < n[$1, default: 0] }!
  }
  /// Another face for this agent. Its name and instructions stay.
  public func wear(_ id: String, _ cat: Cub.Cat) { guard let a = agents[id] else { return }; set(a) { var c = $0.cub ?? Cub(cat: cat); c.cat = cat; $0.cub = c } }
}
