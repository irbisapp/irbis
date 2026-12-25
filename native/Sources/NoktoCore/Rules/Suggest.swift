import Foundation

public enum Suggest {
  private static let tests = Rx(#"\.(test|spec)\.|(^|/)test_"#), docs = Rx(#"\.(md|txt)$"#)
  /// Three suggested actions by simple rules, so they appear instantly.
  public static func ideas(_ items: [Item]) -> [String] {
    guard let f = items.first else { return [] }
    if items.count > 1 { return items.allSatisfy { $0.kind == .error } ? ["Fix all of these", "Find the shared cause and fix it", "Explain how these are related"] : ["Fix the problem these show", "Make these consistent", "Explain how these are related"] }
    switch f.kind {
    case .error: return ["Fix this error", "Fix it and add a test", "Explain why this happens"]
    case .text: return ["Fix what this shows", "Turn this into a test", "Explain this"]
    case .element: return ["Fix how this looks", "Make this work on a phone", "Explain where this comes from"]
    case .console: return ["Fix this error", "Fix it and add a test", "Explain why this happens"]
    case .card: return ["Build on this result", "Review this change for bugs", "Explain this change"]
    case .path:
      if f.dir { return ["Add tests for this folder", "Find bugs in this folder", "Explain how this folder works"] }; let p = f.path ?? ""
      return tests.test(p) ? ["Add missing edge cases", "Make these tests clearer", "Explain what this covers"] : docs.test(p) ? ["Update this to match the code", "Make this shorter", "Explain this file"] : ["Add tests for this file", "Find and fix bugs here", "Explain this file"]
    }
  }
  private static let explain = Rx(#"^(please )?(explain|why|what|how (does|do|is|are)|describe|tell me|summari[sz]e|check whether)\b"#), test = Rx(#"^(please )?(add|write|create|improve)\b.*\btests?\b|\bedge cases\b|^test\b|turn this into a test"#), fix = Rx(#"\b(fix|bug|broken|error|fail|crash|repair|resolve|debug|passes)\b"#)
  public static func kind(_ request: String) -> TaskKind { let r = request.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); return explain.test(r) ? .explain : test.test(r) ? .test : fix.test(r) ? .fix : .build }
}
public enum Maker: String, Codable {
  case claude, openai, gemini, deepseek, minimax, other
  /// The company behind a model, worked out from its id. The tool running it does not matter.
  public static func of(_ model: String) -> Maker {
    let id = model.lowercased(), last = id.components(separatedBy: "/").last ?? id
    if id.contains("deepseek") { return .deepseek }; if id.contains("minimax") || id.contains("abab") { return .minimax }; if last.contains("claude") { return .claude }; if last.contains("gemini") { return .gemini }
    return Rx("^(gpt|chatgpt|codex|o[1-9](-|$))").test(last) ? .openai : .other
  }
}
