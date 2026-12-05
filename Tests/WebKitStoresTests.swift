import Foundation
import WebKit

/// WebKitStores in a process where nothing has touched WebKit yet, which is Weft at launch.
@main
enum WebKitStoresTests {
    @MainActor
    static func main() {
        let data = FileManager.default.temporaryDirectory.appendingPathComponent("weft-webkit-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: data) }
        setenv("WEFT_DATA_DIR", data.path, 1)

        let profile = URL(fileURLWithPath: "/test/weft-profile", isDirectory: true)
        precondition(WebKitStores.identifier(forProfileKey: "Default", in: profile).uuidString == "380FB334-6526-87EC-8397-34D90827AE56",
                     "an existing profile must open the same persistent WebKit store after a rename")

        // ProfileCleanup runs before Chromium starts and drops a deleted profile's WebKit data.
        // WebKit's main run loop isn't set up until its first object, so its reply crashed Weft
        // at launch (three crash reports, 0.1.42 to 0.1.44, in WebsiteDataStore::removeDataStoreWithIdentifierImpl).
        var removed = false
        WebKitStores.removeProfile(folderName: "Profile 7") { removed = true }
        let deadline = Date().addingTimeInterval(10)
        while !removed, Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        guard removed else {
            print("FAIL: a deleted profile's WebKit data is removed before WebKit has started")
            exit(1)
        }
        print("WebKit stores: 2 checks passed")
    }
}
