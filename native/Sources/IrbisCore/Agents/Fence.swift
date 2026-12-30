import Foundation

/// A macOS sandbox around agents that have none of their own, and around the commands and servers Irbis runs in their copies. They may use the network and read your code, but no secrets: hidden folders, most of Library and files such as .env are closed, except the agent's own login.
/// Everything is closed first and opened by name, so a login nobody thought of stays closed.
enum Fence {
  static let tool = "/usr/bin/sandbox-exec"
  /// What one agent may use for itself: folders in your home, more it only reads, and the one program that may ask the keychain for its login. No command it runs can do that, because rules can tell programs apart.
  struct Own: Equatable { var folders: [String] = [], reads: [String] = [], program: String?
    /// The program can run any script, so nothing in the fence may start it a second time.
    var runner = false }
  private static let known: [String: Own] = [
    "cursor": Own(folders: [".cursor", ".config/cursor"], reads: [".local/share/cursor-agent"], runner: true),
    "github-copilot-cli": Own(folders: [".copilot", ".cache/copilot"]),
    "antigravity-acp": Own(folders: [".gemini", ".antigravity"]),
  ]
  /// Cursor's start script runs its own Node. Irbis starts that directly, so that no shell has to be allowed to.
  static func direct(_ id: String, _ c: [String]) -> [String] {
    guard id == "cursor", let f = Disk.real(c[0]) else { return c }; let d = (f as NSString).deletingLastPathComponent; guard Disk.has(d + "/node"), Disk.has(d + "/index.js") else { return c }
    return [d + "/node", "--disable-sigusr1", "--use-system-ca", d + "/index.js"] + c.dropFirst()
  }
  /// The program behind a command: itself, or what a small start script hands over to.
  private static func program(_ bin: String) -> String? {
    guard let f = Disk.real(bin), let h = FileHandle(forReadingAtPath: f) else { return nil }; defer { try? h.close() }; let d = (try? h.read(upToCount: 2000)) ?? Data(); guard d.starts(with: Data("#!".utf8)) else { return f }
    return Rx(#"exec "(/[^"$]+)""#).match(String(decoding: d, as: UTF8.self))?[1].flatMap(Disk.real)
  }
  /// Others get the folders that carry their name.
  static func own(_ id: String, _ bin: String) -> Own {
    if var o = known[id] { if id != "github-copilot-cli" { o.program = program(bin) }; return o }; let names = Set([id, (bin as NSString).lastPathComponent].map { $0.lowercased() }.filter { $0.range(of: "^[a-z0-9][a-z0-9_-]{1,40}$", options: .regularExpression) != nil && !["node", "npx", "bun", "deno", "python", "python3", "uv", "uvx", "env", "sh", "bash", "zsh", "ssh", "aws", "gh", "git", "config", "local", "cache", "docker", "kube", "gnupg", "claude", "codex", "library", "trash"].contains($0) })
    return Own(folders: names.sorted().flatMap { n in ["." + n, ".config/" + n, ".local/share/" + n, ".local/state/" + n, ".cache/" + n, "Library/Application Support/" + n] })
  }
  static func wrap(_ c: [String], root: String?, also: [String], own: Own = Own()) throws -> [String] {
    guard let root else { return c }; guard let p = rules(home: NSHomeDirectory(), root: root, also: also, own: own), Disk.has(tool) else { throw Tracked.Failed(description: "The fence around this agent could not be set up, so it was not started.") }; return [tool, "-p", p] + c
  }
  /// Tools and caches a project needs to build and test. Readable, and only the caches can be changed.
  private static let tools = [".gitconfig", ".config/git", ".nvm", ".npm", ".bun", ".deno", ".volta", ".asdf", ".rustup", ".cargo", ".pyenv", ".rbenv", ".conda", ".anaconda", ".m2", ".gradle", ".swiftpm", ".electron-gyp", ".local/bin", ".local/lib", ".local/share/uv", ".local/share/mise", ".local/share/pnpm", ".cache", "Library/Caches", "Library/Developer", "Library/pnpm", "Library/Python", "Library/Fonts", "Library/Preferences/.GlobalPreferences.plist", "Library/org.swift.swiftpm"]
  private static let caches = [".npm", ".cache", ".bun/install/cache", ".gradle", ".m2/repository", ".cargo/registry", ".cargo/git", ".local/share/uv", ".local/share/pnpm", "Library/Caches", "Library/pnpm", "Library/Developer/Xcode/DerivedData"]
  /// The end of a path, after a slash. Upper and lower case both count.
  private static let secret = [#"\.env"#, #"\.env\.[^/]*"#, #"[^/]*\.env"#, #"\.envrc"#, #"id_(rsa|dsa|ecdsa|ed25519)[^/]*"#, #"[^/]*\.(pem|key|p12|pfx|jks|keystore|ppk|p8|kdbx|keychain|keychain-db)"#, #"\.?(npmrc|yarnrc\.yml|pypirc|netrc|pgpass|htpasswd|git-credentials|dockercfg|vault-token|terraformrc)"#, #"\.?credentials?(\.[a-z]+)?"#, #"\.?secrets?\.(json|ya?ml|toml|ini|txt|env|xml)"#, #"[^/]*(service[-_]?account|client[-_]?secret|credentials?)[^/]*\.json"#, #"[^/]*\.(tfstate|tfvars)(\.backup)?"#, #"(auth|oauth|oauth_creds|access_tokens|stored_tokens)\.json"#, #"\.?(token|stored_tokens|access_token)"#, #"master\.key"#]
  private static let sample = [#"[^/]*\.(example|sample|template|dist|defaults?|pub)"#, #"(cacert|cert|ca-bundle|ca-certificates|roots?)\.pem"#]

  private static func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
  private static func escape(_ s: String) -> String { s.map { ".+*?()[]{}|^$\\".contains($0) ? "\\\($0)" : "\($0)" }.joined() }
  /// Sandbox patterns know no "ignore case".
  private static func anyCase(_ s: String) -> String {
    var out = "", set = false, esc = false
    for c in s { if esc { out.append(c); esc = false; continue }; if c == "\\" { esc = true; out.append(c); continue }; if c == "[" { set = true } else if c == "]" { set = false }; if c.isASCII, c.isLetter { out += set ? "\(c)" : "[\(c.lowercased())\(c.uppercased())]" } else { out.append(c) } }
    return out.replacingOccurrences(of: "[a-z]", with: "[a-zA-Z]")
  }
  /// The project's own git folder, which the copy points to.
  static func git(_ root: String) -> String? {
    guard let s = try? String(contentsOfFile: root + "/.git", encoding: .utf8), s.hasPrefix("gitdir: ") else { return nil }; let p = s.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let r = p.range(of: "/worktrees/", options: .backwards) else { return nil }; return Disk.real(String(p[..<r.lowerBound]))
  }
  /// The last rule that fits wins, but only among rules that name the same thing: `allow file-read*` does not undo `deny file-read-data`.
  static func rules(home: String, root: String, also: [String], own: Own = Own()) -> String? {
    guard let h = Disk.real(home), let r = Disk.real(root) else { return nil }
    let sub = { (l: [String]) in l.map { "(subpath \(quote($0)))" }.joined(separator: " ") }, at = { (l: [String]) in l.map { h + "/" + $0 } }, rx = { (s: String) in "(regex #\"\(s.replacingOccurrences(of: "\"", with: "\\\""))\")" }
    let copies = (r as NSString).deletingLastPathComponent, data = (copies as NSString).deletingLastPathComponent, mine = [r] + also.compactMap(Disk.real), git = git(r).map { [$0] } ?? [], keys = "(require-any (global-name \"com.apple.SecurityServer\") (global-name \"com.apple.securityd.xpc\"))", any = { (l: [String]) in "(require-any \(sub(l)))" }, named = at(own.folders), hidden = rx("^\(escape(h))/\\.[^/]+")
    let ask = own.program.map { p in """
    (allow process-exec* (require-all (literal "/usr/bin/security") (process-path \(quote(p)))))
    (allow file-read-data file-read-xattr file-write* (require-all \(any([h + "/Library/Keychains", "/Library/Keychains"])) (process-path "/usr/bin/security")))
    (allow mach-lookup (require-all \(keys) (process-path "/usr/bin/security")))
    \(own.runner ? "(deny process-exec* (literal \(quote(p))))\n(allow process-exec* (require-all (literal \(quote(p))) (require-any (process-path \(quote(p))) (process-path \(quote(tool))))))" : "")
    """ } ?? ""
    let secrets = secret.map { rx("/" + anyCase($0) + "$") }.joined(separator: " "), samples = sample.map { rx("/" + anyCase($0) + "$") }.joined(separator: " ")
    return """
    (version 1)
    (allow default)
    (deny file-write* \(sub([h, "/Applications", "/opt/homebrew", "/usr/local", "/Volumes"])))
    (allow file-write* \(sub(at(caches))))
    (deny file-read-data file-read-xattr \(hidden) \(sub([h + "/Library", h + "/.Trash", "/Library/Keychains"])))
    (allow file-read-data file-read-xattr \(sub(at(tools + own.reads))))
    (deny file-read-data file-read-xattr file-write* \(sub([data])))
    (allow file-read-data file-read-xattr (literal \(quote(copies + "/opencode.json"))) \(sub(git + ["/System", "/usr"])))
    (allow file-read-data file-read-xattr file-write* \(sub(named)))
    (deny file-read-data file-read-xattr file-write* \(secrets))
    (allow file-read-data file-read-xattr \(samples))
    (allow file-read-data file-read-xattr file-write* \(sub(mine + named)))
    \(git.isEmpty ? "" : "(deny file-write* \(sub(git)))")
    (deny appleevent-send lsopen job-creation)
    (deny process-exec* (literal "/bin/launchctl") (literal "/usr/bin/open") (literal "/usr/bin/osascript") (literal "/usr/bin/security"))
    (deny mach-lookup \(keys))
    \(ask)
    (deny network-outbound (remote unix-socket))
    (allow network-outbound (literal "/private/var/run/mDNSResponder") (literal "/private/var/run/syslog") (subpath "/private/var/folders") \(sub(mine)) (regex #"^/private/tmp/(\\.s\\.PGSQL\\.[0-9]+|mysql\\.sock)$"))
    """
  }
}
