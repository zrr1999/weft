import AppKit
import SwiftUI

/// Favorites and the Space grid stay in place. The tab strip follows a swipe 1:1, then a
/// spring settles it on a page. Move the strip by frame so AppKit draws both visible lists
/// throughout the gesture (#12). Direct switches skip intermediate pages.
@MainActor
final class SpacePagerView: NSView {
    private let store: SidebarStore
    private let ui: SidebarUIState
    private let column: SpaceColumnView
    private var strip: NSView { column.strip }
    private var placedID: UUID?
    /// The page the strip was placed at, and the width it was placed with.
    private var placedIndex = 0
    private var placedWidth: CGFloat = 0
    private var placedSwipe: CGFloat = 0
    /// Release speed for the next settle, relative to the distance left (Dia's spring).
    private var pendingVelocity: Double = 0
    private var ownSettle: Int?
    private var spring: Spring?
    private var link: CADisplayLink?
    /// The settle's first frame, for its readout: how far of the way it went (#613).
    private var awaitingFirstSettleFrame = false

    /// Arc's page settle (LibrarySwipe.omega, #613; Dia's 0.4 s spring until then): critically damped,
    /// so the offset from the page is (x0 + (v0 + ω·x0)·t)·e^(−ω·t), its time counted from the first frame it
    /// draws (SettleClock): a release that held up the main thread no longer jumps it.
    private struct Spring {
        let index: Int
        var clock: SettleClock
        let x0: CGFloat
        let v0: CGFloat
        static let omega = LibrarySwipe.omega

        func offset(after t: TimeInterval) -> CGFloat {
            let t = CGFloat(max(0, t))
            return (x0 + (v0 + Self.omega * x0) * t) * exp(-Self.omega * t)
        }
    }

    init(store: SidebarStore, ui: SidebarUIState, actions: SidebarActions, favicons: FaviconCache) {
        self.store = store
        self.ui = ui
        column = SpaceColumnView(store: store, ui: ui, actions: actions, favicons: favicons)
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(column)
        ui.observeSpaceSwipe { [weak self] in self?.swipeChanged() }
        observeSpaces()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    // The strip takes no clicks or hovers under the fingers, nor while the Library covers it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        ui.spaceSwipe != 0 || ui.libraryPage != nil ? nil : super.hitTest(point)
    }

