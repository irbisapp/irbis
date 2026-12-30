import AppKit
import IrbisCore

/// Where a question of an agent split: a trail for each answer, and at its end what really came out. You take one, and it goes on from there.
final class TrailSheet: Pane {
  private struct Leaf { var card: Card, rect: NSRect }
  let id: String; private let manager: Manager
  private var leaves: [Leaf] = [], box = NSRect.zero, words: [(NSAttributedString, NSRect)] = [], pics: [(NSImage, CGFloat, CGFloat)] = [], shots: [(NSImage, NSRect)] = [], tiles: [(NSRect, Bool)] = [], wells: [NSRect] = []
  /// True while the pictures are being taken.
  private(set) var waiting = false
  private var buttons: [Button] = [], faces: [String: CubView] = [:], paws: [CAShapeLayer] = [], loaded: [String: (Date, NSImage)] = [:], at: String?, full = false, every = false, walked = false, lift: CGFloat = 0, room: CGFloat = 0, line: NSRect?, timer: Timer?
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Later") { [weak self] in self?.close() }; private let own = Field("Your own answer", label: "Your own answer"); private var typing = false
  var close: () -> Void = {}, take: (String) -> Void = { _ in }, open: (String) -> Void = { _ in }, answer: (String) -> Void = { _ in }, show: ([String]) -> Void = { _ in }
  init(_ i: String, _ m: Manager) {
    id = i; manager = m; super.init(); fill = T.veil; addSubview(x); addSubview(own); own.isHidden = true; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Answers")
    own.key = { [unowned self] s, _ in switch s { case #selector(insertNewline(_:)): let t = own.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { answer(t) }; return true; case #selector(cancelOperation(_:)): typing = false; build(); window?.makeFirstResponder(self); return true; default: return false } }
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self, self.window?.occlusionState.contains(.visible) == true, self.leaves.contains(where: { $0.card.state == .working }) { self.build() } } }; t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); timer = t
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); if superview == nil { timer?.invalidate() } }
  func about(_ c: Card) -> Bool { c.id == id || c.trail?.root == id }
  func wait(_ on: Bool) { waiting = on; build() }

  /// What Irbis saw itself. "Proven" is only ever said about something it ran.
  static func verdict(_ c: Card) -> (NSColor, String?, String) {
    switch c.state {
    case .queued: return (T.gray, nil, "Waits in line"); case .working: return (T.blue, nil, c.action ?? "Working")
    case .needsMe: return c.trying ? (T.blue, nil, "Trying both answers") : c.ask?.kind == .budget ? (T.orange, "circle-question-mark", "Stopped at its limit") : c.ask?.kind == .question ? (T.yellow, "circle-question-mark", "Asks one more thing") : (T.yellow, "circle-question-mark", "Needs a yes from you")
    case .failed: return (c.failure?.kind == .stopped ? T.gray : T.red, "x", c.failure?.kind == .stopped ? "Stopped" : "Did not finish")
    default: return c.sure == 2 ? (T.green, "check", "Proven") : c.sure == 0 ? (T.red, "x", "Did not pass") : (T.gray, "circle-question-mark", "Could not check") }
  }
  private func picture(_ f: String?) -> NSImage? {
    guard let f, let d = (try? FileManager.default.attributesOfItem(atPath: f))?[.modificationDate] as? Date else { return nil }; if let l = loaded[f], l.0 == d { return l.1 }; guard let i = NSImage(contentsOfFile: f), i.size.width > 0 else { return nil }; loaded[f] = (d, i); return i
  }
  /// The ways worth looking at: the end of every trail. What was settled on the way stays out until you ask for it.
  private func ends(_ up: String) -> [Card] { ends(up, every) }
  private func ends(_ up: String, _ all: Bool) -> [Card] { manager.ways(up).flatMap { w -> [Card] in if up != id, !all, let p = manager.card(up)?.fork?.picked, p != up, p != w.id { return [] }; return w.fork != nil && w.fork?.picked != w.id ? ends(w.id, all) : [w] } }

  func build() {
    guard let root = manager.card(id), root.fork != nil, bounds.width > 0 else { return }; let cards = ends(id); guard !cards.isEmpty else { return }; let shown = manager.face(id)?.id, had = buttons.firstIndex { window?.firstResponder === $0 }
    if at == nil || !cards.contains(where: { $0.id == at }) { at = cards.first { $0.id == shown }?.id ?? cards.max { ($0.over ? $0.sure : -1) < ($1.over ? $1.sure : -1) }.flatMap { best in cards.first { $0.sure == best.sure && $0.over == best.over } }?.id ?? cards[0].id }
    words = []; pics = []; shots = []; tiles = []; wells = []; line = nil; buttons.forEach { $0.removeFromSuperview() }; buttons = []; paws.forEach { $0.removeFromSuperlayer() }; paws = []
    let W = min(bounds.width - 48, 1280), H = min(bounds.height - 72, 860); box = NSRect(x: ((bounds.width - W) / 2).rounded(), y: max(40, ((bounds.height - H) / 2).rounded()), width: W, height: H); let L = box.minX + 24, cubs = manager.store.settings.showsCubs, (lead, q) = Question.short(root.ask?.questions.first?.question ?? cards[0].trail?.question ?? ""), extra = manager.extra(id)
    x.frame = NSRect(x: box.maxX - 42, y: box.minY + 16, width: 26, height: 24); words.append((T.str(q, T.ui(20, medium: true), T.text, line: 26), NSRect(x: L, y: box.minY + 18, width: W - 110, height: 26)))
    lift = lead.isEmpty ? 0 : 20; if lift > 0 { words.append((T.str(lead, T.ui(), T.dim), NSRect(x: L, y: box.minY + 46, width: W - 110, height: 20))) }
    let f = root.fork!, busy = cards.contains { [.queued, .working].contains($0.state) }, say = f.note ?? (f.picked != nil ? "The others stay until you keep or toss." : f.needs != nil ? "One of them needs a yes from you." : busy ? "Irbis is trying both. You can take one at any time." : cards.count == 2 ? "Both are ready. Nothing is in your project until you keep one." : "They are ready. Nothing is in your project until you keep one.")
    words.append((T.str(say + (extra > 0 ? "   \(tokens(extra)) tokens extra" : ""), T.ui(), lift > 0 ? T.quiet : T.dim), NSRect(x: L, y: box.minY + 46 + lift, width: W - 110, height: 20)))
    if full, let c = cards.first(where: { $0.id == at }) { large(c, L, W) } else { map(root, cards, L, W, H, cubs, shown) }; foot(root, cards, L, W, H)
    for (k, v) in faces where full || !cubs || !(k == id || cards.contains { $0.id == k } || cards.contains { $0.trail?.parent == k }) { v.removeFromSuperview(); faces[k] = nil }
    if let had, buttons.indices.contains(had) { window?.makeFirstResponder(buttons[had]) }; walked = true; needsDisplay = true
  }
  private func face(_ c: Card, _ w: CGFloat, _ x: CGFloat, _ y: CGFloat) { let v = faces[c.id] ?? { let v = CubView(w); v.enabled = false; v.setAccessibilityElement(false); addSubview(v); faces[c.id] = v; return v }(); v.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded())); v.cub.show(c.face, c.pose, dot: Self.verdict(c).0, seed: c.id) }

  // ---- the trails ----

  private func map(_ root: Card, _ cards: [Card], _ L: CGFloat, _ W: CGFloat, _ H: CGFloat, _ cubs: Bool, _ shown: String?) {
    let deep = cards.contains { $0.trail?.parent != id }, n = CGFloat(cards.count), gap: CGFloat = 20, one = min(520, ((W - 48 - gap * (n - 1)) / n).rounded(.down)), all = one * n + gap * (n - 1), start = NSPoint(x: box.midX, y: box.minY + 104 + lift), top = start.y + (deep ? 128 : 74), low = box.maxY - 62
    if cubs { face(root, 44, start.x - 22, start.y - 22) }
    room = cards.map { under($0, one - 28).reduce(0) { $0 + $1.1 + 6 } }.max() ?? 0
    for (i, c) in cards.enumerated() { let r = NSRect(x: (box.midX - all / 2 + CGFloat(i) * (one + gap)).rounded(), y: top, width: one, height: low - top); leaves = i == 0 ? [] : leaves; leaves.append(Leaf(card: c, rect: r)); leaf(c, r, cubs, shown == c.id) }
    // An answer that led to a question of its own stands halfway.
    var from: [String: NSPoint] = [id: NSPoint(x: start.x, y: start.y + (cubs ? 30 : 0))]
    for w in manager.ways(id) { let mine = leaves.filter { $0.card.trail?.parent == w.id }; guard !mine.isEmpty else { continue }; let m = NSPoint(x: (mine.first!.rect.minX + mine.last!.rect.maxX) / 2, y: start.y + 58), name = T.str(w.trail?.name ?? "", T.ui(13, medium: true), T.text), ask = T.str(w.fork?.note ?? Question.short(w.ask?.questions.first?.question ?? mine[0].card.trail?.question ?? "").ask, T.ui(12), T.dim), tw = min(mine.last!.rect.maxX - mine.first!.rect.minX - 50, max(T.size(name, 900).width, T.size(ask, 900).width) + 2), bx = m.x - (tw + (cubs ? 42 : 0)) / 2
      if cubs { face(w, 32, bx, m.y - 16) }; words.append((name, NSRect(x: bx + (cubs ? 42 : 0), y: m.y - 20, width: tw, height: 20))); words.append((ask, NSRect(x: bx + (cubs ? 42 : 0), y: m.y, width: tw, height: 18))); walk(from[id]!, NSPoint(x: m.x, y: m.y - 24), w, on: mine.contains { $0.card.id == at }); from[w.id] = NSPoint(x: m.x, y: m.y + 20) }
    for l in leaves { walk(from[l.card.trail?.parent ?? id] ?? from[id]!, NSPoint(x: l.rect.midX, y: l.rect.minY - 8), l.card, on: l.card.id == at) }
  }
  private static let paw: CGPath = { let p = CGMutablePath(); p.addEllipse(in: CGRect(x: -2.7, y: -0.6, width: 5.4, height: 4.4)); for (x, y) in [(-3.5, -1.6), (-1.35, -3.5), (1.35, -3.5), (3.5, -1.6)] { p.addEllipse(in: CGRect(x: x - 1.05, y: y - 1.3, width: 2.1, height: 2.6)) }; return p }()
  /// Prints from one place to the next, left and right in turn. They come one after another the first time, and keep walking while that agent works.
  private func walk(_ a: NSPoint, _ b: NSPoint, _ c: Card, on: Bool) {
    let k = (b.y - a.y) * 0.55, p1 = NSPoint(x: a.x, y: a.y + k), p2 = NSPoint(x: b.x, y: b.y - k), at = { (t: CGFloat) -> NSPoint in let u = 1 - t, w = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t); return NSPoint(x: w.0 * a.x + w.1 * p1.x + w.2 * p2.x + w.3 * b.x, y: w.0 * a.y + w.1 * p1.y + w.2 * p2.y + w.3 * b.y) }
    var far: [CGFloat] = [0], was = a; for i in 1...80 { let p = at(CGFloat(i) / 80); far.append(far.last! + hypot(p.x - was.x, p.y - was.y)); was = p }; let whole = far.last!, n = max(2, Int(whole / 17)), works = [.working, .queued].contains(c.state) || c.trying, t0 = CACurrentMediaTime()
    for i in 0..<n {
      let d = whole * (CGFloat(i) + 0.5) / CGFloat(n), j = max(1, far.firstIndex { $0 >= d } ?? 80), t = (CGFloat(j - 1) + (d - far[j - 1]) / max(0.01, far[j] - far[j - 1])) / 80, p = at(t), q = at(min(1, t + 0.02)), s = at(max(0, t - 0.02)), dir = atan2(q.y - s.y, q.x - s.x), side: CGFloat = i % 2 == 0 ? 4.6 : -4.6
      let l = CAShapeLayer(); l.path = Self.paw; l.fillColor = (on ? T.text : T.quiet).cgColor; l.position = CGPoint(x: p.x - sin(dir) * side, y: p.y + cos(dir) * side); l.setAffineTransform(CGAffineTransform(rotationAngle: dir + .pi / 2)); l.contentsScale = window?.backingScaleFactor ?? 2; l.opacity = on ? 0.95 : 0.5; layer?.addSublayer(l); paws.append(l); guard !T.still else { continue }
      if works { let k = CAKeyframeAnimation(keyPath: "opacity"); k.values = [0.2, 1, 0.2, 0.2]; k.keyTimes = [0, 0.18, 0.55, 1]; k.duration = 2.4; k.repeatCount = .infinity; k.timeOffset = (t0 - Double(i) * 0.16).truncatingRemainder(dividingBy: 2.4); k.beginTime = t0; k.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24); l.add(k, forKey: "walk") }
      else if !walked { let k = CABasicAnimation(keyPath: "opacity"); k.fromValue = 0; k.duration = 0.16; k.beginTime = t0 + Double(i) * 0.045; k.fillMode = .backwards; l.add(k, forKey: "come") }
    }
  }

  // ---- what came out ----

  /// What stands below the picture: what Irbis ran, what the agent says, how much it changed.
  private func under(_ c: Card, _ w: CGFloat) -> [(NSAttributedString, CGFloat, NSImage?)] {
    var under: [(NSAttributedString, CGFloat, NSImage?)] = []
    if let p = c.proof, let a = p.after { under.append((T.str("\(p.command)  Exit \(p.before?.exitCode ?? 1) → \(a.exitCode)", T.mono(12), T.dim), 18, T.icon(p.state == .fixed ? "check" : "x", p.state == .fixed ? T.green : T.red, 14))) }
    if [.passed, .failed].contains(c.checks.status), let k = c.checks.command, k != c.proof?.command { let ok = c.checks.status == .passed; under.append((T.str(k, T.mono(12), T.dim), 18, T.icon(ok ? "check" : "x", ok ? T.green : T.red, 14))) }
    let said = c.state == .failed ? c.failure?.message : c.state == .needsMe ? c.ask.map { $0.command.isEmpty ? $0.questions.first?.question ?? $0.reason ?? "" : $0.command } : c.state == .done ? c.summary : c.trail?.detail; if let said, !said.isEmpty { let s = T.str(said, T.ui(12), c.state == .needsMe ? T.yellow : T.text, line: 17, wrap: true); under.append((s, min(51, T.size(s, w).height), nil)) }
    let far = c.state == .done || c.ask?.kind == .budget, used = c.usage?.total ?? 0, cost = used > 0 ? "\(tokens(used)) tokens" : ""
    if far { let m = NSMutableAttributedString(attributedString: T.str("+\(c.added)", T.mono(11), T.green, line: 16)); m.append(T.str(" −\(c.gone)", T.mono(11), T.red, line: 16)); m.append(T.str("   \(c.files.count == 1 ? "1 file" : "\(c.files.count) files")" + (cost.isEmpty ? "" : "   " + cost), T.ui(11), T.dim, line: 16)); under.append((m, 16, nil)) } else if used > 0 { under.append((T.str(cost, T.ui(11), T.dim, line: 16), 16, nil)) }
    return under
  }
  private func leaf(_ c: Card, _ r: NSRect, _ cubs: Bool, _ followed: Bool) {
    let on = c.id == at, X = r.minX + 14, w = r.width - 28, v = Self.verdict(c), nest: CGFloat = cubs ? 42 : 0; var y = r.minY + 14; tiles.append((r, on)); if cubs { face(c, 32, X, y) }
    func put(_ s: NSAttributedString, _ h: CGFloat, x: CGFloat = 0, max: CGFloat = 1e4) { let t = min(max, h == 0 ? T.size(s, w - x).height : h); words.append((s, NSRect(x: X + x, y: y, width: w - x, height: t))); y += t }
    put(T.str(c.trail?.name ?? "", T.ui(14, medium: true), T.text), 18, x: nest); var vx = nest; if let i = v.1.flatMap({ T.icon($0, v.0, 14) }) { pics.append((i, X + nest, y + 2)); vx += 20 } else { if cubs { vx = nest } }; put(T.str(followed ? v.2 + ", you follow this one" : v.2, T.ui(12), v.1 == nil ? T.dim : v.0), 18, x: vx); y += 12
    // From below: what you can do, what the agent says, and what Irbis ran.
    let end = r.maxY - 12 - 28 - 10, under = self.under(c, w)
    let need = under.reduce(0) { $0 + $1.1 + 6 }, high = end - max(need, room) - y - 8
    if high > 60 {
      let well = NSRect(x: X, y: y, width: w, height: high); wells.append(well); if let i = picture(c.picture) { shots.append((i, well)) }
      else { rows(c, well) }
      y += high + 8
    }
    for (s, h, i) in under { if let i { pics.append((i, X, y + 2)) }; put(s, h, x: i == nil ? 0 : 20); y += 6 }
    let yes = c.state == .needsMe && c.ask?.kind != .question && c.ask?.rests != true, stuck = c.state == .failed && !followed || c.ask?.kind == .budget
    var l = [yes ? Button("Answer it", on ? .main : .plain) { [unowned self] in open(c.id) } : followed ? Button("Go on with this", on ? .main : .plain) { [unowned self] in open(c.id) } : Button("Take this one", on ? .main : .plain) { [unowned self] in take(c.id) }]; if stuck, c.ask?.kind != .budget { l.append(Button("Continue it") { [unowned self] in manager.go(c.id) }) } else if !yes, !followed { l.append(Button("Look closer") { [unowned self] in open(c.id) }) }
    var bx = X; for (n, b) in l.enumerated() { let s = b.wanted; if n > 0, bx + s.width > X + w { break }; b.frame = NSRect(x: bx, y: r.maxY - 12 - 28, width: min(s.width, w), height: 28); b.enabled = !waiting; b.setAccessibilityLabel("\(b.title), \(c.trail?.name ?? ""). \(v.2)"); addSubview(b); buttons.append(b); bx += s.width + 4 }
  }
  /// Without a picture: the lines that changed, or the last steps while it is still at work. Always the real ones.
  private func rows(_ c: Card, _ r: NSRect) {
    let n = max(1, Int((r.height - 20) / 18)); var l: [(String, NSColor)] = []
    if c.state == .done || c.ask?.kind == .budget && !c.files.isEmpty { l = changed(c, n) } else { l = manager.store.readLog(c.id, max: 20_000).filter { [.tool, .text, .info].contains($0.kind) }.suffix(n).map { ($0.text.components(separatedBy: "\n")[0], $0.kind == .text ? T.text : T.dim) } }
    for (i, (t, col)) in l.enumerated() { words.append((T.str(String(t.prefix(200)), T.mono(11), col, line: 18), NSRect(x: r.minX + 12, y: r.minY + 10 + CGFloat(i) * 18, width: r.width - 24, height: 18))) }
  }
  private var diffs: [String: (Double, [(String, NSColor)])] = [:]
  private func changed(_ c: Card, _ n: Int) -> [(String, NSColor)] {
    if let d = diffs[c.id], d.0 == c.doneAt ?? 0 { return Array(d.1.prefix(n)) }; var out: [(String, NSColor)] = []
    if let h = FileHandle(forReadingAtPath: manager.store.folder(c.id) + "/change.diff") { defer { try? h.close() }
      for x in String(decoding: (try? h.read(upToCount: 60_000)) ?? Data(), as: UTF8.self).components(separatedBy: "\n") where out.count < 80 { if x.hasPrefix("+++ b/") { out.append((String(x.dropFirst(6)), T.text)) } else if x.hasPrefix("+"), !x.hasPrefix("+++") { out.append((x, T.green)) } else if x.hasPrefix("-"), !x.hasPrefix("---") { out.append((x, T.red)) } } }
    diffs[c.id] = (c.doneAt ?? 0, out); return Array(out.prefix(n))
  }
  /// One of them over the whole sheet, to see details.
  private func large(_ c: Card, _ L: CGFloat, _ W: CGFloat) {
    let v = Self.verdict(c), r = NSRect(x: L, y: box.minY + 116 + lift, width: W - 48, height: box.maxY - 62 - box.minY - 116 - lift); if let i = v.1.flatMap({ T.icon($0, v.0, 14) }) { pics.append((i, L, box.minY + 87 + lift)) }
    let s = NSMutableAttributedString(attributedString: T.str(c.trail?.name ?? "", T.ui(14, medium: true), T.text)); s.append(T.str("   \(v.2)", T.ui(), v.0)); words.append((s, NSRect(x: L + (v.1 == nil ? 0 : 22), y: box.minY + 84 + lift, width: W - 80, height: 20))); wells.append(r); if let i = picture(c.picture) { shots.append((i, r)) } else { words.append((T.str(c.checks.output ?? c.summary ?? "", T.mono(12), T.dim, line: 18, wrap: true), r.insetBy(dx: 14, dy: 12))) }
  }
  private func foot(_ root: Card, _ cards: [Card], _ L: CGFloat, _ W: CGFloat, _ H: CGFloat) {
    let y = box.maxY - 42; own.isHidden = !typing; if typing { let r = NSRect(x: L, y: y - 4, width: W - 48, height: 32); line = r; own.frame = NSRect(x: r.minX + 12, y: r.minY + 8, width: r.width - 24, height: 18); return }
    var right = box.maxX - 24; let one = root.ask?.questions.count == 1
    func add(_ b: Button) { let s = b.wanted; b.frame = NSRect(x: right - s.width, y: y - 2, width: s.width, height: 28); b.enabled = !waiting; addSubview(b); buttons.append(b); right -= s.width + 4 }
    if !full {
      let blind = cards.filter { $0.state == .done && $0.picture == nil }; if !blind.isEmpty, let k = blind.lazy.compactMap({ self.manager.canTry($0) }).first { let b = Button(blind.count == 1 ? "Show its page" : "Show their pages") { [unowned self] in show(blind.map(\.id)) }; b.toolTip = "Runs \(k) in \(blind.count == 1 ? "its copy" : "each copy"). For the next questions of this project Irbis then does it by itself."; add(b) }
      let whole = ends(id, true).count; if every || whole > cards.count { add(Button(every ? "Show fewer" : "Show all \(whole)") { [unowned self] in every.toggle(); build() }) }
      if root.ask != nil { add(Button("Your own answer") { [unowned self] in write() }); if one { for o in manager.untried(id).prefix(2).reversed() { let b = Button(o) { [unowned self] in answer(o) }; b.toolTip = "Not tried yet. The agent goes on with this answer."; add(b) } } }
    }
    let t = T.str(full ? "←  →  the others     space  back" : "←  →  look     return  take it     space  full size" + (root.ask != nil ? "     T  your own answer" : "") + "     esc  later", T.ui(12), T.quiet); if L + T.size(t, 2000).width < right { words.append((t, NSRect(x: L, y: y + 2, width: right - L, height: 18))) }
  }
  private func write() { if manager.card(id)?.ask?.questions.count != 1 { return open(id) }; typing = true; build(); own.stringValue = ""; own.focus() }

  // ---- using it ----

  override func setFrameSize(_ n: NSSize) { let o = frame.size; super.setFrameSize(n); if n != o { build() } }
  override var acceptsFirstResponder: Bool { true }
  private func move(_ d: Int) { let l = ends(id); guard let i = l.firstIndex(where: { $0.id == at }) else { return }; at = l[(i + d + l.count) % l.count].id; build(); if let c = l.first(where: { $0.id == at }) { NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(c.trail?.name ?? ""). \(Self.verdict(c).2)", .priority: NSAccessibilityPriorityLevel.high.rawValue]) } }
  override func keyDown(with e: NSEvent) {
    guard !waiting else { return }; switch e.keyCode { case 53: if full { full = false; build() } else { close() }; case 123, 126: move(-1); case 124, 125: move(1); case 49: full.toggle(); build(); case 36, 76: if let a = at { a == manager.face(id)?.id ? open(a) : take(a) }
    default: if e.charactersIgnoringModifiers?.lowercased() == "t", manager.card(id)?.ask != nil, !e.modifierFlags.contains(.command) { full = false; write() } else { super.keyDown(with: e) } }
  }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }
  override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if !box.contains(p) { return close() }; if full { full = false; return build() }; guard let l = leaves.first(where: { $0.rect.contains(p) }) else { return }; if at == l.card.id, e.clickCount == 2 || wells.contains(where: { $0.contains(p) && l.rect.contains($0) }) { full = true }; at = l.card.id; build() }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); if window != nil { build() } }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(14); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke()
    for (r, on) in full ? [] : tiles { T.white(on ? 0.075 : 0.035).setFill(); r.round(10).fill() }; for r in wells { T.sunk.setFill(); r.round(6).fill() }
    for (i, r) in shots { NSGraphicsContext.saveGraphicsState(); r.round(6).addClip(); let s = i.size, k = full ? min(r.width / s.width, r.height / s.height) : r.width / s.width, w = s.width * k, h = s.height * k, y = full || h < r.height ? r.midY - h / 2 : r.minY; i.draw(in: NSRect(x: r.midX - w / 2, y: y, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]); NSGraphicsContext.restoreGraphicsState() }
    for (r, on) in full ? [] : tiles where on { Head.mark(r) }; if let l = line { T.white(0.07).setFill(); l.round(8).fill() }; for (i, a, b) in pics { i.at(a, b) }; for (s, r) in words { T.draw(s, r) }
  }
  override func accessibilityChildren() -> [Any]? { words.map { (s, r) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews.filter { !$0.isHidden } }
  var state: [String: Any] { ["words": words.map(\.0.string), "at": at.flatMap { manager.card($0)?.trail?.name } ?? "", "full": full, "shots": shots.count, "paws": paws.count, "buttons": buttons.compactMap { $0.accessibilityLabel() }, "typing": typing] }
}
extension Shell {
  /// Opens the answers of this agent, wherever in its tree it stands.
  func trails(_ id: String) {
    guard trailing == nil, let r = manager.root(id), r.fork != nil else { return }; closePalette(); closePoint(); let v = TrailSheet(r.id, manager); v.frame = bounds; v.autoresizingMask = [.width, .height]; trailing = v; v.close = { [unowned self] in closeTrails() }
    v.open = { [unowned self] in closeTrails(); open(.agent($0), plain: true) }; v.take = { [unowned self] in took($0) }
    v.answer = { [unowned self] t in guard let c = manager.card(r.id), let a = c.ask, let q = a.questions.first else { return }; closeTrails(); manager.answer(r.id, a.id, [q.question: t], again: true); if let n = manager.face(r.id) { open(.agent(n.id)) } }
    v.show = { [unowned self, weak v] l in v?.wait(true); Task { do { try await manager.portrayAll(l) } catch { say("\(error)", bad: true) }; v?.wait(false) } }; addSubview(v); v.build(); v.appear(); window?.makeFirstResponder(v)
  }
  private func took(_ id: String) { closeTrails(); let n = manager.card(id)?.trail?.name ?? ""; manager.pick(id); if let c = manager.face(id) { open(.agent(c.id)) }; say("“\(n)” it is. You can change your mind until you keep or toss.") }
  func closeTrails() { guard let v = trailing else { return }; trailing = nil; v.removeFromSuperview(); focusTerm() }
}
