// Draws the background of the disk image, once for normal and once for Retina screens. Usage: swift Brand/dmg.swift OUTPUT.tiff   (from the native folder)
import AppKit
import CoreText
for f in ["Geist-Regular", "Geist-Medium"] { CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Resources/\(f).ttf") as CFURL, .process, nil) }
let W = 660.0, H = 420.0, out = CommandLine.arguments[1], left = 190.0, right = 470.0, mid = 208.0, side = 172.0
func white(_ a: Double) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
let ink = NSColor(srgbRed: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF5 / 255, alpha: 1), dim = NSColor(srgbRed: 0xA0 / 255, green: 0xA0 / 255, blue: 0xA0 / 255, alpha: 1)
func words(_ s: String, _ size: Double, _ c: NSColor, _ y: Double, medium: Bool = false) { let t = NSAttributedString(string: s, attributes: [.font: NSFont(name: medium ? "Geist-Medium" : "Geist-Regular", size: size)!, .foregroundColor: c]), w = t.size().width; t.draw(at: NSPoint(x: (W - w) / 2, y: y)) }
/// The two opposite round corners of the app icon.
func corners(_ r: NSRect, _ k: Double, _ n: Double) {
  let p = NSBezierPath(); p.lineWidth = 3; p.lineCapStyle = .round
  p.move(to: NSPoint(x: r.minX, y: r.minY + n)); p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + n, y: r.minY), radius: k); p.line(to: NSPoint(x: r.minX + n, y: r.minY))
  p.move(to: NSPoint(x: r.maxX, y: r.maxY - n)); p.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.maxX - n, y: r.maxY), radius: k); p.line(to: NSPoint(x: r.maxX - n, y: r.maxY)); ink.setStroke(); p.stroke()
}
func draw() {
  NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
  let logo = NSImage(contentsOf: URL(fileURLWithPath: "Resources/brand/wordmark.svg"))!, lw = 148.0, lh = lw * logo.size.height / logo.size.width
  logo.draw(in: NSRect(x: (W - lw) / 2, y: 44, width: lw, height: lh), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
  for x in [left, right] {
    let r = NSRect(x: x - side / 2, y: mid - 84, width: side, height: side); white(0.07).setFill(); NSBezierPath(roundedRect: r, xRadius: 20, yRadius: 20).fill()
    // Finder writes the name in black or in white, as macOS is set to light or dark. Both can be read on this gray.
    let n = x == left ? 88.0 : 104.0; NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: x - n / 2, y: mid + 54, width: n, height: 22), xRadius: 11, yRadius: 11).fill()
  }
  corners(NSRect(x: right - side / 2, y: mid - 84, width: side, height: side).insetBy(dx: -7, dy: -7), 25, 46)
  let a = NSBezierPath(); a.lineWidth = 3; a.lineCapStyle = .round; a.lineJoinStyle = .round; let c = (left + right) / 2, y = mid + 2
  a.move(to: NSPoint(x: c - 24, y: y)); a.line(to: NSPoint(x: c + 20, y: y)); a.move(to: NSPoint(x: c + 8, y: y - 12)); a.line(to: NSPoint(x: c + 20, y: y)); a.line(to: NSPoint(x: c + 8, y: y + 12)); ink.setStroke(); a.stroke()
  words("Drag Nokto into Applications", 15, ink, 328, medium: true); words("If macOS blocks it the first time: System Settings, Privacy & Security, Open Anyway", 11.5, dim, 356)
}
var parts: [String] = []
for k in [1, 2] {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * k, pixelsHigh: Int(H) * k, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; r.size = NSSize(width: W, height: H)
  let g = NSGraphicsContext(bitmapImageRep: r)!, t = NSAffineTransform(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true); t.translateX(by: 0, yBy: H); t.scaleX(by: 1, yBy: -1); t.concat(); draw(); g.flushGraphics()
  let f = out + "-\(k).png"; try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: f)); parts.append(f)
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil"); p.arguments = ["-cathidpicheck"] + parts + ["-out", out]; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); parts.forEach { try? FileManager.default.removeItem(atPath: $0) }; exit(p.terminationStatus)
