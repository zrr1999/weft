import Foundation

/// Arc's `StorableSidebar.json` as it was on the day it was imported, kept beside Weft's own
/// sidebar so a later Weft can build those spaces again without Arc and without Arc's cloud.
/// The bytes are Arc's file, not a Weft document: nothing here re-encodes them, and they are
/// not one of the eight sidebars `SyncHistory` keeps for merging.
public struct ArcSidebarSnapshot: Equatable, Sendable, Hashable, Comparable {
    /// `yyyy-MM-dd` in the calendar the import was filed under.
    public var day: String
    /// 1 for the first sidebar frozen that day. 2 and on when that day already held a different file,
    /// so a later import never replaces the earlier one.
    public var sequence: Int

    public init(day: String, sequence: Int) {
        self.day = day
        self.sequence = sequence
    }

    /// `2026-12-06` or `2026-12-06-2`. The stem of the file in `ArcSidebarSnapshots`.
    public var name: String { sequence == 1 ? day : "\(day)-\(sequence)" }
    public var fileName: String { name + ".json" }

    public static func < (lhs: ArcSidebarSnapshot, rhs: ArcSidebarSnapshot) -> Bool {
        if lhs.day != rhs.day { return lhs.day < rhs.day }
        return lhs.sequence < rhs.sequence
    }
}

public enum ArcSidebarSnapshots {
    /// Directory under the data folder. Not inside Arc's folder, so deleting Arc keeps the freeze.
    public static let folderName = "ArcSidebarSnapshots"
    /// Command-bar and `weft://action/` id that restores the newest snapshot.
    public static let restoreNewestCommand = "restoreArcSidebar"
    /// Prefix of the id that restores one snapshot: `restoreArcSidebar:2026-12-06-2`.
    public static let commandPrefix = "restoreArcSidebar:"

    public static func directory(in dataFolder: URL) -> URL {
        dataFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// The calendar day `date` falls on, `yyyy-MM-dd`. The calendar picks the time zone, so the
    /// file is named for the day the person imported, not for UTC.
    public static func day(of date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public enum Decision: Equatable, Sendable {
        /// These bytes are already frozen for this day.
        case keep(ArcSidebarSnapshot)
        /// Write them to a new file. The name is not one of `present`.
        case write(ArcSidebarSnapshot)
    }

    /// What to do with `bytes` on `day`. Nil when there is nothing to keep. A snapshot from another
    /// day does not count: the same sidebar imported on a later day is that later day's freeze.
    /// `present` is this day's snapshots, in whatever order, with the bytes of each file.
    public static func decide(bytes: Data, day: String, present: [(ArcSidebarSnapshot, Data)]) -> Decision? {
        guard !bytes.isEmpty else { return nil }
        let sameDay = present.filter { $0.0.day == day }
        if let kept = sameDay.first(where: { $0.1 == bytes }) { return .keep(kept.0) }
        var sequence = 1
        let taken = Set(sameDay.map(\.0.sequence))
        while taken.contains(sequence) { sequence += 1 }
        return .write(ArcSidebarSnapshot(day: day, sequence: sequence))
    }

    /// Writes `bytes` under `folder` for the day `date` falls on, or returns the snapshot that
    /// already holds them. Nil when `bytes` is empty or the folder cannot be written. Never
    /// replaces a file already there.
    public static func freeze(_ bytes: Data, on date: Date, calendar: Calendar, in folder: URL) -> ArcSidebarSnapshot? {
        let day = day(of: date, calendar: calendar)
        let listed = list(in: folder).filter { $0.day == day }
        var present: [(ArcSidebarSnapshot, Data)] = []
        for snapshot in listed {
            guard let stored = try? Data(contentsOf: folder.appendingPathComponent(snapshot.fileName)) else { continue }
            present.append((snapshot, stored))
        }
        guard let decision = decide(bytes: bytes, day: day, present: present) else { return nil }
        switch decision {
        case .keep(let snapshot):
            return snapshot
        case .write(let snapshot):
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try bytes.write(to: folder.appendingPathComponent(snapshot.fileName), options: .atomic)
                return snapshot
            } catch {
                return nil
            }
        }
    }

    /// Snapshots in `folder`, newest day first and, within a day, the later import first.
    /// Names that are not `yyyy-MM-dd` or `yyyy-MM-dd-<n>` (n ≥ 2, no leading zero) are ignored.
    public static func list(in folder: URL) -> [ArcSidebarSnapshot] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.compactMap { name in
            guard name.hasSuffix(".json") else { return nil }
            return parse(stem: String(name.dropLast(".json".count)))
        }.sorted(by: >)
    }

    public static func read(_ snapshot: ArcSidebarSnapshot, in folder: URL) throws -> Data {
        try Data(contentsOf: folder.appendingPathComponent(snapshot.fileName))
    }

    public struct RestoreRow: Equatable, Sendable {
        public var snapshot: ArcSidebarSnapshot
        /// `2026-12-06`, or `2026-12-06 (2)` for a later import that same day.
        public var title: String
    }

    /// Menu and command-bar rows, newest first. Empty when nothing is frozen, so the command stays hidden.
    public static func restoreRows(_ snapshots: [ArcSidebarSnapshot]) -> [RestoreRow] {
        snapshots.sorted(by: >).map { snapshot in
            let title = snapshot.sequence == 1 ? snapshot.day : "\(snapshot.day) (\(snapshot.sequence))"
            return RestoreRow(snapshot: snapshot, title: title)
        }
    }

    public static func commandID(for snapshot: ArcSidebarSnapshot) -> String {
        commandPrefix + snapshot.name
    }

    /// The snapshot `id` names, or nil when `id` is the newest-snapshot command or names nothing here.
    public static func snapshot(forCommand id: String, among snapshots: [ArcSidebarSnapshot]) -> ArcSidebarSnapshot? {
        guard id.hasPrefix(commandPrefix) else { return nil }
        let name = String(id.dropFirst(commandPrefix.count))
        return snapshots.first { $0.name == name }
    }

    private static func parse(stem: String) -> ArcSidebarSnapshot? {
        let parts = stem.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else { return nil }
        guard parts.allSatisfy({ part in !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let day = "\(parts[0])-\(parts[1])-\(parts[2])"
        guard parts.count == 4 else { return ArcSidebarSnapshot(day: day, sequence: 1) }
        guard let sequence = Int(parts[3]), sequence >= 2, String(sequence) == parts[3] else { return nil }
        return ArcSidebarSnapshot(day: day, sequence: sequence)
    }
}
