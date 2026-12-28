# Performance

Measured on a MacBook with an Apple M3 Pro and 18 GB, macOS 27.3, on battery, 2026-12-24. Other apps were open. Repeat with `python3 perf/measure.py`.

## How

- Memory is the physical footprint, the number Activity Monitor shows. Shells and agents are counted apart from the app.
- Every app gets the same blank home folder and `.zshrc`, one tab, and 8 seconds to settle. CPU is averaged over the next 15 seconds.
- Start times are the median of 5 fresh launches, after one that warms the disk cache. A true cold start, right after a reboot, will be slower and was not measured.
- "Prompt ready" is when zsh is about to show its first prompt. "Window" is when macOS first lists it on screen.

## Nokto 0.1.6 next to other terminals, 2026-12-27

`python3 perf/terminals.py`. Medians of 3 rounds in random order on an M3 Pro, macOS 27.3, on battery, about 141 by 41 characters (cmux 140 by 48, Warp 155 by 47, Rex 163 by 47, Orca 103 by 53). Terminal has 2 rounds and Warp 1, because in the others a window lay on top. Warp's covered rounds gave nearly the same numbers.

| | Nokto 0.1.6 | Ghostty 1.4.0 | Terminal 2.15 | Warp 0.2026.12.16 | iTerm2 3.7.10 | cmux 0.65.2 | Rex 1.0.2 | Orca app 1.4.324 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Window, s | 0.18 | 0.27 | 0.29 | 0.36 | 0.47 | 0.89 | 0.25 | 0.90 |
| Prompt ready, s | 0.14 | 0.19 | 0.25 | 0.51 | 0.48 | 0.87 | 0.32 | 1.78 |
| Memory idle, MB | 38 | 190 | 184 | 401 | 268 | 286 | 230 | 964 |
| Memory peak while printing, MB | 76 | 245 | 527 | 434 | 389 | 340 | 396 | 1727 |
| Idle CPU, % | 0.1 | 0.7 | 0.9 | 1.2 | 21 | 3.2 | 2.8 | 7.4 |
| Full-screen color, MB/s | 95 | 76 | 5 | 129 | 17 | 60 | 146 | 10 |
| Plain text, MB/s | 124 | 312 | 31 | 47 | 99 | 310 | 267 | 12 |
| Colored text, MB/s | 147 | 311 | 22 | 37 | 16 | 228 | 249 | 11 |
| Other languages, MB/s | 146 | 312 | 26 | 42 | 4 | 222 | 253 | 21 |
| Answer to a program, ms | 0.25 | 0.19 | 0.36 | 0.17 | 3.8 | 0.24 | 0.29 | 2.7 |

- Not a clean room: Ghostty, cmux, iTerm2 and Terminal read the preferences of the person who owns this Mac. iTerm2's idle CPU and printing may come from those.
- Rex and Orca were measured later the same day, with Nokto again beside them: window 0.18 s, prompt 0.14 s, 36 MB idle, 75 MB peak, 121, 141, 145 and 95 MB/s. The table keeps Nokto's first numbers.
- Rex and Orca keep a background part running after they quit. Its memory counts, and they were timed with it running and a new shell. Without it the prompt took 0.51 s in Rex and 1.79 s in Orca.
- Orca is a workspace for agents with an editor and a browser, not only a terminal. It was started with `--use-mock-keychain`, because an empty home folder has no keychain and macOS would stop it with a question.
- Typing delay, from key to screen, was not compared.
- "Answer to a program" is the time until a cursor position question comes back. It does not include drawing.

## Nokto 0.3.0, 2026-12-28

Only Nokto was measured again, with the same script and on the same Mac, on battery. Medians of 4 rounds. A fifth round ran during a macOS storage scan and does not count.

| | Nokto 0.3.0 | Nokto 0.1.6, the day before |
| --- | --- | --- |
| Window, s | 0.27 | 0.18 |
| Prompt ready, s | 0.22 | 0.14 |
| Memory idle, MB | 39 | 38 |
| Memory peak while printing, MB | 81 | 76 |
| Idle CPU, % | 0.1 | 0.1 |
| Full-screen color, MB/s | 94 | 95 |
| Plain text, MB/s | 125 | 124 |
| Colored text, MB/s | 142 | 147 |
| Other languages, MB/s | 148 | 146 |
| Answer to a program, ms | 0.23 | 0.25 |
| App size on disk, MB | 13 | not measured, 13 with 0.2.0 |

- Opening took longer that day, so both versions were started in turns, 10 times each: prompt ready in 0.234 s with 0.3.0 and 0.229 s with 0.1.6, window in 0.285 and 0.279 s. So the Mac was slower, not the new version. Why it was slower was not looked into.
- The other terminals were not started that day. For opening, compare them only with the 0.14 s of 0.1.6, which was measured beside them. The website and the README do the same.

