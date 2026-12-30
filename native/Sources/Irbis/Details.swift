import AppKit
import IrbisCore

/// Text that changes every second, so what is around it is not drawn again.
final class Clock: Pane {
  var card: Card? { didSet { tick(); let live = card?.state == .working; if live, timer == nil { let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }; t.tolerance = 0.2; RunLoop.main.add(t, forMode: .common); timer = t } else if !live { timer?.invalidate(); timer = nil } } }
  private var shown = "", timer: Timer?; private func tick() { let s = card?.time ?? ""; if s != shown { shown = s; needsDisplay = true } }
  override func draw(_ d: NSRect) { T.draw(T.str(shown, T.ui(12), T.dim), bounds) }
}

/// The top of the details: request, what it asks you, proof, checks and summary.
final class Head: Pane {
  private(set) var c: Card?; private let manager: Manager
  private var parts: [(NSAttributedString, NSRect)] = [], boxes: [(NSRect, NSColor)] = [], dots: [(NSColor, CGFloat, CGFloat)] = [], pics: [(NSImage, CGFloat, CGFloat)] = [], links: [(NSRect, Details.What)] = [], kids: [NSView] = [], over: Int?, answers: [String: String] = [:], fields: [(String, Field)] = []
  private var corners: [NSRect] = [], more = false; private func short(_ n: Int) -> String { n < 1000 ? "\(n)" : n < 1_000_000 ? "\(n / 1000)k" : String(format: "%.1fM", Double(n) / 1e6) }
  var side: (String) -> Void = { _ in }, trails: (String) -> Void = { _ in }; var waiting = false, redo: () -> Void = {}, act: (@escaping @MainActor () async throws -> Void) -> Void = { _ in }, open: (Details.What) -> Void = { _ in }
  private lazy var face = CubView(44) { [weak self] in self?.dress() }
  init(_ m: Manager) { manager = m; super.init(); setAccessibilityElement(true); setAccessibilityRole(.group); addSubview(face) }
  required init?(coder: NSCoder) { fatalError() }
  /// Another cub for this agent, or one of your own.
  private func dress() {
    guard let c else { return }; let m = NSMenu(); for (n, x) in Cub.Cat.allCases.enumerated() { let i = NSMenuItem(title: x.name, action: #selector(wear(_:)), keyEquivalent: ""); i.target = self; i.tag = n; i.image = T.cub(x, 20); i.state = x == c.face ? .on : .off; m.addItem(i) }
    m.addItem(.separator()); let i = NSMenuItem(title: "Your Own Cubs…", action: #selector(own(_:)), keyEquivalent: ""); i.target = self; m.addItem(i); m.popUp(positioning: nil, at: NSPoint(x: face.frame.minX, y: face.frame.maxY + 6), in: self)
  }
  @objc private func wear(_ i: NSMenuItem) { if let id = c?.id { manager.wear(id, Cub.Cat.allCases[i.tag]) } }; @objc private func own(_ i: NSMenuItem) { den() }; var den: () -> Void = {}

  private(set) var shots: [(NSImage, NSRect, String)] = []; private static let album = { let c = NSCache<NSString, NSImage>(); c.countLimit = 6; return c }()
  /// Read once, and at the size it is shown, so large pictures do not stay in memory.
  private func picture(_ f: String) -> NSImage? {
    let at = ((try? FileManager.default.attributesOfItem(atPath: f))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0, k = "\(f) \(at)" as NSString; if let i = Self.album.object(forKey: k) { return i }
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: f) as CFURL, nil), let g = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double else { return nil }
    let i = NSImage(cgImage: g, size: NSSize(width: w / 2, height: h / 2)); Self.album.setObject(i, forKey: k); return i
  }
  private static let bits = Rx(#"`([^`\n]+)`|\*\*([^*\n]+)\*\*"#)
  /// Backticks and bold from an answer.
  static func rich(_ s: String, _ color: NSColor = T.text) -> NSAttributedString {
    let s = s.replacingOccurrences(of: #"(?m)^```\w*\n?|\n?```$"#, with: "", options: .regularExpression), o = NSMutableAttributedString(); var at = s.startIndex
    for m in bits.all(s) { guard let r = s.range(of: m[0]!, range: at..<s.endIndex) else { continue }; o.append(T.str(String(s[at..<r.lowerBound]), T.ui(), color, wrap: true)); let code = s[r.lowerBound] == "`"; let t = NSMutableAttributedString(attributedString: T.str((code ? m[1] : m[2]) ?? "", code ? T.mono() : T.ui(13, medium: true), color, wrap: true)); if code { t.addAttribute(.backgroundColor, value: T.white(0.09), range: NSRange(location: 0, length: t.length)) }; o.append(t); at = r.upperBound }
    o.append(T.str(String(s[at...]), T.ui(), color, wrap: true)); return o
  }
  /// Lays everything out and returns the height. Text you are typing survives.
  func build(_ n: Card, _ w: CGFloat) -> CGFloat {
    if n.id != c?.id || n.ask?.id != c?.ask?.id { answers = [:]; fields.forEach { $0.1.removeFromSuperview() }; fields = [] }; if n.id != c?.id { more = false }; c = n; let c = n
    parts = []; shots = []; boxes = []; dots = []; pics = []; links = []; corners = []; over = nil; kids.forEach { $0.removeFromSuperview() }; kids = []; let m = manager, id = c.id, L: CGFloat = 16, W = w - 32; var y: CGFloat = 4; let (_, word) = c.look, settled = c.group == .settled
    func gap() { y += 8 }
    func text(_ s: NSAttributedString, max: CGFloat = 1e4, x: CGFloat = 16, w: CGFloat? = nil) { let v = w ?? W, h = min(max, T.size(s, v).height); parts.append((s, NSRect(x: x, y: y, width: v, height: h))); y += h }
    func small(_ s: String, _ col: NSColor = T.dim) { gap(); text(T.str(s, T.ui(12), col, line: 16, wrap: true)) }
    func title(_ s: String) { y += 16; text(T.str(s, T.ui(12), T.dim, line: 16)) }
    func code(_ s: String) { gap(); let t = T.str(s, T.mono(), T.text, line: 18, wrap: true, chars: true), h = min(234, T.size(t, W - 24).height); boxes.append((NSRect(x: L, y: y, width: W, height: h + 16), T.sunk)); parts.append((t, NSRect(x: L + 12, y: y + 8, width: W - 24, height: h))); y += h + 16 }
    func row(_ b: [Button]) { guard !b.isEmpty else { return }; y += 12; let edge = b[0].look == .main ? L : L - 10; var x = edge; for v in b { let s = v.wanted, bw = min(s.width, W); if x > edge, x + bw > L + W { x = L - 10; y += 30 }; v.frame = NSRect(x: x, y: y, width: bw, height: s.height); v.enabled = !waiting; addSubview(v); kids.append(v); x += bw + 2 }; y += 28 }

    // What you asked for, then who does it.
    let cubs = m.store.settings.showsCubs, nest: CGFloat = cubs ? 58 : 0; face.isHidden = !cubs; if cubs { face.frame = NSRect(x: L, y: 10, width: 44, height: 44); face.cub.show(c.face, c.pose, dot: c.look.0, seed: c.id); face.setAccessibilityLabel("Cub: \(c.cub.map { $0.name.isEmpty ? c.face.name : $0.name } ?? c.face.name). Change it"); face.toolTip = "Change the cub" }
    y = 8; text(T.str(c.redirects.last ?? c.request, T.ui(17, medium: true), T.text, line: 24, wrap: true), max: 96, x: L + nest, w: W - nest); y += 4
    let going = [.queued, .working, .needsMe].contains(c.state) || c.near == true && !settled; var room = W; if going { let v = Button("Budget", .ghost) { [unowned self] in budgets(c) }; v.toolTip = "Change how many tokens this agent may use"; let s = v.wanted; v.frame = NSRect(x: L + W - s.width + 8, y: y - 2, width: s.width, height: 24); v.enabled = !waiting; addSubview(v); kids.append(v); room -= s.width }
    if let i = T.logo(c.model, 14) { pics.append((i, L + nest, y + 3)) }; let own = cubs ? c.cub?.name ?? "" : "", who = NSMutableAttributedString(attributedString: T.str(own.isEmpty ? "" : own + "  ", T.ui(12, medium: true), T.text)); who.append(T.str(c.model.name, T.ui(12), own.isEmpty ? T.text : T.dim)); if let v = c.model.via { who.append(T.str("  via \(v)\(m.store.settings.experimental(c.model.tool) ? ", experimental" : "")", T.ui(12), T.dim)) }
    if let u = c.usage, u.total > 0 { let b = c.budget ?? 0; who.append(T.str("   \(short(u.total))" + (b > 0 && going ? " of \(Budget.name(b))" : "") + " tokens", T.ui(12), c.near == true && !settled ? T.orange : T.quiet)) }
    parts.append((who, NSRect(x: L + nest + 22, y: y, width: room - nest - 22, height: 20))); y = max(y + 22, cubs ? 60 : 0); let rivals = m.racers(id); if rivals.count > 1 { race(rivals) }; if let r = m.root(id), !settled, r.fork != nil, r.state != .kept { path(c, r) }

    // What came of it, in the agent's words. Long ones open on a click.
    if let s = c.summary, c.state != .working, c.state != .needsMe, c.answer == nil { y += 10; let r = Self.rich(s), h = T.size(r, W).height; text(r, max: more ? 1200 : 60); if h > 60 { y += 4; let b = Button(more ? "Show less" : "Show more", .ghost) { [unowned self] in more.toggle(); redo() }; b.frame = NSRect(x: L - 8, y: y, width: b.wanted.width, height: 24); addSubview(b); kids.append(b); y += 24 } }
    if let a = c.answer { y += 12; let r = Self.rich(a), h = T.size(r, W).height; text(r, max: 2400); if h > 2400 { small("The activity below has the rest.") } }

    switch c.state {
    case .queued: small(c.notices.contains("Paused when Irbis closed") ? "Paused when Irbis closed" : c.hold.map(\.why) ?? "Number \(c.position ?? 1) in the queue" + (c.waitsForMemory == true ? ". Waiting because this Mac is low on memory" : ""))
    case .working: break // the activity below shows it
    case .needsMe: if let a = c.ask { ask(a) }
    case .failed: if let f = c.failure { gap(); text(T.str(f.message, T.ui(), T.text, wrap: true)); if let o = f.output, !o.isEmpty { code(o.components(separatedBy: "\n").suffix(6).joined(separator: "\n")) } }
    case .done, .kept, .tossed: break }
    if let f = c.conflicts, c.state == .done { small("Nothing was changed. These files moved on since the agent started: \(f.joined(separator: ", "))", T.orange) }
    if !c.overlaps.isEmpty { let n = c.overlaps.count; small("Another agent also edits " + c.overlaps.prefix(3).joined(separator: ", ") + (n > 3 ? " and \(n - 3) more" : ""), T.orange) }

    if let p = c.proof, p.state != .waiting, c.state != .queued { proof(p) }
    if let v = c.visual, c.state != .queued { title("On the page"); visual(v) }
    if [.done, .kept, .tossed].contains(c.state), c.kind != .explain { let k = c.checks; if c.proof == nil || k.status != .none { check(k) } }
    if !c.files.isEmpty, c.state == .working || c.state == .needsMe { title("Changed so far"); y += 4; for f in c.files.prefix(12) { if let i = T.icon(FileIcon.name(f.path), T.gray) { pics.append((i, L, y + 2)) }; parts.append((T.str(f.path, T.ui(), T.dim), NSRect(x: L + 24, y: y, width: W - 24, height: 20))); y += 22 }; if c.files.count > 12 { small("and \(c.files.count - 12) more") } }
    for s in c.checks.warnings { small(s, T.orange) }
    if let o = c.opinion, !settled { opinion(o) }
    if !settled {
      for l in c.leftOut { small("Left out \(l.path) (\(l.why == .secret ? "may hold secrets" : l.why == .large ? "too large" : "separate repo"))"); if l.why == .secret, c.state == .working || c.state == .needsMe { row([Button("Give to agent") { [unowned self] in act { try await m.give(id, l.path) } }]) } }
      for n in c.notices where n != "Paused when Irbis closed" { small(n) }
    }
    if let f = c.usage?.full, f >= 0.7, c.session != nil, c.kind != .explain, c.state == .done || c.ask?.paused == true {
      small("Its memory is \(percent(f)!) full. Before more work, compact it, or start fresh with a short summary.", T.orange); row((c.model.maker == .claude && c.model.via == nil ? [Button("Compact") { [unowned self] in act { try await m.compact(id) } }] : []) + [Button("Start fresh") { [unowned self] in act { try m.freshSession(id) } }]) }
    y += 8

    func field(_ f: Field) { boxes.append((NSRect(x: L, y: y, width: W, height: 32), T.white(0.07))); f.frame = NSRect(x: L + 8, y: y + 7, width: W - 16, height: 18); if f.superview == nil { addSubview(f) }; y += 32 }
    /// Two tiles, before and after, and the command that shows it. The corners of the app icon frame what is proven.
    func proof(_ p: Proof) {
      y += 16; let top = y, gap: CGFloat = 32, tw = ((W - gap) / 2).rounded(.down), th: CGFloat = 64
      func tile(_ n: String, _ r: RunFacts?, _ bad: Bool, _ on: Bool, _ x: CGFloat) {
        let box = NSRect(x: x, y: top, width: tw, height: th); boxes.append((box, T.white(on ? 0.06 : 0.03))); parts.append((T.str(n, T.ui(12), T.dim, line: 16), NSRect(x: x + 12, y: top + 10, width: tw - 24, height: 16)))
        if let r { let e = T.str(r.timedOut ? "" : "Exit \(r.exitCode)", T.mono(11), T.quiet, line: 16), ew = e.size().width.rounded(.up) + 1; if ew + 60 < tw { parts.append((e, NSRect(x: x + tw - 12 - ew, y: top + 10, width: ew, height: 16))) } }
        let tone = r == nil ? T.gray : bad ? T.red : T.green; if r != nil, let i = T.icon(bad ? "x" : "check", tone, 18) { pics.append((i, x + 10, top + 34)) }
        parts.append((T.str(r == nil ? (on ? "Running" : "Not yet") : r!.timedOut ? "Too long" : bad ? "Fails" : "Passes", T.ui(15, medium: true), tone), NSRect(x: x + (r == nil ? 12 : 34), y: top + 33, width: tw - 40, height: 20)))
      }
      tile("Before", p.before, p.before?.exitCode != 0 || p.state != .notReproduced, p.before != nil || p.state == .before, L); tile("After", p.after, p.state != .fixed, p.after != nil || p.state == .after, L + tw + gap)
      if let i = T.icon("arrow-right", T.dim) { pics.append((i, L + tw + (gap - 16) / 2, top + (th - 16) / 2)) }; if p.state == .fixed { corners.append(NSRect(x: L + tw + gap, y: top, width: tw, height: th)) }
      y += th + 4; line("terminal", T.dim, p.command, "", p.before == nil ? nil : .proof(id))
      if let n = p.note { let t = T.str(p.state == .notReproduced ? "Couldn't reproduce. \(n)" : n, T.ui(12), p.state == .notReproduced ? T.orange : T.dim, line: 16, wrap: true); text(t); y += 4 }
    }
    /// The others that got the same request. A click goes to that one.
    func race(_ l: [Card]) {
      y += 10; let top = y; for (n, r) in l.enumerated() {
        let at = NSRect(x: L + 4, y: y + 4, width: W - 8, height: 28), me = r.id == id, (tone, word) = r.look; if me { boxes.append((at, T.white(0.07))) } else { links.append((at, .agent(r.id))) }; if let i = T.logo(r.model, 14) { pics.append((i, L + 12, y + 11)) }
        let e = T.str([r.files.isEmpty ? "" : "+\(r.added) −\(r.gone)", word].filter { !$0.isEmpty }.joined(separator: "   "), T.ui(12), r.over && tone != T.gray ? tone : T.dim), ew = min(W * 0.6, e.size().width.rounded(.up) + 1); parts.append((e, NSRect(x: L + W - 14 - ew, y: y + 8, width: ew, height: 20))); parts.append((T.str(r.model.name, T.ui(12), me ? T.text : T.dim), NSRect(x: L + 34, y: y + 8, width: max(20, W - 34 - ew - 24), height: 20))); y += 28; _ = n }
      y += 8; boxes.insert((NSRect(x: L, y: top, width: W, height: y - top), T.white(0.04)), at: 0); let b = Button("Side by side") { [unowned self] in side(id) }; row([b])
    }
    /// Which answer this is, for as long as you can take another.
    func path(_ c: Card, _ r: Card) {
      var way: [String] = [], x = c; while let t = x.trail, let up = m.card(t.parent) { way.insert(t.name, at: 0); x = up }; if c.fork?.picked == c.id { way.append("Your own answer") }; if way.isEmpty { way = [c.trying ? "Irbis is trying the answers" : "The answers are ready"] }; y += 10; let top = y; y += 10
      text(T.str(c.trail?.question ?? c.fork.map { _ in c.trail?.question ?? (c.ask == nil ? "You answered it yourself" : c.ask?.questions.first?.question ?? "") } ?? "", T.ui(12), T.dim, line: 16, wrap: true), x: L + 12, w: W - 24); y += 2; text(T.str(way.joined(separator: ", then "), T.ui(13, medium: true), T.text, wrap: true), x: L + 12, w: W - 24)
      if let n = r.fork?.note, m.shows(c) { y += 2; text(T.str(n, T.ui(12), T.dim, line: 16, wrap: true), x: L + 12, w: W - 24) }; let b = Button(!m.shows(c) ? "Back to the answers" : r.fork?.picked == nil ? "See the answers" : "Change my mind", .ghost) { [unowned self] in trails(r.id) }, s = b.wanted; y += 6; b.frame = NSRect(x: L + 2, y: y, width: s.width, height: 26); b.enabled = !waiting; addSubview(b); kids.append(b); y += 32
      boxes.insert((NSRect(x: L, y: top, width: W, height: y - top), T.white(0.04)), at: 0)
    }
    /// What another model said. Its notes stand on the lines below.
    func opinion(_ o: Opinion) {
      y += 16; if let i = o.state == .working ? T.logo(o.model, 14) : T.icon("eye", T.dim, 14) { pics.append((i, L, y + 3)) }
      switch o.state {
      case .working: text(T.str("\(o.model.name) is reading the change", T.ui(12), T.dim, line: 20), x: L + 22, w: W - 22); row([Button("Stop reading") { m.endOpinion(id) }])
      case .failed: text(T.str("\(o.model.name) could not read it. \(o.words)", T.ui(12), T.orange, line: 18, wrap: true), x: L + 22, w: W - 22)
      case .done: let k = c.remarks?.filter { $0.by != nil }.count ?? 0; text(T.str("Second opinion from \(o.model.name)" + (o.tokens > 0 ? "   \(short(o.tokens)) tokens" : ""), T.ui(12), T.dim, line: 20), x: L + 22, w: W - 22); y += 2; text(Self.rich(o.words.isEmpty ? "It found nothing to fix." : o.words), x: L + 22, w: W - 22); if k > 0 { y += 2; text(T.str(k == 1 ? "1 note stands on its line below. Remove it if it is wrong, or send it." : "\(k) notes stand on their lines below. Remove what is wrong, then send the rest.", T.ui(12), T.dim, line: 16, wrap: true), x: L + 22, w: W - 22) } }
    }
    /// One line with a command in it. A click shows what it printed.
    func line(_ icon: String, _ tone: NSColor, _ s: String, _ end: String, _ to: Details.What?) {
      let r = NSRect(x: L - 8, y: y, width: W + 16, height: 28); if let i = T.icon(icon, tone, 14) { pics.append((i, L, y + 7)) }; var right = L + W; if let to { links.append((r, to)); if let i = T.icon("chevron-right", T.quiet, 12) { pics.append((i, right - 10, y + 8)) }; right -= 18 }
      if !end.isEmpty { let e = T.str(end, T.ui(12), T.dim), ew = e.size().width.rounded(.up) + 1; parts.append((e, NSRect(x: right - ew, y: y + 4, width: ew, height: 20))); right -= ew + 8 }; parts.append((T.str(s, T.mono(), T.dim), NSRect(x: L + 22, y: y + 4, width: max(20, right - L - 22), height: 20))); y += 28
    }
    /// Irbis's own check, never what the agent says about it.
    func check(_ k: CheckResult) {
      if c.proof == nil { y += 14 }; let go = k.command == nil ? nil : Details.What.check(id)
      switch k.status { case .passed: line("check", T.green, k.command ?? "", "Check passed", go); case .failed: line("x", T.red, k.command ?? "", "Check failed", go); case .running: line("flask-conical", T.dim, k.command ?? "", "Checking", nil)
      case .none: if let i = T.icon("circle-question-mark", T.gray, 14) { pics.append((i, L, y + 3)) }; text(T.str("Not verified" + (k.note.map { ". \($0)" } ?? ""), T.ui(12), T.dim, line: 20, wrap: true), x: L + 22, w: W - 22) }
      if k.failedBefore { small("This check also failed before the change.") }
    }
    /// The two pictures side by side. A click opens one in its full size.
    func visual(_ v: Visual) {
      y += 6; let top = y, half = (W - 24 - 8) / 2; y += 8; var x = L + 12, tall: CGFloat = 0
      for (n, f) in [("Before", v.before), ("After", v.after)] { guard let f else { continue }; parts.append((T.str(n, T.ui(12), T.dim), NSRect(x: x, y: y, width: half, height: 20))); if let i = picture(f) { let k = min(1, half / i.size.width, 220 / i.size.height), r = NSRect(x: x, y: y + 22, width: (i.size.width * k).rounded(), height: (i.size.height * k).rounded()); shots.append((i, r, f)); tall = max(tall, r.height) }; x += half + 8 }
      if x > L + 12 { y += 22 + tall + 6 }; let tone = v.state == .fixed ? T.green : v.state == .broken ? T.red : v.state == .changed || v.state == .unproven ? T.orange : T.gray, t = T.str(v.word, T.ui(12), tone, line: 16, wrap: true); dots.append((tone, L + 12, y + 5)); text(t, x: L + 24, w: W - 36)
      if let n = v.note { y += 4; text(T.str(n, T.ui(12), T.dim, line: 16, wrap: true), x: L + 12, w: W - 24) }; y += 8; boxes.append((NSRect(x: L, y: top, width: W, height: y - top), T.white(0.05)))
    }
    func ask(_ a: Ask) {
      let decide = { (d: Manager.Decision) in { m.decide(id, a.id, d) } }
      switch a.kind {
      case .permission: y += 6; text(T.str(a.reason.flatMap { $0.isEmpty || $0 == a.command ? nil : $0 } ?? "It wants to run this:", T.ui(), T.text, wrap: true)); code(a.command); if let r = a.risk { small(r, T.orange) }; row([Button("Allow once", .main, go: decide(.once))] + (a.canAlwaysAllow ? [Button("Allow for this agent", go: decide(.always))] : []) + [Button("Deny", go: decide(.deny))])
      case .site: gap(); text(T.str(a.reason ?? "Open this site?", T.ui(), T.text, wrap: true)); code(a.command); if let r = a.risk { small(r, T.orange) }; row([Button("Allow", .main, go: decide(.once)), Button("Do not allow", go: decide(.deny))])
      case .rerun: gap(); text(T.str(a.reason ?? "Run this command?", T.ui(), T.text, wrap: true)); code(a.command); if let r = a.risk { small(r, T.orange) }; small("It runs in the agent's copy of your project, not in your folder. A yes also covers later runs of this exact command for this agent."); row([Button("Run it", .main, go: decide(.once)), Button("Do not run it", go: decide(.deny))])
      case .stuck, .budget: gap(); text(T.str(a.reason ?? "Paused", T.ui(), T.text, wrap: true)); let go = { (n: Manager.Next) in { [unowned self] in self.act { await m.unpause(id, n) } } }
        row([Button(a.kind == .stuck ? "Try another way" : "Continue", .main, go: go(.go)), Button("Wrap up", go: go(.wrap)), Button("Stop here", go: go(.stop))])
      case .question:
        if let w = a.alone { small("Irbis waits for you with this one, because \(w).") }
        for q in a.questions { gap(); text(T.str(q.question, T.ui(), T.text, wrap: true)); let f = fields.first { $0.0 == q.question }?.1 ?? { let f = Field("Or write your own", label: "Your answer"); fields.append((q.question, f)); f.typed = { [weak self, weak f] in self?.answers[q.question] = f?.stringValue; self?.ready() }; return f }()
          row(q.options.map { o in let b = Button(o.label) { [unowned self] in answers[q.question] = o.label; f.stringValue = o.label; redo() }; b.on = answers[q.question] == o.label; b.toolTip = o.description; return b }); y += 8; field(f) }
        let b = Button("Answer", .main) { [unowned self] in m.answer(id, a.id, answers) }; row([b]); send = b; ready() }
    }
    setAccessibilityLabel("\(word): \(c.request)"); needsDisplay = true; return y
  }
  private weak var send: Button?
  private func budgets(_ c: Card) { let m = NSMenu(); for n in Budget.sizes { let i = NSMenuItem(title: Budget.name(n), action: #selector(chose(_:)), keyEquivalent: ""); i.target = self; i.tag = n; i.state = n == c.budget ?? 0 ? .on : .off; m.addItem(i) }; if let e = NSApp.currentEvent { NSMenu.popUpContextMenu(m, with: e, for: self) } }
  @objc private func chose(_ i: NSMenuItem) { if let id = c?.id { manager.setBudget(id, i.tag) } }
  private func ready() { send?.enabled = !waiting && (c?.ask?.questions.allSatisfy { !(answers[$0.question] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } ?? false) }

  override func draw(_ d: NSRect) {
    for (r, f) in boxes { f.setFill(); r.round(6).fill() }; if let o = over, o < links.count { T.white(0.06).setFill(); links[o].0.round(6).fill() }; for r in corners { Self.mark(r) }
    for (col, x, y) in dots { col.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 6, height: 6)).fill() }; for (i, x, y) in pics { i.at(x, y) }; for (i, r, _) in shots { i.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]) }; for (s, r) in parts { T.draw(s, r) }
  }
  /// Two opposite round corners, as in the app icon.
  static func mark(_ b: NSRect) {
    let r = b.insetBy(dx: 0.75, dy: 0.75), k: CGFloat = 8, n: CGFloat = 16, p = NSBezierPath(); p.lineWidth = 1.5; p.lineCapStyle = .round
    p.move(to: NSPoint(x: r.minX, y: r.minY + n)); p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + n, y: r.minY), radius: k); p.line(to: NSPoint(x: r.minX + n, y: r.minY))
    p.move(to: NSPoint(x: r.maxX, y: r.maxY - n)); p.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.maxX - n, y: r.maxY), radius: k); p.line(to: NSPoint(x: r.maxX - n, y: r.maxY)); T.text.setStroke(); p.stroke()
  }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return links.firstIndex { $0.0.contains(p) } }
  override func mouseMoved(with e: NSEvent) { let n = covered ? nil : at(e); if n != over { over = n; needsDisplay = true } }; override func mouseExited(with e: NSEvent) { if over != nil { over = nil; needsDisplay = true } }
  override func resetCursorRects() { for s in shots { addCursorRect(s.1, cursor: .pointingHand) } }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(superview) }; override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if let s = shots.first(where: { $0.1.contains(p) }) { show(s.2) } else if let i = at(e) { open(links[i].1) } }
  private func show(_ f: String) { NSWorkspace.shared.open(URL(fileURLWithPath: f)) }
  override func accessibilityChildren() -> [Any]? {
    let f = { (r: NSRect) in NSRect(x: r.minX, y: self.bounds.height - r.maxY, width: r.width, height: r.height) }
    let words: [Any] = parts.map { (s: NSAttributedString, r: NSRect) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(f(r)); return e }
    let go: [Any] = links.map { (r: NSRect, w: Details.What) -> Any in let e = Rows.RowElement(); e.setAccessibilityRole(.button); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(f(r)); if case .check = w { e.setAccessibilityLabel("Show the check output") } else if case .agent(let i) = w { e.setAccessibilityLabel("Go to \(self.manager.card(i)?.model.name ?? "the agent")") } else { e.setAccessibilityLabel("Show the proof") }; e.go = { [weak self] in self?.open(w) }; return e }
    let seen: [Any] = shots.enumerated().map { n, s -> Any in let e = Rows.RowElement(); e.setAccessibilityRole(.button); e.setAccessibilityParent(self); e.setAccessibilityLabel("Open the picture from \(s.2.hasSuffix("before.png") ? "before" : "after")"); e.setAccessibilityFrameInParentSpace(f(s.1)); e.go = { [weak self] in self?.show(s.2) }; return e }
    return words + go + seen + kids as [Any] + fields.map(\.1)
  }
}

