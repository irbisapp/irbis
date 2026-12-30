import XCTest
@testable import IrbisCore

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

  // ---- shortcuts ----

  func testShortcutsYouChange() throws {
    let keys = { (o: [String: Any]) in (o["settings"] as! [String: Any])["keys"] as! [String: String] }, words = { (o: [String: Any]) in o["words"] as! [String] }
    let o = try run([prompt, ["cmd", ","], ["wait", 100], ["press", "Shortcuts"], ["settings"],
      ["press", "Shortcut for New Tab"], ["chord", "ctrl+tab"], ["settings"],
      ["press", "Shortcut for Split Right"], ["chord", "ctrl+a"], ["settings"], ["chord", "cmd+f"], ["settings"], ["press", "Use it for Split Right"], ["settings"],
      ["press", "Shortcut for Split Down"], ["key", "escape"], ["press", "Shortcut for Home"], ["key", "delete"], ["settings"], ["key", "escape"], ["wait", 100],
      ["chord", "cmd+t"], ["chord", "ctrl+tab"], prompt, ["chord", "cmd+f"], prompt, ["tabs"], ["chord", "cmd+shift+h"], ["voice-home"],
      ["cmd", ","], ["press", "Reset all shortcuts"], ["settings"], ["key", "escape"], ["chord", "cmd+t"], prompt, ["tabs"]])
    XCTAssertEqual(keys(o[0]), [:]); XCTAssertTrue(words(o[0]).contains("Reopen Closed Tab")); XCTAssertEqual(keys(o[1]), ["New Tab": "ctrl+tab"]); XCTAssertTrue(words(o[2]).contains { $0.contains("⌃A belongs to the programs") }, "\(words(o[2]))"); XCTAssertTrue(words(o[3]).contains("⌘F already belongs to Search."))
    XCTAssertEqual(keys(o[4]), ["New Tab": "ctrl+tab", "Split Right": "cmd+f"]); XCTAssertEqual(keys(o[5]), ["New Tab": "ctrl+tab", "Split Right": "cmd+f", "Home": ""])
    XCTAssertEqual((o[6]["titles"] as! [String]).count, 2, "only the new keys open a tab"); XCTAssertEqual(o[6]["panes"] as? Int, 2); XCTAssertEqual(o[6]["found"] as? String, ""); XCTAssertEqual(o[7]["home"] as? Bool, false, "turned off"); XCTAssertEqual(keys(o[8]), [:]); XCTAssertEqual((o[9]["titles"] as! [String]).count, 3)
  }
  func testYourShortcutsAreThereAtTheNextStart() throws {
    let o = try run([prompt, ["chord", "cmd+e"], prompt, ["chord", "cmd+k"], ["state"], ["tabs"], ["palette"], ["chord", "cmd+p"], ["wait", 100], ["palette"]], setup: { h in let d = h + "/Library/Application Support/dev.rithik.nokto.native"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try #"{"keys":{"New Tab":"cmd+e","Point":"nonsense","Search":"cmd+p"}}"#.write(toFile: d + "/settings.json", atomically: true, encoding: .utf8) })
    XCTAssertEqual(o[0]["point"] as? Bool, false, "what cannot be read is off"); XCTAssertEqual((o[1]["titles"] as! [String]).count, 2); XCTAssertEqual(o.last?["open"] as? Bool, false, "yours win over what Irbis came with")
  }

  // ---- the terminal that drops down ----

  func testTheTerminalThatDropsDownOverAnyApp() throws {
    let o = try run([prompt, ["quick-state"], ["cmd", ","], ["press", "Shortcuts"], ["press", "Shortcut for Quick terminal"], ["chord", "cmd+c"], ["settings"], ["chord", "ctrl+cmd+n"], ["press", "Shortcut for Quick terminal"], ["chord", "ctrl+opt+shift+cmd+0"], ["settings"], ["quick-state"], ["key", "escape"], ["wait", 100],
      ["quick"], ["quick-until", "% ?$"], ["quick-type", "echo $((40+2))\r"], ["quick-until", "\n42\n"], ["quick-state"], ["chord", "cmd+t"], ["wait", 300], ["chord", "cmd+d"], ["wait", 300], ["chord", "cmd+f"], ["quick-state"], ["tabs"],
      // What runs goes on while it is away.
      ["quick-type", "sleep 1; echo do''ne\r"], ["quick"], ["quick-state"], ["wait", 1200], ["quick"], ["quick-until", "\ndone\n"],
      ["chord", "cmd+w"], ["chord", "cmd+w"], ["wait", 200], ["quick-state"], ["chord", "cmd+w"], ["wait", 100], ["quick-state"], ["tabs"], ["chord", "cmd+t"], prompt, ["tabs"],
      ["cmd", ","], ["press", "Shortcut for Quick terminal"], ["key", "delete"], ["settings"], ["quick-state"]])
    let s = { (i: Int) in o[i]["settings"] as! [String: Any] }; XCTAssertEqual(o[0]["shown"] as? Bool, false); XCTAssertEqual(o[0]["listens"] as? Bool, false, "off until you choose a key"); XCTAssertEqual(s(1)["quick"] as? String, ""); XCTAssertTrue((o[1]["words"] as! [String]).contains("Other apps would lose ⌘C. Add ⌥ or ⌃."))
    XCTAssertEqual(s(2)["quick"] as? String, "ctrl+opt+shift+cmd+0"); XCTAssertEqual(o[3]["listens"] as? Bool, true, "macOS gave Irbis the key"); XCTAssertEqual(o[4]["shown"] as? Bool, true); XCTAssertEqual((o[4]["frame"] as! [Double])[2], 0, "right under the menu bar")
    XCTAssertEqual((o[5]["tabs"] as! [String]).count, 2, "the shortcuts are for the terminal in front"); XCTAssertEqual(o[5]["panes"] as? Int, 2); XCTAssertEqual(o[5]["finding"] as? Bool, true); XCTAssertEqual((o[6]["titles"] as! [String]).count, 1, "and not for the window behind it"); XCTAssertEqual(o[7]["shown"] as? Bool, false)
    XCTAssertEqual((o[8]["tabs"] as! [String]).count, 1); XCTAssertEqual(o[9]["shown"] as? Bool, false, "the last terminal is only put away"); XCTAssertEqual((o[9]["tabs"] as! [String]).count, 1); XCTAssertEqual((o[10]["titles"] as! [String]).count, 1); XCTAssertEqual((o[11]["titles"] as! [String]).count, 2); XCTAssertEqual(o[13]["listens"] as? Bool, false)
  }

  // ---- the look of another terminal ----

  func testTheLookOfGhosttyIsTakenOver() throws {
    let s = { (o: [String: Any]) in o["settings"] as! [String: Any] }
    let o = try run([prompt, ["cmd", ","], ["wait", 100], ["press", "Appearance"], ["settings"], ["press", "Take over the look of Ghostty"], ["wait", 100], ["settings"], ["update-state"], ["choose", "Colors", "Irbis"], ["settings"], ["choose", "Colors", "Ghostty"], ["settings"], ["key", "escape"], ["type", "printf '\\e[31mred\\n'"], ["key", "return"], ["until", "\nred"]], setup: { h in
      for (n, t) in [("config", "theme = Mine\nfont-family = Menlo\nfont-size = 15\ncursor-style = underline\n"), ("themes/Mine", "palette = 1=#ff0011\nforeground = #eeeeee\n")] { let f = h + "/.config/ghostty/" + n; try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try t.write(toFile: f, atomically: true, encoding: .utf8) } })
    XCTAssertEqual(s(o[0])["font"] as? String, "Geist Mono"); XCTAssertEqual(s(o[1])["font"] as? String, "Menlo"); XCTAssertEqual(s(o[1])["fontSize"] as? Double, 15); XCTAssertEqual(s(o[1])["cursor"] as? String, "Underline"); XCTAssertEqual(s(o[1])["colors"] as? String, "Ghostty"); XCTAssertEqual(o[1]["style"] as? Int, 2); XCTAssertEqual(o[2]["toast"] as? String, "Irbis has Ghostty's colors and font now")
    XCTAssertEqual(s(o[3])["colors"] as? String, "Irbis"); XCTAssertEqual(s(o[4])["colors"] as? String, "Ghostty", "it stays in the list")
  }

  // ---- old conversations ----

  func testAnOldConversationIsFoundAndGoesOn() throws {
    let base = NSTemporaryDirectory() + "nokto-app-" + UUID().uuidString, shop = base + "/shop", data = base + "/data", fm = FileManager.default, id = "55555555-aaaa-4000-8000-000000000006", gone = "55555555-aaaa-4000-8000-000000000007"; defer { try? fm.removeItem(atPath: base) }
    let talk = { (dir: String, said: String) in ["user", "assistant"].map { r in String(decoding: try! JSONSerialization.data(withJSONObject: ["type": r, "cwd": dir, "message": ["role": r, "content": [["type": "text", "text": said + " " + r]]]] as [String: Any]), as: UTF8.self) }.joined(separator: "\n") + "\n" }
    for (n, t) in [("bin/claude", "#!/bin/sh\necho \"claude started [$*] in $(basename $PWD)\"\ncat\n"), (".zshrc", "PROMPT='%% '\npath=($HOME/bin $path)\n"), ("shop/a.txt", ""), ("blog/b.txt", ""), ("data/claude/projects/p/\(id).jsonl", talk(base + "/blog", "purple parrots")), ("data/claude/projects/p/\(gone).jsonl", talk(base + "/away", "green geese"))] { let f = base + "/" + n; try fm.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try t.write(toFile: f, atomically: true, encoding: .utf8) }
    chmod(base + "/bin/claude", 0o755)
    let o = try run([prompt, ["chord", "opt+cmd+f"], ["talks"], ["type", "geese"], ["talks"], ["key", "return"], ["wait", 100], ["update-state"], ["cmd", "p"], ["type", "purple parrots"], ["wait", 200], ["key", "return"], ["talks"], ["key", "return"], ["until", "claude started \\[--resume \(id)\\] in blog"], ["state"]], env: ["HOME": base, "NOKTO_DATA": data, "NOKTO_PROJECT": shop])
    let t = { (i: Int) in o[i]["talks"] as! [[String]] }; XCTAssertEqual(t(0).count, 2); XCTAssertEqual(t(1).map { $0[0] }, ["green geese user"]); XCTAssertTrue((o[2]["toast"] as? String ?? "").hasPrefix("Its folder is gone"), "\(o[2])"); XCTAssertEqual(t(3).map { $0[1] }, ["purple parrots user"]); XCTAssertEqual(o[4]["project"] as? String, "blog")
  }
}
