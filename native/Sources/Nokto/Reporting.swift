import AppKit
import NoktoCore

/// "Report a problem": you write what happened, and see every word that would go out. It opens in your browser, and you send it there. Nokto itself sends nothing.
final class ReportSheet: Pane {
  private let title = Field("What went wrong?", label: "What went wrong"), body = Area("What did you do, and what did you expect to happen?", label: "More about it"), scroll = NSScrollView(), all = NSTextView(usingTextLayoutManager: false)
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close") { [weak self] in self?.close() }; private lazy var no = Button("Cancel") { [weak self] in self?.close() }
  private lazy var copy = Button("Copy", .ghost) { [weak self] in guard let self else { return }; put(text); say("Copied", false) }; private lazy var yes = Button("Open on GitHub", .main) { [weak self] in self?.go() }
  private var add: Switch?, with = true; private let crash: Trouble.Crash?, facts: String, home: String
  var close: () -> Void = {}, say: (String, Bool) -> Void = { _, _ in }, visit: (String) -> Void = { _ in }, put: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
  init(_ c: Trouble.Crash?, facts f: String, home h: String) {
    crash = c; facts = f; home = h; super.init(); fill = T.veil; if c != nil { title.stringValue = "Nokto closed unexpectedly"; add = Switch("Add the crash", true) { [weak self] v in self?.with = v; self?.show() } }
    scroll.drawsBackground = false; scroll.scrollerStyle = .overlay; scroll.hasVerticalScroller = true; scroll.automaticallyAdjustsContentInsets = false; all.isEditable = false; all.isRichText = false; all.drawsBackground = false; all.textContainerInset = NSSize(width: 0, height: 8); all.textContainer?.lineFragmentPadding = 0; all.isVerticallyResizable = true; all.autoresizingMask = [.width]; all.setAccessibilityLabel("Everything that is in the report"); scroll.documentView = all
    [title, body, scroll, x, copy, no, yes, add].compactMap { $0 }.forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Report a problem"); title.typed = { [weak self] in self?.show() }; body.typed = { [weak self] in self?.show() }
    title.key = { [weak self] s, _ in guard let self else { return false }; switch s { case #selector(cancelOperation(_:)): close(); return true; case #selector(insertTab(_:)), #selector(insertNewline(_:)): body.focus(); return true; default: return false } }
    body.key = { [weak self] s, _ in guard let self else { return false }; switch s { case #selector(cancelOperation(_:)): close(); return true; case #selector(insertTab(_:)): window?.makeFirstResponder(yes); return true; case #selector(insertBacktab(_:)): title.focus(); return true; default: return false } }; show()
  }
  required init?(coder: NSCoder) { fatalError() }
  func focus() { title.focus() }
  private var name: String { Trouble.clean(title.stringValue, home: home, user: NSUserName()) }
  /// What goes out besides the title.
  private var text: String { Trouble.text(Trouble.clean(body.text, home: home, user: NSUserName()), facts: facts, crash: with ? crash : nil) }
  private func show() { let t = (name.isEmpty ? "" : name + "\n\n") + text; all.textStorage?.setAttributedString(T.str(t, T.mono(11), T.dim, line: 17, wrap: true, chars: true)); yes.enabled = !name.isEmpty; needsDisplay = true }
  private func go() {
    guard yes.enabled else { return }; if let u = Trouble.link(name, text) { visit(u); return close() }
    // An address has room for only so much.
    put(text); visit(Trouble.link(name, "(paste the report here)") ?? Trouble.page); close(); say("The report is long, so it is on your clipboard. Paste it on the page that opens.", false)
  }

  private var box = NSRect.zero, words: [(NSAttributedString, NSRect)] = [], rules: [CGFloat] = [], boxes: [NSRect] = []
  private func lay() {
    guard bounds.width > 0 else { return }; let w = min(640, bounds.width - 48), L: CGFloat = 20, W = w - 40, room = bounds.height - 88; let note = T.str("Your browser opens a new issue with this text filled in. Everybody can read it once you submit it there. Nokto sends nothing by itself.", T.ui(12), T.dim, line: 18, wrap: true), how = T.size(note, W).height
    let row: CGFloat = add == nil ? 0 : 38, fixed = 52 + 14 + 32 + 8 + 8 + row + 30 + 10 + how + 16 + 52, free = max(120, room - fixed), write = min(84, free * 0.4).rounded(), seen = min(add == nil ? 150 : 230, free - write).rounded(), h = fixed + write + seen
    box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: max(48, min(72, (bounds.height - h) / 2)).rounded(), width: w, height: h); let at = { (r: NSRect) in r.offsetBy(dx: self.box.minX, dy: self.box.minY) }; words = [(T.str("Report a problem", T.ui(15, medium: true), T.text), NSRect(x: L, y: 15, width: W - 40, height: 22))]; rules = [51]; boxes = []
    x.frame = at(NSRect(x: w - 40, y: 14, width: 26, height: 24)); var y: CGFloat = 66; boxes.append(NSRect(x: L, y: y, width: W, height: 32)); title.frame = at(NSRect(x: L + 10, y: y + 7, width: W - 20, height: 18)); y += 40; boxes.append(NSRect(x: L, y: y, width: W, height: write)); body.frame = at(NSRect(x: L + 12, y: y + 7, width: W - 24, height: write - 14)); y += write + 8
    if let a = add, let c = crash { let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "en_US"); let n = T.str("Add the crash", T.ui(), T.text); words.append((n, NSRect(x: L, y: y + 9, width: 120, height: 20))); words.append((T.str(f.localizedString(for: c.at, relativeTo: Date()), T.ui(12), T.quiet), NSRect(x: L + n.size().width.rounded(.up) + 10, y: y + 10, width: 200, height: 18))); a.frame = at(NSRect(x: w - L - 36, y: y + 8, width: 36, height: 22)); y += 38 }
    words.append((T.str("Everything that is in the report", T.ui(12), T.dim), NSRect(x: L, y: y + 6, width: W - 80, height: 18))); copy.frame = at(NSRect(x: w - 14 - copy.wanted.width, y: y + 3, width: copy.wanted.width, height: 24)); y += 30; boxes.append(NSRect(x: L, y: y, width: W, height: seen)); scroll.frame = at(NSRect(x: L + 12, y: y + 1, width: W - 16, height: seen - 2)); y += seen + 10
    words.append((note, NSRect(x: L, y: y, width: W, height: how))); rules.append(h - 52); let a = yes.wanted, b = no.wanted; yes.frame = at(NSRect(x: w - 12 - a.width, y: h - 40, width: a.width, height: 28)); no.frame = NSRect(x: yes.frame.minX - 6 - b.width, y: yes.frame.minY, width: b.width, height: 28); needsDisplay = true
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); lay() }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke(); T.border.setFill(); for y in rules { NSRect(x: box.minX + 1, y: box.minY + y, width: box.width - 2, height: 1).fill() }
    for r in boxes { let r = r.offsetBy(dx: box.minX, dy: box.minY); T.white(0.06).setFill(); r.round(6).fill(); T.border.setStroke(); r.insetBy(dx: 0.5, dy: 0.5).round(6).stroke() }; for (s, r) in words { T.draw(s, r.offsetBy(dx: box.minX, dy: box.minY)) }
  }
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else if e.keyCode != 36 { super.keyDown(with: e) } }
  override func performKeyEquivalent(with e: NSEvent) -> Bool { if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command { go(); return true }; return super.performKeyEquivalent(with: e) }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) {}; override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func accessibilityChildren() -> [Any]? { words.map { (s, r) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); let r = r.offsetBy(dx: box.minX, dy: box.minY); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews.filter { !$0.isHidden } }
  /// For the driver.
  var state: [String: Any] { ["title": title.stringValue, "all": all.string, "crash": crash != nil, "ready": yes.enabled] }
}
extension Shell {
  /// The last crash comes along when there was one in the past week. You can leave it out.
  func report(_ c: Trouble.Crash? = nil) {
    guard reporting == nil else { return }; closeTalks(); closePalette(); closePoint(); closeShip(); closeClash(); hideOffer(); if panel != nil { usage() }; if sheet != nil { settings() }
    let show = { [weak self] (c: Trouble.Crash?) in
      guard let self, reporting == nil else { return }; let v = ReportSheet(c, facts: Trouble.facts(Base.version), home: Base.home); v.frame = bounds; v.say = { [weak self] in self?.say($0, bad: $1) }; v.visit = { [weak self] in self?.deck.outside($0) }
      v.close = { [weak self, weak v] in guard let self else { return }; v?.removeFromSuperview(); reporting = nil; focusTerm() }; reporting = v; addSubview(v); v.appear(); v.focus()
    }
    if let c { return show(c) }; DispatchQueue.global(qos: .userInitiated).async { let c = Base.crash(since: Date().addingTimeInterval(-7 * 86400)); DispatchQueue.main.async { show(c) } }
  }
  /// After a crash, once: a line at the top. It goes away by itself.
  func offerReport(_ c: Trouble.Crash) {
    guard offer == nil, reporting == nil else { return }; put(Offer("Nokto closed unexpectedly", yes: "See the report", open: { [weak self] in self?.report(c) }, no: { [weak self] in self?.hideOffer() }), for: 60, "Nokto closed unexpectedly. Report a Problem in the Help menu shows the report.")
  }
}
extension Base {
  static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
  static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }
  nonisolated static func crash(since d: Date) -> Trouble.Crash? { Trouble.newest(Trouble.folder(ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()), app: Bundle.main.executableURL?.lastPathComponent ?? "Nokto", bundle: Bundle.main.bundleIdentifier ?? "", since: d) }
  /// macOS needs a moment to write its report, so this looks three times.
  func askAboutCrash(_ since: Date, after wait: [Double] = [4, 15, 45]) {
    guard let w = wait.first else { return }; DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + w) { let c = Self.crash(since: since); DispatchQueue.main.async { [weak self] in
      guard let self else { return }; guard let c else { return askAboutCrash(since, after: Array(wait.dropFirst())) }; if store.settings.crash != c.id { change { $0.crash = c.id }; front?.offerReport(c) } } }
  }
}
