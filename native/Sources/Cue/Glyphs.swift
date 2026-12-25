import AppKit
import CoreText
import Metal

/// Draws each glyph once with Core Text and keeps it in a texture.
final class Glyphs {
  struct Slot { var x, y, w: UInt16; var color: Bool }
  struct Key: Hashable { var code: UInt32; var cluster: String?; var style: UInt8; var wide: Bool }
  let device: MTLDevice, scale: CGFloat, cellW: Int, cellH: Int, pad: Int
  private(set) var mask: MTLTexture, color: MTLTexture?
  private var slots: [Key: Slot?] = [:], maskAt = (x: 0, y: 0), colorAt = (x: 0, y: 0), fonts: [CTFont], ascent, descent: CGFloat, scratch: CGContext, colorScratch: CGContext?
  let underlineY: Int, line: Int
  static let side = 1024
  /// Goes up when the texture was cleared, so rows must be built again.
  private(set) var generation = 0

  static func register() { for n in ["Regular", "Bold", "Italic", "BoldItalic"] { if let u = Bundle.main.url(forResource: "GeistMono-\(n)", withExtension: "ttf") { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) } } }
  init(device: MTLDevice, family: String, size: CGFloat, scale: CGFloat) {
    self.device = device; self.scale = scale
    // Prompt symbols come from a Nerd Font when one is installed.
    let extra = ["GeistMono NFM", "GeistMonoNFM-Regular", "Symbols Nerd Font Mono", "SymbolsNFM", "MesloLGS NF", "Menlo"].map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) }
    let base = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontCascadeListAttribute: extra] as CFDictionary), regular = CTFontCreateWithFontDescriptor(base, size * scale, nil)
    let styled = { (t: CTFontSymbolicTraits) in CTFontCreateCopyWithSymbolicTraits(regular, 0, nil, t, [.traitBold, .traitItalic]) ?? regular }
    fonts = [regular, styled(.traitBold), styled(.traitItalic), styled([.traitBold, .traitItalic])]
    var ch: UniChar = 48, g: CGGlyph = 0, adv = CGSize.zero; CTFontGetGlyphsForCharacters(regular, &ch, &g, 1); CTFontGetAdvancesForGlyphs(regular, .horizontal, &g, &adv, 1)
    ascent = CTFontGetAscent(regular); descent = CTFontGetDescent(regular); let natural = ascent + descent + CTFontGetLeading(regular)
    cellW = max(1, Int(adv.width.rounded())); cellH = max(1, Int((natural * 1.08).rounded(.up))); pad = Int(2 * scale); line = max(1, Int((CTFontGetUnderlineThickness(regular)).rounded()))
    let spare = (CGFloat(cellH) - ascent - descent) / 2; underlineY = min(cellH - line, Int((spare + ascent - CTFontGetUnderlinePosition(regular)).rounded()))
    scratch = CGContext(data: nil, width: cellW * 2 + pad * 2, height: cellH, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Self.side, height: Self.side, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared; mask = device.makeTexture(descriptor: d)!
  }
  func slot(_ k: Key) -> Slot? { if let s = slots[k] { return s }; let s = draw(k); slots[k] = .some(s); return s }
  private func reset() { slots.removeAll(keepingCapacity: true); maskAt = (0, 0); colorAt = (0, 0); generation += 1 }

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
    } else {
      let base = (CGFloat(cellH) - ascent - descent) / 2 + descent, fit = min(1, CGFloat(boxW) / max(1, width)); var x = CGFloat(pad)
      if fit < 0.98 { ctx.translateBy(x: x, y: base * (1 - fit)); ctx.scaleBy(x: fit, y: fit); x = 0 } else if span == 2 { x += max(0, (CGFloat(boxW) - width) / 2) }
      ctx.textPosition = CGPoint(x: x, y: base.rounded()); CTLineDraw(ctLine, ctx)
    }
    ctx.restoreGState()
    var at = isColor ? colorAt : maskAt; if at.x + w > Self.side { at = (0, at.y + cellH) }; if at.y + cellH > Self.side { reset(); at = (0, 0) }
    if isColor, color == nil { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Self.side, height: Self.side, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared; color = device.makeTexture(descriptor: d) }
    (isColor ? color! : mask).replace(region: MTLRegionMake2D(at.x, at.y, w, cellH), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: ctx.bytesPerRow)
    let s = Slot(x: UInt16(at.x), y: UInt16(at.y), w: UInt16(w), color: isColor); at.x += w; if isColor { colorAt = at } else { maskAt = at }; return s
  }
}
