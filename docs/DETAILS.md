# Irbis in detail

## Keep and Toss

- **Keep** puts the change in your folder, without staging or committing. If any file no longer fits, nothing changes at all.
- **Undo Keep** restores the earlier files byte for byte, unless one of them changed since.
- **Toss** removes only that agent's copy. The diff stays in Irbis's data folder for 7 days. Bring it back from Settled.
- Starting an agent never touches your branch, index, stash or files. Irbis adds refs under `refs/irbis/`.

## Race

Press the trophy when you point at something, and pick up to four models. Each works in its own copy, from the same files. **Side by side** shows their proof, check, size, tokens and time next to each other. **Keep this one** puts that change in your folder and tosses the others. Every agent of a race uses its own plan or tokens.

## Notes on lines

Move the mouse over a changed line and its number becomes a plus. Click it, write your note and press Return. A click on a note changes it, the x takes it away. Notes wait until you send them, also when you quit.

- **On an agent's change:** Send gives the agent all notes with their file, line and code. A Redirect or a message takes them along.
- **On your own changed files:** Send puts the notes into the agent that runs in your terminal, and you press Return there yourself. Without one, a new agent gets them.

**Second opinion** on a finished change lets another model read it. It cannot edit. What it finds becomes notes on the lines, with its name. Remove the ones you do not agree with and send the rest to the agent.

## Commit and pull request

Commit is in the Files list, on a kept change, and under File (<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd>). Tick the files, write a title, and choose what happens after the commit: nothing, a push, or a push and a pull request. A line above the button says where it goes.

- It is a normal `git commit`: your name, hooks and signing key. What you had staged and did not tick stays staged. When a hook says no, you see what it wrote and everything is as it was.
- **Pull request** on a finished change sends it without your folder. Irbis commits it in a copy, on top of the main branch if it fits there. Your files, branch and staged files stay as they are.
- The title and text come from what the agent wrote, and from what Irbis ran itself, such as "`npm test` failed before this change (exit 1) and passes after it (exit 0)". You can change all of it. Nothing says which tool made it.
- With GitHub's `gh` signed in, Irbis opens the pull request through it and never sees its key. Without it, your browser opens with the form filled in. On GitLab that is a merge request.
- Files that may hold secrets are not ticked. If a line looks like a real key, Irbis names it and asks again. It works by pattern, so it can miss one.
- Irbis never force-pushes. If a push fails the commit stays, and the next try does only the rest.

## Follow pull requests

With GitHub's `gh` signed in, your open pull requests of a project are in the Agents list, with their checks and reviews. They are also in the menu bar and on the first screen. Irbis asks GitHub every five minutes, and every minute while checks run. Turn it off in Settings.

- Click one to read the failed checks and the open comments. **Ask an agent to fix it** gives them to an agent that starts from the code of the pull request.
- When it is done you read the change, and **Push to #12** adds it to the same pull request. Irbis never forces a push.
- **Keep going until green** repeats that by itself, for this one pull request and only after you say so. It fixes, pushes and waits for the checks, up to 3 or 5 tries or your token limit. This is the one place where Irbis pushes without asking each time. It never merges. It stops when the fix changes the checks themselves, when there is a conflict, and when you press Stop.
- What others wrote is handed over as text to read, not as orders. The agent still asks before every command.
- **File, Start from an Issue** lists the open issues of the project. The agent gets the one you pick, and the pull request closes it.

This works with GitHub only. On GitLab you still get a commit, a push and the form for a merge request.

## Branches, pull and conflicts

Click the branch in the top bar, or press <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>B</kbd>. You get your branches, the newest first, then those that are only on the server. Type a name that does not exist to make a new branch.

- **Switching** takes edits you did not commit along when they fit. When git would write over something, it stays where it is and tells you which files.
- **Pull** (<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>L</kbd>) follows your git settings for merge or rebase. Without a setting it merges. **Fetch** only looks what is new.
- **Conflicts** open a panel by themselves. For each file you see what you have and what they have at the first place, and keep yours, take theirs, or open the file and fix it. **Ask an agent** lets one solve them in its copy, and Keep brings that into your folder. **Stop** puts everything back as it was before.
- In a rebase git swaps the words "ours" and "theirs". Irbis does not: Mine is always your work.

## Your own Claude setup

In Settings, Agents, off until you turn it on. Agents on Claude Code then get your skills, your own `CLAUDE.md` and your MCP servers.

- Every command, web page and MCP tool still asks you, whatever your settings allow. Only plain reading, such as `ls` or `git status` inside the agent's copy, needs no question.
- Your hooks stay off, because a hook can say yes in your place. So do commands that run inside a skill.
- MCP servers are programs of yours. They run as you, outside the agent's copy, so read what a tool wants before you allow it. Those questions can only be answered on your Mac, not from the phone.
- Agents that only read get your `CLAUDE.md` and nothing else.

