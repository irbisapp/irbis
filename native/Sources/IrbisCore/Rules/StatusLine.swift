import Foundation

/// Claude Code hands its status line the two plan limits. With your OK, Irbis puts one small step in front of the status line you have:
/// it saves those limits and nothing else, then runs yours with the same input. Only the `command` text in Claude Code's settings changes.
public struct StatusLine {
  public struct Refused: Error, CustomStringConvertible { public var description: String }
  let settings: String, folder: String
  public init(claude: String, data: String) { settings = claude + "/settings.json"; folder = data + "/status" }
  /// What the step saves. Watched by `Watch`.
  public var limits: String { folder + "/limits.json" }
  private var step: String { folder + "/status-line.sh" }; private var note: String { folder + "/before.json" }
  private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
  private var command: String { Self.quote(step) }

  private func read() throws -> (text: [UInt8], all: [String: Any]) {
    guard let d = FileManager.default.contents(atPath: settings) else {
      guard !FileManager.default.fileExists(atPath: settings), FileManager.default.fileExists(atPath: (settings as NSString).deletingLastPathComponent) else { throw Refused(description: "Claude Code's settings could not be read.") }; return (Array("{\n}\n".utf8), [:]) }
    guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Refused(description: "Claude Code's settings file is not valid JSON, so Irbis left it alone.") }; return (Array(d), o)
  }
  public var on: Bool { ((try? read().all["statusLine"]) as? [String: Any])?["command"] as? String == command }

  public func connect() throws {
    let (text, all) = try read(); if on { return }; var want = all, new = text, before: String?
    if let v = all["statusLine"] {
      guard var o = v as? [String: Any], o["type"] as? String == "command", let c = o["command"] as? String, let s = Self.member("statusLine", text, Self.start(text)), let m = Self.member("command", text, s.value.lowerBound) else { throw Refused(description: "Your status line is set up in a way Irbis does not know, so it was left alone.") }
      before = c; new.replaceSubrange(m.value, with: Self.string(command)); o["command"] = command; want["statusLine"] = o
    } else {
      new.insert(contentsOf: Array("\n  \"statusLine\": { \"type\": \"command\", \"command\": ".utf8) + Self.string(command) + Array((all.isEmpty ? " }" : " },").utf8), at: Self.start(text) + 1); want["statusLine"] = ["type": "command", "command": command]
    }
    let fm = FileManager.default; try fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try JSONSerialization.data(withJSONObject: before.map { ["command": $0] } ?? [:]).write(to: URL(fileURLWithPath: note), options: .atomic)
    try Self.script(before).write(toFile: step, atomically: true, encoding: .utf8); try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: step); try save(new, want)
  }
  /// The data folder got a new name, so Claude Code is told where the step is now. Anything else in there stays as it is.
  public func follow(_ data: String) throws {
    let was = Self.quote(data + "/status/status-line.sh"); guard Disk.exists(step), let (text, all) = try? read(), var o = all["statusLine"] as? [String: Any], o["command"] as? String == was, let s = Self.member("statusLine", text, Self.start(text)), let m = Self.member("command", text, s.value.lowerBound) else { return }
    var want = all, new = text; new.replaceSubrange(m.value, with: Self.string(command)); o["command"] = command; want["statusLine"] = o; try save(new, want)
  }
  func mentions(_ s: String) -> Bool { FileManager.default.contents(atPath: settings).map { String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/").contains(s) } ?? false }
  /// Puts back the status line you had. One you set up since then is yours and stays.
  public func disconnect() throws {
    guard on else { return }; let (text, all) = try read(); var want = all, new = text; guard let s = Self.member("statusLine", text, Self.start(text)), let b = FileManager.default.contents(atPath: note).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { throw Refused(description: "Irbis could not find the status line you had before.") }
    if let c = b["command"] as? String, var o = all["statusLine"] as? [String: Any], let m = Self.member("command", text, s.value.lowerBound) { new.replaceSubrange(m.value, with: Self.string(c)); o["command"] = c; want["statusLine"] = o } else {
      var a = s.key, z = s.value.upperBound; let next = Self.space(text, z); if text[next] == 44 { z = next + 1 } else { while a > 0, text[a - 1] <= 32 { a -= 1 }; if text[a - 1] == 44 { a -= 1 } else { a = s.key } }
      while a > 0, text[a - 1] <= 32 { a -= 1 }; new.removeSubrange(a..<z); want["statusLine"] = nil }
    try save(new, want)
  }
  /// The new text must mean exactly the old settings plus the one change. Anything else is not written.
  private func save(_ t: [UInt8], _ want: [String: Any]) throws {
    let d = Data(t); guard let o = try? JSONSerialization.jsonObject(with: d) as? NSDictionary, o.isEqual(to: want) else { throw Refused(description: "Claude Code's settings have a form Irbis cannot change safely, so they were left alone.") }
    let real = URL(fileURLWithPath: settings).resolvingSymlinksInPath(), mode = (try? FileManager.default.attributesOfItem(atPath: real.path))?[.posixPermissions]
    try d.write(to: real, options: .atomic); if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: real.path) }
  }
  /// Your own line runs in place of the step, so its output, its errors and a cancel all work as before, also when Irbis is closed.
  static func script(_ before: String?) -> String {
    #"""
    #!/bin/sh
    # Made by Irbis. Saves Claude's 5 hour and weekly limits for the usage meter, nothing else, then runs your own status line.
    # To undo: Disconnect in Irbis's usage panel.
    in=$(cat); f="${0%/*}/limits.json"
    l=$(printf '%s' "$in" | tr -d '\n' | sed -n 's/.*"rate_limits"[[:space:]]*:[[:space:]]*\({[^{}]*\({[^{}]*}[^{}]*\)*}\).*/\1/p')
    [ -n "$l" ] && printf '%s' "$l" > "$f.$$" && mv -f "$f.$$" "$f"

    """# + (before.map { "exec /bin/sh -c \(quote($0)) <<IRBIS_INPUT\n$in\nIRBIS_INPUT\n" } ?? "exit 0\n")
  }

  // ---- a small JSON reader, so the rest of the file keeps its order and spacing ----

  private static func string(_ s: String) -> [UInt8] { Array((try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data()) }
  private static func space(_ t: [UInt8], _ i: Int) -> Int { var i = i; while i < t.count, t[i] <= 32 { i += 1 }; return min(i, t.count - 1) }
  private static func start(_ t: [UInt8]) -> Int { t.firstIndex(of: 123) ?? 0 }
  private static func end(_ t: [UInt8], _ from: Int) -> Int {
    var i = from, depth = 0, inside = false
    while i < t.count { let c = t[i]
      if inside { if c == 92 { i += 1 } else if c == 34 { inside = false; if depth == 0 { return i + 1 } } } else if c == 34 { inside = true } else if c == 123 || c == 91 { depth += 1 } else if c == 125 || c == 93 { if depth == 0 { return i }; depth -= 1; if depth == 0 { return i + 1 } } else if depth == 0, c == 44 || c <= 32 { return i }
      i += 1 }
    return t.count
  }
  private static func member(_ name: String, _ t: [UInt8], _ object: Int) -> (key: Int, value: Range<Int>)? {
    guard t.indices.contains(object), t[object] == 123 else { return nil }; var i = space(t, object + 1)
    while i < t.count, t[i] == 34 {
      let k = end(t, i), colon = space(t, k); guard t[colon] == 58 else { return nil }; let v = space(t, colon + 1), z = end(t, v)
      if (try? JSONSerialization.jsonObject(with: Data(t[i..<k]), options: .fragmentsAllowed)) as? String == name { return (i, v..<z) }
      let c = space(t, z); guard t[c] == 44 else { return nil }; i = space(t, c + 1) }
    return nil
  }
}

/// Tells when the step has saved new limits. The system wakes Irbis up, nothing is polled.
public final class Watch {
  private let source: DispatchSourceFileSystemObject; private var last: Date?
  public init?(_ file: String, _ found: @escaping (Data, Double) -> Void) {
    let dir = (file as NSString).deletingLastPathComponent; try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); let fd = open(dir, O_EVTONLY | O_CLOEXEC); guard fd >= 0 else { return nil }
    source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main); source.setCancelHandler { close(fd) }
    let look = { [weak self] in guard let self, let at = (try? FileManager.default.attributesOfItem(atPath: file))?[.modificationDate] as? Date, at != last, let d = FileManager.default.contents(atPath: file), d.count < 10_000 else { return }; last = at; found(d, at.timeIntervalSince1970) }
    source.setEventHandler(handler: look); source.resume(); DispatchQueue.main.async(execute: look)
  }
  deinit { source.cancel() }
}
