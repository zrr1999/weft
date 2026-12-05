import AppKit
import WeftCEF

/// Chrome's external protocol dialog for a page in either engine: a link, target=_blank link or
/// window.open to another app's address (AppLinks) opens no tab. "Open Spotify?" comes up over
/// the page that asked, and macOS opens the app, as in Arc (GitHub #207: Spotify's "Open in
/// Desktop app" left a blank spotify: tab). A Chromium page's same-tab links keep Chrome's own
/// dialog (WeftCEF's OnProtocolExecution).
@MainActor
enum AppLinkPrompt {
    /// The app macOS opens `target` with. Scenarios make Weft that app for a scheme (`debugSchemesOwnedByWeft`).
    private static func application(toOpen target: URL) -> URL? {
        if let scheme = target.scheme?.lowercased(), debugSchemesOwnedByWeft.contains(scheme) { return Bundle.main.bundleURL }
        return NSWorkspace.shared.urlForApplication(toOpen: target)
    }

    /// Whether `app` is Weft (this copy, or another one macOS would hand the link to): AppLinks.handsBackToWeft.
    private static func isWeft(_ app: URL) -> Bool {
        AppLinks.handsBackToWeft(handlerBundleID: Bundle(url: app)?.bundleIdentifier, handlerPath: app.standardizedFileURL.path,
                                ownBundleID: Bundle.main.bundleIdentifier, ownPath: Bundle.main.bundleURL.standardizedFileURL.path)
    }

    /// `weft://debug?appLinkOwnedByWeft=<scheme>` (#821): Weft stands as the Mac's app for the scheme, as when it was made
    /// the mail app, without touching the Mac's real choice. Handing such an address to macOS comes back as a link from
    /// another app, as macOS sends it, at most five times so a copy without the fix can't freeze for good.
    static var debugSchemesOwnedByWeft: Set<String> = []
    private static var debugHandedBack = 0

