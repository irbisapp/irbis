// Only in the test build: ./build.sh driver. The app you use has none of this. ReleaseTests checks that.
#if CUE_DRIVER
import AppKit
import CueCore

/// Drives the real window with real key and mouse events, for tests. One JSON array per line, results go to CUE_OUT.
@MainActor final class Script {
  private var steps: [[Any]], app: App, out: FileHandle?
  init(_ file: String, _ app: App) { self.app = app; NSApp.appearance = NSAppearance(named: .darkAqua); steps = (try? String(contentsOfFile: file, encoding: .utf8))?.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] } ?? []; if let o = ProcessInfo.processInfo.environment["CUE_OUT"] { FileManager.default.createFile(atPath: o, contents: nil); out = FileHandle(forWritingAtPath: o) } }
  private var v: TermView { app.view }
  private func say(_ d: [String: Any]) { if let j = try? JSONSerialization.data(withJSONObject: d) { out?.write(j + Data("\n".utf8)) } }
  private func after(_ ms: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000) { self.next() } }
  private static let codes: [Character: UInt16] = { var m: [Character: UInt16] = [:]; for (c, k) in zip("asdfhgzxcv", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] as [UInt16]) { m[c] = k }; for (c, k) in zip("bqweryt123465=97-80]ou[ip", [11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35] as [UInt16]) { m[c] = k }; for (c, k) in zip("lj'k;\\,/nm.", [37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47] as [UInt16]) { m[c] = k }; m[" "] = 49; m["`"] = 50; return m }()
  private static let shifted = Dictionary(uniqueKeysWithValues: zip("!@#$%^&*()_+{}|:\"<>?~", "1234567890-=[]\\;',./`"))
  private static let named: [String: (UInt16, String)] = ["return": (36, "\r"), "escape": (53, "\u{1b}"), "tab": (48, "\t"), "delete": (51, "\u{7f}"), "up": (126, "\u{F700}"), "down": (125, "\u{F701}"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}")]
  func press(_ code: UInt16, _ chars: String, _ plain: String, _ f: NSEvent.ModifierFlags = []) { if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: plain, isARepeat: false, keyCode: code) { if f.contains(.command) { if let i = NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: { $0.keyEquivalent == plain && $0.keyEquivalentModifierMask.isDisjoint(with: [.control, .option, .function]) && $0.keyEquivalentModifierMask.contains(.command) }), let a = i.action, app.window.firstResponder?.tryToPerform(a, with: i) != true { NSApp.sendAction(a, to: app, from: i) } } else { app.window.sendEvent(e) } } }
  private func type(_ s: String) { for c in s { let low = Self.shifted[c] ?? Character(c.lowercased()), up = c.isUppercase || Self.shifted[c] != nil; press(Self.codes[low] ?? 0, String(c), String(low), up ? .shift : []) } }
  private func mouse(_ t: NSEvent.EventType, _ x: Double, _ y: Double, clicks: Int = 1, _ f: NSEvent.ModifierFlags = []) { let s = app.window.backingScaleFactor, g = v.renderer.glyphs, p = v.convert(NSPoint(x: TermView.pad + (x + 0.5) * Double(g.cellW) / s, y: TermView.pad + (y + 0.5) * Double(g.cellH) / s), to: nil); if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) { NSApp.postEvent(e, atStart: false) } }
  /// Clicks the middle of a rectangle given in window coordinates.
  private func click(_ r: NSRect, _ f: NSEvent.ModifierFlags = []) { for t in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: r.midX, y: r.midY), modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) } } }
  private func all<V: NSView>(_ k: V.Type, in v: NSView) -> [V] { v.isHidden ? [] : ((v as? V).map { [$0] } ?? []) + v.subviews.flatMap { all(k, in: $0) } }
  private var cards: [Card] { app.shell.cards.order.compactMap { app.shell.cards.views[$0]?.c } }
  /// The window as it looks over a picture. macOS does not let an app see the real desktop behind it, so that part is worked out from the blur, color and tint macOS uses for this material.
  private func picture(_ to: String, over: String) {
    let root = app.shell!, k: CGFloat = 2, size = root.bounds.size; guard let ctx = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    let all = CGRect(origin: .zero, size: size); ctx.scaleBy(x: k, y: k)
    for v in root.subviews where !v.isHidden {
      ctx.saveGState(); let f = CGRect(x: v.frame.minX, y: size.height - v.frame.maxY, width: v.frame.width, height: v.frame.height)
      if v === root.back { behind(ctx, all, over) }
      else if let d = v as? Deck { for w in d.subviews where !w.isHidden { let f = w.convert(w.bounds, to: root), y = size.height - f.maxY; if let t = w as? TermView { if let i = t.renderer.snapshot() { let s = app.window.backingScaleFactor; ctx.interpolationQuality = .high; ctx.draw(i, in: CGRect(x: f.minX, y: y + f.height - CGFloat(i.height) / s, width: CGFloat(i.width) / s, height: CGFloat(i.height) / s)) } } else { ctx.saveGState(); ctx.clip(to: CGRect(x: f.minX, y: y, width: f.width, height: f.height)); ctx.translateBy(x: f.minX, y: y + f.height); ctx.scaleBy(x: 1, y: -1); w.layer?.render(in: ctx); ctx.restoreGState() } } }
      else if v is Point || v is Pane { ctx.clip(to: f); ctx.translateBy(x: f.minX, y: f.maxY); ctx.scaleBy(x: 1, y: -1); v.layer?.render(in: ctx) }
      ctx.restoreGState()
    }
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { if let b = app.window.standardWindowButton(b), let r = b.bitmapImageRepForCachingDisplay(in: b.bounds) { b.cacheDisplay(in: b.bounds, to: r); if let i = r.cgImage { ctx.draw(i, in: b.convert(b.bounds, to: nil)) } } }
    if let i = ctx.makeImage() { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: to)) }
  }
  private func behind(_ c: CGContext, _ r: CGRect, _ over: String) {
    var i = CIImage(color: over == "white" ? .white : CIColor(red: 0.12, green: 0.13, blue: 0.16)); if over.hasPrefix("/"), let p = CIImage(contentsOf: URL(fileURLWithPath: over)) { let k = max(r.width / p.extent.width, r.height / p.extent.height); i = p.transformed(by: .init(scaleX: k, y: k)).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 30]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 2.4]) }
    if let g = CIContext().createCGImage(i, from: r) { c.draw(g, in: r) }; c.setFillColor(CGColor(srgbRed: 0.1569, green: 0.1569, blue: 0.1569, alpha: 0.8)); c.fill(r); c.setBlendMode(.lighten); c.setFillColor(CGColor(srgbRed: 0.14, green: 0.14, blue: 0.14, alpha: 1)); c.fill(r); c.setBlendMode(.normal)
  }
  func next() {
    guard !steps.isEmpty else { return }; let s = steps.removeFirst(), a = s.first as? String ?? "", str = s.count > 1 ? s[1] as? String ?? "" : "", n = s.dropFirst().compactMap { ($0 as? NSNumber)?.doubleValue }
    switch a {
    case "type": type(str); after(30)
    case "key": let (c, t) = Self.named[str] ?? (0, ""); press(c, t, t); after(30)
    case "ctrl": let c = Character(str); press(Self.codes[c]!, String(UnicodeScalar(c.asciiValue! & 31)), str, .control); after(30)
    case "cmd": press(Self.codes[Self.shifted[Character(str)] ?? Character(str.lowercased())]!, str, str, .command); after(60)
    case "wait": after(n[0])
    case "until": let end = Date().addingTimeInterval(8); func look() { if self.v.session.allText.range(of: str, options: .regularExpression) != nil { self.after(40) } else if Date() > end { self.say(["failed": "until \(str)", "text": self.v.session.allText]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { look() } } }; look()
    case "size": app.window.setContentSize(NSSize(width: n[0], height: n[1])); after(150)
    case "drag": mouse(.leftMouseDown, n[0], n[1]); mouse(.leftMouseDragged, n[2], n[3]); mouse(.leftMouseUp, n[2], n[3]); after(60)
    case "double": mouse(.leftMouseDown, n[0], n[1], clicks: 1); mouse(.leftMouseUp, n[0], n[1]); mouse(.leftMouseDown, n[0], n[1], clicks: 2); mouse(.leftMouseUp, n[0], n[1]); after(60)
    case "scroll": v.scrollLines(Int(n[0]), nil); after(60)
    case "clip": say(["clip": v.board.string(forType: .string) ?? ""]); after(0)
    case "board": v.board.clearContents(); v.board.setString(str, forType: .string); after(0)
    case "marked": v.setMarkedText(str, selectedRange: NSRange(), replacementRange: NSRange()); after(60)
    case "text": say(["text": v.session.allText, "cols": Int(v.session.cols), "rows": Int(v.session.rowCount), "title": app.window.title, "frames": v.renderer.frames, "sheet": app.window.attachedSheet != nil, "cursor": [v.renderer.cursor.x, v.renderer.cursor.y]]); after(0)
    case "shot": if let i = v.renderer.snapshot() { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: str)) }; after(0)
    case "latency": var got: [Double] = [], left = Int(n[0]); func one() { guard left > 0 else { self.v.onFrame = nil; got.sort(); self.say(["latency_ms": got[got.count / 2], "p95_ms": got[got.count * 95 / 100], "samples": got.count]); self.after(0); return }; left -= 1; let x = self.v.renderer.cursor.x, t = CACurrentMediaTime(); var done = false; self.v.onFrame = { if !done, self.v.renderer.cursor.x != x { done = true; self.v.onFrame = nil; got.append((CACurrentMediaTime() - t) * 1000); DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { one() } } }; self.type("x") }; one()
    case "mark": say(["mark": str, "scale": app.window.backingScaleFactor, "terminal": v.session.memory]); after(n.first ?? 0)
    case "retina": if let r = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) { app.window.setFrameOrigin(NSPoint(x: r.frame.minX + 40, y: r.frame.minY + 40)) }; after(300)
    case "file": let end = Date().addingTimeInterval(60); func look() { if FileManager.default.fileExists(atPath: str) { self.after(0) } else if Date() > end { self.say(["failed": "file \(str)"]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { look() } } }; look()
    case "ui": app.window.layoutIfNeeded(); app.window.displayIfNeeded(); picture(str, over: s.count > 2 ? s[2] as? String ?? "" : ""); after(0)
    case "press": let end = Date().addingTimeInterval(10); func look() { if let b = self.all(Button.self, in: self.app.shell).last(where: { ($0.title == str || $0.accessibilityLabel() == str) && $0.enabled }) { b.scrollToVisible(b.bounds); self.click(b.convert(b.bounds, to: nil)); self.after(80) } else if Date() > end { self.say(["failed": "no button \(str)"]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { look() } } }; look()
    case "file-row": if let i = app.shell.side.tree.rows.firstIndex(where: { $0.e.path == str }) { let t = app.shell.side.tree; click(t.convert(t.rect(i), to: nil), s.count > 2 ? .shift : []) } else { say(["failed": "no file \(str)"]) }; after(80)
    case "card": let end = Date().addingTimeInterval(n.first ?? 30); func look() { if self.cards.contains(where: { $0.look.1 == str }) { self.after(150) } else if Date() > end { self.say(["failed": "no card \(str)", "text": self.cards.map { "\($0.look.1) \($0.failure?.message ?? "")" }.joined()]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { look() } } }; look()
    case "count": let end = Date().addingTimeInterval(15); func look() { if self.cards.count >= Int(n[0]), self.app.shell.point == nil { self.after(100) } else if Date() > end { self.say(["failed": "only \(self.cards.count) cards"]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { look() } } }; look()
    case "state": let sh = app.shell!; say(["cards": cards.map { ["state": $0.state.rawValue, "word": $0.look.1, "request": $0.request, "files": $0.files.map(\.path), "overlaps": $0.overlaps] as [String: Any] }, "point": sh.point != nil, "covers": sh.point?.covers ?? false, "targets": sh.point.map { p in p.labels } ?? [], "viewer": sh.viewer.body.lines.map(\.text).joined(separator: "\n"), "viewing": sh.viewer.what != nil, "terminal_focus": app.window.firstResponder === v, "project": sh.project?.name ?? "", "changes": sh.side.changes.list.map(\.path), "command": v.session.lastCommand?.command ?? "", "exit": Int(v.session.lastCommand?.exit ?? -1), "cwd": v.session.cwd ?? ""]); after(0)
    case "tabs": let d = app.shell.deck, l = d.tabs.list; say(["titles": l.map(\.title), "active": l.firstIndex { $0.id == d.tabs.active } ?? -1, "panes": d.visible.count, "pane": d.visible.firstIndex { $0 === d.term } ?? -1, "shells": d.terms.count, "sizes": d.visible.map { [Int($0.session.cols), Int($0.session.rowCount)] }, "folder": d.term?.session.cwd ?? "", "opened": d.opened, "found": d.find?.note ?? "", "picked": d.term?.session.selectedText ?? "", "focus": app.window.firstResponder === d.term]); after(0)
    case "open-link": mouse(.leftMouseDown, n[0], n[1], clicks: 1, .command); mouse(.leftMouseUp, n[0], n[1], clicks: 1, .command); after(60)
    case "over-link": let g = v.renderer.glyphs, k = app.window.backingScaleFactor; if let e = NSEvent.mouseEvent(with: .mouseMoved, location: v.convert(NSPoint(x: TermView.pad + (n[0] + 0.5) * Double(g.cellW) / k, y: TermView.pad + (n[1] + 0.5) * Double(g.cellH) / k), to: nil), modifierFlags: .command, timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { v.mouseMoved(with: e) }; after(100)
    case "bar": if let b = app.shell.deck.bars.first { let c = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil), to = NSPoint(x: c.x + n[0], y: c.y - n[1]); for (t, p) in [(NSEvent.EventType.leftMouseDown, c), (.leftMouseDragged, to), (.leftMouseUp, to)] { if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) } } }; after(150)
    case "seen": // The window as macOS composes it, without what lies behind it. Only Cue's own window is asked for.
      typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
      if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let i = unsafeBitCast(p, to: F.self)(.null, 8, UInt32(app.window.windowNumber), 1)?.takeRetainedValue() { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: str)); say(["seen": [i.width, i.height]]) } else { say(["seen": []]) }; after(0)
    case "ran": let end = Date().addingTimeInterval(20); func look() { if self.v.session.lastCommand?.exit != nil { self.after(100) } else if Date() > end { self.say(["failed": "the command did not end"]); self.app.quit(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { look() } } }; look()
    case "model": if app.shell.point?.choose(str) != true { say(["failed": "no model \(str)"]); return app.quit(nil) }; after(30)
    case "shell": DispatchQueue.global().async { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", str]; p.standardOutput = o; try? p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); DispatchQueue.main.async { self.say(["shell": String(decoding: d, as: UTF8.self)]); self.after(0) } }
    case "write": try? s[2].self is String ? (s[2] as! String).write(toFile: str, atomically: true, encoding: .utf8) : (); after(0)
    case "quit": app.quit(nil)
    default: say(["failed": "unknown step \(a)"]); app.quit(nil)
    }
  }
}
#endif
