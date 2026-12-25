import Foundation

/// A macOS sandbox around agents that have none of their own. They may read and use the network, but in your home folder they write only in their copy and in the hidden folders where tools keep their own things.
enum Fence {
  static let tool = "/usr/bin/sandbox-exec"
  static func wrap(_ c: [String], root: String?, also: [String]) -> [String] { guard let root, let p = rules(home: NSHomeDirectory(), root: root, also: also), Disk.has(tool) else { return c }; return [tool, "-p", p] + c }
  /// The last rule that fits wins.
  static func rules(home: String, root: String, also: [String]) -> String? {
    guard let h = Disk.real(home), let r = Disk.real(root) else { return nil }; let q = { (s: String) in "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }, sub = { (l: [String]) in l.map { "(subpath \(q($0)))" }.joined(separator: " ") }
    let data = ((r as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, own = [r] + also.compactMap(Disk.real), esc = h.map { ".+*?()[]{}|^$\\".contains($0) ? "\\\($0)" : "\($0)" }.joined()
    return """
    (version 1)
    (allow default)
    (deny file-write* \(sub([h, "/Applications", "/opt/homebrew", "/usr/local", "/Volumes"])))
    (allow file-write* (regex #"^\(esc)/\\.[^/]+") \(sub([h + "/Library"])))
    (deny file-write* \(sub([".ssh", ".gnupg", ".aws", ".zshrc", ".zshenv", ".zprofile", ".zlogin", ".bashrc", ".bash_profile", ".profile", ".gitconfig", ".config/git", ".config/fish", ".claude", ".Trash", "Library/LaunchAgents", "Library/Mobile Documents"].map { h + "/" + $0 } + [data])))
    (allow file-write* \(sub(own)))
    """
  }
}
