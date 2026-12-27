# Contributing to weft

Thanks for helping. Bug reports with steps to repeat them are the most useful thing
you can send. Code is welcome too, within the few rules below.

## What fits

- **Arc parity by default.** Where Arc had a feature, Weft matches it: the same layout,
  shortcuts, animations and hover states. When you change one, compare it with Arc and
  include a screenshot or clip of both. Arc isn't the only source of truth, though: if
  Arc's way is unintuitive or worse than it could be, open an issue that makes the case,
  and we'll decide it on its merits.
- **Feature proposals.** Describe the problem and the intended interaction in the
  feature request form when Issues is enabled, or in a draft pull request.
  Repositories with an Ideas discussion category use upvotes to surface proposals.
  The weekly cleanup keeps planned or pinned ideas and closes others below five votes
  after 60 days.
- **No cloud AI.** Arc Max-style cloud features (anything that needs an
  API key or sends pages away) are out of scope. The exception is features powered by the device's
  own on-device Apple Intelligence model, which never send anything off it. On the Mac: Ask on
  Page, Tidy Tabs, Tidy Tab Titles, Tidy Downloads, 5-Second Previews and Instant Links (whose
  search queries go to the search engine as a normal search would), shown only when Apple
  Intelligence is turned on. On the iPhone: Browse for Me and Summarize, shown on every iPhone
  that can run Apple Intelligence and asking to turn it on when it's off.
