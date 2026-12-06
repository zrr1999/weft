import Foundation
import Testing
import WeftCore

/// #742 and #809, over generated addresses instead of one fixture each.
struct ImportBugPropertyTests {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    /// Files, bookmarklets and another browser's own pages come over. A blank or new-tab page,
    /// a blob: or place:, and a weft: address do not. Case and surrounding space do not matter.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/742"))
    func httpAndFilesStayKeptWhileBlankAndWeftAddressesDoNot() {
        BugPropertyRun.draw(742) { round, rng in
            let word = BugPropertyRun.ascii(&rng, count: 6)
            let browser = ["chrome", "edge", "brave", "opera", "vivaldi"][Int.random(in: 0..<5, using: &rng)]
            let page = ["newtab", "startpage", "startpageshared"][Int.random(in: 0..<3, using: &rng)]
            let cases: [(String, Bool, ImportSkipReason?)] = [
                ("https://\(word).example/newtab?q=1#f", true, nil),
                ("http://newtab/\(word)", true, nil),
                ("https://startpage/", true, nil),
                ("file:///Users/me/\(word).html", true, nil),
                ("javascript:void(\(word))", true, nil),
                ("mailto:\(word)@example.com", true, nil),
                ("spotify:album:\(word)", true, nil),
                ("chrome://settings/\(word)", true, nil),
                ("about:preferences", true, nil),
                ("about:blankpage", true, nil),
                ("", false, nil),
                ("  \n", false, nil),
                ("about:blank", false, nil),
                ("about:blank?\(word)", false, nil),
                ("about:blank#\(word)", false, nil),
                ("about:newtab", false, nil),
                ("about:home", false, nil),
                ("\(browser)://\(page)/\(word)", false, nil),
                ("chrome://vivaldi-webui/startpage?\(word)", false, nil),
                ("blob:https://example.com/\(word)", false, .onlyInItsBrowser),
                ("place:sort=\(word)", false, .onlyInItsBrowser),
                ("weft://open?url=\(word)", false, .weftAddress),
                ("weft:action/\(word)", false, .weftAddress),
                ("cra:\(word)", false, .weftAddress),
                ("easel:\(word)", false, .weftAddress),
                ("weft-easel:\(word)", false, .weftAddress),
            ]
            for (url, keeps, reason) in cases {
                for variant in [url, url.uppercased(), " \n\(url)\t"] {
                    #expect(ImportedAddress.keeps(variant) == keeps, "\(BugPropertyRun.note(round, variant))")
                    #expect(ImportedAddress.leftOut(variant) == reason, "\(BugPropertyRun.note(round, variant))")
                }
            }
            let junk = BugPropertyRun.ascii(&rng, count: 8)
            #expect(ImportedAddress.keeps(junk) == ImportedAddress.keeps(junk.uppercased()))
            #expect(ImportedAddress.keeps(junk) == ImportedAddress.keeps(" \n\(junk)\t"))
            #expect(ImportedAddress.keeps(junk) && ImportedAddress.leftOut(junk) == nil, "\(BugPropertyRun.note(round, junk))")
        }
    }

    /// Typed web pages land on the profile the import used, a second import changes nothing, and
    /// Weft's own higher counts stay. chrome:, file: and a typed count of zero stay behind.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/809"))
    func typedImportsAreIdempotentAndStayOnTheirProfile() {
        BugPropertyRun.draw(809) { round, rng in
            let rows = (0..<6).map { index in
                row("https://s\(index)-\(BugPropertyRun.ascii(&rng, count: 4)).example/", typed: index + 1,
                    visits: index, title: "T\(index)", at: day.addingTimeInterval(Double(index)))
            }
            let profiles: [UUID?] = [nil, BugPropertyRun.id(&rng)]
            for profile in profiles {
                let first = ImportedTypedHistory.merging(rows, into: [:], profile: profile)
                let note = BugPropertyRun.note(round, "profile \(profile?.uuidString ?? "default")")
                #expect(first.map(\.url) == rows.sorted { $0.typedCount > $1.typedCount }.map { TypedCompletion.key($0.url) }, "\(note)")
                #expect(first.map { $0.typedCount ?? 0 } == Array((1...6).reversed()), "\(note)")
                #expect(first.allSatisfy { CommandBarProfileScope.suggests($0, on: profile) }, "\(note)")
                let stranger = BugPropertyRun.id(&rng)
                #expect(first.allSatisfy { !CommandBarProfileScope.suggests($0, on: stranger) }, "\(note)")
                if let profile {
                    #expect(first.allSatisfy { $0.profiles == [profile.uuidString] && !CommandBarProfileScope.suggests($0, on: nil) }, "\(note)")
                } else {
                    #expect(first.allSatisfy { $0.profiles == ["default"] }, "\(note)")
                }
                let stored = Dictionary(uniqueKeysWithValues: first.map { ($0.url, $0) })
                #expect(ImportedTypedHistory.merging(rows, into: stored, profile: profile).isEmpty, "\(note)")

                let key = TypedCompletion.key(rows[0].url)
                var mine = HistoryEntry(url: key, title: "Mine", lastVisit: rows[0].lastVisit.addingTimeInterval(60), visitCount: rows[0].visitCount + 3)
                mine.typedCount = rows[0].typedCount + 4
                mine.visited(in: profile)
                let kept = ImportedTypedHistory.merging(rows, into: [key: mine], profile: profile)
                #expect(!kept.contains { $0.url == key }, "\(note)")
                #expect(Set(kept.map(\.url)) == Set(rows.dropFirst().map { TypedCompletion.key($0.url) }), "\(note)")

                if let profile {
                    let widened = ImportedTypedHistory.merging(rows, into: stored, profile: stranger)
                    #expect(widened.count == first.count, "\(note)")
                    #expect(widened.allSatisfy { $0.profiles == [profile.uuidString, stranger.uuidString] && $0.typedCount == stored[$0.url]?.typedCount }, "\(note)")
                }
            }
            let blocked = [row("chrome://settings/", typed: 50), row("file:///tmp/a.html", typed: 40),
                           row("https://ok.example/zero", typed: 0), row("https://ok.example/neg", typed: -3),
                           row("https://ok.example/yes", typed: 2, title: "Yes")]
            let passed = ImportedTypedHistory.merging(blocked, into: [:], profile: nil)
            #expect(passed.map(\.url) == ["https://ok.example/yes"], "\(BugPropertyRun.note(round, "filtered"))")
        }
    }

