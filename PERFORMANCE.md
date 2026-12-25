# Performance

Measured on a MacBook with an Apple M3 Pro and 18 GB, macOS 27.3, on battery, 2026-12-24. Other apps were open. Repeat with `python3 perf/measure.py`.

## How

- Memory is the physical footprint, the number Activity Monitor shows. Shells and agents are counted apart from the app.
- Every app gets the same blank home folder and `.zshrc`, one tab, and 8 seconds to settle. CPU is averaged over the next 15 seconds.
- Start times are the median of 5 fresh launches, after one that warms the disk cache. A true cold start, right after a reboot, will be slower and was not measured.
- "Prompt ready" is when zsh is about to show its first prompt. "Window" is when macOS first lists it on screen.

## Electron prototype, packaged

| | Prototype | Native target |
| --- | --- | --- |
| Idle, one tab | 377 MB in 4 processes | under 80 MB, aiming for 50 |
| 4 agents running, Cue only | 547 MB, highest 555 | under 150 MB |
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

## Not measured

- Ghostty, Warp and Rex are not installed.
- cmux was running and in use, so it was left alone.
- 8 tabs and 4 agents in the native app, because it has neither yet.
- Battery use, and see-through on against off. The native window is solid black.
- A true cold start, right after a reboot.

Cue may not be called the lightest anywhere until these are measured and show it.
