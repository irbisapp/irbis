import AppKit
import IrbisCore

/// The folder your terminal is in on a server, shown like a project on this Mac: its files, what changed since the last commit, notes on lines, and the agents that work there. Only Keep writes in it.
extension Shell {
  /// What the panels beside the terminal are about: your project, or the folder on a server.
  var beside: Project? { project ?? away }
  /// What the list of agents is about: one project here, or everything on the server in front.
  var room: String? { home ? nil : project?.path ?? (loose && Remote.name(deck.front) != nil ? deck.front : nil) }
  func holds(_ c: Card) -> Bool { guard let r = project?.path ?? room else { return false }; return c.project == r || Remote.name(r).map { Remote.server(c.project) == $0 } == true }
  /// Where a new agent would start, and the models that can work there.
  var workplace: Project? { here ?? (home ? nil : away.flatMap { $0.ready && $0.git != nil ? $0 : nil }) }
  func able(_ m: [Model]) -> [Model] { workplace?.far == nil ? m : m.filter { Tools.far($0) } }
  /// Goes where the terminal in front is. While the connection is gone, what was there last stays.
  func track() {
    guard loose, let n = Remote.name(deck.front) else { return letGo() }; if let a = away, a.far != n { letGo() }
    guard let f = deck.term?.session.far, f.state == .on, !f.folder.isEmpty else { return }; if let a = away { a.move(to: f.folder); return a.refresh() }
    let p = Project(f.folder, on: n); away = p; var at = p.path; let l = manager.cards(Remote.room(n)); agents.reset(l); side.open(p); side.show(l.contains { ![.kept, .tossed].contains($0.state) } ? .agents : .files)
    p.changed = { [weak self, weak p] in guard let self, let p, away === p else { return }
      // Another repository: the list starts from the top, and a file of the one before closes.
      if p.path != at { at = p.path; closeDetails(); side.open(p) } else { side.refresh() }; base.follow(); followed(); if case .change? = details.what { details.show(details.what!, p) } }
    let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, !self.home, self.window?.isKeyWindow == true || self.base.always, !self.side.isHidden || !self.details.isHidden, self.deck.term?.session.far?.state == .on else { return }; self.away?.refresh() } }
    t.tolerance = 1; RunLoop.main.add(t, forMode: .common); beat = t; place(); p.refresh()
  }
  func letGo() { guard away != nil else { return }; beat?.invalidate(); beat = nil; away = nil; base.follow(); closeDetails(); place() }
}