## While you were away

When you come back after ten minutes or more, one card shows what finished, what failed and what needs you. Click a line to open it. If nothing happened, nothing comes.

## In the menu bar

While Irbis is open, its mark is in the menu bar with the number of agents that need you. The menu shows the command they want to run, with Allow Once and Deny below it. A command too long to read there can only be decided in the window. Below that are agents that work, changes to review, your servers and whether they are connected, and your limits. Turn it off in Settings, Notifications.

## Web pages

- Start your web server in the terminal and Irbis offers to open it beside it. ⌘L opens the browser at any time. ⌘K works on the page: pick a button or a console error.
- After a change the card shows the same element before and after. **Try it** opens the agent's version, **Compare** puts it next to yours. Irbis calls something fixed only when a check it can repeat passes.
- Only pages on this Mac open without asking. The browser shares nothing with your real one.
- Agents have a page of their own, through `irbis browser`. They cannot reach yours, and Irbis asks before they open another site or send anything to one.

### From Chrome

Settings, Browser, Set up. Drag the folder it shows onto `chrome://extensions` (with Developer mode on) and type the code. After that the Irbis button in Chrome, or ⇧⌘K, lets you point at something and send it here. It only works on pages on this Mac, unless you allow a site.

## Old conversations

Agents, Search Conversations (<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>F</kbd>) looks through what you and your agents said in Claude Code, Codex, OpenCode and Copilot, in every project. All your words have to be in a conversation. The ones that have them close together come first.

Return opens the conversation's folder and continues it in a new tab with the agent's own command, such as `claude --resume`. If it is already open in a terminal, Irbis goes there instead.

Irbis reads the files these tools keep on your Mac, only when you open the search, and forgets them when you close it. It changes nothing, keeps no copy and sends nothing. What tools printed is left out, and likely secrets are hidden in the list. Agents cannot use this search. Cursor and Antigravity are not in it yet.

## The look of your other terminal

Settings, Appearance, Take over a look reads the settings of Ghostty or iTerm2 (its default profile) and uses the text colors, font, size, line height and cursor. The background stays Irbis's own see-through window. Nothing changes in the other terminal, and later changes there do not follow by themselves. Click again to take them over.

## The terminal that drops down

Choose a key for it in Settings, Shortcuts. It works in every app and needs no permission from macOS. The terminal has its own tabs and splits, and what runs in it keeps running while it is hidden. After you quit Irbis it starts empty.

## Terminals that keep running

A small helper, `irbis-keep`, holds your terminals while Irbis is closed. It is part of the app, runs only as you, and opens no network port. After an update or a crash the terminals go on by themselves. When you quit while something runs, Irbis asks: Keep Running, Stop, or Cancel. Settings has a fixed answer if you want one.

While Irbis is closed, the helper keeps the last 4 MB each terminal prints. Older output is left out, and the program is never held up. Terminals end when you log out or restart the Mac.

## Terminals on a server

File, Connect to a Server (<kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>O</kbd>) lists the names in your `~/.ssh/config`. You can also type `you@address` or `you@address:port`. Irbis uses the `ssh` on your Mac with your own settings and keys. It never reads a key or a password: `ssh` asks you itself.

The first time, Irbis asks if it may put a small helper on the server, `~/.nokto/keep-2`, about 0.3 MB. It needs no admin rights, opens no port and runs only as you. With it, terminals go on when you close Irbis, your Mac sleeps or the connection breaks. Press S to go on without it, as plain `ssh`. The helper runs on Linux (x86-64 and ARM) and on Macs with Apple silicon. With zsh, or bash 4.4 and newer, your shell there also tells Irbis which command ran and how it ended, so you can point at an error. Your start files are read as always and never edited.

- Closing a tab ends that terminal on the server. Closing the server in Irbis, or quitting, leaves everything running there.
- When the connection breaks, a line says so and Irbis tries again. What you type meanwhile is not sent.
- Files you drop or paste, up to 50 MB each, are copied to `~/.nokto/files`. The next time you send one, copies older than a week are deleted.
- A click on a `localhost` link opens that port through the connection, only for your Mac. The server has to allow it (`AllowTcpForwarding`).
- To see or end what runs there without Irbis: `~/.nokto/keep-2 list` and `~/.nokto/keep-2 end ID`. To remove it all, end the terminals and delete `~/.nokto`.

The file list beside the terminal follows you: `cd` into a project and you see its files, what changed since the last commit, and the change of each file. Click a line number to write a note, then send the notes to an agent, or copy them. Irbis looks again every few seconds while you look at it. It needs `git` and `find` on the server.

### Agents on a server

<kbd>⌘</kbd> <kbd>K</kbd> works there too, in any folder with a git repository. Point at an error or a file and say what should happen.

