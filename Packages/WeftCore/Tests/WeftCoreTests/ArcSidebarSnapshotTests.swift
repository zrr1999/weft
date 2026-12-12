import Foundation
import Testing
import WeftCore

/// The Arc sidebar frozen on the day it was imported, and the rows that restore it.
struct ArcSidebarSnapshotTests {
    private static func utc() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(calendar: calendar, year: year, month: month, day: day, hour: hour))!
    }

    @Test func theDayFollowsTheCalendar() {
        let utc = Self.utc()
        let afternoon = Self.date(2026, 12, 6, 16, calendar: utc)
        #expect(ArcSidebarSnapshots.day(of: afternoon, calendar: utc) == "2026-12-06")
        var shanghai = Calendar(identifier: .gregorian)
        shanghai.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        #expect(ArcSidebarSnapshots.day(of: afternoon, calendar: shanghai) == "2026-12-07")
    }

    @Test func anEmptySidebarIsNotFrozen() {
        #expect(ArcSidebarSnapshots.decide(bytes: Data(), day: "2026-12-06", present: []) == nil)
    }

    @Test func theSameBytesOnALaterDayAreThatDaysFreeze() {
        let earlier = ArcSidebarSnapshot(day: "2026-12-05", sequence: 1)
        let bytes = Data("sidebar".utf8)
        #expect(ArcSidebarSnapshots.decide(bytes: bytes, day: "2026-12-06", present: [(earlier, bytes)])
            == .write(ArcSidebarSnapshot(day: "2026-12-06", sequence: 1)))
    }

    @Test func aSecondSidebarTheSameDayTakesTheNextFreeNumber() {
        let first = ArcSidebarSnapshot(day: "2026-12-06", sequence: 1)
        let third = ArcSidebarSnapshot(day: "2026-12-06", sequence: 3)
        let decision = ArcSidebarSnapshots.decide(bytes: Data("c".utf8), day: "2026-12-06", present: [
            (first, Data("a".utf8)), (third, Data("b".utf8)),
        ])
        #expect(decision == .write(ArcSidebarSnapshot(day: "2026-12-06", sequence: 2)))
        #expect(ArcSidebarSnapshots.decide(bytes: Data("a".utf8), day: "2026-12-06", present: [
            (third, Data("b".utf8)), (first, Data("a".utf8)),
        ]) == .keep(first))
    }

    @Test func freezeKeepsTheBytesAndNeverReplacesAnEarlierFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("weft-arc-snap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let calendar = Self.utc()
        let day = Self.date(2026, 12, 6, 9, calendar: calendar)
        #expect(ArcSidebarSnapshots.list(in: folder).isEmpty)

        let original = Data("{\n  \"sidebar\": 1\n}".utf8)
        let first = try #require(ArcSidebarSnapshots.freeze(original, on: day, calendar: calendar, in: folder))
        #expect(first.name == "2026-12-06")
        #expect(try ArcSidebarSnapshots.read(first, in: folder) == original)
        #expect(ArcSidebarSnapshots.freeze(original, on: day, calendar: calendar, in: folder) == first)

        let later = Data("{\n  \"sidebar\": 2\n}".utf8)
        let second = try #require(ArcSidebarSnapshots.freeze(later, on: day, calendar: calendar, in: folder))
        #expect(second.name == "2026-12-06-2")
        #expect(try ArcSidebarSnapshots.read(first, in: folder) == original)
        #expect(try ArcSidebarSnapshots.read(second, in: folder) == later)

        let next = Self.date(2026, 12, 7, 9, calendar: calendar)
        let third = try #require(ArcSidebarSnapshots.freeze(original, on: next, calendar: calendar, in: folder))
        #expect(third == ArcSidebarSnapshot(day: "2026-12-07", sequence: 1))
        #expect(ArcSidebarSnapshots.list(in: folder).map(\.name) == ["2026-12-07", "2026-12-06-2", "2026-12-06"])

        try Data("notes".utf8).write(to: folder.appendingPathComponent("notes.json"))
        try Data("nope".utf8).write(to: folder.appendingPathComponent("2026-12-06-1.json"))
        try Data("nope".utf8).write(to: folder.appendingPathComponent("2026-12-06-02.json"))
        try Data("nope".utf8).write(to: folder.appendingPathComponent("2026-12-06-.json"))
        #expect(ArcSidebarSnapshots.list(in: folder).map(\.name) == ["2026-12-07", "2026-12-06-2", "2026-12-06"])

        let rows = ArcSidebarSnapshots.restoreRows(ArcSidebarSnapshots.list(in: folder))
        #expect(rows.map(\.title) == ["2026-12-07", "2026-12-06 (2)", "2026-12-06"])
        #expect(ArcSidebarSnapshots.restoreRows([]) == [])
        #expect(ArcSidebarSnapshots.commandID(for: second) == "restoreArcSidebar:2026-12-06-2")
        #expect(ArcSidebarSnapshots.snapshot(forCommand: ArcSidebarSnapshots.commandID(for: second), among: rows.map(\.snapshot)) == second)
        #expect(ArcSidebarSnapshots.snapshot(forCommand: ArcSidebarSnapshots.restoreNewestCommand, among: [second]) == nil)
        #expect(ArcSidebarSnapshots.snapshot(forCommand: "restoreArcSidebar:missing", among: [second]) == nil)
    }

    @Test func aFolderThatCannotBeWrittenFreezesNothing() throws {
        let blocked = FileManager.default.temporaryDirectory.appendingPathComponent("weft-arc-snap-file-\(UUID().uuidString)")
        try Data("x".utf8).write(to: blocked)
        defer { try? FileManager.default.removeItem(at: blocked) }
        let inside = blocked.appendingPathComponent("ArcSidebarSnapshots", isDirectory: true)
        #expect(ArcSidebarSnapshots.freeze(Data("sidebar".utf8), on: Self.date(2026, 12, 6, 9, calendar: Self.utc()), calendar: Self.utc(), in: inside) == nil)
    }

    @Test func readingAMissingSnapshotThrows() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("weft-arc-snap-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: (any Error).self) {
            try ArcSidebarSnapshots.read(ArcSidebarSnapshot(day: "1999-01-01", sequence: 1), in: folder)
        }
    }
}
