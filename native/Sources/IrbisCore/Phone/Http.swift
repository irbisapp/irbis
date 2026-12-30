import Foundation

/// What a phone asks and what it gets back, once the lock is open. See Relay.
enum Http {
  /// `peer` is the key the phone proved it has.
  struct Request { var method: String, path: String, query: [String: String], headers: [String: String], body: Data, peer: Data }
  struct Reply { var code = 200, body = Data()
    /// Set for a reply that stays open. It gets the line to write to.
    var live: ((Line) -> Void)? = nil }
  /// An open reply. `closed` is called once, from any side.
  final class Line {
    private let out: (Data, @escaping (Error?) -> Void) -> Void, cut: () -> Void; private var closed: () -> Void = {}; private let lock = NSLock(); private var over = false, waiting = 0
    init(out o: @escaping (Data, @escaping (Error?) -> Void) -> Void, cut c: @escaping () -> Void) { out = o; cut = c }
    /// Called once, at once when it is closed already.
    func onClose(_ f: @escaping () -> Void) { lock.lock(); let was = over; if !was { closed = f }; lock.unlock(); if was { f() } }
    /// A phone that stopped reading is let go instead of piling up memory.
    func send(_ s: String) { let d = Data(s.utf8); lock.lock(); waiting += d.count; let full = waiting > 4_000_000; lock.unlock(); if full { return close() }; out(d) { [weak self] e in guard let self else { return }; self.lock.lock(); self.waiting -= d.count; self.lock.unlock(); if e != nil { self.close() } } }
    /// The last words, then nothing more.
    func end(_ s: String) { out(Data(s.utf8)) { [self] _ in close() } }
    func close() { lock.lock(); let was = over; over = true; let f = closed; closed = {}; lock.unlock(); if !was { cut(); f() } }
  }
  static let mostBody = 16_000_000
}
