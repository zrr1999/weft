import Foundation
import Testing
@testable import WeftCore

struct BrowserAddressPropertyTests {
    @Test(.bug("https://github.com/yetanotherbrowser/yab/issues/1014"), arguments: 0..<32)
    func differentLocalServersKeepTheirOwnHistoryRows(seed: Int) {
        var rng = SplitMix(seed: UInt64(seed))
        let ports = (0..<8).map { 1024 + 4096 * $0 + Int.random(in: 0..<4096, using: &rng) }
        let urls = ports.map { "http://localhost:\($0)/" }
        let ordered = urls.shuffled(using: &rng)
        let rows = ordered.enumerated().map { index, url in
            CommandBarDedupe.Row(keys: CommandBarDedupe.keys(id: "history-\(index)", url: url, title: "Local dev"),
                                 score: Double(index), isOpenTab: false)
        }
        let kept = CommandBarDedupe.kept(rows)
        #expect(kept.map { ordered[$0.index] } == Array(ordered.reversed()))
        for index in urls.indices {
            #expect(CommandBarDedupe.completionAddress(urls[index]) == "localhost:\(ports[index])")
        }
        let pages = ordered.enumerated().compactMap { index, url in TypedCompletion.Page(url: url, typedCount: index + 1) }
        for prefix in ["lo", "local", "localhost:"] {
            let best = TypedCompletion.lead(for: prefix, pages: pages.shuffled(using: &rng))
            #expect(best?.url == ordered.last)
            #expect(best?.completion == ordered.last.map(CommandBarDedupe.completionAddress))
        }
    }

    @Test(.bug("https://github.com/crest-browser/Crest/issues/1210"), arguments: 0..<24)
    func aKnownPageDoesNotSwallowANewFragment(seed: Int) throws {
        var rng = SplitMix(seed: UInt64(seed))
        let article = "https://en.wikipedia.org/wiki/Article_\(seed)"
        let sections = ["History", "Notes_2", "See_also", "R%C3%A9sum%C3%A9"].shuffled(using: &rng)
        let destinations = [article] + sections.map { article + "#" + $0 }
        let rows = destinations.enumerated().map { index, url in
            CommandBarDedupe.Row(keys: CommandBarDedupe.keys(id: "row-\(index)", url: url, title: "Article"),
                                 score: Double(index), isOpenTab: index == 0)
        }
        #expect(Set(CommandBarDedupe.kept(rows).map { destinations[$0.index] }) == Set(destinations))
        for destination in destinations.dropFirst() {
            let opened = try #require(TypedURL.navigation(typed: destination, rowURL: article, rowIsForTyped: false))
            #expect(opened == destination)
        }
    }

    @Test(.bug("https://github.com/crest-browser/Crest/issues/753"),
          arguments: ["%22", "%2F", "%23", "%26", "%25", "%E7%BA%AC"], ["{}", "[]", "{[]}"])
    func editingAPinPreservesEscapesBesideRawQueryPunctuation(escape: String, punctuation: String) throws {
        let address = "https://example.org/a?first=\(punctuation)&second=\(escape)#part"
        var destination = address
        for _ in 0..<4 {
            destination = try #require(TypedURL.pinnedDestination(destination))
            #expect(destination == address)
        }
    }
}
