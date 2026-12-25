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

## Not measured

- Ghostty, Warp and Rex are not installed.
- cmux was running and in use, so it was left alone.
- 8 tabs, typing delay, battery use, and see-through on against off.

Cue may not be called the lightest anywhere until these are measured and show it.
