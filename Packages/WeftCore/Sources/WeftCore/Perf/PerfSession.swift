import Foundation

/// `Perf/session.open`: made once Chromium has started, removed when Weft quits normally. Found
/// at the next launch, it means that session ended without quitting: a crash, a force quit,
/// `kill -9` or the Mac losing power.
public struct PerfSessionMarker: Codable, Equatable, Sendable {
    public var id: String
    public var launch: Int
    public var startedAt: Date
    public var pid: Int32
    public var weftVersion: String

    // The key is part of the on-disk performance report format.
    private enum CodingKeys: String, CodingKey {
        case id, launch, startedAt, pid
        case weftVersion = "craVersion"
    }

    public init(id: String, launch: Int, startedAt: Date, pid: Int32, weftVersion: String) {
        self.id = id
        self.launch = launch
        self.startedAt = startedAt
        self.pid = pid
        self.weftVersion = weftVersion
    }
}

/// The session before this one, as this launch found it.
public struct PerfPreviousSession: Codable, Equatable, Sendable {
    public var id: String
    public var launch: Int
    public var startedAt: Date
    public var weftVersion: String
    /// Ended without quitting (its marker was still there).
    public var abnormal: Bool
    /// When it quit; nil after an abnormal end.
    public var endedAt: Date?

    // The key is part of the on-disk performance report format.
    private enum CodingKeys: String, CodingKey {
        case id, launch, startedAt, abnormal, endedAt
        case weftVersion = "craVersion"
    }

    public init(id: String, launch: Int, startedAt: Date, weftVersion: String, abnormal: Bool, endedAt: Date?) {
        self.id = id
        self.launch = launch
        self.startedAt = startedAt
        self.weftVersion = weftVersion
        self.abnormal = abnormal
        self.endedAt = endedAt
    }
}

/// When Weft records and when it writes (GitHub #91).
public enum PerfSessionRules {
    /// Settings ▸ Performance ▸ "Record performance", unless `WEFT_PERF=0` turns it off for a
    /// development run.
    public static func recording(setting: Bool, environment: [String: String]) -> Bool {
        environment["WEFT_PERF"] != "0" && setting
    }

    /// Only the Weft that owns the data folder writes, like WeftLog's rotation: a second launch
    /// that hands its URLs over and quits must not replace the running one's files.
    public static func writesFiles(owner: Bool, recording: Bool) -> Bool { owner && recording }

    /// The session before this one: the marker it left (abnormal), else the one history recorded
    /// as quitting normally, else none (the first launch, or recording was off).
    public static func previous(marker: PerfSessionMarker?, history: PerfHistory) -> PerfPreviousSession? {
        if let m = marker {
            return PerfPreviousSession(id: m.id, launch: m.launch, startedAt: m.startedAt, weftVersion: m.weftVersion, abnormal: true, endedAt: nil)
        }
        return history.lastSession
    }
}
