import Foundation
import SQLite3

/// Local recovery versions. The picker reads names and dates without decoding every saved sidebar.
/// A single queue orders manual saves, automatic saves, removals and reads across all windows.
final class SpaceHistory {
    struct Version {
        let id: Int64
        let spaceID: UUID
        let title: String
        let date: Date
    }

    private let file: URL
    private let queue = DispatchQueue(label: "weft.space-history", qos: .utility)
    init(file: URL = AppPaths.file("space-history.sqlite")) { self.file = file }

    func record(_ snapshots: [SpaceSnapshot], at now: Date, completion: (@MainActor (Bool) -> Void)? = nil) {
        queue.async {
            let saved: Void? = self.perform { db in
                try self.write(db, "BEGIN IMMEDIATE")
                // Closing the connection rolls back the whole batch on error.
                try self.write(db, "DELETE FROM versions WHERE saved < ?", [now.addingTimeInterval(-SpaceSnapshot.retention).timeIntervalSince1970])
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                for snapshot in snapshots {
                    let key = snapshot.space.id.uuidString
                    let previous = try self.content(db, "SELECT content FROM versions WHERE space = ? ORDER BY id DESC LIMIT 1", [key])
                    if let previous, (try? PropertyListDecoder().decode(SpaceSnapshot.self, from: previous)) == snapshot { continue }
                    try self.write(db, "INSERT INTO versions(space, profile, title, saved, content) VALUES(?, ?, ?, ?, ?)",
                                   [key, snapshot.space.profileID?.uuidString, snapshot.space.title, now.timeIntervalSince1970, try encoder.encode(snapshot)])
                    try self.write(db, "DELETE FROM versions WHERE id IN (SELECT id FROM versions WHERE space = ? ORDER BY id DESC LIMIT -1 OFFSET ?)",
                                   [key, SpaceSnapshot.versionsPerSpace])
                }
                try self.write(db, "COMMIT")
            }
            if let completion { DispatchQueue.main.async { completion(saved != nil) } }
        }
    }

    /// Nil means a storage error; an empty list is a successful read on a fresh Mac.
    func versions(at now: Date) -> [Version]? {
        queue.sync {
            perform { db in
                try query(db, "SELECT id, space, title, saved FROM versions WHERE saved >= ? ORDER BY saved DESC, id DESC",
                          [now.addingTimeInterval(-SpaceSnapshot.retention).timeIntervalSince1970]) { row in
                    guard let spaceID = UUID(uuidString: String(cString: sqlite3_column_text(row, 1))) else { throw CocoaError(.fileReadCorruptFile) }
                    return Version(id: sqlite3_column_int64(row, 0), spaceID: spaceID, title: String(cString: sqlite3_column_text(row, 2)),
                                   date: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)))
                }
            }
        }
    }

    func snapshot(_ id: Int64, at now: Date) -> SpaceSnapshot? {
        queue.sync {
            perform { db in
                try content(db, "SELECT content FROM versions WHERE id = ? AND saved >= ?",
                            [id, now.addingTimeInterval(-SpaceSnapshot.retention).timeIntervalSince1970]).map {
                    try PropertyListDecoder().decode(SpaceSnapshot.self, from: $0)
                }
            } ?? nil
        }
    }

    func remove(in range: BrowsingDataClear.Range) {
        queue.sync {
            _ = perform { db in
                switch range {
                case .allTime: try write(db, "DELETE FROM versions")
                case .since(let date): try write(db, "DELETE FROM versions WHERE saved >= ?", [date.timeIntervalSince1970])
                case .before(let date): try write(db, "DELETE FROM versions WHERE saved < ?", [date.timeIntervalSince1970])
                }
            }
        }
    }

    func remove(profile: UUID) {
        queue.sync { _ = perform { db in try write(db, "DELETE FROM versions WHERE profile = ?", [profile.uuidString]) } }
    }

    func flush() { queue.sync {} }

    private func perform<T>(_ work: (OpaquePointer) throws -> T) -> T? {
        var handle: OpaquePointer?
        let result = sqlite3_open(file.path, &handle)
        defer { sqlite3_close(handle) }
        do {
            guard result == SQLITE_OK, let db = handle else { throw CocoaError(.fileWriteUnknown) }
            sqlite3_busy_timeout(db, 1000)
            try write(db, "PRAGMA secure_delete=ON")
            try write(db, """
                CREATE TABLE IF NOT EXISTS versions(id INTEGER PRIMARY KEY AUTOINCREMENT, space TEXT NOT NULL, profile TEXT,
                                                     title TEXT NOT NULL, saved REAL NOT NULL, content BLOB NOT NULL)
                """)
            try write(db, "CREATE INDEX IF NOT EXISTS versions_by_space ON versions(space, id)")
            return try work(db)
        } catch {
            WeftLog.fault("Space history unavailable: \(error.localizedDescription)")
            return nil
        }
    }

    private func content(_ db: OpaquePointer, _ sql: String, _ values: [Any?]) throws -> Data? {
        try query(db, sql, values) { row in
            guard let bytes = sqlite3_column_blob(row, 0) else { throw CocoaError(.fileReadCorruptFile) }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, 0)))
        }.first
    }

    private func write(_ db: OpaquePointer, _ sql: String, _ values: [Any?] = []) throws {
        _ = try query(db, sql, values) { _ in () }
    }

    private func query<T>(_ db: OpaquePointer, _ sql: String, _ values: [Any?],
                          row: (OpaquePointer) throws -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw CocoaError(.fileReadUnknown) }
        defer { sqlite3_finalize(statement) }
        SQLite.bind(statement, values)
        var rows: [T] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            rows.append(try row(statement))
            step = sqlite3_step(statement)
        }
        guard step == SQLITE_DONE else { throw CocoaError(.fileWriteUnknown) }
        return rows
    }
}
