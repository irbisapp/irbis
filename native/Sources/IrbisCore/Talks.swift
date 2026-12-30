import Foundation
import SQLite3

/// Finds what you and your agents said before, in the files their own tools keep on this Mac. It reads them when you open the search, only what was said and not what tools did, and forgets all of it when you close it. Nothing is written or sent.
public final class Talks: @unchecked Sendable {
  /// Where the tools keep their conversations.
  public struct Homes { public var claude: String, codex: String, copilot: String, opencode: String; public init(claude: String, codex: String, copilot: String, opencode: String) { self.claude = claude; self.codex = codex; self.copilot = copilot; self.opencode = opencode } }
  /// One conversation. `logo` is its agent, as in Irbis's list of tools.
  public struct Talk: Equatable { public var logo: String, id: String, folder: String, title: String, at: Double; public var command: String? { Past.Talk(logo: logo, id: id).command(alone: true) } }
  /// `text` is the place where your words were found, and `marks` are your words in it.
  public struct Hit { public var talk: Talk, text: String, mine: Bool, marks: [Range<String.Index>] }
  /// What was said, one after the other, and the same in small letters, so that a search is one pass over plain bytes.
  private struct Said { var talk: Talk, words: [UInt8] = [], low: [UInt8] = [], parts: [(end: Int, mine: Bool)] = [] }

  private let lock = NSLock(), homes: Homes, skip: String; private var all: [Said] = [], stopped = false, total = 0, read = 0
  /// `skip` is the folder with the copies of Irbis's own agents. Those are in its list already.
  public init(_ h: Homes, skip s: String = "") { homes = h; skip = s }
  public func stop() { lock.withLock { stopped = true; all = [] } }
  private var over: Bool { lock.withLock { stopped } }
  public var progress: (read: Int, of: Int, found: Int) { lock.withLock { (read, total, all.count) } }

