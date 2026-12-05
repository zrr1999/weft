# Security

## Reporting a vulnerability

Use the private reporting button on the [weft Security page](https://github.com/zrr1999/weft/security)
when available. If it is unavailable, ask a maintainer for a private contact channel
before sharing details.
For a problem confirmed in upstream Cra, use its [private reporting form](https://github.com/VictorKildahl/cra/security/advisories/new).

## Supported versions

Only the latest release is supported. Weft updates itself, and fixes are not backported.

## Scope

In scope: anything Weft adds on top of Chromium, for example

- the `weft://` scheme and what pages or other apps can reach through it
- import from other browsers, and the passwords and cookies it moves
- the update feed and signature checks (Sparkle)
- extensions, native messaging hosts and the Chrome Web Store install flow
- Weft's layer and patches in the engine (`engine/chromium`) and the switches Weft starts Chromium with
- passkeys, Safe Storage and other Keychain use

Out of scope: bugs in Chromium itself, which belong with the
[Chromium project](https://www.chromium.org/Home/chromium-security/reporting-security-bugs/).
If Weft ships a Chromium version with a known, fixed vulnerability for longer than a few
days, that is worth an ordinary issue.

In builds without a Google Safe Browsing API key, Weft has
no Google Safe Browsing, so there are no warnings for known phishing or malware pages.
