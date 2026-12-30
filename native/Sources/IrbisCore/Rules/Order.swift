import Foundation

/// What an agent in one of your terminals can ask Irbis for with the `irbis` command: tabs, splits and projects.
public enum Order: Equatable {
  case list, tab(folder: String?, run: String?), split(down: Bool, folder: String?, run: String?), project(folder: String, run: String?), run(tab: String, command: String), read(tab: String, lines: Int), wait(tab: String, seconds: Int), stop(tab: String), close(tab: String)

  public struct Wrong: Error, CustomStringConvertible, Equatable { public let description: String; public init(_ s: String) { description = s } }
  public static let verbs: Set = ["list", "tab", "split", "project", "run", "read", "wait", "stop", "close"]
  public static let help = """
  For agents in Irbis's terminals. Whatever you open stays behind, so the user can go on typing.

  irbis list                         open projects and tabs, with their names: t1, t2 …
  irbis tab [FOLDER]                 opens a tab in this project
  irbis split [right|down] [FOLDER]  divides your own terminal
  irbis project FOLDER               opens a project next to this one, with a tab for you in it
      Each of the three takes --run "COMMAND" to start something there.
  irbis run TAB "COMMAND"            runs one command in a tab you opened
  irbis read TAB [LINES]             the last lines in a tab you opened, 60 if you do not say
  irbis wait TAB [SECONDS]           waits until its command ends, 100 seconds if you do not say
  irbis stop TAB                     presses Control-C in a tab you opened
  irbis close TAB                    closes a tab you opened

  The user sees every command first and says yes or no in Irbis. Tabs you did not open are not yours to read or use.
  """

  public init(_ a: [String]) throws {
    var words: [String] = [], cmd: String?, i = 1; let verb = a.first ?? ""
    while i < a.count { if a[i] == "--run" { guard cmd == nil, i + 1 < a.count else { throw Wrong("--run needs one command in quotes.") }; cmd = try Self.clean(a[i + 1]); i += 2 } else if a[i].hasPrefix("--") { throw Wrong("Irbis does not know \(a[i]). Try irbis help.") } else { words.append(a[i]); i += 1 } }
    func most(_ n: Int, _ how: String) throws { if words.count > n || (cmd != nil && !["tab", "split", "project"].contains(verb)) { throw Wrong("Use it like this: \(how)") } }
    func one(_ how: String) throws -> String { guard let t = words.first, t.range(of: "^t[0-9]{1,6}$", options: .regularExpression) != nil else { throw Wrong("Use it like this: \(how). irbis list shows the names of the tabs.") }; return t }
    func number(_ d: Int, _ r: ClosedRange<Int>, _ how: String) throws -> Int { guard words.count > 1 else { return d }; guard let n = Int(words[1]), n > 0 else { throw Wrong("Use it like this: \(how)") }; return min(max(n, r.lowerBound), r.upperBound) }
    switch verb {
    case "list": try most(0, "irbis list"); self = .list
    case "tab": try most(1, "irbis tab [FOLDER] [--run \"COMMAND\"]"); self = .tab(folder: words.first, run: cmd)
    case "split": let to = words.first.flatMap { ["right": false, "down": true][$0] }; if to != nil { words.removeFirst() }; try most(1, "irbis split [right|down] [FOLDER] [--run \"COMMAND\"]"); self = .split(down: to ?? false, folder: words.first, run: cmd)
    case "project": let how = "irbis project FOLDER [--run \"COMMAND\"]"; try most(1, how); guard let f = words.first else { throw Wrong("Use it like this: \(how)") }; self = .project(folder: f, run: cmd)
    case "run": let how = "irbis run TAB \"COMMAND\", with the whole command in one pair of quotes"; try most(2, how); let t = try one(how); guard words.count == 2 else { throw Wrong("Use it like this: \(how)") }; self = .run(tab: t, command: try Self.clean(words[1]))
    case "read": let how = "irbis read TAB [LINES]"; try most(2, how); self = .read(tab: try one(how), lines: try number(60, 1...500, how))
    case "wait": let how = "irbis wait TAB [SECONDS]"; try most(2, how); self = .wait(tab: try one(how), seconds: try number(100, 1...3600, how))
    case "stop": try most(1, "irbis stop TAB"); self = .stop(tab: try one("irbis stop TAB"))
    case "close": try most(1, "irbis close TAB"); self = .close(tab: try one("irbis close TAB"))
    default: throw Wrong("Irbis does not know \"\(verb.prefix(40))\". Try irbis help.") }
  }

  /// One line that a shell runs exactly as it is shown. Letters you cannot see, and signs that bring back an older command, are refused.
  public static func clean(_ s: String) throws -> String {
    let c = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !c.isEmpty else { throw Wrong("The command is empty.") }; guard c.count <= 1000 else { throw Wrong("The command is too long to check. Put it in a script, and run that.") }
    for u in c.unicodeScalars where u != " " {
      switch u.properties.generalCategory { case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator, .surrogate, .privateUse, .unassigned: throw Wrong("The command must be one line, without tabs or letters that cannot be seen."); default: if u.properties.isDefaultIgnorableCodePoint { throw Wrong("The command must be one line, without tabs or letters that cannot be seen.") } }
    }
    if c.hasPrefix("^") { throw Wrong("A command cannot start with ^, because the shell would change an older one.") }; var single = false, double = false, back = false; let l = Array(c)
    for (i, x) in l.enumerated() {
      if back { back = false; continue }; if single { if x == "'" { single = false }; continue }
      if x == "\\" { back = true } else if x == "\"" { double.toggle() } else if x == "'", !double { single = true } else if x == "!", i + 1 < l.count, !" =(".contains(l[i + 1]) { throw Wrong("Put the ! in single quotes, because the shell would bring back an older command.") }
    }
    return c
  }
  /// A folder as the agent wrote it, seen from where it is.
  public static func folder(_ f: String, from d: String) throws -> String {
    let p = f == "~" || f.hasPrefix("~/") ? NSHomeDirectory() + f.dropFirst() : f.hasPrefix("/") ? f : d + "/" + f; var dir: ObjCBool = false
    guard let r = Disk.real(p), FileManager.default.fileExists(atPath: r, isDirectory: &dir), dir.boolValue else { throw Wrong("There is no folder at \(f).") }; return r
  }
  /// What could go wrong with a command, in words for the person who decides. Unlike for Irbis's own agents, a push is only named.
  public static func risk(_ c: String, in folder: String) -> String? {
    var out: [String] = []; let parts = Policy.commands(c).map { $0.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ") }
    // Each part on its own too: one push must not hide what comes before it.
    for v in ([c] + parts).map({ Policy.judge($0, worktree: folder) }) {
      for r in v.blocked ? ["Pushes to a remote"] : v.risk?.components(separatedBy: ". ") ?? [] { let t = r.replacingOccurrences(of: "Changes your real repository, not only the worktree", with: "Changes your repository").replacingOccurrences(of: "the worktree", with: "this folder"); if !out.contains(t) { out.append(t) } }
    }
    return out.isEmpty ? nil : out.joined(separator: ". ")
  }
}
