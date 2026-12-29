import Darwin
import Foundation

/// An agent you started yourself in a terminal. Told by the names of the programs in front there, so it works in every shell and behind an alias. Nothing the agent says is read.
public struct Guest: Equatable {
  /// `logo` is its id in the list of agents.
  public var logo: String, name: String, pid: pid_t, since: Double, /// It runs on a server.
    far = false
  static let known: [String: (String, String)] = [
    "claude": ("claude-acp", "Claude Code"), "codex": ("codex-acp", "Codex"), "opencode": ("opencode", "OpenCode"), "copilot": ("github-copilot-cli", "GitHub Copilot"), "cursor-agent": ("cursor", "Cursor"), "agy": ("antigravity-acp", "Antigravity"), "antigravity": ("antigravity-acp", "Antigravity"),
    "gemini": ("gemini", "Gemini CLI"), "amp": ("amp-acp", "Amp"), "auggie": ("auggie", "Auggie"), "cline": ("cline", "Cline"), "droid": ("factory-droid", "Factory Droid"), "goose": ("goose", "goose"), "kilo": ("kilo", "Kilo"), "kimi": ("kimi-code", "Kimi Code"), "kiro-cli": ("kiro", "Kiro"), "qwen": ("qwen-code", "Qwen Code"), "vibe": ("mistral-vibe", "Mistral Vibe"), "junie": ("junie", "Junie")]
  /// These only start something else, which is what counts.
  private static let starters: Set<String> = ["node", "bun", "deno", "sh", "bash", "zsh", "env", "python", "python3", "uv"]
  /// The agent in one command line, or nil. Only the program itself counts: `vim claude` is not an agent.
  public static func told(_ argv: [String]) -> (logo: String, name: String)? {
    func base(_ s: String) -> String { var n = (s as NSString).lastPathComponent; if n.hasPrefix("-") { n.removeFirst() }; for e in [".js", ".mjs", ".cjs", ".exe", ".py", ".sh"] where n.hasSuffix(e) { n.removeLast(e.count) }; return n }
    guard let first = argv.first.map(base) else { return nil }; if let k = known[first] { return k }
    guard starters.contains(first), let next = argv.dropFirst().first(where: { !$0.hasPrefix("-") && !$0.contains("=") }) else { return nil }; return known[base(next)]
  }
  /// The agent among the programs that have this terminal now.
  public static func find(group: pid_t) -> Guest? {
    for p in Self.group(group) { if let k = told(args(p)) { return Guest(logo: k.logo, name: k.name, pid: p, since: born(p)) } }; return nil
  }
  static func group(_ g: pid_t) -> [pid_t] {
    guard g > 0 else { return [] }; var ids = [pid_t](repeating: 0, count: 64); let n = proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(g), &ids, Int32(MemoryLayout<pid_t>.size * ids.count)); return n > 0 ? ids.prefix(Int(n) / MemoryLayout<pid_t>.size).filter { $0 > 0 }.sorted() : []
  }
  static func args(_ p: pid_t) -> [String] {
    var mib = [CTL_KERN, KERN_PROCARGS2, p], size = 0; guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }; var b = [UInt8](repeating: 0, count: size); guard sysctl(&mib, 3, &b, &size, nil, 0) == 0, size > 4 else { return [] }
    // A count, the path of the program, padding, then the words. What follows them is the environment, which is never looked at.
    let count = min(4, Int(b.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })); var at = 4; while at < size, b[at] != 0 { at += 1 }; while at < size, b[at] == 0 { at += 1 }; var out: [String] = []
    while out.count < count, at < size { let from = at; while at < size, b[at] != 0 { at += 1 }; out.append(String(decoding: b[from..<at], as: UTF8.self)); at += 1 }; return out
  }
  private static func born(_ p: pid_t) -> Double { var i = proc_bsdinfo(); let n = Int32(MemoryLayout<proc_bsdinfo>.size); return proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, n) == n ? Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6 : Date().timeIntervalSince1970 }
  /// What the agent calls its work in the title of the terminal, without the sign in front that turns while it works. A path or a shell's own title says nothing.
  public static func topic(_ title: String, _ name: String) -> String? {
    let t = String(title.drop { !$0.isLetter && !$0.isNumber && $0 != "/" && $0 != "~" }).trimmingCharacters(in: .whitespaces); return t.count < 2 || t.hasPrefix("/") || t.hasPrefix("~") || t.contains("@") || t.lowercased() == name.lowercased() || known[t.lowercased()] != nil || known.values.contains { $0.1.lowercased() == t.lowercased() } ? nil : String(t.prefix(120))
  }
}

/// Whether an agent in a terminal works or waits. While one works, its screen keeps moving. What moves because you type or scroll does not count.
public struct Pulse: Equatable {
  public private(set) var working = false; private var moved = 0, quiet = 0
  public init() {}
  /// Once a second. False when nothing more has to be watched until the next output.
  public mutating func beat(output: Bool, yours: Bool) -> Bool {
    if output, !yours { moved += 1; quiet = 0; if moved > 1 { working = true } } else if !output { quiet += 1; moved = 0; if quiet > 2 { working = false } }; return working || output || quiet < 2
  }
}
