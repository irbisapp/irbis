import Foundation

extension RGB {
  /// How bright it looks, from 0 to 1, the way WCAG counts it.
  public var glow: Double { Self.steps[Int(r)] * 0.2126 + Self.steps[Int(g)] * 0.7152 + Self.steps[Int(b)] * 0.0722 }
  private static let steps: [Double] = (0...255).map { let v = Double($0) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
  /// 1 is the same color, 21 is black on white.
  public func contrast(_ o: RGB) -> Double { let a = glow, b = o.glow; return (max(a, b) + 0.05) / (min(a, b) + 0.05) }
  /// Part of the way to black or white.
  func toward(_ to: Double, _ k: Double) -> RGB { let f = { (v: UInt8) in UInt32((Double(v) + (to - Double(v)) * k).rounded()) }; return RGB(f(r) << 16 | f(g) << 8 | f(b)) }
}
/// For the light look. Programs print pale text because they expect a black terminal. What would be lost there is turned round when it has no hue, so white is as strong as before and gray as quiet, and gets darker when it has one.
public struct Shades {
  public static let least = 4.5; private var known: [UInt64: RGB] = [:]; public init() {}
  private static func key(_ c: RGB) -> UInt64 { UInt64(c.r) << 16 | UInt64(c.g) << 8 | UInt64(c.b) }
  public mutating func ink(_ c: RGB, on back: RGB) -> RGB {
    let k = Self.key(c) << 24 | Self.key(back); if let v = known[k] { return v }; var v = c
    if c.contrast(back) < Self.least, back.glow > 0.5, max(c.r, c.g, c.b) - min(c.r, c.g, c.b) <= 24 { v = RGB(UInt32(255 - c.r) << 16 | UInt32(255 - c.g) << 8 | UInt32(255 - c.b)) }; let c = v
    if c.contrast(back) < Self.least { let to: Double = RGB(0).contrast(back) >= RGB(0xFFFFFF).contrast(back) ? 0 : 255; for n in 1...20 { v = c.toward(to, Double(n) / 20); if v.contrast(back) >= Self.least { break } } }
    if known.count > 4096 { known = [:] }; known[k] = v; return v
  }
}
extension Cell {
  /// Blocks, lines and the wedges of a prompt are pictures: their color has to match what is next to them.
  public var solid: Bool { 0x2500...0x259F ~= code || 0xE0B0...0xE0D7 ~= code }
}
extension Theme {
  /// The same choice on the light look. Where a theme has a light version of its own, that one. White stays white, for text on a block of color.
  static let bright: [String: Theme] = [
    "Nokto": Theme(bright: [0x1F1F1F, 0xB3261A, 0x0A6338, 0x6F4E00, 0x0A4FBA, 0x7630AE, 0x095D6D, 0xD4D4D4, 0x5E5E5E, 0xB3261A, 0x0A6338, 0x6F4E00, 0x0A4FBA, 0x7630AE, 0x095D6D, 0xFFFFFF], text: 0x141414),
    "Dracula": Theme(bright: [0x1F1F1F, 0xCB3A2A, 0x14710A, 0x846E15, 0x644AC9, 0xA3144D, 0x036A96, 0xD4D4D4, 0x6C664B, 0xCB3A2A, 0x14710A, 0x846E15, 0x644AC9, 0xA3144D, 0x036A96, 0xFFFFFF], text: 0x1F1F1F),
    "Nord": Theme(bright: [0x2E3440, 0xBF616A, 0x5F7F45, 0x9A7015, 0x4C6F9C, 0x8F5F87, 0x3B7C8C, 0xD4D4D4, 0x616E88, 0xBF616A, 0x5F7F45, 0x9A7015, 0x4C6F9C, 0x8F5F87, 0x3B7C8C, 0xFFFFFF], text: 0x2E3440),
    "Gruvbox": Theme(bright: [0x3C3836, 0x9D0006, 0x79740E, 0xB57614, 0x076678, 0x8F3F71, 0x427B58, 0xD4D4D4, 0x928374, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xFFFFFF], text: 0x3C3836),
    "Solarized": Theme(bright: [0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xD4D4D4, 0x93A1A1, 0xCB4B16, 0x859900, 0xB58900, 0x268BD2, 0x6C71C4, 0x2AA198, 0xFFFFFF], text: 0x475B62),
    "One Dark": Theme(bright: [0x383A42, 0xE45649, 0x50A14F, 0xC18401, 0x4078F2, 0xA626A4, 0x0184BC, 0xD4D4D4, 0xA0A1A7, 0xE45649, 0x50A14F, 0xC18401, 0x4078F2, 0xA626A4, 0x0184BC, 0xFFFFFF], text: 0x383A42),
    "Catppuccin": Theme(bright: [0x5C5F77, 0xD20F39, 0x40A02B, 0xDF8E1D, 0x1E66F5, 0xEA76CB, 0x179299, 0xD4D4D4, 0x7C7F93, 0xD20F39, 0x40A02B, 0xDF8E1D, 0x1E66F5, 0xEA76CB, 0x179299, 0xFFFFFF], text: 0x4C4F69),
    "Tokyo Night": Theme(bright: [0x343B58, 0xF52A65, 0x587539, 0x8C6C3E, 0x2E7DE9, 0x9854F1, 0x007197, 0xD4D4D4, 0x848CB5, 0xF52A65, 0x587539, 0x8C6C3E, 0x2E7DE9, 0x9854F1, 0x007197, 0xFFFFFF], text: 0x3760BF),
  ]
  init(bright a: [UInt32], text: UInt32) { self.init(ansi: a, text: text); background = RGB(0xE6E6E8) }
  public static func named(_ n: String, light: Bool) -> Theme { light ? bright[n] ?? own.first { $0.name == n && $0.sound }?.theme(light: true) ?? bright["Nokto"]! : named(n) }
}
