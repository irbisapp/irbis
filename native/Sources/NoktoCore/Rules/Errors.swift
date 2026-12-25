import Foundation

public struct FoundError: Equatable {
  public var start: Int, end: Int, tool: String, title: String
  /// Name of the failing test, without its message.
  public var test: String?, file: String?, line: Int?
}

/// Finds errors in plain terminal text.
public enum Errors {
  private static let jsFrame = Rx(#"^\s+at .*?\(?((?:file://)?[^\s():]+\.[cm]?[jt]sx?):(\d+)(?::\d+)?\)?"#)
  private static let trace = Rx(#"^\s*Traceback \(most recent call last\):"#), pyFile = Rx(#"^\s*File "([^"]+)", line (\d+)"#), pyLib = Rx(#"site-packages|lib/python|<frozen"#), pyEnd = Rx(#"^\S*(Error|Exception|Warning|Interrupt|Exit|Iteration)\b.*"#), pyName = Rx(#"^[A-Za-z_][\w.]*(: .*)?$"#)
  private static let ptHead = Rx(#"^_{3,} (.+?) _{3,}\s*$"#), ptStop = Rx(#"^=+ .*=+\s*$"#), ptWhy = Rx(#"^E\s+(.+)"#), ptAt = Rx(#"^(\S+\.py):(\d+): "#), ptShort = Rx(#"^(?:FAILED|ERROR) (\S+\.py)(?:::(\S+))?(?: - (.+))?"#)
  private static let jestHead = Rx(#"^\s*● ([^●•\s].*)$"#), vitestHead = Rx(#"^\s*(?:FAIL|❯ FAIL)\s+(?:\|[^|]+\|\s+)?(\S+\.[cm]?[jt]sx?)(?: > (.+))?\s*$"#), nodeHead = Rx(#"^\s*✖ (.+?)(?: \([\d.]+m?s\))?\s*$"#), nodeList = Rx(#"^failing tests:?$"#)
  private static let testStop = Rx(#"^npm (?:notice|warn|error|ERR!)|^\s*● .+|^\s*(FAIL|PASS|Test Files|Tests:|Test Suites:)\b|^\s*[✖✔] |^⎯{5,}|^ℹ "#), viFrame = Rx(#"^\s*❯ (?:.*\s)?(\S+\.[cm]?[jt]sx?):(\d+)"#), nodeAt = Rx(#"^test at (\S+\.[cm]?[jt]sx?):(\d+)"#), detailRx = Rx("(Error|expect|Expected)")
  private static let viteHead = Rx(#"\[vite\].*(error|failed)|\[plugin:vite|^✘ \[ERROR\]|^\s*error during build"#, .caseInsensitive), viteAt = Rx(#"(?:File:\s*)?(/?[^\s:()]+\.\w{1,6}):(\d+)(?::\d+)?"#)
  private static let tsHead = Rx(#"^((?:[A-Za-z]:)?[^\s:()'"]+\.[A-Za-z]\w{0,5})(?:\((\d+),\d+\):|:(\d+):\d+ -) error (TS\d+: .+)"#), deeper = Rx(#"^\s{2,}\S"#)
  private static let lintHead = Rx(#"^\s+(\d+):(\d+)\s+error\s+(.+?)(?:\s{2,}(\S+))?\s*$"#), lintRow = Rx(#"^\s+\d+:\d+\s"#), fileEnd = Rx(#"\.[a-z]{1,5}$"#, .caseInsensitive)
  private static let jsHead = Rx(#"^(?:Uncaught )?(?:\w+ \[\w+\]|(?:[A-Z]\w*)?(?:Error|Exception))(?: \[\w+\])?: .+"#), anyFrame = Rx(#"^\s+at "#), jsAt = Rx(#"^((?:file://)?/\S+?):(\d+)$"#)
  private static func clean(_ p: String) -> String { var s = p; if s.hasPrefix("file://") { s.removeFirst(7) }; if s.hasPrefix("./") { s.removeFirst(2) }; return s }
  private static func inner(_ p: String) -> Bool { p.contains("node_modules") || p.hasPrefix("node:") || p.contains("internal/") }
  private static func blank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }
  private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

  public static func find(_ lines: [String]) -> [FoundError] {
    let n = lines.count; func at(_ i: Int) -> String { i >= 0 && i < n ? lines[i] : "" }
    func python(_ i: Int) -> FoundError? {
      guard trace.test(at(i)) else { return nil }; var file: String?, line: Int?, end = i
      for j in stride(from: i + 1, to: min(n, i + 200), by: 1) {
        let l = at(j); if let f = pyFile.match(l) { if file == nil || !pyLib.test(f[1]!) { file = f[1]; line = Int(f[2]!) }; end = j; continue }
        if pyEnd.test(l) || (j > i + 1 && pyName.test(l)) { return FoundError(start: i, end: j, tool: "Python", title: trim(l), file: file, line: line) }
        if !blank(l) { end = j }
      }
      return FoundError(start: i, end: end, tool: "Python", title: "Python traceback", file: file, line: line)
    }
    func pytest(_ i: Int) -> FoundError? {
      if let h = ptHead.match(at(i))?[1] {
        var end = i, title = h, file: String?, line: Int?
        for j in stride(from: i + 1, to: min(n, i + 300), by: 1) {
          let l = at(j); if ptHead.test(l) || ptStop.test(l) { break }
          if title == h, let e = ptWhy.match(l)?[1] { title = "\(h): \(e)" }; if let a = ptAt.match(l) { file = a[1]; line = Int(a[2]!) }; if !blank(l) { end = j }
        }
        return FoundError(start: i, end: end, tool: "pytest", title: title, test: h, file: file, line: line)
      }
      guard let s = ptShort.match(at(i)) else { return nil }; let t = [s[2], s[3]].compactMap { $0 }.joined(separator: ": ")
      return FoundError(start: i, end: i, tool: "pytest", title: t.isEmpty ? at(i) : t, test: s[2], file: s[1])
    }
    func jest(_ i: Int) -> FoundError? {
      let l = at(i), j = jestHead.match(l), v = vitestHead.match(l), k = nodeHead.match(l); guard j != nil || v != nil || k != nil else { return nil }; if let k, nodeList.test(k[1]!) { return nil }
      var end = i, file = v?[1], line: Int?, title = trim(j?[1] ?? v?[2] ?? k?[1] ?? v?[1] ?? ""), detail = ""
      for x in stride(from: i + 1, to: min(n, i + 80), by: 1) {
        let s = at(x); if testStop.test(s) { break }
        if line == nil, let f = jsFrame.match(s) ?? viFrame.match(s) ?? nodeAt.match(s), !inner(f[1]!) { file = clean(f[1]!); line = Int(f[2]!) }
        if detail.isEmpty, detailRx.test(s) { detail = trim(s) }; if !blank(s) { end = x }
      }
      if (k != nil || j != nil) && end == i { return nil }; if j != nil && detail.isEmpty && line == nil { return nil } // a bullet, not a failing test
      let test = title; if !detail.isEmpty { title = "\(title): \(detail)" }
      return FoundError(start: i, end: end, tool: j != nil ? "Jest" : v != nil ? "Vitest" : "Node test", title: title, test: test, file: file, line: line)
    }
    func vite(_ i: Int) -> FoundError? {
      guard viteHead.test(at(i)) else { return nil }; var file: String?, line: Int?, end = i
      for j in i..<min(n, i + 25) { let l = at(j); if j > i, file != nil, blank(l) { break }; if file == nil, let f = viteAt.match(l), !inner(f[1]!) { file = clean(f[1]!); line = Int(f[2]!) }; if !blank(l) { end = j } }
      return FoundError(start: i, end: end, tool: "Vite", title: trim(at(i)), file: file, line: line)
    }
    func typescript(_ i: Int) -> FoundError? { guard let m = tsHead.match(at(i)) else { return nil }; var end = i; while end + 1 < n, deeper.test(at(end + 1)) { end += 1 }; return FoundError(start: i, end: end, tool: "TypeScript", title: m[4]!, file: clean(m[1]!), line: Int(m[2] ?? m[3] ?? "")) }
    func eslint(_ i: Int) -> FoundError? {
      guard let m = lintHead.match(at(i)) else { return nil }; var file: String?, j = i - 1
      while j >= max(0, i - 200) { if lintRow.test(at(j)) { j -= 1; continue }; let f = trim(at(j)); if fileEnd.test(f) { file = f }; break }
      return FoundError(start: i, end: i, tool: "ESLint", title: m[4].map { "\(m[3]!) (\($0))" } ?? m[3]!, file: file, line: Int(m[1]!))
    }
    func node(_ i: Int) -> FoundError? {
      guard let m = jsHead.match(at(i))?[0] else { return nil }; var end = i, file: String?, line: Int?, start = i, j = i + 1, frames = 0
      while j < min(n, i + 12), !blank(at(j)), !anyFrame.test(at(j)) { j += 1 } // the message may run over several lines
      while j < n, anyFrame.test(at(j)) { if file == nil, let f = jsFrame.match(at(j)), !inner(f[1]!) { file = clean(f[1]!); line = Int(f[2]!) }; end = j; j += 1; frames += 1 }
      if frames == 0 { end = i }
      // Node prints "file:line" and a piece of the source above the message.
      for k in stride(from: i - 1, through: max(0, i - 6), by: -1) { if let f = jsAt.match(at(k)) { start = k; if file == nil { file = clean(f[1]!); line = Int(f[2]!) }; break } }
      return FoundError(start: start, end: end, tool: "Node", title: trim(m), file: file, line: line)
    }
    var out: [FoundError] = [], i = 0
    while i < n { if !blank(lines[i]), let f = python(i) ?? pytest(i) ?? jest(i) ?? vite(i) ?? typescript(i) ?? eslint(i) ?? node(i) { out.append(f); i = max(f.end + 1, i + 1) } else { i += 1 } }
    return out
  }
}