## Electron prototype, packaged

| | Prototype | Native target |
| --- | --- | --- |
| Idle, one tab | 377 MB in 4 processes | under 80 MB, aiming for 50 |
| 4 agents running, Nokto only | 547 MB, highest 555 | under 150 MB |
| 4 agents running, the agents | 240 MB in 4 processes | not counted |
| Window | 0.47 s | under 0.5 s |
| Prompt ready | 0.50 s | |
| Idle CPU | 2.6%, about 100 wakeups a second | near 0% |
| App size on disk | 267 MB | download under 30 MB |

The 4 agent figure is the median of 5 one-second samples with real Claude Haiku agents, because they finished quickly. A second run gave 556 MB. The test driver was attached, which adds some memory. The idle figure has no driver attached.

## Native proof of concept against the prototype, 2026-12-25

The native app is only a window with one shell. The prototype has every feature built so far. So this shows what the base costs, not the finished app.

Idle and start (`perf/measure.py`). Native ran 3 times, the prototype once. Two native runs opened on a normal-density screen and used 25 MB. The third opened on the Retina screen, used 38 MB, and gave the slowest start and highest CPU below:

| | Native | Prototype |
| --- | --- | --- |
| Memory | 25 MB, 1 process | 378 MB, 4 processes |
| Window | 0.19 to 0.23 s | 0.46 s |
| Prompt ready | 0.20 to 0.23 s | 0.50 s |
| Idle CPU | 0.02 to 0.07%, under 1 wakeup a second | 2.7%, 98 wakeups a second |
| App size on disk | 2.3 MB | 266 MB |

Scripted (`perf/load.py`), same size window on the Retina screen. Native ran 3 times, the prototype twice:

| | Native | Prototype |
| --- | --- | --- |
| Idle memory | 39 MB | 392 to 409 MB |
| Right after 40 MB of colored output | 209 MB | 499 to 507 MB |
| About 8 seconds later | 46 to 47 MB | 469 to 474 MB |
| Printing speed | 108 to 116 MB/s | 45 to 49 MB/s |
| Typing delay, middle value | 3.2 to 4.6 ms | 8.1 to 8.6 ms |
| Typing delay, 95th percentile | 8.1 to 9.7 ms | 9.8 to 11.1 ms |

- A Retina window has four times the pixels, so one full-window picture takes about 19 MB instead of 5. The Retina figure is the one to hold against the targets.
- The 209 MB peak is mostly graphics memory: about 109 MB that macOS holds while an app is drawing, and three window pictures of 19 MB. It is given back within seconds. Several agents printing without a pause would keep it there, so the 4 agent target is at risk until this is lower.
- Typing delay runs from the key event inside the app to the frame being ready. It leaves out the keyboard and the screen. The prototype was timed through its own page and with a test driver attached, so treat small differences as noise.

The numbers above are from before step 1. The native app then drew with Metal.

## Native, after each step

Retina screen, same window size. "Peak" is 5 seconds of nonstop colored output in one terminal (`perf/burst.py`).

| Step | Idle | Peak | 10 s later | Typing delay, middle and 95th percentile | Window | Idle CPU | 4 agents |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Proof of concept | 39 MB | 209 MB | 44 MB | 3.2 to 4.6 ms, 8 to 10 ms | 0.23 s | 0.07% | not built |
| 1. Memory peak | 34 to 38 MB | 82 to 84 MB | 36 to 38 MB | 1.4 to 3.1 ms, 8 to 14 ms | 0.22 s | 0.04% | not built |
| 2. Git safety | not measured | | | | | | not built |
| 3. Real window and core loop, see-through on | 43 to 44 MB | 73 MB (one 40 MB print, not the 5 s burst) | 44 MB | 1.4 ms, 4 ms | 0.22 s | 0.06 to 0.15% | 60 MB, 44% CPU |
| 4. Tabs, splits, search, links | 39 to 45 MB | 69 to 74 MB (one 40 MB print) | 40 to 45 MB | 1.2 to 2.0 ms, 5 to 6 ms | 0.25 s | 0.06% | 60 MB, 45% CPU |
| 5. Parallel agents | 42 to 45 MB | 72 to 74 MB (one 40 MB print) | 44 to 47 MB | 0.4 to 2.5 ms, 5 to 9 ms | 0.26 s | 0.04% | 54 MB, 30% CPU |
| UI refresh | 33 to 34 MB | 72 MB (one 40 MB print) | 36 MB | 1.1 to 1.3 ms, 4 to 10 ms | 0.21 s | 0.04% | 38 MB, 20% CPU |
| 6. Usage and guardrails | 33 to 34 MB | 72 MB (one 40 MB print) | 36 MB | 0.6 to 1.4 ms, p95 3 to 5 ms | 0.27 s | 0.05% | 37 to 39 MB, 35 to 40% CPU |
| 7. Settings, palette, VoiceOver, disk image | 33 MB | 57 MB (one 40 MB print) | 35 MB | 1.3 ms and 5.0 ms in two scripts, p95 5 to 6 ms | 0.21 s | 0.05% | 36 MB, 30% CPU |
| 8 and 9. Browser, Chrome extension | 33 to 35 MB | 72 MB (one 40 MB print) | 36 MB | 0.5 ms and 1.0 ms in two scripts, p95 2 to 3 ms | 0.22 s | 0.01% | 40 MB, 23% CPU |

