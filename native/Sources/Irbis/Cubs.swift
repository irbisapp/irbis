import AppKit
import IrbisCore

extension T {
  private static var sheets: [String: [CGImage]] = [:]
  /// A cub without its eyes, then its eyes open, happy and asleep. The drawings are in brand/irbis-cubs.
  static func cub(_ c: Cub.Cat, big: Bool) -> [CGImage] {
    let k = "\(c.rawValue)-\(big ? 192 : 64)"; if let l = sheets[k] { return l }
    guard let u = Bundle.main.resourceURL?.appendingPathComponent("cubs/\(k).png"), let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return [] }
    let n = i.height, l = (0..<4).compactMap { i.cropping(to: CGRect(x: $0 * n, y: 0, width: n, height: n)) }; sheets[k] = l; return l
  }
  static let den = pair(0x33373D, 0xC3C6CC)
  /// One that sits still, for menus and buttons.
  static func cub(_ c: Cub.Cat, _ w: CGFloat) -> NSImage? {
    let l = cub(c, big: w > 32); guard l.count == 4 else { return nil }; let i = NSImage(size: NSSize(width: w, height: w), flipped: false) { r in r.round(w * 0.24).addClip(); den.setFill(); r.fill(); let g = NSGraphicsContext.current!.cgContext; g.interpolationQuality = .high; g.draw(l[0], in: r); g.draw(l[1], in: r); return true }; i.cacheMode = .never; return i
  }
}

