# Nokto on your phone

> New in version 0.1.3, through Tailscale. The relay is not open yet.

See and answer your agents from your iPhone. It is a web app for the Home Screen. There is no account and no App Store. It is off until you turn it on.

There are two ways to connect, in Settings, Phone:

- **Relay.** Nothing to install. A small server passes locked messages between your Mac and your phone, and cannot read them. **It is not open yet, so this choice is hidden for now.** Its code is in [`relay/`](../relay).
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

## The relay

Messages are locked on one side and opened on the other with the [Noise protocol](https://noiseprotocol.org) (`Noise_IK_25519_AESGCM_SHA256`), with Apple's CryptoKit on the Mac and the browser's own cryptography on the phone. The Mac's key is in the code you scan, after the `#`, which browsers never send to a server. A repeated, old, missing or changed message ends the connection.

It can see: the internet addresses of the Mac and the phone, a random name for the Mac, when they are connected and how many phones, when messages pass and how big they are, and the browser version when the page loads. It cannot see code, chats, commands, names of projects or files, or the key. It keeps no messages and writes no logs.

It also serves the phone's page. Whoever controls that server could change the page, and a changed page could read what the phone shows. Tailscale avoids this, because there the page comes from your own Mac. Nokto keeps its own key in its data folder, in a file only your user can read.
