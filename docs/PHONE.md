# Irbis on your phone

> This is how it works from version 0.1.4 on. Version 0.1.3 used Tailscale instead: update, turn the phone on again and pair it again.

See and answer your agents from your iPhone. It is a web app for the Home Screen. There is no account, no App Store and nothing to install. It is off until you turn it on.

1. On the Mac, open Settings, Phone, and turn it on. A code shows up.
2. Scan it with the iPhone's camera, add the page to the Home Screen, and open it from there. The code works once, for 2 minutes. The phone then shows a number, and the Mac asks which of three it is. A wrong one turns the phone away.
3. Set up Face ID. Allow, Keep and new tasks ask for it every time.

What it does: shows agents live, with proof, changes and steps. When Irbis tried two answers to a question, both are there to compare, and you take one, or change your mind, without Face ID. Nothing is in your project before Keep, and Keep asks for it. Allow once, Deny, Stop, Keep, Toss and Undo Keep. A chat with every agent, also in the Mac's details panel. New tasks in projects you already opened in Irbis. Photos, for models that can look at them. Notifications that never contain code, commands or file names.

What to know:

- The iPhone needs iOS 17 or newer. The Mac has to be awake and online, with Irbis open.
- The code holds the key to your Mac. Do not send a picture of it to anyone, or show it in a call.
- Remove cuts one phone off at once, and Cut off all does it for every phone. While the switch is off, nothing connects. The Mac never opens a port for this.
- Deleting files, sudo, git push and anything that touches secrets can only be allowed on the Mac. So can commands Irbis cannot read for sure. It cannot see inside a script: `npm test` can do whatever the project's tests do.
- What goes to the phone has likely secrets hidden, by the same filter as everywhere else. It works by pattern, so it can miss one.
- There is no "always allow", no terminal and no file browser on the phone. A message is only text for the agent. "Yes" in the chat approves nothing.
- A message sent while an agent works waits until that run ends, and says "Queued".
- The filter cannot read pictures. So when Irbis takes a picture of an answer's page, it also reads the words on that page. If one looks like a secret, or a part of the page cannot be read, the picture stays on the Mac. It does not see words that are drawn inside an image. Pictures of a page before and after a fix are not shown on the phone.

## The relay

A small server at `phone.noktoterm.xyz` passes locked messages between your Mac and your phone. Its code is in [`relay/`](../relay), and it runs on Cloudflare.

Messages are locked on one side and opened on the other with the [Noise protocol](https://noiseprotocol.org) (`Noise_IK_25519_AESGCM_SHA256`), with Apple's CryptoKit on the Mac and the browser's own cryptography on the phone. The Mac's key is in the code you scan, after the `#`, which browsers never send to a server. A repeated, old, missing or changed message ends the connection.

It can see: the internet addresses of the Mac and the phone, a random name for the Mac, when they are connected and how many phones, when messages pass and how big they are, and the browser version when the page loads. It cannot see code, chats, commands, names of projects or files, or the key. It keeps no messages and writes no logs. Cloudflare can see the same things.

It also serves the phone's page. Whoever controls that server could change the page, and a changed page could read what the phone shows and act as your phone. So you trust Irbis not to do that. Deleting files, sudo, git push and anything with secrets still need your Mac, because the Mac decides that.

Notifications go from your Mac to Apple, locked for your phone. Irbis keeps its own key in its data folder, in a file only your user can read.