/// Everything below the panel's title, in one scrolling column: the head as a view, then change and log lines that are drawn only while you see them.
final class Page: Rows {
  struct Line {
    enum Kind { case head, section, step, file, fold, note, text, diff, remark, write }
    var kind: Kind, text = "", number: Int? = nil, color = T.text, diff: DiffLine? = nil
    /// What a click opens or folds, and whether it is open now.
    var key: String? = nil, open = false, detail = ""
    /// For a step: its icon, and whether the line runs on above and below it.
    var icon: String? = nil, tint = T.dim, up = false, down = false, code = false
    /// A note you wrote, and the file a line is in.
    var remark: Remark? = nil, path = ""
  }
  private(set) var lines: [Line] = []; private(set) var cells: [(line: Int, part: Int)] = [], picked: ClosedRange<Int>?, start = -1, dragged = false, cut: (line: Int, right: Bool, chars: [Character]) = (-1, false, []), laid: CGFloat = 0
  let head: Head; var headH: CGFloat = 0, beside = false, unfold: (Int) -> Void = { _ in }, toggle: (String) -> Void = { _ in }; private let w = ("0" as NSString).size(withAttributes: [.font: T.mono()]).width
  /// Notes on lines: `notes` when they can be written here now.
  var notes = false, write: (Remark) -> Void = { _ in }, drop: (Remark) -> Void = { _ in }; let writer = Writer(); private var onRight = true
  init(_ h: Head) { head = h; super.init(); addSubview(head); head.isHidden = true; addSubview(writer); writer.isHidden = true; bottom = 12; writer.grown = { [weak self] in self?.flow() } }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  private var numbered = false; private var half: CGFloat { (bounds.width / 2).rounded() }
  /// Where the text of a line starts, and how many letters fit.
  private func room(_ l: Line) -> (x: CGFloat, cols: Int) { let x: CGFloat = l.kind == .diff ? beside ? 50 : 64 : numbered ? 56 : l.icon != nil ? 44 : 16; return (x, max(8, Int(((l.kind == .diff && beside ? half : bounds.width) - x - 12) / w))) }