  /// Reads everything, the newest first. `step` is told now and then, and once at the end.
  public func load(_ step: @escaping (_ done: Bool) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let files = Self.files(homes); lock.withLock { total = files.count }; let q = NSLock(); nonisolated(unsafe) var next = 0; nonisolated(unsafe) var told = Date()
      if let db = try? Base(homes.opencode) { let l = db.talks(); lock.withLock { if !stopped { all += l } } }
      DispatchQueue.concurrentPerform(iterations: min(4, max(1, files.count))) { _ in
        while !over { let i = q.withLock { defer { next += 1 }; return next }; guard i < files.count else { return }; let f = files[i], s = autoreleasepool { Self.read(f) }
          lock.withLock { read += 1; if !stopped, let s, !s.parts.isEmpty, skip.isEmpty || !s.talk.folder.hasPrefix(skip) { all.append(s) } }; if q.withLock({ let d = Date(); if d.timeIntervalSince(told) > 0.15 { told = d; return true }; return false }) { step(false) } }
      }
      if !over { lock.withLock { all.sort { $0.talk.at > $1.talk.at } }; step(true) }
    }
  }

  // ---- search ----

  /// Every word has to be somewhere in the conversation. Those with your words in one place come first, then the newest.
  public func find(_ query: String, most: Int = 60) -> [Hit] {
    let words = query.split(whereSeparator: \.isWhitespace).prefix(8).map { Self.ways(String($0)) }, l = lock.withLock { all }
    guard !words.isEmpty else { return l.sorted { $0.talk.at > $1.talk.at }.prefix(most).map { s in let e = s.parts.last { !$0.mine }.map { p in s.parts.last { $0.end < p.end }?.end ?? 0 } ?? 0; return Hit(talk: s.talk, text: Self.line(s, e, 200).0, mine: false, marks: []) } }
    var out: [(score: Int, at: Double, said: Said, place: Int)] = []
    for s in l {
      let head = Array((s.talk.title + " " + s.talk.folder).utf8.map(Self.small)); var spots: [Int] = [], named = 0, fine = true
      for w in words { let inHead = w.contains { Self.spot($0, in: head, from: 0) != nil }; if inHead { named += 1 }; if let p = w.compactMap({ Self.spot($0, in: s.low, from: 0) }).min() { spots.append(p) } else if !inHead { fine = false; break } }
      guard fine else { continue }
      // The best place is the message with the most of your words in it.
      var best = (n: 0, at: spots.first ?? 0); if let w = words.first(where: { x in x.contains { Self.spot($0, in: s.low, from: 0) != nil } }) { var from = 0, tries = 0; while tries < 200, let p = w.compactMap({ Self.spot($0, in: s.low, from: from) }).min() { let i = s.parts.firstIndex { $0.end > p } ?? 0, a = i == 0 ? 0 : s.parts[i - 1].end, b = s.parts[i].end, n = words.filter { $0.contains { Self.spot($0, in: s.low, from: a, to: b) != nil } }.count; if n > best.n { best = (n, p) }; if n == words.count { break }; from = b; tries += 1; if from >= s.low.count { break } } }
      out.append((best.n * 10 + named * 6, s.talk.at, s, best.at))
    }
    return out.sorted { $0.score != $1.score ? $0.score > $1.score : $0.at > $1.at }.prefix(most).map { r in let (t, mine) = Self.line(r.said, r.place, 220); return Hit(talk: r.said.talk, text: t, mine: mine, marks: Self.marks(query, in: t)) }
  }
  /// Your words where they are in a text, for showing them.
  public static func marks(_ query: String, in t: String) -> [Range<String.Index>] {
    var out: [Range<String.Index>] = []; for w in Set(query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }) { var from = t.startIndex; while let r = t.range(of: w, options: .caseInsensitive, range: from..<t.endIndex), out.count < 40 { out.append(r); from = r.upperBound } }; return out.sorted { $0.lowerBound < $1.lowerBound }
  }
  private static func small(_ b: UInt8) -> UInt8 { b >= 65 && b <= 90 ? b + 32 : b }
  /// Letters such as Ü are looked for as they are written, small and large.
  private static func ways(_ w: String) -> [[UInt8]] { let a = w.lowercased(); return Set(w.utf8.allSatisfy { $0 < 128 } ? [a] : [a, a.uppercased(), a.capitalized]).map { $0.utf8.map(small) } }
  private static func spot(_ w: [UInt8], in s: [UInt8], from: Int, to: Int? = nil) -> Int? {
    let end = to ?? s.count; guard end - from >= w.count, !w.isEmpty else { return nil }; return s.withUnsafeBytes { b in memmem(b.baseAddress! + from, end - from, w, w.count).map { b.baseAddress!.distance(to: $0) } }
  }
  /// The text around a place, on one line and never beyond its own message. Likely secrets are hidden.
  private static func line(_ s: Said, _ at: Int, _ n: Int) -> (String, Bool) {
    guard !s.words.isEmpty else { return ("", false) }; let i = s.parts.firstIndex { $0.end > at } ?? s.parts.count - 1, a = i == 0 ? 0 : s.parts[i - 1].end; var x = max(a, at - 60), y = min(s.parts[i].end, x + n)
    while x > a, x < s.words.count, s.words[x] & 0xC0 == 0x80 || !(s.words[x - 1] == 32 || s.words[x - 1] == 10), at - x < 90 { x -= 1 }; while y > x, y < s.words.count, s.words[y] & 0xC0 == 0x80 { y -= 1 }
    let t = String(decoding: s.words[x..<y], as: UTF8.self).split(whereSeparator: \.isWhitespace).joined(separator: " "); return ((x > a ? "… " : "") + Secrets.redact(t) + (y < s.parts[i].end ? " …" : ""), s.parts[i].mine)
  }

  // ---- reading ----

  private static func files(_ h: Homes) -> [(path: String, logo: String, at: Double)] {
    let fm = FileManager.default; func list(_ d: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: d)) ?? []).map { d + "/" + $0 } }; var l: [(String, String)] = []
    for d in list(h.claude + "/projects") { l += list(d).filter { $0.hasSuffix(".jsonl") }.map { ($0, "claude-acp") } }
    for d in [h.codex + "/sessions", h.codex + "/archived_sessions"] { if let e = fm.enumerator(atPath: d) { for case let p as String in e where p.hasSuffix(".jsonl") { l.append((d + "/" + p, "codex-acp")) } } }
    l += list(h.copilot + "/session-state").map { ($0 + "/events.jsonl", "github-copilot-cli") }
    return l.compactMap { p, logo in var s = stat(); guard stat(p, &s) == 0, s.st_size > 0, s.st_mode & S_IFMT == S_IFREG else { return nil }; return (p, logo, Double(s.st_mtimespec.tv_sec)) }.sorted { $0.2 > $1.2 }
  }
  private static func has(_ p: UnsafeRawPointer, _ n: Int, _ w: StaticString) -> Bool { memmem(p, n, w.utf8Start, w.utf8CodeUnitCount) != nil }
  private static func starts(_ p: UnsafeRawPointer, _ n: Int, _ w: StaticString) -> Bool { n >= w.utf8CodeUnitCount && memcmp(p, w.utf8Start, w.utf8CodeUnitCount) == 0 }
  /// These files are large, and nearly all of it is what tools printed. So each line is only looked at, and taken apart when somebody says something in it.
  private static func read(_ f: (path: String, logo: String, at: Double)) -> Said? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: f.path), options: .alwaysMapped) else { return nil }; let name = ((f.path as NSString).lastPathComponent as NSString).deletingPathExtension
    var s = Said(talk: Talk(logo: f.logo, id: f.logo == "github-copilot-cli" ? ((f.path as NSString).deletingLastPathComponent as NSString).lastPathComponent : f.logo == "codex-acp" ? String(name.suffix(36)) : name, folder: "", title: "", at: f.at)), out = false, own: String?
    d.withUnsafeBytes { b in
      guard let base = b.baseAddress else { return }; var at = 0; let end = b.count
      while at < end, !out { let p = base + at, n = memchr(p, 10, end - at).map { p.distance(to: $0) } ?? end - at; at += n + 1; guard n > 2, n < 16_000_000 else { continue }
        let line = { (try? JSONSerialization.jsonObject(with: Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: p), count: n, deallocator: .none))) as? [String: Any] }
        switch f.logo {
        case "claude-acp":
          if n < 4000, has(p, n, "\"type\":\"ai-title\"") || has(p, n, "\"type\":\"custom-title\"") || has(p, n, "\"type\":\"summary\""), let o = line(), ["ai-title", "custom-title", "summary"].contains(o["type"] as? String ?? "") { if o["type"] as? String == "custom-title" { own = o["customTitle"] as? String } else if let t = o["aiTitle"] as? String ?? o["summary"] as? String { s.talk.title = t }; continue }
          if starts(p, n, "{\"type\":\""), !starts(p, n, "{\"type\":\"user\""), !starts(p, n, "{\"type\":\"assistant\"") { continue }
          let mine = has(p, n, "\"type\":\"user\""); guard mine || has(p, n, "\"type\":\"assistant\"") && has(p, n, "\"type\":\"text\""), !has(p, n, "\"toolUseResult\":"), let o = line(), ["user", "assistant"].contains(o["type"] as? String ?? "") else { continue }
          if o["isSidechain"] as? Bool == true || o["isMeta"] as? Bool == true || o["isCompactSummary"] as? Bool == true { continue }; if s.talk.folder.isEmpty { s.talk.folder = o["cwd"] as? String ?? "" }
          for t in texts((o["message"] as? [String: Any])?["content"]) { add(t, o["type"] as? String == "user", &s) }
        case "codex-acp":
          if s.talk.folder.isEmpty, has(p, min(n, 400), "\"session_meta\""), let m = line()?["payload"] as? [String: Any] { s.talk.folder = m["cwd"] as? String ?? ""; if let i = m["id"] as? String { s.talk.id = i }; if m["thread_source"] as? String == "subagent" || m["source"] is [String: Any] { out = true }; continue }
          guard has(p, n, "\"type\":\"message\""), let m = line()?["payload"] as? [String: Any], m["type"] as? String == "message", let r = m["role"] as? String, ["user", "assistant"].contains(r) else { continue }; for t in texts(m["content"]) { add(t, r == "user", &s) }
        default:
          let mine = has(p, n, "\"user.message\""); guard mine || has(p, n, "\"assistant.message\"") || has(p, min(n, 300), "\"session.start\""), let o = line(), let m = o["data"] as? [String: Any] else { continue }
          switch o["type"] as? String { case "session.start": s.talk.folder = (m["context"] as? [String: Any])?["cwd"] as? String ?? ""; case "user.message": add(m["content"] as? String ?? "", true, &s); case "assistant.message": add(m["content"] as? String ?? "", false, &s); default: break }
        }
      }
    }
    // The name you gave it yourself stays, whatever the agent calls it later.
    if let own { s.talk.title = own }; return out || s.talk.folder.isEmpty || !Past.Talk.sound(s.talk.id) ? nil : named(s)
  }
  private static func texts(_ c: Any?) -> [String] { if let t = c as? String { return [t] }; return (c as? [[String: Any]] ?? []).compactMap { ["text", "input_text", "output_text"].contains($0["type"] as? String ?? "") ? $0["text"] as? String : nil } }
  /// What the tools put between your words themselves: commands, reminders, facts about the Mac.
  private static let noise = Rx(#"^\s*(<(command-|local-command|system-reminder|task-notification|bash-|environment_context|user_instructions|turn_aborted|permissions|INSTRUCTIONS|skill|session_context|user-prompt-submit-hook|ide_)|# AGENTS\.md instructions|\[Request interrupted|Caveat: The messages below)"#)
  private static func add(_ t: String, _ mine: Bool, _ s: inout Said) {
    var t = t; if mine { if noise.test(String(t.prefix(200))) { return }; if t.contains("<system-reminder>") { t = t.replacingOccurrences(of: "(?s)<system-reminder>.*?</system-reminder>", with: "", options: .regularExpression) } }
    guard s.words.count < 4_000_000, t.contains(where: { !$0.isWhitespace }) else { return }; let u = Array(t.utf8.prefix(60_000)); s.words += u; s.words.append(10); s.low += u.map(small); s.low.append(10); s.parts.append((s.words.count, mine))
  }
  /// Without a name of its own, a conversation is called what you said first.
  private static func named(_ s: Said) -> Said {
    var s = s; if s.talk.title.trimmingCharacters(in: .whitespaces).isEmpty, let i = s.parts.firstIndex(where: \.mine) ?? s.parts.indices.first { let a = i == 0 ? 0 : s.parts[i - 1].end; s.talk.title = String(decoding: s.words[a..<min(s.parts[i].end, a + 400)], as: UTF8.self) }
    s.talk.title = String(Secrets.redact(s.talk.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")).prefix(120)); return s
  }

  /// OpenCode keeps everything in one SQLite file. It is opened for reading only.
  private final class Base {
    private var db: OpaquePointer?
    init(_ path: String) throws {
      guard FileManager.default.fileExists(atPath: path), let p = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { throw Problem("no file") }
      for how in ["mode=ro", "immutable=1"] { if sqlite3_open_v2("file:\(p)?\(how)", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, sqlite3_exec(db, "select 1 from session limit 1", nil, nil, nil) == SQLITE_OK { sqlite3_busy_timeout(db, 1000); return }; sqlite3_close(db); db = nil }; throw Problem("not readable")
    }
    deinit { sqlite3_close(db) }
    private func rows(_ q: String, _ f: ((Int32) -> String) -> Void) { var s: OpaquePointer?; guard sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK else { return }; defer { sqlite3_finalize(s) }; while sqlite3_step(s) == SQLITE_ROW { f { sqlite3_column_text(s, $0).map { String(cString: $0) } ?? "" } } }
    func talks() -> [Said] {
      var all: [String: Said] = [:]; rows("select id, directory, title, time_updated from session where parent_id is null order by time_updated desc limit 2000") { c in let t = c(2); if Past.Talk.sound(c(0)) { all[c(0)] = Said(talk: Talk(logo: "opencode", id: c(0), folder: c(1), title: t.hasPrefix("New session") ? "" : t, at: (Double(c(3)) ?? 0) / 1000)) } }
      rows("select p.session_id, json_extract(m.data, '$.role'), json_extract(p.data, '$.text') from part p join message m on m.id = p.message_id where json_extract(p.data, '$.type') = 'text' and coalesce(json_extract(p.data, '$.synthetic'), 0) = 0 order by p.time_created, p.id") { c in let i = c(0); if var s = all.removeValue(forKey: i) { Talks.add(c(2), c(1) == "user", &s); all[i] = s } }
      return all.values.filter { !$0.parts.isEmpty }.map(Talks.named)
    }
  }
}
