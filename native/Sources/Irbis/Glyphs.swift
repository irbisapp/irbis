import AppKit
import CoreText
import IrbisCore

/// Draws each glyph once with Core Text and keeps the pixels.
final class Glyphs {
  /// One byte a pixel for text, four for a color picture.
  struct Slot { var pixels: UnsafeMutablePointer<UInt8>, w: Int; var color: Bool }
  struct Key: Hashable { var code: UInt32; var cluster: String?; var style: UInt8; var wide: Bool }
  let scale: CGFloat, cellW: Int, cellH: Int, pad: Int
  private var slots: [Key: Slot?] = [:], fonts: [CTFont], ascent, descent: CGFloat, scratch: CGContext, colorScratch: CGContext?
  let underlineY: Int, line: Int
  /// Goes up when the glyphs were cleared, so rows must be built again.
  private(set) var generation = 0

  /// Every terminal on a screen shares one store of drawn letters.
  static func shared(_ scale: CGFloat) -> Glyphs { let k = "\(scale) \(style)"; if let g = made[k]?.g { return g }; made = made.filter { $0.value.g != nil }; let g = Glyphs(family: style.family, size: style.size, line: style.line, scale: scale); made[k] = Weak(g: g); return g }
  private struct Weak { weak var g: Glyphs? }; private static var made: [String: Weak] = [:]
  /// Your font, its size and the line height. Terminals take it the next time they are fitted.
  static var style: (family: String, size: CGFloat, line: CGFloat) = (Settings.ownFont, 13, 1.08)
  static func has(_ family: String) -> Bool { family == Settings.ownFont || NSFontManager.shared.availableMembers(ofFontFamily: family)?.isEmpty == false }
  /// Every font on this Mac whose letters are all the same width.
  static func families() -> [String] { let m = NSFontManager.shared; return [Settings.ownFont] + Set((m.availableFontNames(with: .fixedPitchFontMask) ?? []).compactMap { NSFont(name: $0, size: 12)?.familyName }).filter { !$0.hasPrefix(".") && $0 != Settings.ownFont && !$0.contains("Emoji") }.sorted() }

