import AppKit
import CoreImage.CIFilterBuiltins
import NoktoCore

/// The picture to scan, and the time that is left.
final class Scan: Pane {
  private let link: String, until: Date, over: () -> Void; private var timer: Timer?, picture: NSImage?
  init(_ l: String, _ u: Date, over f: @escaping () -> Void) {
    link = l; until = u; over = f; super.init(); frame = NSRect(x: 0, y: 0, width: 540, height: 196); let q = CIFilter.qrCodeGenerator(); q.message = Data(l.utf8); q.correctionLevel = "M"
    if let o = q.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)), let g = CIContext().createCGImage(o, from: o.extent) { picture = NSImage(cgImage: g, size: NSSize(width: 160, height: 160)) }
    setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Code to scan with your iPhone’s camera.")
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToWindow() { timer?.invalidate(); timer = nil; guard window != nil else { return }; let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; if self.until < Date() { self.timer?.invalidate(); self.over() } else { self.needsDisplay = true } } }; t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); timer = t }
  override func draw(_ d: NSRect) {
    let b = NSRect(x: 10, y: 10, width: 176, height: 176); T.rgb(0xF5F5F5).setFill(); b.round(6).fill(); picture?.draw(in: b.insetBy(dx: 8, dy: 8), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)]); Head.mark(b.insetBy(dx: -8, dy: -8))
    let left = max(0, Int(until.timeIntervalSinceNow)), x: CGFloat = 224, w = bounds.width - x
    T.draw(T.str("Scan with your iPhone’s camera", T.ui(15, medium: true), T.text), NSRect(x: x, y: 34, width: w, height: 20)); T.draw(T.str("Works once. It ends in \(left / 60):\(String(format: "%02d", left % 60))", T.ui(), T.dim), NSRect(x: x, y: 58, width: w, height: 20))
    T.draw(T.str("The picture holds the key to this Mac. Only your phone should see it: do not send it to anyone or show it in a call.", T.ui(12), T.dim, line: 17, wrap: true), NSRect(x: x, y: 94, width: w, height: 60))
  }
}

extension SettingsSheet {
  /// Everything about the phone.
  func phoneRows(_ width: CGFloat) -> [Row] {
    let p = shell.phone
    var r = [Row(name: "Use Nokto on my phone", note: "See and answer your agents from your iPhone. Nothing to install and no account. While this is off, nothing connects.", views: [Switch("Use Nokto on my phone", p.on) { [weak self] v in if v { p.turnOn() } else { p.turnOff() }; self?.build() }])]
    switch p.phase {
    case .off: break
    case .starting: r.append(Row(name: "Connecting"))
    case .failed(let why): r.append(Row(name: "Not reachable right now", note: why + "\nNokto tries again by itself.", views: [act("Try again") { p.check() }]))
    case .on:
      r.append(Row(name: "Ready", note: "Only phones you pair can connect. This Mac has to be awake, with Nokto open. They meet at Nokto’s relay, which sees that they talk, but not what they say: only this Mac and your phone have the key."))
      if let c = p.pairing, let l = p.pairAddress { r.append(Row(name: "", below: Scan(l, c.until) { [weak self] in self?.build() })) }
      else if p.expecting != nil { r.append(Row(name: "Now open Nokto from your Home Screen", note: "The phone was scanned. It has 10 minutes to come back. If it asks for a code, show a new one here.", views: [act("New code") { p.newCode() }, act("Cancel") { p.cancelCode() }])) }
      else { r.append(Row(name: "Pair a phone", note: "Shows a picture to scan. It works once, for 2 minutes.", views: [act("Show the code") { p.newCode() }])) }
    }
    guard !p.devices.isEmpty else { return r }; r.append(Row(name: "Phones", head: true)); r.append(Row(name: "Cut off every phone", note: "At once. Each has to be paired again.", views: [act("Cut off all", label: "Cut off every phone") { p.cutAll() }]))
    for d in p.devices { r.append(d.ok ? Row(name: d.name, note: "Seen \(Shell.ago(d.seenAt).lowercased()). " + (d.face ? "Face ID is set up" : "Face ID is not set up yet") + (d.told ? ", notifications are on" : ""), views: [act("Remove", label: "Remove \(d.name)") { p.remove(d.id) }]) : Row(name: "\(d.name) wants to connect", note: "Choose the number it shows, if it is yours.", views: [act("Choose", label: "Choose the number of \(d.name)") { [weak self] in self?.shell.knock(d) }, act("Refuse", label: "Refuse \(d.name)") { p.remove(d.id) }])) }
    return r
  }
}

