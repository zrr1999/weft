import Foundation
import Testing

/// One round of the shipped-bug properties (`*BugPropertyTests`).
///
/// `scripts/test.sh` runs `ciRounds` draws from a fixed seed. `WEFT_PROPERTY_ROUNDS` raises
/// that for an overnight run (`scripts/property.sh`). A failure names the seed and the draw;
/// `WEFT_PROPERTY_SEED` and `WEFT_PROPERTY_ROUND` repeat it. The importer fuzzer does not run
/// these checks: `scripts/fuzz.sh` only requires that a mutated fixture does not crash.
enum BugPropertyRun {
    static let ciRounds = 64

    static var seed: UInt64 {
        guard let raw = ProcessInfo.processInfo.environment["WEFT_PROPERTY_SEED"], let n = UInt64(raw) else {
            return 0xB065EED
        }
        return n
    }

    /// `body` sees draw `round` and a generator seeded from `seed`, `round` and `salt`.
    static func draw(_ salt: UInt64, _ body: (Int, inout SplitMix) throws -> Void) rethrows {
        if let raw = ProcessInfo.processInfo.environment["WEFT_PROPERTY_ROUND"], let round = Int(raw), round >= 0 {
            var rng = generator(round, salt: salt)
            try body(round, &rng)
            return
        }
        let asked = ProcessInfo.processInfo.environment["WEFT_PROPERTY_ROUNDS"].flatMap(Int.init)
        let total = (asked ?? ciRounds) > 0 ? (asked ?? ciRounds) : ciRounds
        for round in 0..<total {
            var rng = generator(round, salt: salt)
            try body(round, &rng)
        }
    }

    static func note(_ round: Int, _ detail: String) -> String {
        "seed \(seed) round \(round): \(detail)"
    }

    static func id(_ rng: inout SplitMix) -> UUID {
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255, using: &rng) }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    static func ascii(_ rng: inout SplitMix, count: Int) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<count).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &rng)] })
    }

    /// 24 hex characters, so a path segment is long enough to be a token and is not a word.
    static func token(_ rng: inout SplitMix) -> String {
        let hex = Array("0123456789abcdef")
        var chars = (0..<24).map { _ in hex[Int.random(in: 0..<hex.count, using: &rng)] }
        chars[0] = "a"
        chars[1] = "4"
        return String(chars)
    }

    private static func generator(_ round: Int, salt: UInt64) -> SplitMix {
        SplitMix(seed: seed &+ UInt64(round) &* 0x9E3779B97F4A7C15 &+ salt)
    }
}
