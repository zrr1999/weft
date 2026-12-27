import Foundation
import Observation

/// One sidebar item's change counter. A view that read the item depends on this, not on
/// every item.
@MainActor @Observable
public final class ItemSignal {
    public var version = 0
    fileprivate var structure = 0

    public init() {}
}

/// The sidebar's items, observed one by one. As a single `[UUID: SidebarItem]` property, any
/// write (a tab switch marks the tab active, a page reports its title) re-rendered every list
/// and row in every space. Now a view re-renders when an item it read changed; a walk over
/// all items (`all`, `values`) still depends on every change.
@MainActor @Observable
public final class ItemTable {
    @ObservationIgnored private var storage: [UUID: SidebarItem] = [:]
    @ObservationIgnored private var signals: [UUID: ItemSignal] = [:]
    @ObservationIgnored private var readingStructure = false
    /// Bumped on every change: what a walk over all items observes.
    public private(set) var version = 0
    /// Bumped on every change too, read without observing: the same count means the same items, so
    /// sync encodes the sidebar again only after a change (#615).
    @ObservationIgnored public private(set) var changeCount = 0
    /// A placement undo survives a title, favicon or selection update, but
    /// must yield to a later insertion, removal, reorder or reparenting.
    @ObservationIgnored public private(set) var structureChangeCount = 0
    @ObservationIgnored private var tabs = 0

    public init() {}

    public subscript(id: UUID) -> SidebarItem? {
        get {
            observe(id)
            return storage[id]
        }
        set {
            let old = storage[id]
            guard old != newValue else { return }
            storage[id] = newValue
            tabs += (newValue?.isTab == true ? 1 : 0) - (old?.isTab == true ? 1 : 0)
            if old?.isTab != newValue?.isTab || old?.isSplit != newValue?.isSplit
                || old?.parentID != newValue?.parentID || old?.children != newValue?.children {
                structureChangeCount &+= 1
                if let old, old.isTab || old.isSplit { signal(id).structure &+= 1 }
            }
            notify(id)
        }
    }

    /// How many items are tabs, kept as items change: the performance recorder reads it every
    /// five seconds, and counting 2,600 items there cost 2–6 ms of the main thread (GitHub #214).
    public var tabCount: Int {
        _ = version
        return tabs
    }

    public var all: [UUID: SidebarItem] {
        _ = version
        return storage
    }

    public var values: Dictionary<UUID, SidebarItem>.Values { all.values }

    /// Depend on `id` without reading it (state kept elsewhere, keyed by the item: expansion,
    /// selection).
    public func observe(_ id: UUID) {
        if readingStructure, let item = storage[id], item.isTab || item.isSplit {
            _ = signal(id).structure
        } else {
            _ = signal(id).version
        }
    }

    /// A synchronous walk that places rows needs a tab or split's place and kind, not its
    /// title, selection or icon. Folders and containers still carry their full state (peeks,
    /// expansion and live-folder messages included). Ordinary row readers are unaffected.
    public func withListStructure<Result>(_ body: () -> Result) -> Result {
        let saved = readingStructure
        readingStructure = true
        defer { readingStructure = saved }
        return body()
    }

    /// Compare just the materialized items when the table's version changes.
    public func revision(of id: UUID) -> Int { signal(id).version }

    /// What reads `id` is out of date.
    public func notify(_ id: UUID) {
        signal(id).version &+= 1
        version &+= 1
        changeCount &+= 1
    }

    private func signal(_ id: UUID) -> ItemSignal {
        if let s = signals[id] { return s }
        let s = ItemSignal()
        signals[id] = s
        return s
    }
}
