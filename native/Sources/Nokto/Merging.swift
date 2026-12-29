import AppKit
import NoktoCore

/// Files that you and somebody else changed at the same lines. For each one you say whose stays, or put it right yourself, and then git goes on.
final class ClashSheet: Pane {
  private final class List: Rows {
    var files: [Branches.Clash.File] = [], moved: () -> Void = {}; override init() { super.init(); rowH = 32; clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    static func note(_ f: Branches.Clash.File) -> String { !f.open ? "Solved" : f.lost == .mine ? "You deleted it" : f.lost == .theirs ? "They deleted it" : f.marks == 0 ? "No marks left" : f.marks == 1 ? "1 place" : "\(f.marks) places" }
    override func label(_ i: Int) -> String { files[i].path + ", " + Self.note(files[i]) }
    override func open(_ i: Int) { cursor = i; moved() }
    override func keyDown(with e: NSEvent) { super.keyDown(with: e); moved() }
    override func drawRow(_ i: Int, _ r: NSRect) {
      let f = files[i], n = (f.path as NSString).lastPathComponent, dir = (f.path as NSString).deletingLastPathComponent; if i == cursor { T.white(0.1).setFill(); r.insetBy(dx: 6, dy: 1).round(6).fill() }
      T.icon(FileIcon.name(n), f.open ? T.text : T.gray)?.at(14, r.minY + 8); let s = T.str(Self.note(f), T.ui(12), f.open ? T.orange : T.green), w = s.size().width.rounded(.up) + 1, end = r.maxX - 16 - w; T.draw(s, NSRect(x: end, y: r.minY + 6, width: w, height: 20))
      let t = T.str(n, T.ui(), f.open ? T.text : T.dim), tw = min(t.size().width.rounded(.up) + 1, end - 50); T.draw(t, NSRect(x: 38, y: r.minY + 6, width: tw, height: 20)); if !dir.isEmpty, end - 58 - tw > 40 { T.draw(T.str(dir, T.ui(12), T.quiet), NSRect(x: 46 + tw, y: r.minY + 6, width: end - 58 - tw, height: 20)) }
    }
  }
  private var clash: Branches.Clash, list = List(), busy = false, bad: String?, sure = false, blocks: [(NSAttributedString, NSAttributedString, NSRect)] = [], words: [(NSAttributedString, NSRect)] = [], box = NSRect.zero, rules: [CGFloat] = []
  private lazy var x = Button("", .ghost, picture: T.icon("x", T.dim), label: "Close") { [weak self] in self?.close() }
  private lazy var mine = Button("Keep mine") { [weak self] in self?.side(.mine) }
  private lazy var theirs = Button("Take theirs") { [weak self] in self?.side(.theirs) }
  private lazy var see = Button("Open") { [weak self] in guard let self, let f = file else { return }; look(clash.root + "/" + f.path) }
  private lazy var fine = Button("I fixed it") { [weak self] in guard let self, let f = file else { return }; let c = clash; work { try Branches.solved(c, f) } }
  private lazy var ask = Button("Ask an agent") { [weak self] in guard let self else { return }; agent(clash) }
  private lazy var stop = Button("Stop") { [weak self] in self?.undo() }
  private lazy var yes = Button("Finish", .main) { [weak self] in self?.finish() }
  var close: () -> Void = {}, say: (String, Bool) -> Void = { _, _ in }, look: (String) -> Void = { _ in }, agent: (Branches.Clash) -> Void = { _ in }, done: () -> Void = {}
  init(_ c: Branches.Clash) {
    clash = c; super.init(); fill = T.veil; list.moved = { [weak self] in self?.sure = false; self?.lay() }; list.leave = { [weak self] in self?.close() }; [list, x, mine, theirs, see, fine, ask, stop, yes].forEach(addSubview); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Conflicts"); show(c)
  }
  required init?(coder: NSCoder) { fatalError() }
  func begin() { window?.makeFirstResponder(list) }
  private var file: Branches.Clash.File? { clash.files.indices.contains(list.cursor) ? clash.files[list.cursor] : nil }
  private func show(_ c: Branches.Clash) {
    clash = c; list.files = c.files; list.count = c.files.count; if !c.files.indices.contains(list.cursor) || !c.files[list.cursor].open { list.cursor = c.files.firstIndex(where: \.open) ?? (c.files.isEmpty ? -1 : 0) }; list.needsDisplay = true; lay()
  }
  /// Looks again, because you may have changed a file elsewhere. Ends when nothing is unfinished any more.
  func again() { guard !busy else { return }; let c = clash; DispatchQueue.global(qos: .userInitiated).async { let n = try? Branches.clash(c.root, was: c.files); DispatchQueue.main.async { [weak self] in guard let self, !busy, clash == c else { return }; if let n { if n != c { show(n) } } else if let n = try? Branches.clash(c.root) { show(n) } else { over("Nothing is unfinished here any more") } } } }
  private func over(_ w: String) { done(); say(w, false); close() }
  private func work(_ f: @escaping () throws -> Void, then: (() -> Void)? = nil) {
    guard !busy else { return }; busy = true; bad = nil; sure = false; lay(); let c = clash
    DispatchQueue.global(qos: .userInitiated).async {
      var why: String?; do { try f() } catch { why = "\(error)" }; let n = try? Branches.clash(c.root, was: c.files)
      DispatchQueue.main.async { [weak self] in guard let self else { return }; busy = false; bad = why; if why == nil, let then { then() } else if let n { show(n) } else { over("Everything is solved") } }
    }
  }
  private func side(_ s: Branches.Side) { guard let f = file, f.open else { return }; let c = clash; work { try Branches.take(c, f, s) } }
  private func finish() {
    guard yes.enabled else { return }; let c = clash; var all = false
    work({ all = try Branches.finish(c) }) { [weak self] in guard let self else { return }; if all { over(c.what == nil ? "Everything is solved" : "The \(c.what!) is finished") } else { DispatchQueue.global(qos: .userInitiated).async { let n = try? Branches.clash(c.root); DispatchQueue.main.async { [weak self] in if let n { self?.say("The next commit has conflicts too", false); self?.show(n) } else { self?.over("The \(c.what ?? "merge") is finished") } } } } }
  }
  /// What you solved here is lost, so it takes two clicks.
  private func undo() { if !sure { sure = true; return lay() }; let c = clash; work({ try Branches.stop(c) }) { [weak self] in self?.over("Stopped. Everything is as it was before the \(c.what ?? "merge")") } }

