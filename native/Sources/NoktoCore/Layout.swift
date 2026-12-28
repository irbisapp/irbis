import CoreGraphics
import CryptoKit
import Foundation

/// How one tab is divided. Every end of the tree is a terminal with its folder.
public indirect enum Layout: Codable, Equatable {
  case term(id: String, folder: String?)
  case split(row: Bool, ratio: Double, a: Layout, b: Layout)

  public var leaves: [(id: String, folder: String?)] { switch self { case .term(let i, let f): return [(i, f)]; case .split(_, _, let a, let b): return a.leaves + b.leaves } }
  /// Changes one terminal. Returning nil removes it, and its neighbor takes the space.
  public func map(_ id: String, _ f: (Layout) -> Layout?) -> Layout? {
    switch self {
    case .term(let i, _): return i == id ? f(self) : self
    case .split(let row, let r, let a, let b): guard let x = a.map(id, f) else { return b }; guard let y = b.map(id, f) else { return x }; return .split(row: row, ratio: r, a: x, b: y)
    }
  }
  public struct Bar { public var path: [Bool], rect: CGRect, row: Bool, whole: CGRect }
  /// Where everything goes. A bar is one point thick, and its path says which split it belongs to.
  public func place(_ r: CGRect, _ path: [Bool] = []) -> (terms: [(id: String, rect: CGRect)], bars: [Bar]) {
    guard case .split(let row, let ratio, let a, let b) = self else { return ([(leaves[0].id, r)], []) }
    let n = (((row ? r.width : r.height) - 1) * min(0.95, max(0.05, ratio))).rounded(), one = row ? CGRect(x: r.minX, y: r.minY, width: n, height: r.height) : CGRect(x: r.minX, y: r.minY, width: r.width, height: n)
    let bar = row ? CGRect(x: r.minX + n, y: r.minY, width: 1, height: r.height) : CGRect(x: r.minX, y: r.minY + n, width: r.width, height: 1), two = row ? CGRect(x: bar.maxX, y: r.minY, width: r.maxX - bar.maxX, height: r.height) : CGRect(x: r.minX, y: bar.maxY, width: r.width, height: r.maxY - bar.maxY)
    let x = a.place(one, path + [false]), y = b.place(two, path + [true]); return (x.terms + y.terms, [Bar(path: path, rect: bar, row: row, whole: r)] + x.bars + y.bars)
  }
  public func resized(_ path: ArraySlice<Bool>, _ to: Double) -> Layout {
    guard case .split(let row, let r, let a, let b) = self else { return self }; guard let second = path.first else { return .split(row: row, ratio: min(0.9, max(0.1, to)), a: a, b: b) }
    return second ? .split(row: row, ratio: r, a: a, b: b.resized(path.dropFirst(), to)) : .split(row: row, ratio: r, a: a.resized(path.dropFirst(), to), b: b)
  }
}
public struct Tab: Codable, Equatable {
  /// `title` follows what runs. `name` is yours, and wins until you take it away.
  public var id: String, title: String, name: String?, root: Layout
  public init(id: String = UUID().uuidString, title: String, name: String? = nil, root: Layout) { self.id = id; self.title = title; self.name = name; self.root = root }
  public var shown: String { name ?? title }
  /// What you typed, on one line. Nothing typed, or just what the tab says anyway, means no name.
  public mutating func call(_ s: String) { let t = String(s.unicodeScalars.map { $0.properties.generalCategory == .control || $0.properties.isWhitespace ? " " : Character($0) }).split(separator: " ").joined(separator: " "); name = t.isEmpty || t == title ? nil : String(t.prefix(60)) }
}
/// A tab or a split that was closed, as it was before. Kept in memory only, for the moment you want it back.
public struct Gone {
  public var room: String, at: Int, tab: Tab, ids: Set<String>, talks: [String: Past.Talk], /// The empty terminal that took the place of the last one.
    stand: String?
  public init?(_ ids: [String], room: String, tabs: Tabs, talks: [String: Past.Talk]) { guard let f = ids.first, let i = tabs.at(f) else { return nil }; self.room = room; at = i; tab = tabs.list[i]; self.ids = Set(ids); self.talks = talks }
  /// Puts it back where it was. A split goes back into its tab when the rest of that is still the same, and else it gets a tab of its own.
  public func back(in t: inout Tabs) {
    let first = tab.root.leaves.map(\.id).first(where: ids.contains) ?? ""
    if let i = t.list.firstIndex(where: { $0.id == tab.id }), t.list[i].root.leaves.count + ids.count == tab.root.leaves.count, Set(t.list[i].root.leaves.map(\.id)).union(ids) == Set(tab.root.leaves.map(\.id)) {
      var r = tab.root; for l in t.list[i].root.leaves { r = r.map(l.id) { _ in .term(id: l.id, folder: l.folder) } ?? r }; t.list[i].root = r
    } else {
      var x = tab; for l in tab.root.leaves where !ids.contains(l.id) { x.root = x.root.map(l.id) { _ in nil } ?? x.root }; if t.list.contains(where: { $0.id == x.id }) { x.id = UUID().uuidString; x.name = nil }; t.list.insert(x, at: min(at, t.list.count))
    }
    if let i = t.at(first) { t.active = t.list[i].id; t.pane = first }
  }
}
public struct Tabs: Codable, Equatable {
  public var list: [Tab], active: String, pane: String
  public init(list: [Tab], active: String, pane: String) { self.list = list; self.active = active; self.pane = pane }
  /// The tab a terminal is in.
  public func at(_ id: String) -> Int? { list.firstIndex { $0.root.leaves.contains { $0.id == id } } }
  /// Takes one terminal away. Its neighbor gets the space, and an empty tab goes. The last tab is replaced by a new one.
  public mutating func remove(_ id: String, or fresh: () -> Tab) {
    guard let i = at(id) else { return }; if let r = list[i].root.map(id, { _ in nil }) { list[i].root = r; if pane == id { pane = r.leaves[0].id }; return }
    let t = list.remove(at: i); if list.isEmpty { list = [fresh()] }; if t.id == active { let n = list[min(max(0, i - 1), list.count - 1)]; active = n.id; pane = n.root.leaves[0].id }
  }
  /// False for a file that was damaged or edited by hand.
  public var sound: Bool { let ids = list.flatMap { $0.root.leaves.map(\.id) }; return !list.isEmpty && Set(ids).count == ids.count && Set(list.map(\.id)).count == list.count && list.first { $0.id == active }?.root.leaves.contains { $0.id == pane } == true }
}

