import WeftCore
import Foundation
import Testing

struct UpdateChannelTests {
    @Test(arguments: [nil, "new", "stable", "beta", "Nightly"] as [String?])
    func onlyAnExplicitOptInEnablesNightly(stored: String?) {
        let channel = UpdateChannel(stored: stored)
        #expect(channel == .stable)
        #expect(channel.allowedChannels.isEmpty)
    }

    @Test func nightlyAlsoReceivesStableThroughSparklesDefaultChannel() {
        let channel = UpdateChannel(stored: "nightly")
        #expect(channel == .nightly)
        #expect(channel.allowedChannels == ["nightly"])
    }

    @Test func settingsFindsStableEvenWhenNightlyComesFirst() {
        let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
              <channel>
                <title>Weft</title>
                <item>
                  <title>Weft 0.1.46</title>
                  <sparkle:version>202611171200</sparkle:version>
                  <sparkle:shortVersionString>0.1.46</sparkle:shortVersionString>
                  <sparkle:channel>nightly</sparkle:channel>
                  <description><![CDATA[<h3>Notes</h3>]]></description>
                  <enclosure url="https://github.com/zrr1999/weft/releases/download/v0.1.46/weft.zip" type="application/octet-stream" sparkle:edSignature="x" length="1"/>
                </item>
                <item>
                  <title>Weft 0.1.43</title>
                  <sparkle:version>202611131845</sparkle:version>
                  <sparkle:shortVersionString>0.1.43</sparkle:shortVersionString>
                  <enclosure url="https://github.com/zrr1999/weft/releases/download/v0.1.43/weft.zip" type="application/octet-stream" sparkle:edSignature="y" length="2"/>
                </item>
              </channel>
            </rss>
            """
        let releases = AppcastRelease.stableReleases(Data(xml.utf8))
        #expect(releases.map(\.version) == ["0.1.43"])
        #expect(releases.map(\.build) == ["202611131845"])
        #expect(releases.first?.diskImageURL == "https://github.com/zrr1999/weft/releases/download/v0.1.43/weft.dmg")
    }

    @Test func aBrokenFeedHasNoReleases() {
        #expect(AppcastRelease.stableReleases(Data("<html>Not Found".utf8)).isEmpty)
        #expect(AppcastRelease.stableReleases(Data()).isEmpty)
    }

    /// Settings offers Stable's disk image only when Stable is older than the Mac's build.
    @Test func stableOlderThanTheMacIsADownload() {
        let stable = AppcastRelease(version: "0.1.43", build: "202611131845", archiveURL: "https://example.com/weft.zip")
        #expect(stable.isOlder(than: "202611161908"))
        #expect(!stable.isOlder(than: "202611131845"))
        #expect(!stable.isOlder(than: "202611011200"))
    }
}
