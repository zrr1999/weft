import WeftCore
import Foundation
import Testing

/// Weft's data folder as Chromium sees it (#906).
struct DataFolderPathTests {
    @Test func onlyTheDailyProfileSharesTheLocalTimeline() {
        for id in ["com.zrr1999.weft", "com.zrr1999.weft.local"] {
            #expect(DataFolderPath.sharesLocalTimeline(bundleID: id, dataDirectory: nil))
            #expect(!DataFolderPath.sharesLocalTimeline(bundleID: id, dataDirectory: ""))
            #expect(!DataFolderPath.sharesLocalTimeline(bundleID: id, dataDirectory: "/tmp/preview"))
        }
        for id in [nil, "com.zrr1999.weft.dev", "com.zrr1999.weft.engine", "com.zrr1999.weft.preview"] {
            #expect(!DataFolderPath.sharesLocalTimeline(bundleID: id, dataDirectory: nil))
        }
    }

    @Test func existingCraProfilesAndSyncFoldersStaySeparate() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: parent) }
        let old = parent.appendingPathComponent("Cra", isDirectory: true)
        let new = parent.appendingPathComponent("Weft", isDirectory: true)
        #expect(DataFolderPath.directory(in: parent) == new)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try fm.createDirectory(at: parent.appendingPathComponent("CraDev"), withIntermediateDirectories: true)
        #expect(DataFolderPath.directory(in: parent) == new)
        #expect(SettingsSync.bundleFolder(in: old) == old.appendingPathComponent("Weft", isDirectory: true))
        #expect(SettingsSync.bundleFolder(in: parent) == new)
        #expect(!fm.fileExists(atPath: new.path))
        #expect(DataFolderPath.directory(in: parent, development: true).lastPathComponent == "WeftDev")
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        #expect(DataFolderPath.directory(in: parent) == new)
        #expect(SettingsSync.bundleFolder(in: new) == new)
    }

    @Test func linkedProfilesCannotSilentlyRejoinCra() throws {
        let fm = FileManager.default
        let support = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: support) }
        let source = support.appendingPathComponent("Cra/Chromium", isDirectory: true)
        let destination = DataFolderPath.directory(in: support)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        let moved = support.appendingPathComponent("Imported Profile", isDirectory: true)
        try fm.createDirectory(at: moved, withIntermediateDirectories: true)
        #expect(!DataFolderPath.sharesCraProfile(moved, in: support))
        #expect(DataFolderPath.sharesCraProfile(moved, in: support, importSource: moved))
        #expect(!DataFolderPath.sharesCraProfile(destination, in: support))
        try fm.createSymbolicLink(at: destination, withDestinationURL: source.deletingLastPathComponent())
        #expect(DataFolderPath.sharesCraProfile(destination, in: support))
        try fm.removeItem(at: destination)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: destination.appendingPathComponent("Chromium"), withDestinationURL: source)
        #expect(DataFolderPath.sharesCraProfile(destination, in: support))
    }

    @Test func twoChromiumLinksToTheSameExternalDiskAreStillShared() throws {
        let fm = FileManager.default
        let support = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: support) }
        let external = support.appendingPathComponent("SSD/Browser", isDirectory: true)
        try fm.createDirectory(at: external, withIntermediateDirectories: true)
        let weft = DataFolderPath.directory(in: support)
        for folder in [weft, support.appendingPathComponent("Cra")] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: folder.appendingPathComponent("Chromium"), withDestinationURL: external)
        }
        #expect(DataFolderPath.sharesCraProfile(weft, in: support))
    }

    /// The folder moved to another disk with a symbolic link left in its place: Chromium resolves its user data folder
    /// through the link and refuses a profile whose folder is named through it ("Cannot create profile at path"), so
    /// every page in a space on its own profile stayed black. Weft names its folders from the resolved path.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/906"))
    func aLinkedDataFolderIsNamedByWhereItIs() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("weft-906-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let real = root.appendingPathComponent("SSD/Weft", isDirectory: true)
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("Weft", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: real)

        let resolved = DataFolderPath.resolved(link)
        #expect(resolved.path == DataFolderPath.resolved(real).path)
        #expect(resolved.path.hasSuffix("/SSD/Weft"))
        #expect(resolved.appendingPathComponent("Chromium").path.hasSuffix("/SSD/Weft/Chromium"))
    }

    /// The way Chromium spells it (realpath): /tmp is /private/tmp, which Foundation's resolvingSymlinksInPath would
    /// turn back into /tmp. A folder that isn't there yet stays as given.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/906"))
    func resolvedAsChromiumResolvesIt() {
        #expect(DataFolderPath.resolved(URL(fileURLWithPath: "/tmp", isDirectory: true)).path == "/private/tmp")
        let missing = URL(fileURLWithPath: "/tmp/weft-906-not-there-\(UUID().uuidString)", isDirectory: true)
        #expect(DataFolderPath.resolved(missing) == missing)
    }
}
