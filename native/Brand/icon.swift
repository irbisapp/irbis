// Makes Resources/AppIcon.icns, for macOS before 26, and the icons of the Chrome button, the phone page and the website, from Resources/brand/mark.svg. Newer ones use Brand/AppIcon.icon. Usage: swift Brand/icon.swift   (from the native folder)
import AppKit
let mark = try! String(contentsOfFile: "Resources/brand/mark.svg", encoding: .utf8).components(separatedBy: " d=\"")[1].components(separatedBy: "\"")[0]
/// `bleed` fills the whole square, for phones that cut the corners themselves. Small ones have a larger leopard.
func svg(_ n: Int, bleed: Bool = false) -> String {
  let w = n <= 32 ? 84.0 : 74.0, k = w / 280, x = (100 - w) / 2, y = (100 - 226 * k) / 2 - 0.4
  return ##"<svg viewBox="0 0 100 100" width="1000" height="1000" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="g" x1="30" y1="0" x2="55" y2="62" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#3a3c40"/><stop offset="1" stop-color="#0c0c0d"/></linearGradient></defs><rect width="100" height="100" rx="\##(bleed ? 0 : 23)" fill="url(#g)"/><path transform="translate(\##(x) \##(y)) scale(\##(k)) translate(-20 -28)" fill="#E8EAED" d="\##(mark)"/></svg>"##
}
func picture(_ n: Int, pad: Double, bleed: Bool = false) -> Data {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high; let w = Double(n) - 2 * pad
  NSImage(data: Data(svg(n, bleed: bleed).utf8))!.draw(in: NSRect(x: pad, y: pad, width: w, height: w)); NSGraphicsContext.current!.flushGraphics(); return r.representation(using: .png, properties: [:])!
}
for n in [16, 32, 48, 128] { try! picture(n, pad: 0).write(to: URL(fileURLWithPath: "Resources/chrome/icon\(n).png")) }
for n in [180, 512] { try! picture(n, pad: 0, bleed: true).write(to: URL(fileURLWithPath: "../relay/page/icon-\(n).png")) }
try! picture(128, pad: 0).write(to: URL(fileURLWithPath: "../site/icon.png"))
let set = NSTemporaryDirectory() + "irbis-\(getpid()).iconset"; try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] { for scale in [1, 2] {
  let n = pt * scale // Apple's icon grid: the shape is 824 of 1024.
  try! picture(n, pad: (Double(n) * 100 / 1024).rounded()).write(to: URL(fileURLWithPath: set + "/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
} }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Resources/AppIcon.icns"]; try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(atPath: set); print("icon", p.terminationStatus)
