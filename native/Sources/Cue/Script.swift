import AppKit
import CueCore

/// Drives the real window with real key and mouse events, for tests. One JSON array per line, results go to CUE_OUT.
final class Script {
  private var steps: [[Any]], app: App, out: FileHandle?
  init(_ file: String, _ app: App) { self.app = app; steps = (try? String(contentsOfFile: file, encoding: .utf8))?.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] } ?? []; if let o = ProcessInfo.processInfo.environment["CUE_OUT"] { FileManager.default.createFile(atPath: o, contents: nil); out = FileHandle(forWritingAtPath: o) } }
  private var v: TermView { app.view }
  private func say(_ d: [String: Any]) { if let j = try? JSONSerialization.data(withJSONObject: d) { out?.write(j + Data("\n".utf8)) } }
  private func after(_ ms: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000) { self.next() } }
  private static let codes: [Character: UInt16] = { var m: [Character: UInt16] = [:]; for (c, k) in zip("asdfhgzxcv", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] as [UInt16]) { m[c] = k }; for (c, k) in zip("bqweryt123465=97-80]ou[ip", [11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35] as [UInt16]) { m[c] = k }; for (c, k) in zip("lj'k;\\,/nm.", [37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47] as [UInt16]) { m[c] = k }; m[" "] = 49; m["`"] = 50; return m }()
  private static let shifted = Dictionary(uniqueKeysWithValues: zip("!@#$%^&*()_+{}|:\"<>?~", "1234567890-=[]\\;',./`"))
  private static let named: [String: (UInt16, String)] = ["return": (36, "\r"), "escape": (53, "\u{1b}"), "tab": (48, "\t"), "delete": (51, "\u{7f}"), "up": (126, "\u{F700}"), "down": (125, "\u{F701}"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}")]
  func press(_ code: UInt16, _ chars: String, _ plain: String, _ f: NSEvent.ModifierFlags = []) { if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: plain, isARepeat: false, keyCode: code) { if f.contains(.command) { if let i = NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: { $0.keyEquivalent == plain }), let a = i.action { NSApp.sendAction(a, to: v, from: i) } } else { v.keyDown(with: e) } } }
  private func type(_ s: String) { for c in s { let low = Self.shifted[c] ?? Character(c.lowercased()), up = c.isUppercase || Self.shifted[c] != nil; press(Self.codes[low] ?? 0, String(c), String(low), up ? .shift : []) } }
  private func mouse(_ t: NSEvent.EventType, _ x: Double, _ y: Double, clicks: Int = 1) { let s = app.window.backingScaleFactor, g = v.renderer.glyphs, p = v.convert(NSPoint(x: TermView.pad + (x + 0.5) * Double(g.cellW) / s, y: TermView.pad + (y + 0.5) * Double(g.cellH) / s), to: nil); if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) { switch t { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseDragged: v.mouseDragged(with: e); default: v.mouseUp(with: e) } } }
  func next() {
    guard !steps.isEmpty else { return }; let s = steps.removeFirst(), a = s.first as? String ?? "", str = s.count > 1 ? s[1] as? String ?? "" : "", n = s.dropFirst().compactMap { ($0 as? NSNumber)?.doubleValue }
    switch a {
    case "type": type(str); after(30)
    case "key": let (c, t) = Self.named[str] ?? (0, ""); press(c, t, t); after(30)
    case "ctrl": let c = Character(str); press(Self.codes[c]!, String(UnicodeScalar(c.asciiValue! & 31)), str, .control); after(30)
    case "cmd": press(Self.codes[Character(str)]!, str, str, .command); after(60)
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
    case "quit": app.quit(nil)
    default: say(["failed": "unknown step \(a)"]); app.quit(nil)
    }
  }
}
