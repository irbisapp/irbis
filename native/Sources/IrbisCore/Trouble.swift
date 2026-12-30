import Foundation

/// What you can send when something goes wrong. Irbis sends nothing by itself: this only makes the text, and you see all of it first.
public enum Trouble {
  /// What macOS wrote down when Irbis crashed, reduced to what says where in Irbis's code it happened.
  public struct Crash: Equatable { public var id: String, at: Date, version: String, text: String }
  /// Where macOS keeps the reports of your programs.
  public static func folder(_ home: String) -> String { home + "/Library/Logs/DiagnosticReports" }

  /// The newest crash of this app after `since`. Other programs' reports are not opened: the file name says whose they are.
  public static func newest(_ folder: String, app: String, bundle: String, since: Date) -> Crash? {
    // macOS moves them to "Retired" after a while.
    let fm = FileManager.default; let l = [folder, folder + "/Retired"].flatMap { f in ((try? fm.contentsOfDirectory(atPath: f)) ?? []).filter { $0.hasPrefix(app + "-") && $0.hasSuffix(".ips") }.map { f + "/" + $0 } }.compactMap { p -> (String, Date)? in
      guard let a = try? fm.attributesOfItem(atPath: p), a[.type] as? FileAttributeType == .typeRegular, let d = a[.modificationDate] as? Date, d > since, (a[.size] as? Int ?? .max) < 8_000_000 else { return nil }; return (p, d) }
    for (p, d) in l.sorted(by: { $0.1 > $1.1 }).prefix(5) { if let b = fm.contents(atPath: p), let c = crash(b, bundle: bundle, at: d) { return c } }; return nil
  }

  /// Only what is on this list gets in: the kind of error, and the places in the code. A crash report also has folders, the names of other programs and the message of the error, which can hold anything.
  public static func crash(_ d: Data, bundle: String, at: Date) -> Crash? {
    guard let n = d.firstIndex(of: 10), let h = (try? JSONSerialization.jsonObject(with: d[..<n])) as? [String: Any], h["bundleID"] as? String == bundle, let b = (try? JSONSerialization.jsonObject(with: d[d.index(after: n)...])) as? [String: Any] else { return nil }
    let version = plain(h["app_version"], "0123456789.", 16), e = b["exception"] as? [String: Any], id = plain(h["incident_id"], "0123456789ABCDEFabcdef-", 40); guard !id.isEmpty else { return nil }
    var out = "Crash in Irbis \(version.isEmpty ? "?" : version): " + [word(e?["type"]), word(e?["signal"])].filter { !$0.isEmpty }.joined(separator: ", "); let said = "\(b["asi"] ?? "")"; if let k = known.first(where: { said.contains($0) }) { out += "\n" + k }
    let images = b["usedImages"] as? [[String: Any]] ?? [], threads = b["threads"] as? [[String: Any]] ?? [], i = b["faultingThread"] as? Int ?? 0
    if threads.indices.contains(i) {
      out += i == 0 ? "\nOn the main thread" : "\nOn another thread"
      for f in (threads[i]["frames"] as? [[String: Any]] ?? []).prefix(18) {
        let m = f["imageIndex"] as? Int ?? -1, off = f["imageOffset"] as? Int ?? 0, own = images.indices.contains(m) ? place(images[m]) : "?", s = symbol(f["symbol"]); out += "\n  \(own) +\(off)" + (s.isEmpty ? "" : " \(s)")
      }
    }
    return Crash(id: id, at: at, version: version, text: out)
  }
  /// What Swift says itself. Any other message stays out.
  private static let known = ["Index out of range", "Unexpectedly found nil while unwrapping an Optional value", "Unexpectedly found nil while implicitly unwrapping an Optional value", "Array index is out of range", "Negative Array index is out of range", "Duplicate keys of type", "Range requires lowerBound <= upperBound", "Arithmetic overflow", "Division by zero", "Not enough bits to represent the passed value", "Simultaneous accesses to", "attempted to read an unowned reference", "expression unexpectedly raised an error", "Could not cast value of type", "BUG IN CLIENT OF LIBDISPATCH"]
  private static func plain(_ v: Any?, _ ok: String, _ most: Int) -> String { guard let s = v as? String, s.count <= most, s.allSatisfy({ ok.contains($0) }) else { return "" }; return s }
  private static func word(_ v: Any?) -> String { plain(v, "ABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789", 40) }
  /// Names of functions, as macOS writes them. Never with a slash, a quote or an @.
  private static func symbol(_ v: Any?) -> String { guard let s = v as? String, s.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_$.:<>()*&,~-+[]=#? ".unicodeScalars.contains($0)) }) else { return "" }; return String(s.prefix(90)) }
  /// Irbis and macOS by name. Anything else that was loaded is not our business.
  private static func place(_ i: [String: Any]) -> String {
    let p = i["path"] as? String ?? "", n = (p as NSString).lastPathComponent; if p.hasPrefix("/System/") || p.hasPrefix("/usr/lib/") { return plain(n, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-+", 60) }
    return ["Irbis", "Sparkle", "nokto-keep"].contains(n) ? n : "(another library)"
  }

  /// The version of Irbis and of macOS, and the kind of chip. Nothing that is only yours, like the name of your Mac.
  public static func facts(_ version: String) -> String {
    let v = ProcessInfo.processInfo.operatingSystemVersion; var n = 0; sysctlbyname("machdep.cpu.brand_string", nil, &n, nil, 0); var c = [CChar](repeating: 0, count: max(1, n)); sysctlbyname("machdep.cpu.brand_string", &c, &n, nil, 0)
    return "Irbis \(version.isEmpty ? "?" : version)\nmacOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "") + "\n\(String(cString: c))"
  }
  /// Your own words, without keys and without the name of your home folder.
  public static func clean(_ s: String, home: String, user: String) -> String {
    var t = Secrets.redact(s); for h in Set([home, "/Users/" + user]) where h.count > 7 { t = t.replacingOccurrences(of: h, with: "~") }; return t.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// The whole text, exactly as it goes out.
  public static func text(_ words: String, facts: String, crash: Crash?) -> String { [words, facts, crash.map { "```\n\($0.text)\n```" } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n") }

  /// A new issue on GitHub with everything filled in. Nil when it is too long for an address.
  public static func link(_ title: String, _ body: String) -> String? {
    var ok = CharacterSet.alphanumerics; ok = ok.intersection(CharacterSet(charactersIn: "\0"..."\u{7f}")); ok.insert(charactersIn: "-._~"); let e = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: ok) ?? "" }
    let u = page + "?title=\(e(title))&body=\(e(body))"; return u.utf8.count < 7000 ? u : nil
  }
  public static let page = "https://github.com/nokto-app/nokto/issues/new"
}
