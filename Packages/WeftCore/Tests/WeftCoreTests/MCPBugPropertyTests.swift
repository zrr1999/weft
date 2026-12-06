import Foundation
import Testing
import WeftCore

/// MCP boundaries: a planted credential never comes back from a network URL, and a tab search
/// matches only when every word is in the title or the URL.
struct MCPBugPropertyTests {
    private let secretKeys = ["code", "token", "pass", "secret", "key", "sig", "auth", "session", "state", "nonce", "jwt", "otp", "ticket", "credential", "sid"]

    /// Userinfo, a fragment, a credential-like query value, a token-like path segment and a
    /// non-http payload are replaced. An ordinary path and query value are not.
    @Test func plantedSecretsNeverComeBackFromARedactedURL() {
        BugPropertyRun.draw(4) { round, rng in
            let secret = BugPropertyRun.token(&rng)
            let key = secretKeys[round % secretKeys.count]
            let wrapped = "x-\(key)"
            let cases = [
                "https://user:\(secret)@h.example/notes",
                "HTTPS://user:\(secret)@h.example/notes",
                "https://h.example/notes#\(secret)",
                "https://h.example/p?page=ok&\(key)=\(secret)",
                "https://h.example/p?page=left&\(wrapped)=\(secret)",
                "https://h.example/p?ToKeN=\(secret)",
                "https://h.example/p?a%20b=\(secret)",
                "https://h.example/reset/\(secret)/done",
                "https://h.example/a:b/done?page=ok",
                "https://h.example:8443/notes?page=ok",
                "data:text/plain,\(secret)",
                "weft://open?token=\(secret)",
                "blob:https://example.com/\(secret)",
                "place:sort=\(secret)",
                "not a url \(secret)",
            ]
            let expected = [
                "https://h.example/notes",
                "https://h.example/notes",
                "https://h.example/notes",
                "https://h.example/p?page=ok&\(key)=…",
                "https://h.example/p?page=left&\(wrapped)=…",
                "https://h.example/p?ToKeN=…",
                "https://h.example/p?…=…",
                "https://h.example/reset/…/done",
                "https://h.example/…/done?page=ok",
                "https://h.example:8443/notes?page=ok",
                "data:…",
                "weft:…",
                "blob:…",
                "place:…",
                "…",
            ]
            for (url, want) in zip(cases, expected) {
                let got = MCPRedaction.url(url)
                let note = BugPropertyRun.note(round, url)
                #expect(got == want, "\(note)")
                #expect(!got.contains(secret) && !MCPRedaction.url(got).contains(secret), "\(note)")
                #expect(got.count <= 500, "\(note)")
            }
            let plain = "https://h.example/notes?page=ok"
            #expect(MCPRedaction.url(plain) == plain && MCPRedaction.url(MCPRedaction.url(plain)) == plain,
                    "\(BugPropertyRun.note(round, plain))")
            let long = "https://h.example/" + String(repeating: "n", count: 600) + "?token=\(secret)"
            let capped = MCPRedaction.url(long)
            #expect(capped.count == 500 && !capped.contains(secret), "\(BugPropertyRun.note(round, "capped"))")
        }
    }

    /// Every query word has to occur in the title or the URL. Filters match the whole name,
    /// ignoring case, and a blank filter does not constrain.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/796"))
    func everyQueryWordIsInTheTitleOrTheURL() {
        BugPropertyRun.draw(796) { round, rng in
            let titleWord = "q" + BugPropertyRun.ascii(&rng, count: 5)
            let urlWord = "z" + BugPropertyRun.ascii(&rng, count: 5)
            let title = "Café \(titleWord)"
            let url = "https://example.com/\(urlWord)"
            let space = "Personal"
            let folder = "Research / Reading"
            let section = "pinned"
            let words = ["cafe", titleWord, urlWord].shuffled(using: &rng)
            let query = words.joined(separator: "  ")
            let note = BugPropertyRun.note(round, query)
            #expect(MCPTabSearch.matches(query: query, title: title, url: url, space: space, folder: folder, section: section), "\(note)")
            #expect(MCPTabSearch.matches(query: query.uppercased(), title: title, url: url, space: space, folder: folder, section: section,
                                         spaceFilter: " personal ", folderFilter: "research / reading", sectionFilter: "PINNED"), "\(note)")
            #expect(MCPTabSearch.matches(query: "e\(titleWord)", title: "ｅ\(titleWord)", url: url, space: nil, folder: nil, section: nil), "\(note)")
            #expect(!MCPTabSearch.matches(query: "\(query) missing\(titleWord)", title: title, url: url, space: space, folder: folder, section: section), "\(note)")
            #expect(!MCPTabSearch.matches(query: " \n\t ", title: title, url: url, space: space, folder: folder, section: section), "\(note)")
            #expect(!MCPTabSearch.matches(query: "personal", title: title, url: url, space: space, folder: folder, section: section), "\(note)")
            #expect(!MCPTabSearch.matches(query: titleWord, title: title, url: url, space: space, folder: folder, section: section, folderFilter: "Reading"), "\(note)")
            #expect(!MCPTabSearch.matches(query: titleWord, title: title, url: url, space: space, folder: nil, section: section, folderFilter: "Reading"), "\(note)")
            #expect(!MCPTabSearch.matches(query: titleWord, title: title, url: url, space: space, folder: folder, section: section, sectionFilter: "pin"), "\(note)")
        }
    }
}
