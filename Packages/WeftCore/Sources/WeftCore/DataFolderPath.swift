import Foundation

/// Weft's data folder as Chromium names it. Chromium resolves its user data folder through symbolic links and creates a
/// profile only right inside the resolved one, so a data folder moved to another disk with a link left in its place
/// made every profile but Default fail ("Cannot create profile at path"), with black pages in their spaces (#906).
public enum DataFolderPath {
    /// Choosing a destination must never depend on whether another browser is installed.
    public static func directory(in parent: URL, development: Bool = false) -> URL {
        parent.appendingPathComponent(development ? "WeftDev" : "Weft", isDirectory: true)
    }

    /// A symlink can still make two different folder names open the same databases.
    /// Check the roots only. Importing is the only time we look inside Cra's folder.
    public static func sharesCraProfile(_ directory: URL, in support: URL, importSource: URL? = nil) -> Bool {
        let paths = [directory, directory.appendingPathComponent("Chromium")].map { resolved($0).path }
        var roots = ["Cra", "CraDev"].map { support.appendingPathComponent($0, isDirectory: true) }
        if let importSource { roots.append(importSource) }
        return roots.contains { root in
            let other = resolved(root).path
            return paths.contains { $0 == other || $0.hasPrefix(other + "/") }
        }
    }

    /// `folder` with every symbolic link resolved, as realpath(3) gives it (/tmp is /private/tmp: Foundation's
    /// resolvingSymlinksInPath drops /private again); a folder that can't be resolved (not there yet) as given.
    public static func resolved(_ folder: URL) -> URL {
        guard let real = realpath(folder.path, nil) else { return folder }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }
}
