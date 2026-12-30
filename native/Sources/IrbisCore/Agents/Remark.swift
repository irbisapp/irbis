import Foundation

/// Something you wrote on a line of a change. It waits there until you send all of them together.
public struct Remark: Codable, Equatable {
  /// `old` is a line that the change took out, with the number it had. `code` is what stands in the line.
  public var id: String, path: String, line: Int, old: Bool, text: String, code: String, /// The model that wrote it. Nil for your own.
    by: String? = nil
  public init(id: String = UUID().uuidString, path: String, line: Int, old: Bool = false, text: String = "", code: String = "") { self.id = id; self.path = path; self.line = line; self.old = old; self.text = text; self.code = code }
  public func at(_ o: Remark) -> Bool { path == o.path && line == o.line && old == o.old }
  private var place: String { "\(Self.plain(path)), line \(line)" + (old ? ", which was removed" : "") }
  /// Goes into a terminal or a request, so nothing in it may act as a key.
  private static func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.generalCategory != .control && $0.properties.generalCategory != .format })) }
  static func clean(_ s: String) -> String { s.components(separatedBy: .newlines).map(plain).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }

  /// How your notes are shown to you, one line each.
  public static func said(_ l: [Remark]) -> String { l.map { "\(($0.path as NSString).lastPathComponent):\($0.line)  \($0.text.components(separatedBy: "\n").joined(separator: " "))" }.joined(separator: "\n") }
  /// The same for the agent. `code` puts the line itself next to each note, for an agent that gets it in no other way.
  public static func message(_ l: [Remark], code: Bool) -> String {
    (l.allSatisfy { $0.by != nil } ? "Another model looked at the change and wrote these notes. Check each one yourself. Fix what is right, skip what is wrong, and leave the rest as it is.\n\n" : l.contains { $0.by != nil } ? "Notes on the change. Do what mine ask. Those of a reviewer come from another model: check them first, and skip what is wrong. Leave the rest as it is.\n\n" : "My notes on the change. Do what they ask, and leave the rest as it is.\n\n") + l.enumerated().map { n, r in
      let c = Secrets.redact(plain(r.code).trimmingCharacters(in: .whitespaces)).prefix(200); return "\(n + 1). \(r.place)\(r.by.map { " (reviewer \($0))" } ?? "")\(code && !c.isEmpty ? ": `\(c.replacingOccurrences(of: "`", with: "'"))`" : "")\n   \(r.text.replacingOccurrences(of: "\n", with: "\n   "))" }.joined(separator: "\n")
  }
  /// The lines themselves are data, not something you asked for.
  static func item(_ l: [Remark]) -> Item { Item(kind: .text, label: "Lines with notes", text: l.map { "\($0.place):\n\(plain($0.code).prefix(400))" }.joined(separator: "\n\n")) }
  /// With this one in it, in the order of the files and lines. Without words it goes away.
  public static func put(_ r: Remark, in l: [Remark]) -> [Remark] {
    var r = r; r.text = clean(r.text); let l = l.filter { $0.id != r.id }; return r.text.isEmpty ? l : (l + [r]).sorted { $0.path != $1.path ? $0.path < $1.path : $0.line != $1.line ? $0.line < $1.line : $0.old && !$1.old }
  }
}
extension Card { /// Notes need a change to stand on, and an agent that is free.
  public var takesNotes: Bool { [.done, .failed].contains(state) && kind != .explain } }
extension Manager {
  public func remark(_ id: String, _ r: Remark) throws { let a = try must(id); guard a.card.takesNotes, !a.busy else { throw Problem("Wait for this agent to finish first.") }; set(a) { let l = Remark.put(r, in: $0.remarks ?? []); $0.remarks = l.isEmpty ? nil : l } }
  public func sendRemarks(_ id: String) throws { guard try must(id).card.remarks?.isEmpty == false else { throw Problem("There are no notes to send.") }; try redirect(id, "") }
}
extension Store {
  /// Notes on your own files, until an agent in a terminal gets them.
  public func remarks(_ project: String) -> [Remark] { (FileManager.default.contents(atPath: noteFile(project)).flatMap { try? JSONDecoder().decode([Remark].self, from: $0) }) ?? [] }
  public func save(_ l: [Remark], _ project: String) { let f = noteFile(project); if l.isEmpty { try? FileManager.default.removeItem(atPath: f) } else { try? FileManager.default.createDirectory(atPath: home + "/notes", withIntermediateDirectories: true); try? JSONEncoder().encode(l).write(to: URL(fileURLWithPath: f), options: .atomic) } }
}
