import AppKit
import NoktoCore

/// The folder your terminal is in on a server, shown like a project on this Mac: its files, what changed since the last commit, and notes on lines. It is only ever read.
extension Shell {
  /// What the panels beside the terminal are about: your project, or the folder on a server.
  var beside: Project? { project ?? away }
  /// Goes where the terminal in front is. While the connection is gone, what was there last stays.
  func track() {
    guard loose, let n = Remote.name(deck.front) else { return letGo() }; if let a = away, a.far != n { letGo() }
    guard let f = deck.term?.session.far, f.state == .on, !f.folder.isEmpty else { return }; if let a = away { a.move(to: f.folder); return a.refresh() }
    let p = Project(f.folder, on: n); away = p; var at = p.path; agents.reset([]); side.open(p); side.show(.files)
    p.changed = { [weak self, weak p] in guard let self, let p, away === p else { return }
      // Another repository: the list starts from the top, and a file of the one before closes.
      if p.path != at { at = p.path; closeDetails(); side.open(p) } else { side.refresh() }; count(); if case .change? = details.what { details.show(details.what!, p) } }
    let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, !self.home, self.window?.isKeyWindow == true || self.base.always, !self.side.isHidden || !self.details.isHidden, self.deck.term?.session.far?.state == .on else { return }; self.away?.refresh() } }
    t.tolerance = 1; RunLoop.main.add(t, forMode: .common); beat = t; place(); p.refresh()
  }
  func letGo() { guard away != nil else { return }; beat?.invalidate(); beat = nil; away = nil; closeDetails(); place() }
}
