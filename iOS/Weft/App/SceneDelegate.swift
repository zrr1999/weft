import WeftCore
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var browser: BrowserViewController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let directory = LaunchOptions.dataDirectory
        let browser = BrowserViewController(store: TabStore(directory: directory), settings: MobileSettingsStore(directory: directory))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = browser
        // Tests and screenshots can ask for one appearance whatever the device's is.
        if let style = LaunchOptions.appearance { window.overrideUserInterfaceStyle = style }
        window.makeKeyAndVisible()
        self.window = window
        self.browser = browser
        let opened = connectionOptions.urlContexts.first?.url
        if let action = opened.flatMap(LaunchAction.init(link:)) {
            LaunchAction.pending = action
        } else if let url = LaunchOptions.openURL ?? opened?.absoluteString {
            browser.loadViewIfNeeded()
            browser.open(url)
        }
        if let action = (connectionOptions.shortcutItem?.type ?? LaunchOptions.value("WeftShortcut")).flatMap(LaunchAction.init(shortcutType:)) {
            LaunchAction.pending = action
        }
    }

    /// A home-screen quick action while the app is running.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let action = LaunchAction(shortcutType: shortcutItem.type) else { return completionHandler(false) }
        LaunchAction.perform(action)
        completionHandler(true)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let context = URLContexts.first else { return }
        let url = context.url
        if url.scheme == "weft" {
            guard var action = LaunchAction(link: url) else { return }
            // Another app may bring the search sheet up, but not start the microphone: only
            // Weft's own widget does that.
            let fromElsewhere = context.options.sourceApplication.map { source in
                guard let own = Bundle.main.bundleIdentifier else { return true }
                return source != own && !source.hasPrefix(own + ".")
            } ?? false
            if fromElsewhere, action == .voiceSearch { action = .search(nil) }
            LaunchAction.perform(action)
            return
        }
        browser?.open(url.absoluteString)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        browser?.store.saveHistories()
        browser?.store.saveNow()
    }
}

/// What a test run passes on the command line: `-WeftDataDir <path>` for a data folder of its own
/// (`fresh` for an empty one), `-WeftOpenURL <address>` to start on a page, `-WeftType <text>` to
/// start with that typed in the search field, `-WeftSearch NO` to launch without the search sheet,
/// `-WeftFakeModel YES` for canned answers in place of the on-device model, `-WeftSummarize YES`
/// to summarize the first page once it has loaded, `-WeftSyncDir <folder>` for the folder the Mac's
/// sidebar syncs into (`demo` for a made-up sidebar with two Spaces), `-WeftFakeVoice <text>` for
/// what voice search hears instead of the microphone (`-WeftShowVoice YES` holds the voice overlay
/// up with it, for a screenshot), `-WeftOnboarding YES` to show onboarding on a test's data folder,
/// `-WeftCountHaptics YES` to count every tick: the bar's buttons and the page menu's controls in
/// their accessibility value, and pull to refresh's in the hidden total (PressHaptics). `-WeftHoldPill YES`
/// for the New Tab pill to stay pressed in, as under a finger.
enum LaunchOptions {
    /// The argument after `-<name>` on the command line, exactly as given. (UserDefaults would
    /// read it as a property list and drop quotes from it.)
    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-" + name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Worked out once: every store of a launch shares the folder.
    static let dataDirectory: URL = {
        guard let value = LaunchOptions.value("WeftDataDir") else { return TabStore.defaultDirectory }
        if value == "fresh" {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Weft-\(UUID().uuidString)", isDirectory: true)
        }
        return URL(fileURLWithPath: value, isDirectory: true)
    }()

    static var openURL: String? { LaunchOptions.value("WeftOpenURL") }
    static var typedText: String? { LaunchOptions.value("WeftType") }
    static var skipsSearch: Bool { LaunchOptions.value("WeftSearch") == "NO" }
    static var fakeModel: Bool { LaunchOptions.value("WeftFakeModel") == "YES" }
    /// First launch shows onboarding; a test's own data folder skips it unless `-WeftOnboarding YES`.
    static func showsOnboarding(seen: Bool) -> Bool {
        if let asked = LaunchOptions.value("WeftOnboarding") { return asked == "YES" }
        return !seen && LaunchOptions.value("WeftDataDir") == nil
    }

    static var fakeVoice: String? { LaunchOptions.value("WeftFakeVoice") }
    static var showsVoiceOverlay: Bool { LaunchOptions.value("WeftShowVoice") == "YES" }
    /// `-WeftHoldConnecting YES` keeps the Spaces sheet on "Connecting", for a screenshot.
    static var holdsConnecting: Bool { LaunchOptions.value("WeftHoldConnecting") == "YES" }
    /// `-WeftHoldPill YES` keeps the New Tab pill pressed in, as under a finger, for a test to measure.
    static var holdsPill: Bool { LaunchOptions.value("WeftHoldPill") == "YES" }
    static var summarizesFirstPage: Bool { LaunchOptions.value("WeftSummarize") == "YES" }
    /// `-WeftAIState off|preparing|unsupported` stands in for Apple Intelligence's state in tests.
    static var aiState: MobileAIState? {
        switch LaunchOptions.value("WeftAIState") {
        case "off": return .turnedOff
        case "preparing": return .preparing
        case "unsupported": return .unsupported
        case "ready": return .ready
        default: return nil
        }
    }

    /// `-WeftAppearance dark` or `light`.
    static var appearance: UIUserInterfaceStyle? {
        switch LaunchOptions.value("WeftAppearance") {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}