  func put(_ l: [Line]) { lines = l; numbered = l.contains { $0.kind == .text && $0.number != nil }; picked = nil; flow() }
  /// Long lines are cut into rows of equal width, so any row can be found without measuring text.
  func flow() {
    laid = bounds.width; cut.line = -1; cells = []; var h: [CGFloat] = []; cells.reserveCapacity(lines.count)
    for (i, l) in lines.enumerated() {
      func add(_ n: Int, _ v: CGFloat) { for p in 0..<n { cells.append((i, p)); h.append(v) } }
      switch l.kind { case .head: add(1, headH); case .section: add(1, 52); case .step: add(1, 28); case .file: add(1, 34); case .fold: add(1, 24); case .note: add(1, 22); case .remark: add(1, T.size(T.str(l.text, T.ui(), T.text, wrap: true), max(40, bounds.width - 116)).height + 22); case .write: add(1, writer.high(max(80, bounds.width - 56)) + 8)
      case .text: let c = room(l).cols; add(max(1, (l.text.count + c - 1) / c), 18)
      case .diff: let c = room(l).cols, n = max(l.diff?.left?.text.count ?? 0, l.diff?.right?.text.count ?? 0); add(max(1, (n + c - 1) / c), 18) }
    }
    set(heights: h); scrolled()
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); if n.width != laid, n.width > 0 { flow() } }
  override func scrolled() { let on = lines.first?.kind == .head && !cells.isEmpty; head.isHidden = !on || rect(0).maxY < 0; if on { let r = rect(0); if head.frame != r { head.frame = r } }
    if let n = lines.firstIndex(where: { $0.kind == .write }), let i = cells.firstIndex(where: { $0.line == n }) { let r = rect(i); writer.frame = NSRect(x: 40, y: r.minY + 2, width: max(80, r.width - 56), height: r.height - 8); writer.isHidden = false } else if !writer.isHidden { writer.isHidden = true } }
  /// Shows the place where you write.
  func toWriter() { if let n = lines.firstIndex(where: { $0.kind == .write }), let i = cells.firstIndex(where: { $0.line == n }) { reveal(i) } }
  private func piece(_ i: Int, _ s: String, _ p: Int, _ cols: Int, right: Bool) -> String {
    if cut.line != i || cut.right != right { cut = (i, right, Array(s)) }; let a = min(cut.chars.count, p * cols), b = min(cut.chars.count, a + cols); return String(cut.chars[a..<b])
  }
  override func can(_ i: Int) -> Bool { let l = lines[cells[i].line]; return l.key != nil || l.kind == .fold && l.diff?.fold != nil || l.kind == .remark && notes || about(l, right: true) != nil || about(l, right: false) != nil }
  /// What a note on this line would be about. Side by side, the half with the mouse decides.
  private func about(_ l: Line, right: Bool) -> Remark? {
    guard notes, l.kind == .diff, !l.path.isEmpty, let d = l.diff, let s = beside && !right ? d.left : d.right ?? (beside ? nil : d.left) else { return nil }
    if beside, !right, s.kind == .same { return d.right.flatMap { r in r.number.map { Remark(path: l.path, line: $0, code: r.text) } } }; return s.number.map { Remark(path: l.path, line: $0, old: s.kind == .del, code: s.text) }
  }
  #if IRBIS_DRIVER
  /// The row of a line, and where its number stands.
  func spot(_ path: String, _ n: Int, old: Bool) -> (Int, CGFloat)? { cells.firstIndex { let l = lines[$0.line], d = l.diff; return $0.part == 0 && l.kind == .diff && l.path == path && (old ? d?.left?.kind == .del && d?.left?.number == n : d?.right?.number == n) }.map { ($0, beside && !old ? half + 20 : 28) } }
  #endif
  private func inHalf(_ e: NSEvent) -> Bool { !beside || convert(e.locationInWindow, from: nil).x >= half }
  /// A click on the number of a line writes a note. The rest of the line is for selecting.
  private func onNumber(_ e: NSEvent) -> Bool { let x = convert(e.locationInWindow, from: nil).x; return beside ? x.truncatingRemainder(dividingBy: half) < 48 : x < 62 }
  override func mouseMoved(with e: NSEvent) { let r = inHalf(e); if r != onRight { onRight = r; needsDisplay = true }; super.mouseMoved(with: e) }
  override func mouseUp(with e: NSEvent) {
    let i = row(e); if i >= 0 { let l = lines[cells[i].line]; onRight = inHalf(e); if l.kind == .diff, !onNumber(e) { return }; if l.kind == .remark, notes, !dragged, let r = l.remark, convert(e.locationInWindow, from: nil).x > bounds.width - 44 { return drop(r) } }; super.mouseUp(with: e)
  }
  override func open(_ i: Int) { guard !dragged else { return }; let l = lines[cells[i].line]; if let r = l.kind == .remark ? l.remark : about(l, right: onRight) ?? about(l, right: !onRight) { write(r) } else if let k = l.key { toggle(k) } else if let f = l.diff?.fold { unfold(f) } }
  override func back(_ i: Int, _ r: NSRect) { if can(i), i == over, ![.diff, .remark].contains(lines[cells[i].line].kind) { T.white(0.06).setFill(); (lines[cells[i].line].kind == .section ? NSRect(x: 8, y: r.minY + 15, width: r.width - 16, height: 32) : r.insetBy(dx: 8, dy: 1)).round(6).fill() } }
  private func words(_ i: Int) -> String {
    let (n, p) = cells[i], l = lines[n]; if l.kind == .remark { return l.remark?.text ?? "" }; guard l.kind == .diff, let d = l.diff else { return l.kind == .head || l.kind == .write ? "" : l.kind == .fold ? "\(d(l)) unchanged lines" : l.kind == .text ? piece(n, l.text, p, room(l).cols, right: false) : l.text }
    let c = room(l).cols; return [d.left.map { piece(n, $0.text, p, c, right: false) }, d.right.map { piece(n, $0.text, p, c, right: true) }].compactMap { $0 }.joined(separator: beside ? "\t" : "")
    func d(_ l: Line) -> Int { l.diff?.hidden ?? 0 }
  }
  override func label(_ i: Int) -> String { let l = lines[cells[i].line]; if l.kind == .remark { return "\(l.remark?.by.map { "Note of \($0)" } ?? "Your note") on line \(l.remark?.line ?? 0): \(l.remark?.text ?? "")" }; if l.key != nil { return [l.text, l.detail, l.open ? "open" : "closed"].filter { !$0.isEmpty }.joined(separator: ", ") }; guard l.kind == .diff, let d = l.diff else { return words(i) }; if beside { return words(i) }; let k = (d.right ?? d.left)!.kind; return (k == .add ? "Added: " : k == .del ? "Removed: " : "") + words(i) }
  override func drawRow(_ i: Int, _ r: NSRect) {
    let (n, p) = cells[i], l = lines[n]; if picked?.contains(i) == true { T.rgb(0x3A4A66).setFill(); r.fill() }
    switch l.kind {
    case .head, .write: return
    case .remark:
      let b = NSRect(x: 40, y: r.minY + 2, width: r.width - 56, height: r.height - 8); T.white(i == over && notes ? 0.12 : 0.07).setFill(); b.round(8).fill(); T.icon(l.remark?.by != nil ? "eye" : "message-square", T.dim, 14)?.at(b.minX + 10, b.minY + 10); T.draw(T.str(l.text, T.ui(), T.text, wrap: true), NSRect(x: b.minX + 32, y: b.minY + 7, width: max(40, b.width - 60), height: b.height - 14)); if i == over, notes { T.icon("x", T.dim, 14)?.at(b.maxX - 22, b.minY + 10) }
    case .section:
      T.border.setFill(); NSRect(x: 16, y: r.minY + 8, width: r.width - 32, height: 1).fill(); let t = T.str(l.text, T.ui(13, medium: true), T.text), tw = t.size().width.rounded(.up) + 1; T.draw(t, NSRect(x: 16, y: r.minY + 21, width: tw, height: 20))
      T.draw(T.str(l.detail, T.ui(12), T.dim), NSRect(x: 24 + tw, y: r.minY + 21, width: max(0, r.width - tw - 60), height: 20)); if l.key != nil { T.icon(l.open ? "chevron-down" : "chevron-right", T.quiet, 12)?.at(r.width - 26, r.minY + 25) }
    case .step:
      T.white(0.14).setFill(); if l.up { NSRect(x: 22.5, y: r.minY, width: 1, height: 5).fill() }; if l.down { NSRect(x: 22.5, y: r.minY + 23, width: 1, height: r.height - 23).fill() }
      if let n = l.icon, !n.isEmpty { T.icon(n, l.tint, 14)?.at(16, r.minY + 7) } else { l.tint.setFill(); NSBezierPath(ovalIn: NSRect(x: 20, y: r.minY + 11, width: 6, height: 6)).fill() }
      let e = T.str(l.detail, T.ui(12), T.quiet), ew = l.detail.isEmpty ? 0 : e.size().width.rounded(.up) + 1, right = r.width - (l.key == nil ? 16 : 34); if ew > 0 { T.draw(e, NSRect(x: right - ew, y: r.minY + 4, width: ew, height: 20)) }; if l.key != nil { T.icon(l.open ? "chevron-down" : "chevron-right", i == over ? T.text : T.quiet, 12)?.at(r.width - 26, r.minY + 8) }
      T.draw(T.str(l.text, l.code ? T.mono() : T.ui(), l.color), NSRect(x: 40, y: r.minY + 4, width: max(0, right - 40 - (ew > 0 ? ew + 8 : 0)), height: 20))
    case .note: T.draw(T.str(l.text, T.ui(12), l.color == T.text ? T.dim : l.color), NSRect(x: 16, y: r.minY + 1, width: r.width - 32, height: 20))
    case .fold: let h = l.diff?.hidden ?? 0, s = "\(h) unchanged \(h == 1 ? "line" : "lines")"; T.white(0.03).setFill(); r.insetBy(dx: 6, dy: 2).round(5).fill(); if can(i) { T.icon("chevron-right", T.quiet, 12)?.at(16, r.minY + 6) }; T.draw(T.str(s, T.ui(12), i == over && can(i) ? T.text : T.quiet), NSRect(x: 34, y: r.minY + 2, width: r.width - 50, height: 20))
    case .file:
      let d = l.diff; T.icon(l.open ? "chevron-down" : "chevron-right", i == over ? T.text : T.quiet, 12)?.at(16, r.minY + 12); T.icon(FileIcon.name(l.text), T.gray)?.at(34, r.minY + 10); let a = T.str(d.map { $0.added > 0 ? "+\($0.added)" : "" } ?? "", T.mono(11), T.green), b = T.str(d.map { $0.removed > 0 ? "−\($0.removed)" : "" } ?? "", T.mono(11), T.red), aw = a.size().width + 1, bw = b.size().width + 1
      T.draw(b, NSRect(x: r.width - 16 - bw, y: r.minY + 8, width: bw, height: 20)); T.draw(a, NSRect(x: r.width - 24 - bw - aw, y: r.minY + 8, width: aw, height: 20)); T.draw(T.str(l.text, T.ui(13, medium: true), T.text), NSRect(x: 57, y: r.minY + 8, width: r.width - 89 - aw - bw, height: 20))
    case .text: let (x, cols) = room(l); if l.down { T.white(0.14).setFill(); NSRect(x: 22.5, y: r.minY, width: 1, height: r.height).fill() }; if p == 0, let k = l.number { number(k, 44, r.minY) }; T.draw(T.str(piece(n, l.text, p, cols, right: false), T.mono(), l.color, line: 18), NSRect(x: x, y: r.minY, width: r.width - x, height: 18))
    case .diff:
      guard let d = l.diff else { return }; let sel = picked?.contains(i) == true
      if beside { side(n, p, d.left, NSRect(x: 0, y: r.minY, width: half - 1, height: r.height), right: false, sel); side(n, p, d.right, NSRect(x: half + 1, y: r.minY, width: r.width - half - 1, height: r.height), right: true, sel) } else if let s = d.right ?? d.left { side(n, p, s, r, right: d.right != nil, sel) }
      // The number becomes a plus under the mouse.
      if i == over, picked == nil, about(l, right: onRight) != nil { let b = NSRect(x: beside ? (onRight ? half + 1 : 0) + 17 : 26, y: r.minY, width: 18, height: 18); T.text.setFill(); b.round(5).fill(); T.icon("plus", T.paper, 14)?.at(b.minX + 2, b.minY + 2) } }
  }
  private func number(_ k: Int, _ to: CGFloat, _ y: CGFloat) { let s = T.str("\(k)", T.mono(11), T.quiet, line: 18), x = s.size().width; T.draw(s, NSRect(x: to - x, y: y, width: x + 2, height: 18)) }
  private func side(_ n: Int, _ p: Int, _ s: DiffLine.Side?, _ r: NSRect, right: Bool, _ sel: Bool) {
    guard let s else { T.white(0.02).setFill(); return r.fill(using: .sourceOver) }; let (x, cols) = room(lines[n]), tone = s.kind == .add ? T.green : T.red, changed = s.kind != .same
    if changed, !sel { tone.withAlphaComponent(0.11).setFill(); r.fill(using: .sourceOver) }
    if changed { tone.withAlphaComponent(0.34).setFill(); for m in s.marks { let a = max(m.lowerBound - p * cols, 0), b = min(m.upperBound - p * cols, cols); if a < b { NSRect(x: r.minX + x + CGFloat(a) * w - 1, y: r.minY + 1, width: CGFloat(b - a) * w + 2, height: 16).round(3).fill() } } }
    if p == 0 { if let k = s.number { number(k, r.minX + (beside ? 34 : 44), r.minY) }; if changed { T.draw(T.str(s.kind == .add ? "+" : "−", T.mono(), tone, line: 18), NSRect(x: r.minX + (beside ? 39 : 51), y: r.minY, width: 12, height: 18)) } }
    T.draw(T.str(piece(n, s.text, p, cols, right: right), T.mono(), changed ? T.text : T.pair(0xC4C4C4, 0x3D3D3D), line: 18), NSRect(x: r.minX + x, y: r.minY, width: r.width - x, height: 18))
  }
  override func mouseDown(with e: NSEvent) { super.mouseDown(with: e); window?.makeFirstResponder(self); picked = nil; dragged = false; start = row(e); needsDisplay = true }
  override func mouseDragged(with e: NSEvent) { let i = row(e); guard i >= 0, start >= 0, i != start || dragged else { return }; dragged = true; picked = min(i, start)...max(i, start); needsDisplay = true }
  @objc func copy(_ s: Any?) { guard let p = picked else { return }; var out = "", last = -1; for i in p where i < cells.count && lines[cells[i].line].kind != .head { if cells[i].line != last, last >= 0 { out += "\n" }; out += words(i); last = cells[i].line }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(out, forType: .string) }
  @objc override func selectAll(_ s: Any?) { if count > 0 { picked = 0...(count - 1); needsDisplay = true } }
  override func keyDown(with e: NSEvent) { if !scroll(e) { if e.keyCode == 53 { leave() } else { super.keyDown(with: e) } } }
  func scroll(_ e: NSEvent) -> Bool { switch e.keyCode { case 125: scroll(to: offset + 54); case 126: scroll(to: offset - 54); case 121, 49: scroll(to: offset + bounds.height - 36); case 116: scroll(to: offset - bounds.height + 36); case 115: scroll(to: 0); case 119: toEnd(); default: return false }; return true }
}