/// A phone wants in. You choose the number it shows out of three, so a yes always means that you looked at it.
final class Knock: Pane {
  final class Number: Button {
    override func draw(_ d: NSRect) {
      let lit = over || window?.firstResponder === self; T.white(down ? 0.18 : lit ? 0.12 : 0.05).setFill(); bounds.insetBy(dx: 6, dy: 6).round(8).fill(); if lit { Head.mark(bounds.insetBy(dx: 1, dy: 1)) }
      let s = T.str(title, T.mono(30), T.text, line: 38), w = s.size().width.rounded(.up); T.draw(s, NSRect(x: ((bounds.width - w) / 2).rounded(), y: ((bounds.height - 38) / 2).rounded(), width: w + 2, height: 38))
    }
  }
  let device: Phone.Device, numbers: [Number]; private let no: Button, later: () -> Void
  init(_ d: Phone.Device, _ l: [Int], choose: @escaping (Int) -> Void, refuse: @escaping () -> Void, later z: @escaping () -> Void) {
    device = d; later = z; numbers = l.map { n in Number("\(n)") { choose(n) } }; no = Button("Not my phone", .ghost, go: refuse); super.init(); fill = T.veil; numbers.forEach(addSubview); addSubview(no); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Which number is on your \(d.name)?")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  override func accessibilityChildren() -> [Any]? { numbers + [no] }
  private var box: NSRect { NSRect(x: ((bounds.width - 432) / 2).rounded(), y: max(48, ((bounds.height - 280) / 2).rounded()), width: 432, height: 280) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); let b = box; for (i, v) in numbers.enumerated() { v.frame = NSRect(x: b.minX + 24 + CGFloat(i) * 130, y: b.minY + 112, width: 124, height: 100) }; let w = no.wanted; no.frame = NSRect(x: b.midX - w.width / 2, y: b.maxY - 46, width: w.width, height: w.height); needsDisplay = true }
  override func draw(_ d: NSRect) {
    let b = box, r = b.insetBy(dx: 0.5, dy: 0.5).round(14); T.float.setFill(); r.fill(); T.line.setStroke(); r.stroke()
    func mid(_ s: NSAttributedString, _ y: CGFloat) { let w = min(s.size().width.rounded(.up) + 2, b.width - 32); T.draw(s, NSRect(x: (b.midX - w / 2).rounded(), y: b.minY + y, width: w, height: 24)) }
    mid(T.str("Which number is on your \(device.name)?", T.ui(16, medium: true), T.text, line: 24), 28); mid(T.str("It can then see your agents, and act on them with Face ID.", T.ui(), T.dim), 60)
  }
  override func mouseDown(with e: NSEvent) {}
  /// Esc leaves the phone waiting. It is still in Settings, Phone.
  override func keyDown(with e: NSEvent) {
    let l: [NSView] = numbers + [no], at = l.firstIndex { $0 === window?.firstResponder }, back = e.keyCode == 123 || (e.keyCode == 48 && e.modifierFlags.contains(.shift))
    if e.keyCode == 53 { later() } else if [48, 123, 124].contains(e.keyCode) { window?.makeFirstResponder(l[at.map { ($0 + (back ? l.count - 1 : 1)) % l.count } ?? (back ? l.count - 1 : 0)]) }
  }
}

extension Shell {
  /// A phone was scanned and wants in. The Mac has the last word.
  func knock(_ d: Phone.Device) {
    if let a = asking, a.device.id != d.id { return }; asking?.removeFromSuperview(); asking = nil; let l = phone.choices(d.id); guard !l.isEmpty else { return }
    let k = Knock(d, l, choose: { [weak self] n in guard let self else { return }; say(phone.choose(d.id, n) ? "Your \(d.name) is connected" : "That was another number. The \(d.name) was turned away", bad: phone.devices.allSatisfy { $0.id != d.id }) }, refuse: { [weak self] in self?.phone.remove(d.id) }, later: { [weak self] in self?.closeKnock() })
    k.frame = bounds; asking = k; addSubview(k); k.appear(scale: true); window?.deminiaturize(nil); window?.makeFirstResponder(k)
  }
  func closeKnock() { guard let k = asking else { return }; asking = nil; k.removeFromSuperview(); if let s = sheet { window?.makeFirstResponder(s) } else { focusTerm() } }
  /// Answered, or the phone went away. Then the next one may ask.
  func settleKnock() { guard let k = asking, !phone.waiting.contains(where: { $0.id == k.device.id }) else { return }; closeKnock(); if let d = phone.waiting.first { knock(d) } }
}
