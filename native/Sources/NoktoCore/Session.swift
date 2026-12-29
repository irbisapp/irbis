import Foundation
import GhosttyVt

@inline(__always) func check(_ r: GhosttyResult, _ what: StaticString = #function) { assert(r == GHOSTTY_SUCCESS || r == GHOSTTY_NO_VALUE, "\(what) \(r)") }
public struct RGB: Equatable { public var r, g, b: UInt8; public init(_ hex: UInt32) { r = UInt8(hex >> 16 & 255); g = UInt8(hex >> 8 & 255); b = UInt8(hex & 255) }; init(_ c: GhosttyColorRgb) { r = c.r; g = c.g; b = c.b }; var c: GhosttyColorRgb { GhosttyColorRgb(r: r, g: g, b: b) } }

/// One drawn cell. Colors are already resolved, reverse video and selection are not.
public struct Cell {
  public var code: UInt32 = 0
  /// Set only when the cell holds more than one code point, such as a joined emoji.
  public var cluster: String?
  public var fg: RGB?, bg: RGB?
  public var flags: UInt16 = 0
  public var wide = false
  public var bold: Bool { flags & 1 != 0 }; public var italic: Bool { flags & 2 != 0 }; public var faint: Bool { flags & 4 != 0 }; public var inverse: Bool { flags & 16 != 0 }
  public var hidden: Bool { flags & 32 != 0 }; public var strike: Bool { flags & 64 != 0 }; public var overline: Bool { flags & 128 != 0 }; public var underline: UInt16 { flags >> 8 & 7 }
}
public struct Cursor: Equatable { public var x = 0, y = 0, shown = false, wide = false, style = 1, blinking = false } // 0 bar, 1 block, 2 underline, 3 hollow
public struct Frame { public var cols = 0, rows = 0, full = false, changed = false, cursor = Cursor(), background = RGB(0), foreground = RGB(0), cursorColor: RGB?; public init() {} }
public struct Theme { public var background = RGB(0x000000), foreground = RGB(0xF5F5F5), cursor = RGB(0xF5F5F5), ansi: [RGB]; public init(ansi: [UInt32]) { self.ansi = ansi.map(RGB.init) }
  public static let nokto = Theme(ansi: [0x1F1F1F, 0xFF6B5E, 0x7BD88F, 0xF2C94C, 0x5B9DFF, 0xC792EA, 0x6FD3E0, 0xD4D4D4, 0x949494, 0xFF6B5E, 0x7BD88F, 0xF2C94C, 0x5B9DFF, 0xC792EA, 0x6FD3E0, 0xFFFFFF])
  /// Text colors only. The background stays the see-through window.
  public static let all: [(name: String, theme: Theme)] = [
    ("Nokto", nokto),
    ("Dracula", Theme(ansi: [0x21222C, 0xFF5555, 0x50FA7B, 0xF1FA8C, 0xBD93F9, 0xFF79C6, 0x8BE9FD, 0xF8F8F2, 0x6272A4, 0xFF6E6E, 0x69FF94, 0xFFFFA5, 0xD6ACFF, 0xFF92DF, 0xA4FFFF, 0xFFFFFF], text: 0xF8F8F2)),
    ("Nord", Theme(ansi: [0x3B4252, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x88C0D0, 0xE5E9F0, 0x616E88, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x8FBCBB, 0xECEFF4], text: 0xD8DEE9)),
    ("Gruvbox", Theme(ansi: [0x282828, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xA89984, 0x928374, 0xFB4934, 0xB8BB26, 0xFABD2F, 0x83A598, 0xD3869B, 0x8EC07C, 0xEBDBB2], text: 0xEBDBB2)),
    ("Solarized", Theme(ansi: [0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5, 0x586E75, 0xCB4B16, 0x859900, 0xB58900, 0x268BD2, 0x6C71C4, 0x2AA198, 0xFDF6E3], text: 0x93A1A1)),
    ("One Dark", Theme(ansi: [0x282C34, 0xE06C75, 0x98C379, 0xE5C07B, 0x61AFEF, 0xC678DD, 0x56B6C2, 0xABB2BF, 0x5C6370, 0xE06C75, 0x98C379, 0xE5C07B, 0x61AFEF, 0xC678DD, 0x56B6C2, 0xFFFFFF], text: 0xABB2BF)),
    ("Catppuccin", Theme(ansi: [0x45475A, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xBAC2DE, 0x6C7086, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xA6ADC8], text: 0xCDD6F4)),
    ("Tokyo Night", Theme(ansi: [0x15161E, 0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF, 0xA9B1D6, 0x565F89, 0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF, 0xC0CAF5], text: 0xC0CAF5)),
  ]
  public static func named(_ n: String) -> Theme { all.first { $0.name == n }?.theme ?? own.first { $0.name == n && $0.sound }?.theme(light: false) ?? nokto }
  init(ansi: [UInt32], text: UInt32) { self.init(ansi: ansi); foreground = RGB(text); cursor = RGB(text) }
}
public struct Mods: OptionSet { public let rawValue: UInt16; public init(rawValue: UInt16) { self.rawValue = rawValue }; public static let shift = Mods(rawValue: 1), ctrl = Mods(rawValue: 2), alt = Mods(rawValue: 4), cmd = Mods(rawValue: 8), caps = Mods(rawValue: 16) }

/// A shell and its screen. Output is parsed off the main thread. `changed` may be called on any thread.
public final class Session {
  private let lock = NSLock()
  private var t: GhosttyTerminal!, rs: GhosttyRenderState!, rows: GhosttyRenderStateRowIterator!, cells: GhosttyRenderStateRowCells!, keys: GhosttyKeyEncoder!, keyEvent: GhosttyKeyEvent!, mouse: GhosttyMouseEncoder!, mouseEvent: GhosttyMouseEvent!
  private var pty: Pty?, anchor: GhosttyTrackedGridRef?, held = false
  public private(set) var cols: UInt16, rowCount: UInt16
  public var changed: (() -> Void)?, titleChanged: ((String) -> Void)?, ended: ((Int32) -> Void)?, copyRequested: ((String) -> Void)?
  public private(set) var bytesRead = 0
  // Commands and folders, as told by the shell. See Blocks.swift.
  private var carry = Data(), typed = "", blocks: [Block] = [], folder: String?
  /// On the main thread, after a command starts or ends or the folder changes.
  public var shellChanged: (() -> Void)?, commandStarted: ((String, String?, Double) -> Void)?, commandEnded: ((Int32) -> Void)?

  public init(cols: UInt16, rows n: UInt16, theme: Theme = .nokto, scrollbackBytes: Int = 10_000_000) {
    self.cols = cols; rowCount = n
    check(ghostty_terminal_new(nil, &t, cols, n)); check(ghostty_render_state_new(nil, &rs)); check(ghostty_render_state_row_iterator_new(nil, &rows)); check(ghostty_render_state_row_cells_new(nil, &cells))
    check(ghostty_key_encoder_new(nil, &keys)); check(ghostty_key_event_new(nil, &keyEvent)); check(ghostty_mouse_encoder_new(nil, &mouse)); check(ghostty_mouse_event_new(nil, &mouseEvent))
    paint(theme, scrollbackBytes)
    // Joined emoji, such as a family, take one place on screen.
    var joined = GhosttyTerminalModeConfig(mode: ghostty_mode_new(2027, false), value: true); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &joined))
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque()))
    // The terminal answers questions from programs, such as "where is the cursor".
    let reply: GhosttyTerminalWritePtyFn = { _, me, d, n in if let me, let d { Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().answer(Data(bytes: d, count: n)) } }
    let hold: GhosttyTerminalRenderHoldFn = { _, me, on in if let me { Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().held = on } }
    let title: GhosttyTerminalTitleChangedFn = { t, me in
      guard let me else { return }; let s = Unmanaged<Session>.fromOpaque(me).takeUnretainedValue(); var g = GhosttyString(); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_TITLE, &g))
      let v = g.ptr.map { String(decoding: UnsafeBufferPointer(start: $0, count: g.len), as: UTF8.self) } ?? ""; s.title = v; DispatchQueue.main.async { s.titleChanged?(v) }
    }
    // A program asks if the terminal is light or dark. One that wants to hear of a change is told in `apply`.
    let scheme: GhosttyTerminalColorSchemeFn = { _, me, out in guard let me, let out else { return false }; out.pointee = Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().light ? GHOSTTY_COLOR_SCHEME_LIGHT : GHOSTTY_COLOR_SCHEME_DARK; return true }
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, unsafeBitCast(scheme, to: UnsafeRawPointer.self)))
    let ring: GhosttyTerminalBellFn = { _, me in if let me { Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().ring() } }
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(ring, to: UnsafeRawPointer.self)))
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(reply, to: UnsafeRawPointer.self))); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(hold, to: UnsafeRawPointer.self))); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, unsafeBitCast(title, to: UnsafeRawPointer.self)))
  }
  deinit { pty?.hangUp(); if let search { ghostty_search_free(search) }; blocks.forEach(drop); if let anchor { ghostty_tracked_grid_ref_free(anchor) }; ghostty_mouse_event_free(mouseEvent); ghostty_mouse_encoder_free(mouse); ghostty_key_event_free(keyEvent); ghostty_key_encoder_free(keys); ghostty_render_state_row_cells_free(cells); ghostty_render_state_row_iterator_free(rows); ghostty_render_state_free(rs); ghostty_terminal_free(t) }
  private func paint(_ theme: Theme, _ bytes: Int) {
    var fg = theme.foreground.c, bg = theme.background.c, cur = theme.cursor.c, max = bytes
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &fg)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &bg)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cur)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &max))
    var pal = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256); pal.withUnsafeMutableBytes { check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_COLOR_PALETTE_DEFAULT, $0.baseAddress!)) }
    for (i, c) in theme.ansi.enumerated() { pal[i] = c.c }; pal.withUnsafeBytes { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, $0.baseAddress!)) }
  }
  private var shape = "", light = false
  /// Your settings, also for a terminal that is already open. A program that chose its own cursor keeps it.
  public func apply(_ s: Settings) {
    locked {
      paint(Theme.named(s.colors, light: s.light), s.scrollbackBytes); if s.light != light { light = s.light; if modeNow(2031) { pty?.write(Data("\u{1b}[?997;\(light ? 2 : 1)n".utf8)) } }; optionIsAlt = s.optionKey != "Characters"; let k = "\(s.cursor) \(s.blink)"; guard k != shape else { return }; shape = k
      var style = s.cursor == "Bar" ? GHOSTTY_CURSOR_STYLE_BAR : s.cursor == "Underline" ? GHOSTTY_CURSOR_STYLE_UNDERLINE : GHOSTTY_CURSOR_STYLE_BLOCK, blink = s.blink
      check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_STYLE, &style)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_BLINK, &blink))
      var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)); if screen == GHOSTTY_TERMINAL_SCREEN_PRIMARY { let b = Array("\u{1b}[0 q".utf8); b.withUnsafeBytes { ghostty_terminal_vt_write(t, $0.baseAddress!.assumingMemoryBound(to: UInt8.self), b.count) } }
    }
    changed?()
  }
  private var optionIsAlt = true, rang = 0.0
  /// The bell, at most twice a second. On the main thread.
  public var bell: (() -> Void)?
  private func ring() { let n = Date().timeIntervalSince1970; guard n - rang > 0.5 else { return }; rang = n; DispatchQueue.main.async { [weak self] in self?.bell?() } }
  private func locked<R>(_ f: () throws -> R) rethrows -> R { lock.lock(); defer { lock.unlock() }; return try f() }

  public func start(shell: String, words: [String]? = nil, cwd: String, env: [String: String]) throws {
    pty = try Pty(shell: shell, words: words, cwd: cwd, env: env, cols: cols, rows: rowCount, data: { [weak self] b in self?.feed(b) }, exit: { [weak self] c in DispatchQueue.main.async { self?.ended?(c) } })
  }
  public func hangUp() { pty?.hangUp() }

  // ---- on a server, see Far ----

  /// How the connection stands. Nil for a terminal on this Mac.
  public var far: Far? { locked { away } }; private var away: Far?, mute = false
  /// Starts the program that holds the connection. `folder` is one on the server.
  public func start(link: String, server: String, id: String, folder: String?, env: [String: String]) throws {
    let k = (0..<4).map { _ in String(UInt32.random(in: 0...UInt32.max), radix: 36) }.joined(); locked { away = Far() }; pass = ["NOKTO_LINK_KEY": k]
    try start(shell: link, words: ["nokto-keep", "link", server, id] + (folder.map { [$0] } ?? []), cwd: NSHomeDirectory(), env: env.merging(pass) { $1 })
  }
  /// Lets go of a terminal on a server. With `end` it is closed there too, otherwise it goes on.
  public func leave(end: Bool) { pty?.signal(end ? SIGUSR1 : SIGTERM) }

  // ---- going on without Nokto, see Keeper ----

  /// What is known about a terminal besides its screen.
  public struct Trail: Codable, Equatable { public var pid: Int32, born: Double, cols: UInt16, rows: UInt16, folder: String?, title: String, ready: Bool, started: Int, command: String?, from: String?, at: Double?, exit: Int32?, /// What the terminal has in its environment, so that agents in it can still reach Nokto.
    pass: [String: String] = [:], /// Written while Nokto was open, so it is a moment old.
    rough: Bool? = nil, far: Far? = nil }
  public private(set) var title = ""; /// Goes along with the terminal.
  public var pass: [String: String] = [:]
  public var terminal: Int32? { pty.flatMap { $0.pid > 0 ? $0.master : nil } }
  private func trail() -> Trail { let b = blocks.last, p = pty?.pid ?? 0; return Trail(pid: p, born: Pty.born(p) ?? 0, cols: cols, rows: rowCount, folder: folder, title: title, ready: ready, started: started, command: b?.command, from: b?.cwd, at: b?.at, exit: b?.exit, pass: pass, far: away) }
  /// For after a crash: how things are now, with the screen and a few hundred lines above it.
  public func note() -> Data { locked { var t = trail(); t.rough = true; return Self.packed(t, modeNow(1049) || modeNow(1047) || modeNow(47) ? Data("\u{1b}[?1049h\u{1b}[H".utf8) + picture() : picture(above: 300)) } }
  /// The same with everything on the screen and above it. Stops reading, so nothing the programs print from now on is lost: the next one gets it.
  public func pack(most: Int = 8 << 20) -> Data {
    let t: Trail = locked { trail() }; pty?.release(); return locked {
      let deep = modeNow(1049) || modeNow(1047) || modeNow(47), top = deep ? picture() : nil; if deep { write("\u{1b}[?1049l") }; var d = picture()
      if d.count > most { let i = d[(d.count - most)...].firstIndex(of: 10) ?? d.count - 1; d = d.subdata(in: (i + 1)..<d.count) }; if let top { d += Data("\u{1b}[?1049h\u{1b}[H".utf8) + top }; return Self.packed(t, d) }
  }
  /// While old output is drawn again, nobody waits for these answers.
  private func answer(_ d: Data) { if !mute { pty?.write(d) } }
  /// The size and the rest of a terminal that was kept.
  public static func trail(_ k: Keeper.Kept) -> Trail? { opened(k.note)?.0 }
  /// Goes on with a terminal that was kept: its screen, what was printed since, and its programs. This session has the size from its trail.
  public func resume(_ k: Keeper.Kept) {
    guard let (was, d) = Self.opened(k.note) else { if k.terminal >= 0 { close(k.terminal) }; return DispatchQueue.main.async { [weak self] in self?.ended?(0) } }
    // Nobody waits for the answers to old questions anymore, so nothing is written back while this is drawn.
    locked {
      away = was.far; folder = was.folder; ready = was.ready; started = was.started; title = was.title; if let c = was.command { let b = Block(c, was.from, was.at); b.exit = was.exit; if was.exit != nil { b.end = nil }; blocks = [b] }
      d.withUnsafeBytes { take($0) }; if k.lost { write("\u{18}\u{1b}[0m\r\n\u{1b}[2mA part of what was printed while Nokto was closed is missing here.\u{1b}[0m\r\n") }; k.printed.withUnsafeBytes { take($0) }
    }
    pass = was.pass; DispatchQueue.main.async { [weak self] in guard let self else { return }; titleChanged?(title); shellChanged?() }
    guard k.terminal >= 0, !k.ended, let b = Pty.born(was.pid), abs(b - was.born) < 0.01 else { if k.terminal >= 0 { close(k.terminal) }; return DispatchQueue.main.async { [weak self] in self?.ended?(0) } }
    let p = Pty(kept: k.terminal, shell: was.pid, data: { [weak self] b in self?.feed(b) }, exit: { [weak self] c in DispatchQueue.main.async { self?.ended?(c) } }); pty = p
    // After a crash, or with a hole in the middle, the programs are asked to draw again: they do that when their size changes.
    // Both changes at once would look like none to them.
    if was.rough == true || k.lost { p.resize(cols: cols, rows: max(1, rowCount - 1), width: 0, height: 0); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in guard let self else { return }; p.resize(cols: cols, rows: rowCount, width: 0, height: 0) } }
  }
  private static func packed(_ t: Trail, _ d: Data) -> Data { let j = (try? JSONEncoder().encode(t)) ?? Data(); return withUnsafeBytes(of: UInt32(j.count).littleEndian) { Data($0) } + j + d }
  public static func opened(_ d: Data) -> (Trail, Data)? { guard d.count >= 4 else { return nil }; let d = Data(d), n = Int(d.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }); guard d.count >= 4 + n, let t = try? JSONDecoder().decode(Trail.self, from: d.subdata(in: 4..<(4 + n))) else { return nil }; return (t, d.subdata(in: (4 + n)..<d.count)) }
  private func write(_ s: String) { let b = Array(s.utf8); b.withUnsafeBytes { write($0, 0..<b.count) } }
  /// The screen as text that draws it again in another terminal of the same size. Without the colors, which are yours to change, and the folder, which the trail has.
  private func picture(above: Int? = nil) -> Data {
    var f: GhosttyFormatter?; guard ghostty_formatter_terminal_new(nil, &f, t) == GHOSTTY_SUCCESS, let f else { return Data() }; defer { ghostty_formatter_free(f) }
    var vt = GHOSTTY_FORMATTER_FORMAT_VT, yes = true, no = false, all = GhosttyFormatterExtras(GHOSTTY_FORMATTER_EXTRAS_ALL) & ~GhosttyFormatterExtras(GHOSTTY_FORMATTER_EXTRA_PALETTE | GHOSTTY_FORMATTER_EXTRA_PWD); ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_EMIT, &vt); ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_UNWRAP, &yes); ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_TRIM, &no); ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_EXTRAS, &all)
    if let above {
      var s = GhosttySelection(), y = GhosttyPointCoordinate(), p = GhosttyPoint(); p.tag = GHOSTTY_POINT_TAG_SCREEN
      guard ghostty_terminal_grid_ref(t, point(0, 0, GHOSTTY_POINT_TAG_ACTIVE), &s.start) == GHOSTTY_SUCCESS, ghostty_terminal_point_from_grid_ref(t, &s.start, GHOSTTY_POINT_TAG_SCREEN, &y) == GHOSTTY_SUCCESS else { return Data() }
      p.value.coordinate = GhosttyPointCoordinate(x: 0, y: y.y > UInt32(above) ? y.y - UInt32(above) : 0); guard ghostty_terminal_grid_ref(t, p, &s.start) == GHOSTTY_SUCCESS, ghostty_terminal_grid_ref(t, point(Int(cols) - 1, Int(rowCount) - 1, GHOSTTY_POINT_TAG_ACTIVE), &s.end) == GHOSTTY_SUCCESS else { return Data() }
      ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_SELECTION, &s)
    }
    var p: UnsafeMutablePointer<UInt8>?, n = 0; guard ghostty_formatter_format_alloc(f, nil, &p, &n) == GHOSTTY_SUCCESS else { return Data() }; defer { ghostty_free(nil, p, n) }; return p.map { Data(bytes: $0, count: n) } ?? Data()
  }
  public var front: pid_t { pty?.front ?? 0 }; public var heard: Int { locked { bytesRead } }
  public func feed(_ b: UnsafeRawBufferPointer) { let quiet: Bool = locked { bytesRead += b.count; take(b); return held }; if !quiet { changed?() } }
  public func feed(_ s: String) { var s = s; s.withUTF8 { feed(UnsafeRawBufferPointer($0)) } }

  // ---- commands ----

  final class Block { var start: GhosttyTrackedGridRef?, end: GhosttyTrackedGridRef?, command: String, cwd: String?, exit: Int32?; let at: Double; init(_ c: String, _ d: String?, _ t: Double? = nil) { command = c; cwd = d; at = t ?? Date().timeIntervalSince1970 } }
  private func drop(_ b: Block) { if let r = b.start { ghostty_tracked_grid_ref_free(r) }; if let r = b.end { ghostty_tracked_grid_ref_free(r) } }
  private func write(_ b: UnsafeRawBufferPointer, _ r: Range<Int>) { if !r.isEmpty { ghostty_terminal_vt_write(t, b.baseAddress!.assumingMemoryBound(to: UInt8.self) + r.lowerBound, r.count) } }
  /// Passes output on, and stops at each mark from the shell to note where the cursor is.
  private func take(_ b: UnsafeRawBufferPointer) {
    if !carry.isEmpty { let d = carry + Data(b); carry = Data(); d.withUnsafeBytes { scan($0) } } else { scan(b) }
  }
  private static let ours = ["133;", "633;", "7;"].map { Array($0.utf8) }
  private func scan(_ b: UnsafeRawBufferPointer) {
    guard let base = b.baseAddress else { return }; let n = b.count; var from = 0, at = 0; let esc: [UInt8] = [27, 93]
    func hold(_ i: Int) { write(b, from..<i); carry = Data(b[i..<n]) }
    while at < n {
      guard let p = memmem(base + at, n - at, esc, 2) else { return b[n - 1] == 27 ? hold(n - 1) : write(b, from..<n) }
      let i = UnsafeRawPointer(p) - base, head = b[min(n, i + 2)..<min(n, i + 6)]
      guard Self.ours.contains(where: { o in zip(o, head).allSatisfy { $0 == $1 } }) else { at = i + 2; continue }; var e = i + 2; while e < n, b[e] != 7, !(b[e] == 27 && e + 1 < n && b[e + 1] == 92) { e += 1 }
      if e >= n { if n - i > 131_072 { at = i + 2; continue }; return hold(i) } // the rest is still on its way
      let stop = e + (b[e] == 7 ? 1 : 2), text = String(decoding: b[(i + 2)..<e], as: UTF8.self); write(b, from..<stop); from = stop; at = stop; mark(text)
    }
    write(b, from..<n)
  }
  private func here() -> GhosttyTrackedGridRef? {
    var x: UInt16 = 0, y: UInt16 = 0, r: GhosttyTrackedGridRef?; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)); _ = ghostty_terminal_grid_ref_track(t, point(0, Int(y), GHOSTTY_POINT_TAG_ACTIVE), &r); return r
  }
  private static let hex = Rx(#"\\x([0-9a-f]{2})"#)
  private func mark(_ m: String) {
    // Only the program that holds the connection knows the key, so nothing printed on a server can pretend to be it.
    if m.hasPrefix("633;N;") { guard away != nil, let k = pass["NOKTO_LINK_KEY"], m.dropFirst(6).hasPrefix(k + ";") else { return }; let r = m.dropFirst(7 + k.count); if r == "old;1" { mute = true } else if r == "old;0" { mute = false } else if away!.hear(r) { if !away!.folder.isEmpty { folder = away!.folder }; DispatchQueue.main.async { [weak self] in self?.shellChanged?() } }; return }
    if m.hasPrefix("633;F;") { unsure = true } else if m.hasPrefix("633;E;") { unsure = false }
    if m.hasPrefix("633;E;") || m.hasPrefix("633;F;") { typed = String(m.dropFirst(6)); for x in Self.hex.all(typed) { typed = typed.replacingOccurrences(of: x[0]!, with: String(UnicodeScalar(UInt8(x[1]!, radix: 16)!))) }; typed = typed.replacingOccurrences(of: "\\\\", with: "\\"); return }
    if m.hasPrefix("7;file://") { let r = m.dropFirst(9); if let i = r.firstIndex(of: "/") { let p = String(r[i...]); folder = p.removingPercentEncoding ?? p } }
    else if m.hasPrefix("133;A") { ready = true; return }
    else if m == "133;C" { started += 1; let b = Block(typed, folder); b.start = here(); if unsure { unsure = false; if let y = row(b.start) { let l = text(y - 8, y).text.last ?? ""; if !l.hasSuffix(" " + typed) || l.hasSuffix("  " + typed) { b.command = "" } } else { b.command = "" } }; blocks.append(b); typed = ""; DispatchQueue.main.async { [weak self] in self?.commandStarted?(b.command, b.cwd, b.at) } }
    else if m.hasPrefix("133;D"), let b = blocks.last, b.end == nil { b.end = here(); let c = Int32(m.dropFirst(6)) ?? 0; b.exit = c; DispatchQueue.main.async { [weak self] in self?.commandEnded?(c) } } else { return }
    // `clear` or very long output can remove a start. The end still matters, and so does a command that is running.
    let last = blocks.last; blocks = blocks.filter { b in let keep = row(b.start) != nil || (b.end != nil ? row(b.end) != nil : b === last); if !keep { drop(b) }; return keep }; while blocks.count > 300 { drop(blocks.removeFirst()) }
    DispatchQueue.main.async { [weak self] in self?.shellChanged?() }
  }
  private func row(_ r: GhosttyTrackedGridRef?) -> Int? { guard let r else { return nil }; var c = GhosttyPointCoordinate(); return ghostty_tracked_grid_ref_point(r, GHOSTTY_POINT_TAG_SCREEN, &c) == GHOSTTY_SUCCESS ? Int(c.y) : nil }
  /// The shell showed its first prompt, and how many commands it has started since.
  private var ready = false, started = 0, /// The shell could not say for sure that this is what you typed.
    unsure = false; public var prompted: Bool { locked { ready } }; public var commands: Int { locked { started } }
  /// Nothing runs: the shell itself has the terminal. A shell without Nokto's marks tells less, so there only that counts.
  /// What runs here now, in a word or two. Nil at a prompt. A shell without Nokto's marks does not tell, so there the program itself is looked at.
  public var runs: String? {
    if let f = far { return f.program }; if let c = lastCommand, c.exit == nil { return c.command }; guard let p = pty, p.pid > 0 else { return nil }; let f = p.front; guard f > 0, f != p.pid else { return nil }
    return Guest.args(f).first.map { ($0 as NSString).lastPathComponent } ?? "A program"
  }
  public var idle: Bool { guard let p = pty else { return false }; if let f = far { return f.state == .on && f.front == 0 }; return p.front == p.pid && lastCommand.map { $0.exit != nil } ?? true }
  /// The last lines, as a program printed them. What the shell says when it opens is left out once something ran, and `last` begins at the last command.
  public func tail(_ n: Int, last: Bool = false) -> String { locked {
    var b = GhosttyTerminalScrollbar(); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &b)); let all = Int(b.total), l = text(max(0, all - n - Int(rowCount), (last ? blocks.last : blocks.first).flatMap { row($0.start) } ?? 0), all).text.map { s in String(s.reversed().drop { $0 == " " }.reversed()) }
    return Array(l.reversed().drop { $0.isEmpty }.prefix(n).reversed()).joined(separator: "\n") } }
  /// The folder the shell is in.
  public var cwd: String? { locked { folder } }
  /// The last command: what was typed and how it ended. No exit code while it still runs.
  public var lastCommand: (command: String, exit: Int32?)? { locked { blocks.last.map { ($0.command, $0.exit) } } }

  /// The command that ended last, with its folder.
  public var lastRun: (command: String, cwd: String)? { locked { blocks.last { $0.exit != nil && $0.cwd != nil && !$0.command.isEmpty }.map { ($0.command, $0.cwd!) } } }
  /// Changes only when what is on screen may hold other errors. Typing at the prompt does not change it.
  public var errorView: [Int] { locked { var b = GhosttyTerminalScrollbar(), y: UInt16 = 0; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &b)); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)); return [Int(b.offset), Int(b.total), Int(y), Int(cols), Int(rowCount), blocks.count, Int(blocks.last?.exit ?? -1)] } }
  /// Scrolls to the output of the command that started at this moment. False when it is gone.
  public func jump(to at: Double) -> Bool {
    let ok: Bool = locked { guard let b = blocks.last(where: { $0.at == at }), let y = row(b.start) else { return false }; var bar = GhosttyTerminalScrollbar(); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)); var v = GhosttyTerminalScrollViewport(); v.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA; v.value.delta = max(0, y - 1) - Int(bar.offset); check(ghostty_terminal_scroll_viewport(t, v)); return true }
    if ok { changed?() }; return ok
  }

  /// Screen rows joined back into the lines the program printed, with the rows each one covers.
  private func text(_ from: Int, _ to: Int, join: Bool = true) -> (text: [String], rows: [ClosedRange<Int>]) {
    var out: [String] = [], rows: [ClosedRange<Int>] = [], cont = false
    for y in max(0, from)..<max(0, from, to) {
      var p = GhosttyPoint(), g = GhosttyGridRef(), r: GhosttyRow = 0, wrap = false; p.tag = GHOSTTY_POINT_TAG_SCREEN; p.value.coordinate = GhosttyPointCoordinate(x: 0, y: UInt32(y)); guard ghostty_terminal_grid_ref(t, p, &g) == GHOSTTY_SUCCESS, ghostty_grid_ref_row(&g, &r) == GHOSTTY_SUCCESS else { break }
      check(ghostty_row_get(r, GHOSTTY_ROW_DATA_WRAP, &wrap)); var s = String.UnicodeScalarView(), used = 0
      for x in 0..<cols {
        g.x = x; var c: GhosttyCell = 0, tag = GHOSTTY_CELL_CONTENT_CODEPOINT, code: UInt32 = 0, w = GHOSTTY_CELL_WIDE_NARROW; guard ghostty_grid_ref_cell(&g, &c) == GHOSTTY_SUCCESS else { break }
        if c != 0 { check(ghostty_cell_get(c, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)); check(ghostty_cell_get(c, GHOSTTY_CELL_DATA_WIDE, &w)); if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME { check(ghostty_cell_get(c, GHOSTTY_CELL_DATA_CODEPOINT, &code)) } }
        if w == GHOSTTY_CELL_WIDE_SPACER_TAIL || w == GHOSTTY_CELL_WIDE_SPACER_HEAD { continue }
        if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME { var buf = [UInt32](repeating: 0, count: 32), n = 0; if ghostty_grid_ref_graphemes(&g, &buf, 32, &n) == GHOSTTY_SUCCESS { for u in buf[..<min(32, n)] { if let q = Unicode.Scalar(u) { s.append(q) } } }; used = s.count } else { s.append(code == 0 ? " " : Unicode.Scalar(code) ?? " "); if code != 0, code != 32 { used = s.count } }
      }
      let line = wrap ? String(s) : String(String.UnicodeScalarView(s.prefix(used))); if cont { out[out.count - 1] += line; rows[rows.count - 1] = rows.last!.lowerBound...y } else { out.append(line); rows.append(y...y) }; cont = wrap && join
    }
    return (out, rows)
  }
  /// The rows on screen and where the cursor is, for VoiceOver.
  public var screen: (rows: [String], x: Int, y: Int) { locked {
    var bar = GhosttyTerminalScrollbar(), x: UInt16 = 0, y: UInt16 = 0; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)); let top = Int(bar.offset), r = text(top, top + Int(rowCount), join: false).text.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ")).isEmpty ? "" : $0 }
    return (r, Int(x), Int(bar.total) - Int(rowCount) + Int(y) - top) } }
  /// Something on screen that can be pointed at, with the visible rows it covers.
  public struct Spot { public var item: Item, rows: ClosedRange<Int> }
  /// The selected text first, then errors from the bottom up.
  public func spots() -> [Spot] {
    let sel = selectedText?.trimmingCharacters(in: .newlines), alt = alternateScreen, label = { (s: String) in let l = s.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")[0].trimmingCharacters(in: .whitespaces); return l.count > 80 ? String(l.prefix(79)) + "…" : l }
    return locked {
      var bar = GhosttyTerminalScrollbar(), out: [Spot] = []; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)); let top = Int(bar.offset), bottom = top + Int(rowCount), total = Int(bar.total)
      let marks = alt ? [] : blocks.map { (start: row($0.start), end: row($0.end), block: $0) }, block = { (y: Int) in marks.last { ($0.start ?? 0) <= y && ($0.end ?? Int.max) >= y } }
      if let sel, !sel.isEmpty {
        var s = GhosttySelection(), a = GhosttyPointCoordinate(), b = a; if ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SELECTION, &s) == GHOSTTY_SUCCESS, ghostty_terminal_point_from_grid_ref(t, &s.start, GHOSTTY_POINT_TAG_SCREEN, &a) == GHOSTTY_SUCCESS, ghostty_terminal_point_from_grid_ref(t, &s.end, GHOSTTY_POINT_TAG_SCREEN, &b) == GHOSTTY_SUCCESS {
          let lo = Int(min(a.y, b.y)), hi = Int(max(a.y, b.y)); if hi >= top, lo < bottom { var i = Item(kind: .text, label: label(sel), text: String(sel.prefix(90_000))); i.command = block(lo)?.block.command; out.append(Spot(item: i, rows: (max(lo, top) - top)...(min(hi, bottom - 1) - top))) }
        }
      }
      if alt { return out }
      // Read a little beyond the screen, so an error that starts above it is still whole. Each stays inside its own command.
      let seen = text(top - 150, min(bottom, total)), cuts = Set(marks.flatMap { [$0.start, $0.end].compactMap { $0 } }); var from = 0, found: [Spot] = []
      for to in 1..<max(1, seen.text.count + 1) where to == seen.text.count || cuts.contains(seen.rows[to].lowerBound) {
        for e in Errors.find(Array(seen.text[from..<to])) {
          let a = seen.rows[from + e.start].lowerBound, z = seen.rows[from + e.end].upperBound; guard z >= top, a < bottom else { continue }
          let m = block(a), b = m?.block, end = m.map { $0.end ?? total } ?? min(total, z + 40), all = m == nil ? nil : text(m!.start ?? 0, end).text.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
          var i = Item(kind: .error, label: "\(e.tool): \(label(e.title))", text: String(seen.text[(from + e.start)...(from + e.end)].joined(separator: "\n").prefix(90_000)), path: e.file); i.line = e.line; i.command = b?.command; i.cwd = b?.cwd; i.exitCode = b?.exit; i.title = String(e.title.prefix(2000)); i.test = e.test
          i.log = all.map { $0.count > 90_000 ? "\($0.prefix(40_000))\n[cut]\n\($0.suffix(49_000))" : $0 }; if all == nil { i.tail = text(max(0, end - 100), end).text.joined(separator: "\n") }; found.append(Spot(item: i, rows: (max(a, top) - top)...(min(z, bottom - 1) - top)))
        }
        from = to
      }
      // Test runners print a failure once where it happens and again in the summary. That is one error, and the last print is the one to point at.
      var seenOnce = Set<String>(); return out + found.reversed().filter { s in let i = s.item; return seenOnce.insert([i.label, i.title ?? "", i.test ?? "", i.path ?? "", "\(i.line ?? 0)", i.command ?? ""].joined(separator: "\0")).inserted }
    }
  }

  public func resize(cols c: UInt16, rows r: UInt16, cellW: UInt32, cellH: UInt32) {
    locked { cols = c; rowCount = r; check(ghostty_terminal_resize(t, c, r, cellW, cellH)); held = false }
    pty?.resize(cols: c, rows: r, width: UInt16(min(65535, UInt32(c) * cellW)), height: UInt16(min(65535, UInt32(r) * cellH)))
  }

  // ---- drawing ----

  /// Hands over the rows that changed since the last call. Only the first step holds up the parser.
  public func frame(all: Bool = false, row: (Int, [Cell], ClosedRange<Int>?) -> Void) -> Frame {
    var f = Frame()
    locked { check(ghostty_render_state_begin_update(rs, t)) }; check(ghostty_render_state_end_update(rs))
    var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE, c = GhosttyRenderStateColors(), cur = GhosttyRenderStateCursor(), nc: UInt16 = 0, nr: UInt16 = 0
    c.size = MemoryLayout<GhosttyRenderStateColors>.size; cur.size = MemoryLayout<GhosttyRenderStateCursor>.size
    check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty)); check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_COLORS, &c)); check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cur)); check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_COLS, &nc)); check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_ROWS, &nr))
    f.cols = Int(nc); f.rows = Int(nr); f.full = all || dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL; f.changed = f.full || dirty != GHOSTTY_RENDER_STATE_DIRTY_FALSE
    f.background = RGB(c.background); f.foreground = RGB(c.foreground); f.cursorColor = c.cursor_has_value ? RGB(c.cursor) : nil
    f.cursor = Cursor(x: Int(cur.viewport_x) - (cur.wide_tail ? 1 : 0), y: Int(cur.viewport_y), shown: cur.visible && cur.viewport_has_value, wide: cur.wide_tail, style: Int(cur.visual_style.rawValue), blinking: cur.blinking)
    guard f.changed else { return f }
    check(ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rows))
    var y = 0, line = [Cell](); line.reserveCapacity(f.cols)
    while ghostty_render_state_row_iterator_next(rows) {
      defer { y += 1 }
      if !f.full { var d = false; check(ghostty_render_state_row_get(rows, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &d)); if !d { continue } }
      var sel = GhosttyRenderStateRowSelection(); sel.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
      let has = ghostty_render_state_row_get(rows, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &sel) == GHOSTTY_SUCCESS
      check(ghostty_render_state_row_get(rows, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells)); line.removeAll(keepingCapacity: true)
      while ghostty_render_state_row_cells_next(cells) { line.append(readCell()) }
      row(y, line, has ? Int(sel.start_x)...max(Int(sel.start_x), Int(sel.end_x)) : nil)
    }
    check(ghostty_render_state_clean(rs)); return f
  }
  private func readCell() -> Cell {
    var c = Cell(), raw: GhosttyCell = 0, tag = GHOSTTY_CELL_CONTENT_CODEPOINT, styled = false, w = GHOSTTY_CELL_WIDE_NARROW
    check(ghostty_render_state_row_cells_get(cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)); if raw == 0 { return c }
    check(ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)); check(ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)); check(ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &w)); c.wide = w == GHOSTTY_CELL_WIDE_WIDE
    if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME { check(ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &c.code)) }
    if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
      var buf = [UInt32](repeating: 0, count: 32), n = 0
      buf.withUnsafeMutableBufferPointer { var g = GhosttyCodepointBuffer(ptr: $0.baseAddress, cap: 32, len: 0); _ = ghostty_render_state_row_cells_get(cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &g); n = min(32, g.len) }
      var s = String.UnicodeScalarView(); for u in buf[..<n] { if let x = Unicode.Scalar(u) { s.append(x) } }; c.cluster = String(s)
    }
    guard styled || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_PALETTE || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_RGB else { return c }
    var rgb = GhosttyColorRgb(), st = GhosttyStyle()
    if ghostty_render_state_row_cells_get(cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &rgb) == GHOSTTY_SUCCESS { c.bg = RGB(rgb) }
    if ghostty_render_state_row_cells_get(cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &rgb) == GHOSTTY_SUCCESS { c.fg = RGB(rgb) }
    if ghostty_render_state_row_cells_get(cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &st) == GHOSTTY_SUCCESS { c.flags = st.flags }
    return c
  }

  // ---- typing, pasting, scrolling ----

  public func mode(_ n: UInt16) -> Bool { locked { modeNow(n) } }
  private func modeNow(_ n: UInt16) -> Bool { var m = GhosttyTerminalModeConfig(mode: ghostty_mode_new(n, false), value: false); return ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_MODE, &m) == GHOSTTY_SUCCESS && m.value }
  public var alternateScreen: Bool { locked { var s = GHOSTTY_TERMINAL_SCREEN_PRIMARY; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &s)); return s == GHOSTTY_TERMINAL_SCREEN_ALTERNATE } }
  public var mouseTracking: Bool { locked { var b = false; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &b)); return b } }

  /// `keyCode` is the macOS virtual key code. Returns what was sent.
  @discardableResult public func key(_ keyCode: UInt16, text: String, unshifted: UInt32, mods: Mods, down: Bool = true, repeating: Bool = false, composing: Bool = false) -> Data {
    let out: Data = locked {
      ghostty_key_encoder_set_from_terminal(keys, t); var alt = optionIsAlt ? GHOSTTY_OPTION_AS_ALT_TRUE : GHOSTTY_OPTION_AS_ALT_FALSE; check(ghostty_key_encoder_set(keys, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &alt))
      ghostty_key_event_set_action(keyEvent, !down ? GHOSTTY_KEY_ACTION_RELEASE : repeating ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS); ghostty_key_event_set_key(keyEvent, KeyMap.key(keyCode)); ghostty_key_event_set_mods(keyEvent, mods.rawValue)
      ghostty_key_event_set_consumed_mods(keyEvent, text.isEmpty ? 0 : mods.intersection([.shift, .caps]).rawValue); ghostty_key_event_set_composing(keyEvent, composing); ghostty_key_event_set_unshifted_codepoint(keyEvent, unshifted)
      var s = text; return s.withUTF8 { u in
        ghostty_key_event_set_utf8(keyEvent, GhosttyString(ptr: u.baseAddress, len: u.count))
        var buf = [UInt8](repeating: 0, count: 128 + u.count), n = 0; let r = ghostty_key_encoder_encode(keys, keyEvent, &buf, buf.count, &n); ghostty_key_event_set_utf8(keyEvent, GhosttyString(ptr: nil, len: 0)); return r == GHOSTTY_SUCCESS ? Data(buf[..<n]) : Data()
      }
    }
    if !out.isEmpty { toBottom(); pty?.write(out) }; return out
  }
  public func send(_ s: String) { toBottom(); pty?.write(Data(s.utf8)) }
  /// False when pasted text has line breaks the program would run right away.
  public func pasteIsSafe(_ s: String) -> Bool { mode(2004) || s.withCString { ghostty_paste_is_safe($0, strlen($0)) } }
  @discardableResult public func paste(_ s: String) -> Data {
    let bracketed = mode(2004); var src = Array(s.utf8CString.dropLast()), n = 0; var out = [UInt8](repeating: 0, count: src.count * 2 + 32); let cap = src.count
    guard cap > 0, ghostty_paste_encode(&src, cap, bracketed, &out, out.count, &n) == GHOSTTY_SUCCESS else { return Data() }
    let d = Data(out[..<n]); toBottom(); pty?.write(d); return d
  }
  public func focus(_ on: Bool) { if mode(1004) { pty?.write(Data((on ? "\u{1b}[I" : "\u{1b}[O").utf8)) } }
  public func scroll(_ lines: Int) { locked { var v = GhosttyTerminalScrollViewport(); v.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA; v.value.delta = lines; check(ghostty_terminal_scroll_viewport(t, v)) }; changed?() }
  public func toBottom() {
    let moved: Bool = locked { var a = true; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_VIEWPORT_ACTIVE, &a)); if a { return false }; var v = GhosttyTerminalScrollViewport(); v.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM; check(ghostty_terminal_scroll_viewport(t, v)); return true }
    if moved { changed?() }
  }
  public enum Button { case left, right, middle, up, down }
  public enum Press { case down, up, move }
  public func mouse(_ p: Press, _ b: Button?, x: Float, y: Float, mods: Mods, pressed: Bool, cell: (UInt32, UInt32), screen: (UInt32, UInt32)) {
    let d: Data = locked {
      ghostty_mouse_encoder_set_from_terminal(mouse, t); var s = GhosttyMouseEncoderSize(); s.size = MemoryLayout<GhosttyMouseEncoderSize>.size; s.screen_width = screen.0; s.screen_height = screen.1; s.cell_width = cell.0; s.cell_height = cell.1; ghostty_mouse_encoder_set(mouse, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &s)
      var any = pressed, track = true; ghostty_mouse_encoder_set(mouse, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &any); ghostty_mouse_encoder_set(mouse, GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL, &track)
      ghostty_mouse_event_set_action(mouseEvent, p == .down ? GHOSTTY_MOUSE_ACTION_PRESS : p == .up ? GHOSTTY_MOUSE_ACTION_RELEASE : GHOSTTY_MOUSE_ACTION_MOTION)
      if let b { ghostty_mouse_event_set_button(mouseEvent, b == .left ? GHOSTTY_MOUSE_BUTTON_LEFT : b == .right ? GHOSTTY_MOUSE_BUTTON_RIGHT : b == .middle ? GHOSTTY_MOUSE_BUTTON_MIDDLE : b == .up ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE) } else { ghostty_mouse_event_clear_button(mouseEvent) }
      ghostty_mouse_event_set_mods(mouseEvent, mods.rawValue); ghostty_mouse_event_set_position(mouseEvent, GhosttyMousePosition(x: x, y: y))
      var buf = [UInt8](repeating: 0, count: 64), n = 0; return ghostty_mouse_encoder_encode(mouse, mouseEvent, &buf, 64, &n) == GHOSTTY_SUCCESS ? Data(buf[..<n]) : Data()
    }
    pty?.write(d)
  }

  // ---- selecting and copying ----

  public enum Unit { case cell, word, line }
  private func point(_ x: Int, _ y: Int, _ tag: GhosttyPointTag = GHOSTTY_POINT_TAG_VIEWPORT) -> GhosttyPoint { var p = GhosttyPoint(); p.tag = tag; p.value.coordinate = GhosttyPointCoordinate(x: UInt16(max(0, min(Int(cols) - 1, x))), y: UInt32(max(0, min(Int(rowCount) - 1, y)))); return p }
  public func beginSelection(x: Int, y: Int, unit: Unit) {
    locked { if let anchor { ghostty_tracked_grid_ref_free(anchor) }; anchor = nil; check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, nil)); _ = ghostty_terminal_grid_ref_track(t, point(x, y), &anchor) }
    if unit == .cell { changed?() } else { extendSelection(x: x, y: y, unit: unit) }
  }
  public func extendSelection(x: Int, y: Int, unit: Unit, rectangle: Bool = false) {
    locked {
      guard let anchor else { return }; var a = GhosttyGridRef(), b = GhosttyGridRef(), s = GhosttySelection()
      guard ghostty_tracked_grid_ref_snapshot(anchor, &a) == GHOSTTY_SUCCESS, ghostty_terminal_grid_ref(t, point(x, y), &b) == GHOSTTY_SUCCESS else { return }
      switch unit {
      case .cell: s.start = a; s.end = b; s.rectangle = rectangle
      case .word: var o = GhosttyTerminalSelectWordBetweenOptions(); o.size = MemoryLayout.size(ofValue: o); o.start = a; o.end = b; guard ghostty_terminal_select_word_between(t, &o, &s) == GHOSTTY_SUCCESS else { return }
      case .line:
        var o = GhosttyTerminalSelectLineOptions(), e = GhosttySelection(); o.size = MemoryLayout.size(ofValue: o); o.ref = a; guard ghostty_terminal_select_line(t, &o, &s) == GHOSTTY_SUCCESS else { return }
        o.ref = b; if ghostty_terminal_select_line(t, &o, &e) == GHOSTTY_SUCCESS { var pa = GhosttyPointCoordinate(), pb = pa; _ = ghostty_terminal_point_from_grid_ref(t, &a, GHOSTTY_POINT_TAG_SCREEN, &pa); _ = ghostty_terminal_point_from_grid_ref(t, &b, GHOSTTY_POINT_TAG_SCREEN, &pb); if pb.y >= pa.y { s.end = e.end } else { s.start = e.start } }
      }
      check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &s))
    }
    changed?()
  }
  public func clearSelection() { locked { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, nil)) }; changed?() }
  public func clearIfSelected() { let has: Bool = locked { var s = GhosttySelection(); return ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SELECTION, &s) == GHOSTTY_SUCCESS }; if has { clearSelection() } }
  public func selectAll() { locked { var s = GhosttySelection(); if ghostty_terminal_select_all(t, &s) == GHOSTTY_SUCCESS { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &s)) } }; changed?() }
  public var selectedText: String? { locked { var s = GhosttySelection(); return ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SELECTION, &s) == GHOSTTY_SUCCESS ? format(&s) : nil } }
  /// Everything, scrollback included.
  public var allText: String { locked { format(nil) ?? "" } }
  private func format(_ sel: UnsafeMutablePointer<GhosttySelection>?) -> String? {
    var f: GhosttyFormatter?; guard ghostty_formatter_terminal_new(nil, &f, t) == GHOSTTY_SUCCESS, let f else { return nil }; defer { ghostty_formatter_free(f) }
    var yes = true; ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_UNWRAP, &yes); ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_TRIM, &yes); if let sel { ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_SELECTION, sel) }
    var p: UnsafeMutablePointer<UInt8>?, n = 0; guard ghostty_formatter_format_alloc(f, nil, &p, &n) == GHOSTTY_SUCCESS else { return nil }; defer { ghostty_free(nil, p, n) }; return p.map { String(decoding: UnsafeBufferPointer(start: $0, count: n), as: UTF8.self) } ?? ""
  }

  // ---- search ----

  /// Searching happens on its own queue in small pieces, so typing and output go on.
  private let hunt = DispatchQueue(label: "nokto.search", qos: .userInitiated); private var search: GhosttySearch?, asked = 0
  private func found() -> (Int?, Int) { var i = 0, n = 0; guard let search else { return (nil, 0) }; ghostty_search_get(search, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &n); return (ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &i) == GHOSTTY_SUCCESS ? i : nil, n) }
  /// Selects the newest match, and scrolls to it. Calls back on the main thread with its place and how many there are.
  public func find(_ s: String, _ then: @escaping (Int?, Int) -> Void) {
    let me: Int = locked { asked += 1; return asked }
    hunt.async { [self] in
      let go: Bool = locked { guard me == asked else { return false }; if search == nil { check(ghostty_search_new(nil, &search, t)) }; var u = Array(s.utf8); u.withUnsafeMutableBufferPointer { b in var g = GhosttyString(); g.ptr = UnsafePointer(b.baseAddress); g.len = b.count; check(ghostty_search_set(search, GHOSTTY_SEARCH_OPT_NEEDLE, &g)) }; return true }; guard go, let search else { return }
      var st = GHOSTTY_SEARCH_STATUS_FEED_REQUIRED
      while !s.isEmpty, st != GHOSTTY_SEARCH_STATUS_COMPLETE { if st == GHOSTTY_SEARCH_STATUS_FEED_REQUIRED { guard locked({ me == asked && ghostty_search_feed(search) == GHOSTTY_SUCCESS }) else { return } }; guard ghostty_search_tick(search, &st) == GHOSTTY_SUCCESS else { return } }
      if s.isEmpty { clearSelection(); DispatchQueue.main.async { then(nil, 0) } } else { pick(older: true, then) }
    }
  }
  public func findStep(older: Bool, _ then: @escaping (Int?, Int) -> Void) { hunt.async { [self] in if search != nil { pick(older: older, then) } } }
  private func pick(older: Bool, _ then: @escaping (Int?, Int) -> Void) {
    let r: (Int?, Int) = locked { let ok = (older ? ghostty_search_select_next(search) : ghostty_search_select_prev(search)) == GHOSTTY_SUCCESS; var m = GhosttySelection(); if ok, ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &m) == GHOSTTY_SUCCESS { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &m)) } else { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, nil)) }; return found() }
    changed?(); DispatchQueue.main.async { then(r.0, r.1) }
  }
  public func endFind() { locked { asked += 1 }; hunt.async { [self] in locked { if let search { ghostty_search_free(search) }; search = nil } } }

  // ---- links ----

  public struct Link: Equatable { public var url: String, spans: [Int: ClosedRange<Int>], hidden: Bool }
  private static let web = Rx(#"https?://[^\s<>"'`{}|\\^\x{2500}-\x{257F}]+"#, .caseInsensitive)
  /// The web address under a visible cell, also when it goes on over several rows. `hidden` means its text says something else.
  public func link(x: Int, y: Int) -> Link? { locked {
    guard x >= 0, y >= 0, x < cols, y < rowCount else { return nil }; var bar = GhosttyTerminalScrollbar(); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)); let top = Int(bar.offset), here = top + y
    func ref(_ y: Int) -> GhosttyGridRef? { guard y >= 0 else { return nil }; var p = GhosttyPoint(), g = GhosttyGridRef(); p.tag = GHOSTTY_POINT_TAG_SCREEN; p.value.coordinate = GhosttyPointCoordinate(x: 0, y: UInt32(y)); return ghostty_terminal_grid_ref(t, p, &g) == GHOSTTY_SUCCESS ? g : nil }
    func wraps(_ y: Int) -> Bool { var r: GhosttyRow = 0, w = false; guard var g = ref(y), ghostty_grid_ref_row(&g, &r) == GHOSTTY_SUCCESS else { return false }; check(ghostty_row_get(r, GHOSTTY_ROW_DATA_WRAP, &w)); return w }
    func uri(_ at: (Int, Int)) -> String? { guard var g = ref(at.0) else { return nil }; g.x = UInt16(at.1); var n = 0; guard ghostty_grid_ref_hyperlink_uri(&g, nil, 0, &n) == GHOSTTY_OUT_OF_SPACE, n < 8192 else { return nil }; var b = [UInt8](repeating: 0, count: n); return ghostty_grid_ref_hyperlink_uri(&g, &b, n, &n) == GHOSTTY_SUCCESS ? String(decoding: b, as: UTF8.self) : nil }
    var a = here, z = here; while here - a < 40, wraps(a - 1) { a -= 1 }; while z - here < 40, wraps(z) { z += 1 }
    var text: [UInt16] = [], at: [(Int, Int)] = []
    for r in a...z { guard var g = ref(r) else { break }; for c in 0..<cols { g.x = c; var q: GhosttyCell = 0, code: UInt32 = 0, w = GHOSTTY_CELL_WIDE_NARROW; guard ghostty_grid_ref_cell(&g, &q) == GHOSTTY_SUCCESS else { break }; if q != 0 { check(ghostty_cell_get(q, GHOSTTY_CELL_DATA_WIDE, &w)); check(ghostty_cell_get(q, GHOSTTY_CELL_DATA_CODEPOINT, &code)) }; if w == GHOSTTY_CELL_WIDE_SPACER_TAIL || w == GHOSTTY_CELL_WIDE_SPACER_HEAD { if r == here, Int(c) == x { return nil }; continue }; for u in String(Character(Unicode.Scalar(code == 0 ? 32 : code) ?? " ")).utf16 { text.append(u); at.append((r, Int(c))) } } }
    guard let i = at.firstIndex(where: { $0 == (here, x) }) else { return nil }
    func made(_ u: String, _ r: ClosedRange<Int>, _ hidden: Bool) -> Link? { guard let s = URL(string: u)?.scheme?.lowercased(), s == "http" || s == "https" else { return nil }; var spans: [Int: ClosedRange<Int>] = [:]; for k in r { let (row, c) = at[k]; if (top..<(top + Int(rowCount))).contains(row) { spans[row - top] = min(spans[row - top]?.lowerBound ?? c, c)...max(spans[row - top]?.upperBound ?? c, c) } }; return Link(url: u, spans: spans, hidden: hidden) }
    if let u = uri(at[i]) { var lo = i, hi = i; while lo > 0, uri(at[lo - 1]) == u { lo -= 1 }; while hi + 1 < at.count, uri(at[hi + 1]) == u { hi += 1 }; return made(u, lo...hi, String(decoding: text[lo...hi], as: UTF16.self) != u) }
    let s = String(decoding: text, as: UTF16.self)
    for m in Self.web.re.matches(in: s, range: NSRange(location: 0, length: text.count)) where NSLocationInRange(i, m.range) {
      // A period or bracket after an address belongs to the sentence around it.
      var u = Array((s as NSString).substring(with: m.range)); while let c = u.last, ".,;:!?*".contains(c) || (c == ")" && u.filter { $0 == ")" }.count > u.filter { $0 == "(" }.count) || (c == "]" && u.filter { $0 == "]" }.count > u.filter { $0 == "[" }.count) { u.removeLast() }
      let n = String(u).utf16.count; return i < m.range.location + n ? made(String(u), m.range.location...(m.range.location + n - 1), false) : nil
    }
    return nil
  } }

  // ---- memory ----

  /// Packs away scrollback nobody is looking at. Returns true while there is more to do.
  public func compress() -> Bool { locked { var r = GHOSTTY_TERMINAL_COMPRESSION_RESULT_COMPLETE; return ghostty_terminal_compress(t, GHOSTTY_TERMINAL_COMPRESSION_MODE_INCREMENTAL, &r) == GHOSTTY_SUCCESS && r == GHOSTTY_TERMINAL_COMPRESSION_RESULT_PENDING } }
  public var memory: Int { locked { var m = GhosttyTerminalMemoryUsage(); m.size = MemoryLayout<GhosttyTerminalMemoryUsage>.size; check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &m)); return Int(m.primary_resident_bytes + m.alternate_resident_bytes) } }
}