    /// A bare host and the same host with "/" are one address. Their typed counts add.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/809"))
    func aBareHostAddsToItsSlash() {
        BugPropertyRun.draw(8091) { round, rng in
            let host = "\(BugPropertyRun.ascii(&rng, count: 8)).example"
            let low = Int.random(in: 1...20, using: &rng)
            let high = low + Int.random(in: 1...20, using: &rng)
            let earlier = day
            let later = day.addingTimeInterval(Double(Int.random(in: 1...5_000, using: &rng)))
            let titled = [row("https://\(host)/", typed: high, visits: 3, title: "Slash", at: later),
                          row("https://\(host)", typed: low, visits: 2, title: "Bare", at: earlier)]
            let filled = [row("https://\(host)", typed: high, visits: 2, title: "", at: later),
                          row("https://\(host)/", typed: low, visits: 4, title: "Slash", at: earlier)]
            for (rows, title, visits) in [(titled, "Slash", 5), (filled, "Slash", 6)] {
                let entries = ImportedTypedHistory.merging(rows, into: [:], profile: nil)
                let note = BugPropertyRun.note(round, host)
                #expect(entries.count == 1 && entries[0].url == "https://\(host)/", "\(note)")
                #expect(entries[0].typedCount == low + high && entries[0].visitCount == visits, "\(note)")
                #expect(entries[0].lastVisit == later && entries[0].title == title, "\(note)")
                let stored = Dictionary(uniqueKeysWithValues: entries.map { ($0.url, $0) })
                #expect(ImportedTypedHistory.merging(rows, into: stored, profile: nil).isEmpty, "\(note)")
            }
        }
    }

    /// Only the `limit` most-typed pages come over, most typed first.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/809"))
    func theCapDropsTheLeastTyped() {
        let extra = 8
        BugPropertyRun.draw(8092) { round, _ in
            let total = ImportedTypedHistory.limit + extra
            let rows = (0..<total).map { index in
                row("https://r\(round).s\(index).example/", typed: index + 1, visits: 1, title: "T\(index)")
            }
            let entries = ImportedTypedHistory.merging(rows, into: [:], profile: nil)
            let note = BugPropertyRun.note(round, "limit \(ImportedTypedHistory.limit)")
            #expect(entries.count == ImportedTypedHistory.limit, "\(note)")
            #expect(entries.first?.url == "https://r\(round).s\(total - 1).example/" && entries.first?.typedCount == total, "\(note)")
            #expect(!entries.contains { ($0.typedCount ?? 0) <= extra }, "\(note)")
            let counts = entries.compactMap(\.typedCount)
            #expect(counts == counts.sorted(by: >), "\(note)")
            let stored = Dictionary(uniqueKeysWithValues: entries.map { ($0.url, $0) })
            #expect(ImportedTypedHistory.merging(rows, into: stored, profile: nil).isEmpty, "\(note)")
        }
    }

    /// Chromium's clock is microseconds since 1601. A one-second step stays one second.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/809"))
    func chromiumTimeStaysMicrosecondsSince1601() {
        #expect(ImportedTypedHistory.chromiumDate(13_300_000_000_000_000) == Date(timeIntervalSince1970: 1_655_526_400))
        BugPropertyRun.draw(1601) { round, rng in
            let base = Int64.random(in: 0..<(1 << 50), using: &rng) / 1_000_000 * 1_000_000
            let step = Int64.random(in: 1...86_400, using: &rng) * 1_000_000
            let earlier = ImportedTypedHistory.chromiumDate(base)
            let later = ImportedTypedHistory.chromiumDate(base + step)
            #expect(later.timeIntervalSince(earlier) == Double(step) / 1_000_000,
                    "\(BugPropertyRun.note(round, "\(base) +\(step)"))")
        }
    }

    private func row(_ url: String, typed: Int, visits: Int = 1, title: String = "", at date: Date? = nil) -> ImportedTypedHistory.Row {
        ImportedTypedHistory.Row(url: url, title: title, typedCount: typed, visitCount: visits, lastVisit: date ?? day)
    }
}
