import Foundation
import Testing
import WeftCore

struct LocalTimelineTests {
    @Test func recordLineMatchesTheSharedFormat() {
        #expect(LocalTimeline.recordLine(timeMilliseconds: 10, source: "rill", kind: "dictation.started", id: "run")
            == #"{"v":1,"t":10,"src":"rill","kind":"dictation.started","id":"run"}"#)
        #expect(LocalTimeline.recordLine(timeMilliseconds: 30, source: "rill", kind: "dictation.inserted", id: "run", ok: false)
            == #"{"v":1,"t":30,"src":"rill","kind":"dictation.inserted","id":"run","ok":false}"#)
        #expect(LocalTimeline.recordLine(timeMilliseconds: 40, source: "weft", kind: LocalTimeline.agentAction, name: "page_click")
            == #"{"v":1,"t":40,"src":"weft","kind":"agent.action","name":"page_click"}"#)
        #expect(LocalTimeline.recordLine(timeMilliseconds: 15, source: "weft", kind: LocalTimeline.pageOpened, id: "tab")
            == #"{"v":1,"t":15,"src":"weft","kind":"page.opened","id":"tab"}"#)
    }

    @Test func recordLineDropsTextThatIsNotAToken() {
        let line = LocalTimeline.recordLine(
            timeMilliseconds: 1,
            source: "weft",
            kind: LocalTimeline.agentAction,
            name: "https://user:secret@example.com/note"
        )
        #expect(line == #"{"v":1,"t":1,"src":"weft","kind":"agent.action"}"#)
        #expect(LocalTimeline.recordLine(timeMilliseconds: 1, source: "weft", kind: "page opened") == nil)
    }

    @Test func readerSortsBothAppsByTimeAndSkipsBrokenLines() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let later = try #require(LocalTimeline.recordLine(timeMilliseconds: 30, source: "rill", kind: "dictation.inserted", id: "run", ok: true))
        let earlier = try #require(LocalTimeline.recordLine(timeMilliseconds: 10, source: "rill", kind: "dictation.started", id: "run"))
        try LocalTimeline.append(later, to: url)
        try LocalTimeline.append("not json", to: url)
        try LocalTimeline.append(#"{"v":1,"t":20,"src":"weft","kind":"page.opened","id":"tab"}"#, to: url)
        try LocalTimeline.append(earlier, to: url)
        let sameTime = try #require(LocalTimeline.recordLine(timeMilliseconds: 20, source: "rill", kind: "dictation.submitted", id: "run"))
        try LocalTimeline.append(sameTime, to: url)

        let events = try LocalTimeline.read(from: url)
        #expect(events.map(\.timeMilliseconds) == [10, 20, 20, 30])
        #expect(events.map(\.kind) == ["dictation.started", "page.opened", "dictation.submitted", "dictation.inserted"])
        #expect(events.map(\.source) == ["rill", "weft", "rill", "rill"])
        #expect(events[3].ok == true)
        #expect(events[1].id == "tab")
        let fileMode = try mode(of: url)
        let directoryMode = try mode(of: url.deletingLastPathComponent())
        #expect(fileMode & 0o777 == 0o600)
        #expect(directoryMode & 0o777 == 0o700)
    }

    @Test func missingFileReadsAsEmpty() throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("events.jsonl")
        #expect(try LocalTimeline.read(from: missing).isEmpty)
        let home = URL(fileURLWithPath: "/Users/example", isDirectory: true)
        #expect(LocalTimeline.fileURL(home: home).path == "/Users/example/Library/Application Support/LocalTimeline/events.jsonl")
    }

    @Test func eventRejectsTheWrongVersionAndANonTokenField() {
        #expect(LocalTimeline.event(from: #"{"v":2,"t":1,"src":"weft","kind":"page.opened"}"#) == nil)
        #expect(LocalTimeline.event(from: #"{"v":1,"t":1,"src":"weft","kind":"page.opened","ok":"yes"}"#) == nil)
        #expect(LocalTimeline.event(from: #"{"v":1,"t":1,"src":"weft","kind":"agent.action","name":"page click"}"#) == nil)
        let parsed = LocalTimeline.event(from: #"{"v":1,"t":10,"src":"rill","kind":"dictation.started","id":"run"}"#)
        #expect(parsed?.kind == "dictation.started")
        #expect(parsed?.timeMilliseconds == 10)
    }

    @Test func appendDropsTheOldestLinesPastTheLimit() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let lines = try [10, 20, 30].map { time in
            try #require(LocalTimeline.recordLine(timeMilliseconds: Int64(time), source: "weft", kind: LocalTimeline.pageOpened, id: "tab"))
        }
        let limit = lines[0].utf8.count + 1
        for line in lines {
            try LocalTimeline.append(line, to: url, limit: limit)
        }
        let events = try LocalTimeline.read(from: url)
        #expect(events.map(\.timeMilliseconds) == [30])
    }

    @Test func appendRejectsAnOversizedLine() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            try LocalTimeline.append(String(repeating: "a", count: 513), to: url)
            Issue.record("an oversized line was written")
        } catch let error as LocalTimelineError {
            #expect(error == .lineTooLong)
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    private func mode(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }
}
