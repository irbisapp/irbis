import CryptoKit
import Foundation

extension Data {
  var url64: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
  init?(url64 s: String) { var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"); while t.count % 4 != 0 { t += "=" }; self.init(base64Encoded: t) }
  static func random(_ n: Int) -> Data { SymmetricKey(size: .init(bitCount: n * 8)).withUnsafeBytes { Data($0) } }
}
/// Checks what the phone signed after Face ID. The rules are those of WebAuthn, for the one kind of key iPhones make.
enum Passkey {
  struct Key: Codable, Equatable { var id: String, key: Data }
  struct Signed: Decodable { var id: String, client: String, auth: String, sig: String }
  private struct Client: Decodable { var type: String, challenge: String, origin: String, crossOrigin: Bool? }
  /// The site it is for, that someone was there, and that Face ID or the passcode was right.
  private static func present(_ auth: Data, _ host: String) -> Bool { let a = [UInt8](auth); return a.count >= 37 && Data(a[0..<32]) == Data(SHA256.hash(data: Data(host.utf8))) && a[32] & 0x05 == 0x05 }
  private static func says(_ client: Data, _ type: String, _ challenge: Data, _ origin: String) -> Bool { guard let c = try? JSONDecoder().decode(Client.self, from: client) else { return false }; return c.type == type && Data(url64: c.challenge) == challenge && c.origin == origin && c.crossOrigin != true }
  static func made(id: String, spki: String, client: String, auth: String, challenge: Data, origin: String, host: String) -> Key? {
    guard let k = Data(url64: spki), let c = Data(url64: client), let a = Data(url64: auth), says(c, "webauthn.create", challenge, origin), present(a, host), id.count < 1500, Data(url64: id) != nil, (try? P256.Signing.PublicKey(derRepresentation: k)) != nil else { return nil }; return Key(id: id, key: k)
  }
  static func check(_ s: Signed, _ k: Key, challenge: Data, origin: String, host: String) -> Bool {
    guard s.id == k.id, let c = Data(url64: s.client), let a = Data(url64: s.auth), let g = Data(url64: s.sig), says(c, "webauthn.get", challenge, origin), present(a, host), let p = try? P256.Signing.PublicKey(derRepresentation: k.key), let sig = try? P256.Signing.ECDSASignature(derRepresentation: g) else { return false }
    return p.isValidSignature(sig, for: a + Data(SHA256.hash(data: c)))
  }
}
