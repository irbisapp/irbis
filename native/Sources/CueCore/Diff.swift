import Foundation

/// One line of a change as it is shown: whole lines inline, or the old one beside the new one.
public struct DiffLine: Equatable {
  public enum Kind { case file, note, fold, line }
  public struct Side: Equatable { public var kind: DiffRow.Kind, number: Int?, text: String, marks: [Range<Int>] = [] }
  public var kind: Kind, text = "", left: Side? = nil, right: Side? = nil
  /// For a fold: which one it is, and how many lines it hides. Without an id it cannot be opened.
  public var fold: Int? = nil, hidden = 0
  /// For a file.
  public var added = 0, removed = 0
}
public enum Diff {
  /// Unchanged lines around a change stay, the rest folds.
  static let near = 3
  public static func lines(_ rows: [DiffRow], beside: Bool, open: Set<Int> = []) -> [DiffLine] {
    var out: [DiffLine] = [], i = 0, last = 0, file: Int?, firstInFile = true
    func side(_ r: DiffRow, _ m: [Range<Int>] = []) -> DiffLine.Side { .init(kind: r.kind, number: r.number, text: tabs(r.text), marks: m) }
    while i < rows.count {
      let r = rows[i]
      switch r.kind {
      case .file: out.append(DiffLine(kind: .file, text: r.text)); file = out.count - 1; last = 0; firstInFile = true; i += 1
      case .hunk:
        // A place where the text jumps. The numbers say how many lines are not shown.
        if let n = r.number { let gap = n - last - 1; if gap > 0 { out.append(DiffLine(kind: .fold, hidden: gap)) } } else { out.append(DiffLine(kind: .note, text: r.text)) }; i += 1
      case .same:
        var j = i; while j < rows.count, rows[j].kind == .same { j += 1 }; let ends = j == rows.count || rows[j].kind == .file, a = i + (firstInFile ? 0 : near), b = j - (ends ? 0 : near)
        for k in i..<j {
          if b - a > 2, k >= a, k < b, !open.contains(i) { if k == a { out.append(DiffLine(kind: .fold, fold: i, hidden: b - a)) }; continue }
          var old = side(rows[k]); old.number = rows[k].old; out.append(DiffLine(kind: .line, left: beside ? old : nil, right: side(rows[k])))
        }
        last = rows[j - 1].number ?? last; firstInFile = false; i = j
      case .add, .del:
        var d = i; while d < rows.count, rows[d].kind == .del { d += 1 }; var j = d; while j < rows.count, rows[j].kind == .add { j += 1 }
        let old = Array(rows[i..<d]), new = Array(rows[d..<j]); var mo = Array(repeating: [Range<Int>](), count: old.count), mn = Array(repeating: [Range<Int>](), count: new.count)
        for k in 0..<min(old.count, new.count, 300) { (mo[k], mn[k]) = words(tabs(old[k].text), tabs(new[k].text)) }
        if beside { for k in 0..<max(old.count, new.count) { out.append(DiffLine(kind: .line, left: k < old.count ? side(old[k], mo[k]) : nil, right: k < new.count ? side(new[k], mn[k]) : nil)) } }
        else { for (k, r) in old.enumerated() { out.append(DiffLine(kind: .line, left: side(r, mo[k]))) }; for (k, r) in new.enumerated() { out.append(DiffLine(kind: .line, right: side(r, mn[k]))) } }
        if let f = file { out[f].added += new.count; out[f].removed += old.count }; last = new.last?.number ?? last; firstInFile = false; i = j
      }
    }
    return out
  }
  static func tabs(_ s: String) -> String { s.contains("\t") ? s.replacingOccurrences(of: "\t", with: "    ") : s }

  private static func pieces(_ s: [Character]) -> [Range<Int>] {
    func kind(_ c: Character) -> Int { c.isLetter || c.isNumber || c == "_" ? 0 : c.isWhitespace ? 1 : 2 }; var out: [Range<Int>] = [], i = 0
    while i < s.count { let k = kind(s[i]); var j = i + 1; if k != 2 { while j < s.count, kind(s[j]) == k { j += 1 } }; out.append(i..<j); i = j }; return out
  }
  /// The words that differ between two versions of a line. Nothing when the lines have little in common, because then all of it changed.
  public static func words(_ a: String, _ b: String) -> ([Range<Int>], [Range<Int>]) {
    let x = Array(a), y = Array(b); guard x != y, x.count < 2000, y.count < 2000 else { return ([], []) }; let p = pieces(x), q = pieces(y); func same(_ i: Int, _ j: Int) -> Bool { p[i].count == q[j].count && x[p[i]] == y[q[j]] }
    var lo = 0; while lo < p.count, lo < q.count, same(lo, lo) { lo += 1 }; var hp = p.count, hq = q.count; while hp > lo, hq > lo, same(hp - 1, hq - 1) { hp -= 1; hq -= 1 }
    let n = hp - lo, m = hq - lo; var keepP = Set<Int>(), keepQ = Set<Int>()
    if n > 0, m > 0, n * m <= 40_000 {
      var t = [Int32](repeating: 0, count: (n + 1) * (m + 1)); for i in stride(from: n - 1, through: 0, by: -1) { for j in stride(from: m - 1, through: 0, by: -1) { t[i * (m + 1) + j] = same(lo + i, lo + j) ? t[(i + 1) * (m + 1) + j + 1] + 1 : max(t[(i + 1) * (m + 1) + j], t[i * (m + 1) + j + 1]) } }
      var i = 0, j = 0; while i < n, j < m { if same(lo + i, lo + j) { keepP.insert(lo + i); keepQ.insert(lo + j); i += 1; j += 1 } else if t[(i + 1) * (m + 1) + j] >= t[i * (m + 1) + j + 1] { i += 1 } else { j += 1 } }
    }
    func ink(_ s: [Character], _ r: Range<Int>) -> Int { s[r].reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) } }
    let common = p.indices.reduce(0) { $0 + ($1 < lo || $1 >= hp || keepP.contains($1) ? ink(x, p[$1]) : 0) }, most = max(ink(x, 0..<x.count), ink(y, 0..<y.count)); guard common * 10 >= most * 4 else { return ([], []) }
    func join(_ r: [Range<Int>], _ from: Int, _ to: Int, _ keep: Set<Int>, _ s: [Character]) -> [Range<Int>] {
      var out: [Range<Int>] = []; for i in from..<max(from, to) where !keep.contains(i) { if let l = out.last, l.upperBound == r[i].lowerBound || (l.upperBound..<r[i].lowerBound).allSatisfy({ s[$0].isWhitespace }) { out[out.count - 1] = l.lowerBound..<r[i].upperBound } else { out.append(r[i]) } }; return out
    }
    return (join(p, lo, hp, keepP, x), join(q, lo, hq, keepQ, y))
  }
}