/// The right panel: one agent, or one file. The decision buttons stay at the bottom.
final class Details: Pane {
  enum What: Equatable { case agent(String), file(String), change(String), check(String), proof(String), pull(String), issue(Int); var link: String? { if case .pull(let l) = self { return l }; return nil }; var card: String? { switch self { case .agent(let c), .check(let c), .proof(let c): return c; default: return nil } }; var path: String? { switch self { case .file(let p), .change(let p): return p; default: return nil } } }
  /// What a pull request or an issue shows. The window knows them.
  var feed: (What) -> Feed? = { _ in nil }; private var fed_: Feed?
  func fed() { guard let w = what, let f = feed(w) else { return }; fed_ = f; title = f.title; body = f.body; note = ""; layOut() }
  private(set) var what: What?; private(set) var c: Card?; let manager: Manager, page: Page, head: Head; private let store: Store, clock = Clock(), foot = Pane(), box = Pane(); private weak var project: Project?
  private var turn = 0, note = "", reading = false, again = false, diffs: [DiffRow] = [], opened: Set<Int> = [], steps: [LogStep] = [], folds: [String: Bool] = [:], body: [Page.Line] = [], buttons: [Button] = [], sure = false, waiting = false, redirect: Field?, title = "", loaded: Card.State?
  /// The note you are writing, and those on your own files. The agents in your terminals can get them, or a new one.
  var cubs: () -> Void = {}; var race: (String) -> Void = { _ in }, trails: (String) -> Void = { _ in }, win: (String) async -> Bool = { _ in false }; var ship: (String) -> Void = { _ in }, see: (String) -> Void = { _ in }
  private var writing: Remark?, loose: (project: String, list: [Remark])?; var visitors: () -> [AgentList.Visitor] = { [] }, hand: (String, String) -> Bool = { _, _ in false }, begin: (String) async -> Bool = { _ in false }
  var close: () -> Void = {}, toast: (String, Bool) -> Void = { _, _ in }, go: (What) -> Void = { _ in }, decided: (String) -> Void = { _ in }, tryIt: (String, Bool) -> Void = { _, _ in }, wide: () -> Void = {}
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close details") { [weak self] in self?.close() }
  private lazy var back = Button("", .ghost, picture: T.icon("chevron-left", T.dim), label: "Back to the agent") { [weak self] in self?.leave() }
  private lazy var view = Button("", .ghost) { [weak self] in self?.flip() }
  /// The chat instead of the result. It stays that way for the next agent too.
  private var talking = false, raw: [LogLine] = []; private let talk = Talk()
  private lazy var chat = Button("", .ghost, picture: T.icon("message-square", T.dim), label: "Show the chat") { [weak self] in self?.toggleTalk() }
  func toggleTalk() { talking.toggle(); stopRedirect(); let l = talking ? "Show the result" : "Show the chat"; chat.picture = T.icon(talking ? "file" : "message-square", T.dim); chat.setAccessibilityLabel(l); chat.toolTip = l; layOut(); if talking { talk.focus() } }
  var chatWords: [String] { talking ? talk.words : [] }
  init(_ m: Manager) {
    manager = m; store = m.store; head = Head(m); page = Page(head); super.init(); fill = T.panel; layer?.cornerRadius = 10; layer?.masksToBounds = true; [page, talk, foot, x, back, view, chat, clock].forEach(addSubview); chat.toolTip = "Show the chat"; talk.result = { [weak self] in self?.toggleTalk() }; talk.post = { [weak self] t in guard let self, let id = c?.id else { return }; Task { @MainActor in do { try await m.send(id, t) } catch { self.toast("\(error)", true) } } }; talk.now = { [weak self] in guard let self, let id = c?.id else { return }; do { try m.sendHeld(id) } catch { toast("\(error)", true) } }; foot.addSubview(box); box.fill = T.white(0.07); box.layer?.cornerRadius = 6; page.clipsToBounds = true; page.beside = store.settings.beside; page.leave = { [weak self] in self?.leave() }; page.unfold = { [weak self] in self?.opened.insert($0); self?.draw() }; page.toggle = { [weak self] in guard let self else { return }; if fed_ != nil { if $0.hasPrefix("https://") { see($0) } } else { fold($0) } }
    head.side = { [weak self] in self?.race($0) }; head.trails = { [weak self] in self?.trails($0) }; head.den = { [weak self] in self?.cubs() }; head.redo = { [weak self] in self?.layOut() }; head.act = { [weak self] in self?.act($0) }; head.open = { [weak self] in self?.go($0) }; look(); setAccessibilityElement(true); setAccessibilityRole(.group)
    page.write = { [weak self] in self?.write($0) }; page.drop = { [weak self] r in var r = r; r.text = ""; self?.put(r) }; page.writer.cancel = { [weak self] in self?.stopWriting() }; page.writer.done = { [weak self] t in guard let self, var r = writing else { return }; if r.text != t { r.by = nil }; r.text = t; if put(r) { stopWriting() } }
  }
  required init?(coder: NSCoder) { fatalError() }
  /// Escape: from an output back to its agent, and from there out.
  func leave() { switch what { case .check(let c), .proof(let c): go(.agent(c)); default: close() } }
  var redirecting: Bool { redirect != nil }