  private func lay() {
    guard bounds.width > 0 else { return }; let w = min(640, bounds.width - 48), L: CGFloat = 20, n = clash.left, f = file, open = f?.open == true
    let how = T.str(clash.what == nil ? "Edits of yours that were put aside do not fit any more. They are still in git stash." : "You and \(clash.theirs) changed the same places. Mine is \(clash.mine).", T.ui(12), T.dim, line: 18, wrap: true), hh = T.size(how, w - 40).height, note = T.str(bad ?? "", T.ui(12), T.red, line: 18, wrap: true), nh = bad == nil ? 0 : T.size(note, w - 40).height + 8
    // The first place, side by side: what you have and what they have.
    let spot = f.flatMap { Branches.place(clash, $0) }, most = 6, tall = spot.map { CGFloat(min(most, max(1, max($0.mine.count, $0.theirs.count)))) * 18 + 44 } ?? 0
    let room = bounds.height - 88, rest = 52 + 10 + hh + 10 + 44 + tall + nh + 52, listed = max(64, min(CGFloat(max(1, clash.files.count)) * 32, min(320, room - rest))), h = rest + listed; box = NSRect(x: ((bounds.width - w) / 2).rounded(), y: max(48, min(72, (bounds.height - h) / 2)).rounded(), width: w, height: h)
    let at = { (r: NSRect) in r.offsetBy(dx: self.box.minX, dy: self.box.minY) }; rules = [51, h - 52]; words = [(T.str(n == 0 ? "Everything is solved" : n == 1 ? "1 file has conflicts" : "\(n) files have conflicts", T.ui(15, medium: true), T.text), NSRect(x: L, y: 15, width: w - 80, height: 22)), (how, NSRect(x: L, y: 62, width: w - 40, height: hh))]
    x.frame = at(NSRect(x: w - 40, y: 14, width: 26, height: 24)); var y = 72 + hh; list.frame = at(NSRect(x: 6, y: y, width: w - 12, height: listed)); y += listed + 8
    mine.title = f?.lost == .mine ? "Delete it" : f?.lost == .theirs ? "Keep it" : "Keep mine"; theirs.title = f?.lost == .theirs ? "Delete it" : f?.lost == .mine ? "Keep it" : "Take theirs"; fine.isHidden = f?.lost != nil; var bx = L; for b in [mine, theirs, see, fine] where !b.isHidden { b.enabled = !busy && (open || b === see) && (b !== fine || f?.marks == 0); b.frame = at(NSRect(x: bx, y: y, width: b.wanted.width, height: 28)); bx += b.wanted.width + 6 }; y += 36; blocks = []
    if let s = spot { let half = (w - 48) / 2; for (i, (n, l)) in [("Mine, line \(s.line)", s.mine), ("Theirs", s.theirs)].enumerated() {
      let cut = l.count > most ? Array(l.prefix(most - 1)) + ["… \(l.count - most + 1) more lines"] : l, r = NSRect(x: L + CGFloat(i) * (half + 8), y: y, width: half, height: tall - 8)
      blocks.append((T.str(n, T.ui(12), T.dim), T.str(l.isEmpty ? "Nothing here" : cut.map { String($0.prefix(200)).replacingOccurrences(of: "\t", with: "  ") }.joined(separator: "\n"), l.isEmpty ? T.ui(12) : T.mono(12), l.isEmpty ? T.quiet : T.text, line: 18, chars: true), r)) }; y += tall }
    if bad != nil { words.append((note, NSRect(x: L, y: y, width: w - 40, height: nh - 8))) }
    stop.isHidden = clash.what == nil; stop.title = sure ? "Really stop?" : "Stop the \(clash.what ?? "")"; stop.enabled = !busy; stop.color = T.red; yes.title = busy ? "Working…" : clash.what == nil ? "Done" : "Finish the \(clash.what!)"; yes.enabled = !busy && n == 0; ask.isHidden = n == 0; ask.enabled = !busy
    let a = yes.wanted, fy = box.minY + h - 40; yes.frame = NSRect(x: box.maxX - 12 - a.width, y: fy, width: a.width, height: 28); ask.frame = NSRect(x: yes.frame.minX - 6 - ask.wanted.width, y: fy, width: ask.wanted.width, height: 28); stop.frame = NSRect(x: box.minX + 12, y: fy, width: stop.wanted.width, height: 28); needsDisplay = true
  }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); lay() }
  override func draw(_ d: NSRect) { let p = box.insetBy(dx: 0.5, dy: 0.5).round(12); T.float.setFill(); p.fill(); T.line.setStroke(); p.stroke(); T.border.setFill(); for y in rules { NSRect(x: box.minX + 1, y: box.minY + y, width: box.width - 2, height: 1).fill() }; for (s, r) in words { T.draw(s, r.offsetBy(dx: box.minX, dy: box.minY)) }
    for (n, t, r) in blocks { let r = r.offsetBy(dx: box.minX, dy: box.minY); T.white(0.06).setFill(); r.round(6).fill(); T.draw(n, NSRect(x: r.minX + 10, y: r.minY + 6, width: r.width - 20, height: 18)); T.draw(t, NSRect(x: r.minX + 10, y: r.minY + 26, width: r.width - 20, height: r.height - 30)) } }
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) {}; override func mouseUp(with e: NSEvent) {}; override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func accessibilityChildren() -> [Any]? { (words + blocks.flatMap { [($0.0, $0.2), ($0.1, $0.2)] }).map { (s, r) -> Any in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityValue(s.string); e.setAccessibilityParent(self); let r = r.offsetBy(dx: box.minX, dy: box.minY); e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)); return e } + subviews.filter { !$0.isHidden } }
  /// The driver reads these.
  var state: [String: Any] { ["files": clash.files.map { "\($0.path): \(List.note($0))" }, "words": words.map(\.0.string), "blocks": blocks.map(\.1.string), "ready": yes.enabled, "busy": busy, "at": file?.path ?? ""] }
}
extension Shell {
  /// Your branches, the newest first, with a pull and a new branch.
  func branches() {
    guard palette == nil else { return closePalette() }; guard ship == nil, !looking, let dir = here?.path else { if away != nil { say("On a server, use git in the terminal there") }; return }; closeTalks(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; looking = true
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Result { try Branches.look(dir) }, clash = try? Branches.clash(dir)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }; self.looking = false; guard here?.path == dir, palette == nil, ship == nil else { return }; if clash != nil { return conflicts() }; let l: Branches.Look; do { l = try r.get() } catch { return say("\(error)", bad: true) }
        var e: [Palette.Entry] = []; if l.follows != nil { e.append(.init(title: "Pull", detail: l.behind > 0 ? "\(l.behind) new commit\(l.behind == 1 ? "" : "s") on \(l.follows!)" : "From \(l.follows!)", icon: "arrow-down") { [unowned self] in self.pull() }) }
        if let r = l.remote { e.append(.init(title: "Fetch", detail: "See what is new on \(r)", icon: "rotate-cw") { [unowned self] in self.git("Fetched", then: { [unowned self] in self.branches() }) { try Branches.fetch(l) } }) }
        e += l.list.map { b in .init(title: b.name, detail: b.current ? "You are here" : b.place != nil ? "Open in another folder" : b.from.map { "On \($0)" } ?? "", icon: "git-branch") { [unowned self] in if !b.current { self.git("Switched to \(b.name)") { try Branches.go(l, to: b) } } } }
        open(Palette(e, hint: "Go to a branch, or name a new one", load: { [] }, last: { [unowned self] q in let n = q.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-"); return .init(title: "New branch \(n)", detail: "From \(l.current ?? "here")", icon: "plus") { [unowned self] in self.git("You are on the new branch \(n)") { try Branches.make(l, n) } } }) { _ in })
      }
    }
  }
  /// One thing with git, away from the main thread, and what came of it.
  private func git(_ well: String, then: (() -> Void)? = nil, _ f: @escaping () throws -> Void) {
    guard !looking, let p = here else { return }; looking = true
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try f() }; DispatchQueue.main.async { [weak self] in guard let self else { return }; self.looking = false; p.refresh(); switch r { case .success: say(well); then?(); case .failure(let e): say("\(e)", bad: true) } } }
  }
  func pull() {
    guard !looking, let p = here else { return }; looking = true; say("Pulling"); let dir = p.path
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Result { try Branches.pull(Branches.look(dir)) }
      DispatchQueue.main.async { [weak self] in guard let self else { return }; self.looking = false; p.refresh()
        switch r { case .success(.nothing): say("You have everything already"); case .success(.commits(let n)): say("Pulled \(n) commit\(n == 1 ? "" : "s")"); case .success(.clash): if here?.path == dir { conflicts() } else { say("The pull in \(Shell.called(dir)) has conflicts", bad: true) }; case .failure(let e): say("\(e)", bad: true) } }
    }
  }
  func conflicts() {
    guard clash == nil, ship == nil, !looking, let p = here else { return }; closeTalks(); closePalette(); closePoint(); if panel != nil { usage() }; if sheet != nil { settings() }; let dir = p.path; looking = true
    DispatchQueue.global(qos: .userInitiated).async { let c = try? Branches.clash(dir); DispatchQueue.main.async { [weak self] in
      guard let self else { return }; self.looking = false; guard here?.path == dir, clash == nil else { return }; guard let c else { return say("There are no conflicts here") }
      hush(); let v = ClashSheet(c); v.frame = bounds; v.close = { [weak self] in self?.closeClash() }; v.say = { [weak self] in self?.say($0, bad: $1) }; v.done = { [weak p] in p?.refresh() }; v.look = { NSWorkspace.shared.open(URL(fileURLWithPath: $0)) }
      v.agent = { [weak self] c in let l = c.files.filter(\.open).map(\.path); Task { [weak self] in if await self?.details.begin("Solve the conflicts of a \(c.what ?? "merge") in \(l.joined(separator: ", ")). The files hold git's conflict markers: the first side is \(c.what == "rebase" ? c.theirs : c.mine), the second \(c.what == "rebase" ? c.mine : c.theirs). Keep what both sides wanted, remove every marker, and do not run git commands that change anything.") == true { self?.closeClash() } } }
      clash = v; addSubview(v); v.appear(); v.begin() } }
  }
  func closeClash() { guard let v = clash else { return }; v.removeFromSuperview(); clash = nil; focusTerm() }
}
