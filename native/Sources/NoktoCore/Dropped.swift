import Foundation

/// A file or a picture on its way into a terminal. What arrives there is its path, written so that a shell takes it as one word.
public enum Dropped {
  /// A backslash in front of everything a shell could read as more than a letter, the way macOS Terminal does it. A name with a line break in it would run what follows, so that one is quoted as a whole.
  public static func word(_ p: String) -> String {
    let u = p.unicodeScalars; if u.contains(where: { $0.value < 32 || $0.value == 127 }) { return "$'" + u.map { $0 == "'" || $0 == "\\" ? "\\\($0)" : $0.value < 32 || $0.value == 127 ? String(format: "\\x%02x", $0.value) : String($0) }.joined() + "'" }
    return u.map { $0.value > 127 || ($0.value >= 48 && $0.value <= 57) || ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) || "/._-+,:@%=".unicodeScalars.contains($0) ? String($0) : "\\\($0)" }.joined()
  }
  /// With a space at the end, so that you can go on typing.
  public static func words(_ l: [String]) -> String { l.map(word).joined(separator: " ") + " " }

  /// Pictures that were never a file, such as a screenshot on the clipboard. macOS empties this folder by itself, and only you can read it.
  public static var folder: String { NSTemporaryDirectory() + "nokto-pictures" }
  /// A place for one file that does not exist yet.
  static func place(_ name: String, in dir: String) throws -> String {
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); let n = name as NSString, e = n.pathExtension.isEmpty ? "" : "." + n.pathExtension; var p = dir + "/" + name, i = 2
    while FileManager.default.fileExists(atPath: p) { p = "\(dir)/\(n.deletingPathExtension)-\(i)\(e)"; i += 1 }; return p
  }
  public static func keep(_ png: Data, in dir: String = folder, at: Date = Date()) throws -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"; let p = try place("picture-\(f.string(from: at)).png", in: dir)
    guard FileManager.default.createFile(atPath: p, contents: png, attributes: [.posixPermissions: 0o600]) else { throw Problem("Nokto could not keep the picture.") }; return p
  }
  /// The small picture macOS shows after a screenshot can be dragged at once, but its file is gone seconds later. So that one is copied.
  public static func stay(_ p: String, in dir: String = folder) -> String {
    guard p.contains("/TemporaryItems/"), let to = try? place((p as NSString).lastPathComponent, in: dir), (try? FileManager.default.copyItem(atPath: p, toPath: to)) != nil else { return p }; return to
  }
}
