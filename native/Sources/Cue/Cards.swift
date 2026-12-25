import AppKit
import CueCore

extension Card {
  var look: (NSColor, String) {
    switch state { case .needsMe: return (T.yellow, "Needs you"); case .failed: return (T.red, failure?.kind == .stopped ? "Stopped" : "Failed"); case .working: return (T.blue, "Working"); case .queued: return (T.gray, "Queued"); case .kept: return (T.gray, "Kept"); case .done: break }
    if conflicts != nil { return (T.orange, "Conflict") }; if kind == .explain { return (T.gray, "Answered") }; if proof?.state == .broken { return (T.red, "Still broken") }; if proof?.state == .partly { return (T.orange, "Partly fixed") }
    if checks.status == .failed { return (T.red, "Check failed") }; if proof?.state == .fixed { return (T.green, "Fixed") }; return checks.status == .passed ? (T.green, "Done") : (T.gray, "Done, not verified")
  }
  /// What needs you comes first, what is decided comes last.
  var rank: Int { [.needsMe: 0, .failed: 1, .done: 2, .working: 3, .queued: 4, .kept: 5][state]! }
}
private func span(_ s: Double) -> String { let n = max(0, Int(s)); return n < 60 ? "\(n)s" : "\(n / 60)m \(n % 60)s" }

/// Text that changes every second, so the card around it is not drawn again.
final class Clock: Pane { var since: Double? { didSet { tick() } }; var fixed = "" { didSet { tick() } }; private var shown = ""; func tick() { let s = since.map { span(Date().timeIntervalSince1970 - $0) } ?? fixed; if s != shown { shown = s; needsDisplay = true } }; override func draw(_ d: NSRect) { let s = T.str(shown, T.ui(12), T.dim), w = s.size().width.rounded(.up) + 1; T.draw(s, NSRect(x: bounds.width - w, y: 0, width: w, height: 20)) } }

final class CardView: Pane {
  private(set) var c: Card; unowned let list: CardList; 
  var number = 0 { didSet { if number != oldValue { needsDisplay = true } } }
  private var parts: [(NSAttributedString, NSRect)] = [], boxes: [(NSRect, NSColor?, NSColor?)] = [], dots: [(NSColor, CGFloat, CGFloat)] = [], pics: [(NSImage, CGFloat, CGFloat)] = [], links: [(NSRect, Viewer.What)] = [], kids: [NSView] = [], over: Int?
  private let clock = Clock(), pulse = CALayer(); private var sure = false, waiting = false, answers: [String: String] = [:], fields: [(String, Field)] = [], redirect: Field?
  init(_ c: Card, _ l: CardList) { self.c = c; list = l; super.init(); fill = T.card; layer?.cornerRadius = 10; layer?.borderWidth = 1; addSubview(clock); pulse.cornerRadius = 3; pulse.isHidden = true; layer?.addSublayer(pulse); setAccessibilityElement(true); setAccessibilityRole(.group) }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  var redirecting: Bool { redirect != nil }
  /// Text you are typing survives an update of the card.
  func update(_ n: Card, _ w: CGFloat) -> CGFloat { if n.ask?.id != c.ask?.id { answers = [:]; fields.forEach { $0.1.removeFromSuperview() }; fields = [] }; if n.state != c.state { sure = false }; c = n; return build(w) }
  func tick() { clock.tick() }

