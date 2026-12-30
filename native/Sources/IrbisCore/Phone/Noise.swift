import CryptoKit
import Foundation

/// The lock between this Mac and a phone: Noise_IK_25519_AESGCM_SHA256, written after revision 34 of the Noise specification (noiseprotocol.org).
/// The phone knows this Mac's key from the picture it scanned, so nobody in between can stand in for the Mac. Both sides use new keys for every connection, and every message has its own number, so a repeated, changed, missing or swapped one does not open.
enum Noise {
  static let name = "Noise_IK_25519_AESGCM_SHA256", most = 65535
  typealias Key = Curve25519.KeyAgreement.PrivateKey; typealias Public = Curve25519.KeyAgreement.PublicKey
  struct Broken: Error {}

  /// One direction. After the first thing that does not open, nothing does.
  struct Cipher {
    private var k: SymmetricKey, n: UInt64 = 0, dead = false; init(_ key: SymmetricKey) { k = key }
    private func nonce() throws -> AES.GCM.Nonce { guard n < UInt64.max else { throw Broken() }; return try AES.GCM.Nonce(data: Data(count: 4) + withUnsafeBytes(of: n.bigEndian) { Data($0) }) }
    mutating func seal(_ d: Data, _ ad: Data = Data()) throws -> Data { let b = try AES.GCM.seal(d, using: k, nonce: nonce(), authenticating: ad); n += 1; return b.ciphertext + b.tag }
    mutating func open(_ d: Data, _ ad: Data = Data()) throws -> Data {
      guard !dead, d.count >= 16, d.count <= most else { dead = true; throw Broken() }
      do { let out = try AES.GCM.open(.init(nonce: nonce(), ciphertext: d.dropLast(16), tag: d.suffix(16)), using: k, authenticating: ad); n += 1; return out } catch { dead = true; throw Broken() }
    }
  }
  /// The running key and the hash of everything said so far.
  private struct State {
    var ck: SymmetricKey, h: Data, c: Cipher?
    init(_ prologue: Data) { h = Data(name.utf8) + Data(count: 32 - name.utf8.count); ck = SymmetricKey(data: h); mix(prologue) }
    mutating func mix(_ d: Data) { h = Data(SHA256.hash(data: h + d)) }
    private static func two(_ ck: SymmetricKey, _ d: Data) -> (SymmetricKey, SymmetricKey) {
      let t = SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: d, using: ck)), a = Data(HMAC<SHA256>.authenticationCode(for: Data([1]), using: t)), b = Data(HMAC<SHA256>.authenticationCode(for: a + [2], using: t)); return (SymmetricKey(data: a), SymmetricKey(data: b))
    }
    mutating func key(_ a: Key, _ b: Public) throws {
      let s = try a.sharedSecretFromKeyAgreement(with: b).withUnsafeBytes { Data($0) }; guard s.contains(where: { $0 != 0 }) else { throw Broken() }; let (x, y) = Self.two(ck, s); ck = x; c = Cipher(y)
    }
    mutating func seal(_ d: Data) throws -> Data { guard c != nil else { throw Broken() }; let o = try c!.seal(d, h); mix(o); return o }
    mutating func open(_ d: Data) throws -> Data { guard c != nil else { throw Broken() }; let o = try c!.open(d, h); mix(d); return o }
    func split() -> (Cipher, Cipher) { let (a, b) = Self.two(ck, Data()); return (Cipher(a), Cipher(b)) }
  }
  struct Session { var send: Cipher, get: Cipher, hash: Data; /// The key of the other side.
    var peer: Data }

  /// The Mac's side: reads the first message, and answers it. `said` is what the first message carried. It could be a repeat, so nothing is ever done because of it.
  static func answer(_ first: Data, me: Key, prologue: Data, payload: Data = Data(), fresh: Key = Key()) throws -> (reply: Data, said: Data, session: Session) {
    let m = Data(first); guard m.count >= 96, m.count <= most else { throw Broken() }; var s = State(prologue); s.mix(me.publicKey.rawRepresentation); let e = try Public(rawRepresentation: m[0..<32]); s.mix(m[0..<32]); try s.key(me, e)
    let p = try s.open(m[32..<80]), peer = try Public(rawRepresentation: p); try s.key(me, peer); let said = try s.open(m[80...])
    var out = fresh.publicKey.rawRepresentation; s.mix(out); try s.key(fresh, e); try s.key(fresh, peer); out += try s.seal(payload); let (a, b) = s.split(); return (out, said, Session(send: b, get: a, hash: s.h, peer: p))
  }
  /// The phone's side, as the tests need it. The real one is tunnel.js.
  struct Asker {
    private var s: State; private let me: Key, fresh: Key, mac: Public; private(set) var first: Data
    init(me: Key, mac: Public, prologue: Data, payload: Data = Data(), fresh: Key = Key()) throws {
      self.me = me; self.mac = mac; self.fresh = fresh; var s = State(prologue); s.mix(mac.rawRepresentation); var out = fresh.publicKey.rawRepresentation; s.mix(out); try s.key(fresh, mac); out += try s.seal(me.publicKey.rawRepresentation); try s.key(me, mac); out += try s.seal(payload); self.s = s; first = out
    }
    func finish(_ reply: Data) throws -> (said: Data, session: Session) {
      let m = Data(reply); guard m.count >= 48 else { throw Broken() }; var s = s; let e = try Public(rawRepresentation: m[0..<32]); s.mix(m[0..<32]); try s.key(fresh, e); try s.key(me, e); let said = try s.open(m[32...]); let (a, b) = s.split(); return (said, Session(send: a, get: b, hash: s.h, peer: mac.rawRepresentation))
    }
  }
}
