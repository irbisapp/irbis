# Nokto

Every click is an agent. Point at something, say what you want, and it becomes its own agent. Review results as cards.

**Status:** the real app is native Swift, in `native/`. The Electron app in `src/` was the prototype and is finished.

## Get the app

**[Download Nokto](https://github.com/nokto-app/nokto/releases/latest)**, open the disk image and drag Nokto to Applications.

The app is not signed with an Apple Developer account yet, so macOS blocks it the first time. Open it once, close the warning, then go to System Settings, Privacy & Security, and press **Open Anyway**.

You need an Apple Silicon Mac with macOS 14 or later, git, and at least one agent, installed and signed in: Claude Code, Codex, OpenCode, GitHub Copilot, Cursor or Antigravity. Nokto finds them by itself.

### Build it yourself

Needs Xcode.

- `native/build.sh` makes `native/build/Nokto.app`
- `native/dmg.sh` makes the disk image

`nokto folder` opens a folder. It works in Nokto's own terminals. For other terminals, link it once: `ln -s /Applications/Nokto.app/Contents/Resources/bin/nokto /usr/local/bin/nokto`.

## Run the old prototype

Needs Node too.

```sh
npm install
npm start
```

## The loop

1. Press ⌘K. Errors in the terminal, selected text, and files get a thin outline. White corner brackets mark the one you're pointing at.
2. Pick one with the mouse, or arrows and Enter. Shift adds more.
3. Say what should happen, or pick a suggestion. Tab changes the model. Enter starts it.
4. The agent works in its own copy of your files. Its card shows progress and asks before risky commands.
5. Nokto runs your project's check itself and shows the real exit code. Then Keep, Redirect or Toss.

## Web pages

- Start your web server in the terminal and Nokto offers to open it beside it. ⌘L opens the browser at any time. ⌘K works on the page: pick a button or a console error.
- After a change the card shows the same element before and after. **Try it** opens the agent's version, **Compare** puts it next to yours. Nokto calls something fixed only when a check it can repeat passes.
- Only pages on this Mac open without asking. The browser shares nothing with your real one.
- Agents have a page of their own, through `nokto browser`. They cannot reach yours, and Nokto asks before they open another site or send anything to one.

### From Chrome

Settings, Browser, Set up. Drag the folder it shows onto `chrome://extensions` (with Developer mode on) and type the code. After that the Nokto button in Chrome, or ⇧⌘K, lets you point at something and send it here. It only works on pages on this Mac, unless you allow a site.

⌘/ shows every shortcut. ⌘P finds every command, file, agent and setting.

## Keep and Toss

- **Keep** puts the change in your folder, without staging or committing. If any file no longer fits, nothing changes at all.
- **Undo Keep** restores the earlier files byte for byte, unless one of them changed since.
- **Toss** removes only that agent's copy. The diff stays in Nokto's data folder for 7 days. Bring it back from Settled.
- Starting an agent never touches your branch, index, stash or files. Nokto adds refs under `refs/nokto/`.

## Known limits

- `.env` files, keys and credential files are left out of an agent's copy. If one was committed, an agent could still find it in git history.
- Your personal Claude settings, hooks, skills and MCP servers are not loaded in Nokto runs. The project `CLAUDE.md` is.
- Codex runs in its own sandbox: it can write only in its copy and has no network. When the sandbox blocks a command, Nokto asks you. If you allow it, Nokto runs it outside the sandbox and gives Codex the output. Your Codex settings and rules are not loaded.
- Agents you add in Settings, Agents speak the Agent Client Protocol. They work in their own copy and Nokto runs the proof. A macOS sandbox lets them write only in that copy, in temporary folders, in `~/Library`, and in the hidden folders of your home where tools keep their settings, not in your projects. They can still read your files and use the network, they load their own settings, and they decide themselves when to ask. They say "experimental" until one of their fixes is proven on your Mac.
- Claude may run simple file commands inside its own copy (`touch`, `mkdir`) without asking.
- The check runs the tests related to the change when the project uses plain `node --test`, Vitest or Jest. The card shows the exact command.
- macOS hides the environment of its own binaries, so a detached system process is tracked by its parent. If Nokto itself is force-killed, one could survive.

- Nokto records the commands you run in its zsh terminals (folder, exit code, times, commit, lockfile hash) in its local database, with likely secrets hidden. The filter works by pattern, so it can miss one. Start a command with a space to leave it out.

## Logos

Logos only label the model that is running. No company made or endorses Nokto.

| Logo | Official source |
|---|---|
| Claude | anthropic.com/press-kit, "Claude Spark - Clay.svg" |
| OpenAI | openai.com/brand, "OAI_OpenAI-Blossom_White.svg". Its built-in clear space is cropped at 16px, the mark is unchanged |
| Gemini | gstatic.com/lamda/images, Gemini sparkle |
| DeepSeek | deepseek.com favicon, converted to PNG |
| MiniMax | github.com/MiniMax-AI/MiniMax-01, figures/minimax.svg |
| Copilot, Cursor, OpenCode, Antigravity and other added agents | cdn.agentclientprotocol.com, the official ACP registry. One color each, drawn in light gray |

## License

[MIT](LICENSE). The logos belong to their owners. Ghostty's terminal engine (MIT), the Geist and Saira fonts (OFL) and Lucide icons (ISC) keep their own licenses, which come with the app.