/// Every command run in a Nokto terminal, for the "What changed?" timeline. It stays on this Mac, and likely secrets are hidden.
public final class History {
  public struct Row: Codable, Equatable { public var command: String, cwd: String, startedAt: Double, endedAt: Double?, exit: Int32?, commit: String?, lock: String? }
  private let file: String, work = DispatchQueue(label: "nokto.history", qos: .utility); private var open: [String: Row] = [:]
  public init(_ file: String) { self.file = file; work.async { [self] in trim() } }
  private static let locks = ["package-lock.json", "npm-shrinkwrap.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "bun.lockb", "Cargo.lock", "poetry.lock", "uv.lock", "Pipfile.lock", "requirements.txt", "Gemfile.lock", "go.sum", "composer.lock"]

  /// Off means nothing new is written. What is there stays until you clear it.
  public var on = true
  public func clear() { work.sync { open = [:]; try? FileManager.default.removeItem(atPath: file) } }
  public func start(_ term: String, _ command: String, _ cwd: String?, at: Double = Date().timeIntervalSince1970) {
    guard on else { return }
    // The usual shell habit: a leading space means "do not remember this".
    guard let cwd, let c = command.first, !c.isWhitespace else { work.async { self.open[term] = nil }; return }
    work.async { [self] in let s = Self.state(cwd); open[term] = Row(command: String(Secrets.redact(command).prefix(10_000)), cwd: cwd, startedAt: at, endedAt: nil, exit: nil, commit: s.commit, lock: s.lock) }
  }
  public func end(_ term: String, _ exit: Int32?) { let at = Date().timeIntervalSince1970; work.async { [self] in guard var r = open.removeValue(forKey: term) else { return }; r.exit = exit; if exit != nil { r.endedAt = at }; write(r) } }
  /// Commands still running when Nokto quits are kept without an exit code.
  public func flush() { work.sync { for r in open.values { write(r) }; open = [:] } }
  public func read() -> [Row] { work.sync { (FileManager.default.contents(atPath: file) ?? Data()).split(separator: 10).compactMap { try? JSONDecoder().decode(Row.self, from: $0) } } }

  /// The newest finished runs of a command in one folder, oldest first. Reads the file each time, so nothing is kept in memory.
  public func runs(_ command: String, _ cwd: String, max: Int = 30, _ then: @escaping ([Row]) -> Void) {
    work.async { [self] in
      let c = String(Secrets.redact(command).prefix(10_000)); var out: [Row] = []; guard let d = FileManager.default.contents(atPath: file), let k = try? JSONEncoder().encode([c]) else { return DispatchQueue.main.async { then([]) } }
      let need = Data(k.dropFirst().dropLast()); var end = d.count
      // From the end, one line at a time. Only lines that hold the command's own text are decoded.
      while end > 0, out.count < max { let from = (d[..<(end - 1)].lastIndex(of: 10) ?? -1) + 1, l = d[from..<end]; end = from; if l.range(of: need) != nil, let r = try? JSONDecoder().decode(Row.self, from: l), r.command == c, r.cwd == cwd, r.exit != nil { out.append(r) } }
      DispatchQueue.main.async { then(out.reversed()) }
    }
  }
  private func write(_ r: Row) {
    guard var d = try? JSONEncoder().encode(r) else { return }; d.append(10); let fd = Darwin.open(file, O_WRONLY | O_APPEND | O_CREAT, 0o600); guard fd >= 0 else { return }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true); try? h.write(contentsOf: d)
  }
  /// The newest 20,000 commands are kept.
  private func trim() {
    guard let d = FileManager.default.contents(atPath: file), d.count > 2_000_000 else { return }; let l = d.split(separator: 10); guard l.count > 20_000 else { return }
    try? Data(l.suffix(20_000).joined(separator: [10]) + [10]).write(to: URL(fileURLWithPath: file), options: .atomic); chmod(file, 0o600)
  }
  private static func state(_ cwd: String) -> (commit: String?, lock: String?) {
    let head = try? Git.text(cwd, ["rev-parse", "--verify", "-q", "HEAD"]), root = (try? Git.text(cwd, ["rev-parse", "--show-toplevel"])).map { $0.trimmingCharacters(in: .newlines) } ?? cwd; var sha = SHA256(), any = false
    for d in cwd == root ? [cwd] : [cwd, root] { for f in locks { let p = d + "/" + f; if let n = (try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? Int, n < 30_000_000, let b = FileManager.default.contents(atPath: p) { any = true; sha.update(data: Data((p + "\0").utf8)); sha.update(data: b) } } }
    return (head?.trimmingCharacters(in: .newlines), any ? sha.finalize().map { String(format: "%02x", $0) }.joined() : nil)
  }
}