- **Simplified Chinese ships first-class.** Simplified Chinese (`zh-Hans`) is our highest
  localization priority. Include and review its translation in the same pull request as every
  new or changed user-facing string, on Mac and iPhone, including widgets, extensions,
  accessibility labels and bundled plugins. English is also supported and is the development
  and fallback language. The interface follows the system’s per-app language setting. See the
  [String Catalog workflow](docs/development.md#interface-localization).
- **No account, and nothing shared without asking.** Everything stays on the user's Mac. The
  one exception is opt-in: anonymous usage stats and crash reports, off until the user turns
  them on ([docs/sharing.md](docs/sharing.md)). A feature doesn't add to what they send.
- **Native first.** The app is AppKit and SwiftUI; web content is Chromium, Chrome's own framework with a thin layer of Weft's.

For changes that need design feedback, describe the proposed interaction before implementing it.

### Features Arc never had

Parity comes first: Arc is sunset on 22 December 2026, so the first job is that everything
Arc did works in Weft, the way Arc did it. Arc is the reference, not the ceiling, though, and a
new feature fits when:

- **It solves a real problem.** Start from what gets in your way, not from a feature another
  browser has.
- **It builds on what's there.** Tabs, folders, spaces, splits and the command bar cover a
  lot. A new behaviour for one of those beats a new concept, and a new concept has to earn
  its place.
- **It looks like Arc could have shipped it.** It's built from Arc's own parts: its rows,
  pills, menus, spacing and motion. If it needs its own visual language, it probably doesn't
  fit.
- **Nothing leaves the Mac.** No account, server or cloud AI, and no new data in the opt-in
  usage stats or the daily check-in that counts users (docs/sharing.md). On-device Apple Intelligence is fine, and the feature stays hidden when it's
  off, like Tidy Tabs.
- **It stays out of the way.** People who never use it don't see new settings, badges or
  prompts.
- **One person can keep it working.** Prefer features whose ongoing maintenance fits the
  project, including the work to keep the supported languages current.

What feels out of place: anything that needs a sign-in or a server, AI that sends pages
away, a second design language, or a feature that's mostly settings.

Where Weft already differs from Arc, it's one decision at a time with a reason: favorites
belong to each space, and a collapsed space header keeps the space's icon.

Explain the problem, the part of weft it extends and how the interaction would work.

## Getting set up

    git clone https://github.com/zrr1999/weft.git
    cd weft
    scripts/build.sh          # fetches the engine on first run, builds build/weft.app
    scripts/build.sh debug    # debug build
    scripts/dev.sh            # dev loop: debug WeftDev.app, rebuilds + relaunches on save

You need macOS 14+ on Apple silicon and Xcode 16+. With
[mise](https://mise.jdx.dev/) (`brew install mise`), `mise install` installs the locked
tools (`prek`, `uv`, and `node`) and configures Git hooks, `mise tasks` lists every script
with what it does, and `mise run build debug` runs `scripts/build.sh debug`.
[docs/development.md](docs/development.md) has the code layout, the `weft://` scripting
hooks and how to run a test instance next to your daily Weft.

The iPhone app needs no Chromium, only Xcode 26 with the iOS platform
(`xcodebuild -downloadPlatform iOS`):

    scripts/ios.sh build                          # builds into build/ios
    scripts/ios.sh run -WeftOpenURL https://example.com
    scripts/ios.sh test WeftUITests/PageMenuTests  # one UI test class

It matches Arc Search where the Mac app matches Arc; [docs/ios.md](docs/ios.md) has its layout
and [docs/ios-parity.md](docs/ios-parity.md) what's done and what's missing. Bugs and requests
for either app use the same issue forms, which ask which app it is.

## Sending a change

1. Fork and branch from `main`. Keep each PR focused. If a change depends on another
   open PR, branch from that PR and target its branch.
2. Match the code around you: naming, comments and structure. Doc comments say *why*,
   not what.
3. Run the app and `scripts/test.sh`. Include a regression test for a bug the suite can
   exercise. See [development tests](docs/development.md#tests).
4. Don't touch the release pipeline, signing or the engine pin unless that's the point of
   the PR. Releases are cut by the maintainer.

### Commit messages and pull requests

Commit subjects and English PR titles use the ZenDev `zendev` profile.
The format is `<gitmoji> <type>(<scope>): <subject>` with an optional scope, for example
`🐛 fix(tabs): preserve focus when closing a pinned tab` or `📝 docs: explain update channels`.
The gitmoji must match the change type. GitHub uses the PR title as the squash commit subject.
The rules and supported types are in [ZenDev's message guide](https://github.com/zendev-lab/zendev/blob/v0.7.0/docs/guides/message-checks.md).

`mise install` installs locked [prek](https://prek.j178.dev/) and prepares Git hooks
shared by all worktrees of the clone. You can run it again from any linked worktree.
`mise run check` runs the static hook gate locally. The
`commit-msg` hook fixes unambiguous subjects and reports the ones that need your choice.
The **All Required Checks Passed (Policy)** check validates the title and the section headings of human-authored PRs.

Use the [PR template](.github/pull_request_template.md). The body may be in Chinese.
Explain the motivation and final behavior. For browser changes, describe what you did on the Mac or
iPhone and what you saw. For UI changes, embed a screenshot as a GitHub PR attachment.
Include the same scene in Arc or Arc Search for parity work and add a recording when motion matters.
Use the optional sections for material limitations and concrete follow-up work.

[docs/reviewing.md](docs/reviewing.md) lists what a review checks, so you can check it first.

A Boost needs one `boost.json` in
[boosts/](boosts/README.md), which says what a gallery Boost may do and how to send one.

## Chromium

The engine is Chrome's own framework, built from a Chrome stable tag with Weft's layer
(`engine/chromium/weft`), H.264/AAC and the patches in `engine/chromium/patches`
([docs/chromium-engine.md](docs/chromium-engine.md)). Its version is pinned in
`engine/chromium/RELEASE`. `scripts/fetch-engine.sh` downloads that published Apple silicon build, so you
never need to build Chromium yourself. If your fix needs a change inside the engine, say so in
the issue first: the maintainer rebuilds the engine for it, and every patch has to be carried
through each Chrome update.

## Conduct and governance

Everyone in Weft's spaces follows the [Code of Conduct](CODE_OF_CONDUCT.md).
[GOVERNANCE.md](GOVERNANCE.md) says who decides what, and how.

## Security

Please don't open public issues for vulnerabilities. See [SECURITY.md](SECURITY.md).

## Licence

By contributing you agree that your contribution is licensed under the
[MIT licence](LICENSE).
