<p align="center">
  <a href="https://noktoterm.xyz"><img src="docs/readme/banner.webp" alt="Irbis: every click is an agent. The Mac terminal where you point at a problem and get back proof that it is fixed." width="100%"></a>
</p>

<p align="center">
  <a href="https://github.com/irbisapp/irbis/releases/latest"><img src="https://img.shields.io/github/v/release/irbisapp/irbis?style=flat-square&label=release&labelColor=111111&color=e5e5e5" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-e5e5e5?style=flat-square&logo=apple&logoColor=white&labelColor=111111" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20Silicon-native-e5e5e5?style=flat-square&labelColor=111111" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-AppKit-e5e5e5?style=flat-square&logo=swift&logoColor=white&labelColor=111111" alt="Swift and AppKit">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-e5e5e5?style=flat-square&labelColor=111111" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/irbisapp/irbis/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://noktoterm.xyz">Website</a>
  &nbsp;·&nbsp;
  <a href="#get-started">Get started</a>
  &nbsp;·&nbsp;
  <a href="docs/DETAILS.md">Details</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/irbisapp/irbis/issues">Report a problem</a>
</p>

<br>

**Irbis is a Mac terminal for working with coding agents.** Press <kbd>⌘</kbd> <kbd>K</kbd>, point at an error, a file or a button on your page, and say what you want. It becomes its own agent, working in its own copy of your project. You get back a result you can check, and nothing touches your folder until you press Keep.

<p align="center">
  <img src="docs/readme/hero.webp" alt="A test fails in the terminal. The error is picked with Command K, an agent fixes it, and the same test passes." width="100%">
</p>

<p align="center"><sub>Real recordings: real agents, a real project. Waiting is sped up, and a few seconds are cut.</sub></p>

## Works with the agents you already use

<p align="center">
  <img src="docs/readme/agents.webp" alt="Claude Code, Codex, OpenCode, GitHub Copilot, Cursor and Antigravity" width="100%">
</p>

Irbis finds them by itself and uses each tool's own login. It never reads or copies your keys. More agents connect through the [Agent Client Protocol](https://agentclientprotocol.com), marked experimental until one proves a fix on your Mac.

## Point at it, say it, done

No copying errors into a chat, and no explaining where the file is.

| Point at | The agent gets |
|---|---|
| **An error** | The command, its output and its exit code |
| **A file** | The file, or several with <kbd>Shift</kbd> |
| **A button on your page** | Its styles and a picture of it |

<p align="center">
  <img src="docs/readme/point-page.webp" alt="A faint button on a local web page is picked, and an agent turns it into the main button." width="100%">
</p>

## It doesn't say fixed, it proves it

Agents love to say "done". Irbis runs the failing command again, itself, before and after the change, and shows you both exit codes. If it didn't fail before and pass after, Irbis doesn't call it fixed.

<table>
  <tr>
    <td width="50%"><img src="docs/readme/ask.webp" alt="An agent asks before it runs a command. Allow once is pressed."></td>
    <td width="50%"><img src="docs/readme/keep.webp" alt="Keep puts the change in the project, and the test passes there too."></td>
  </tr>
  <tr>
    <td valign="top"><b>It asks first.</b> You see the exact command before a risky one runs. Allow it once, allow it for this agent, or say no.</td>
    <td valign="top"><b>Keep it, or take it back.</b> Keep puts the change in your folder. Undo Keep restores your earlier files byte for byte.</td>
  </tr>
</table>

## Many agents, one window

Claude, GPT, Gemini and DeepSeek on the same project at the same time, each in its own copy. If two of them change the same file, Irbis tells you.

<p align="center">
  <img src="docs/readme/many.webp" alt="Five agents work on five tasks in one list, each with a cub of its own. One asks before it installs a package." width="100%">
</p>

## Every agent has a cub

A wild cat that reads while its agent works, hops when it needs you, smiles when a fix is proven, and sleeps once you decided. One look at the list says how everything is going.

<p align="center">
  <a href="https://noktoterm.xyz/cubs/"><img src="docs/readme/cubs.webp" alt="The eight cubs of Irbis: snow leopard, black panther, tiger, lynx, clouded leopard, cheetah, puma and white tiger." width="100%"></a>
