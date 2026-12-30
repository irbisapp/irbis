import CryptoKit
import Darwin
import Foundation

/// The way in for the Chrome extension. Chrome starts this program for that one extension, which hands each message to the open app through a private socket file.
/// Nothing listens on the network. What arrives is data from a page: Irbis builds the request from the few fields below, so it can name no file and no command.
@MainActor public final class Link {
  nonisolated public static let id = "hdmfnafgmccjnpplhablcoajpfmckgee", name = "dev.rithik.nokto", origin = "chrome-extension://" + id + "/", lasts = 600.0
  struct Element: Decodable { var url: String, selector: String, tag: String?, label: String?, text: String?, html: String?, styles: String?, size: [Double]?, scroll: Double? }
  struct Message: Decodable { var `do`: String, code: String?, token: String?, element: Element?, image: String? }
  struct Answer: Codable { var ok: Bool, text: String? = nil, why: String? = nil, token: String? = nil }

  /// What was pointed at, and its picture as a PNG. Returns why it was not taken, or nil.
  public var take: (Item, Data?) -> String? = { _, _ in "Open a project in Irbis first." }, changed: () -> Void = {}, now: () -> Date = Date.init
  private let dir: String, chrome: String?, program: String, source: String; private var hub: Hub?, open: (code: String, until: Date, tries: Int)?
  /// `chrome` is Chrome's own data folder, nil when Irbis must not touch it. `source` holds the extension inside the app.
  public init(home: String, chrome: String?, program: String, source: String) { dir = home + "/chrome"; self.chrome = chrome; self.program = program; self.source = source }

  private var key: String? { (try? String(contentsOfFile: dir + "/key", encoding: .utf8)).flatMap { $0.count == 64 ? $0 : nil } }
  public var paired: Bool { key != nil }
  /// The code to type, while it still works.
  public var code: String? { open.flatMap { $0.until > now() && $0.tries > 0 ? $0.code : nil } }
  /// Chrome remembers the folder, so one from when the app was called Nokto stays where it is.
  public var extensionFolder: String { let old = dir + "/Nokto for Chrome"; return Disk.exists(old) ? old : dir + "/Irbis for Chrome" }
  private var card: String? { chrome.map { $0 + "/NativeMessagingHosts/\(Self.name).json" } }

  /// At launch. Costs one socket file, and only when Chrome is connected. An app that moved or was updated tells Chrome so.
  public func start() { guard paired else { return }; listen(); try? install() }
  public func stop() { hub?.stop(); hub = nil; try? FileManager.default.removeItem(atPath: dir + "/socket") }
  public func begin() throws {
    guard let chrome, Disk.exists(chrome) else { throw Problem("Open Google Chrome once on this Mac, then try again.") }
    try install(); listen(); guard hub != nil else { throw Problem("macOS did not let Irbis open a private socket.") }
    let l = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789"), c = String((0..<8).map { _ in l.randomElement()! }); open = (c.prefix(4) + "-" + c.suffix(4), now().addingTimeInterval(Self.lasts), 5); changed()
  }
  /// Stops waiting for a code. A browser that is already connected stays so.
  public func cancel() { open = nil; if !paired { stop(); remove() }; changed() }
  public func forget() { try? FileManager.default.removeItem(atPath: dir + "/key"); open = nil; stop(); remove(); changed() }
  private func remove() { if let card { try? FileManager.default.removeItem(atPath: card) } }

