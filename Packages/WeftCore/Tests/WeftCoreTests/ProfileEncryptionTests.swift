import Testing
import WeftCore

struct ProfileEncryptionTests {
    private func plan(weft: Bool = false, legacy: Bool = false, pending: Bool = false, signed: Bool = true,
                      matches: Bool = true, free: Bool = true) -> ProfileEncryption {
        ProfileEncryption.plan(weft: weft, legacy: legacy, pending: pending, signed: signed,
                               matchingEngine: matches, profileIsFree: free)
    }

    @Test func aCompletedUpgradeWinsEvenIfCleanupWasInterrupted() {
        #expect(plan(weft: true, legacy: true, pending: true, free: false) == .keychain)
        #expect(plan(weft: true, signed: false) == .keychain)
        #expect(plan(weft: true, matches: false) == .unavailable)
    }

    @Test func createOnlyBeforeTheFirstCommit() {
        #expect(plan() == .migrate(fromLegacyItem: false, createIfMissing: true))
        #expect(plan(legacy: true) == .migrate(fromLegacyItem: true, createIfMissing: true))
        #expect(plan(legacy: true, pending: true) == .migrate(fromLegacyItem: true, createIfMissing: false))
        #expect(plan(pending: true) == .migrate(fromLegacyItem: false, createIfMissing: false))
        #expect(plan(legacy: true, free: false) == .unavailable)
        #expect(plan(matches: false) == .unavailable)
    }

    @Test func onlyDevelopmentProfilesWithoutMarkersUseTheMockKeychain() {
        #expect(plan(signed: false) == .development)
        #expect(plan(legacy: true, signed: false) == .unavailable)
        #expect(plan(pending: true, signed: false) == .unavailable)
    }
}
