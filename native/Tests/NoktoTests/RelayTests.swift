import CryptoKit
import XCTest
@testable import NoktoCore

private extension Data { init(hex s: String) { self.init(stride(from: 0, to: s.count, by: 2).map { i in UInt8(s.dropFirst(i).prefix(2), radix: 16)! }) }; var hex: String { map { String(format: "%02x", $0) }.joined() } }
@MainActor final class RelayTests: XCTestCase {
  nonisolated static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  private struct Vector: Decodable { struct M: Decodable { var payload: String, ciphertext: String }; var init_prologue: String, init_static: String, init_ephemeral: String, init_remote_static: String, resp_static: String, resp_ephemeral: String, handshake_hash: String, messages: [M] }
  private func vector() throws -> Vector { try JSONDecoder().decode(Vector.self, from: Data(contentsOf: URL(fileURLWithPath: Self.repo + "/tests/noise-ik.json"))) }
  private func key(_ s: String) throws -> Noise.Key { try Noise.Key(rawRepresentation: Data(hex: s)) }

  // ---- the lock ----

  func testTheLockIsTheOfficialOne() throws {
    let v = try vector(), p = Data(hex: v.init_prologue), m = v.messages, a = try Noise.answer(Data(hex: m[0].ciphertext), me: key(v.resp_static), prologue: p, payload: Data(hex: m[1].payload), fresh: key(v.resp_ephemeral))
    XCTAssertEqual(a.said.hex, m[0].payload); XCTAssertEqual(a.reply.hex, m[1].ciphertext); XCTAssertEqual(a.session.hash.hex, v.handshake_hash); XCTAssertEqual(a.session.peer, try key(v.init_static).publicKey.rawRepresentation); var mac = a.session
    let k = try Noise.Asker(me: key(v.init_static), mac: .init(rawRepresentation: Data(hex: v.init_remote_static)), prologue: p, payload: Data(hex: m[0].payload), fresh: key(v.init_ephemeral)); XCTAssertEqual(k.first.hex, m[0].ciphertext); var phone = try k.finish(a.reply).session
    for i in 2..<m.count { if i % 2 == 0 { XCTAssertEqual(try phone.send.seal(Data(hex: m[i].payload)).hex, m[i].ciphertext); XCTAssertEqual(try mac.get.open(Data(hex: m[i].ciphertext)).hex, m[i].payload) } else { XCTAssertEqual(try mac.send.seal(Data(hex: m[i].payload)).hex, m[i].ciphertext); XCTAssertEqual(try phone.get.open(Data(hex: m[i].ciphertext)).hex, m[i].payload) } }
  }
  func testNothingRepeatedChangedMissingOrStrangeOpens() throws {
    let mac = Noise.Key(), me = Noise.Key(), p = Data("p".utf8); func both() throws -> (Noise.Session, Noise.Session, Data) { let k = try Noise.Asker(me: me, mac: mac.publicKey, prologue: p), a = try Noise.answer(k.first, me: mac, prologue: p); return (try k.finish(a.reply).session, a.session, k.first) }
    var (a, b, first) = try both(); let x = try a.send.seal(Data("one".utf8)), y = try a.send.seal(Data("two".utf8)); XCTAssertEqual(try b.get.open(x), Data("one".utf8)); XCTAssertThrowsError(try b.get.open(x), "a repeat"); XCTAssertThrowsError(try b.get.open(y), "and nothing after it")
    (a, b, _) = try both(); _ = try a.send.seal(Data("one".utf8)); XCTAssertThrowsError(try b.get.open(a.send.seal(Data("two".utf8))), "one is missing")
    (a, b, _) = try both(); for i in 0..<19 { var s = b, z = try { var t = a; return try t.send.seal(Data("one".utf8)) }(); z[z.startIndex + i] ^= 1; XCTAssertThrowsError(try s.get.open(z), "bit in \(i)") }
    for i in stride(from: 0, to: 96, by: 5) { var z = first; z[i] ^= 1; XCTAssertThrowsError(try Noise.answer(z, me: mac, prologue: p), "first message, byte \(i)") }
    XCTAssertThrowsError(try Noise.answer(first, me: Noise.Key(), prologue: p), "another Mac"); XCTAssertThrowsError(try Noise.answer(first, me: mac, prologue: Data("q".utf8)), "another room")
    // A repeated hello gets a new lock, which the one who repeats it cannot open.
    var c = try Noise.answer(first, me: mac, prologue: p).session; XCTAssertThrowsError(try c.get.open(x)); XCTAssertThrowsError(try Noise.answer(Data(count: 32) + first.dropFirst(32), me: mac, prologue: p), "a key of nothing"); XCTAssertThrowsError(try Noise.answer(Data(), me: mac, prologue: p))
  }
}
