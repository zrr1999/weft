# Sharing: usage stats and crash reports

weft ships without a reporting endpoint. The available fields and the settings that control
them are defined in WeftCore's `Sharing.swift`.

## Where the user chooses

- **Onboarding, Privacy step.** Dia's DisclosureView has two checkboxes; Weft's second one is
  "Help improve Weft by sharing usage stats", unticked. Ticked, it turns on usage stats and sets
  crash reports to Send automatically (`AppSettings.setSharesToImproveWeft`).
- **Settings ▸ Privacy ▸ Data.** "Share anonymous usage stats" (`shareUsageStats`, off) and
  "Crash reports": Ask each time (the default), Send automatically, Never send (`crashReports`).
  "Show What’s Sent" opens the next usage report in TextEdit, byte for byte.
- **The sidebar's "Help improve Weft" card**, above the space dock and behind the update banners,
  for a Mac that never answered (one that updated from before 0.1.39 skipped onboarding).
  "Share usage stats" turns on usage stats only (crash reports keep asking) and "What’s sent"
  opens the privacy page. Share, the ✕, onboarding's Privacy step or turning stats on in
  Settings answers it for good (`askedToShare`, `SharingPrompt`).

Both settings, and the card's answer, are each Mac's own: settings sync neither sends nor applies them.

## Who sends

Setting `WEFT_SHARING_ENDPOINT` to an HTTP or HTTPS base URL enables a receiver for that process.
The scenarios use a loopback test server. With the variable unset, the app sends no install counts,
usage statistics or crash reports.

## Install count

An installation with a configured receiver checks in once per UTC day it runs, whatever the sharing settings, so Weft's
users can be counted exactly (Victor, 18 Nov 2026; there is no switch). `POST
/api/checkin`, 30 s after launch and every 6 hours with the usage stats'
timers; `sharing.json` keeps `installID` and `checkInSentAt`. The body is WeftCore's `InstallCheckIn`:

| Field | Example | Notes |
|---|---|---|
| `id` | `5B0F…` | A random UUID made on the first check-in and kept in `sharing.json`: the same Mac sends the same id every day. A new data folder makes a new one. |
| `version` | `0.1.50` | |
| `arch` | `arm64` | Native Apple silicon build. |

Nothing else, and never anything from the usage stats: the two can't be tied together. Who sends
is the same as above (`SharingService.mayReport`). `weft://debug?sharing=checkin` sends one now; scenario
`install-checkin` checks it goes with sharing off and keeps its id across a relaunch.

## Usage stats

`POST /api/stats`, once per UTC day the app runs (checked 30 s after launch,
every 6 hours and when the user turns usage stats on; `sharing.json` in the data folder keeps `statsSentAt`), so a day's reports
count that day's users who share, per version, chip and macOS. The body is `UsageStats`:

| Field | Example | Notes |
|---|---|---|
| `id` | `5B0F…` | A new random UUID per report: reports can't be linked by id. |
| `version`, `build` | `0.1.38`, `202611100825` | |
| `macOS` | `26.7` | Major and minor only. |
| `arch` | `arm64` | Native Apple silicon build. |
| `memoryGB` | `32` | Rounded. |
| `spaces`, `profiles`, `tabs`, `extensions` | `21–50` | Ranges: 0, 1, 2–3, 4–5, 6–10, 11–20, 21–50, 51–100, 101+. |
| `settings` | `{"httpsOnly": "true"}` | Only settings changed from the default, only those in `UsageStats.reportedSettings` (switches, choices, numbers). |

`UsageStats.unreportedSettings` lists what is never sent (sites, folders, lists, one-time
marks). A test fails when a new setting is in neither list, so each one is a decision.

## Crash reports

macOS writes `~/Library/Logs/DiagnosticReports/Weft-*.ips` (and `Weft Helper (…)-*.ips`). 30 s
after launch Weft looks for ones written since the last look (`sharing.json`'s
`crashesSeenUntil`; the very first look only sets it, so reports from before the choice never
go), at most 5, newest first. Then, by the setting:

- **Ask each time:** "Weft quit unexpectedly" (or "Part of Weft stopped unexpectedly"), with
  Send, Show Report (opens exactly what would be sent in TextEdit) and Don't Send, and an
  "Always send crash reports" checkbox.
- **Send automatically:** sent without a dialog.
- **Never send:** passed over.

`POST /api/crash` with `CrashReports.reduce`'s output, `{ id, header, body }`:

- `id`: a new random UUID.
- `header`: `app_name`, `app_version`, `build_version`, `slice_uuid`, `bundleID`, `bug_type`,
  `os_version`, `name`, `platform`.
- `body`: `exception`, `termination`, `asi`, `ktriageinfo`, `faultingThread`, `threads` (id, name,
  queue, triggered, frames; no registers), `lastExceptionBacktrace`, `usedImages` (name, uuid,
  base, size, arch, bundle id and version; no path), `legacyInfo`, `sharedCache`, `bundleInfo`,
  `cpuType`, `translated`, `procName`, `procRole`, `modelCode`, `osVersion`, `uptime`.

Everything else in the .ips is dropped, among it `crashReporterKey` (the same for every report
from a Mac), `sleepWakeUUID`, `bootSessionUUID`, `userID`, `incident`, `procPath`, the parent and
responsible processes, `vmRegionInfo` (names mapped files), `storeInfo` and `trialInfo`. The
result then goes through `DiagnosticsRedaction` (addresses keep their host, the home folder
becomes `~`). Over 512 KB, only the crashed thread is kept. A failed send isn't retried.