  private func install() throws {
    guard let card else { return }; let fm = FileManager.default; try fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); chmod(dir, 0o700)
    // Chrome keeps using this folder, so it lies outside the app, which an update replaces.
    for f in try fm.contentsOfDirectory(atPath: source) { try put(Data(contentsOf: URL(fileURLWithPath: source + "/" + f)), extensionFolder + "/" + f) }
    try put(JSONSerialization.data(withJSONObject: ["name": Self.name, "description": "Irbis", "path": program, "type": "stdio", "allowed_origins": [Self.origin]], options: [.sortedKeys, .withoutEscapingSlashes]), card)
  }
  private func put(_ d: Data, _ f: String) throws { guard FileManager.default.contents(atPath: f) != d else { return }; try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try d.write(to: URL(fileURLWithPath: f), options: .atomic) }
  private func listen() {
    guard hub == nil else { return }; try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    // Its own folder when the path is short enough, because macOS sweeps /tmp every few days.
    hub = Hub(at: dir + "/s", most: 12_000_000) { [weak self] d in (try? JSONEncoder().encode(await self?.answer(d) ?? Answer(ok: false, text: "Irbis is closing.", why: "closed"))) ?? Data() }
    if let h = hub { try? h.path.write(toFile: dir + "/socket", atomically: true, encoding: .utf8) }
  }

  func answer(_ d: Data) -> Answer {
    guard let m = try? JSONDecoder().decode(Message.self, from: d) else { return Answer(ok: false, text: "Irbis did not understand that. Reload the extension in Chrome.") }
    if m.do == "pair" {
      guard let c = code else { return Answer(ok: false, text: "That code no longer works. Press Set up in Irbis for a new one.") }
      let plain = { (s: String) in s.uppercased().filter { $0.isLetter || $0.isNumber } }; guard plain(m.code ?? "") == plain(c) else { open!.tries -= 1; if open!.tries == 0 { changed() }; return Answer(ok: false, text: open!.tries > 0 ? "That is not the code." : "Too many tries. Press Set up in Irbis for a new code.") }
      let t = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }; do { try Self.hash(t).write(toFile: dir + "/key", atomically: true, encoding: .utf8); chmod(dir + "/key", 0o600) } catch { return Answer(ok: false, text: "Irbis could not save that.") }
      open = nil; changed(); return Answer(ok: true, token: t)
    }
    guard let k = key, Self.hash(m.token ?? "") == k else { return Answer(ok: false, text: "Chrome is not connected to Irbis any more.", why: "pair") }
    if m.do == "hello" { return Answer(ok: true) }
    guard m.do == "send", let e = m.element, let i = Self.item(e) else { return Answer(ok: false, text: "Irbis cannot use that.") }
    let p = m.image.flatMap { Data(base64Encoded: $0) }.flatMap { $0.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? $0 : nil }; if let no = take(i, p) { return Answer(ok: false, text: no) }; return Answer(ok: true)
  }
  nonisolated private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
  /// The same request the Irbis browser makes, from cut and checked words.
  nonisolated static func item(_ e: Element) -> Item? {
    guard e.url.count <= 4000, var c = URLComponents(string: e.url), ["http", "https"].contains(c.scheme?.lowercased() ?? ""), c.host?.isEmpty == false, !e.selector.isEmpty, e.selector.count <= 2000 else { return nil }; c.user = nil; c.password = nil; guard let u = c.url else { return nil }
    let flat = { (s: String, n: Int) in String(s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ").prefix(n)) }, tag = flat(e.tag ?? "", 30), l = flat(e.label ?? "", 60)
    var i = Item(kind: .element, label: "<\(tag)>" + (l.isEmpty ? "" : " " + l) + " on " + Address.short(u), text: String((e.text ?? "").prefix(2000))); i.url = u.absoluteString; i.selector = e.selector; i.html = e.html.map { String($0.prefix(1500)) }; i.styles = e.styles.map { String($0.prefix(1500)) }
    let whole = { (d: Double, a: Double, b: Double) in Int(min(b, max(a, d.isFinite ? d : a))) }; if let s = e.size, s.count == 2 { i.size = s.map { whole($0, 200, 5000) } }; i.scroll = e.scroll.map { whole($0, 0, 1_000_000) }; return i
  }

  /// The program Chrome starts: one message in, one answer out, each with its length in front.
  nonisolated public static func host(home: String, app: String?) -> Int32 {
    func read(_ n: Int) -> Data? { var d = Data(count: n), at = 0; while at < n { let r = d.withUnsafeMutableBytes { Darwin.read(0, $0.baseAddress! + at, n - at) }; if r < 0, errno == EINTR { continue }; guard r > 0 else { return nil }; at += r }; return d }
    func say(_ d: Data) { var n = UInt32(d.count); FileHandle.standardOutput.write(Data(bytes: &n, count: 4) + d) }
    guard let h = read(4) else { return 0 }; let n = Int(h.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }); guard n > 0, n < 12_000_000, let m = read(n), let o = try? JSONSerialization.jsonObject(with: m), let one = try? JSONSerialization.data(withJSONObject: o) else { return 1 }
    guard let p = try? String(contentsOfFile: home + "/chrome/socket", encoding: .utf8), let a = Hub.send(one, to: p), let r = try? JSONDecoder().decode(Answer.self, from: a) else { say(Data(#"{"ok":false,"why":"closed","text":"Irbis is not open."}"#.utf8)); return 0 }
    say(a); // Chrome is in front, so macOS lets this open bring Irbis forward where Irbis itself may not.
    if r.ok, let app, (o as? [String: Any])?["do"] as? String == "send" { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = [app]; try? p.run(); p.waitUntilExit() }; return 0
  }
}
