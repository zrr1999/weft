# Testing

How Weft is tested, what runs when, and the numbers that gate a change (GitHub #44, #45).
Commands for each piece are in [development.md](development.md#tests).

## Rules

1. **Test the decision, not the doing.** What decides (which tab to select, whether a tab
   may sleep, which buttons a toolbar has) is a value type with a table test. What performs
   it (an `NSView`, a CEF call) gets no unit test; scenarios cover it.
2. **Only test at seams that exist in production.** When logic can only be reached by building
   a window, move the logic (into WeftCore like `ToolbarComposition`, or a policy like
   `ExtensionLaunch`); don't add a test hook to the window.
3. **No sleeps, no wall clock.** Decisions taken from time use the app's clock
   (`Scheduler`, injected through `AppComposition`); a test passes a `ManualScheduler` and
   advances it, so the 30-minute archive pass runs in a millisecond.
4. **Fixtures over dictionaries.** Every format Weft reads from another browser has a made-up
   profile in that browser's own format under `Tests/Fixtures/<Browser>` (no real browsing
   data). Parsers are tested on those files, and the fuzzer mutates them.
5. **A bug fix comes with the test that would have caught it**, written first and seen failing
   on the unfixed code. That holds for every bug, with or without an issue; one with an issue, or
   from a crash report, is also locked (rule 8). If no test can reach it, the fix moves the decision into WeftCore or adds
   the debug readout a scenario needs; only what takes a real site, the GPU or a person's eye
   becomes a line in [release-checklist.md](release-checklist.md).
   The same goes for everything built and everything reported: a new feature (Mac or iPhone,
   asked for or not) ships with tests that pin it, and a report that turns out not to be a bug
   still gets the test that proves the behaviour, tagged with its issue (AGENTS.md rule 7).
6. **Never assert on a fake's bookkeeping alone.** A test whose only check is "the fake
   recorded a call" tests the fake.
7. **A flaky test is rewritten on the clock or deleted**, never retried or given a sleep.
   `scripts/test-store.sh` runs every test in one process on one data folder, and a store saves
   0.4 s later in real time: a new store loads whatever earlier tests' saves have landed, their
   clocks hours ahead of yours. A test that reads state it didn't make puts it on disk itself
   (`saveAll()`) so it is there every time, then copes with it (`startAfterLoadedTabs`, a change
   that flips a setting instead of assuming it is off). Stress such a test with ten copies of the
   kept binary at once (`WEFT_TEST_KEEP`): two checks passed alone and failed most of those runs.
8. **What a closed issue shipped is pinned.** The test that proves an issue's fix carries
   `.bug("https://github.com/VictorKildahl/cra/issues/<n>")` (`// promise: #<n>` above a harness
   func or an iPhone UI test in iOS/WeftUITests), and `Tests/promises.lock` holds a
   hash of each such test (`scripts/promises.py`, run by `scripts/test.sh` and the CI repository checks). Changing, renaming or deleting one fails until `scripts/promises.py --update`;
   do that only when the issue's behaviour is meant to change, say why in the commit and tell the
   reporter. 0.1.30 rewrote the #155 test together with the change that broke it, and nothing
   failed until the reporter wrote back.
   A fix for a crash report with no issue is pinned the same way under a crash ID, `crash-` and a
   few lowercase words naming the crash: `.bug(id: "crash-perf-counter-overflow")`,
   `// promise: crash-zen-favicon-size` or `# promise: crash-fedcm-dialog` at the top of a scenario.
   #111's crash came back with the engine switch; the crash fixes after it had tests, but nothing
   kept those tests as they were. `Tests/test_promises.py` tests the lock itself.
   What no test can pin yet is a manual check in [release-checklist.md](release-checklist.md).

## Layers

| Layer | What | Where | Runs |
|---|---|---|---|
| L0 static | `scripts/lint.py`: the bug classes below as rules | `scripts/test.sh` | every PR |
| L1 unit | `Packages/WeftCore`: pure types, `swift test` | `scripts/test.sh` | every PR |
| L2 contract | production files compiled against fakes: browser manager, store and importers on a manual clock, policies | `scripts/test-*.sh` | every PR |
| L3 component | Arc-specified views drawn from the running app and compared with `Tests/Snapshots` | `scripts/scenario.sh snapshots` | CD - Release, CE - Browser Regression |
| L4 scenario | the real app driven through a journey | `scripts/scenario.sh` | changed and associated journeys on PRs, all in CE - Browser Regression |
| L5 human | the sidebar blur, fullscreen Spaces, GPU, real sites | the PR description | each PR, release |

L0–L2 need no CEF and finish in about 20 seconds. L3 lives in the running app because Weft's
views can't be compiled without most of the app; it draws each view's layer tree (no blur,
no page content), so it checks geometry, ink and fills.

## Gates and budgets

- **Changed lines under test ≥ 70 %** (`scripts/coverage.py`, shown in the Tests job summary). Of the lines a
  PR adds or changes in files a harness compiles, at least 70 % must run. A changed source file
  outside that measurement, such as an AppKit view or the Chromium bridge, needs a scenario
  that exercises the change. Put a line like this next to the assertions in the scenario.

      # covers: Sources/Weft/UI/Windows/LittleFindBar.swift

  Use one repository-relative path per line. A later edit to the source runs the scenario
  again. This links a file to a test. Check that its assertions catch the specific defect
  when reviewing the PR. The association adds no lines to the coverage percentage.
- **WeftCore ≥ 85 % of lines.** There is no target for the whole repo: one would be met by
  testing the easy files.
- **Mutation score ≥ 70 %** (`scripts/mutate.py`, weekly): one operator flipped at a time in
  the pure code must fail a test. About a thousand mutants are more than the CI job's hour, so
  it tests a shuffled sample for 70 minutes (`WEFT_MUTATION_MINUTES`), a new order each ISO week.
- **Scenario invariants** cover crashes in the browser and its renderers, faults in `weft.log`,
  sidebar integrity, Weft’s memory budget, helper counts after tabs close, and a clean quit
  within 20 seconds. The renderer termination counters in `perf.json` catch page crashes even
  when the browser survives.

Performance benchmarks use CPU Simulation. Scenarios marked `requires walltime` skip before
launch. Other scenarios ignore legacy stall and recorder CPU budgets and still run their
functional and memory checks. The recorder harness exercises injected stalls and checks callback
accounting with known clock values. [Measurement policy](speed.md#measuring)

## Lint rules

`scripts/lint.py` grandfathers existing code in `Tests/lint-baseline.txt`: a file that gains
a finding fails, and when one loses a finding the baseline comes down
(`scripts/lint.py --update-baseline`).

- `layer-colour-outside-transaction`: a colour or opacity set on a `CALayer` Weft made itself,
  outside a `CATransaction` with actions disabled, animates for 0.25 s.
- `timer-outside-scheduler`: `Timer.scheduledTimer` in `App/` or `Services/`.
- `wall-clock-in-decision`: `Date()` in the store, tab sleep or live folders.
- `raw-observation-tracking`: `withObservationTracking` outside WeftCore's
  `ObserveChanges.swift`. Read live state inside the closure. Use `observeChanges(of:apply:)`
  to apply distinct values throughout the app's life, or `observeNextChange(for:_:onChange:)`
  when a view needs one refresh and decides whether to keep observing.
- `importer-without-fixture`: an `…Importer` with no profile under `Tests/Fixtures`.
- `core-platform-import`: `Packages/WeftCore` importing AppKit, Cocoa, SwiftUI, UIKit or WeftCEF
  ([AGENTS.md](../AGENTS.md) has the layers).
- `perf-no-network`: networking under either Perf folder. The performance recorder never sends
  anything ([performance.md](performance.md)).
- `perf-boundary`: the recorder reached from a file outside its list, or `WeftCEF` imported in
  `Sources/Weft/Perf` anywhere but `PerfCEF.swift`, so it stays removable and testable.

## Faults

`WeftLog.fault("…")` is for a state the code assumes never happens: a file that can't be read
or written, a sidebar whose links disagree. It writes a `fault:` line to `weft.log` instead of
failing silently. Scenarios fail on any, and `WEFT_FAULT_TRAP=1` makes a debug build stop at
one. Every launch checks the sidebar and logs a fault for each broken link.

## Scenarios

    scripts/scenario.sh fifty-tabs      # one
    python3 -I scripts/pr-scenarios.py --base origin/main    # changed and associated scenarios
    scripts/scenario.sh all             # every one, about 6 minutes
    WEFT_SCENARIO_SHARD=2/4 scripts/scenario.sh all   # every 4th from the 2nd (four regression shards)
    scripts/scenario.sh web-features    # what pages ask the browser for: a release's gate

A scenario (`Tests/Scenarios/*.scenario`) is a list of `weft://` commands plus a few
directives (`wait`, `repeat`, `budget`, `helpers`, `relaunch`, `expect-log`, `snapshot`, `seed`, `env`,
`arg`, `extension`, `home`; the header of `scripts/scenario.sh` lists them). It runs `build/weft.app` on a throwaway data
folder, behind your windows (`WEFT_TEST_BACKGROUND`), with the fixture pages served from
127.0.0.1. Logs, recorder reports and snapshots land in `build/scenarios/<name>/`. Adding a journey
is a text file; the invariants come for free.

The PR build runs new, edited and renamed standalone scenarios on a virtual Retina display,
including all their cases. Each must pass. A skip, a missing result or a snapshot difference
fails the build. The PR uses an ad-hoc signed Release build and reports performance budgets.
To run the same check locally, build the app and stage any new files so Git includes them
in the diff. A migration that needs an archived CEF app must use
`scripts/engine-migration.sh` and cannot count as a standalone test.

`web-features` runs the scenarios `Tests/web-features.tsv` names: every way a page reaches its browser (file
pickers, print, dialogs, permission prompts, device choosers, full screen, sharing, payments, passkeys), each
tested over Weft's own windows rather than Chrome's never-seen one. Every release runs them on its own build and
stops on a failure; [web-features.md](web-features.md) has the map, the gates and the readouts.
The signed build can start several fresh profiles against the same Keychain item. The store harness
simulates concurrent creation without accessing the login keychain. For a failed scenario,
`build/scenarios/web-features.txt` includes the first Safe Storage error and Swift fault location
when available, without copying browser output or the fault message.

The `extension-link-context`, `extension-peek-context`, `extension-little-window-context`
and `extension-split-window-context` scenarios check password-manager context. A content
script asks its real extension service worker for the current and last-focused tab,
then compares their IDs with the sender's tab, including duplicate URLs and an inactive
sender. They cover links, Back, background tabs, Peek closing/parking/expansion, Little
Window promotion, split-pane focus and browser-window closing. They run in the background
on throwaway profiles; `scripts/scenario.sh <name>` runs one without the rest of the suite.

`auto-theme` flips the app between light and dark (`weft://debug?systemAppearance=`) and reads
which half each window draws (`weft://debug?themeShown=<label>`): an Auto space must switch its
window content and sidebar both ways, and a Light one must not (#155).

`fullscreen` takes over a Space and runs only with `WEFT_SCENARIO_SCREEN=1` (CI does).
So do `pip-window-covered` and `pip-window-minimised`: a background copy reports every window
visible, so automatic Picture in Picture of a window out of sight only runs on screen. They cover
the window with `weft://debug?coverWindow=` and play `sound-video.html`, the fixture that makes sound
(#117, #533).

Scenarios marked `# needs: foreground` start Weft in front with `WEFT_SCENARIO_SCREEN=1`.
Even a virtual display shares focus with other apps on the Mac. Native minimization,
the active material in `theme-gradient-see-through` and the handoff to Finder in
`theme-inactive-ground` and `little-window-back-inactive` need an active window.
The release gate rejects a skipped web feature.

Scenarios marked `# needs: transparency` start with Reduce Transparency off in the test
process. Some hosted Macs have it on. The `sidebar-glass` and `player-island-narrow`
scenarios then switch it on and off with `weft://debug?reduceTransparency=on` and
`weft://debug?reduceTransparency=off`. They check that the material and player overlay
both update without a theme change. The override affects Weft's choice of material in
the scripted copy only. AppKit still composites it according to the Mac's own settings.

## Component snapshots

`component-snapshots` imports the made-up Arc profile, sizes the window and draws the space
header, favorites, sidebar rows, dock, URL pill, the toolbar in its normal, developer and
split-pane forms and the split row, plain and being renamed. A difference over 0.05 % of
pixels fails, with a red diff image next to the new snapshot.

References are drawn at 2x, so snapshots are judged and recorded only with the test window on a
Retina screen. On a 1x display (an external monitor that `WEFT_TEST_SCREEN` picks) the view's text
and images are drawn at 1x and scaled up, so the scenario writes `<name>.1x.png`, notes "not
compared" and refuses `WEFT_SNAPSHOT_RECORD=1`.

macOS 27 changed how AppKit draws several SF Symbols in the toolbar, Little window and space dock.
For those views, `Tests/Snapshots/macOS-27/` holds the 2x references from the unchanged UI on 27.0.1.
The runner picks the reference for the host's major version before comparing. All other views use
the common images. There is one comparison per snapshot, with the same size and pixel checks.
Snapshot processes start in Dark and show scrollbars only while scrolling. This keeps the tab
switcher panel and thumbnails independent of the Mac's appearance and mouse. A scenario can
still switch appearances with `weft://debug?systemAppearance=light`, as `auto-theme` does.

`scripts/scenario.sh snapshots` runs every scenario with a `snapshot` line, one at a time, with
`WEFT_SNAPSHOTS=strict`: a snapshot that differs, or couldn't be compared, fails even though budgets are
only noted; a scenario that fails runs once more, and one that passes then is listed as "passed only the second
time" (sidebar-parity's dark tiles drew a pixel apart once in about ten runs). It opens the copies on a 2x display: `WEFT_TEST_SCREEN` when it names one, else the first one
connected, else the virtual 2x "Weft Test Display" (`scripts/virtual-display.sh`), taken away afterwards.
`scripts/release.sh` runs it after the web features, while Apple notarizes, and stops the release on a
failure (`WEFT_SKIP_SNAPSHOTS="<why>"` releases anyway; say why in the notes). Before it, nothing ran these
scenarios before a release: two references went stale on main unseen when PR #678 gave the Arc fixture its
icons (22 Nov 2026). A fixture change (`Tests/Fixtures/Arc`, imports) or a drawing change runs it too.

A reference is Weft's own drawing, so it can only be as right as Weft was when it was recorded.
Before recording one again (`WEFT_SNAPSHOT_RECORD=1 scripts/scenario.sh component-snapshots`),
compare that view with Arc 1:1 on screen, and put both in the PR.

## Bug properties

A shipped bug's row in `promises.lock` is one example. The same decision is also checked over
generated inputs, from a fixed seed, in `Packages/WeftCore`'s `*BugPropertyTests`: import
(#742, #809), the sidebar (#88, #139, #228, #618, #921) and MCP tab search (#796), plus the
redaction of network URLs. `scripts/test.sh` runs one round, 64 draws. The close button's
sixteen flag combinations are the whole decision, so that one runs through them once. A failure
names the seed and the draw.

    WEFT_PROPERTY_ROUNDS=2000000 scripts/property.sh          # the same seed, all night
    WEFT_PROPERTY_SEED=12345 WEFT_PROPERTY_ROUND=678 scripts/property.sh

`scripts/fuzz.sh` is separate. A mutated importer fixture only has to parse without crashing.

## Browser regression checks (CE)

[CE - Browser Regression](../.github/workflows/ce-browser-regression.yml) runs every scenario
daily. It also runs the harnesses under AddressSanitizer, ThreadSanitizer and UBSan
(`WEFT_TEST_SWIFTC_FLAGS`) and feeds 400 000 mutated inputs to the parsers (`scripts/fuzz.sh`).
On Mondays a separate run checks mutations of the pure code.

Xcode's toolchain has no libFuzzer on macOS, so the fuzzer mutates the fixtures itself
with a fixed seed. A crash leaves its input in `build/fuzz/crash-input`. To run the bug
properties above overnight, raise `WEFT_PROPERTY_ROUNDS` separately.

On GitHub’s runners the regression suite sets `WEFT_BUDGETS=report`. Memory budget and snapshot
differences appear in the job summary. A failed action, fault, crash, leaked helper or unclean
quit fails the job. The release snapshot gate also requires a matching image.