  // ---- what it shows ----

  func show(_ w: What, _ p: Project?) {
    let same = w == what; if !same { stopRedirect(); writing = nil; sure = false; turn += 1; diffs = []; opened = []; steps = []; raw = []; folds = [:]; body = []; loaded = nil; note = "Loading"; store.watchLog(nil) }; what = w; project = p; c = w.card.flatMap(manager.card)
    fed_ = nil; let t = turn
    func read(_ empty: String, _ f: @escaping () throws -> (String, String?), diff: Bool) {
      DispatchQueue.global(qos: .userInitiated).async { let r = Result { try f() }, text = (try? r.get()).flatMap { $0.1 == nil ? $0.0 : nil } ?? "", d = diff ? DiffRow.rows(text) : [], l = diff ? [] : Self.numbered(text)
        DispatchQueue.main.async { guard self.turn == t else { return }; switch r { case .success(let v): self.note = v.1 ?? (text.isEmpty ? empty : ""); case .failure(let e): self.note = "\(e)" }; self.diffs = d; self.body = l; self.draw(); if !same { self.page.scroll(to: 0) } } }
    }
    let part = { (n: String, r: RunFacts?) in r.map { "\(n), exit code \($0.exitCode)\n\n\($0.output.isEmpty ? "It printed nothing." : $0.output)" } }
    switch w {
    case .pull, .issue: note = ""; if let f = feed(w) { fed_ = f; title = f.title; body = f.body }
    case .agent(let id): title = ""; note = ""; if !same { store.watchLog(id) { [weak self] in self?.log(id) }; log(id) }; change()
    case .file(let f): title = f; read("This file is empty.", { try p?.read(f) ?? ("", nil) }, diff: false)
    case .change(let f): title = f; read("No difference to show.", { (try p?.diff(f) ?? "", nil) }, diff: true)
    case .check: title = "Check output"; body = Self.numbered(c?.checks.output ?? ""); note = body.isEmpty ? "The check printed nothing." : ""
    case .proof: title = "Proof output"; body = Self.numbered([part("Before", c?.proof?.before), part("After", c?.proof?.after)].compactMap { $0 }.joined(separator: "\n\n\n")); note = body.isEmpty ? "Nothing ran yet." : "" }
    clock.card = title.isEmpty ? c : nil; layOut(); if !same { page.scroll(to: 0) }; setAccessibilityLabel(title.isEmpty ? "Agent details" : title)
  }
  private static func numbered(_ s: String) -> [Page.Line] { var l = s.components(separatedBy: "\n"); if l.last == "" { l.removeLast() }; return l.enumerated().map { Page.Line(kind: .text, text: $1.replacingOccurrences(of: "\t", with: "    "), number: $0 + 1) } }
  /// The whole change with every line, once the agent is done with it.
  private func change() {
    guard case .agent(let id)? = what, let c, [.done, .failed, .kept, .tossed].contains(c.state) else { loaded = nil; diffs = []; return }; guard loaded != c.state else { return }; let keep = loaded == .done && c.state == .kept || loaded == .kept && c.state == .done; loaded = c.state; if keep { return }; let t = turn, m = manager
    Task { @MainActor in let d = await m.wholeDiff(id), r = await Task.detached(priority: .userInitiated) { DiffRow.rows(d) }.value; guard self.turn == t, self.loaded != nil else { return }; if r != self.diffs { self.opened = []; self.diffs = r; self.draw() } }
  }
  /// Read from disk only while it is open, at most a few times a second.
  private func log(_ id: String) {
    if reading { again = true; return }; reading = true; let t = turn, s = store, first = steps.isEmpty, asked = c?.request ?? ""
    DispatchQueue.global(qos: .userInitiated).async { let raw = s.readLog(id), l = LogStep.of(raw, request: asked)
      DispatchQueue.main.asyncAfter(deadline: .now() + (first ? 0 : 0.2)) { self.reading = false; guard self.turn == t else { self.again = false; if case .agent(let n)? = self.what { self.log(n) }; return }; let low = self.page.offset > 0 && self.page.atEnd; self.steps = l; self.raw = raw; self.draw(); if low { self.page.toEnd() }; if self.again { self.again = false; self.log(id) } } }
  }
  private func draw() {
    var l: [Page.Line] = []; let d = Diff.lines(diffs, beside: page.beside, open: opened).map { d -> Page.Line in switch d.kind { case .file: return .init(kind: .file, text: d.text, diff: d); case .note: return .init(kind: .note, text: d.text); case .fold: return .init(kind: .fold, diff: d); case .line: return .init(kind: .diff, diff: d) } }, noted = withNotes(d)
    page.notes = takes
    if case .agent? = what { l.append(.init(kind: .head)); l += changes(noted); l += activity() } else { l = noted + body }
    let at = page.offset; page.put(l); page.scroll(to: at); view.isHidden = diffs.isEmpty || talks; if talks, let c { talk.show(c, ChatLine.of(c, raw)) }; needsDisplay = true
  }
  // ---- notes on lines ----