  private static let bits = Rx(#"`([^`\n]+)`|\*\*([^*\n]+)\*\*"#)
  /// Backticks and bold from an answer.
  private func rich(_ s: String, _ color: NSColor = T.text) -> NSAttributedString {
    let s = s.replacingOccurrences(of: #"(?m)^```\w*\n?|\n?```$"#, with: "", options: .regularExpression), o = NSMutableAttributedString(); var at = s.startIndex
    for m in Self.bits.all(s) { guard let r = s.range(of: m[0]!, range: at..<s.endIndex) else { continue }; o.append(T.str(String(s[at..<r.lowerBound]), T.ui(), color, wrap: true)); let code = s[r.lowerBound] == "`"; let t = NSMutableAttributedString(attributedString: T.str((code ? m[1] : m[2]) ?? "", code ? T.mono() : T.ui(13, medium: true), color, wrap: true)); if code { t.addAttribute(.backgroundColor, value: T.white(0.09), range: NSRange(location: 0, length: t.length)) }; o.append(t); at = r.upperBound }
    o.append(T.str(String(s[at...]), T.ui(), color, wrap: true)); return o
  }
  private func act(_ f: @escaping @MainActor () async throws -> Void) { waiting = true; list.redo(self); Task { @MainActor in do { try await f() } catch { list.toast("\(error)", true) }; waiting = false; if list.has(c.id) { list.redo(self) } } }

  private func build(_ w: CGFloat) -> CGFloat {
    parts = []; boxes = []; dots = []; pics = []; links = []; kids.forEach { $0.removeFromSuperview() }; kids = []; let m = list.manager, id = c.id, L: CGFloat = 16, W = w - 32; var y: CGFloat = 12; let (tone, word) = c.look
    func gap() { y += 8 }
    func text(_ s: NSAttributedString, max: CGFloat = 1e4, x: CGFloat = 16, w: CGFloat? = nil) { let v = w ?? W, h = min(max, T.size(s, v).height); parts.append((s, NSRect(x: x, y: y, width: v, height: h))); y += h }
    func small(_ s: String, _ col: NSColor = T.dim) { gap(); text(T.str(s, T.ui(12), col, line: 16, wrap: true)) }
    func code(_ s: String) { gap(); let t = T.str(s, T.mono(), T.text, line: 18, wrap: true, chars: true), h = min(162, T.size(t, W - 24).height); boxes.append((NSRect(x: L, y: y, width: W, height: h + 16), T.sunk, nil)); parts.append((t, NSRect(x: L + 12, y: y + 8, width: W - 24, height: h))); y += h + 16 }
    func row(_ b: [Button]) { guard !b.isEmpty else { return }; y += 12; let edge = b[0].look == .main ? L : L - 10; var x = edge; for v in b { let s = v.wanted, bw = min(s.width, W); if x > edge, x + bw > L + W { x = L - 10; y += 30 }; v.frame = NSRect(x: x, y: y, width: bw, height: s.height); v.enabled = !waiting; addSubview(v); kids.append(v); x += bw + 2 }; y += 28 }
    func dot(_ col: NSColor, _ s: String, _ x: CGFloat, font: NSFont = T.ui(12)) -> CGFloat { dots.append((col, x, y + 7)); let t = T.str(s, font, col), tw = t.size().width.rounded(.up) + 1; parts.append((t, NSRect(x: x + 12, y: y, width: tw, height: 20))); return x + 12 + tw }

    // Status, request, model.
    _ = dot(tone, word, L); clock.frame = NSRect(x: w - 146, y: y, width: 100, height: 20); clock.fixed = c.startedAt.flatMap { s in c.doneAt.map { span($0 - s) } } ?? ""; clock.since = c.state == .working ? c.startedAt : nil; y += 20; gap()
    if let i = T.icon(c.kind.rawValue) { pics.append((i, L, y + 3)) }; text(T.str(c.redirects.last ?? c.request, T.ui(14), T.text, wrap: true), max: 60, x: L + 22, w: W - 22); gap()
    if let i = T.logo(c.model.maker, 14) { pics.append((i, L, y + 1)) }; let name = NSMutableAttributedString(attributedString: T.str(c.model.name, T.ui(12), T.text, line: 16)); if let v = c.model.via { name.append(T.str("  via \(v)", T.ui(11), T.dim, line: 16)) }; text(name, x: L + 22, w: W - 22)

    switch c.state {
    case .queued: small(c.notices.contains("Paused when Cue closed") ? "Paused when Cue closed" : "Number \(c.position ?? 1) in the queue" + (c.waitsForMemory == true ? ". Waiting because this Mac is low on memory" : ""))
    case .working: if let a = c.action { gap(); parts.append((T.str(a.components(separatedBy: "\n")[0], T.mono(), T.dim), NSRect(x: L, y: y, width: W, height: 20))); y += 20 }
    case .needsMe: if let a = c.ask { ask(a) }
    case .failed: if let f = c.failure { gap(); text(T.str(f.message, T.ui(), T.text, wrap: true)); if let o = f.output, !o.isEmpty { code(o.components(separatedBy: "\n").suffix(6).joined(separator: "\n")) } }
    case .done, .kept: if let s = c.summary { gap(); text(rich(s)) } }
    if let a = c.answer { gap(); text(rich(a), max: 260); if T.size(rich(a), W).height > 260 { small("Open the log for the rest.") } }
    if !c.files.isEmpty { gap(); let add = c.files.reduce(0) { $0 + $1.additions }, del = c.files.reduce(0) { $0 + $1.deletions }, n = c.files.count, r = NSRect(x: L, y: y, width: W, height: 16); parts.append((T.str((n == 1 ? c.files[0].path : "\(n) files") + (add + del > 0 ? "  +\(add) −\(del)" : ""), T.ui(12), T.dim, line: 16), r)); y += 16; if c.state != .working, c.state != .needsMe, c.state != .queued { links.append((r, .diff(id))) } }
    if c.state == .done || c.state == .kept, c.kind != .explain { gap(); let k = c.checks, top = y, x = dot(k.status == .passed ? T.green : k.status == .failed ? T.red : T.gray, k.status == .none ? "Not verified" : "Exit \(k.exitCode ?? 0)", L) + 8; let t = k.command.map { T.str($0, T.mono(11), T.dim, line: 20, wrap: true) } ?? T.str(k.note ?? "", T.ui(12), T.dim, line: 20, wrap: true); text(t, x: x, w: L + W - x); y = max(y, top + 20); if k.failedBefore { text(T.str("Also failed before this change", T.ui(12), T.dim, line: 16)) }; if k.command != nil { links.append((NSRect(x: L, y: top, width: W, height: y - top), .check(id))) } }
    if let p = c.proof, p.state != .waiting, c.state != .queued { proof(p) }
    for s in c.checks.warnings { small(s, T.orange) }; if !c.overlaps.isEmpty { let n = c.overlaps.count; small("Another agent also edits " + c.overlaps.prefix(3).joined(separator: ", ") + (n > 3 ? " and \(n - 3) more" : ""), T.orange) }
    if let f = c.conflicts, c.state == .done { small("Nothing was changed. These files moved on since the agent started: \(f.joined(separator: ", "))", T.orange) }
    if c.state != .kept {
      for l in c.leftOut { small("Left out \(l.path) (\(l.why == .secret ? "may hold secrets" : l.why == .large ? "too large" : "separate repo"))"); if l.why == .secret, c.state == .working || c.state == .needsMe { row([Button("Give to agent") { [unowned self] in act { try await m.give(id, l.path) } }]) } }
      for n in c.notices where n != "Paused when Cue closed" { small(n) }; if let u = c.usage, u.output > 0 { small("\((u.input + u.output).formatted(.number.locale(Locale(identifier: "en_US")))) tokens") }
    }
    if let f = redirect { gap(); y += 4; field(f) }
    row(buttons()); y += 12

    func field(_ f: Field) { boxes.append((NSRect(x: L, y: y, width: W, height: 32), T.white(0.07), nil)); f.frame = NSRect(x: L + 8, y: y + 7, width: W - 16, height: 18); if f.superview == nil { addSubview(f) }; y += 32 }
    func proof(_ p: Proof) {
      gap(); let top = y; y += 8; parts.append((T.str(p.command, T.mono(), T.dim), NSRect(x: L + 12, y: y, width: W - 24, height: 20))); y += 20
      if p.before != nil || p.state == .before {
        y += 4; var x = L + 12; func run(_ n: String, _ r: RunFacts?, _ bad: Bool) { let t = T.str(n, T.ui(12), T.dim), tw = t.size().width.rounded(.up) + 1; parts.append((t, NSRect(x: x, y: y, width: tw, height: 20))); x = dot(r == nil ? T.gray : bad ? T.red : T.green, r == nil ? "Running" : r!.timedOut ? "Too long" : "Exit \(r!.exitCode)", x + tw + 6) + 24 }
        run("Before", p.before, p.before?.exitCode != 0 || p.state != .notReproduced); if p.after != nil || p.state == .after { run("After", p.after, p.state != .fixed) }; y += 20
      }
      if let n = p.note { y += 4; let t = T.str(p.state == .notReproduced ? "Couldn't reproduce. \(n)" : n, T.ui(12), p.state == .notReproduced ? T.orange : T.dim, line: 16, wrap: true); text(t, x: L + 12, w: W - 24) }
      y += 8; let r = NSRect(x: L, y: top, width: W, height: y - top); boxes.append((r, T.white(0.04), nil)); if p.before != nil { links.append((r, .proof(id))) }
    }
    func ask(_ a: Ask) {
      let decide = { (d: Manager.Decision) in { m.decide(id, a.id, d) } }
      switch a.kind {
      case .permission: if let r = a.reason, !r.isEmpty { gap(); text(T.str(r, T.ui(), T.dim, wrap: true)) }; code(a.command); if let r = a.risk { small(r, T.orange) }; row([Button("Allow once", .main, go: decide(.once))] + (a.canAlwaysAllow ? [Button("Allow for this agent", go: decide(.always))] : []) + [Button("Deny", go: decide(.deny))])
      case .rerun: gap(); text(T.str(a.reason ?? "Run this command?", T.ui(), T.text, wrap: true)); code(a.command); if let r = a.risk { small(r, T.orange) }; small("It runs in the agent's copy of your project, not in your folder. A yes also covers later runs of this exact command for this card."); row([Button("Run it", .main, go: decide(.once)), Button("Do not run it", go: decide(.deny))])
      case .question:
        for q in a.questions { gap(); text(T.str(q.question, T.ui(), T.text, wrap: true)); let f = fields.first { $0.0 == q.question }?.1 ?? { let f = Field("Or write your own", label: "Your answer"); fields.append((q.question, f)); f.typed = { [weak self, weak f] in self?.answers[q.question] = f?.stringValue; self?.ready() }; return f }()
          row(q.options.map { o in let b = Button(o.label) { [unowned self] in answers[q.question] = o.label; f.stringValue = o.label; list.redo(self) }; b.on = answers[q.question] == o.label; b.toolTip = o.description; return b }); y += 8; field(f) }
        let b = Button("Answer", .main) { [unowned self] in m.answer(id, a.id, answers) }; row([b]); send = b; ready() }
    }
    clock.isHidden = false; layer?.borderColor = T.border.cgColor; setAccessibilityLabel("\(word): \(c.request)"); beat(tone); needsDisplay = true; return y
  }
  private weak var send: Button?
  private func ready() { send?.enabled = !waiting && (c.ask?.questions.allSatisfy { !(answers[$0.question] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } ?? false) }
  private func buttons() -> [Button] {
    let m = list.manager, id = c.id, log = Button("Open log") { [unowned self] in list.open(.log(id)) }, again = Button("Redirect") { [unowned self] in toggleRedirect() }
    let toss = Button(sure ? "Toss for good?" : "Toss") { [unowned self] in if sure { act { try await m.toss(id) } } else { sure = true; list.redo(self); DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if let self, sure { sure = false; list.redo(self) } } } }
    switch c.state {
    case .queued: return [Button("Start now") { m.startNow(id) }, Button("Remove") { [unowned self] in act { try await m.toss(id) } }]
    case .working, .needsMe: return [log, Button("Stop") { [unowned self] in act { await m.stop(id) } }]
    case .done:
      if c.kind == .explain { return [Button("Done", .main) { [unowned self] in act { try await m.toss(id) } }, again, log] }
      if c.conflicts != nil { return [Button("Resolve with an agent", .main) { [unowned self] in act { [unowned self] in let n = try await m.resolve(id); list.focus(n.id) } }, again, toss, log] }
      return (c.files.isEmpty ? [] : [Button("Keep", .main) { [unowned self] in act { [unowned self] in if try await m.keep(id) == nil { list.toast("Kept. The changes are in your folder, not staged.", false) } } }]) + [again, toss, log]
    case .failed: let retry = { (l: Button.Look) in Button("Retry", l) { [unowned self] in act { try await m.retry(id) } } }; let back = (c.failure?.kind == .interrupted || c.failure?.kind == .limit) && c.session != nil
      return (back ? [Button(c.failure?.kind == .limit ? "Continue" : "Resume", .main) { [unowned self] in act { try m.resume(id) } }, retry(.plain)] : [retry(.main)]) + [again, toss, log]
    case .kept: return [Button("Undo Keep") { [unowned self] in act { [unowned self] in try await m.undo(id); list.toast("Undone. Your earlier files are back.", false) } }, log] }
  }
  func toggleRedirect() {
    if let f = redirect { f.removeFromSuperview(); redirect = nil; list.redo(self); list.back(); return }
    let f = Field("Tell it what to change, then Enter", label: "New message for this agent"); redirect = f; let m = list.manager, id = c.id
    f.key = { [weak self, weak f] s, _ in guard let self, let f else { return false }; if s == #selector(cancelOperation(_:)) { self.toggleRedirect(); return true }; if s == #selector(insertNewline(_:)) { let t = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { self.toggleRedirect(); self.act { try m.redirect(id, t) } }; return true }; return false }
    list.redo(self); f.focus()
  }

  /// Core Animation runs the pulse at a low rate, without this app doing anything.
  private func beat(_ tone: NSColor) {
    let live = c.state == .working; CATransaction.begin(); CATransaction.setDisableActions(true); pulse.isHidden = !live; pulse.frame = CGRect(x: 16, y: 19, width: 6, height: 6); pulse.backgroundColor = tone.cgColor; CATransaction.commit()
    if live, !T.still { if pulse.animation(forKey: "beat") == nil { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 0.3; a.duration = 0.8; a.autoreverses = true; a.repeatCount = .infinity; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10); a.isRemovedOnCompletion = false; pulse.add(a, forKey: "beat") } } else { pulse.removeAllAnimations() }
  }
  override func draw(_ d: NSRect) {
    let (tone, _) = c.look; (!c.overlaps.isEmpty && c.state != .needsMe && c.state != .failed ? T.orange : tone).setFill()
    // The edge is the card's own rounded shape with the same shape, moved a little to the right, cut out of it.
    NSGraphicsContext.saveGraphicsState(); bounds.round(10).addClip(); let edge = NSBezierPath(rect: bounds); edge.append(bounds.offsetBy(dx: 3, dy: 0).insetBy(dx: 0, dy: 0).round(10)); edge.windingRule = .evenOdd; NSBezierPath(rect: NSRect(x: 0, y: 0, width: 13, height: bounds.height)).addClip(); edge.fill(); NSGraphicsContext.restoreGraphicsState()
    for (r, f, s) in boxes { if let f { f.setFill(); r.round(6).fill() }; if let s { s.setStroke(); let p = r.insetBy(dx: 0.5, dy: 0.5).round(6); p.lineWidth = 1; p.stroke() } }
    if let o = over, o < links.count { T.white(0.04).setFill(); links[o].0.insetBy(dx: -4, dy: -1).round(6).fill() }
    for (i, (col, x, y)) in dots.enumerated() where !(i == 0 && c.state == .working) { col.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 6, height: 6)).fill() }; for (i, x, y) in pics { i.at(x, y) }; for (s, r) in parts { T.draw(s, r) }
    if number > 0, number < 10 { T.draw(T.str("⌘\(number)", T.ui(12), T.dim), NSRect(x: bounds.width - 38, y: 12, width: 26, height: 20)) }
    if window?.firstResponder === self { T.line.setStroke(); bounds.insetBy(dx: 0.5, dy: 0.5).round(10).stroke() }
  }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }; override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return links.firstIndex { $0.0.contains(p) } }
  override func mouseMoved(with e: NSEvent) { let n = at(e); if n != over { over = n; needsDisplay = true } }; override func mouseExited(with e: NSEvent) { if over != nil { over = nil; needsDisplay = true } }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }; override func mouseUp(with e: NSEvent) { if let i = at(e) { list.open(links[i].1) } }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { list.back() } else { super.keyDown(with: e) } }
  /// The words on the card, then its links and buttons.
  override func accessibilityChildren() -> [Any]? {
    let f = { (r: NSRect) in NSRect(x: r.minX, y: self.bounds.height - r.maxY, width: r.width, height: r.height) }
    let words: [Any] = parts.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(f(r)); return e }
    let go: [Any] = links.map { (r: NSRect, w: Viewer.What) -> Any in let e = Rows.RowElement(); e.setAccessibilityRole(.button); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(f(r)); switch w { case .diff: e.setAccessibilityLabel("Show the change"); case .check: e.setAccessibilityLabel("Show the check output"); default: e.setAccessibilityLabel("Show the proof") }; e.go = { [weak self] in self?.list.open(w) }; return e }
    var all = words; all += go; all += kids as [Any]; for f in fields { all.append(f.1) }; if let redirect { all.append(redirect) }; return all
  }
}

