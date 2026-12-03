import CryptoKit
import Foundation
import IOKit
import Observation

/// Syncs the sidebar, settings and shortcut overrides between Macs
/// through iCloud (the app's iCloud Documents container) or through
/// a folder a file provider syncs (Dropbox, OneDrive or a similar service). Cra writes a bundle
/// into a `Cra` folder there when something changed here and applies a bundle another Mac
/// wrote when it is newer (SettingsSync in CraCore decides).
/// No server of Cra's own: iCloud or the provider moves the files. Logins, cookies, history and the
/// Chromium profile stay on each Mac.
@MainActor
@Observable
final class SettingsSyncService {
    /// Where the bundle lives.
    enum Location: Codable, Equatable {
        case iCloud
        case folder(String)
    }

    /// What survives a relaunch: the location and the last bundle written or applied, so a
    /// bundle seen before is not applied again and an unchanged sidebar is not written again.
    struct State: Codable, Equatable {
        var location: Location?
        var lastApplied: SyncManifest?
        var lastWritten: SyncManifest?
        var devices: [String] = []
        /// The iPhone's pin requests this Mac handled, or saw a manifest list, by id string → when (PhonePins).
        /// Missing in a sync.json from an older Cra.
        var phonePins: [String: Date]?

        var phonePinsHandled: [UUID: Date] {
            get {
                var out: [UUID: Date] = [:]
                for (k, v) in phonePins ?? [:] { if let id = UUID(uuidString: k) { out[id] = v } }
                return out
            }
            set { phonePins = newValue.isEmpty ? nil : Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) }) }
        }
    }

    /// What turning sync on leads to: the bundle went up; a bundle from another Mac is there and
    /// the user picks which sidebar to keep (`useRemote`, `useLocal`); iCloud still has to
    /// download it (the question comes once it has); or it failed.
    enum Outcome: Equatable {
        case synced
        case bundleFound(SyncBundleSummary)
        case downloading
        case failed(String)
    }

    private(set) var location: Location?
    /// The folder the bundle is in: `<container>/Documents/Cra` for iCloud, `<chosen>/Cra` for a folder.
    private(set) var folder: URL?
    private(set) var lastSync: Date?
    /// The other Macs whose bundles were seen, by computer name.
    private(set) var otherDevices: [String] = []
    private(set) var error: String?
    /// The bundle waiting for the user's choice after sync was turned on.
    private(set) var pendingChoice: SyncBundleSummary?
    /// iCloud is signed in and this build may use Cra's container (a signed build with the
    /// entitlement, or CRA_SYNC_ICLOUD_DIR for a test).
    private(set) var iCloudAvailable = false
    /// A bundle in iCloud is still downloading; the look repeats until it is whole.
    private(set) var awaitingDownload = false
    /// What the last look at the folder found (the `cra://debug?sync=` readout).
    private(set) var folderState: SyncFolderState?
    /// How long the folder has held files from different writes (#378).
    private var mixWait = SyncMixWait()

    static let newerCraError = String(localized: "Your other Mac syncs with a newer version of weft. Update weft on this Mac to keep syncing.")

    /// Reads keybindings.json again after a bundle wrote it (KeyBindingRegistry.reloadOverrides).
    var keybindingsChanged: @MainActor () -> Void = {}

    /// How often the folder is looked at besides when a watcher fires: a provider may change
    /// a file without a directory event, and the timer is what a test host drives.
    static let pollInterval: TimeInterval = 30

    /// This Mac's computer name, which the question on another Mac shows.
    let device: String
    /// This Mac in a manifest (`SyncManifest.deviceID`): a hash of its hardware UUID and the macOS user
    /// (`SettingsSync.deviceSeed`), which is the same after a reinstall, differs on a Mac Migration Assistant set
    /// up from this one, and differs between two users of one Mac, who each sync their own Cra.
    let deviceID: String
    /// What an older Cra named this Mac, the hardware alone: its last bundle in the folder is still this Mac's own.
    let legacyDeviceID: String?
    /// Whether iCloud (or a provider's File Provider) has a file on disk. Since macOS 14 a file
    /// it has not downloaded keeps its name and reading it waits for the download, so a look
    /// asks for it and comes back instead of reading it on the main thread.
    var downloadStatus: (URL) -> URLUbiquitousItemDownloadingStatus? = { url in
        (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus
    }
    private let store: SidebarStore
    private let clock: Scheduler
    private let stateFile = JSONStore<State>("sync.json")
    private var state: State
    /// The last few bundles written or applied here, so a bundle the other Mac wrote from one of
    /// them is merged with what changed here since, not applied whole (SidebarMerge).
    /// Loaded on first use, not at launch: eight sidebars to decode.
    private let historyFile = JSONStore<SyncHistory>("sync-history.json")
    @ObservationIgnored private lazy var history: SyncHistory = historyFile.load(or: { SyncHistory() })
    private var iCloudContainer: URL?
    private var poller: ScheduledWork?
    private var watcher: DispatchSourceFileSystemObject?
    private var metadataQuery: NSMetadataQuery?
    private var identityObserver: NSObjectProtocol?
    private var queryObservers: [NSObjectProtocol] = []
    private var watcherDebounce: ScheduledWork?
    /// A change here, written `SettingsSync.writeSoonDelay` after the last one (#598).
    private var writeSoon: ScheduledWork?
    /// The bundle last written or applied, without last-active times: a change to those alone waits
    /// for the 30-second look. Kept as values and compared with ==, never encoded: at 5,000 tabs an
    /// encode of the sidebar is a 2 MB main-thread job (#615).
    private var writtenShape: Shape?
    private struct Shape: Equatable {
        var document: SidebarDocument
        var settings: AppSettings
        var keybindings: Data
    }

    init(store: SidebarStore, clock: Scheduler, device: String? = nil, deviceID: String? = nil, hardware: (uuid: String, user: UInt32)? = nil) {
        self.store = store
        self.clock = clock
        waitsForFolderOffMain = clock is LiveScheduler
        // CRA_SYNC_DEVICE names a test instance (two on one Mac share a computer name and hardware).
        let testDevice = ProcessInfo.processInfo.environment["CRA_SYNC_DEVICE"]
        self.device = device ?? testDevice ?? Host.current().localizedName ?? "Mac"
        let machine = hardware ?? (deviceID ?? testDevice == nil ? (Self.hardwareUUID(), getuid()) : nil)
        self.deviceID = deviceID ?? testDevice ?? machine.map { Self.deviceID(seed: SettingsSync.deviceSeed(hardwareUUID: $0.uuid, user: $0.user)) } ?? ""
        legacyDeviceID = machine.map { Self.deviceID(seed: SettingsSync.legacyDeviceSeed(hardwareUUID: $0.uuid)) }
        state = stateFile.load(or: { State() })
        location = state.location
        if case .folder(let path)? = state.location { folder = Self.bundleFolder(in: URL(fileURLWithPath: path, isDirectory: true)) }
        otherDevices = state.devices
        lastSync = state.lastWritten?.writtenAt
        // A test host: the folder stands in for the container, no entitlement needed.
        if let dir = ProcessInfo.processInfo.environment["CRA_SYNC_ICLOUD_DIR"] {
            iCloudContainer = URL(fileURLWithPath: dir, isDirectory: true)
            iCloudAvailable = true
            if case .iCloud? = state.location { folder = Self.bundleFolder(inContainer: iCloudContainer!) }
        }
        store.onChange.append { [weak self] in self?.changedHere() }
    }

    /// Debounce sidebar and settings edits. A change to last-active times alone waits for the next poll.
    func changedHere() {
        guard isEnabled, folder != nil else { return }
        writeSoon?.cancel()
        writeSoon = clock.after(SettingsSync.writeSoonDelay) { [weak self] in
            guard let self else { return }
            writeSoon = nil
            let shape = currentShape()
            guard shape != writtenShape else { return }
            CraLog.note("sync: a change here, written now rather than at the next look")
            let before = state.lastWritten?.id
            poll { [weak self] in
                guard let self else { return }
                // The look wrote nothing and waits for nothing: the folder already has this (a write sets it itself).
                if state.lastWritten?.id == before, !awaitingDownload, pendingChoice == nil, error == nil { writtenShape = shape }
            }
        }
    }

    /// This Mac's bundle without last-active times.
    private func currentShape() -> Shape { shape(of: localBundle()) }

    private func shape(of bundle: Bundle) -> Shape {
        Shape(document: bundle.document.withoutActivity(), settings: bundle.settings, keybindings: bundle.keybindings)
    }

    /// Sync is on and past the first question. A later bundle that iCloud is still downloading
    /// does not turn it off.
    var isEnabled: Bool { location != nil && pendingChoice == nil && (hasSynced || !awaitingDownload) }

    /// This Mac wrote or applied a bundle since sync was turned on: the question about the first
    /// bundle has its answer. Saved, so a relaunch before the answer still asks.
    private var hasSynced: Bool { state.lastApplied != nil || state.lastWritten != nil }

    /// Picks up where the last run left off, and finds out whether iCloud is there.
    func start() {
        resolveICloud()
        identityObserver = NotificationCenter.default.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resolveICloud() }
        }
        if case .folder? = location { startWatching(); poll() }
    }

    /// The container URL comes from a secondary thread (Apple: never the main thread). With it,
    /// iCloud sync that was on resumes; without it (signed out, or an ad-hoc build) it waits.
    private func resolveICloud() {
        guard ProcessInfo.processInfo.environment["CRA_SYNC_ICLOUD_DIR"] == nil else { resumeICloud(); return }
        guard FileManager.default.ubiquityIdentityToken != nil else { iCloudGone(); return }
        Task.detached(priority: .utility) {
            let url = FileManager.default.url(forUbiquityContainerIdentifier: nil)
            await MainActor.run { [weak self] in
                guard let self else { return }
                iCloudContainer = url
                iCloudAvailable = url != nil
                if url == nil { iCloudGone() } else { resumeICloud() }
            }
        }
    }

    private func resumeICloud() {
        guard case .iCloud? = location, let container = iCloudContainer else { return }
        folder = Self.bundleFolder(inContainer: container)
        try? FileManager.default.createDirectory(at: folder!, withIntermediateDirectories: true)
        error = nil
        startWatching()
        poll()
    }

    private func iCloudGone() {
        iCloudAvailable = false
        iCloudContainer = nil
        guard case .iCloud? = location else { return }
        stopWatching()
        error = String(localized: "Sign in to iCloud in System Settings to keep syncing.")
    }

    /// A hash of what names the Mac (`SettingsSync.deviceSeed`), so the sync folder never holds the hardware UUID itself.
    static func deviceID(seed: String) -> String {
        SHA256.hash(data: Data(seed.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func hardwareUUID() -> String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let uuid = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
        return uuid ?? Host.current().localizedName ?? "Mac"
    }

    /// Whether a manifest in the folder is this Mac's own write (SettingsSync.isOwn).
    private func isOwn(_ manifest: SyncManifest) -> Bool {
        SettingsSync.isOwn(manifest, deviceID: deviceID, legacyDeviceID: legacyDeviceID, lastWritten: state.lastWritten)
    }

    private static func bundleFolder(inContainer container: URL) -> URL {
        container.appendingPathComponent("Documents", isDirectory: true).appendingPathComponent(SettingsSync.folderName, isDirectory: true)
    }

    /// The user turned on iCloud sync.
    func enableICloud() -> Outcome {
        guard let container = iCloudContainer else { return .failed(String(localized: "iCloud is not available on this Mac.")) }
        return enable(.iCloud, at: Self.bundleFolder(inContainer: container))
    }

    /// The user chose a folder. Cra's bundle goes into its `Cra` subfolder.
    func enable(folder picked: URL) -> Outcome {
        enable(.folder(picked.path), at: Self.bundleFolder(in: picked))
    }

    /// When another Mac's bundle is already there, the user is asked which sidebar to keep
    /// before anything is written; when iCloud has not downloaded it yet, the question waits.
    private func enable(_ newLocation: Location, at target: URL) -> Outcome {
        do { try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true) } catch {
            return .failed(String(localized: "The folder could not be made: \(error.localizedDescription)"))
        }
        stopWatching()
        location = newLocation
        folder = target
        state.location = newLocation
        state.lastApplied = nil
        state.lastWritten = nil
        history = SyncHistory()
        historyFile.saveNow(history)
        error = nil
        pendingChoice = nil
        awaitingDownload = false
        mixWait.reset()
        stateFile.saveNow(state)
        switch look(at: target) {
        case .bundle(let manifest, let bundle) where !isOwn(manifest):
            pendingChoice = SyncBundleSummary(manifest: manifest, document: bundle.document)
            return .bundleFound(pendingChoice!)
        case .downloading:
            awaitingDownload = true
            startWatching()
            return .downloading
        case .mixed(let files, let wroteManifest, let lacking):
            // Waited for like a download; a mix that stays put is written over by a later look,
            // here only by the Mac that wrote it: this one hasn't been asked which sidebar to keep.
            _ = mixWait.shouldRewrite(files, at: clock.now, wroteManifest: wroteManifest, lacking: lacking, synced: false)
            awaitingDownload = true
            startWatching()
            return .downloading
        case .newer:
            error = Self.newerCraError
            startWatching()
            return .failed(Self.newerCraError)
        case .bundle, .none:
            writeBundle()
            startWatching()
            return error.map { .failed($0) } ?? .synced
        }
    }

    /// The bundle in the folder replaces this Mac's sidebar, settings and shortcuts.
    func useRemote() {
        pendingChoice = nil
        guard let folder else { return }
        switch look(at: folder) {
        case .bundle(let manifest, let bundle): apply(manifest, bundle, merge: false)
        case .newer: error = Self.newerCraError
        default: writeBundle()
        }
        startWatching()
    }

    /// This Mac's sidebar replaces the bundle in the folder; the other Mac takes it on its next look.
    func useLocal() {
        pendingChoice = nil
        writeBundle()
        startWatching()
    }

    /// Sync stops; what is on this Mac and in the folder or in iCloud stays as it is.
    func disable() {
        stopWatching()
        location = nil
        folder = nil
        pendingChoice = nil
        awaitingDownload = false
        error = nil
        // The phone's handled requests stay: sync turned on again must not pin what was unpinned here since.
        state = State(devices: state.devices, phonePins: state.phonePins)
        stateFile.saveNow(state)
        history = SyncHistory()
        historyFile.saveNow(history)
        local = nil
        lastDecoded = nil
    }

    /// Writes sync.json and sync-history.json now when a save waits out its delay: a test relaunches from what is on disk.
    func flushSaves() {
        stateFile.flush()
        historyFile.flush()
    }

    /// One look: a newer bundle from another Mac is applied, then what changed here is written.
    /// While iCloud still downloads a bundle, nothing is written over it. Files from different
    /// writes, or a file gone with nothing on its way, are waited for a little, then this Mac writes
    /// a whole bundle again (#378), unless it hasn't synced here yet and the manifest is another
    /// Mac's; a newer Cra's bundle is never written over.
    func poll(then done: (@MainActor () -> Void)? = nil) {
        guard let folder, pendingChoice == nil else { done?(); return }
        guard waitsForFolderOffMain else { pollNow(folder); done?(); return }
        if let done { afterFolderWait.append(done) }
        guard waitingForFolder == nil else { return }
        waitingForFolder = folder
        Task.detached(priority: .utility) {
            Self.waitForFolder(folder)
            await MainActor.run { [weak self] in
                guard let self else { return }
                waitingForFolder = nil
                let waiting = afterFolderWait
                afterFolderWait = []
                if self.folder == folder, pendingChoice == nil { pollNow(folder) }
                waiting.forEach { $0() }
            }
        }
    }

    /// A look first waits off the main thread until the folder is free (#957). Another process's claim on it
    /// (iCloud's file provider while it syncs, a write in progress) made a coordinated read on the main thread
    /// wait for it: three launch hangs of up to 7.8 s on 0.1.59. The app waits on a utility task, then looks;
    /// a test host's manual clock looks at once, in step with it.
    @ObservationIgnored var waitsForFolderOffMain = false
    @ObservationIgnored private var waitingForFolder: URL?
    @ObservationIgnored private var afterFolderWait: [@MainActor () -> Void] = []

    /// Returns once no other process writes the folder or any file in it. Another process's claim on a file
    /// doesn't hold a claim on its folder, so each file is claimed too, all at once. Metadata only: a file iCloud
    /// hasn't downloaded is waited for by its writer, not downloaded here (the look asks for it).
    nonisolated static func waitForFolder(_ folder: URL) {
        var urls = [folder]
        if let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) {
            for case let url as URL in files where urls.count < 1000 { urls.append(url) }
        }
        let intents = urls.map { NSFileAccessIntent.readingIntent(with: $0, options: .immediatelyAvailableMetadataOnly) }
        let granted = DispatchSemaphore(value: 0)
        NSFileCoordinator(filePresenter: nil).coordinate(with: intents, queue: OperationQueue()) { _ in granted.signal() }
        granted.wait()
    }

    private func pollNow(_ folder: URL) {
        var gone = false
        let found = look(at: folder)
        switch found {
        case .mixed: break
        default: mixWait.reset()
        }
        if case .newer = found {} else if error == Self.newerCraError { error = nil }
        switch found {
        case .downloading:
            awaitingDownload = true
            return
        case .mixed(let files, let wroteManifest, let lacking):
            let since = mixWait.since
            guard mixWait.shouldRewrite(files, at: clock.now, wroteManifest: wroteManifest, lacking: lacking, synced: hasSynced) else {
                awaitingDownload = true
                return
            }
            // No download is coming: this Mac's sidebar, settings and shortcuts go up whole, and
            // the other Mac applies them like any later bundle.
            CraLog.note("sync: the folder held \(lacking ? String(localized: "a bundle with a file gone") : String(localized: "files from different writes")) for \(Int(clock.now.timeIntervalSince(since ?? clock.now))) s; this Mac's bundle written again")
            mixWait.reset()
            awaitingDownload = false
            gone = true
        case .newer:
            // Nothing applied, nothing written: the newer Cra reads this one's format, not the reverse.
            awaitingDownload = false
            error = Self.newerCraError
            return
        case .bundle(let manifest, let bundle):
            awaitingDownload = false
            if !hasSynced {
                // The bundle sync was turned on against has arrived: now the user picks.
                if !isOwn(manifest) {
                    pendingChoice = SyncBundleSummary(manifest: manifest, document: bundle.document)
                    return
                }
            } else if !isOwn(manifest), SettingsSync.shouldApply(remote: manifest, lastApplied: state.lastApplied, deviceID: deviceID) {
                apply(manifest, bundle)
            }
            // The iPhone's pins, once this Mac's sidebar holds the other Mac's latest: a request handled here goes up
            // in this Mac's next manifest, now if the folder's doesn't list it yet.
            if hasSynced, carryOutPhonePins(in: folder, listed: manifest) { gone = true }
        case .none:
            // No bundle at all (the Cra folder was deleted, or emptied): this Mac's goes back.
            gone = true
            awaitingDownload = false
        }
        if gone || localHashes() != state.lastWritten?.files { writeBundle() }
    }

    // MARK: Export and import (the same bundle, in a folder the user picks)

    func export(to picked: URL) throws {
        _ = try write(localFiles().files, to: Self.bundleFolder(in: picked))
    }

    func summary(ofBundleIn picked: URL) -> SyncBundleSummary? {
        guard case .bundle(let manifest, let bundle) = look(at: Self.bundleFolder(in: picked)) else { return nil }
        return SyncBundleSummary(manifest: manifest, document: bundle.document)
    }

    func importBundle(from picked: URL) -> Bool {
        guard case .bundle(let manifest, let bundle) = look(at: Self.bundleFolder(in: picked)) else { return false }
        apply(manifest, bundle, merge: false, remember: false)
        return true
    }

    /// `<picked>/Cra`, or `picked` itself when the user pointed at the Cra folder.
    private static func bundleFolder(in picked: URL) -> URL {
        picked.lastPathComponent == SettingsSync.folderName ? picked : picked.appendingPathComponent(SettingsSync.folderName, isDirectory: true)
    }

    // MARK: Bundles

    private struct Bundle {
        var document: SidebarDocument
        var settings: AppSettings
        var keybindings: Data
    }

    private enum Look {
        case none
        case downloading
        /// Every file there, but not the manifest's, or a file the manifest names gone with nothing
        /// on its way (`lacking`): the files' hashes (the manifest's included), and whether this
        /// Mac wrote that manifest.
        case mixed([String: String], wroteManifest: Bool, lacking: Bool)
        case newer
        case bundle(SyncManifest, Bundle)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// This Mac's bundle, encoded, and what it was made from. A look every 30 seconds used to sort,
    /// encode and hash the whole sidebar each time, also when nothing had changed (#615): now that
    /// happens again only when the sidebar, the settings or the shortcuts did.
    private struct Local {
        struct Key: Equatable {
            var document: SidebarStore.DocumentKey
            var settings: AppSettings
            var keybindings: Data
        }
        var key: Key
        var bundle: Bundle
        var files: [String: Data]
        var hashes: [String: String]
    }
    private var local: Local?
    /// Test hooks (#615): how often this Mac's bundle was encoded, and a folder's sidebar decoded.
    private(set) var localEncodes = 0
    private(set) var folderDecodes = 0
    /// The folder's sidebar and settings last decoded, by their hashes: the same bytes decode the same.
    private var lastDecoded: (sidebar: String, settings: String, document: SidebarDocument, appSettings: AppSettings)?

    private func localFiles() throws -> Local {
        let keys = (try? Data(contentsOf: AppPaths.file(SettingsSync.keybindingsName))) ?? Data("{}".utf8)
        let settings = store.settings.forSync()
        let key = Local.Key(document: store.documentKey, settings: settings, keybindings: keys)
        if let local, local.key == key { return local }
        var doc = store.document.forSync()
        // The store keeps items in a dictionary: the same sidebar must encode to the same bytes.
        doc.sortItemsForSync()
        let bundle = Bundle(document: doc, settings: settings, keybindings: keys)
        let files = try files(of: bundle)
        localEncodes += 1
        let made = Local(key: key, bundle: bundle, files: files, hashes: files.mapValues(Self.hash))
        local = made
        return made
    }

    private func localBundle() -> Bundle {
        if let made = try? localFiles() { return made.bundle }
        var doc = store.document.forSync()
        doc.sortItemsForSync()
        let keys = (try? Data(contentsOf: AppPaths.file(SettingsSync.keybindingsName))) ?? Data("{}".utf8)
        return Bundle(document: doc, settings: store.settings.forSync(), keybindings: keys)
    }

    private func files(of bundle: Bundle) throws -> [String: Data] {
        [SettingsSync.sidebarName: try Self.encoder.encode(bundle.document),
         SettingsSync.settingsName: try Self.encoder.encode(bundle.settings),
         SettingsSync.keybindingsName: bundle.keybindings]
    }

    private func localHashes() -> [String: String]? {
        (try? localFiles())?.hashes
    }

    nonisolated static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func writeBundle() {
        guard let folder else { return }
        do {
            let made = try localFiles()
            let bundle = made.bundle
            let manifest = try write(made.files, to: folder, parentIDs: history.ids)
            state.lastWritten = manifest
            writtenShape = shape(of: bundle)
            lastSync = manifest.writtenAt
            error = nil
            stateFile.save(state)
            if let id = manifest.id {
                history.remember(id, bundle.document, settings: bundle.settings)
                historyFile.save(history)
            }
        } catch { notWritten(error.localizedDescription) }
    }

    private func notWritten(_ reason: String) {
        error = String(localized: "The sync folder could not be written: \(reason)")
        CraLog.fault("sync bundle not written: \(reason)")
    }

    /// Publish the three supported files before the manifest so peers can verify a complete bundle.
    private func write(_ files: [String: Data], to folder: URL, parentIDs: [UUID] = []) throws -> SyncManifest {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, data) in files { try Self.coordinatedWrite(data, to: name, in: folder) }
        var manifest = SyncManifest(device: device, deviceID: deviceID, writtenAt: clock.now, files: files.mapValues(Self.hash),
                                    id: UUID(), parentIDs: parentIDs,
                                    autoArchived: SyncAutoArchive.listed(store.autoArchivedTabs, now: clock.now),
                                    phonePins: state.phonePinsHandled.isEmpty ? nil : state.phonePinsHandled)
        // An older peer uses this index to sync its boards. Carry the destination's references without touching their files.
        if let data = Self.coordinatedRead(SettingsSync.manifestName, in: folder),
           let previous = try? Self.decoder.decode(SyncManifest.self, from: data), let boards = previous.easels {
            manifest.easels = boards
            manifest.easelParentIDs = Array(([previous.id].compactMap { $0 } + (previous.easelParentIDs ?? [])).prefix(SyncHistory.limit))
        }
        try Self.coordinatedWrite(try Self.encoder.encode(manifest), to: SettingsSync.manifestName, in: folder)
        removeInterruptedWrites(in: folder)
        return manifest
    }

    private func removeInterruptedWrites(in folder: URL) {
        /// A file goes through a file coordinator, or a link as a link; a folder stays.
        func remove(_ name: String, in parent: BundleDirectory, at url: URL) {
            switch parent.isFile(name) {
            case true?: NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: nil) { _ in parent.remove(name) }
            case false?: parent.remove(name)
            case nil: break
            }
        }
        // Temp files a write left at the bundle's root, for the manifest or the three files.
        let topFiles = [SettingsSync.manifestName] + SettingsSync.fileNames
        if let bundle = try? BundleDirectory(folder) {
            for name in bundle.names() where BundleDirectory.leftOver(name).map(topFiles.contains) == true {
                remove(name, in: bundle, at: folder.appendingPathComponent(name))
            }
        }
    }

    /// Writes `data` at a bundle path through a file coordinator and a `BundleDirectory`, never through a link. `ready`
    /// runs once the coordinator lets it write: a test swaps a link in there.
    nonisolated static func coordinatedWrite(_ data: Data, to path: String, in folder: URL, ready: () -> Void = {}) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: folder.appendingPathComponent(path), options: .forReplacing,
                                                         error: &coordinationError) { _ in
            ready()
            do { try BundleDirectory.write(data, to: path, in: folder) } catch { writeError = error }
        }
        if let e = coordinationError ?? writeError.map({ $0 as NSError }) { throw e }
    }

    /// iCloud's placeholder for a file it has not downloaded (before macOS 14).
    private func placeholder(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(SettingsSync.placeholderName(for: url.lastPathComponent))
    }

    /// A file not downloaded yet, or (iCloud before macOS 14) only its placeholder: asked for, and looked
    /// at again when it has arrived. Since macOS 14 reading it would wait for the download on the main thread.
    private func isArriving(_ url: URL) -> Bool {
        let status = downloadStatus(url)
        guard FileManager.default.fileExists(atPath: placeholder(of: url).path) || (status != nil && status != .current) else { return false }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return true
    }

    nonisolated static func coordinatedRead(_ url: URL) -> Data? {
        var data: Data?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: nil) { u in
            data = try? Data(contentsOf: u)
        }
        return data
    }

    /// A file at a bundle path, read through a `BundleDirectory`: nil for a link, a FIFO or a device.
    /// `ready` runs once the coordinator lets it read: a test swaps one in there.
    nonisolated static func coordinatedRead(_ path: String, in folder: URL, ready: () -> Void = {}) -> Data? {
        var data: Data?
        // On the bundle folder: the coordinator opens what it is given, and waits for ever on a FIFO a peer put there.
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: folder, options: .withoutChanges, error: nil) { _ in
            ready()
            data = BundleDirectory.read(path, in: folder)
        }
        return data
    }

    /// Read the files this version syncs. Older bundles may also list whiteboard documents.
    private func look(at folder: URL) -> Look {
        var states: [String: SyncFileState] = [:]
        var data: [String: Data] = [:]
        for name in [SettingsSync.manifestName] + SettingsSync.fileNames {
            (states[name], data[name]) = fileState(folder.appendingPathComponent(name))
        }
        let manifestData = data.removeValue(forKey: SettingsSync.manifestName)
        let manifest = manifestData.flatMap { try? Self.decoder.decode(SyncManifest.self, from: $0) }
        let manifestState: SyncManifestState
        switch states.removeValue(forKey: SettingsSync.manifestName) {
        case .downloading?: manifestState = .downloading
        case .present?: manifestState = manifest.map { .read($0) } ?? .unreadable(version: manifestData.flatMap(SettingsSync.manifestVersion(in:)))
        default: manifestState = .missing
        }
        var bundle: Bundle?
        let hashes = states.compactMapValues { if case .present(let h) = $0 { h } else { nil } }
        if let manifest, SettingsSync.isComplete(manifest, hashes: hashes),
           let sidebar = hashes[SettingsSync.sidebarName], let settings = hashes[SettingsSync.settingsName],
           let (document, appSettings) = decoded(sidebar: sidebar, settings: settings, from: data) {
            bundle = Bundle(document: document, settings: appSettings, keybindings: data[SettingsSync.keybindingsName] ?? Data("{}".utf8))
        }
        let state = SettingsSync.folderState(manifest: manifestState, files: states, readable: bundle != nil)
        folderState = state
        switch state {
        case .empty: return .none
        case .arriving where !SettingsSync.isLacking(manifest: manifestState, files: states): return .downloading
        case .newer: return .newer
        case .mixed, .arriving:
            var files = hashes
            if let manifestData { files[SettingsSync.manifestName] = Self.hash(manifestData) }
            return .mixed(files, wroteManifest: manifest.map(isOwn) ?? false, lacking: state == .arriving)
        case .whole:
            guard let manifest, let bundle else { return .downloading }
            return .bundle(manifest, bundle)
        }
    }

    /// One of a bundle's top files as a look finds it, with its bytes when it is there. One on its way is asked for, not read.
    private func fileState(_ url: URL) -> (SyncFileState, Data?) {
        if isArriving(url) { return (.downloading, nil) }
        guard let data = Self.coordinatedRead(url) else { return (.missing, nil) }
        return (.present(hash: Self.hash(data)), data)
    }

    /// The folder's sidebar and settings, decoded only when their bytes are new: an unchanged
    /// bundle is decoded once, not at every look (#615).
    private func decoded(sidebar: String, settings: String, from data: [String: Data]) -> (SidebarDocument, AppSettings)? {
        if let last = lastDecoded, last.sidebar == sidebar, last.settings == settings { return (last.document, last.appSettings) }
        guard let sidebarData = data[SettingsSync.sidebarName], let settingsData = data[SettingsSync.settingsName],
              let document = try? Self.decoder.decode(SidebarDocument.self, from: sidebarData),
              let appSettings = try? Self.decoder.decode(AppSettings.self, from: settingsData) else { return nil }
        folderDecodes += 1
        lastDecoded = (sidebar, settings, document, appSettings)
        return (document, appSettings)
    }

    /// The `cra://debug?sync=` readout: what the last look found and what this Mac does about it.
    func readout() -> String {
        let since = mixWait.since.map { "\(Int(clock.now.timeIntervalSince($0)))s" } ?? "-"
        return "folder=\(folderState.map { "\($0)" } ?? "-") awaiting=\(awaitingDownload) mixedFor=\(since) asking=\(pendingChoice?.device ?? "-") "
            + "lastWritten=\(state.lastWritten?.writtenAt.timeIntervalSince1970 ?? 0) error=\(error ?? "-") "
            + "encodes=\(localEncodes) decodes=\(folderDecodes)"
    }

    private func apply(_ manifest: SyncManifest, _ bundle: Bundle, merge: Bool = true, remember: Bool = true) {
        var document = bundle.document
        var settings = bundle.settings
        if merge, var base = history.base(for: manifest) {
            let local = localBundle()
            // An archive pass that ran before a look on the other Mac reached it is undone (SyncAutoArchive): the base
            // forgets the tab, so the merge keeps the copy one Mac still has.
            let localIDs = Set(local.document.items.map(\.id)), remoteIDs = Set(bundle.document.items.map(\.id))
            let archivedHere = Dictionary(store.autoArchivedTabs.map { ($0.id, $0.at) }, uniquingKeysWith: max)
                .filter { !localIDs.contains($0.key) && remoteIDs.contains($0.key) }
            let archivedThere = manifest.autoArchivedTabs.filter { localIDs.contains($0.key) && !remoteIDs.contains($0.key) }
            let back = SyncAutoArchive.undone(archived: archivedHere, seen: bundle.document.lastActive, limit: store.autoArchiveChoice(forTab:))
                .union(SyncAutoArchive.undone(archived: archivedThere, seen: local.document.lastActive, limit: store.autoArchiveChoice(forTab:)))
            if !back.isEmpty {
                CraLog.note("sync: \(back.count) tabs archived before a look on the other Mac arrived stay in the sidebar")
                base = base.removing(back)
            }
            document = SidebarMerge.merge(base: base, local: local.document, remote: bundle.document)
            // A setting changed here since that bundle stays, as the sidebar's changes do; a history from an older Cra
            // has no settings to merge against, and the bundle's replace this Mac's as before.
            if let baseSettings = history.baseSettings(for: manifest) {
                settings = SettingsMerge.merge(base: baseSettings, local: local.settings, remote: bundle.settings)
            }
            CraLog.note("sync: \(manifest.device)'s bundle merged with what changed here since the one it was written from")
        }
        store.replace(document: document)
        store.forgetAutoArchived(Set(document.items.map(\.id)))
        store.settings = store.settings.applyingSynced(settings)
        try? bundle.keybindings.write(to: AppPaths.file(SettingsSync.keybindingsName), options: .atomic)
        keybindingsChanged()
        guard remember else { return }
        state.lastApplied = manifest
        if let id = manifest.id {
            history.remember(id, bundle.document, settings: bundle.settings)
            historyFile.save(history)
        }
        // What is here now is what the folder holds: nothing to write back until something changes
        // here. This Mac's own hashes, since a repaired sidebar need not encode to the same bytes.
        // A merge that kept something changed here differs from the folder's: it goes up on this look.
        let same = document == bundle.document && settings == bundle.settings
        let hashes = same ? localHashes() ?? manifest.files : manifest.files
        state.lastWritten = SyncManifest(device: manifest.device, deviceID: manifest.deviceID, writtenAt: manifest.writtenAt, files: hashes)
        writtenShape = same ? currentShape() : nil
        if manifest.deviceID != deviceID, !state.devices.contains(manifest.device) { state.devices.append(manifest.device) }
        otherDevices = state.devices
        lastSync = manifest.writtenAt
        error = nil
        stateFile.save(state)
    }

    // MARK: Pins from the iPhone (PhonePins)

    /// Carries out the requests in the phones' files (`phone-pins-<device>.json`) that this Mac and the folder's manifest
    /// haven't handled, and remembers them as handled. Whether this Mac handled one the folder's manifest doesn't list
    /// yet: its bundle then goes up now, so the phone stops asking.
    private func carryOutPhonePins(in folder: URL, listed manifest: SyncManifest) -> Bool {
        let before = state.phonePinsHandled
        let listed = manifest.phonePinsHandled
        let known = Set(before.keys).union(listed.keys)
        let waiting = phonePinRequests(in: folder).filter { !known.contains($0.id) }
        var handled: [UUID] = []
        if !waiting.isEmpty {
            let plan = PhonePins.plan(waiting, in: store.document, handled: known, now: clock.now)
            handled = plan.handled
            if !plan.steps.isEmpty {
                CraLog.note("sync: \(plan.steps.count) pins from the iPhone carried out")
                store.applyPhonePins(plan.steps)
            }
        }
        let list = PhonePins.handledList(before, adding: handled, listed: listed, now: clock.now)
        if list != before {
            state.phonePinsHandled = list
            stateFile.save(state)
        }
        return handled.contains { listed[$0] == nil }
    }

    /// Every phone's requests in the folder. A file iCloud hasn't downloaded is asked for, and read at a later look.
    private func phonePinRequests(in folder: URL) -> [PhonePins.Request] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        var requests: [PhonePins.Request] = []
        for name in Set(names.compactMap { PhonePins.isFileName($0) ? $0 : PhonePins.fileName(placeholder: $0) }).sorted() {
            let url = folder.appendingPathComponent(name)
            if !names.contains(name) || downloadStatus(url).map({ $0 != .current }) == true {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                continue
            }
            guard let data = Self.coordinatedRead(name, in: folder), let file = try? Self.decoder.decode(PhonePins.self, from: data),
                  file.version <= PhonePins.currentVersion else { continue }
            requests += file.requests
        }
        return requests
    }

    // MARK: Watching

    private func startWatching() {
        stopWatching()
        guard let folder else { return }
        poller = clock.every(Self.pollInterval) { [weak self] in self?.poll() }
        watcher = Self.watch(folder) { [weak self] in MainActor.assumeIsolated { self?.lookSoon() } }
        // iCloud: a download finishing changes no directory entry the source sees; the metadata
        // query reports it (and every other change in the container's Documents).
        if case .iCloud? = location, ProcessInfo.processInfo.environment["CRA_SYNC_ICLOUD_DIR"] == nil {
            let query = NSMetadataQuery()
            query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
            query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
            for name in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
                queryObservers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.lookSoon() }
                })
            }
            query.start()
            metadataQuery = query
        }
    }

    /// Calls `changed` on `queue` when an entry in `folder` is added, renamed or removed, until cancelled.
    static func watch(_ folder: URL, on queue: DispatchQueue = .main, _ changed: @escaping () -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: queue)
        source.setEventHandler(handler: changed)
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }

    /// A provider writes a bundle file by file; one look after the last of them.
    private func lookSoon() {
        watcherDebounce?.cancel()
        watcherDebounce = clock.after(1) { [weak self] in self?.poll() }
    }

    private func stopWatching() {
        poller?.cancel()
        poller = nil
        watcherDebounce?.cancel()
        watcherDebounce = nil
        writeSoon?.cancel()
        writeSoon = nil
        watcher?.cancel()
        watcher = nil
        metadataQuery?.stop()
        metadataQuery = nil
        for o in queryObservers { NotificationCenter.default.removeObserver(o) }
        queryObservers = []
    }
}
