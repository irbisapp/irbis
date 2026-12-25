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
public struct Cursor: Equatable { public var x = 0, y = 0, shown = false, wide = false, style = 1 } // 0 bar, 1 block, 2 underline, 3 hollow
public struct Frame { public var cols = 0, rows = 0, full = false, changed = false, cursor = Cursor(), background = RGB(0), foreground = RGB(0), cursorColor: RGB?; public init() {} }
public struct Theme { public var background = RGB(0x000000), foreground = RGB(0xF5F5F5), cursor = RGB(0xF5F5F5), ansi: [RGB]; public init(ansi: [UInt32]) { self.ansi = ansi.map(RGB.init) }
  public static let cue = Theme(ansi: [0x1F1F1F, 0xFF6B5E, 0x7BD88F, 0xF2C94C, 0x5B9DFF, 0xC792EA, 0x6FD3E0, 0xD4D4D4, 0x8C8C8C, 0xFF6B5E, 0x7BD88F, 0xF2C94C, 0x5B9DFF, 0xC792EA, 0x6FD3E0, 0xFFFFFF]) }
public struct Mods: OptionSet { public let rawValue: UInt16; public init(rawValue: UInt16) { self.rawValue = rawValue }; public static let shift = Mods(rawValue: 1), ctrl = Mods(rawValue: 2), alt = Mods(rawValue: 4), cmd = Mods(rawValue: 8), caps = Mods(rawValue: 16) }

/// A shell and its screen. Output is parsed off the main thread. `changed` may be called on any thread.
public final class Session {
  private let lock = NSLock()
  private var t: GhosttyTerminal!, rs: GhosttyRenderState!, rows: GhosttyRenderStateRowIterator!, cells: GhosttyRenderStateRowCells!, keys: GhosttyKeyEncoder!, keyEvent: GhosttyKeyEvent!, mouse: GhosttyMouseEncoder!, mouseEvent: GhosttyMouseEvent!
  private var pty: Pty?, anchor: GhosttyTrackedGridRef?, held = false
  public private(set) var cols: UInt16, rowCount: UInt16
  public var changed: (() -> Void)?, titleChanged: ((String) -> Void)?, ended: ((Int32) -> Void)?, copyRequested: ((String) -> Void)?
  public private(set) var bytesRead = 0

  public init(cols: UInt16, rows n: UInt16, theme: Theme = .cue, scrollbackBytes: Int = 10_000_000) {
    self.cols = cols; rowCount = n
    check(ghostty_terminal_new(nil, &t, cols, n)); check(ghostty_render_state_new(nil, &rs)); check(ghostty_render_state_row_iterator_new(nil, &rows)); check(ghostty_render_state_row_cells_new(nil, &cells))
    check(ghostty_key_encoder_new(nil, &keys)); check(ghostty_key_event_new(nil, &keyEvent)); check(ghostty_mouse_encoder_new(nil, &mouse)); check(ghostty_mouse_event_new(nil, &mouseEvent))
    var fg = theme.foreground.c, bg = theme.background.c, cur = theme.cursor.c, max = scrollbackBytes
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &fg)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &bg)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cur)); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &max))
    var pal = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256); pal.withUnsafeMutableBytes { check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_COLOR_PALETTE_DEFAULT, $0.baseAddress!)) }
    for (i, c) in theme.ansi.enumerated() { pal[i] = c.c }; pal.withUnsafeBytes { check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, $0.baseAddress!)) }
    // Joined emoji, such as a family, take one place on screen.
    var joined = GhosttyTerminalModeConfig(mode: ghostty_mode_new(2027, false), value: true); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &joined))
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque()))
    // The terminal answers questions from programs, such as "where is the cursor".
    let reply: GhosttyTerminalWritePtyFn = { _, me, d, n in if let me, let d { Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().pty?.write(Data(bytes: d, count: n)) } }
    let hold: GhosttyTerminalRenderHoldFn = { _, me, on in if let me { Unmanaged<Session>.fromOpaque(me).takeUnretainedValue().held = on } }
    let title: GhosttyTerminalTitleChangedFn = { t, me in
      guard let me else { return }; let s = Unmanaged<Session>.fromOpaque(me).takeUnretainedValue(); var g = GhosttyString(); check(ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_TITLE, &g))
      let v = g.ptr.map { String(decoding: UnsafeBufferPointer(start: $0, count: g.len), as: UTF8.self) } ?? ""; DispatchQueue.main.async { s.titleChanged?(v) }
    }
    check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(reply, to: UnsafeRawPointer.self))); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(hold, to: UnsafeRawPointer.self))); check(ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, unsafeBitCast(title, to: UnsafeRawPointer.self)))
  }
  deinit { pty?.hangUp(); if let anchor { ghostty_tracked_grid_ref_free(anchor) }; ghostty_mouse_event_free(mouseEvent); ghostty_mouse_encoder_free(mouse); ghostty_key_event_free(keyEvent); ghostty_key_encoder_free(keys); ghostty_render_state_row_cells_free(cells); ghostty_render_state_row_iterator_free(rows); ghostty_render_state_free(rs); ghostty_terminal_free(t) }
  private func locked<R>(_ f: () throws -> R) rethrows -> R { lock.lock(); defer { lock.unlock() }; return try f() }

  public func start(shell: String, cwd: String, env: [String: String]) throws {
    pty = try Pty(shell: shell, cwd: cwd, env: env, cols: cols, rows: rowCount, data: { [weak self] b in self?.feed(b) }, exit: { [weak self] c in DispatchQueue.main.async { self?.ended?(c) } })
  }
  public func hangUp() { pty?.hangUp() }
  public func feed(_ b: UnsafeRawBufferPointer) { let quiet: Bool = locked { bytesRead += b.count; ghostty_terminal_vt_write(t, b.bindMemory(to: UInt8.self).baseAddress, b.count); return held }; if !quiet { changed?() } }
  public func feed(_ s: String) { var s = s; s.withUTF8 { feed(UnsafeRawBufferPointer($0)) } }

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
    f.cursor = Cursor(x: Int(cur.viewport_x) - (cur.wide_tail ? 1 : 0), y: Int(cur.viewport_y), shown: cur.visible && cur.viewport_has_value, wide: cur.wide_tail, style: Int(cur.visual_style.rawValue))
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
      ghostty_key_encoder_set_from_terminal(keys, t); var alt = GHOSTTY_OPTION_AS_ALT_TRUE; check(ghostty_key_encoder_set(keys, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &alt))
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
