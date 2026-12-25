import AppKit
import Observation
import WeftCEF

/// A reservation belongs to one foreground document, including reloads of the same URL.
/// The socket never supplies a tab, coordinates, script or capture rectangle.
@MainActor @Observable
final class RillPagePicker {
    static let shared = RillPagePicker()
    private static let preference = "AllowRillPagePicker"
    private(set) var enabled = false
    private(set) var failed = false

    @ObservationIgnored private weak var app: AppDelegate?
    @ObservationIgnored private var server: RillCaptureServer?
    @ObservationIgnored private var active: Reservation?
    private let defaults: UserDefaults
    private let domain: String?
    private let foreground: @MainActor (NSWindow, NSWindow?) -> Bool
    private let pointer: @MainActor () -> CGPoint

    var available: Bool { domain != nil }

    init(defaults: UserDefaults = .standard,
         domain: String? = Bundle.main.bundleIdentifier == "com.zrr1999.weft" && ProcessInfo.processInfo.environment["WEFT_DATA_DIR"] == nil
            ? Bundle.main.bundleIdentifier : nil,
         foreground: @escaping @MainActor (NSWindow, NSWindow?) -> Bool = { window, host in
             // Rill's frozen desktop can occlude the entire browser until ready.
             guard NSApp.isActive, window.isOnActiveSpace, window.isVisible, !window.isMiniaturized else { return false }
             if let key = NSApp.keyWindow, key !== window, key !== host, !(key is CapturePanel && key.parent === window) { return false }
             return NSApp.mainWindow === window || (host != nil && NSApp.mainWindow === host)
         },
         pointer: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }) {
        self.defaults = defaults
        self.domain = domain
        self.foreground = foreground
        self.pointer = pointer
    }

    func start(app: AppDelegate) {
        self.app = app
        // Only an explicit local preference enables the socket, never launch arguments.
        if let domain, defaults.persistentDomain(forName: domain)?[Self.preference] as? Bool == true {
            setEnabled(true)
        }
    }

    func setEnabled(_ value: Bool) {
        guard available, app != nil else { return }
        failed = false
        if value, server == nil {
            let endpoint = RillCaptureServer(socketURL: AppPaths.file("capture.sock"), prepare: { [weak self] id, number in
                self?.prepare(id, number) == true
            }, begin: { [weak self] id, reply in
                self?.begin(id, reply: reply)
            }, cancel: { [weak self] id in
                guard let self, self.active?.id == id else { return }
                self.cancel()
            })
            do {
                try endpoint.start()
                server = endpoint
            } catch {
                failed = true
            }
        } else if !value {
            stop()
        }
        enabled = server != nil
        defaults.set(enabled, forKey: Self.preference)
    }

    func stop() {
        server?.stop()
        server = nil
        enabled = false
        cancel()
    }

    /// Rill has lowered its panel, but the first page image can still be in flight.
    func consumeEscape() -> Bool {
        guard active != nil else { return false }
        cancel()
        return true
    }

    func cancel() {
        if let active { finish(active, png: nil) }
    }

    @MainActor private final class Reservation {
        let id: UUID
        weak var main: MainWindowController?
        let window: NSWindow
        let context: AskOnPageContext
        let rect: NSRect
        let scale: CGFloat
        var overlay: CaptureOverlay?
        var reply: RillCaptureServer.Reply?
        var monitor: Task<Void, Never>?

        init(id: UUID, main: MainWindowController, window: NSWindow, context: AskOnPageContext, rect: NSRect) {
            self.id = id
            self.main = main
            self.window = window
            self.context = context
            self.rect = rect
            self.scale = window.backingScaleFactor
        }
    }

    private func prepare(_ id: UUID, _ number: UInt32) -> Bool {
        guard active == nil, let main = app?.mainWindows.first(where: {
            $0.window?.windowNumber == Int(number) || $0.browsers.visibleRuntime?.hostWindow?.windowNumber == Int(number)
        }), let window = main.window, let runtime = main.browsers.visibleRuntime,
        let context = main.browsers.findPageContext(), let rect = main.pageScreenRect(runtime),
        ContentCapture.allowsRillCapture(url: context.url, incognito: context.incognito),
        main.captureRequest == nil, main.captureOverlay == nil else { return false }

        let reservation = Reservation(id: id, main: main, window: window, context: context, rect: rect)
        guard current(reservation), rect.contains(pointer()) else { return false }
        active = reservation
        main.captureRequest = (id, window)
        return true
    }

    private func current(_ selection: Reservation) -> Bool {
        guard let main = selection.main, main.window === selection.window, main.canPickForRill,
              main.selectedTabID == selection.context.tabID, main.browsers.findPageContext() == selection.context,
              let runtime = main.browsers.visibleRuntime, !runtime.browser.isLoading,
              selection.window.attachedSheet == nil, selection.window.backingScaleFactor == selection.scale,
              main.pageScreenRect(runtime) == selection.rect, foreground(selection.window, runtime.hostWindow) else { return false }
        return true
    }

    private func begin(_ id: UUID, reply: @escaping RillCaptureServer.Reply) {
        guard let selection = active, selection.id == id, selection.reply == nil else { return reply(nil) }
        selection.reply = reply
        guard current(selection), selection.rect.contains(pointer()), let browser = selection.main?.browsers.visibleRuntime?.browser
        else { return cancel() }
        // Recheck synchronously at each handoff. This task also removes a stale
        // overlay when the page changes without any more input from the user.
        selection.monitor = Task { [weak self, weak selection] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let selection, self.active === selection else { return }
                if !self.current(selection) { return self.cancel() }
            }
        }
        browser.sendDevToolsMethod("Page.captureScreenshot", params: #"{"format":"png","captureBeyondViewport":false}"#) { [weak self, weak selection] shot, _ in
            guard selection != nil else { return }
            CapturePixels.prepare(shot) { [weak self, weak selection] pixels in
                guard let self, let selection, self.active === selection else { return }
                guard let pixels, self.current(selection), let main = selection.main, main.captureRequest?.id == id,
                      main.captureOverlay == nil, let browser = main.browsers.visibleRuntime?.browser else { return self.cancel() }
                main.captureRequest = nil
                let overlay = CaptureOverlay(over: selection.window, pageRect: selection.rect, pixels: pixels, browser: browser, forRill: true)
                selection.overlay = overlay
                main.captureOverlay = overlay
                overlay.onFinish = { [weak self, weak selection] _, png in
                    guard let self, let selection, self.active === selection else { return }
                    self.finish(selection, png: self.current(selection) ? png : nil)
                }
            }
        }
    }

    private func finish(_ selection: Reservation, png: Data?) {
        active = nil
        selection.monitor?.cancel()
        if let main = selection.main {
            if main.captureRequest?.id == selection.id { main.captureRequest = nil }
            if main.captureOverlay === selection.overlay { main.captureOverlay = nil }
        }
        selection.overlay?.close()
        selection.reply?(png)
    }
}
