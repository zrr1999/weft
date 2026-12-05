import Darwin
import Foundation
import SQLite3

/// Chrome owns the destination database while it runs. Snapshot only browsing history at import,
/// then merge visits before the next engine launch. Neither downloads nor credentials are staged.
enum ArcProfileImport {
    private enum Failure: Error { case database, missingSchema, invalidProfile }

    private final class Database {
        let handle: OpaquePointer

        init(_ file: URL) throws {
            var connection: OpaquePointer?
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_URI
            guard sqlite3_open_v2(file.path, &connection, flags, nil) == SQLITE_OK, let connection else {
                sqlite3_close(connection)
                throw Failure.database
            }
            handle = connection
            sqlite3_busy_timeout(handle, 5000)
            let status = sqlite3_create_function_v2(handle, "retired_board_url", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, _, values in
                guard let text = sqlite3_value_text(values?[0]) else { sqlite3_result_int(context, 0); return }
                sqlite3_result_int(context, AppLinks.isRetiredEaselURL(String(cString: text)) ? 1 : 0)
            }, nil, nil, nil)
            guard status == SQLITE_OK else { throw Failure.database }
        }
        deinit { sqlite3_close(handle) }

        func execute(_ sql: String) throws {
            guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.database }
        }

        /// The path is a bound value. Opening sources read-only also keeps a missing source from being created.
        func attach(_ file: URL, as name: String) throws {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, "ATTACH DATABASE ? AS " + name, -1, &statement, nil) == SQLITE_OK else { throw Failure.database }
            defer { sqlite3_finalize(statement) }
            SQLite.bind(statement, [file.absoluteString + "?mode=ro"])
            guard sqlite3_step(statement) == SQLITE_DONE else { throw Failure.database }
        }
        func has(_ table: String, in schema: String) -> Bool {
            !SQLite.rows(handle, "SELECT 1 FROM \(schema).sqlite_master WHERE type='table' AND name='\(table)'").isEmpty
        }
        func columns(_ table: String, in schema: String) -> Set<String> {
            Set(SQLite.rows(handle, "PRAGMA \(schema).table_info(\(table))").compactMap { $0["name"] as? String })
        }
    }

    static let inboxName = "Pending Arc Profiles"

    struct Counts {
        var visits = 0
        var bookmarks = 0
        var requiresRestart = false
    }

    static func stage(userData: URL, sources: [ImportHistorySource], in inbox: URL) throws -> Counts {
        var counts = Counts()
        let fm = FileManager.default
        let requestID = UUID().uuidString
        let work = inbox.appendingPathComponent("." + requestID, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        for source in sources {
            guard ChromiumImporter.isProfileFolder(source.folder), !source.folder.contains("/") else { throw Failure.invalidProfile }
            let profile = userData.appendingPathComponent(source.folder, isDirectory: true)
            let target = source.profile.map { "Profile " + $0.uuidString } ?? "Default"
            let folder = work.appendingPathComponent(target, isDirectory: true)
            counts.visits += try stageHistory(from: profile.appendingPathComponent("History"), in: folder)
            if let bookmarks = try ArcBookmarkImport.stage(from: profile, in: folder) {
                counts.bookmarks += bookmarks
                counts.requiresRestart = true
            }
        }
        counts.requiresRestart = counts.requiresRestart || counts.visits > 0
        if counts.requiresRestart { try fm.moveItem(at: work, to: inbox.appendingPathComponent(requestID)) }
        return counts
    }

    private static func stageHistory(from source: URL, in folder: URL) throws -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return 0 }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let staging = folder.appendingPathComponent(id + ".partial")
        defer { try? fm.removeItem(at: staging) }
        let db = try Database(staging)
        try db.attach(source, as: "arc")
        guard db.has("visits", in: "arc") else { return 0 }
        let columns = db.columns("visits", in: "arc")
        let opener = columns.contains("opener_visit") ? "opener_visit" : "0"
        let duration = columns.contains("visit_duration") ? "visit_duration" : "0"
        try db.execute("""
            BEGIN;
            CREATE TABLE pages AS SELECT id,url,title,visit_count,typed_count,hidden FROM arc.urls WHERE NOT retired_board_url(url);
            CREATE UNIQUE INDEX page_ids ON pages(id);
            CREATE TABLE events AS SELECT id,url,visit_time,transition,from_visit,\(opener) AS opener,\(duration) AS duration
              FROM arc.visits WHERE url IN (SELECT id FROM pages);
            COMMIT;
            """)
        let count = Int(SQLite.rows(db.handle, "SELECT COUNT(*) AS n FROM events").first?["n"] as? Int64 ?? 0)
        guard count > 0 else { return 0 }
        try fm.moveItem(at: staging, to: folder.appendingPathComponent(id + ".sqlite"))
        return count
    }

    /// Failed batches remain for the next launch. Replaying after commit is safe if removing the batch was interrupted.
    @discardableResult
    static func applyPending(in inbox: URL, to root: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: inbox.path) else { return true }
        let lock = open(inbox.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { return false }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return false }
        var complete = true
        do {
            for request in try fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                where UUID(uuidString: request.lastPathComponent) != nil {
                for folder in try fm.contentsOfDirectory(at: request, includingPropertiesForKeys: nil) {
                    let name = folder.lastPathComponent
                    guard name == "Default" || (name.hasPrefix("Profile ") && UUID(uuidString: String(name.dropFirst(8))) != nil) else { continue }
                    let profile = root.appendingPathComponent(name, isDirectory: true)
                    for batch in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                        do {
                            try fm.createDirectory(at: profile, withIntermediateDirectories: true)
                            switch batch.pathExtension {
                            case "bookmarks": try ArcBookmarkImport.merge(batch, into: profile.appendingPathComponent("Bookmarks"))
                            case "sqlite": try merge(batch, into: profile.appendingPathComponent("History"), template: root.appendingPathComponent("Default/History"))
                            default: continue
                            }
                            try fm.removeItem(at: batch)
                        } catch { complete = false }
                    }
                    if try fm.contentsOfDirectory(atPath: folder.path).isEmpty { try fm.removeItem(at: folder) }
                }
                if try fm.contentsOfDirectory(atPath: request.path).isEmpty { try fm.removeItem(at: request) }
            }
        } catch { complete = false }
        if !complete { WeftLog.note("Arc profile import will retry on the next launch") }
        return complete
    }

    private static func merge(_ batch: URL, into file: URL, template: URL) throws {
        let db = try Database(file)
        try db.attach(batch, as: "incoming")
        // A new Space may never have loaded a page. Use the installed engine's own empty schema for its profile.
        if !db.has("visits", in: "main") {
            guard file != template, FileManager.default.fileExists(atPath: template.path) else { throw Failure.missingSchema }
            try db.attach(template, as: "model")
        }
        try db.execute("BEGIN IMMEDIATE")
        defer { try? db.execute("ROLLBACK") }
        if !db.has("visits", in: "main") {
            guard db.has("visits", in: "model"), db.has("meta", in: "model") else { throw Failure.missingSchema }
            // Copy definitions and schema version only, never the browsing data of the other profile.
            let definitions = SQLite.rows(db.handle, """
                SELECT sql FROM model.sqlite_master WHERE name NOT LIKE 'sqlite_%' AND sql IS NOT NULL
                ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, rowid
                """)
            for row in definitions { if let sql = row["sql"] as? String { try db.execute(sql) } }
            try db.execute("INSERT INTO meta SELECT * FROM model.meta WHERE key IN ('version','last_compatible_version')")
        }
        // A pending batch can predate the retirement of board links.
        try db.execute("""
            CREATE TEMP VIEW import_pages AS SELECT * FROM incoming.pages WHERE NOT retired_board_url(url);
            INSERT INTO urls(url,title,visit_count,typed_count,last_visit_time,hidden)
              SELECT p.url,p.title,0,0,0,p.hidden FROM import_pages p
              WHERE NOT EXISTS(SELECT 1 FROM urls u WHERE u.url=p.url);
            CREATE TEMP TABLE matched AS
              SELECT e.id,e.visit_time,e.transition,e.duration,e.from_visit,e.opener,u.id AS local_url,
                     ROW_NUMBER() OVER(PARTITION BY u.id,e.visit_time,e.transition ORDER BY e.id) AS occurrence
              FROM incoming.events e JOIN import_pages p ON p.id=e.url JOIN urls u ON u.url=p.url;
            CREATE TEMP TABLE coordinates AS SELECT DISTINCT local_url,visit_time,transition FROM matched;
            CREATE TEMP VIEW local_events AS
              SELECT v.id,v.url,v.visit_time,v.transition,
                     ROW_NUMBER() OVER(PARTITION BY v.url,v.visit_time,v.transition ORDER BY v.id) AS occurrence
              FROM coordinates c CROSS JOIN visits v
              WHERE v.url=c.local_url AND v.visit_time=c.visit_time AND v.transition=c.transition;
            CREATE TEMP VIEW visit_map AS SELECT m.id AS source,v.id AS dest
              FROM matched m JOIN local_events v ON v.url=m.local_url AND v.visit_time=m.visit_time
              AND v.transition=m.transition AND v.occurrence=m.occurrence;
            CREATE TEMP TABLE fresh AS SELECT m.* FROM matched m LEFT JOIN visit_map v ON v.source=m.id WHERE v.dest IS NULL;
            INSERT INTO visits(url,visit_time,from_visit,transition,segment_id,visit_duration)
              SELECT local_url,visit_time,0,transition,0,duration FROM fresh ORDER BY id;
            CREATE TEMP TABLE mapped AS SELECT * FROM visit_map;
            CREATE UNIQUE INDEX idx_source ON mapped(source);
            CREATE TEMP TABLE links AS SELECT own.dest,COALESCE(prev.dest,0) AS referrer,COALESCE(op.dest,0) AS opener
              FROM fresh f JOIN mapped own ON own.source=f.id LEFT JOIN mapped prev ON prev.source=f.from_visit
              LEFT JOIN mapped op ON op.source=f.opener;
            CREATE TEMP TABLE added AS SELECT local_url,COUNT(*) AS n,MAX(visit_time) AS latest FROM fresh GROUP BY local_url;
            UPDATE urls SET visit_count=MAX(urls.visit_count+a.n,p.visit_count),typed_count=MAX(urls.typed_count,p.typed_count),
              title=CASE WHEN COALESCE(urls.title,'')='' THEN p.title ELSE urls.title END,
              last_visit_time=MAX(urls.last_visit_time,a.latest)
              FROM added a JOIN incoming.pages p JOIN urls existing ON existing.url=p.url AND existing.id=a.local_url
              WHERE urls.id=a.local_url;
            """)
        let opener = db.columns("visits", in: "main").contains("opener_visit") ? ",opener_visit=links.opener" : ""
        try db.execute("UPDATE visits SET from_visit=links.referrer" + opener + " FROM links WHERE visits.id=links.dest; COMMIT;")
    }
}