/// A cub in its den. It reads while the agent works, hops when it needs you, smiles when a fix is proven and sleeps once you decided.
/// Only the eyes and the stretch of the body move, inside Core Animation. One that is not at work moves nothing at all.
final class CubLayer: CALayer {
  private let den = CALayer(), body = CALayer(), eyes = CALayer(), dot = CALayer(), w: CGFloat, big: Bool; private(set) var cat: Cub.Cat?, pose: Cub.Pose?; private var ink: NSColor?
  init(_ size: CGFloat) {
    w = size; big = size > 32; super.init(); bounds = CGRect(x: 0, y: 0, width: w, height: w); let q = NSNull(); for l in [self, den, body, eyes, dot] { l.actions = ["position": q, "bounds": q, "contents": q, "transform": q, "opacity": q, "backgroundColor": q, "hidden": q, "sublayers": q] }
    den.frame = bounds; body.anchorPoint = CGPoint(x: 0.5, y: 1); body.frame = bounds; eyes.frame = bounds; for l in [body, eyes] { l.minificationFilter = big ? .trilinear : .linear }; body.addSublayer(eyes); den.addSublayer(body); addSublayer(den)
    // The dot sits in a round notch of the corner, so it stays readable on every cub.
    let r = CGRect(x: 0, y: 0, width: w, height: w), k = max(8, (w * 0.22).rounded()), at = CGRect(x: w - k + 1, y: w - k + 1, width: k, height: k), shape = CAShapeLayer(), round = CGPath(roundedRect: r, cornerWidth: w * 0.24, cornerHeight: w * 0.24, transform: nil)
    shape.path = round.subtracting(CGPath(ellipseIn: at.insetBy(dx: -2.5, dy: -2.5), transform: nil)); notch = shape.path!; whole = round; shape.actions = ["path": q]; den.mask = shape; dot.frame = at; dot.cornerRadius = k / 2; addSublayer(dot)
  }
  private var notch: CGPath!, whole: CGPath!
  override init(layer: Any) { let o = layer as! CubLayer; w = o.w; big = o.big; super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ c: Cub.Cat, _ p: Cub.Pose, dot d: NSColor? = nil, seed: String = "") {
    let was = pose; if c != cat { let l = T.cub(c, big: big); if l.count == 4 { body.contents = l[0]; cat = c; pose = nil } }; ink = d; tint(); dot.isHidden = d == nil; (den.mask as? CAShapeLayer)?.path = d == nil ? whole : notch; guard p != pose, let l = cat.map({ T.cub($0, big: big) }) else { return }
    pose = p; body.removeAllAnimations(); eyes.removeAllAnimations(); eyes.contents = p == .happy ? l[2] : p == .sleeps ? l[3] : l[1]; let flip: CGFloat = [.tiger, .lynx, .puma].contains(c) ? -1 : 1
    let s: (CGFloat, CGFloat) = switch p { case .asks: (1.05, 1.08); case .sad: (1.02, 0.94); case .sleeps: (1.02, 0.95); default: (1, 1) }; body.transform = CATransform3DMakeScale(s.0, s.1, 1); eyes.transform = CATransform3DMakeTranslation(0, p == .sad ? w * 0.025 : 0, 0); guard !T.still else { return }
    func run(_ l: CALayer, _ key: String, _ v: [Any], _ t: [Double], _ d: Double, steps: Bool = false, forever: Bool = true, fps: Float = 24) {
      let a = CAKeyframeAnimation(keyPath: key); a.values = v; a.keyTimes = t.map { NSNumber(value: $0) }; a.duration = d; if steps { a.calculationMode = .discrete } else { a.timingFunctions = (1..<v.count).map { _ in CAMediaTimingFunction(name: .easeInEaseOut) } }
      if forever { a.repeatCount = .infinity; a.isRemovedOnCompletion = false; a.timeOffset = Double(seed.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % 97) / 97 * d }; a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: fps * 2, preferred: fps); l.add(a, forKey: key + (steps ? " steps" : ""))
    }
    let hop = { (x: CGFloat, y: CGFloat) in NSValue(caTransform3D: CATransform3DMakeScale(s.0 * x, s.1 * y, 1)) }
    switch p {
    case .works: // Along the line, a little at a time, and back to the start of the next one.
      let look = { (x: CGFloat, y: CGFloat) in NSValue(caTransform3D: CATransform3DMakeTranslation(x * self.w * 0.034, (y - x * 0.24 * flip) * self.w * 0.034, 0)) }
      run(eyes, "transform", [look(-1, 0.8), look(-1, 0.8), look(-0.3, 0.8), look(-0.3, 0.8), look(0.4, 0.8), look(0.4, 0.8), look(1, 0.8), look(1, 0.8), look(-1, 0.8)], [0, 0.17, 0.21, 0.38, 0.42, 0.6, 0.64, 0.9, 1], 3.4); run(eyes, "contents", [l[1], l[3], l[1]], [0, 0.93, 0.965, 1], 4.3, steps: true); run(body, "transform", [hop(1, 1), hop(1.008, 0.978), hop(1, 1)], [0, 0.5, 1], 1.7)
    case .asks: run(body, "transform", [hop(1, 1), hop(1.05, 0.88), hop(0.95, 1.08), hop(1.03, 0.95), hop(1.04, 0.9), hop(0.96, 1.06), hop(1.02, 0.97), hop(1, 1), hop(1, 1)], [0, 0.03, 0.065, 0.1, 0.13, 0.165, 0.2, 0.23, 1], 4.2, fps: 40); run(eyes, "contents", [l[1], l[3], l[1]], [0, 0.6, 0.635, 1], 4.2, steps: true)
    case .happy where was != nil && was != .happy: run(body, "transform", [hop(1, 1), hop(1.06, 0.86), hop(0.94, 1.09), hop(1.03, 0.95), hop(1, 1)], [0, 0.25, 0.55, 0.8, 1], 0.6, forever: false, fps: 60)
    default: break }
  }
  /// Once, to say that it is your turn.
  func hop() { guard !T.still else { return }; let a = CAKeyframeAnimation(keyPath: "transform"); a.values = [(1, 1), (1.06, 0.86), (0.94, 1.09), (1.03, 0.95), (1, 1)].map { NSValue(caTransform3D: CATransform3DMakeScale($0.0, $0.1, 1)) }; a.keyTimes = [0, 0.25, 0.55, 0.8, 1]; a.duration = 0.6; a.timingFunctions = (0..<4).map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }; a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 120, preferred: 60); body.add(a, forKey: "hop") }
  /// Light became dark, or the other way round.
  func tint() { den.backgroundColor = T.den.cgColor; dot.backgroundColor = ink?.cgColor }
  /// The way in, after the brackets have landed.
  func arrive() { guard !T.still else { return }; let a = CASpringAnimation(keyPath: "transform.scale"); a.fromValue = 0.3; a.toValue = 1; a.mass = 0.7; a.stiffness = 260; a.damping = 16; a.duration = a.settlingDuration; add(a, forKey: "arrive") }
}