    private func observeSpaces() {
        withObservationTracking {
            _ = store.pagedSpaces(window: ui.windowID).map(\.id)
            _ = store.focusedSpaceID(window: ui.windowID)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeSpaces() }
        }
        needsLayout = true
    }

    private func swipeChanged() {
        let swipe = ui.spaceSwipe
        if swipe == 0 {
            pendingVelocity = ui.spaceSettleVelocity
            needsLayout = true
            return
        }
        if placedSwipe == 0 {
            cancelSwitch()
            SpaceListView.endHover(for: ui)
        }
        // Under the fingers the strip follows at once, without a layout pass. The swipe counts
        // from the space shown, which a release can change before this view lays out.
        let index = store.pagedSpaces(window: ui.windowID).map(\.id).firstIndex(of: store.focusedSpaceID(window: ui.windowID)) ?? placedIndex
        stopSpring()
        place(index: index, offset: -swipe * placedWidth)
        placedSwipe = swipe
    }

    /// How far left of its page the strip stands now, for a scenario's reading.
    var debugShift: CGFloat { max(0, -(strip.frame.minX + CGFloat(placedIndex) * placedWidth)) }

    /// The strip at `index`'s page, `offset` points to the right of it.
    private func place(index: Int, offset: CGFloat) {
        let x = -CGFloat(index) * placedWidth + offset
        guard strip.frame.minX != x else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.setFrameOrigin(NSPoint(x: x, y: 0))
        CATransaction.commit()
    }

    /// Crossfade the list in its clipped viewport. A short directional offset is the same
    /// for a jump of one space or ten. The stationary controls never acquire an animation.
    private func switchList(forward: Bool) {
        guard window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let ease = CAMediaTimingFunction(controlPoints: 0.25, 0.8, 0.35, 1)
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.16
        fade.timingFunction = ease
        column.viewport.layer?.add(fade, forKey: "spaceFade")
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = forward ? 16 : -16
        slide.toValue = 0
        slide.duration = 0.20
        slide.timingFunction = ease
        column.activeList?.layer?.add(slide, forKey: "spaceSlide")
    }

    private func cancelSwitch() {
        column.viewport.layer?.removeAnimation(forKey: "spaceFade")
        column.activeList?.layer?.removeAnimation(forKey: "spaceSlide")
    }

    override func layout() {
        super.layout()
        let width = bounds.width, height = bounds.height
        let ids = store.pagedSpaces(window: ui.windowID).map(\.id)
        let active = store.focusedSpaceID(window: ui.windowID)
        let index = ids.firstIndex(of: active) ?? 0
        let swipe = ui.spaceSwipe
        let shown = placedWidth > 0 ? -strip.frame.minX / placedWidth : nil
        let changed = placedID != nil && placedID != active
        let direct = changed && placedSwipe == 0 && swipe == 0
        let previous = placedIndex
        if changed { cancelSwitch() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        column.frame = NSRect(x: 0, y: 0, width: width, height: height)
        column.show(ids, active: active)
        column.layoutSubtreeIfNeeded()
        CATransaction.commit()

        let released = placedSwipe != 0
        placedID = active
        placedIndex = index
        placedWidth = width
        placedSwipe = swipe
        if swipe != 0 {
            // Fingers on the trackpad: follow them exactly.
            stopSpring()
            place(index: index, offset: -swipe * width)
        } else if direct {
            stopSpring()
            place(index: index, offset: 0)
            switchList(forward: index > previous)
            SpaceListView.refreshHover(for: ui)
        } else if released, let shown, abs(shown - CGFloat(index)) > 0.002, width > 0 {
            settle(index: index, from: -(shown - CGFloat(index)) * width)
        } else if let spring, spring.index == index {
            place(index: index, offset: spring.offset(after: spring.clock.elapsed(now: CACurrentMediaTime())))
        } else {
            stopSpring()
            place(index: index, offset: 0)
        }
    }

    /// Dia settles pages with a zero-bounce spring that picks up the release speed.
    private func settle(index: Int, from x: CGFloat) {
        // CASpringAnimation's initialVelocity: the distance to travel per second.
        spring = Spring(index: index, clock: SettleClock(started: CACurrentMediaTime()), x0: x, v0: -CGFloat(pendingVelocity) * x)
        pendingVelocity = 0
        place(index: index, offset: x)
        awaitingFirstSettleFrame = true
        ownSettle = ui.beginSpaceSettle()
        guard window != nil else { finishSpring(); return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(step))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        guard var spring else { stopSpring(); return }
        let t = spring.clock.elapsed(atFrame: link.targetTimestamp, interval: link.targetTimestamp - link.timestamp)
        self.spring = spring
        let x = spring.offset(after: t)
        if awaitingFirstSettleFrame, abs(spring.x0) > 0.5 {
            awaitingFirstSettleFrame = false
            let moved = Int(((1 - abs(x) / abs(spring.x0)) * 100).rounded())
            let late = Int(((link.targetTimestamp - spring.clock.started) * 1000).rounded())
            WeftLog.note("space settle: the first frame went \(moved) % of the way, \(late) ms after the release")
        }
        let speed = abs(x - spring.offset(after: t - 0.01)) * 100
        if abs(x) < 0.25 && speed < 5 {
            finishSpring()
        } else {
            place(index: spring.index, offset: x)
        }
    }

    private func finishSpring() {
        let index = spring?.index ?? placedIndex
        stopSpring()
        place(index: index, offset: 0)
        SpaceListView.refreshHover(for: ui)
    }

    private func stopSpring() {
        if let generation = ownSettle {
            ownSettle = nil
            ui.endSpaceSettle(generation)
        }
        spring = nil
        link?.invalidate()
        link = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, spring != nil { finishSpring() }
    }
}
