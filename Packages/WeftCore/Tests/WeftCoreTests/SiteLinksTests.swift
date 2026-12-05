import Foundation
import Testing
import WeftCore

struct SiteLinksTests {
    @Test func helpAndPrivacyOpenWeftsOwnDocumentation() {
        #expect(URL(string: SiteLinks.help)?.fragment == "readme")
        #expect(SiteLinks.privacy == "https://github.com/zrr1999/weft/blob/main/docs/sharing.md")
        #expect(SiteLinks.protectedMedia == "https://github.com/zrr1999/weft/blob/main/docs/protected-media.md")
        #expect(SiteLinks.releaseNotes == "https://github.com/zrr1999/weft/releases")
    }
}
