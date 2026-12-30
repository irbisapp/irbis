import AppKit
import IrbisCore

/// Commits what you tick, and pushes it or opens a pull request when you say so. Every line says what will happen before you press.
final class ShipSheet: Pane {
  private final class List: Rows {
    var files: [Ship.File] = [], on: Set<String> = [], fixed = false, flip: (String) -> Void = { _ in }; override init() { super.init(); rowH = 28; clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    override var keys: Bool { !fixed && !files.isEmpty }; override func can(_ i: Int) -> Bool { !fixed }
    static func note(_ f: Ship.File) -> String { switch f.flag { case .secret: return "may hold secrets"; case .large(let mb): return "\(mb) MB"; case .generated: return "made by a tool"; case nil: return f.partly ? "with what is not staged" : "" } }
    override func label(_ i: Int) -> String { let f = files[i]; return [f.path, Self.note(f), fixed ? "" : on.contains(f.path) ? "ticked" : "not ticked"].filter { !$0.isEmpty }.joined(separator: ", ") }
    override func open(_ i: Int) { flip(files[i].path) }
    override func keyDown(with e: NSEvent) { if e.keyCode == 49, files.indices.contains(cursor) { open(cursor) } else { super.keyDown(with: e) } }
    override func drawRow(_ i: Int, _ r: NSRect) {
      let f = files[i], yes = on.contains(f.path); var x: CGFloat = 14
      if !fixed { let b = NSRect(x: x, y: r.minY + 6, width: 16, height: 16); if yes { T.text.setFill(); b.round(4).fill(); T.icon("check", T.paper, 12)?.at(b.minX + 2, b.minY + 2) } else { T.white(0.3).setStroke(); let p = b.insetBy(dx: 0.75, dy: 0.75).round(4); p.lineWidth = 1.5; p.stroke() }; x += 26 }
      let l = FileRow.letter(f.code), n = (f.path as NSString).lastPathComponent, dir = (f.path as NSString).deletingLastPathComponent; T.icon(FileIcon.name(n), yes || fixed ? T.text : T.gray)?.at(x, r.minY + 6); x += 24; var end = r.maxX - 16; let s = T.str(l, T.mono(12), l == "A" ? T.green : l == "D" ? T.red : T.yellow); T.draw(s, NSRect(x: end - 8, y: r.minY + 4, width: 12, height: 20)); end -= 20
      let why = Self.note(f); if !why.isEmpty { let t = T.str(why, T.ui(12), f.flag == nil ? T.quiet : T.orange), w = t.size().width.rounded(.up) + 1; T.draw(t, NSRect(x: end - w, y: r.minY + 4, width: w, height: 20)); end -= w + 12 }
      let t = T.str(n, T.ui(), yes || fixed ? T.text : T.dim), w = min(t.size().width.rounded(.up) + 1, end - x); T.draw(t, NSRect(x: x, y: r.minY + 4, width: w, height: 20)); if !dir.isEmpty, end - x - w > 40 { T.draw(T.str(dir, T.ui(12), T.quiet), NSRect(x: x + w + 8, y: r.minY + 4, width: end - x - w - 8, height: 20)) }
    }
  }
  /// The change of a finished agent, that goes out without your folder. `main` is false when it needs your commits under it.
  struct Parcel { var card: String, patch: Data, on: String, main: Bool, dir: String, home: String, files: [FileChange], onto: Onto? = nil }
  private let place_: Ship.Place, parcel: Parcel?, trip: Trip, list = List(), title = Field("What changed?", label: "Title"), body = Area("More about it, if there is more to say", label: "Description"), branch = Field("Name of the new branch", label: "New branch")
  private lazy var all = Button("All", .ghost) { [weak self] in self?.flipAll() }; private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close") { [weak self] in self?.close() }; private lazy var no = Button("Cancel") { [weak self] in self?.close() }; private lazy var yes = Button("Commit", .main) { [weak self] in self?.go() }
  private var goal: Ship.Goal, pick: Pick!, draft: Switch!, into: Ship.Into?, asked = false, asking = false, named = false, wants = false, step: String?, bad: (words: String, log: String, tone: NSColor)?, sure = false, over: (words: String, link: String)?
  var close: () -> Void = {}, say: (String, Bool) -> Void = { _, _ in }, visit: (String) -> Void = { _ in }, done: (Trip.Done, Ship.Goal, Set<String>) -> Void = { _, _, _ in }
  init(_ p: Ship.Place, parcel q: Parcel?, ticked: Set<String>, words: (title: String, body: String), goal g: Ship.Goal) {
    place_ = p; parcel = q; trip = Trip(p); goal = q?.onto != nil ? .push : q != nil ? .pull : p.remote == nil ? .commit : p.files.isEmpty && g == .commit ? .push : g; super.init(); fill = T.veil
    list.files = q.map { $0.files.map { .init(path: $0.path, code: $0.status == .added ? "A " : $0.status == .deleted ? "D " : "M ") } } ?? p.files; list.fixed = q != nil; list.on = q == nil ? ticked : Set(list.files.map(\.path)); list.count = list.files.count; list.flip = { [weak self] f in guard let self, step == nil else { return }; if list.on.remove(f) == nil { list.on.insert(f) }; list.needsDisplay = true; touched() }
    title.stringValue = words.title; body.text = words.body
    pick = Pick(p.files.isEmpty ? "What to do" : "After the commit", goal.rawValue, { [weak self] in self?.goals ?? [] }) { [weak self] v in guard let self, let g = Ship.Goal(rawValue: v) else { return }; goal = g; pick.title = v; touched(); ask() }; draft = Switch("As a draft", false) { [weak self] v in self?.wants = v }
    [list, title, body, branch, all, x, no, yes, pick, draft].forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(heading)
    title.typed = { [weak self] in self?.touched() }; body.typed = { [weak self] in self?.touched() }; branch.typed = { [weak self] in self?.named = true; self?.touched() }
    let keys = { [weak self] (s: Selector, next: (() -> Void)?) -> Bool in guard let self else { return false }; switch s { case #selector(cancelOperation(_:)): close(); return true; case #selector(insertTab(_:)) where next != nil: next!(); return true; default: return false } }
    title.key = { [weak self] s, _ in if s == #selector(NSResponder.insertNewline(_:)) { self?.body.focus(); return true }; return keys(s) { self?.body.focus() } }; branch.key = { s, _ in s == #selector(NSResponder.insertNewline(_:)) || keys(s, nil) }
    body.key = { [weak self] s, _ in if s == #selector(NSResponder.insertBacktab(_:)) { self?.title.focus(); return true }; return keys(s) { guard let self else { return }; if self.newBranch { self.branch.focus() } else { self.window?.makeFirstResponder(self.yes) } } }; list.leave = { [weak self] in self?.close() }; touched()
  }
  required init?(coder: NSCoder) { fatalError() }
  func begin() { focus(); ask() }; func focus() { if title.stringValue.isEmpty { title.focus() } else { body.focus() } }
  private var heading: String { parcel != nil ? "Pull request" : "Commit" }; private var goals: [String] { place_.files.isEmpty ? [Ship.Goal.push, .pull].map(\.rawValue) : Ship.Goal.allCases.map(\.rawValue) }
  /// Something to commit, or commits that are here already.
  private var commits: Bool { trip.commit == nil && (parcel != nil || !list.on.isEmpty) }; private var newBranch: Bool { parcel?.onto == nil && trip.branch == nil && (parcel != nil || place_.needsBranch(goal)) }
  private func ask() {
    guard goal == .pull, !asked, !asking else { return }; asking = true; touched(); let p = place_, b = parcel == nil && !p.onMain ? p.target : nil
    DispatchQueue.global(qos: .userInitiated).async { let i = Ship.ask(p, branch: b); DispatchQueue.main.async { [weak self] in guard let self else { return }; asked = true; asking = false; into = i; if let o = open, place_.files.isEmpty, place_.ahead == 0 { seen("Pull request #\(o.number) is open for this branch", o.link) }; touched() } }
  }
  private func flipAll() { guard step == nil else { return }; let l = list.files.filter { $0.flag == nil }.map(\.path); if l.allSatisfy(list.on.contains) { list.on = [] } else { list.on.formUnion(l) }; list.needsDisplay = true; touched() }

  // ---- what will happen ----

  private var open: Ship.Into.Pull? { parcel == nil && !place_.onMain ? into?.open : nil }
  private func commitsWord(_ n: Int) -> String { n == 1 ? "1 earlier commit goes along." : "\(n) earlier commits go along." }
  /// Where the push goes: to the branch made a moment ago, or the one you are on.
  private var there: String { trip.branch.flatMap { $0 == place_.branch || $0.isEmpty ? nil : $0 } ?? place_.target }
  private var whither: String {
    if let o = parcel?.onto { return "Adds a commit to \(o.branch), the branch of pull request #\(o.number). Your folder, branch and staged files stay as they are." }
    let p = place_; guard let r = p.remote, goal != .commit else { let b = p.branch.map { "The commit goes on \($0)" } ?? "No branch is checked out, so the commit belongs to none"; return p.remote == nil ? b + ". This project has no server, so it stays on this Mac." : b + (p.branch == nil ? "." : ", only on this Mac.") }
    if goal == .push { return "Goes to \(newBranch ? "the new branch \(branch.stringValue)" : there) on \(r.shown)." + (p.ahead > 0 && trip.commit == nil ? " " + commitsWord(p.ahead) : "") }
    if asking { return "Asking GitHub where it goes." }; if let o = open { return "Pull request #\(o.number) is open for this branch. The push adds to it." }
    let to = into.map { "\($0.main) of \($0.repo)" } ?? "\(p.main ?? "main") of \(p.other?.path ?? r.path ?? r.name)"; var s = "\(newBranch ? "Pushes the new branch \(branch.stringValue)" : "Pushes \(there)") to \(r.shown) and asks to merge it into \(to)."
    if into == nil { s += " Your browser opens to finish it there." }; let n = parcel.map { $0.main ? 0 : p.over } ?? p.over; if n > 0, trip.commit == nil { s += " " + commitsWord(n) }; if let q = parcel { s += q.main ? " Your folder, branch and staged files stay as they are." : " It builds on your branch, and your folder stays as it is." }; return s
  }
  private var act: String { if let o = parcel?.onto { return sure ? "Really push?" : "Push to #\(o.number)" }; if sure { return goal == .commit ? "Really commit?" : "Really push?" }; switch goal { case .commit: return "Commit"; case .push: return commits ? "Commit and push" : "Push"; case .pull: return open != nil ? commits ? "Commit and push" : "Push" : "Open pull request" } }
  /// Nothing is left to do but to look at it.
  private func seen(_ w: String, _ l: String) { over = (w, l); bad = nil; NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: w, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
  private func touched() {
    if over != nil { yes.title = "See it"; yes.enabled = true; no.title = "Done"; return lay() }
    if !named { branch.stringValue = Ship.name(title.stringValue, taken: place_.taken) }; sure = false; if step == nil, bad?.tone == T.orange { bad = nil }; let some = commits || trip.commit != nil || place_.ahead > 0 || goal == .pull && place_.over > 0
    yes.title = step.map { $0 + "…" } ?? act; yes.enabled = step == nil && !asking && some && place_.busy == nil && !title.stringValue.trimmingCharacters(in: .whitespaces).isEmpty && (!newBranch || !branch.stringValue.isEmpty); no.title = step != nil || trip.commit != nil ? "Close" : "Cancel"
    let free = step == nil && trip.commit == nil; title.isEditable = step == nil; body.enabled = step == nil; branch.isEditable = free; pick.enabled = step == nil; draft.enabled = step == nil; all.enabled = free; list.fixed = parcel != nil || !free; lay()
  }

  // ---- doing it ----

  private func go() {
    if let o = over { return visit(o.link) }; guard yes.enabled else { return }; let p = place_, files = list.files.filter { list.on.contains($0.path) }, checked = sure, t = trip, g = goal, ship = commits, on = list.on
    let plan = Trip.Plan(files: parcel == nil ? files.map(\.path) : [], title: title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), body: body.text.trimmingCharacters(in: .whitespacesAndNewlines), goal: g, branch: newBranch ? branch.stringValue.trimmingCharacters(in: .whitespaces) : t.branch != nil && t.branch != p.branch ? t.branch : nil, draft: wants && draftable, into: into, patch: parcel.map { ($0.patch, $0.on, $0.dir, $0.home) }, onto: parcel?.onto), new = newBranch, patch = parcel?.patch
    bad = nil; step = "Looking"; touched(); window?.makeFirstResponder(self)
    let tell = { [weak self] (s: String) in DispatchQueue.main.async { self?.step = s; self?.touched() } }, stop = { [weak self] (w: String, l: String, c: NSColor, s: Bool) in DispatchQueue.main.async { guard let self else { return }; self.step = nil; self.touched(); self.bad = (w, l, c); self.sure = s; self.yes.title = self.act; self.lay(); if self.superview == nil { self.say(w, true) } else { NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [.announcement: w, .priority: NSAccessibilityPriorityLevel.high.rawValue]) } } }
    DispatchQueue.global(qos: .userInitiated).async {
      if new { let b = plan.branch ?? ""; if !Ship.fine(b) { return stop("\(b) cannot be the name of a branch.", "", T.red, false) }; if p.taken.contains(b) { return stop("There is a branch called \(b) already.", "", T.red, false) } }
      if !checked, ship { let k = patch.map(Ship.keys(patch:)) ?? Ship.keys(p.root, files), e = patch == nil ? files.filter { $0.flag == .secret }.map(\.path) : []; if k.isEmpty, !e.isEmpty { return stop("\(e.prefix(3).joined(separator: ", "))\(e.count > 3 ? " and more" : "") may hold secrets. Whoever can read the repository can read them.", "", T.orange, true) }; if !k.isEmpty { return stop((k.count == 1 ? "\(k[0]) looks like a key or a password." : "\(k.count) lines look like keys or passwords: \(k.prefix(3).joined(separator: "; "))\(k.count > 3 ? " and more" : "").") + " Whoever can read the repository can use it.", "", T.orange, true) } }
      do { let d = try t.go(plan, say: tell); DispatchQueue.main.async { [self] in step = nil; ended(d, g, on) } } catch let e as Ship.Stuck { stop((t.pushed || t.commit == nil ? "" : "The commit is made. ") + e.words, e.log, T.red, false) } catch { stop("\(error)", "", T.red, false) }
    }
  }
  private func ended(_ d: Trip.Done, _ g: Ship.Goal, _ on: Set<String>) {
    done(d, g, on); let server = place_.remote?.shown ?? "", n = d.number.map { "Pull request #\($0)" } ?? "The pull request"
    if let l = d.pull { let w = open != nil || parcel?.onto != nil ? "\(n) has your commit" : "\(n) is open"; if superview == nil { say(w, false) } else { seen(w, l); touched() }; return }
    if g == .pull { if let u = d.page { visit(u); say("Pushed. Finish the pull request in your browser.", false) } else { say("Pushed to \(server). Open the pull request there.", false) } } else if g == .push { say(d.commit == nil ? "Pushed to \(server)" : "Committed and pushed to \(server)", false) } else { say("Committed \(on.count == 1 ? "1 file" : "\(on.count) files") as \((d.commit ?? "").prefix(7))", false) }; if superview != nil { close() }
  }
  private var draftable: Bool { goal == .pull && into != nil && open == nil }

  // ---- how it looks ----

  private var box = NSRect.zero, titleBox = NSRect.zero, bodyBox = NSRect.zero, branchBox = NSRect.zero, words: [(NSAttributedString, NSRect)] = [], rules: [CGFloat] = []
  private func lay() {
    guard bounds.width > 0 else { return }; let w = min(640, bounds.width - 48), room = bounds.height - 88, L: CGFloat = 20, W = w - 40; words = []; rules = []
    let small = { (s: String, c: NSColor) in T.str(s, T.ui(12), c, line: 18, wrap: true) }, mine = over == nil; [list, title, body, branch, all, pick, draft].forEach { $0.isHidden = !mine }
    if let o = over {
      let h: CGFloat = 132; box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: 72, width: w, height: h); words = [(T.str(o.words, T.ui(15, medium: true), T.text), NSRect(x: L + 26, y: 18, width: W - 60, height: 22)), (small(o.link.replacingOccurrences(of: "https://", with: ""), T.dim), NSRect(x: L + 26, y: 46, width: W - 26, height: 18))]
      foot(h); x.frame = NSRect(x: box.maxX - 40, y: box.minY + 14, width: 26, height: 24); needsDisplay = true; return
    }
    let say = place_.busy ?? whither, how = T.size(small(say, T.dim), W).height, note = bad.map { T.size(small($0.words, $0.tone), W).height } ?? 0; var log = bad.map { b in b.log.isEmpty ? 0 : min(9, T.size(T.str(b.log, T.mono(11), T.dim, line: 16, wrap: true, chars: true), W - 20).height / 16) * 16 + 16 } ?? 0
    // The list and the description give way when the window is low.
    var rows = [parcel == nil ? pick : nil, newBranch ? branch : nil, draftable ? draft : nil].compactMap { $0 as NSView? }, total = list.files.count; let need = { 52 + 34 + 14 + 32 + 8 + 8 + CGFloat(rows.count) * 38 + 8 + how + (note > 0 ? note + 10 : 0) + (log > 0 ? log + 8 : 0) + 18 + 52 as CGFloat }
    // What a hook wrote needs room. Then the list waits, the text is cut to its last lines, and the draft switch goes.
    let tight = log > 0 && need() + 48 + 56 > room; if tight { total = 0; log = min(log, max(64, log - max(0, need() + 48 - room))); log = ((log - 16) / 16).rounded(.down) * 16 + 16; if need() + 48 > room { rows.removeAll { $0 === draft } } }
    let rest = need(), n = CGFloat(max(1, total))
    let write = min(130, max(48, room - rest - min(n, 3) * 28)), listed = tight ? 0 : min(n * 28, max(56, min(7 * 28, room - rest - write))), h = min(room, rest + write + listed); box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: max(48, min(72, (bounds.height - h) / 2)).rounded(), width: w, height: h)
    let at = { (r: NSRect) in r.offsetBy(dx: self.box.minX, dy: self.box.minY) }; words.append((T.str(heading, T.ui(15, medium: true), T.text), NSRect(x: L, y: 15, width: W - 40, height: 22))); x.frame = at(NSRect(x: w - 40, y: 14, width: 26, height: 24)); rules = [51]
    let on = list.on.count, every = list.files.count, count = every == 0 ? "Everything here is committed" : parcel != nil ? every == 1 ? "1 file" : "\(every) files" : "\(on) of \(every) file\(every == 1 ? "" : "s")"; words.append((T.str(count, T.ui(12), T.dim), NSRect(x: L, y: 60, width: 260, height: 20)))
    all.isHidden = parcel != nil || total < 2; let tick = list.files.filter { $0.flag == nil }.map(\.path); all.title = !tick.isEmpty && tick.allSatisfy(list.on.contains) ? "None" : "All"; all.frame = at(NSRect(x: w - 14 - all.wanted.width, y: 58, width: all.wanted.width, height: 24)); var y: CGFloat = 86; list.isHidden = total == 0; list.frame = at(NSRect(x: 6, y: y, width: w - 12, height: total == 0 ? 0 : listed)); y += (total == 0 ? 0 : listed) + 14
    titleBox = NSRect(x: L, y: y, width: W, height: 32); title.frame = at(NSRect(x: L + 10, y: y + 7, width: W - 20, height: 18)); y += 40; bodyBox = NSRect(x: L, y: y, width: W, height: write); body.frame = at(NSRect(x: L + 12, y: y + 7, width: W - 24, height: write - 14)); y += write + 8; branch.isHidden = true; draft.isHidden = true; pick.isHidden = true
    for v in rows { v.isHidden = false; let name = v === pick ? pick.accessibilityLabel() ?? "" : v === branch ? "New branch" : "As a draft"; words.append((T.str(name, T.ui(), T.text), NSRect(x: L, y: y + 9, width: 200, height: 20))); if v === branch { branchBox = NSRect(x: w - L - 280, y: y + 5, width: 280, height: 28); branch.frame = at(NSRect(x: branchBox.minX + 10, y: y + 10, width: 260, height: 18)) } else { let s = (v as! Button).wanted; v.frame = at(NSRect(x: w - L - s.width, y: y + 5 + (28 - s.height) / 2, width: s.width, height: s.height)) }; y += 38 }
    y += 8; words.append((small(say, place_.busy == nil ? T.dim : T.orange), NSRect(x: L, y: y, width: W, height: how))); y += how; if let b = bad { y += 10; words.append((small(b.words, b.tone), NSRect(x: L, y: y, width: W, height: note))); y += note; if log > 0 { y += 8; logBox = NSRect(x: L, y: y, width: W, height: log); var l = b.log.components(separatedBy: "\n"); let cut = { T.str(l.joined(separator: "\n"), T.mono(11), T.dim, line: 16, wrap: true, chars: true) }; while l.count > 1, T.size(cut(), W - 20).height > log - 16 { l.removeFirst() }; words.append((cut(), logBox.insetBy(dx: 10, dy: 8))) } else { logBox = .zero } } else { logBox = .zero }
    foot(h); needsDisplay = true
  }
  private var logBox = NSRect.zero
  private func foot(_ h: CGFloat) { rules.append(h - 52); let a = yes.wanted, b = no.wanted; yes.frame = NSRect(x: box.maxX - 12 - a.width, y: box.minY + h - 40, width: a.width, height: 28); no.frame = NSRect(x: yes.frame.minX - 6 - b.width, y: yes.frame.minY, width: b.width, height: 28) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); lay() }
  override func draw(_ d: NSRect) {
    let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke(); T.border.setFill(); for y in rules { NSRect(x: box.minX + 1, y: box.minY + y, width: box.width - 2, height: 1).fill() }
    if over == nil { for r in [titleBox, bodyBox] + (branch.isHidden ? [] : [branchBox]) + (logBox == .zero ? [] : [logBox]) { let r = r.offsetBy(dx: box.minX, dy: box.minY); T.white(0.06).setFill(); r.round(6).fill(); T.border.setStroke(); r.insetBy(dx: 0.5, dy: 0.5).round(6).stroke() } } else { T.icon("git-pull-request", T.green)?.at(box.minX + 20, box.minY + 21) }
    for (s, r) in words { T.draw(s, r.offsetBy(dx: box.minX, dy: box.minY)) }
  }
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else if e.keyCode != 36 { super.keyDown(with: e) } }
  override func performKeyEquivalent(with e: NSEvent) -> Bool { if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command { go(); return true }; return super.performKeyEquivalent(with: e) }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) {}; override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func accessibilityChildren() -> [Any]? { words.map { (s, r) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); let r = r.offsetBy(dx: box.minX, dy: box.minY); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews.filter { !$0.isHidden } }
  /// The driver reads these, and ticks a file with the last one.
  var state: [String: Any] { ["files": list.files.map { (list.on.contains($0.path) ? "+" : "-") + $0.path }, "title": title.stringValue, "body": body.text, "branch": branch.isHidden ? "" : branch.stringValue, "words": words.map(\.0.string), "act": yes.title, "ready": yes.enabled, "goal": goal.rawValue, "busy": step != nil || asking] }
  func tick(_ f: String) { list.flip(f) }
}
extension Shell {
  /// Your changed files, the ones of a kept card, or the change of a finished agent by itself.
  func ship(_ id: String? = nil) {
    guard ship == nil, clash == nil, !looking, let p = workplace else { return }; closeTalks(); closePalette(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; let dir = p.path, card = id.flatMap(manager.card), parcel = id.flatMap(manager.parcel), kept = manager.cards(dir).filter { $0.state == .kept && $0.commit == nil }, goal = Ship.Goal(rawValue: store.settings.after) ?? .commit; looking = true; if let n = p.far { say("Looking at your files on \(n)") }
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Result { () throws -> ShipSheet.Parcel? in try parcel.map { x in ShipSheet.Parcel(card: id!, patch: FileManager.default.contents(atPath: x.patch) ?? Data(), on: "", main: true, dir: x.dir, home: x.home, files: card?.files ?? [], onto: card?.onto) } }, look = Result { try Ship.look(dir) }
      var q = try? r.get(), lost = false; var moved: Error?; if let l = try? look.get(), let x = q { if let o = x.onto { do { if let g = try Ship.ground(l, patch: x.patch, onto: o, card: x.card) { q!.on = g } else { lost = true } } catch { moved = error } } else if let g = Ship.ground(l, patch: x.patch) { q!.on = g.ref; q!.main = g.main } else { lost = true } }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }; looking = false; hush(); guard workplace?.path == dir, ship == nil else { return }; let l: Ship.Place; do { l = try look.get() } catch { return say("\(error)", bad: true) }
        if id == nil, let b = l.busy { return p.far == nil ? conflicts() : say(b, bad: true) }; if let moved { return say("\(moved)", bad: true) }; if lost, let o = q?.onto { return say("Pull request #\(o.number) moved on, and this change does not fit it anymore. Start an agent on it again.", bad: true) }; if lost { return say("This change builds on edits you have not committed. Keep it, then commit both.", bad: true) }; if q != nil, l.remote == nil { return say("This project has no server to send it to.", bad: true) }
        if q == nil, l.files.isEmpty, l.remote == nil || l.ahead == 0 && (l.onMain || l.over == 0) { return say("There is nothing to commit") }
        // The files of one card, or what you staged, or everything that is safe to take.
        let free = l.files.filter { $0.flag == nil }, names = Set(free.map(\.path)), mine = card.map { Set($0.files.flatMap { [$0.path, $0.oldPath].compactMap { $0 } }) }, staged = free.filter(\.staged).map(\.path), from = card.map { [$0] } ?? kept.filter { !names.isDisjoint(with: $0.files.map(\.path)) }
        let ticked = mine.map { names.intersection($0) } ?? (staged.isEmpty ? names : Set(staged)), all = from.map(Ship.words), words = all.count == 1 ? all[0] : all.count > 1 ? ("", all.map { "- " + $0.title }.joined(separator: "\n")) : l.files.isEmpty ? l.last.map { ($0.title, $0.body) } ?? ("", "") : ("", "")
        let v = ShipSheet(l, parcel: q, ticked: ticked, words: words, goal: goal); v.frame = bounds; v.close = { [weak self] in self?.closeShip() }; v.say = { [weak self] in self?.say($0, bad: $1) }; v.visit = { [weak self] in self?.deck.outside($0) }
        v.done = { [weak self] d, g, on in guard let self else { return }; if q == nil { self.change { $0.after = g.rawValue } }; let m = manager; for c in from where q != nil || Set(c.files.map(\.path)).isSubset(of: on) { Task { await m.shipped(c.id, commit: d.commit, pull: d.pull) } }; workplace?.refresh(); if d.pull != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.following.look() } } }
        ship = v; addSubview(v); v.appear(); v.begin()
      }
    }
  }
  func closeShip() { guard let v = ship else { return }; v.removeFromSuperview(); ship = nil; focusTerm() }
}
