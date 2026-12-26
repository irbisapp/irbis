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

## On your phone

See and answer your agents from your iPhone. It is a web app for the Home Screen. There is no account and no App Store. It is off until you turn it on.

There are two ways to connect, in Settings, Phone:

- **Relay.** Nothing to install. A small server passes locked messages between your Mac and your phone, and cannot read them. **It is not open yet, so this choice is hidden for now.** Its code is in `relay/`.
- **Tailscale.** Your own network, no server of Nokto's. Install [Tailscale](https://tailscale.com) on the Mac and the iPhone with the same account. In its admin page, under DNS, turn on MagicDNS and HTTPS Certificates. Nokto asks before it adds its address to Tailscale.

Then:

1. Scan the code with the iPhone's camera, add the page to the Home Screen, and open it from there. The code works once, for 2 minutes. The Mac asks you to confirm a number.
2. Set up Face ID. Allow, Keep and new tasks ask for it every time.

What it does: shows agents live, with proof, changes and steps. Allow once, Deny, Stop, Keep, Toss and Undo Keep. A chat with every agent, also in the Mac's details panel. New tasks in projects you already opened in Nokto. Photos, for models that can look at them. Notifications that never contain code, commands or file names.

What to know:

- The Mac has to be awake, with Nokto open.
- With Tailscale, Nokto listens only on 127.0.0.1. Tailscale adds HTTPS and lets in only your own devices. Nokto checks that the login is yours, and refuses to run when Tailscale's Funnel would put the address on the open internet.
- With HTTPS on, Tailscale puts the name of your Mac in a public list of certificates. Rename the Mac in Tailscale first if its name says too much.
- Remove cuts one phone off at once, and Cut off all does it for every phone. While the switch is off, nothing listens and nothing connects.
- Deleting files, sudo, git push and anything that touches secrets can only be allowed on the Mac. So can commands Nokto cannot read for sure. It cannot see inside a script: `npm test` can do whatever the project's tests do.
- What goes to the phone has likely secrets hidden, by the same filter as everywhere else. It works by pattern, so it can miss one.
- There is no "always allow", no terminal and no file browser on the phone. A message is only text for the agent. "Yes" in the chat approves nothing.
- A message sent while an agent works waits until that run ends, and says "Queued".
- Pictures of a page before and after are not shown on the phone, because the filter cannot read pictures.
- If Nokto crashes, Tailscale can keep the address until Nokto starts again. Nothing answers there in the meantime.

### The relay

Messages are locked on one side and opened on the other with the [Noise protocol](https://noiseprotocol.org) (`Noise_IK_25519_AESGCM_SHA256`), with Apple's CryptoKit on the Mac and the browser's own cryptography on the phone. The Mac's key is in the code you scan, after the `#`, which browsers never send to a server. A repeated, old, missing or changed message ends the connection.

It can see: the internet addresses of the Mac and the phone, a random name for the Mac, when they are connected and how many phones, when messages pass and how big they are, and the browser version when the page loads. It cannot see code, chats, commands, names of projects or files, or the key. It keeps no messages and writes no logs.

It also serves the phone's page. Whoever controls that server could change the page, and a changed page could read what the phone shows. Tailscale avoids this, because there the page comes from your own Mac. Nokto keeps its own key in its data folder, in a file only your user can read.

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
