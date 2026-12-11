# Cross-browser benchmark archive

The published results below came from real browser sessions on a Mac. Launch, frame delivery,
idle rates and Speedometer scores all use elapsed time, so new runs are paused. To summarize
existing results, run `python3 scripts/perf/xbench/report.py <results-directory>`.
[Measurement policy](../../../docs/speed.md#measuring)

The original runner, setup and conditions are preserved with the study.
[Cross-browser methodology](https://github.com/zrr1999/weft/tree/a5b1f744abc1e10bc367cfa2e27ede0975517482/scripts/perf/xbench)

## How each browser runs

- **Offline.** `sandbox-exec -f offline.sb` lets the browser reach localhost only.
  - Arc and Dia run as copies on a fake home (`CFFIXED_USER_HOME`) with the account's files. Offline, nothing can
    sync into the real account.
  - The other browsers get the same rule, so all are alike.
- **`--no-sandbox` for every browser.** Arc's offline copy doesn't start without it: the GPU process dies in a
  nested sandbox.
- **A fresh copy of its template each session.** The window is set to 1440 × 900 at (100, 60) over Accessibility,
  then clicked once on its page area, because an offline Arc's first window isn't key until clicked.
- **Pages are local.** `pages/bench.html` (60 boxes, 120 paragraphs, no timers) and Speedometer come from
  `scripts/perf/server.py` on 127.0.0.1. The server logs what each page posts:
  - its first contentful paint;
  - the second animation frame after the page becomes visible;
  - Speedometer's score.

## The meter

`build/perf/fp <pid>` (`scripts/perf/fp.swift`) sums over the browser's process tree: the browser and every process
it started, helpers included.

| Reported | Source |
|---|---|
| Memory | `ri_phys_footprint` (what Activity Monitor calls Memory), in MiB |
| CPU | user plus system time |
| Wakeups | package idle wakeups plus interrupt wakeups |

Idle CPU and wakeups are the difference between two readings 20 s apart.

## A session

| Step | Measured | Row in report.py |
|---|---|---|
| Launch the binary | Launch to the first on-screen window of the browser's process tree over 300 × 300 pt (polled every 2 ms) | cold launch → window on screen |
| Open tab 1 | ⌘T (⌘L where the browser opens with a blank tab). The URL goes into the focused field over Accessibility, all but its last character, which is typed. The field is read back (and set again if it doesn't hold the URL), then Return | – |
| 5–25 s after | Idle CPU and wakeups, 1 tab | idle CPU / wakeups, 1 tab |
| 90–110 s after | The same again once settled, and memory | … settled; memory, 1 tab |
| Tabs 2–20 | Return to the page's first contentful paint, for each tab; memory 30 s after the tenth | new tab → first paint (median of 19); memory, 10 tabs |
| 20 tabs | Idle at once and settled, as for 1 tab | memory, 20 tabs; idle at 20 tabs |
| ⌃Tab × 10 | The Tab key's press to the shown page's second animation frame. Arc and Weft switch when Control is released (Arc's design), about 12 ms after the press here | tab switch → shown (median) |
| ⌘W × 19 | Memory at 1 tab again, 30 s after | memory, back to 1 tab after 20 |
| ⌘N | New window to on screen | new window → on screen |

The idle and memory rows published are the settled ones (90–110 s after).

Speedometer 3.1 runs in a session of its own: one cold launch, then
`speedometer/index.html?startAutomatically=true`, with the score posted by `weft-bench-hook.js`.

`xbench.py probe <browser> <dir>` is one tab, settled, with wakeups, CPU and memory per process kind
(`XBENCH_SELF=1` adds each process's own footprint): where a browser's idle time and memory go.

## Checking a run

- **A session counts only if tab 1 loaded the bench page.** `marks.jsonl` holds a mark with `"n": "1"`, and
  `result.json` has `first_tab_fcp_ms`. Now and then a browser's address bar takes Return before it has caught up
  with the URL and searches instead. `report.py` also skips sessions without `tab_switch_shown_ms`.
- **`end.png` is the screen at the end:** it shows the display the run was on.
- **`log.txt` has every reading with its time.**

## Not measured

- Power: it needs `sudo powermetrics`.
- Launch to a painted page, and restored tabs: the browsers take a URL at launch differently.

## The published numbers

Measured 15–16 Nov 2026 on a MacBook Pro (M2 Max, 32 GB, macOS 26.7.2), on its built-in display and on power.

| Browser | Version | When |
|---|---|---|
| Weft | main at 0ea81232, engine 158.0.8127.37-9 | sessions 16 Nov, morning |
| Weft (Speedometer) | the build before it (4cf04e29, the same engine binary; 0ea81232 only changes how the window draws its grain) | night of 15–16 Nov, and 16 Nov morning with the others below |
| Helium | 0.21.3.1 (Chromium 157.0.8103.78) | 15 Nov, evening |
| Arc | 1.173.1 | night of 15–16 Nov |
| Dia | 1.57.1 | 15 Nov, evening |
| Weft 0.1.41 | the GitHub release `Weft.dmg`, CEF 156.0.27 | 16 Nov, morning |
| Google Chrome | 157.0.8103.79 | 16 Nov, morning (Speedometer only) |

Weft 0.1.41 (12 Nov) is the last release before the work on speed and memory. Its first two rounds ran on an
external 2560 × 1440 display, so its numbers are the medians of rounds 3–5. Those three rounds ran on the built-in
display, like the other browsers.

The Speedometer comparison of Weft, Weft 0.1.41, Helium and Chrome comes from `speedometer.sh`: three rounds, all in
one 15-minute window. Arc's and Dia's Speedometer scores come from their `rounds.sh` sessions.

An installed Weft (0.1.43) was running during the 0.1.41 rounds. 0.1.41 skips some of its start-up work when
another Weft is running, so its numbers are if anything lower than they would be alone, which makes the improvement
measured since then smaller, not larger.
