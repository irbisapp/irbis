import XCTest
@testable import NoktoCore

/// Terminals on a server. The server is another home folder on this Mac, behind a stand-in for ssh.
final class FarTests: XCTestCase {
  func testNamesFromTheConfig() {
    XCTAssertEqual(Remote.known("Host box\n  HostName 10.0.0.1\n  IdentityFile ~/.ssh/key\nhost=web1 web2 *.example.com !no # Host other\n\tHost \"quoted\"\nMatch host x\nHostName y\nHost box -bad\n"), ["box", "web1", "web2", "quoted"])
    for n in ["box", "me@box.example.com", "me@box:2222", "[::1]:22"] { XCTAssertTrue(Remote.fine(n), n) }; for n in ["", "-oProxyCommand=x", "a b", "a;b", "$(x)", "a/b", "b\u{f6}x", "a\nb"] { XCTAssertFalse(Remote.fine(n), n) }
    XCTAssertEqual(["box", "me@box:2222", "[::1]:22", "::1", "box:x"].map(Remote.target), ["box", "ssh://me@box:2222", "ssh://[::1]:22", "::1", "box:x"])
    XCTAssertEqual(Remote.name(Remote.room("me@box")), "me@box"); XCTAssertNil(Remote.name("/Users/x/ssh"))
  }
  func testWhatTheHelperTells() {
    func say(_ f: inout Far, _ m: String) -> Bool { f.hear(m[...]) }; func runs(_ s: String) -> String { "runs;" + Data(s.utf8).base64EncodedString() }
    var f = Far(); XCTAssertNil(f.sign("box")); XCTAssertTrue(say(&f, "state;on")); XCTAssertNil(f.sign("box")); XCTAssertFalse(say(&f, "state;on")); XCTAssertFalse(say(&f, "state;nonsense")); XCTAssertFalse(say(&f, "runs;%%%")); XCTAssertFalse(say(&f, ""))
    XCTAssertTrue(say(&f, runs("0\0/home/me\0"))); XCTAssertNil(f.program); XCTAssertEqual(f.folder, "/home/me"); XCTAssertNil(Guest.find(f, before: nil))
    XCTAssertTrue(say(&f, runs("41\0/srv\0node\u{1f}/usr/local/bin/claude\0"))); let g = Guest.find(f, before: nil); XCTAssertEqual(g?.logo, "claude-acp"); XCTAssertEqual(g?.far, true); XCTAssertEqual(Guest.find(f, before: g), g, "it is the same one, not a new one each time"); XCTAssertEqual(g?.talk(claude: "/nowhere", copilot: "/nowhere").id, nil)
    XCTAssertTrue(say(&f, "state;lost;Connection refused")); XCTAssertEqual(f.sign("box"), "The connection to **box** is gone. Trying again. Connection refused"); XCTAssertTrue(say(&f, "state;connecting")); XCTAssertEqual(f.sign("box"), "Connecting to **box** again")
  }
  /// Only the helper that Nokto started can say how the connection stands.
  func testOnlyTheKeyCounts() throws {
    let s = Session(cols: 40, rows: 5); s.feed("\u{1b}]633;N;x;state;lost\u{7}hello"); XCTAssertNil(s.far)
  }
}