  static func register() { for n in ["GeistMono-Regular", "GeistMono-Bold", "GeistMono-Italic", "GeistMono-BoldItalic", "Geist-Regular", "Geist-Medium", "SymbolsNerdFontMono-Regular"] { if let u = Bundle.main.url(forResource: n, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) } } }
  init(family: String, size: CGFloat, line high: CGFloat = 1.08, scale: CGFloat) {
    self.scale = scale
    // Signs your font lacks come from Menlo, and icons from the Nerd Fonts symbols inside Irbis. The others know older codes, which some prompts still use.
    let extra = ["Menlo", "SymbolsNFM", "GeistMonoNFM-Regular", "MesloLGS NF"].map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) }
    let base = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontCascadeListAttribute: extra] as CFDictionary), regular = CTFontCreateWithFontDescriptor(base, size * scale, nil)
    let styled = { (t: CTFontSymbolicTraits) in CTFontCreateCopyWithSymbolicTraits(regular, 0, nil, t, [.traitBold, .traitItalic]) ?? regular }
    fonts = [regular, styled(.traitBold), styled(.traitItalic), styled([.traitBold, .traitItalic])]
    var ch: UniChar = 48, g: CGGlyph = 0, adv = CGSize.zero; CTFontGetGlyphsForCharacters(regular, &ch, &g, 1); CTFontGetAdvancesForGlyphs(regular, .horizontal, &g, &adv, 1)
    ascent = CTFontGetAscent(regular); descent = CTFontGetDescent(regular); let natural = ascent + descent + CTFontGetLeading(regular)
    cellW = max(1, Int(adv.width.rounded())); cellH = max(1, Int((natural * high).rounded(.up))); pad = Int(2 * scale); line = max(1, Int((CTFontGetUnderlineThickness(regular)).rounded()))
    let spare = (CGFloat(cellH) - ascent - descent) / 2; underlineY = min(cellH - line, Int((spare + ascent - CTFontGetUnderlinePosition(regular)).rounded()))
    scratch = CGContext(data: nil, width: cellW * 2 + pad * 2, height: cellH, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
  }
  func slot(_ k: Key, keep: Bool = false) -> Slot? { if let s = slots[k] { return s }; if slots.count > 4000, !keep { reset() }; let s = draw(k); slots[k] = .some(s); return s }
  private func reset() { for s in slots.values { s?.pixels.deallocate() }; slots.removeAll(); generation += 1 }
  deinit { for s in slots.values { s?.pixels.deallocate() } }

  /// Icons of the Nerd Fonts, but not the arrows and half circles of a prompt, which must touch their neighbors.
  static func icon(_ c: UInt32) -> Bool { (0xE000...0xF8FE).contains(c) && !(0xE0B0...0xE0D7).contains(c) || (0xF0000...0xFFFFD).contains(c) }
  private func draw(_ k: Key) -> Slot? {
    let text: String; if let c = k.cluster { text = c } else { guard let u = Unicode.Scalar(k.code), k.code > 32 else { return nil }; text = String(Character(u)) }
    let font = fonts[Int(k.style & 3)], span = k.wide ? 2 : 1, boxW = cellW * span, w = boxW + pad * 2
    let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true]))
    let runs = CTLineGetGlyphRuns(ctLine) as! [CTRun], used = runs.first.map { (CTRunGetAttributes($0) as NSDictionary)[kCTFontAttributeName] as! CTFont } ?? font, isColor = CTFontGetSymbolicTraits(used).contains(.traitColorGlyphs)
    let ctx: CGContext
    if isColor { if colorScratch == nil { colorScratch = CGContext(data: nil, width: cellW * 2 + pad * 2, height: cellH, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) }; ctx = colorScratch! } else { ctx = scratch }
    let full = CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height); if isColor { ctx.clear(full) } else { ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(full); ctx.setFillColor(gray: 1, alpha: 1) }
    ctx.saveGState(); ctx.setAllowsFontSmoothing(false); ctx.setShouldAntialias(true); ctx.textMatrix = .identity
    let width = CTLineGetTypographicBounds(ctLine, nil, nil, nil), c = k.code
    if k.cluster == nil, (0x2500...0x259F).contains(c) || (0xE0B0...0xE0BF).contains(c) {
      // Lines, blocks and prompt arrows must touch their neighbors, so they are stretched to the cell.
      let a = CTFontGetAscent(used), b = CTFontGetDescent(used), full = (0x2580...0x259F).contains(c) || c >= 0xE0B0, ink = full ? CTLineGetBoundsWithOptions(ctLine, .useGlyphPathBounds) : .zero
      if c == 0x2588 || (c >= 0xE0B0 && ink.height > 1 && ink.width > 1) { ctx.clip(to: CGRect(x: pad, y: 0, width: boxW, height: cellH)); if c == 0x2588 { ctx.fill(CGRect(x: pad, y: 0, width: boxW, height: cellH)) } else { ctx.translateBy(x: CGFloat(pad), y: 0); ctx.scaleBy(x: CGFloat(boxW) / ink.width, y: CGFloat(cellH) / ink.height); ctx.textPosition = CGPoint(x: -ink.minX, y: -ink.minY); CTLineDraw(ctLine, ctx) } }
      else { ctx.clip(to: CGRect(x: pad, y: 0, width: boxW, height: cellH)); ctx.translateBy(x: CGFloat(pad), y: 0); ctx.scaleBy(x: CGFloat(boxW) / max(1, width), y: CGFloat(cellH) / (a + b)); ctx.textPosition = CGPoint(x: 0, y: b); CTLineDraw(ctLine, ctx) }
    } else if k.cluster == nil, Self.icon(c), case let ink = CTLineGetBoundsWithOptions(ctLine, .useGlyphPathBounds), ink.width > 1, ink.height > 1 {
      // Next to a space an icon may be larger than a letter. It sits in the middle of the height of a capital letter.
      let cap = CTFontGetCapHeight(fonts[0]), room = CGFloat(cellW) * (k.wide ? 1.7 : 1), fit = min(room / ink.width, cap * 1.35 / ink.height, k.wide ? 1.7 : 1), mid = (CGFloat(cellH) - ascent - descent) / 2 + descent + cap / 2
      ctx.translateBy(x: CGFloat(pad) + (room - ink.width * fit) / 2, y: mid - ink.height * fit / 2); ctx.scaleBy(x: fit, y: fit); ctx.textPosition = CGPoint(x: -ink.minX, y: -ink.minY); CTLineDraw(ctLine, ctx)
    } else {
      let base = (CGFloat(cellH) - ascent - descent) / 2 + descent, fit = min(1, CGFloat(boxW) / max(1, width)); var x = CGFloat(pad)
      if fit < 0.98 { ctx.translateBy(x: x, y: base * (1 - fit)); ctx.scaleBy(x: fit, y: fit); x = 0 } else if span == 2 { x += max(0, (CGFloat(boxW) - width) / 2) }
      ctx.textPosition = CGPoint(x: x, y: base.rounded()); CTLineDraw(ctLine, ctx)
    }
    ctx.restoreGState()
    let n = isColor ? w * 4 : w, out = UnsafeMutablePointer<UInt8>.allocate(capacity: n * cellH), from = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<cellH { (out + y * n).update(from: from + y * ctx.bytesPerRow, count: n) }
    return Slot(pixels: out, w: w, color: isColor)
  }
}
