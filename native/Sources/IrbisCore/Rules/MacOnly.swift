import Foundation

/// What a phone may never say yes to, however it is connected. The Mac decides, and what it cannot read counts as no.
extension Policy {
  private static let erase: Set = ["rm", "rmdir", "unlink", "shred", "srm", "trash", "mv", "truncate", "dd", "mkfs", "diskutil"], root: Set = ["sudo", "su", "doas", "osascript", "launchctl", "defaults", "chown", "security", "csrutil", "dscl"]
  private static let words = Rx(#"^(--?)?(delete|del|rm|remove|uninstall|clean|prune|purge|destroy|drop|wipe|reset|clear|teardown|delete-.*|remove-.*)$"#, .caseInsensitive), sql = Rx(#"\b(drop|truncate)\s+(table|database|schema)|\bdelete\s+from\b"#, .caseInsensitive)
  private static let runs = Rx(#"^((ba|z|da|k|fi|c|tc)?sh|python[\d.]*|node|deno|bun|ruby|perl|php|lua|awk|gawk|swift|osascript)$"#), typed = Rx(#"^(-\w*[ceEpr]|--eval|--print|--command|eval)$"#), shells = Rx("^((ba|z|da|k|fi|c|tc)?sh|source|\\.)$"), plain = Rx(#"^[\w./+@-]+$"#)
  private static let lost: [String: Set<String>] = ["git": ["clean", "reset", "restore", "checkout", "switch", "rm", "stash", "gc", "prune", "reflog", "filter-branch", "update-ref", "worktree", "branch", "tag"]]
  private static let secret = Rx(#"(^|[\s"'=@<:/(])\.env\b|\.(ssh|aws|gnupg|kube|netrc|npmrc|pypirc)\b|\bid_(rsa|dsa|ecdsa|ed25519)|keychain|\bprintenv\b|\bcredentials?\b|\bsecrets?\b|\[hidden\]|\bauth\s+token\b|_(TOKEN|KEY|SECRET|PASSWORD)\b"#, .caseInsensitive)

  /// Why this has to be answered on the Mac, or nil when a phone may allow it.
  public static func macOnly(_ command: String, worktree: String) -> String? {
    let all = commands(command); guard !all.isEmpty else { return "Irbis cannot tell what this does." }
    if secret.test(command) || Secrets.redact(command) != command { return "It touches secrets." }
    if all.contains(where: { w in w.contains { x in Secrets.isSecret(path: x) || x.components(separatedBy: CharacterSet(charactersIn: "=@<>:,")).contains { !$0.isEmpty && Secrets.isSecret(path: $0) } } }) { return "It touches secrets." }
    let v = judge(command, worktree: worktree); if v.blocked { return v.reason ?? "It is blocked." }
    for raw in all {
      if raw.contains(where: { root.contains(base($0)) }) { return "It has power over your whole Mac." }
      // `env` alone prints every variable, keys included.
      guard let w = Optional(strip(raw)), let f = w.first else { if raw.contains(where: { ["env", "command", "exec"].contains(base($0)) }) { return "It touches secrets." }; continue }
      let p = base(f), a = Array(w.dropFirst()); if ["set", "export", "declare", "typeset"].contains(p), a.allSatisfy({ $0.hasPrefix("-") }) { return "It touches secrets." }
      if raw.contains(where: { erase.contains(base($0)) }) || a.contains(where: words.test) { return "It can delete files." }
      if p == "git" { if w.contains("push") { return "It pushes your code." }; if a.contains(where: { lost["git"]!.contains($0) }) { return "It can throw work away." } }
      if a.contains(where: { $0 == "-i" || $0 == "-delete" }) && p == "find" { return "It can delete files." }
      guard plain.test(f), !["alias", "eval", "trap", "function"].contains(p) else { return "Irbis cannot tell what this does." }
      if shells.test(p), !a.contains(where: typed.test) { return "It runs a script Irbis has not read." }
      if runs.test(p), !shells.test(p), a.isEmpty || a[0] == "-" || a.contains(where: typed.test) || a.contains(where: { $0.hasPrefix("<<") }) { return "It runs code Irbis cannot judge." }
    }
    if sql.test(command) { return "It can delete data." }
    if let r = v.risk, ["whole Mac", "outside the worktree", "real repository"].contains(where: r.contains) { return r + "." }
    return nil
  }
  /// A Keep that takes files away from your folder, or changes one that holds secrets, is for the Mac too.
  public static func macOnly(_ f: [FileChange]) -> String? {
    if f.contains(where: { $0.status == .deleted }) { return "It deletes files." }; if f.contains(where: { Secrets.isSecret(path: $0.path) || Secrets.isSecret(path: $0.oldPath ?? "") }) { return "It touches secrets." }; return nil
  }
}
