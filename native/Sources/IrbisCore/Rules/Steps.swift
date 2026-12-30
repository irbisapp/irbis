import Foundation

/// One thing an agent or Irbis did, made from its log. What it printed stays folded until you ask for it.
public struct LogStep: Equatable {
  public enum Kind: Equatable { case read, edit, run, search, web, check, said, you, note, blocked, other }
  public struct Out: Equatable { public var text: String, bad: Bool }
  public var kind: Kind, text: String, out: [Out] = [], bad = false, allowed = false
  /// More to read than the one line that is shown.
  public var more: Bool { !out.isEmpty }

  private static let verbs: [(String, Kind)] = [("$ ", .run), ("Read ", .read), ("Edit ", .edit), ("Write ", .edit), ("Delete ", .edit), ("Move ", .edit), ("Search ", .search), ("Find ", .search), ("Grep ", .search), ("Fetch ", .web), ("Web search: ", .web), ("irbis browser ", .web), ("nokto browser ", .web)]
  private static func line(_ s: String) -> String { s.split(separator: "\n", omittingEmptySubsequences: true).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "" }
  /// A sentence for one line. Marks for bold and code are only noise there.
  private static func plain(_ s: String) -> String { line(s).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "") }

  /// `request` is already the title above the steps, so it is not said again.
  public static func of(_ log: [LogLine], request: String = "") -> [LogStep] {
    var l: [LogStep] = [], paths: [String] = [], waiting: String?, asked = false
    func add(_ s: LogStep) { flush(); l.append(s); paths = [] }
    func flush() { if let w = waiting { waiting = nil; l.append(LogStep(kind: .note, text: "Allowed: \(line(w))", out: w.contains("\n") ? [Out(text: w, bad: false)] : [])); paths = [] } }
    for e in log {
      let t = e.text; switch e.kind {
      case .you: let title = !asked && t == request; asked = true; if !title { add(LogStep(kind: .you, text: line(t), out: t.contains("\n") ? [Out(text: t, bad: false)] : [])) }
      case .text: let one = plain(t); if !one.isEmpty { add(LogStep(kind: .said, text: one, out: t.trimmingCharacters(in: .whitespacesAndNewlines).contains("\n") || one.count > 60 ? [Out(text: t.trimmingCharacters(in: .whitespacesAndNewlines), bad: false)] : [])) }
      case .tool:
        let v = verbs.first { t.hasPrefix($0.0) }, kind = v?.1 ?? .other, bare = kind == .run ? String(t.dropFirst(2)) : t, ok = waiting == bare; if ok { waiting = nil }
        // Files read one after the other are one step.
        if kind == .read, l.last?.kind == .read { flush(); if l.last?.kind == .read { let p = String(t.dropFirst(5)); if !paths.contains(p) { paths.append(p) }; if paths.count > 1 { l[l.count - 1].text = "Read \(paths.count) files"; if paths.count == 2 { l[l.count - 1].out.insert(Out(text: paths[0], bad: false), at: 0) }; l[l.count - 1].out.append(Out(text: p, bad: false)) }; continue } }
        // Some tools ask first and name the command after that, without a sign that it is one.
        add(LogStep(kind: ok && kind == .other ? .run : kind, text: line(bare), out: bare.contains("\n") ? [Out(text: bare, bad: false)] : [], allowed: ok)); if kind == .read { paths = [String(t.dropFirst(5))] }
      case .info:
        if let c = ["Irbis is running again: ", "Irbis is checking: "].first(where: t.hasPrefix) { add(LogStep(kind: .check, text: line(String(t.dropFirst(c.count))))) }
        else if t.hasPrefix("Allowed: ") { let c = String(t.dropFirst(9)); if let s = l.last, s.kind == .run, s.text == line(c) { l[l.count - 1].allowed = true } else { flush(); waiting = c } }
        else { add(LogStep(kind: .note, text: line(t), out: t.contains("\n") ? [Out(text: t, bad: false)] : [])) }
      case .output, .error:
        let bad = e.kind == .error; if t.hasPrefix("Blocked: ") { add(LogStep(kind: .blocked, text: line(t), out: [Out(text: t, bad: true)], bad: true)); continue }
        flush(); let own = l.indices.last { ![.said, .you, .note].contains(l[$0].kind) }
        if let i = own, i == l.count - 1 || !bad { l[i].out.append(Out(text: t, bad: bad)); if bad { l[i].bad = true } } else { add(LogStep(kind: .note, text: plain(t), out: [Out(text: t, bad: bad)], bad: bad)) }
      }
    }
    flush(); return l
  }
}
