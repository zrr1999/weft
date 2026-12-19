import Foundation
import Testing
import WeftCore

struct MobileDataFolderTests {
    @Test func upgradesOnlyTheOldDirectoryInsideWeftsOwnSandbox() throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: sandbox) }
        let current = sandbox.appendingPathComponent("Weft", isDirectory: true)
        let old = sandbox.appendingPathComponent("Cra", isDirectory: true)
        #expect(MobileDataFolder.prepare(in: sandbox) == current)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        let tabs = Data("saved tabs".utf8)
        try tabs.write(to: old.appendingPathComponent("tabs.json"))
        let after = MobileDataFolder.prepare(in: sandbox)
        #expect(after == current)
        #expect((try? Data(contentsOf: after.appendingPathComponent("tabs.json"))) == tabs)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        let other = Data("different tabs".utf8)
        try other.write(to: old.appendingPathComponent("tabs.json"))
        #expect(MobileDataFolder.prepare(in: sandbox) == current)
        #expect((try? Data(contentsOf: current.appendingPathComponent("tabs.json"))) == tabs)
        #expect((try? Data(contentsOf: old.appendingPathComponent("tabs.json"))) == other)
    }
}