Step 9 was measured with the screen on, together with step 8. Printing 129 MB/s, 6.6 MB on disk. The extension costs nothing until Chrome is connected, then one socket file.

Step 8, on battery, with the Mac locked and its screen off, so not comparable with the rows above:

- Step 7 and step 8 measured one after the other that way: 32.5 and 33.3 MB idle, window in 0.21 and 0.20 s, idle CPU 0.08 and 0.11%. So having a browser costs under 1 MB until you open it
- Four agents: 36.4 MB
- An open small page adds 2 MB to Nokto and uses 35 MB in WebKit's own processes (page 19, drawing 11, network 5). Large pages use more. Closing it ends the page and network processes. macOS keeps the drawing one (11 MB) for a while. Nokto itself read 44 MB four seconds later. The console shows the page's own memory (`WebMemoryTests`)
- Typing delay and printing speed need a lit screen and were not measured
- The app is 6.5 MB on disk

Step 7, on battery, one run each: nothing grew. Printing 131 MB/s. The app is 6.0 MB on disk and the disk image 3.4 MB.

Step 6, on battery, with your own Nokto and other apps open:

- Four chatty agents looked slower than the 20% written down for the UI refresh. So `agents.py` ran on both versions in turns, twice each: 36.6% and 36.7% before step 6, 39.6% and 35.5% after. No clear difference. The 20% was a single run on another occasion, so do not compare with it
- Memory did not grow. Printing: 125 MB/s
- Measured before the last small fixes (hiding secrets in selected text, the cut in very long output). The window opened in 0.27 s against 0.21 before. That was not compared side by side

UI refresh, same day and Mac, other apps open. One run each, except `agents.py`:

- 10 MB less at rest. The old cards were one layer each inside a scroll view, and the new list and details panel are one layer that draws only what you see
- Four chatty agents first took 37% and 40% CPU, because the top bar and the agent's row were drawn again on every message. Now only when something they show is different. 20% after that, in one run
- Printing: 126 MB/s. The marks in the margin look for errors at most about 7 times a second, and only when the screen moved
- Startup, idle CPU and `load.py` were measured just before that last fix, not after it

Step 5, on AC power, with your own Nokto and other apps open (`perf/agents.py`, `perf/measure.py --path`, `perf/load.py native`):

- Four very chatty agents: 40% CPU and 66 MB before, 30% and 54 MB after, same day. A profile showed that hiding secrets took about two thirds of the busy time. Now a pattern only runs when a word it needs is in the text. 20,000 random texts and every possible cut of a text full of secrets give exactly the same result as before.
- After those agents finished Nokto kept 7 MB over idle, down from 14.
- Printing speed: 85 and 114 MB/s in two runs. It was 121 to 127 in step 4. Nothing in the path of terminal output changed, and other work was running, so this needs a repeat on a quiet Mac.
- macOS called memory pressure "warning" the whole time, with 31% free. So Nokto holds agents back only at "critical" or under 10% free. That limit is tested with made-up values, not on a Mac that really ran out.

Step 4, on AC power (`perf/tabs.py`, `perf/load.py`, `perf/measure.py`):

- Tabs, each with 2,000 printed lines: 1 tab 45 MB, 4 tabs 48 MB, 8 tabs 55 MB. The 8 shells use another 19 MB of their own. After closing 7 tabs: 55 MB, so that part does not come back within 5 s.
- The first version used 122 MB for 8 tabs and gave nothing back. Closed terminals were kept alive by a closure, and macOS kept the last picture of every hidden terminal, about 10 MB each. Hidden terminals now leave the window and get a new layer.
- Idle CPU with 8 tabs: 0.0 to 0.2% over 5 s.
- Printing speed 121 to 127 MB/s, as before.

Step 3, measured on battery with the screen unlocked:

