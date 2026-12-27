import AppKit
import WeftCEF

@MainActor
final class MainWindowController: NSWindowController {
    let browsers = CaptureTestBrowsers()
    var canPickForRill = true
    var selectedTabID: UUID? { browsers.tabID }
    var captureOverlay: CaptureOverlay?
    var captureRequest: (id: UUID, window: NSWindow)?
    var onCaptureFinished: ((CaptureOverlay.Action?, Data?) -> Void)?

    var toasts: [String] = []
    func showToast(_ text: String) { toasts.append(text) }

    func captureFinished(_ action: CaptureOverlay.Action?, _ png: Data?, in peek: LittleWindowController? = nil) {
        captureOverlay = nil
        onCaptureFinished?(action, png)
    }
}

@MainActor
final class LittleWindowController: NSWindowController {
    var browser: WeftBrowser?
    weak var peekParent: MainWindowController?
    weak var captureHost: MainWindowController?
    weak var activeCaptureHost: MainWindowController?
    var isPeek = true
    var isCard = false
    var hasPage = true
    var isParked = false
    var closingPeek = false

    var toasts: [String] = []
    func showToast(_ text: String) { toasts.append(text) }
}

@MainActor
final class CaptureTestBrowsers {
    var visibleRuntime: TabRuntime?
    let tabID = UUID()
    var revision = 0
    var incognito = false
    func findPageContext() -> AskOnPageContext? {
        visibleRuntime.map { AskOnPageContext(tabID: tabID, url: $0.browser.currentURL, incognito: incognito, revision: revision) }
    }
}

@MainActor
final class TabRuntime {
    let browser: WeftBrowser
    var hostWindow: NSWindow?

    init(browser: WeftBrowser) { self.browser = browser }
}

enum EmbeddedPages {
    static func pageViews(of window: NSWindow) -> [NSView]? { window.contentView?.subviews }
}

/// The app's appearance (Theme.swift's), set by the checks.
final class SystemAppearance: @unchecked Sendable {
    static let shared = SystemAppearance()
    var isDark = true
}

struct AskOnPageContext: Equatable {
    let tabID: UUID
    let url: String
    let incognito: Bool
    let revision: Int
}

@MainActor
final class AppDelegate {
    var mainWindows: [MainWindowController] = []
}

/// Capture the callbacks without a real listener. Socket framing and authentication
/// are tested independently of the offscreen browser windows.
@MainActor
final class RillCaptureServer {
    typealias Reply = @MainActor (Data?) -> Void
    static weak var listening: RillCaptureServer?
    static var failStart = false
    let prepare: @MainActor (UUID, UInt32) -> Bool
    let begin: @MainActor (UUID, @escaping Reply) -> Void
    let cancel: @MainActor (UUID) -> Void

    init(socketURL: URL, prepare: @escaping @MainActor (UUID, UInt32) -> Bool,
         begin: @escaping @MainActor (UUID, @escaping Reply) -> Void,
         cancel: @escaping @MainActor (UUID) -> Void) {
        self.prepare = prepare
        self.begin = begin
        self.cancel = cancel
    }

    func start() throws {
        if Self.failStart { throw CocoaError(.fileWriteNoPermission) }
        Self.listening = self
    }

    func stop() { Self.listening = nil }
}