</p>

Make your own in Settings, Cubs: a face, a name, a model, and instructions it follows every time. Prefer it plain? One switch turns them off.

## See both versions, live

Start your web server and Irbis opens the page beside your terminal. **Compare** runs the agent's version next to yours. **Try it** opens it so you can click around.

<p align="center">
  <img src="docs/readme/compare.webp" alt="Two running versions of a dashboard side by side." width="100%">
</p>

## And a real terminal underneath

Native Swift with [Ghostty](https://ghostty.org)'s terminal engine. If you never call an agent, it is still a good place to work.

- **Tabs, splits and search**, with your own font, colors and glass. Or take over the look of Ghostty or iTerm2 with one click
- **Search old conversations:** <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>F</kbd> finds what you and Claude Code, Codex, OpenCode or Copilot said before, and Return goes on with it
- **One key from any app:** a terminal drops down over whatever you are doing. You choose the key in Settings, Shortcuts
- **Drop in files and screenshots**, or paste a picture with <kbd>⌘</kbd> <kbd>V</kbd>, and your agent gets it
- **Your tabs, your keys:** double-click a tab to name it, bring back a closed one with <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd>, and change any shortcut
- **Agents you start by hand:** type `claude`, `codex` or another agent in a terminal, and the Agents list shows if it works or waits for you
- **Projects side by side:** open as many as you like, their terminals keep running, and a dot shows which one waits for you
- **Several windows:** close one and everything in it keeps running, click the Dock icon and it is back
- **What runs keeps running:** update Irbis, quit it or let it crash, and your servers, builds and agents go on. When it opens again, they are where you left them. If you quit while something runs, Irbis asks first
- **Your session comes back:** after an update or a crash your projects, tabs and agent conversations open again by themselves. After quitting, one click on Home does it
- **Agents on your server:** <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>O</kbd> opens tabs on any machine you reach with `ssh`. They go on there when your Mac sleeps or the network drops. Drop a screenshot and it goes to the server, click a `localhost` link and it opens on your Mac. <kbd>⌘</kbd> <kbd>K</kbd> works there as well: Claude Code, Codex or OpenCode runs on the server, and you answer, Keep, commit or open a pull request from your Mac
- **Limits and usage, one click away:** the logos of your agents at the top right open what each one reports
- **Agents that open their own tabs:** with the `irbis` command an agent can start a dev server in a new tab, split its terminal or open another project. You see each command first, and nothing runs without your yes
- **Icons in your prompt** work without installing a font, with the Nerd Fonts symbols built in
- **Everything in <kbd>⌘</kbd> <kbd>P</kbd>:** commands, files, agents and settings
- **Budgets:** set how many tokens a task may use, and Irbis pauses there and asks
- **Redirect:** change an agent's direction while it works, or after
- **Race:** give one task to up to four models, see their results side by side, and keep the best
- **Second opinion:** another model reads the change and leaves notes on the lines. You choose which ones go back to the agent
- **Notes on lines:** click the number of a changed line, write what should be different, and send all your notes back to the agent at once
- **From fix to pull request:** commit with <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd>, push, or open a pull request with the proof already in it. Your name, your hooks, and nothing leaves until you press the button
- **Follow your pull requests:** see their checks and reviews, and give a failed check or a comment to an agent with one click. Or start an agent from a GitHub issue
- **Keep going until green:** let an agent fix a pull request, push and try again until its checks pass. Only when you turn it on for that one, with a limit, and it never merges
- **The rest of git:** click the branch at the top to switch, make a new one or pull (<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>B</kbd>). When two people changed the same lines, you see both versions and pick, or ask an agent
- **Your own Claude setup,** if you turn it on: your skills, `CLAUDE.md` and MCP servers, while every command still asks you
- **Point from Chrome** with the extension that comes with the app
- **Notifications** when an agent is done, stuck or needs you
- **While you were away:** come back to one short list of what finished, failed or needs you
- **In your menu bar:** how many agents need you, with Allow and Deny right there, what works, your servers and your limits

## Opens before you blink

The fastest to open of the seven terminals we tested, and the lightest on memory. Your agents need that memory.

| | Ready to type | Memory, idle | Memory, busy | App size |
|---|--:|--:|--:|--:|
| **Irbis** | **0.14 s** | **39 MB** | **81 MB** | **15 MB** |
| Ghostty | 0.19 s | 190 MB | 245 MB | 67 MB |
| Rex | 0.32 s | 230 MB | 396 MB | 209 MB |
| iTerm2 | 0.48 s | 268 MB | 389 MB | 283 MB |
| Warp | 0.51 s | 401 MB | 434 MB | 881 MB |
| cmux | 0.87 s | 286 MB | 340 MB | 233 MB |
| Orca | 1.78 s | 964 MB | 1,727 MB | 824 MB |

<sub>The middle of at least three rounds, one for Warp. [All results, versions and the script](PERFORMANCE.md)</sub>

## On your phone

<p align="center">
  <img src="docs/readme/phone.webp" alt="Irbis on three iPhones: the list with one agent that needs you, a command waiting for approval with Face ID, and a finished fix with its changed lines." width="100%">
</p>

See the proof on your iPhone, allow a command with Face ID, and keep the fix from the couch. It is a web app for your Home Screen, off until you turn it on. Deleting files, sudo, git push and anything with secrets can only be allowed on your Mac.

Scan a code and it is connected. There is no account and nothing else to install. Messages are encrypted from your Mac to your phone, and the relay in between cannot read them. [How to set it up, and how it works](docs/PHONE.md)

## Get started

**You need** an Apple Silicon Mac with macOS 14 or later, git, and at least one of the agents above, installed and signed in.

1. **[Download Irbis](https://github.com/irbisapp/irbis/releases/latest)**, open the disk image and drag Irbis to Applications. Or with Homebrew: `brew install --cask irbisapp/tap/irbis`
2. Open it. macOS blocks it the first time, because Irbis is not signed with an Apple Developer account yet. Close the warning, go to **System Settings → Privacy & Security**, and press **Open Anyway**.
3. Open a project, run something that fails, and press <kbd>⌘</kbd> <kbd>K</kbd>.

| Shortcut | |
|---|---|
| <kbd>⌘</kbd> <kbd>K</kbd> | Point at something |
| <kbd>⌘</kbd> <kbd>P</kbd> | Find anything |
| <kbd>⌘</kbd> <kbd>L</kbd> | Open the browser |
| <kbd>⌘</kbd> <kbd>/</kbd> | Show every shortcut |

<details>
<summary><b>Build it yourself</b></summary>
<br>

You need Xcode.

```sh
git clone https://github.com/irbisapp/irbis.git
cd irbis/native
./build.sh   # makes build/Irbis.app
./test.sh    # runs the tests
```

</details>

## Good to know

- **Your files:** starting an agent never touches your branch, index, stash or files.
- **Commits and pushes:** Irbis makes one only when you press the button on your Mac, never from the phone. It never force-pushes or adds its own name.
- **Secrets:** `.env` files, keys and credential files are left out of an agent's copy. If one was ever committed, an agent could still find it in git history.
- **Old conversations:** Irbis reads them only while the search is open. It keeps no copy and sends nothing.
- **Updates:** Irbis looks on GitHub every hour. When there is a new version, a white **Update** button appears in the bottom left. Nothing installs until you press it, and only a version signed with Irbis's own key does. You can turn the check off in Settings, Privacy and data.
- **Your code still goes to the AI you choose.** Each agent talks to its own maker, under that maker's terms.
- **It is early.** Expect rough edges, and please tell us with Help, Report a Problem. It shows every word before anything is sent, and you send it yourself from your browser. Or open [an issue](https://github.com/irbisapp/irbis/issues).

[Irbis in detail](docs/DETAILS.md) has all known limits, and exactly what Keep, Toss and the sandbox do.

## License

The code is [MIT](LICENSE). The Irbis name and logo are not part of that license. Other logos belong to their owners, and no company made or endorses Irbis. Ghostty's terminal engine (MIT), Sparkle (MIT), the Geist and Inter fonts (OFL), the Nerd Fonts symbols (MIT, and the licenses of their icon sets), the file logos from Devicon (MIT) and Lucide icons (ISC) keep their own licenses, which come with the app. The mountain photo is by Ansel Adams, public domain.
