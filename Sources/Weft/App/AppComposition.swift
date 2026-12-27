import Foundation

/// What a running Weft is made of, built once: the clock, the feature flags and the store on
/// the data folder's files (WEFT_DATA_DIR for a test instance). AppDelegate builds it at launch;
/// a test host builds the same graph with a manual clock (Tests/StoreTests.swift), so timed
/// work is tried on the code that ships rather than on a copy of it.
@MainActor
final class AppComposition {
    let clock: Scheduler
    let flags: FeatureFlags
    let store: SidebarStore
    let timeline: LocalTimeline?
    /// Settings ▸ General ▸ Sync, on the same clock as the store.
    let sync: SettingsSyncService
    private var periodic: [ScheduledWork] = []

    init(clock: Scheduler? = nil, flags: FeatureFlags = .current, timeline: LocalTimeline? = nil) {
        self.clock = clock ?? LiveScheduler.shared
        self.flags = flags
        self.timeline = timeline
        store = SidebarStore(clock: self.clock)
        if let timeline {
            store.pageOpened = { timeline.note(kind: LocalTimeline.pageOpened, id: $0.uuidString) }
        }
        sync = SettingsSyncService(store: store, clock: self.clock)
    }

    /// Arc archives on a 30-minute pass; tab freezing and sleeping look every minute. `sleepTabs` reaches
    /// the windows' browser managers, which the composition does not own.
    static let autoArchiveInterval: TimeInterval = 1800
    static let tabSleepInterval = TabSleepPolicy.passInterval
    /// Arc's timeToFreezeTab: a page out of sight 30 minutes is voted to freeze.
    nonisolated static let tabFreezeAfter: TimeInterval = 30 * 60

    /// `autoArchived`: how many tabs each archive pass sent to the Archive, the launch's pass first.
    func startPeriodicWork(autoArchived: @escaping @MainActor (Int) -> Void = { _ in }, sleepTabs: @escaping @MainActor () -> Void) {
        periodic.forEach { $0.cancel() }
        store.checkpointSpaces()
        autoArchived(store.runAutoArchive())
        periodic = [
            clock.every(Self.autoArchiveInterval) { [weak self] in
                guard let self else { return }
                self.store.checkpointSpaces()
                autoArchived(store.runAutoArchive())
            },
            clock.every(Self.tabSleepInterval) { sleepTabs() },
        ]
    }
}