  private var takes: Bool { switch what { case .agent: return c?.takesNotes == true; case .change: return project != nil; default: return false } }
  /// The notes that belong to what you see. Those on your own files are kept per project.
  private var notes: [Remark] {
    switch what { case .agent: return c?.takesNotes == true ? c?.remarks ?? [] : []
    case .change: guard let p = project?.path else { return [] }; if loose?.project != p { loose = (p, store.remarks(p)) }; return loose?.list ?? []
    default: return [] }
  }
  private func write(_ r: Remark) { guard takes, !waiting else { return }; let r = notes.first { $0.at(r) } ?? r; writing = r; draw(); page.writer.begin(r.text); page.toWriter() }
  private func stopWriting() { guard writing != nil else { return }; writing = nil; window?.makeFirstResponder(page); draw() }
  @discardableResult private func put(_ r: Remark) -> Bool {
    switch what { case .agent(let id): do { try manager.remark(id, r) } catch { toast("\(error)", true); return false }
    case .change: guard let p = project?.path else { return false }; let l = Remark.put(r, in: notes); loose = (p, l); store.save(l, p); layOut()
    default: return false }; return true
  }
  /// Each note under its line. One whose line is folded away stands at the top of its file.
  private func withNotes(_ d: [Page.Line]) -> [Page.Line] {
    guard takes else { return d }; let all = notes; var out: [Page.Line] = [], path = "", left = all, top = 0; out.reserveCapacity(d.count + all.count + 1)
    let row = { (r: Remark) -> Page.Line in r.id == self.writing?.id ? .init(kind: .write, remark: self.writing) : .init(kind: .remark, text: (r.by.map { $0 + ": " } ?? "") + r.text, remark: r) }; func close() { let l = left.filter { $0.path == path }; if !l.isEmpty { out.insert(contentsOf: l.map(row), at: top); left.removeAll { $0.path == path } } }
    for var x in d {
      if x.kind == .file { close(); path = x.text; top = out.count + 1 }; x.path = path; out.append(x); guard x.kind == .diff, let l = x.diff else { continue }
      let on = { (r: Remark) in r.path == path && (r.old ? l.left?.kind == .del && l.left?.number == r.line : l.right?.number == r.line) }
      for r in left where on(r) { out.append(row(r)) }; left.removeAll(where: on); if let w = writing, on(w), !all.contains(where: { $0.id == w.id }) { out.append(.init(kind: .write, remark: w)) }
    }; close(); return out
  }
  private func sendNotes() -> [Button] {
    let l = notes, n = l.count == 1 ? "1 note" : "\(l.count) notes"; guard !l.isEmpty else { return [] }
    if case .agent(let id)? = what { let m = manager; return [Button("Send \(n)", .main) { [unowned self] in act { [unowned self] in stopWriting(); try m.sendRemarks(id); decided(id) } }] }
    guard let p = project?.path else { return [] }; let who = visitors(), text = Remark.message(l, code: true), sent = { [weak self] in self?.loose = (p, []); self?.store.save([], p); self?.stopWriting(); self?.layOut() }
    let give = { [weak self] (v: AgentList.Visitor) in guard let self else { return }; if hand(v.id, text) { sent(); toast("Your notes are in \(v.tool). Press Return there to send them.", false) } else { toast("\(v.tool) is not open anymore.", true) } }
    let copy = Button("Copy \(n)", who.isEmpty ? .main : .plain) { [unowned self] in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); toast("Copied", false) }; let able = project?.far == nil || project?.git != nil; if !able, who.isEmpty { return [copy] }
    let new = !able ? copy : Button("Start an agent with them", who.isEmpty ? .main : .plain) { [unowned self] in act { [unowned self] in if await begin(text) { sent() } } }; if who.isEmpty { return [Button("Give \(n) to a new agent", .main, go: new.go)] }
    if who.count == 1 { return [Button("Send \(n) to \(who[0].tool)", .main) { give(who[0]) }, new] }
    return [Button("Send \(n) to", .main) { [unowned self] in let m = NSMenu(); for v in who { m.addItem(Choose(v.name == v.tool ? v.tool : "\(v.tool), \(v.name)") { give(v) }) }; if let e = NSApp.currentEvent { NSMenu.popUpContextMenu(m, with: e, for: self) } }, new]
  }

  private var talks: Bool { if talking, case .agent? = what, c != nil { return true }; return false }
  private func fold(_ k: String) { folds[k] = !(folds[k] ?? usual(k)); draw() }
  /// Open without asking: the changes while they are small, and the activity while there is no result yet.
  private func usual(_ k: String) -> Bool { switch k { case "changes": return true; case "activity": return [.working, .needsMe, .queued].contains(c?.state); case let f where f.hasPrefix("file "): return diffs.count <= 600; default: return false } }
  private func opened(_ k: String) -> Bool { folds[k] ?? usual(k) }
  private func changes(_ d: [Page.Line]) -> [Page.Line] {
    guard !d.isEmpty else { return [] }; let n = d.filter { $0.kind == .file }.count, on = opened("changes"); var l = [Page.Line(kind: .section, text: "Changes", key: "changes", open: on, detail: n == 1 ? "1 file" : "\(n) files")], show = true; guard on else { return l }
    for var x in d { if x.kind == .file { x.key = "file " + x.text; show = opened(x.key!); x.open = show; l.append(x) } else if show { l.append(x) } }; return l
  }
  /// What happened, one line each. The output of a step opens on a click.
  private func activity() -> [Page.Line] {
    let live = c?.state == .working, on = opened("activity"); if steps.isEmpty, !live { return [] }; var l = [Page.Line(kind: .section, text: "Activity", key: "activity", open: on, detail: steps.isEmpty ? "" : steps.count == 1 ? "1 step" : "\(steps.count) steps")]; guard on else { return l }
    if steps.isEmpty { l.append(.init(kind: .step, text: "Starting", color: T.dim, tint: T.blue)) }
    for (i, s) in steps.enumerated() {
      let last = i == steps.count - 1, now = last && live, key = "step \(i)", open = s.more && opened(key), passed = s.kind == .check && !s.bad && !s.out.isEmpty; var icon = ""
      switch s.kind { case .read: icon = "file"; case .edit: icon = "pencil"; case .run: icon = "terminal"; case .search: icon = "search"; case .web: icon = "globe"; case .check: icon = passed ? "check" : s.bad ? "x" : "flask-conical"; case .you: icon = "corner-down-left"; case .blocked: icon = "x"; case .other: icon = "wrench"; case .said, .note: icon = "" }
      let side = s.kind == .check ? "Irbis" : s.kind == .you ? "You" : s.allowed ? "Allowed" : ""
      l.append(.init(kind: .step, text: s.text, color: s.kind == .said || s.kind == .you ? T.text : T.dim, key: s.more ? key : nil, open: open, detail: side, icon: icon, tint: s.bad ? T.red : passed ? T.green : now ? T.blue : icon.isEmpty ? T.quiet : T.dim, up: i > 0, down: !last || open, code: s.kind == .run || s.kind == .check))
      if open { for o in s.out { for t in o.text.components(separatedBy: "\n") { l.append(.init(kind: .text, text: t.replacingOccurrences(of: "\t", with: "    "), color: o.bad ? T.rgb(0xFF9A90) : T.dim, icon: "", down: !last)) } } }
    }
    return l
  }
  /// The agent changed. Only its own panel cares.
  func update(_ n: Card) { guard what?.card == n.id else { return }; if n.state != c?.state { sure = false; if !n.takesNotes { writing = nil } }; if case .agent? = what { c = n; clock.card = n; change(); layOut() } }
  func stop() { turn += 1; what = nil; c = nil; clock.card = nil; diffs = []; steps = []; body = []; stopRedirect(); store.watchLog(nil); page.put([]) }
  private func flip() { page.beside.toggle(); store.settings.beside = page.beside; look(); if page.beside { wide() }; draw() }
  private func look() { let b = page.beside; view.picture = T.icon(b ? "rows-2" : "columns-2", T.dim); let s = b ? "Show changes inline" : "Show changes side by side"; view.setAccessibilityLabel(s); view.toolTip = s; view.needsDisplay = true }

  // ---- layout ----

  func layOut() {
    let w = bounds.width, H = bounds.height; guard w > 0 else { return }; var out = false; if case .check? = what { out = true }; if case .proof? = what { out = true }
    back.isHidden = !out; back.frame = NSRect(x: 8, y: 8, width: 26, height: 24); x.frame = NSRect(x: w - 34, y: 8, width: 26, height: 24); view.frame = NSRect(x: w - 62, y: 8, width: 26, height: 24); clock.isHidden = c == nil || !title.isEmpty; var one = false; if case .agent? = what { one = c != nil }; chat.isHidden = !one; chat.frame = NSRect(x: w - 90, y: 8, width: 26, height: 24)
    buttons.forEach { $0.removeFromSuperview() }; buttons = []; var f: CGFloat = 0
    if case .agent? = what, let c {
      head.waiting = waiting; page.headH = head.build(c, w); buttons = actions(c); f = 52; var bx: CGFloat = 12, y: CGFloat = redirect == nil ? 12 : 52; if buttons.first?.look != .main { bx = 6 }
      let edge = bx; for b in buttons { let s = b.wanted; if bx > edge, bx + s.width > w - 8 { bx = edge; y += 32; f += 32 }; b.frame = NSRect(x: bx, y: y, width: min(s.width, w - 16), height: 28); b.enabled = !waiting; foot.addSubview(b); bx += s.width + 4 }; if redirect != nil { f += 40 }
      let tw = T.str(c.look.1, T.ui(13, medium: true), T.text).size().width; clock.frame = NSRect(x: 44 + tw, y: 10, width: max(0, w - 148 - tw), height: 20)
    } else { page.headH = 0; if let l = fed_?.buttons { buttons = l.map { b in Button(b.name, b.main ? .main : .plain, go: b.go) } } else if case .change? = what, !notes.isEmpty { buttons = sendNotes() }; if !buttons.isEmpty { f = 52; var bx: CGFloat = 12, y: CGFloat = 12; for b in buttons { let s = b.wanted; if bx > 12, bx + s.width > w - 8 { bx = 12; y += 32; f += 32 }; b.frame = NSRect(x: bx, y: y, width: min(s.width, w - 24), height: 28); b.enabled = !waiting; foot.addSubview(b); bx += s.width + 4 } } }
    foot.isHidden = f == 0; foot.fill = T.white(0.04); foot.frame = NSRect(x: 0, y: H - f, width: w, height: f); box.isHidden = redirect == nil; box.frame = NSRect(x: 12, y: 12, width: w - 24, height: 32); redirect?.frame = NSRect(x: 20, y: 19, width: w - 40, height: 18); page.frame = NSRect(x: 0, y: 40, width: w, height: max(0, H - 40 - f)); page.isHidden = talks; talk.isHidden = !talks; talk.frame = page.frame; draw()
  }
  override func setFrameSize(_ n: NSSize) { let old = bounds.size; super.setFrameSize(n); if n != old { layOut() } }
  override func draw(_ d: NSRect) {
    let w = bounds.width
    if title.isEmpty, let c { let (tone, word) = c.look; tone.setFill(); NSBezierPath(ovalIn: NSRect(x: 16, y: 17, width: 6, height: 6)).fill(); T.draw(T.str(word, T.ui(13, medium: true), c.state == .done || c.group == .settled ? T.text : tone), NSRect(x: 30, y: 10, width: w - 100, height: 20)) }
    else if let p = what?.path { T.icon(FileIcon.name(p), T.dim)?.at(16, 12); T.draw(T.str(title, T.ui(), T.text), NSRect(x: 40, y: 10, width: w - 110, height: 20)) } else if let f = fed_ { f.tone.setFill(); NSBezierPath(ovalIn: NSRect(x: 16, y: 17, width: 6, height: 6)).fill(); T.draw(T.str(title, T.ui(13, medium: true), T.text), NSRect(x: 30, y: 10, width: w - 100, height: 20)); if !f.note.isEmpty { T.draw(T.str(f.note, T.ui(), T.dim, center: true), NSRect(x: 16, y: bounds.midY - 10, width: w - 32, height: 20)) } } else { T.draw(T.str(title, T.ui(), T.text), NSRect(x: 40, y: 10, width: w - 110, height: 20)) }
    if !note.isEmpty { T.draw(T.str(note, T.ui(), T.dim, wrap: true, center: true), NSRect(x: 16, y: bounds.midY - 20, width: w - 32, height: 60)) }
  }

  // ---- deciding ----

  private func act(_ f: @escaping @MainActor () async throws -> Void) { waiting = true; layOut(); Task { @MainActor in do { try await f() } catch { toast("\(error)", true) }; waiting = false; layOut() } }
  /// Only for projects with a web server.
  private func seeing(_ c: Card) -> [Button] { guard let s = manager.canTry(c) else { return [] }; let a = Button("Try it") { [unowned self] in tryIt(c.id, false) }, b = Button("Compare") { [unowned self] in tryIt(c.id, true) }; a.toolTip = "Opens this agent's version in Irbis. Runs: \(s)"; b.toolTip = "Shows it next to yours. Runs: \(s)"; return [a, b] }
  private func actions(_ c: Card) -> [Button] {
    // Notes that wait come first. Sending them is what the notes are for, so Keep steps back.
    let l = decide(c); guard !notes.isEmpty else { return l }; l.forEach { if $0.look == .main { $0.look = .plain } }; return sendNotes() + l
  }
  private func decide(_ c: Card) -> [Button] {
    let m = manager, id = c.id, again = Button("Redirect") { [unowned self] in toggleRedirect() }
    let toss = Button(sure ? "Really toss?" : "Toss") { [unowned self] in if sure { act { [unowned self] in try await m.toss(id); decided(id) } } else { sure = true; layOut(); DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if let self, sure { sure = false; layOut() } } } }
    switch c.state {
    case .queued: return [Button("Start now") { m.startNow(id) }] + other(c, c.hold?.reached == true) + [Button("Remove") { [unowned self] in act { try await m.toss(id) } }]
    case .needsMe where c.ask?.rests == true: return [toss]
    case .working, .needsMe: return [Button("Stop") { [unowned self] in act { await m.stop(id) } }]
    case .done:
      if c.kind == .explain { return [Button("Done", .main) { [unowned self] in act { [unowned self] in try await m.toss(id); decided(id) } }, again] }
      if c.conflicts != nil { return [Button("Resolve with an agent", .main) { [unowned self] in act { [unowned self] in let n = try await m.resolve(id); go(.agent(n.id)) } }, again, toss] }
      if manager.racers(id).contains(where: { $0.id != id && ![.kept, .tossed].contains($0.state) }), !c.files.isEmpty { return [Button("Keep this one", .main) { [unowned self] in act { [unowned self] in if await win(id) { decided(id) } } }] + seeing(c) + second(c) + [again, toss] }
      return (c.onto != nil && !c.files.isEmpty ? [out(c, .main)] : []) + (c.files.isEmpty ? [] : [Button("Keep", c.onto == nil ? .main : .plain) { [unowned self] in act { [unowned self] in if try await m.keep(id) == nil { toast("Kept. The changes are in your folder, not staged.", false); decided(id) } } }]) + (c.files.isEmpty || project?.hosted != true || c.onto != nil ? [] : [out(c)]) + (c.files.isEmpty ? [] : seeing(c)) + second(c) + [again, toss]
    case .failed: let retry = { (l: Button.Look) in Button("Retry", l) { [unowned self] in act { try await m.retry(id) } } }; let back = (c.failure?.kind == .interrupted || c.failure?.kind == .limit) && c.session != nil
      return (back ? [Button(c.failure?.kind == .limit ? "Continue" : "Resume", .main) { [unowned self] in act { try m.resume(id) } }, retry(.plain)] : [retry(.main)]) + other(c, c.failure?.kind == .limit) + [again, toss]
    case .kept: return (c.pull != nil ? [out(c)] : c.commit == nil ? [Button("Commit", .main) { [unowned self] in ship(id) }] : []) + [Button("Undo Keep") { [unowned self] in act { [unowned self] in try await m.undo(id); toast("Undone. Your earlier files are back.", false) } }]
    case .tossed: return (c.pull != nil ? [out(c)] : []) + (c.files.isEmpty && c.kind != .explain ? [] : [Button("Bring back") { [unowned self] in act { try await m.bringBack(id) } }]) }
  }
  /// Every other model you have, those of other makers first. Where the agent works, they must be able to work too.
  private func readers(_ c: Card) -> [Model] { let l = store.tools.filter(\.signedIn).flatMap(\.models).filter { $0.key != c.model.key && (Remote.server(c.project) == nil || Tools.far($0)) }; return l.filter { $0.maker != c.model.maker } + l.filter { $0.maker == c.model.maker } }
  private func second(_ c: Card) -> [Button] {
    guard manager.canOpine(c), !readers(c).isEmpty else { return [] }; let b = Button("Second opinion") { [unowned self] in let m = NSMenu(); for (n, x) in readers(c).prefix(40).enumerated() { let i = NSMenuItem(title: x.name, action: #selector(asked(_:)), keyEquivalent: ""); i.target = self; i.tag = n; i.image = T.logo(x); m.addItem(i) }; if let e = NSApp.currentEvent { NSMenu.popUpContextMenu(m, with: e, for: self) } }
    b.toolTip = "Another model reads this change and writes notes on its lines. It changes nothing."; return [b]
  }
  @objc private func asked(_ i: NSMenuItem) { guard let c, readers(c).indices.contains(i.tag) else { return }; opine(readers(c)[i.tag]) }
  func opine(_ x: Model) { guard let id = c?.id else { return }; let m = manager; Task { @MainActor [weak self] in do { try await m.opine(id, x) } catch { self?.toast("\(error)", true) } } }
  /// The pull request it is in, or a new one.
  private func out(_ c: Card, _ l: Button.Look = .plain) -> Button { let b = Button(c.pull != nil ? "See pull request" : c.onto.map { "Push to #\($0.number)" } ?? "Pull request", l) { [unowned self] in if let u = c.pull { see(u) } else { ship(c.id) } }; b.toolTip = c.pull ?? "Pushes this change by itself. Your folder stays as it is."; return b }
  /// Other models that a Claude limit does not stop. None are offered when none are set up.
  private func others(_ c: Card) -> [Model] { store.tools.filter(\.signedIn).flatMap(\.models).filter { $0.maker != c.model.maker || $0.via != c.model.via } }
  private func other(_ c: Card, _ on: Bool) -> [Button] { on && !others(c).isEmpty ? [Button("Other model") { [unowned self] in let m = NSMenu(); for (n, x) in others(c).enumerated() { let i = NSMenuItem(title: x.name, action: #selector(moved(_:)), keyEquivalent: ""); i.target = self; i.tag = n; i.image = T.logo(x); m.addItem(i) }; if let e = NSApp.currentEvent { NSMenu.popUpContextMenu(m, with: e, for: self) } }] : [] }
  @objc private func moved(_ i: NSMenuItem) { guard let c, others(c).indices.contains(i.tag) else { return }; let to = others(c)[i.tag], m = manager; act { try m.move(c.id, to: to) } }
  private func stopRedirect() { redirect?.removeFromSuperview(); redirect = nil; foot.needsDisplay = true }
  func toggleRedirect() {
    if talking { return talk.focus() }
    if redirect != nil { stopRedirect(); layOut(); window?.makeFirstResponder(page); return }; guard let id = c?.id else { return }
    let f = Field("Tell it what to change, then Enter", label: "New message for this agent"), m = manager; redirect = f; foot.addSubview(f)
    f.key = { [weak self, weak f] s, _ in guard let self, let f else { return false }; if s == #selector(cancelOperation(_:)) { self.toggleRedirect(); return true }; if s == #selector(insertNewline(_:)) { let t = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { self.toggleRedirect(); self.act { [unowned self] in try m.redirect(id, t); self.decided(id) } }; return true }; return false }
    layOut(); f.focus()
  }
}
