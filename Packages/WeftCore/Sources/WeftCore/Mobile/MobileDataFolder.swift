import Foundation

/// Only the iPhone app's private container can contain its own legacy folder.
/// The Mac Application Support directory belongs to many apps and must never be moved.
public enum MobileDataFolder {
    public static func prepare(in sandbox: URL) -> URL {
        let current = DataFolderPath.directory(in: sandbox)
        let previous = sandbox.appendingPathComponent("Cra", isDirectory: true)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: current.path),
              let old = try? previous.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              old.isDirectory == true, old.isSymbolicLink == false else { return current }
        do {
            try fm.moveItem(at: previous, to: current)
            return current
        } catch {
            // Keep showing the existing tabs if the rename has to wait for a later launch.
            return fm.fileExists(atPath: current.path) ? current : previous
        }
    }
}
