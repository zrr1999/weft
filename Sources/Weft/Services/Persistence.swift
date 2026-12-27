import Foundation

/// Folders of deleted profiles, removed before Chromium starts (it keeps a loaded
/// profile's files open for the rest of the session).
enum ProfileCleanup {
    private static var file: JSONStore<[String]> { JSONStore("deleted-profiles.json") }

    static func schedule(_ directoryName: String) {
        file.saveNow(Array(Set(file.load(or: { [] }) + [directoryName])))
    }

    /// Told each folder name removed (WebKit's data for that profile goes too).
    nonisolated(unsafe) static var removed: ((String) -> Void)?

    /// Call before Chromium initializes.
    static func run() {
        let names = file.load(or: { [] })
        guard !names.isEmpty else { return }
        for name in names where name.hasPrefix("Profile ") {
            try? FileManager.default.removeItem(at: AppPaths.chromiumCache.appendingPathComponent(name, isDirectory: true))
            removed?(name)
        }
        file.saveNow([])
    }
}

enum AppPaths {
    private static let override = ProcessInfo.processInfo.environment["WEFT_DATA_DIR"]
    private static let development = Bundle.main.bundleIdentifier == "com.zrr1999.weft.dev"
    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    /// A separate data folder must not add events to the daily browser's timeline.
    static let timelineHome = DataFolderPath.sharesLocalTimeline(bundleID: Bundle.main.bundleIdentifier, dataDirectory: override)
        ? FileManager.default.homeDirectoryForCurrentUser : nil

    // Finder launches have no shell environment. The dev bundle still needs its own profile.
    private static let directory: URL = {
        if let path = override, !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return DataFolderPath.directory(in: support, development: development)
    }()

    private static let craOverride = ProcessInfo.processInfo.environment["WEFT_CRA_DIR"].flatMap {
        $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true)
    }
    static var craImportDir: URL { craOverride ?? support.appendingPathComponent("Cra", isDirectory: true) }
    static var sharesCraProfile: Bool { DataFolderPath.sharesCraProfile(directory, in: support, importSource: craOverride) }

    static let supportDir: URL = {
        let base = directory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // Through any symbolic link, as Chromium names its user data folder: a folder moved to another disk with a
        // link left in its place made every profile but Default fail to load (#906).
        return DataFolderPath.resolved(base)
    }()
    static var chromiumCache: URL { supportDir.appendingPathComponent("Chromium", isDirectory: true) }
    static var favicons: URL {
        let u = supportDir.appendingPathComponent("Favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var log: URL { supportDir.appendingPathComponent("chromium.log") }
    static func file(_ name: String) -> URL { supportDir.appendingPathComponent(name) }
}

/// Where every JSONStore encodes and writes, one file at a time and in call order. Off the
/// main thread, which is also Chromium's UI thread: encoding a 2000-entry archive.json
/// took ~30 ms there, two to four dropped frames after every tab switch.
private let persistenceQueue = DispatchQueue(label: "com.zrr1999.weft.persistence", qos: .utility)

/// One JSON file, loaded once, saved with a short debounce. Writes are atomic
/// and the previous version is kept as `<name>.bak`, which is what Arc does
/// with its timestamped Storable*.json copies, minus the pile-up.
final class JSONStore<T: Codable> {
    let url: URL
    private var pending: DispatchWorkItem?
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(_ name: String) { url = AppPaths.file(name) }

    func load(or fallback: () -> T) -> T {
        guard let data = try? Data(contentsOf: url) else { return fallback() }
        do { return try Perf.time(.jsonLoad) { try decoder.decode(T.self, from: data) } } catch {
            // Corrupt file: keep it aside for forensics and start fresh.
            WeftLog.fault("\(url.lastPathComponent) unreadable, set aside as .corrupt: \(error)")
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("corrupt"))
            return fallback()
        }
    }

    func save(_ value: T, delay: TimeInterval = 0.4) {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.write(value) }
        pending = item
        persistenceQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Writes before returning (quit, launch-time bookkeeping), after any write in flight.
    func saveNow(_ value: T) {
        pending?.cancel()
        pending = nil
        persistenceQueue.sync { write(value) }
    }

    /// Writes a save still waiting out its delay now, after any write in flight, as saveNow does: a test that reads the
    /// file next, as a relaunch would, waits for nothing.
    func flush() {
        guard let item = pending else { return }
        pending = nil
        // On the queue the timer can't run it in between, and cancelled it never runs again.
        persistenceQueue.sync {
            item.perform()
            item.cancel()
        }
    }

    /// Saves atomically and keeps the previous contents in `<name>.bak`.
    private static func replace(_ url: URL, with data: Data) throws {
        let fm = FileManager.default
        let bak = url.appendingPathExtension("bak")
        if fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        try data.write(to: url, options: .atomic)
    }

    private func write(_ value: T) {
        let started = Perf.now()
        defer { Perf.time(.jsonSave, ms: Perf.ms(since: started)) }
        let data: Data
        do { data = try encoder.encode(value) } catch {
            WeftLog.fault("\(url.lastPathComponent) not saved, encoding failed: \(error)")
            return
        }
        do {
            try Self.replace(url, with: data)
            Perf.count(.fileSaved, url.lastPathComponent)
        } catch {
            WeftLog.fault("\(url.lastPathComponent) not saved: \(error.localizedDescription)")
        }
    }
}
