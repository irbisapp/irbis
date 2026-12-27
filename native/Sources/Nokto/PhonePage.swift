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
    for d in p.devices { r.append(d.ok ? Row(name: d.name, note: "Seen \(Shell.ago(d.seenAt).lowercased()). " + (d.face ? "Face ID is set up" : "Face ID is not set up yet") + (d.told ? ", notifications are on" : ""), views: [act("Remove", label: "Remove \(d.name)") { p.remove(d.id) }]) : Row(name: "\(d.name) wants to connect", note: "It shows the number \(d.number). Allow it only if it is yours and the number is the same.", views: [act("Allow", label: "Allow \(d.name)") { p.confirm(d.id) }, act("Refuse", label: "Refuse \(d.name)") { p.remove(d.id) }])) }
    return r
  }
}

extension Shell {
  /// A phone was scanned and wants in. The Mac has the last word.
  func knock(_ d: Phone.Device) {
    guard let w = window, w.attachedSheet == nil else { return }; let a = NSAlert(); a.messageText = "Is this your \(d.name)?"; a.informativeText = "It shows the number \(d.number). Allow it only if the number is the same. It can then see your agents, and act on them with Face ID."; a.addButton(withTitle: "Allow"); a.addButton(withTitle: "Refuse"); w.deminiaturize(nil)
    a.beginSheetModal(for: w) { [weak self] in guard let self, phone.devices.contains(where: { $0.id == d.id && !$0.ok }) else { return }; if $0 == .alertFirstButtonReturn { phone.confirm(d.id) } else if $0 == .alertSecondButtonReturn { phone.remove(d.id) } }
  }
}
