// Makes Resources/AppIcon.icns, for macOS before 26, from the drawing in NOKTO_SPEC.md section 10. Newer ones use Brand/AppIcon.icon. Usage: swift Brand/icon.swift   (from the native folder)
import AppKit
func svg(_ line: Double) -> String { ##"<svg viewBox="0 0 100 100" width="1000" height="1000" xmlns="http://www.w3.org/2000/svg"><rect width="100" height="100" rx="23" fill="#000"/><path d="M29 58V41a12 12 0 0 1 12-12h17M71 42v17a12 12 0 0 1-12 12H42" fill="none" stroke="#F5F5F5" stroke-width="\##(line)"/><rect x="44" y="41" width="12" height="18" fill="#F5F5F5"/></svg>"## }
let set = NSTemporaryDirectory() + "nokto-\(getpid()).iconset"; try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] { for scale in [1, 2] {
  let n = pt * scale, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
  // Apple's icon grid: the shape is 824 of 1024. Lines are a little thicker at 16 and 32 pixels.
  let pad = (Double(n) * 100 / 1024).rounded(), w = Double(n) - 2 * pad; NSImage(data: Data(svg(n <= 32 ? 12 : 10).utf8))!.draw(in: NSRect(x: pad, y: pad, width: w, height: w)); NSGraphicsContext.current!.flushGraphics()
  try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: set + "/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
} }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Resources/AppIcon.icns"]; try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(atPath: set); print("icon", p.terminationStatus)
