import Foundation

/// Weft's data folder as Chromium names it. Chromium resolves its user data folder through symbolic links and creates a
/// profile only right inside the resolved one, so a data folder moved to another disk with a link left in its place
/// made every profile but Default fail ("Cannot create profile at path"), with black pages in their spaces (#906).
public enum DataFolderPath {
    /// Choosing a destination must never depend on whether another browser is installed.
    public static func directory(in parent: URL, development: Bool = false) -> URL {
        parent.appendingPathComponent(development ? "WeftDev" : "Weft", isDirectory: true)
    }

    public static func sharesLocalTimeline(bundleID: String?, dataDirectory: String?) -> Bool {
        dataDirectory == nil && (bundleID == "com.zrr1999.weft" || bundleID == "com.zrr1999.weft.local")
    }

    /// Either browser can move its whole folder or only its Chromium data to another disk.
    /// Resolve both roots before opening any files, even when the folder names differ.
    public static func sharesCraProfile(_ directory: URL, in support: URL, importSource: URL? = nil) -> Bool {
        func roots(_ folder: URL) -> [String] {
            [folder, folder.appendingPathComponent("Chromium")].map { resolved($0).path }
        }
        let paths = roots(directory)
        var sources = ["Cra", "CraDev"].map { support.appendingPathComponent($0, isDirectory: true) }
        if let importSource { sources.append(importSource) }
        return sources.flatMap(roots).contains { other in
            paths.contains { $0 == other || $0.hasPrefix(other + "/") }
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