/// A cub that can be pressed.
final class CubView: Button {
  let cub: CubLayer, size: CGFloat
  init(_ w: CGFloat, label: String = "Cub", go g: @escaping () -> Void = {}) { size = w; cub = CubLayer(w); super.init("", .ghost, go: g); layer?.addSublayer(cub); setAccessibilityLabel(label); frame = NSRect(x: 0, y: 0, width: w, height: w); layer?.masksToBounds = false }
  required init?(coder: NSCoder) { fatalError() }
  override var wanted: NSSize { NSSize(width: size, height: size) }
  override func layout() { super.layout(); place() }; override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place() }
  private func place() { CATransaction.begin(); CATransaction.setDisableActions(true); cub.position = CGPoint(x: bounds.midX, y: size / 2); CATransaction.commit() }
  override func draw(_ d: NSRect) { if on || over && enabled || window?.firstResponder === self { let p = NSRect(x: bounds.midX - size / 2, y: 0, width: size, height: size).insetBy(dx: -2.5, dy: -2.5).round(size * 0.24 + 2.5); p.lineWidth = 1.5; (on ? T.text : window?.firstResponder === self ? T.blue : T.line).setStroke(); p.stroke() } }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); cub.tint() }
}

/// What the four faces mean, shown by cubs that do it. Or all eight, to choose one from.
final class Den: Pane {
  private var cells: [(CubView, String)] = []; private let step: CGFloat, w: CGFloat
  override init() {
    step = 0; w = 56; super.init(); for (c, p, d, t) in [(.snow, .works, T.blue, "Reads while\nit works"), (.tiger, .asks, T.yellow, "Hops when it\nneeds you"), (.clouded, .happy, T.green, "Smiles when\na fix is proven"), (.cheetah, .sleeps, T.gray, "Sleeps once\nyou decided")] as [(Cub.Cat, Cub.Pose, NSColor, String)] { let v = CubView(w); v.enabled = false; v.cub.show(c, p, dot: d, seed: c.rawValue); v.setAccessibilityElement(false); cells.append((v, t)); addSubview(v) }; frame.size.height = 128
  }
  init(_ now: Cub.Cat, _ put: @escaping (Cub.Cat) -> Void) {
    step = 1; w = 48; super.init(); for c in Cub.Cat.allCases { let v = CubView(w, label: c.name) { put(c) }; v.toolTip = c.name; v.on = c == now; v.setAccessibilityRole(.radioButton); v.cub.show(c, c == now ? .happy : .sits); cells.append((v, "")); addSubview(v) }; frame.size.height = 70
  }
  required init?(coder: NSCoder) { fatalError() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let k = CGFloat(cells.count), one = step == 0 ? min(140, n.width / k) : min(w + 14, (n.width - 6) / k); for (i, c) in cells.enumerated() { c.0.setFrameOrigin(NSPoint(x: CGFloat(i) * one + 3, y: 14)) }; needsDisplay = true }
  override func draw(_ d: NSRect) { for (v, t) in cells where !t.isEmpty { T.draw(T.str(t, T.ui(12), T.dim, line: 17, wrap: true), NSRect(x: v.frame.minX, y: v.frame.maxY + 12, width: 128, height: 34)) } }
}

/// A few lines of text with a visible edge.
final class Slip: Pane, NSTextViewDelegate {
  private let scroll = NSScrollView(), text = NSTextView(), hint: String, put: (String) -> Void
  init(_ v: String, hint h: String, label: String, _ p: @escaping (String) -> Void) {
    hint = h; put = p; super.init(); frame.size.height = 104; text.string = v; text.font = T.ui(13); text.textColor = T.text; text.insertionPointColor = T.text; text.drawsBackground = false; text.isRichText = false; text.allowsUndo = true; text.isAutomaticQuoteSubstitutionEnabled = false; text.isAutomaticDashSubstitutionEnabled = false; text.textContainerInset = NSSize(width: 5, height: 8); text.delegate = self; text.setAccessibilityLabel(label)
    text.isVerticallyResizable = true; text.autoresizingMask = [.width]; scroll.documentView = text; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; addSubview(scroll)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); scroll.frame = bounds.insetBy(dx: 1, dy: 1); text.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(text.frame.height, scroll.contentSize.height))) }
  func textDidChange(_ n: Notification) { needsDisplay = true; put(text.string) }
  /// Tab goes on to the next control, as in the other fields.
  func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool { switch s { case #selector(insertTab(_:)): window?.selectNextKeyView(nil); return true; case #selector(insertBacktab(_:)): window?.selectPreviousKeyView(nil); return true; default: return false } }
  override func draw(_ d: NSRect) { T.white(0.06).setFill(); bounds.round(6).fill(); T.border.setStroke(); bounds.insetBy(dx: 0.5, dy: 0.5).round(6).stroke(); if text.string.isEmpty { T.draw(T.str(hint, T.ui(), T.quiet, line: 18, wrap: true), NSRect(x: 11, y: 9, width: bounds.width - 22, height: 60)) } }
  func write(_ s: String) { text.string = s; textDidChange(Notification(name: NSText.didChangeNotification)) }
}
