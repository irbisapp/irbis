import Foundation

public enum Secrets {
  private static let example = Rx(#"\.(example|sample|template|dist|defaults?)$|\.pub$"#, .caseInsensitive)
  private static let folders = Rx(#"(^|/)(\.aws|\.ssh|\.gnupg|\.kube|\.docker|\.azure|\.gcloud)/"#, .caseInsensitive)
  private static let names = [
    #"^\.env(\..+)?$"#, #"^.+\.env$"#, #"^\.envrc$"#, #"^id_(rsa|dsa|ecdsa|ed25519)(\..+)?$"#, #"\.(pem|key|p12|pfx|jks|keystore|ppk|p8|kdbx|asc|gpg)$"#,
    #"^\.(npmrc|pypirc|netrc|pgpass|htpasswd|git-credentials|dockercfg)$"#, #"^(credentials|secrets?)(\.(json|ya?ml|toml|ini|txt|env|xml))?$"#,
    #"^.*(service[-_]?account|client[-_]?secret|credentials?)[^/]*\.json$"#, #"^(terraform\.tfvars|.*\.auto\.tfvars|.*\.tfstate(\.backup)?)$"#,
    #"^(google-services\.json|GoogleService-Info\.plist|master\.key|auth\.json)$"#
  ].map { Rx($0, .caseInsensitive) }
  public static func isSecret(path p: String) -> Bool {
    if folders.test(p) { return true }; let n = (p as NSString).lastPathComponent
    return !example.test(n) && names.contains { $0.test(n) }
  }

  /// Each pattern, what replaces it, and words of which at least one must be there for it to match. Looking for a word is far cheaper than the pattern, and nearly every line has none.
  private static let values: [(Rx, String, [String])] = [
    (Rx(#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|\z)"#), "[hidden]", ["-----begin"]),
    (Rx(#"\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|xox[abprs]-[\w-]{10,}|AKIA[0-9A-Z]{16}|AIza[\w-]{30,}|glpat-[\w-]{16,}|npm_[A-Za-z0-9]{30,}|[rs]k_(?:live|test)_\w{16,}|hf_\w{20,})"#), "[hidden]", ["sk-", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_", "xox", "akia", "aiza", "glpat-", "npm_", "k_live_", "k_test_", "hf_"]),
    (Rx(#"\beyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{8,}"#), "[hidden]", ["eyj"]),
    (Rx(#"\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{12,}"#, .caseInsensitive), "$1 [hidden]", ["bearer", "basic"]),
    (Rx(#"(\b[a-z][a-z0-9+.-]*://[^\s:/@]+:)[^\s@/]+@"#, .caseInsensitive), "$1[hidden]@", ["://"]),
    (Rx(#"(\b[\w-]*(?:password|passwd|secret|api[_-]?key|access[_-]?key|auth[_-]?token|private[_-]?key|token)\b["']?\s*[=:]\s*["']?)(?!\[hidden\]|\d{1,6}\b|true|false|null|undefined)[^\s"',;\}\{\(\)]{6,}"#, .caseInsensitive), "$1[hidden]", ["pass", "secret", "key", "token"]),
    (Rx(#"(\s--?[\w-]*(?:password|passwd|secret|token|api-?key|access-?key|auth(?!or))[\w-]*(?:\s+|=))(?!\[hidden\]|-)("[^"]*"|'[^']*'|\S+)"#, .caseInsensitive), "$1[hidden]", ["pass", "secret", "key", "token", "auth"]),
    (Rx(#"(\s(?:-u|--user)(?:\s+|=)["']?[^\s:"']+:)[^\s"']+"#), "$1[hidden]", ["-u"]),
  ]
  /// Hides likely secrets before anything is shown or written to disk.
  public static func redact(_ s: String) -> String {
    var s = s; let low: [UInt8] = s.withUTF8 { $0.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 } }
    // ſ and K count as s and k when case is ignored, so text with them goes through every pattern.
    let odd = has(low, "\u{17F}") || has(low, "\u{212A}"); return values.reduce(s) { odd || $1.2.contains { has(low, $0) } ? $1.0.replace($0, $1.1) : $0 }
  }
  /// Every pattern, without the shortcut. Only the tests call it, to compare.
  static func redactSlowly(_ s: String) -> String { values.reduce(s) { $1.0.replace($0, $1.1) } }
  private static func has(_ b: [UInt8], _ w: String) -> Bool { var w = w; return w.withUTF8 { n in b.withUnsafeBytes { h in h.count >= n.count && memmem(h.baseAddress!, h.count, n.baseAddress!, n.count) != nil } } }
}
