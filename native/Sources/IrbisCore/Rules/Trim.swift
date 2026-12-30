import Foundation

/// Shortens command output for a model. The first error, every early file:line reference and the last lines always stay.
public enum Trim {
  private static let ansi = Rx(#"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[@-Z\\-_]"#), control = Rx(#"[\x00-\x08\x0b-\x1f\x7f]"#), end = Rx(#"\s+$"#)
  private static let bar = Rx(#"[█▉▊▋▌▍▎▏▓▒░■□━⣿⠿]{4,}|\[[#=\->. ]{8,}\]|^\s*[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]\s|^\s*\d{1,3}(\.\d+)?%\s*(\||$)"#)
  private static let error = Rx(#"\b\w*(Error|Exception)\b(?!s?\s*[:=]?\s*0\b)|\berror(\[|:| TS)|\bERR!|\bFAIL(ED|URE)?\b|^\s*[✖✘●×] |\bpanic(ked)?\b|Traceback|\bfatal:"#)
  private static let ref = Rx(#"(?:[\w@.~-]*/)*[\w@.-]+\.[a-z]{1,5}(?::\d+(?::\d+)?|\(\d+,\d+\))|File "[^"]+", line \d+"#, .caseInsensitive)
  public static func plain(_ s: String) -> String { ansi.replace(s, "") }

  public static func output(_ raw: String, max: Int = 160) -> String {
    var out: [String] = [], same = 0
    func flush() { if same > 0 { out.append("[the line above repeated \(same) more time\(same == 1 ? "" : "s")]") }; same = 0 }
    for l0 in plain(raw).replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
      let last = l0.unicodeScalars.contains("\r") ? l0.components(separatedBy: "\r").last { !$0.isEmpty } ?? "" : l0, l = end.replace(control.replace(last, ""), "")
      if bar.test(l), !error.test(l), !ref.test(l) { continue }
      if l == out.last { if !l.isEmpty { same += 1 }; continue }
      flush(); out.append(l)
    }
    flush(); let done = { (a: [String]) in a.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    if out.count <= max { return done(out) }
    var keep = Set<Int>(); func add(_ a: Int, _ b: Int) { let lo = Swift.max(0, a), hi = min(out.count, b); if lo < hi { keep.formUnion(lo..<hi) } }
    let tail = Int(Double(max) * 0.35); add(out.count - tail, out.count); if let f = out.firstIndex(where: error.test) { add(f - 6, f + Int(Double(max) * 0.3)) }
    for i in out.indices { if keep.count >= max { break }; if error.test(out[i]) || ref.test(out[i]) { keep.insert(i) } }
    var res: [String] = [], at = 0; for i in keep.sorted() { if i > at { res.append("[\(i - at) lines cut]") }; res.append(out[i]); at = i + 1 }
    return done(res)
  }
}