- Idle memory grew 7 to 8 MB for the whole new window: sidebar, cards, blur, UI font. That is under the 10 MB limit.
- 4 agents (`perf/agents.py`): four fake agents each printing roughly 2,000 lines a second, far more than a real one. Their own processes, 81 MB, are not Nokto's. Typing stayed at 0.4 to 1.3 ms. CPU was 60 to 64% until log lines were written in batches. What is left was not profiled further; hiding secrets in every line is the likely cause.
- After those agents finished Nokto kept 53 to 59 MB, so about 10 to 15 MB did not come back within 9 s. To look at in step 5.
- See-through on against off (`perf/glass.py`, two turns each, nothing happening, 1x screen): 26 MB both, 0.05 to 0.07% CPU both, 0.04 to 0.06 mW both. The macOS window server was at 18 to 20% with it on and 22 to 24% with it off, which is noise from everything else on screen. No cost could be seen. A long battery run was not done.

Step 2 added code that the app does not call yet, and the screen was locked, which pauses drawing. The next real numbers come with step 3.

What changed in step 1: Nokto draws text on the CPU, straight into the window picture, and only the rows that changed. A test showed that macOS keeps about 70 MB for any app that draws with the GPU, and about 110 MB with the usual triangle drawing. A key press also redrew the whole window for no reason, which is fixed.

## End checks, 2026-12-25

On battery, screen on, other apps open.

**30 minutes** (`perf/soak.py`): one terminal printing all the time, four fake agents printing 40 to 60 lines every 2 seconds. Memory was 81.2 MB after 2 minutes and 81.4 MB after 26, highest 81.7 MB. It fell to 45 MB within 20 seconds of the terminal stopping. CPU was 18% of one core. The agents ran out of work after about 27 minutes, so the last 3 had only the busy terminal.

**Against Ghostty 1.4.0** (`perf/compare.py`), in turns, 10 runs each. Median, with lowest and highest:

| | Nokto | Ghostty |
| --- | --- | --- |
| Idle | 33 MB (33 to 34) | 212 MB (212 to 212) |
| Peak during output | 70 MB (70 to 71) | 261 MB (261 to 269) |
| 10 s later | 34 MB | 216 MB |
| Window on screen | 0.19 s (0.19 to 0.21) | 0.28 s (0.26 to 0.30) |
| Prompt ready | 0.16 s (0.15 to 0.17) | 0.20 s (0.18 to 0.22) |
| CPU time for 5 s of output | 7.2 s (7.0 to 7.3) | 12.6 s (12.4 to 13.0) |
| Printing speed | 131 MB/s (130 to 132) | 212 MB/s (206 to 214) |

The windows were nearly the same size (1412x850 and 1392x873), but Ghostty's letters were smaller: 173x49 against 140x41, so it had about 1.5 times as many characters to draw. Nokto ran as the test build for the memory and output rows and as the normal app for the start rows. Ghostty's typing delay was not measured.

**Real Claude** (`perf/real.py`, Haiku 5.5): failing test, Fixed, Keep, test passes, Undo Keep, nothing left behind. 22 s in all.

## Ghostty 1.4.0, first look

Same Mac, same steps, window about the same size. One run each, so only a first look. 10 runs each come at the end.

| | Nokto after step 1 | Ghostty |
| --- | --- | --- |
| Idle, Retina, window in front | 34 MB | 169 MB |
| Peak during output | 82 MB | 218 MB |
| 10 s later | 36 MB | 173 MB |
| Printing speed | 120 to 138 MB/s | 214 MB/s |
| CPU time for those 5 s | 7.0 s | 12.8 s |

- In a separate idle test Ghostty used 60 MB, 0.55% CPU, and showed its window in 0.30 s. I did not record which screen it opened on, so that figure cannot be compared.
- Ghostty can do far more than this one window so far. Its typing delay cannot be measured from outside without permission to record the screen.

## Later

Printing speed. Ghostty prints about 1.6 times as fast. What was learned:

- Parsing is not the limit. libghostty-vt alone handles about 460 MB/s.
- macOS hands over terminal output about 1 KB at a time, so the cost per piece decides the speed. Reading alone, the way Nokto does it now, reaches 120 MB/s.
- Collecting several pieces before parsing did not help. Neither did waiting 2 ms for more during a burst. Both were undone.
- In a small test program, one thread that reads a piece, handles it, and only waits when nothing is left reached 217 MB/s. This has not been tried in Nokto with a finished measurement.

## Not measured

- A long battery run. Only short energy readings exist, see step 3.
- A true cold start, right after a reboot.

Nokto may only be called the fastest to open or the lightest of the terminals in the table above, not of all terminals.
