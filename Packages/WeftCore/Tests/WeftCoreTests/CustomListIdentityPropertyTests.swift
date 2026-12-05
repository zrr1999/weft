import WeftCore
import Foundation
import Testing

struct CustomListIdentityPropertyTests {
    @Test(.bug("https://github.com/kageroumado/refrax-browser/commit/deb81302bdc58b4f8a66019ed618d0229e04c70f"), arguments: 0..<32)
    func removingAPrefixListKeepsSiblingCachesAndEngineEntries(seed: Int) {
        var random = SplitMix(seed: UInt64(seed))
        let base = "https://lists.example/set-\(seed)"
        let addresses = ["", "-regional", "-regional-extra", "/hosts", "?v=2"].map { base + $0 }
        var active = addresses.shuffled(using: &random)
        let dates = Dictionary(uniqueKeysWithValues: addresses.enumerated().map { ($0.element, Date(timeIntervalSince1970: Double($0.offset + 1))) })
        var files = Set(active.map(CustomBlocklist.cacheFileName(for:)))
        for deleted in addresses.shuffled(using: &random) {
            var kept = active.filter { $0 != deleted }
            kept.shuffle(using: &random)
            let change = CustomBlocklist.changes(from: active, to: kept)
            #expect(change.removed == [deleted] && change.added.isEmpty)
            for removed in change.removed { files.remove(CustomBlocklist.cacheFileName(for: removed)) }
            #expect(files == Set(kept.map(CustomBlocklist.cacheFileName(for:))) && files.count == kept.count)
            let entries = kept.map { "\($0) \(dates[$0]!.timeIntervalSince1970)" }
            #expect(CustomBlocklist.engineKey(kept, fetched: dates) == entries)
            active = kept
        }
    }
}
