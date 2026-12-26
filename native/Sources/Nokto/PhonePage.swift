import AppKit
import CoreImage.CIFilterBuiltins
import NoktoCore

/// The picture to scan, with the code to type below it and the time that is left.
final class Scan: Pane {
  private let link: String, code: String, until: Date, over: () -> Void, far: Bool; private var timer: Timer?, picture: NSImage?
  init(_ l: String, _ c: String, _ u: Date, far r: Bool, over f: @escaping () -> Void) {
    far = r; link = l; code = c; until = u; over = f; super.init(); frame = NSRect(x: 0, y: 0, width: 540, height: 196); let q = CIFilter.qrCodeGenerator(); q.message = Data(l.utf8); q.correctionLevel = "M"
    if let o = q.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)), let g = CIContext().createCGImage(o, from: o.extent) { picture = NSImage(cgImage: g, size: NSSize(width: 160, height: 160)) }
    setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Code to scan with your iPhone’s camera." + (r ? "" : " Or type \(c)"))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToWindow() { timer?.invalidate(); timer = nil; guard window != nil else { return }; let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; if self.until < Date() { self.timer?.invalidate(); self.over() } else { self.needsDisplay = true } } }; t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); timer = t }
  override func draw(_ d: NSRect) {
    let b = NSRect(x: 10, y: 10, width: 176, height: 176); T.rgb(0xF5F5F5).setFill(); b.round(6).fill(); picture?.draw(in: b.insetBy(dx: 8, dy: 8), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)]); Head.mark(b.insetBy(dx: -8, dy: -8))
    let left = max(0, Int(until.timeIntervalSinceNow)), x: CGFloat = 224, w = bounds.width - x
    T.draw(T.str("Scan with your iPhone’s camera", T.ui(15, medium: true), T.text), NSRect(x: x, y: 34, width: w, height: 20)); T.draw(T.str("Works once. It ends in \(left / 60):\(String(format: "%02d", left % 60))", T.ui(), T.dim), NSRect(x: x, y: 58, width: w, height: 20))
    if far { return T.draw(T.str("The picture holds the key to this Mac. Only your phone should see it: do not send it to anyone or show it in a call.", T.ui(12), T.dim, line: 17, wrap: true), NSRect(x: x, y: 94, width: w, height: 60)) }
    T.draw(T.str(code, T.mono(18), T.text, line: 24), NSRect(x: x, y: 94, width: w, height: 24)); T.draw(T.str("The same code, to type. Tailscale has to be on on the phone too, with the same account.", T.ui(12), T.dim, line: 17, wrap: true), NSRect(x: x, y: 122, width: w, height: 40))
  }
}

extension SettingsSheet {
  /// Everything about the phone. What Tailscale has to do is asked for first, in plain words.
  func phoneRows(_ width: CGFloat) -> [Row] {
    let p = shell.phone, site = { (u: String) in { _ = NSWorkspace.shared.open(URL(string: u)!) } }, check = act("Check again") { p.check() }
    var r = [Row(name: "Use Nokto on my phone", note: "See and answer your agents from your iPhone. While this is off, nothing runs, listens or connects.", views: [Switch("Use Nokto on my phone", p.on) { [weak self] v in if v { p.turnOn() } else { p.turnOff() }; self?.build() }])]
    if p.on, p.relays { r.append(Row(name: "How they connect", note: p.way == .relay ? "Through Nokto’s relay. Nothing to install and no account. What it passes on is locked with a key only this Mac and your phone have. It can see that they talk, not what they say." : "Through your own Tailscale, with no server of Nokto. Needs their app and one account on both.", views: [Pick("How they connect", p.way == .relay ? "Relay" : "Tailscale", { ["Relay", "Tailscale"] }) { p.choose($0 == "Relay" ? .relay : .tailscale) }])) }
    let free = "Tailscale connects your own devices privately. It is free for personal use."
    switch p.phase {
    case .off: break
    case .looking: r.append(Row(name: "Looking for Tailscale"))
    case .need(.missing): r += [Row(name: "1. Get Tailscale on this Mac", note: free + " Take the download from their website, then sign in.", views: [act("Open the website") { site("https://tailscale.com/download/mac")() }]), Row(name: "2. Get Tailscale on your iPhone", note: "From the App Store. Sign in with the same account."), Row(name: "3. Come back here", views: [check])]
    case .need(.off): r.append(Row(name: "Tailscale is not running", note: "Open it on this Mac and turn it on.", views: [act("Open Tailscale") { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macsys") ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macos") { NSWorkspace.shared.open(u) } }, check]))
    case .need(.signedOut): r.append(Row(name: "Sign in to Tailscale", note: "Click its icon in the menu bar. Use the same account on your iPhone.", views: [check]))
    case .need(.noHttps): r += [Row(name: "Turn on HTTPS in Tailscale", note: "On their DNS page, turn on MagicDNS and HTTPS Certificates. The name of this Mac in Tailscale" + (p.look.host.isEmpty ? "" : ", \(p.look.host.components(separatedBy: ".")[0]),") + " then shows in a public list of certificates. Rename the Mac in Tailscale first if the name says something private.", views: [act("Open the page") { site("https://login.tailscale.com/admin/dns")() }, check])]
    case .need(.noUser), .need(.ready): r.append(Row(name: "Tailscale does not say who you are", note: "This Mac is signed in as a tagged device. Nokto needs your own account, so that nobody else gets in.", views: [check]))
    case .consent: r += [Row(name: "May Nokto add a private address to Tailscale?", note: "https://\(p.look.host)\nOnly devices signed in as \(p.look.login) can open it. It goes away when you turn this off or quit Nokto. It is never open to the internet. The name \(p.look.host.components(separatedBy: ".")[0]) shows in a public list of certificates, so rename this Mac in Tailscale first if it says something private.", views: [act("Allow", label: "Allow the private address") { p.agree() }])]
    case .starting(let u): r.append(Row(name: u == nil ? "Starting. The first time can take a minute" : "Tailscale wants your yes first", note: u == nil ? "" : "Its page opens in your browser. Nokto goes on by itself after that.", views: u.map { u in [act("Open the page") { NSWorkspace.shared.open(u) }] } ?? []))
    case .failed(let why): r.append(Row(name: "Not reachable right now", note: why + "\nNokto tries again by itself.", views: [act("Try again") { p.check() }]))
    case .on:
      r.append(Row(name: "Ready", note: (p.way == .relay ? "" : "\(p.address)\n") + "Only phones you pair can connect. This Mac has to be awake, with Nokto open."))
      if let c = p.pairing, let l = p.pairAddress { r.append(Row(name: "", below: Scan(l, c.code, c.until, far: p.way == .relay) { [weak self] in self?.build() })) }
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
