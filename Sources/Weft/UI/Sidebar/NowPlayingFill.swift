import AppKit

/// AppKit blurs what is behind the window, so tab rows never show through the card.
/// The overlay supplies the player's tint, or its opaque fill in full screen.
@MainActor
final class NowPlayingFillView: NSView {
    var colors: NowPlayingColors { didSet { refresh() } }
    private let material = NSVisualEffectView()
    private let overlay = NSView()
    var isGlass: Bool { !material.isHidden }

    init(colors: NowPlayingColors) {
        self.colors = colors
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        material.blendingMode = .behindWindow
        material.material = .underWindowBackground
        material.state = .active
        material.autoresizingMask = [.width, .height]
        addSubview(material)
        overlay.wantsLayer = true
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The ground takes no clicks: the card under it does.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(fullScreenChanged), name: name, object: window)
            }
        }
        refresh()
    }

    @objc private func fullScreenChanged() { refresh() }

    private func refresh() {
        let fullScreen = window?.styleMask.contains(.fullScreen) == true
        let glass = fullScreen ? nil : colors.glass
        material.isHidden = glass == nil
        overlay.layer?.backgroundColor = (glass ?? colors.fill).cgColor
    }
}