- The agent runs on the server, with the Claude Code, Codex or OpenCode (2.0 or newer) and the login you have there. Irbis never sees that login. The same tool has to be signed in on your Mac as well, because the list of models comes from there.
- It works in its own copy under `~/.nokto/work`. Files that may hold secrets stay out of it. **Keep** puts the change in your folder there, if it still fits. **Toss** removes the copy.
- Every command that does more than read asks you, on your Mac, in the menu bar or on your phone. An allowed command runs on the server as you, and nothing there keeps it inside the copy, so read it first.
- The project's own check runs there after a yes. So does the command you pointed at, before the change and after it, as proof.
- **Commit**, push and **Pull request** work there with the git name, hooks and keys of the server. The pull request itself is opened from your Mac.
- When the connection breaks, the agent stops. **Resume** goes on where it was, with its files.

Not there yet: other agents, and Try it and Compare for web pages.

## Reporting a problem

Help, Report a Problem shows the whole report as text you can change: versions, a few facts about your Mac and, after a crash, where in Irbis it happened. No code, paths, commands or names of projects. Irbis sends nothing itself. The button opens GitHub in your browser, and you send it there.

## The `irbis` command

`irbis folder` opens a folder. It works in Irbis's own terminals. For other terminals, link it once:

```sh
ln -s /Applications/Irbis.app/Contents/Resources/bin/irbis /usr/local/bin/irbis
```

## Known limits

- `.env` files, keys and credential files are left out of an agent's copy. If one was committed, an agent could still find it in git history.
- Hooks and allow rules from your Claude settings are never used in Irbis runs, also not with your own Claude setup turned on. The project `CLAUDE.md` always is.
- Codex runs in its own sandbox: it can write only in its copy and has no network. When the sandbox blocks a command, Irbis asks you. If you allow it, Irbis runs it outside the sandbox and gives Codex the output. Your Codex settings and rules are not loaded.
- Agents you add in Settings, Agents speak the Agent Client Protocol. They work in their own copy and Irbis runs the proof. A macOS sandbox keeps them from changing your projects. It also closes `.env` files, keychains, most of `~/Library` and the hidden folders of your home, except the agent's own login and the tools and caches a project needs. They can still read your other files and use the network, they load their own settings, and they decide themselves when to ask. They say "experimental" until one of their fixes is proven on your Mac.
- The Commit panel takes whole files, not single lines of one. It does not pull, merge or solve conflicts.
- A hook that needs files git ignores may not run for a pull request made from an agent's change, because its copy has only `node_modules` besides the files of the project.
- Claude may run simple file commands inside its own copy (`touch`, `mkdir`) without asking.
- The check runs the tests related to the change when the project uses plain `node --test`, Vitest or Jest. The card shows the exact command.
- A picture you paste, or a screenshot you drop before macOS has saved it, is kept as a file in a temporary folder that only you can read. macOS empties it by itself.
- When your session comes back, agents in terminals continue the same conversation: Claude Code, Codex, OpenCode and Copilot by its number, Cursor its newest one in that folder. Antigravity opens its own list, because it does not say which conversation was open. If a terminal ended meanwhile, for example because the Mac restarted, the command that ran in it is not started again.
- The panel at the top right shows only what a tool reports itself. Claude Code and Codex report limits, OpenCode what it used, Cursor your plan. Copilot and Antigravity report nothing.
- macOS hides the environment of its own binaries, so a detached system process is tracked by its parent. If Irbis itself is force-killed, one could survive.
- Irbis records the commands you run in its zsh terminals (folder, exit code, times, commit, lockfile hash) in its local database, with likely secrets hidden. The filter works by pattern, so it can miss one. Start a command with a space to leave it out.
- Up to version 0.1.2 the sandbox for added agents limited writing, but not reading: they could read secret files too. Update to 0.1.3 or later.

## Logos

Logos only label the model that is running. No company made or endorses Irbis.

| Logo | Official source |
|---|---|
| Claude | anthropic.com/press-kit, "Claude Spark - Clay.svg" |
| OpenAI | openai.com/brand, "OAI_OpenAI-Blossom_White.svg". Its built-in clear space is cropped at 16px, the mark is unchanged |
| Gemini | gstatic.com/lamda/images, Gemini sparkle |
| DeepSeek | deepseek.com favicon, converted to PNG |
| MiniMax | github.com/MiniMax-AI/MiniMax-01, figures/minimax.svg |
| Copilot, Cursor, OpenCode, Antigravity and other added agents | cdn.agentclientprotocol.com, the official ACP registry. One color each, drawn in light gray |

## Run the old prototype

The first version of Irbis was an Electron app, in `src/`. It is finished and no longer changed. It needs Node.

```sh
npm install
npm start
```
