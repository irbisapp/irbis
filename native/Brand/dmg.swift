// Draws the background of the disk image, once for normal and once for Retina screens. Usage: swift Brand/dmg.swift OUTPUT.tiff   (from the native folder)
import AppKit
import CoreText
for f in ["Geist-Regular", "Geist-Medium"] { CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Resources/\(f).ttf") as CFURL, .process, nil) }
// Taller than the window: it stays black under the last line whatever Finder shows there.
let W = 660.0, H = 520.0, out = CommandLine.arguments[1], left = 190.0, right = 470.0, mid = 236.0, side = 172.0
func white(_ a: Double) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
let ink = NSColor(srgbRed: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF5 / 255, alpha: 1)
func words(_ s: String, _ size: Double, _ c: NSColor, _ y: Double, medium: Bool = false) { let t = NSAttributedString(string: s, attributes: [.font: NSFont(name: medium ? "Geist-Medium" : "Geist-Regular", size: size)!, .foregroundColor: c]), w = t.size().width; t.draw(at: NSPoint(x: (W - w) / 2, y: y)) }
/// The two opposite round corners of the app icon.
func corners(_ r: NSRect, _ k: Double, _ n: Double) {
  let p = NSBezierPath(); p.lineWidth = 4; p.lineCapStyle = .butt
  p.move(to: NSPoint(x: r.minX, y: r.minY + n)); p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + n, y: r.minY), radius: k); p.line(to: NSPoint(x: r.minX + n, y: r.minY))
  p.move(to: NSPoint(x: r.maxX, y: r.maxY - n)); p.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.maxX - n, y: r.maxY), radius: k); p.line(to: NSPoint(x: r.maxX - n, y: r.maxY)); ink.setStroke(); p.stroke()
}
func draw() {
  NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
  let logo = NSImage(contentsOf: URL(fileURLWithPath: "Resources/brand/wordmark.svg"))!, lh = 26.0, lw = lh * logo.size.width / logo.size.height
  logo.draw(in: NSRect(x: (W - lw) / 2, y: 72, width: lw, height: lh), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
  for x in [left, right] {
    let r = NSRect(x: x - side / 2, y: mid - 84, width: side, height: side); white(0.07).setFill(); NSBezierPath(roundedRect: r, xRadius: 20, yRadius: 20).fill()
    // Finder writes the names in black, in light and in dark mode, because there is a picture behind them. On the dark box nobody could read that.
    let n = x == left ? 84.0 : 100.0; NSColor(srgbRed: 0xDC / 255, green: 0xDC / 255, blue: 0xDE / 255, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: x - n / 2, y: mid + 55, width: n, height: 22), xRadius: 11, yRadius: 11).fill()
  }
  corners(NSRect(x: right - side / 2, y: mid - 84, width: side, height: side).insetBy(dx: -7, dy: -7), 25, 46)
  let a = NSBezierPath(); a.lineWidth = 4; a.lineCapStyle = .butt; a.lineJoinStyle = .miter; let c = (left + right) / 2, y = mid + 2
  a.move(to: NSPoint(x: c - 24, y: y)); a.line(to: NSPoint(x: c + 20, y: y)); a.move(to: NSPoint(x: c + 9, y: y - 13)); a.line(to: NSPoint(x: c + 22, y: y)); a.line(to: NSPoint(x: c + 9, y: y + 13)); ink.setStroke(); a.stroke()
  words("Drag Irbis into Applications", 15, ink, 356, medium: true)
}
var parts: [String] = []
for k in [1, 2] {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * k, pixelsHigh: Int(H) * k, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; r.size = NSSize(width: W, height: H)
  let g = NSGraphicsContext(bitmapImageRep: r)!, t = NSAffineTransform(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true); t.translateX(by: 0, yBy: H); t.scaleX(by: 1, yBy: -1); t.concat(); draw(); g.flushGraphics()
  let f = out + "-\(k).png"; try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: f)); parts.append(f)
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil"); p.arguments = ["-cathidpicheck"] + parts + ["-out", out]; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); parts.forEach { try? FileManager.default.removeItem(atPath: $0) }; exit(p.terminationStatus)
