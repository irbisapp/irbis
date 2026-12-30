import Foundation

/// One question whose answers Irbis tried, and how it ended. Times and numbers only: no question, no answer and no project.
struct Tried: Codable, Equatable {
  enum How: String, Codable { /// You took one of the two, an option that was not tried, or words of your own.
    case one, other, own, /// Irbis went on by itself, because there was nothing to choose.
      irbis, /// You tossed it with both answers in front of you.
      left, /// Nobody had to answer it: it belonged to a way you did not take, or you tossed it before it was ready.
      moot }
  var id: String, at: Double, end: Double? = nil, how: How? = nil, minds = 0, used = 0
}
/// Whether trying the answers is worth it for you. It stays in one file in Irbis's folder on this Mac. Nothing sends it, not to your phone either.
public struct Tally: Codable, Equatable {
  var since = Date().timeIntervalSince1970, tried: [Tried] = [], /// Questions that Irbis left for you, because a rule said so.
    waited = 0
  func many(_ h: Tried.How...) -> Int { tried.filter { $0.how.map(h.contains) == true }.count }
  /// The ones you decided. What Irbis settled alone says nothing about you.
  var yours: Int { many(.one, .other, .own, .left) }
  /// From each question to your answer. That is how long the agent would have waited.
  var hours: Double { tried.filter { [.one, .other, .own].contains($0.how) }.reduce(0) { $0 + max(0, ($1.end ?? $1.at) - $1.at) } / 3600 }
  public var any: Bool { !tried.isEmpty || waited > 0 }
  static let enough = 10
  private static func times(_ n: Int) -> String { n == 1 ? "once" : "\(n) times" }
  /// What the numbers say, straight.
  public var verdict: String {
    let n = yours, took = many(.one), own = many(.own); if tried.isEmpty { return "No question was tried yet." }; if n == 0 { return "You did not have to choose yet." }
    let s = "You took one of the two \(took) of \(n) times."; if n < Self.enough { return s + " Too early to say if it is worth it." }
    return took * 10 >= n * 7 ? "It works for you. " + s : "It does not work for you. \(s)" + (own * 2 >= n - took ? " Mostly you wrote your own answer." : "") + " Think about turning it off."
  }
  public var numbers: String {
    let own = many(.own), other = many(.other), left = many(.left), irbis = many(.irbis), minds = tried.reduce(0) { $0 + $1.minds }, used = tried.reduce(0) { $0 + $1.used }, h = hours, f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "MMMM d"
    var l = ["Since \(f.string(from: Date(timeIntervalSince1970: since))): \(tried.count) \(tried.count == 1 ? "question" : "questions") tried" + (waited > 0 ? ", \(waited) left for you" : "") + "."]
    if own > 0 { l.append("Your own answer \(Self.times(own)).") }; if other > 0 { l.append("An option that was not tried \(Self.times(other)).") }; if left > 0 { l.append("Tossed \(Self.times(left)).") }; if irbis > 0 { l.append("Irbis went on by itself \(Self.times(irbis)).") }; if minds > 0 { l.append("You changed your mind \(Self.times(minds)).") }
    if h > 0 { l.append("From question to your answer: \(h >= 0.95 ? String(format: "%.1f hours", h) : h * 60 < 1 ? "less than a minute" : "\(Int((h * 60).rounded())) min") all together.") }; if used > 0 { l.append("\(tokens(used)) extra tokens.") }; return l.joined(separator: " ")
  }
}
extension Manager {
  /// Read from the disk when it is first needed, so it costs nothing at the start.
  public var tally: Tally {
    var t = counts; for (i, x) in t.tried.enumerated() where x.how == nil { t.tried[i].used = spent(x.id) }; return t
  }
  private var counts: Tally { get { if let c = counted { return c }; let c = store.tally() ?? Tally(); counted = c; return c } set { counted = newValue; store.save(newValue) } }
  private func spent(_ id: String) -> Int { ways(id).reduce(0) { $0 + ($1.usage?.total ?? 0) } }
  func began(_ id: String, _ at: Double) { var t = counts; t.tried.append(Tried(id: id, at: at)); if t.tried.count > 2000 { t.tried.removeFirst(t.tried.count - 2000) }; counts = t }
  func alone() { counts.waited += 1 }
  /// Your first answer ends the wait. Any later one is a change of mind, unless it was Irbis that went on.
  func ended(_ id: String, _ how: Tried.How) {
    guard let i = counts.tried.lastIndex(where: { $0.id == id }) else { return }; var x = counts.tried[i]
    if x.how == nil || x.how == .irbis { if x.how == nil { x.used = spent(id) } else if [.left, .moot].contains(how) { return }; x.how = how; x.end = Date().timeIntervalSince1970 } else if [.left, .moot, .irbis].contains(how) { return } else { x.how = how; x.minds += 1 }
    counts.tried[i] = x
  }
}