    /// Gives `target` to the app macOS has for it.
    private static func handOver(_ target: URL) {
        if let scheme = target.scheme?.lowercased(), debugSchemesOwnedByWeft.contains(scheme) {
            debugHandedBack += 1
            WeftLog.note("macOS hands \(scheme): back to Weft (\(debugHandedBack))")
            guard debugHandedBack <= 5 else { return }
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.openExternalURL(target.absoluteString) }
            return
        }
        NSWorkspace.shared.open(target)
    }

    /// Chromium's new tabs and windows (WeftCEF's OnBeforePopup) and a page's own navigation to
    /// another app (the engine's HandleExternalProtocol) come here first. The page's own redirect
    /// gets Chrome's flood guard, as WebKit pages do: asked once per page load. Slack's
    /// "Launching…" page after a browser sign-in has no button to click, so it was dropped (#560).
    static func install() {
        WeftCEFRuntime.setAppLinkHandler { browser, url, userGesture in
            MainActor.assumeIsolated {
                handle(url, from: browser, userGesture: userGesture || mayAskWithoutClick(url, from: browser))
            }
        }
    }

    /// An address typed in a command bar and sent with Return (#604): another app's opens it here and
    /// needs no tab; the caller loads a page, searches an address no app opens, and drops a refused one.
    static func openTyped(_ url: String) -> AppLinks.Typed {
        let target = URL(string: url)
        let app = target.flatMap { application(toOpen: $0) }
        let typed = AppLinks.typed(url, hasApp: app != nil, appIsWeft: app.map(isWeft) ?? false)
        let scheme = url.prefix { $0 != ":" }.lowercased() + ":"
        switch typed {
        case .load: break
        case .openApp:
            let name = app.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? "?"
            WeftLog.note("command bar opens \(name) for \(scheme)")
            if let target { handOver(target) }
        case .search: WeftLog.note("command bar: no app opens \(scheme)\(app.map(isWeft) == true ? " but Weft" : ""), searched")
        case .refuse: WeftLog.note("command bar can't open \(scheme) (refused)")
        }
        return typed
    }

    /// A Chromium page committed in its main frame (a new page or a reload; its tab's or Little
    /// Window's delegate says so): its own redirect may ask once again.
    static func pageLoaded(_ browser: WeftBrowser) {
        redirectGuards.object(forKey: browser)?.value.pageLoaded()
    }

    /// Only another app's address or mail spends the page's one go (#684); a refused scheme doesn't, and a
    /// boost still needs a click.
    private static func mayAskWithoutClick(_ url: String, from browser: WeftBrowser) -> Bool {
        guard AppLinks.mayGoWithoutClick(url), !BoostInstall.isBoostLink(url) else { return false }
        return redirectGuard(for: browser).value.mayAsk(userGesture: false)
    }

    /// Each Chromium page's `AppLinks.RedirectGuard`, gone with its page.
    private static let redirectGuards = NSMapTable<WeftBrowser, GuardBox>.weakToStrongObjects()
    private final class GuardBox { var value = AppLinks.RedirectGuard() }
    private static func redirectGuard(for browser: WeftBrowser) -> GuardBox {
        if let box = redirectGuards.object(forKey: browser) { return box }
        let box = GuardBox()
        redirectGuards.setObject(box, forKey: browser)
        return box
    }

    /// Whether `url` is another app's. Then it is dealt with here (asked about, opened or
    /// refused) and must not load or open a tab. Without a click (`userGesture`) nothing opens.
    @discardableResult
    static func handle(_ url: String, from browser: WeftBrowser, userGesture: Bool) -> Bool {
        // The gallery's Open in Weft, clicked in Weft itself: no "Open Weft?" first, straight to the
        // question about the boost. Without a click nothing is asked.
        if BoostInstall.isBoostLink(url) {
            let page = browser.isIncognito ? "(incognito)" : WeftLog.host(browser.currentURL)
            if userGesture { BoostInstall.offer(url, over: browser.containerView.window, from: page) }
            else { WeftLog.note("page \(page) can't offer a boost (no click)") }
            return true
        }
        let kind = AppLinks.kind(of: url)
        if kind == .page { return false }
        let page = browser.isIncognito ? "(incognito)" : WeftLog.host(browser.currentURL)
        let scheme = url.prefix { $0 != ":" }.lowercased() + ":"
        guard kind != .refused, userGesture, let target = URL(string: url) else {
            WeftLog.note("page \(page) can't open \(scheme) \(kind == .refused ? "(refused)" : "(no click)")")
            return true
        }
        // No app for it: nothing happens, as in Chrome.
        guard let app = application(toOpen: target) else {
            WeftLog.note("page \(page) wants \(scheme), no app opens it")
            closeIfBlank(browser, scheme: scheme)
            return true
        }
        // Weft is the Mac's app for it (made the mail app): macOS would hand it straight back, to a Little Window
        // that hands it over again, without end (#821). Nothing opens, as in Chrome.
        if isWeft(app) {
            WeftLog.note("page \(page) wants \(scheme), Weft is the app for it: not handed back to itself")
            closeIfBlank(browser, scheme: scheme)
            return true
        }
        let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
        // What the engine knows about the origin that started it, while it asks (#785): Chrome's dialog names that
        // origin, and an origin the user always allowed opens the app without asking. An older engine says nothing.
        let context = (WeftCEFRuntime.self as AnyObject).responds(to: NSSelectorFromString("appLinkInitiatingOrigin"))
        let origin = context ? WeftCEFRuntime.appLinkInitiatingOrigin() : nil
        let rememberable = context && WeftCEFRuntime.appLinkOriginIsRememberable()
        if kind == .asksFirst, context, WeftCEFRuntime.appLinkAllowedWithoutAsking() {
            WeftLog.note("page \(page) opens \(name) for \(scheme): always allowed")
            handOver(target)
            closeIfBlank(browser, scheme: scheme)
            return true
        }
        if kind == .opens {
            WeftLog.note("page \(page) opens \(name) for \(scheme)")
            handOver(target)
            closeIfBlank(browser, scheme: scheme)
            return true
        }
        // One question at a time: a page asking again while it is up gets nothing.
        guard let window = browser.containerView.window, window.attachedSheet == nil else {
            WeftLog.note("page \(page) asks for \(name) again, already asking")
            return true
        }
        let ask = AppLinks.ask(app: name, initiator: origin, rememberable: rememberable, pageHost: URL(string: browser.currentURL)?.host)
        WeftLog.note("page \(page) asks to open \(name) for \(scheme)" + (ask.alwaysAllow == nil ? "" : ", always allow offered for \(origin ?? "?")"))
        let alert = AppDialog(title: ask.title, message: ask.message, actions: [DialogAction(String(localized: "Open \(name)")), .cancel],
                              suppressionTitle: ask.alwaysAllow)
        alert.present(over: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            // "Always allow": kept in the page's profile as Chrome keeps it, so this origin opens the app from now on.
            if alert.isSuppressed, let origin, browser.responds(to: #selector(WeftBrowser.allowAppLink(scheme:fromOrigin:))) {
                browser.allowAppLink(scheme: String(scheme.dropLast()), fromOrigin: origin)
                WeftLog.note("page \(page) always allows \(scheme) for its origin")
            }
            handOver(target)
            closeIfBlank(browser, scheme: scheme)
        }
        return true
    }

    /// A new tab or window that never showed a page and was only sent to the app's address goes, as Chrome
    /// closes it (AppLinks.closesRequester, #684). It closes itself, as a finished sign-in pop-up does, so its
    /// tab or Little Window goes the way window.close() takes it.
    private static func closeIfBlank(_ browser: WeftBrowser, scheme: String) {
        guard AppLinks.closesRequester(currentURL: browser.currentURL, canGoBack: browser.canGoBack) else { return }
        WeftLog.note("blank page closes: it only took \(scheme) to an app")
        browser.executeJavaScript("window.close()")
    }
}
