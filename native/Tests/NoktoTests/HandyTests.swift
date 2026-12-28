import XCTest
@testable import NoktoCore

/// Dropping, pasting, naming and bringing back, in the real window.
extension AppTests {
  func testFilesAndPicturesArriveAsPaths() throws {
    let o = try run([prompt, ["type", "print -rl -- "], ["drop", "/tmp/a b.png", "/tmp/it's.txt"], ["key", "return"], ["until", "/tmp/a b.png\n/tmp/it's.txt\n"], prompt, ["type", "file -b "], ["drop", "picture"], ["key", "return"], ["until", "PNG image data, 4 x 4"], prompt, ["type", "file -b "], ["board-picture"], ["cmd", "v"], ["key", "return"], ["until", "(PNG image data, 4 x 4(.|\n)*){2}"], prompt, ["type", "echo "], ["board-files", "/tmp/c d"], ["cmd", "v"], ["key", "return"], ["until", "\n/tmp/c d\n"], prompt, ["drop", "text", "echo sum $((40+2))"], ["key", "return"], ["until", "sum 42"],
      ["cmd", ","], ["wait", 200], ["drop", "/tmp/x"]])
    XCTAssertEqual(o[0]["takes"] as? Bool, true); XCTAssertEqual(o[0]["marked"] as? Bool, true); XCTAssertEqual(o[1]["left"] as? Bool, true, "the mark goes with the drop"); XCTAssertEqual(o[o.count - 2]["takes"] as? Bool, false, "nothing lands behind the settings")
  }
  func testTextWithLineBreaksIsAskedAboutAlsoWhenDropped() throws {
    let o = try run([["until", "%"], ["type", "bash --noprofile --norc"], ["key", "return"], ["until", "\\$ ?$"], ["drop", "text", "echo one\necho two\n"], ["wait", 300], ["text"], ["sheet", "Cancel"], ["wait", 200], ["text"]], env: ["BASH_SILENCE_DEPRECATION_WARNING": "1"]); XCTAssertEqual(o[2]["sheet"] as? Bool, true); XCTAssertFalse((o[3]["text"] as! String).contains("echo one"))
  }
  func testATabKeepsTheNameYouGiveIt() throws {
    let t = { (o: [String: Any]) in o["titles"] as! [String] }
    let o = try run([prompt, ["choose-menu", "Rename Tab…"], ["wait", 100], ["type", "server"], ["key", "return"], ["wait", 80], ["tabs"], ["type", "cd /tmp"], ["key", "return"], ["wait", 200], ["tabs"], ["cmd", "t"], prompt, ["tabs"], ["tab-name", 1], ["type", "never"], ["key", "escape"], ["tabs"], ["tab-name", 0], ["type", " "], ["key", "return"], ["tabs"], ["type", "echo he''re"], ["key", "return"], ["until", "here"]])
    XCTAssertEqual(t(o[0]), ["server"]); XCTAssertEqual(t(o[1]), ["server"], "it does not follow the folder"); XCTAssertEqual(t(o[2])[0], "server"); XCTAssertEqual(t(o[3]), t(o[2]), "Escape changes nothing"); XCTAssertEqual(t(o[4])[0], "tmp", "an empty name gives the automatic one back")
  }
  func testAClosedTabComesBack() throws {
    let o = try run([prompt, ["choose-menu", "Reopen Closed Tab"], ["update-state"], ["cmd", "t"], prompt, ["type", "cd /usr/share"], ["key", "return"], ["wait", 200], ["cmd", "d"], prompt, ["type", "cd /usr/lib"], ["key", "return"], ["wait", 200], ["tab-name", 1], ["type", "mine"], ["key", "return"], ["tabs"], ["press", "Close mine"], ["wait", 200], ["tabs"], ["cmd", "T"], prompt, ["wait", 200], ["tabs"], ["type", "pwd"], ["key", "return"], ["until", "/usr/(share|lib)\n"],
      // One half of a split, by typing exit.
      ["type", "exit"], ["wait", 1200], ["key", "return"], ["wait", 400], ["tabs"], ["cmd", "T"], prompt, ["tabs"],
      // The only tab, and the empty one that took its place.
      ["press", "Close mine"], ["wait", 100], ["type", "cd /usr/bin"], ["key", "return"], ["wait", 200], ["cmd", "w"], prompt, ["wait", 200], ["tabs"], ["cmd", "T"], prompt, ["type", "pwd"], ["key", "return"], ["until", "/usr/bin\n"], ["tabs"]])
    XCTAssertEqual(o[0]["toast"] as? String, "There is no closed tab to bring back"); let t = { (i: Int) in o[i]["titles"] as! [String] }, n = { (i: Int) in o[i]["panes"] as! Int }
    XCTAssertEqual(t(1)[1], "mine"); XCTAssertEqual(n(1), 2); XCTAssertEqual(t(2).count, 1); XCTAssertEqual(t(3)[1], "mine"); XCTAssertEqual(n(3), 2, "with its splits"); XCTAssertEqual(o[3]["active"] as? Int, 1); XCTAssertEqual(n(4), 1); XCTAssertEqual(n(5), 2)
    XCTAssertEqual(t(6).count, 1); XCTAssertEqual(t(7).count, 1, "the empty terminal makes room"); XCTAssertEqual(t(7), ["bin"])
  }
}
