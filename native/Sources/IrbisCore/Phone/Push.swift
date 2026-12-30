import CryptoKit
import Foundation

/// Web Push: RFC 8291 for the lock around the words, RFC 8292 for who sends them. Apple passes the message on and cannot read it.
enum Push {
  struct Place: Codable, Equatable { var endpoint: String, p256dh: String, auth: String }
  /// Only the push services of Apple, Google and Mozilla, so a phone cannot make this Mac call another address.
  static func fine(_ p: Place) -> Bool {
    guard p.endpoint.count < 2000, let u = URL(string: p.endpoint), u.scheme == "https", u.user == nil, u.port == nil, let h = u.host?.lowercased(), h.hasSuffix(".push.apple.com") || h == "fcm.googleapis.com" || h == "updates.push.services.mozilla.com" else { return false }
    return Data(url64: p.p256dh).flatMap { try? P256.KeyAgreement.PublicKey(x963Representation: $0) } != nil && Data(url64: p.auth)?.count == 16
  }
  static func seal(_ text: Data, _ p: Place, key: P256.KeyAgreement.PrivateKey = .init(), salt: Data = .random(16)) throws -> Data {
    guard let ua = Data(url64: p.p256dh), let auth = Data(url64: p.auth) else { throw Problem("Bad push address") }; let mine = key.publicKey.x963Representation
    let ikm = try key.sharedSecretFromKeyAgreement(with: .init(x963Representation: ua)).hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth, sharedInfo: Data("WebPush: info\0".utf8) + ua + mine, outputByteCount: 32)
    let cek = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16), nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12).withUnsafeBytes { Data($0) }
    let box = try AES.GCM.seal(text + [2], using: cek, nonce: .init(data: nonce)); return salt + [0, 0, 16, 0, UInt8(mine.count)] + mine + box.ciphertext + box.tag
  }
  static func token(_ endpoint: URL, _ k: P256.Signing.PrivateKey, now: Date) throws -> String {
    let j = { (o: [String: Any]) in try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]).url64 }, s = try j(["typ": "JWT", "alg": "ES256"]) + "." + j(["aud": "https://\(endpoint.host ?? "")", "exp": Int(now.timeIntervalSince1970) + 12 * 3600, "sub": "https://github.com/nokto-app/nokto"])
    return try s + "." + k.signature(for: Data(s.utf8)).rawRepresentation.url64
  }
}