final class CardList: Pane {
  let manager: Manager; private let scroll = NSScrollView(), doc = Pane(); private(set) var views: [String: CardView] = [:], order: [String] = []; private var timer: Timer?, arriving: String?
  var toast: (String, Bool) -> Void = { _, _ in }, open: (Viewer.What) -> Void = { _ in }, back: () -> Void = {}, resize: (CGFloat, Bool) -> Void = { _, _ in }
  /// Shown in the empty panel when no agent can run.
  var missing: ToolStatus? { didSet { if missing != oldValue { again.isHidden = missing == nil || !order.isEmpty; layOut(); needsDisplay = true } } }; private(set) lazy var again = Button("Check again") { [weak self] in self?.recheck() }; var recheck: () -> Void = {}
  init(_ m: Manager) {
    manager = m; super.init(); fill = T.panel; scroll.drawsBackground = false; scroll.contentView.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = doc; scroll.verticalScrollElasticity = .automatic; addSubview(scroll); addSubview(again); again.isHidden = true
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Agents")
  }
  required init?(coder: NSCoder) { fatalError() }
  func has(_ id: String) -> Bool { views[id] != nil }
  private var heights: [String: CGFloat] = [:]; private var W: CGFloat { max(200, bounds.width - 24) }
  func reset(_ cards: [Card]) { views.values.forEach { $0.removeFromSuperview() }; views = [:]; heights = [:]; cards.forEach { add($0, rise: false) }; sort() }
  private func add(_ c: Card, rise: Bool) { let v = CardView(c, self); views[c.id] = v; heights[c.id] = v.update(c, W); doc.addSubview(v); if rise { v.appear(scale: true) } }
  func put(_ c: Card, arriving: Bool = false) { if arriving { self.arriving = c.id }; if let v = views[c.id] { heights[c.id] = v.update(c, W) } else { add(c, rise: !arriving) }; if arriving { views[c.id]?.alphaValue = 0 }; sort() }
  func remove(_ id: String) { views.removeValue(forKey: id)?.removeFromSuperview(); heights[id] = nil; sort() }
  func redo(_ v: CardView) { heights[v.c.id] = v.update(v.c, W); layOut() }
  private func sort() {
    let all: [Card] = views.values.map { $0.c }; order = all.sorted { (a: Card, b: Card) -> Bool in a.rank != b.rank ? a.rank < b.rank : a.createdAt > b.createdAt }.map { $0.id }; layOut(); needsDisplay = true; let live = views.values.contains { $0.c.state == .working }; if live, timer == nil { let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in guard let self, self.window?.occlusionState.contains(.visible) == true else { return }; self.views.values.forEach { $0.tick() } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t } else if !live { timer?.invalidate(); timer = nil } }
  private func layOut() { again.isHidden = missing == nil || !order.isEmpty; let s = again.wanted; again.frame = NSRect(x: (bounds.width - s.width) / 2, y: bounds.height * 0.3 + 100, width: s.width, height: s.height); var y: CGFloat = 0; for (i, id) in order.enumerated() { let v = views[id]!, h = heights[id]!; v.number = i + 1; v.frame = NSRect(x: 12, y: y, width: W, height: h); y += h + 8 }; doc.frame = NSRect(x: 0, y: 0, width: bounds.width, height: y + 8) }
  override func setFrameSize(_ n: NSSize) { let w = bounds.width; super.setFrameSize(n); scroll.frame = NSRect(x: 0, y: 36, width: n.width, height: max(0, n.height - 36)); if w != n.width { for (id, v) in views { heights[id] = v.update(v.c, W) } }; layOut(); needsDisplay = true }
  func focus(_ id: String) { guard let v = views[id] else { return }; v.scrollToVisible(v.bounds); window?.makeFirstResponder(v) }
  /// Where a card is, in window coordinates, for the brackets that fly into it.
  func place(_ id: String) -> NSRect? { guard let v = views[id] else { return nil }; v.scrollToVisible(v.bounds); return v.convert(v.bounds, to: nil) }
  func landed() { if let h = arriving { views[h]?.alphaValue = 1; arriving = nil } }
  override func draw(_ d: NSRect) {
    T.border.setFill(); NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver); T.draw(T.str("Agents", T.ui(12), T.dim), NSRect(x: 16, y: 8, width: 100, height: 20)); guard order.isEmpty else { return }; let y = bounds.height * 0.3, w = bounds.width - 48
    if let m = missing { T.draw(T.str(m.hint ?? "No agent is ready", T.ui(), T.text, wrap: true, center: true), NSRect(x: 24, y: y, width: w, height: 60)); if let f = m.fix { T.draw(T.str(f, T.mono(), T.dim, center: true), NSRect(x: 24, y: y + 66, width: w, height: 20)) } }
    else { T.draw(T.str("No agents yet", T.ui(), T.text, center: true), NSRect(x: 24, y: y, width: w, height: 20)); T.draw(T.str("Press ⌘K, pick something, say what you want.", T.ui(), T.dim, wrap: true, center: true), NSRect(x: 24, y: y + 28, width: w, height: 44)) }
  }
  // Drag the left edge to change the width.
  private var dragging = false
  override func resetCursorRects() { addCursorRect(NSRect(x: 0, y: 0, width: 6, height: bounds.height), cursor: .resizeLeftRight) }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return q.x >= 0 && q.x < 6 && bounds.contains(q) ? self : super.hitTest(p) }
  override func mouseDown(with e: NSEvent) { dragging = convert(e.locationInWindow, from: nil).x < 6 }
  override func mouseDragged(with e: NSEvent) { if dragging, let w = window { resize(max(280, min(720, w.contentLayoutRect.width - e.locationInWindow.x)), false) } }
  override func mouseUp(with e: NSEvent) { if dragging { dragging = false; resize(bounds.width, true) } }
}
