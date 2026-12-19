# Chromium patch lifecycle

`series` defines the order used by engine builds. For every product patch, record where it came from,
the behavior to preserve and a concrete condition for removal here. When adding a patch, add a regression
test or identify the existing scenario that covers it in the PR. When retiring one, remove its file,
series entry and row together. Run the relevant regression on a framework built without it.

- **Cra** refers to the [upstream sources](https://github.com/VictorKildahl/cra/tree/b828c7be823ee03be659dc213533d561f07f7fcb/engine/chromium/patches)
  in the [original import](https://github.com/zrr1999/weft/tree/a36c306e5c0ef560bf21e12ab75e7459d0165414/engine/chromium/patches).
  Names and symbols were adapted for Weft. Some changes address Chrome bugs, others implement app policy.
- **ungoogled** refers to [ungoogled-chromium at 8c886df](https://github.com/ungoogled-software/ungoogled-chromium/tree/8c886df),
  imported from 157.0.8103.78 under [BSD-3-Clause](ungoogled/LICENSE). Review the service exclusions in `series` before refreshing.
- For a **Chromium security backport**, keep the CVE and failure description, original commit hash, a
  `Bug:` line with the Chromium bug numbers and a “Drop it when …” condition in the patch header instead of a
  table row. Confirm that the pinned tag actually contains the fix before removing it. A higher major
  version alone is insufficient. Keep the release security check in place.

## Updating Chromium

1. Run `python3 -I Tests/test_apply_patches.py` for the offline inventory and replay tests.
2. Run `python3 -I engine/chromium/apply-patches.py --check-upstream` from the repository root.
   Set `ENGINE_VERSION` to a candidate four-part Chromium tag to check it before changing the pin.
   The command downloads just the affected paths from Chromium's GitHub mirror into a temporary directory,
   then runs the same ordered `git apply` operations and startup hooks as a source build. No hunk context
   is discarded. A changed line number alone is fine. The check never writes to a Chromium checkout.
3. On failure, inspect the upstream change and the earlier patches in order. Retire obsolete fixes or
   rebase the remaining change, then repeat both checks. Review the conditions below even if the series
   still applies. The startup hooks live in [apply-patches.py](../apply-patches.py) and can retire when
   Chrome provides the app delegate, entry point, framework exports and build dependency directly.
4. Build the engine for behavior changes and run the relevant [page feature checks](../../../docs/web-features.md).
   Applying the series verifies source compatibility only. It cannot attest to a prebuilt Cra binary's
   contents, compilation, signing, profile compatibility or security coverage.

## Product patches in application order

| Patch | Source | Purpose | Remove when |
| --- | --- | --- | --- |
| `auto-pip-tab-hidden.patch` | Cra | Offer automatic Picture in Picture to calls when the tab hides. | The embedder can query call eligibility and trigger PiP on visibility changes. |
| `blocked-popups.patch` | Cra | Update the toolbar when a popup is blocked, shown or cleared. | The public observer reports the list and navigation resets for each tab. |
| `extension-profiles.patch` | Cra | Load each unpacked extension only in its assigned profiles. | The loader accepts a per-profile path list and keeps new profiles isolated. |
| `extension-reload-location.patch` | Cra | Preserve the command-line install location on reload. | Reload keeps the original location without imposing developer mode. |
| `extension-side-panels.patch` | Cra | Expose hosted panels as side panels to extension APIs. | Messaging and view-type tests recognize a panel without a fabricated tab. |
| `extensions-action-updates.patch` | Cra | Send new extension icons and badge state to the toolbar. | An observer provides per-tab action updates including high-resolution icons. |
| `extensions-manifest-v2.patch` | Cra | Keep existing Manifest V2 installations usable. | The supported extension set has migrated or the engine loads V2 without intervention. |
| `keychain-service-name.patch` | Cra | Use Weft Safe Storage for Weft profiles, independent of Cra. | Chromium supports selecting the app’s service at runtime and upgrades can still decrypt Weft profiles. |
| `page-live-connections.patch` | Cra | Exclude active WebSocket and WebTransport pages from freezing. | The lifecycle manager protects both connection types and exposes their live state. |
| `safe-browsing-update-interval.patch` | Cra | Space successful list refreshes to fit the shared key quota. | The update service can sustain the normal refresh cadence across all clients. |
| `settings-no-on-startup.patch` | Cra | Hide Chrome startup controls that conflict with Weft session restore. | The embedded settings surface omits those controls by configuration. |
| `speech-on-device.patch` | Cra | Run speech recognition locally with SODA. | The engine enforces local recognition and fails closed for missing languages. |
| `webauthn-keychain-access-group.patch` | Cra | Derive the passkey access group from the running app's signing identity. | Signed builds can create and recover passkeys with the same group by default. |
| `extension-install-ui-null-tab.patch` | Cra | Suppress the unparented post-install bubble on a hidden toolbar. | A Web Store install succeeds without creating a detached window. |
| `weft-hosted-pages.patch` | Cra | Mark pages whose views live in Weft windows. | Chromium exposes equivalent host and visibility information to all consumers. |
| `page-activate.patch` | Cra | Route page focus and notification clicks to the owning Weft tab. | The delegate receives both activation paths without raising a hidden browser. |
| `extension-tab-activate.patch` | Cra | Honor extension requests to select an existing tab. | Updating the active tab selects the right Weft tab through the regular delegate. |
| `extension-window-focus.patch` | Cra | Keep extension focus requests from raising hidden windows or stealing focus. | The extension window API targets Weft windows and respects background focus. |
| `weft-hidden-pages-tabs-query.patch` | Cra | Keep spare and profile keeper pages out of extension tab queries. | Tab enumeration excludes both types of internal pages. |
| `weft-shown-pages-tabs-discard.patch` | Cra | Protect visible tabs from extension discard requests. | Discard checks visibility in every Weft window, including split and Little windows. |
| `extension-popup-no-popout-wait.patch` | Cra | Skip waiting for a hidden toolbar animation. | Action popups open promptly when there is no visible toolbar. |
| `translate-ui.patch` | Cra | Send translation state to Weft's toolbar and popover. | The public translation delegate provides all stages and suppresses Chrome's bubble. |
| `weft-prefs.patch` | Cra | Register the fingerprinting protection preference set by Weft on profile load. | Every dependent preference is registered by the embedder through a supported hook. |
| `weft-keys.patch` | Cra | Route reserved and unhandled shortcuts to the app menu. | The keyboard delegate delivers both paths without running Chrome shortcuts. |
| `weft-downloads.patch` | Cra | Let the app choose a download destination. | The download delegate can present a save panel on the visible window. |
| `weft-permissions.patch` | Cra | Present permission requests in Weft. | An embedder prompt factory owns the full request and response lifecycle. |
| `weft-permission-tabs.patch` | Cra | Accept permissions from visible pages outside the hidden browser's active tab. | The request manager uses actual page visibility in multiple windows and splits. |
| `weft-fullscreen-status.patch` | Cra | Expose page fullscreen transitions and link hover targets. | Both signals reach the app through standard WebContents callbacks. |
| `weft-devtools.patch` | Cra | Dock the DevTools frontend in Weft's card. | The supported frontend host can attach, resize and detach in Weft. |
| `weft-download-tabs.patch` | Cra | Leave the source tab's lifetime to Weft after a download. | Download completion no longer closes a hosted tab on its own. |
| `weft-content-blocking.patch` | Cra | Run native network filtering before extension request processing. | A supported interception point provides the same navigation context and ordering. |
| `weft-private-content-filter.patch` | Cra | Provision the bundled filter per profile and respect private-window choices. | The installer preserves explicit permissions across restarts and profile creation. |
| `weft-demand-content-filter.patch` | Cra | Start and stop the filter worker and rules on demand. | A supported API toggles worker and rules together without resetting user choices. |
| `weft-page-menu.patch` | Cra | Build and dispatch Weft's page context menu. | Menu delegates can replace items and dispatch native and extension commands. |
| `context-menu-embedded-view.patch` | Cra | Anchor the native page menu to a view outside a Views widget. | Right-click and spellcheck menus open in the correct AppKit window. |
| `weft-relaunch.patch` | Cra | Forward URLs from a second launch to the running app. | The single-instance callback hands all launch URLs to Weft once. |
| `weft-links.patch` | Cra | Route Peek, WebKit and external app links through Weft. | Navigation delegates cover all three paths including external-app consent. |
| `fingerprinting-protection.patch` | Cra | Apply profile, session and site scoped fingerprinting protection. | Equivalent isolation is available under the existing per-profile setting. |
| `weft-about-no-update-check.patch` | Cra | Avoid a broken Google updater check on the About page. | The About page recognizes Sparkle or suppresses the unavailable Google updater. |
| `tab-group-sync-closed-window.patch` | Cra | Skip group restoration for a browser already closed. | Delayed group connection verifies window lifetime and the restore crash stays fixed. |
| `weft-extension-dialogs-parent.patch` | Cra | Parent extension dialogs on the visible app window. | Extension dialogs follow the actual tab host through window changes. |
| `weft-locale.patch` | Cra | Use the language chosen from the framework's installed locales. | Chrome selects the same macOS language when its resources live in the framework. |
| `weft-fedcm-dialog.patch` | Cra | Parent federated sign-in dialogs without dereferencing a missing widget. | FedCM sign-in opens and dismisses safely over a hosted page. |
| `ungoogled/disable-profile-avatar-downloading.patch` | ungoogled | Avoid background profile avatar downloads. | Profile setup and editing use local avatars only. |
| `ungoogled/disable-domain-reliability.patch` | ungoogled | Disable domain reliability reports and baked-in reporting targets. | The reporting service and target list are absent or disabled by the build. |
| `ungoogled/disable-fonts-googleapis-references.patch` | ungoogled | Make internal pages load fonts locally. | Built-in pages have no remaining Google Fonts requests. |
| `ungoogled/disable-webrtc-log-uploader.patch` | ungoogled | Prevent WebRTC diagnostic log uploads. | Diagnostics can stay local with the uploader disabled by policy. |
| `ungoogled/disable-network-time-tracker.patch` | ungoogled | Skip background queries to the network time service. | The network time tracker can be disabled for every profile at startup. |
| `ungoogled/disable-mei-preload.patch` | ungoogled | Omit preloaded site media engagement rankings. | The build excludes the ranking data and derives engagement locally. |
| `ungoogled/disable-fetching-field-trials.patch` | ungoogled | Stop remote field trial seed downloads. | The variations service starts without fetching remote seeds. |
| `ungoogled/0003-disable-autofill-download-manager.patch` | ungoogled | Disable form crowdsourcing traffic. | Form classification works locally with both queries and uploads disabled. |
| `ungoogled/0021-disable-rlz.patch` | ungoogled | Disable RLZ distribution tracking at build time. | RLZ is excluded by upstream build configuration. |
| `ungoogled/safe_browsing-disable-incident-reporting.patch` | ungoogled | Disable incident uploads while retaining Safe Browsing checks. | Incident reporting can stay off independently of protection and list updates. |
| `ungoogled/safe_browsing-disable-reporting-of-safebrowsing-over.patch` | ungoogled | Suppress client phishing reports and override reporting. | The browser can keep local warnings without sending these reports. |
| `ungoogled/disable-untraceable-urls.patch` | ungoogled | Remove the hard-coded RLZ financial ping destination. | The ping code or its embedded endpoint disappears upstream. |
| `ungoogled/disable-intranet-redirect-detector.patch` | ungoogled | Stop automatic probes for intranet DNS redirects. | Startup and network changes produce no speculative intranet probes. |
| `ungoogled/disable-dial-repeating-discovery.patch` | ungoogled | Avoid unsolicited repeated DIAL discovery traffic. | Device discovery runs only on demand. |
| `weft-session-cookies.patch` | Cra | Keep session cookies when Weft restores its own tabs. | A restart preserves session cookies without using Chrome's session restore UI. |
| `weft-page-compositor.patch` | Cra | Reuse compositors without drawing hidden pages continuously. | Hide and show transitions retain fast first frames with idle rendering stopped. |
| `secure-input-active-app.patch` | Cra | Release Secure Input when the app loses focus. | Switching apps from a password field reliably releases and restores Secure Input. |
| `weft-alerts-helper-launch.patch` | Cra | Recognize the macOS alerts helper on launch. | A notification click after quit starts the right helper without a custom launch route. |
| `webstore-installer-own-install.patch` | Cra | Distinguish a Web Store install from a simultaneous folder reload. | The installer only completes for its own internal installation. |
| `weft-file-picker-window.patch` | Cra | Show upload and save panels on the page's visible window. | Native file choosers follow the actual page host and pass the web features scenarios. |
| `weft-page-dialogs.patch` | Cra | Place tab-modal dialogs over the visible page. | Dialog placement and bounds derive from the hosted page instead of the hidden strip. |
| `weft-native-page-dialogs.patch` | Cra | Use native macOS sheets for JavaScript dialogs. | Alert, confirm and prompt work on the visible window through normal delegates. |
| `weft-browser-element-checks.patch` | Cra | Avoid fatal element lookups for hidden browser views. | Upstream event handlers tolerate untracked views and the element audit passes. |
| `weft-page-hang.patch` | Cra | Keep hang detection active during passive DevTools sessions. | Chromium distinguishes passive clients from debuggers that can pause a renderer. |
| `weft-payments-window.patch` | Cra | Recognize a visible hosted page for Payment Request. | Payment UI opens from an active host window and stays blocked in the background. |
| `weft-download-dock-badge.patch` | Cra | Exclude hidden downloads and extension installs from the Dock count. | The Dock badge counts exactly the downloads shown in Weft. |
| `weft-exclusive-access-notice.patch` | Cra | Present escape instructions for pointer and keyboard lock in Weft. | The embedder receives all lock notifications without a hidden Chrome bubble. |
| `weft-extension-popup-window.patch` | Cra | Check the active Weft window for extension popups. | Popup activation and dismissal follow the visible window across focus changes. |
| `extension-store-copies-install-type.patch` | Cra | Report imported Web Store copies as normal installs. | The importer preserves store install identity without misclassifying unpacked extensions. |
| `weft-boost-tint.patch` | Cra | Apply Boost colorization while sparing images. | An engine color filter reproduces the Boost palette and preserves images. |
| `weft-cast-dialog.patch` | Cra | Anchor the Presentation API chooser to the visible page. | Presentation requests show a usable chooser in the hosting AppKit window. |
| `renderer-startup-reused-process.patch` | Cra | Handle a renderer host reused during an exit callback. | The macOS reuse-during-exit regression completes without a startup assertion. |
| `weft-close-without-asking.patch` | Cra | Avoid a second Leave Site prompt on tabs being closed by Weft. | An embedder close policy runs beforeunload once and honors the close decision. |
| `weft-history-no-expiry.patch` | Cra | Keep older visits searchable beyond Chrome's 90-day cutoff. | A supported retention policy preserves old visits while still allowing explicit deletion. |
| `weft-page-window-bounds.patch` | Cra | Compute page bounds from the AppKit host. | Window coordinates, resizing and page geometry match the visible host across screens. |
| `weft-download-started-animation.patch` | Cra | Avoid Chrome's second download animation toward an invisible toolbar. | The app can supply the only download animation through configuration. |
| `extension-managed-by-weft.patch` | Cra | Explain which shared extensions are managed by Weft. | The extensions UI can label the app's management source directly. |
| `weft-hidden-filter-helper.patch` | Cra | Hide the bundled filtering helper from extension management UI. | The helper can run as an internal component controlled only by Privacy settings. |
| `extension-shared-storage.patch` | Cra | Route shared extension storage to the selected home profile. | A supported storage backend shares local and sync keys without sharing site data. |
| `extension-shared-remove-hint.patch` | Cra | Explain where to remove a shared extension. | Native management UI points users to Weft and prevents conflicting removal. |
| `weft-page-host-tab-strip.patch` | Cra | Skip hidden tab strip animations that outlive closing pages. | The tab-close animation crash regression passes with normal strip handling. |
| `weft-allocator-zone-fallback.patch` | Cra | Protect concurrent allocations during macOS zone registration. | PartitionAlloc keeps the system zone reachable throughout AppKit startup. |
| `weft-service-worker-bfcache-evict.patch` | Cra | Evict cached clients through their controlling service worker. | Cross-version postMessage evicts the right client without corrupting controller maps. |
