import Foundation

/// Finding by a few letters: every word you type must appear in order, and good places count more. Higher is better, nil is no match.
public struct Fuzzy {
  private let words: [[UInt8]]; public init(_ query: String) { words = query.lowercased().split(whereSeparator: \.isWhitespace).map { Array($0.utf8) } }
  public var empty: Bool { words.isEmpty }
  public func score(_ text: String) -> Int? {
    var s = text; return s.withUTF8 { t in
      var sum = -t.count / 8; for w in words { guard let p = one(w, t) else { return nil }; sum += p }; return sum }
  }
  private static func low(_ c: UInt8) -> UInt8 { c >= 65 && c <= 90 ? c + 32 : c }
  private static func start(_ t: UnsafeBufferPointer<UInt8>, _ i: Int) -> Bool { guard i > 0 else { return true }; let a = t[i - 1], b = t[i]; let word = { (c: UInt8) in (48...57).contains(c) || (97...122).contains(low(c)) || c > 127 }; return !word(a) || (b >= 65 && b <= 90 && !(a >= 65 && a <= 90)) }
  private func one(_ w: [UInt8], _ t: UnsafeBufferPointer<UInt8>) -> Int? {
    guard !w.isEmpty, w.count <= t.count else { return w.isEmpty ? 0 : nil }; let name = (t.lastIndex(of: 47) ?? -1) + 1
    // The whole word in one piece, best at the start of a word and in the file's own name.
    var best: Int?; var i = 0; while i + w.count <= t.count { if Self.low(t[i]) == w[0] { var k = 1; while k < w.count, Self.low(t[i + k]) == w[k] { k += 1 }; if k == w.count { best = max(best ?? 0, 100 + w.count * 8 + (Self.start(t, i) ? 60 : 0) + (i >= name ? 30 : 0) + (i == name ? 20 : 0)) } }; i += 1 }
    if let best { return best }
    // Or its letters in order, each one better at the start of a word or right after the last.
    var at = 0, last = -2, n = 0; for c in w { while at < t.count, Self.low(t[at]) != c { at += 1 }; guard at < t.count else { return nil }; n += at == last + 1 ? 6 : Self.start(t, at) ? 8 : -2; last = at; at += 1 }; return n > w.count * 2 ? n : nil
  }
}
extension Project {
  /// Every file git would show, or the folder's own files without git. Blocks.
  public static func files(_ dir: String, max: Int = 60_000) -> [String] {
    if let l = try? Git.zlist(dir, ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--deduplicate"]), !l.isEmpty { return Array(l.prefix(max)) }
    var out: [String] = []; guard let e = FileManager.default.enumerator(atPath: dir) else { return [] }
    for case let p as String in e { if e.fileAttributes?[.type] as? FileAttributeType == .typeDirectory { if ["node_modules", ".git", "Library", ".build", "target"].contains((p as NSString).lastPathComponent) || e.level > 8 { e.skipDescendants() } } else { out.append(p); if out.count >= min(max, 20_000) { break } } }; return out
  }
}
