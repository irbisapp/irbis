import Foundation

public struct RunFacts: Codable, Equatable { public var exitCode: Int32, output: String, ms: Int, timedOut: Bool; public init(exitCode: Int32, output: String = "", ms: Int = 0, timedOut: Bool = false) { self.exitCode = exitCode; self.output = output; self.ms = ms; self.timedOut = timedOut } }

/// Did the pointed-at error happen, and is it gone?
public struct Proof: Codable, Equatable {
  public enum State: String, Codable { case waiting, before, reproduced, notReproduced, after, fixed, partly, broken, unproven }
  /// What the terminal showed, and how the error is recognized later.
  public struct Seen: Codable, Equatable { public var exitCode: Int32, title: String, test: String?, file: String?; public init(exitCode: Int32, title: String, test: String? = nil, file: String? = nil) { self.exitCode = exitCode; self.title = title; self.test = test; self.file = file } }
  public var state: State, command: String
  /// Folder it ran in, relative to the repository.
  public var folder: String, seen: Seen, before: RunFacts? = nil, after: RunFacts? = nil, note: String? = nil

  private static let steps: [(Rx, String)] = [(Rx(#"\x1b\[[0-?]*[ -/]*[@-~]"#), ""), (Rx("0x[0-9a-f]+", .caseInsensitive), "0x"), (Rx(#"(?:file://)?(?:/[^\s/:()'"]+)+/"#), ""), (Rx(#"\d+(\.\d+)?"#), "#"), (Rx(#"\s+"#), " ")]
  private static let mark = Rx(#"^\s*(?:✖|×|●|not ok \d+|FAIL(?:ED)?\b|❯ FAIL|ERROR\b|_{3,} )"#), ts = Rx("^TS#")
  static func flat(_ s: String) -> String { steps.reduce(s) { $1.0.replace($0, $1.1) }.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// True when this output still shows the error that was pointed at. Line numbers, folders and timings may differ.
  public static func stillThere(_ seen: Seen, _ output: String) -> Bool {
    let lines = output.components(separatedBy: "\n")
    if let t = seen.test, !t.isEmpty { let name = flat(t); return lines.contains { mark.test($0) && flat($0).contains(name) } }
    let title = flat(seen.title); guard !title.isEmpty else { return false }
    if let f = seen.file.map({ ($0 as NSString).lastPathComponent }), ts.test(title) { return lines.contains { $0.contains(f) && flat($0).contains(title) } }
    return flat(output).contains(title)
  }
  public static func judge(before r: RunFacts, output: String? = nil, seen: Seen) -> (State, String?) {
    if stillThere(seen, output ?? r.output) { return (.reproduced, nil) }; if r.timedOut { return (.notReproduced, "It ran too long without showing this error") }
    return (.notReproduced, r.exitCode != 0 ? "It failed in a different way in the agent's copy" : "The command passed in the agent's copy, before any edits")
  }
  /// Fixed needs both: the command passes, and the original error is gone.
  public static func judge(after r: RunFacts, output: String? = nil, before: RunFacts, seen: Seen) -> (State, String?) {
    let there = stillThere(seen, output ?? r.output)
    if !there && r.timedOut { return (.unproven, "The rerun took too long, so Nokto cannot tell") }
    if !there { return r.exitCode == 0 ? (.fixed, nil) : (.partly, "This error is gone, but the command still fails") }
    return r.exitCode == 0 && before.exitCode != 0 ? (.partly, "The command passes now, but still prints this error") : (.broken, "The same error is still there")
  }
}