enum KeyMap {
  static func key(_ c: UInt16) -> GhosttyKey { map[c] ?? GHOSTTY_KEY_UNIDENTIFIED }
  private static let map: [UInt16: GhosttyKey] = {
    var m: [UInt16: GhosttyKey] = [:]
    for (k, c) in zip([0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6] as [UInt16], 0...) { m[k] = GhosttyKey(GHOSTTY_KEY_A.rawValue + UInt32(c)) }
    for (k, c) in zip([29, 18, 19, 20, 21, 23, 22, 26, 28, 25] as [UInt16], 0...) { m[k] = GhosttyKey(GHOSTTY_KEY_DIGIT_0.rawValue + UInt32(c)) }
    for (k, c) in zip([82, 83, 84, 85, 86, 87, 88, 89, 91, 92] as [UInt16], 0...) { m[k] = GhosttyKey(GHOSTTY_KEY_NUMPAD_0.rawValue + UInt32(c)) }
    for (k, c) in zip([122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90] as [UInt16], 0...) { m[k] = GhosttyKey(GHOSTTY_KEY_F1.rawValue + UInt32(c)) }
    let rest: [(UInt16, GhosttyKey)] = [(50, GHOSTTY_KEY_BACKQUOTE), (42, GHOSTTY_KEY_BACKSLASH), (33, GHOSTTY_KEY_BRACKET_LEFT), (30, GHOSTTY_KEY_BRACKET_RIGHT), (43, GHOSTTY_KEY_COMMA), (24, GHOSTTY_KEY_EQUAL), (27, GHOSTTY_KEY_MINUS), (47, GHOSTTY_KEY_PERIOD), (39, GHOSTTY_KEY_QUOTE), (41, GHOSTTY_KEY_SEMICOLON), (44, GHOSTTY_KEY_SLASH), (10, GHOSTTY_KEY_INTL_BACKSLASH), (51, GHOSTTY_KEY_BACKSPACE), (36, GHOSTTY_KEY_ENTER), (49, GHOSTTY_KEY_SPACE), (48, GHOSTTY_KEY_TAB), (53, GHOSTTY_KEY_ESCAPE), (117, GHOSTTY_KEY_DELETE), (119, GHOSTTY_KEY_END), (115, GHOSTTY_KEY_HOME), (114, GHOSTTY_KEY_INSERT), (121, GHOSTTY_KEY_PAGE_DOWN), (116, GHOSTTY_KEY_PAGE_UP), (125, GHOSTTY_KEY_ARROW_DOWN), (123, GHOSTTY_KEY_ARROW_LEFT), (124, GHOSTTY_KEY_ARROW_RIGHT), (126, GHOSTTY_KEY_ARROW_UP), (69, GHOSTTY_KEY_NUMPAD_ADD), (65, GHOSTTY_KEY_NUMPAD_DECIMAL), (75, GHOSTTY_KEY_NUMPAD_DIVIDE), (76, GHOSTTY_KEY_NUMPAD_ENTER), (81, GHOSTTY_KEY_NUMPAD_EQUAL), (67, GHOSTTY_KEY_NUMPAD_MULTIPLY), (78, GHOSTTY_KEY_NUMPAD_SUBTRACT), (71, GHOSTTY_KEY_NUM_LOCK)]
    for (k, v) in rest { m[k] = v }; return m
  }()
}
