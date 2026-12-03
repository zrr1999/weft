import CryptoKit
import Foundation

/// Arc's exported collection is a website. Its index links to individual Easels and their shared
/// images, scripts and fonts. Keep that tree together and open it only when picked in the Library.
enum ArcEaselArchive {
    static let folderName = "Imported Arc Easels"

    struct Collection {
        let id: UUID
        let title: String
        let date: Date
        let index: URL
    }

    private static func collection(in folder: URL) -> Collection? {
        guard let id = UUID(uuidString: folder.lastPathComponent),
              let title = try? String(contentsOf: folder.appendingPathComponent("title.txt"), encoding: .utf8) else { return nil }
        let index = folder.appendingPathComponent("site/index.html")
        guard FileManager.default.fileExists(atPath: index.path) else { return nil }
        let date = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        return Collection(id: id, title: title, date: date, index: index)
    }

    static func collections(in root: URL) -> [Collection] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .compactMap(collection(in:))
    }

    static func store(_ zip: URL, in root: URL) throws -> Collection {
        guard zip.pathExtension.lowercased() == "zip" else { throw SafariExportError.unsupported }
        // The same archive reads as the same library entry on retry.
        let fm = FileManager.default
        let work = root.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
        let unpacked = work.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let snapshot = work.appendingPathComponent("source.zip")
        guard fm.createFile(atPath: snapshot.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let source = try FileHandle(forReadingFrom: zip)
        defer { try? source.close() }
        let copy = try FileHandle(forWritingTo: snapshot)
        var hasher = SHA256()
        while let bytes = try source.read(upToCount: 256 * 1024), !bytes.isEmpty {
            try copy.write(contentsOf: bytes)
            hasher.update(data: bytes)
        }
        try copy.close()
        let digest = Array(hasher.finalize().prefix(16))
        let id = digest.withUnsafeBytes { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) as UUID }
        let destination = root.appendingPathComponent(id.uuidString, isDirectory: true)
        if let existing = collection(in: destination) { return existing }

        // bsdtar rejects paths escaping the destination. Only ordinary files and directories
        // belong to an Arc export. Reject links and special files before extracting anything.
        func tar(_ arguments: [String]) throws -> Data {
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            task.arguments = arguments
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            try task.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { throw SafariExportError.invalid }
            return output
        }
        let listing = String(decoding: try tar(["-tvf", snapshot.path]), as: UTF8.self)
        guard !listing.isEmpty, listing.split(whereSeparator: \.isNewline).allSatisfy({ $0.first == "-" || $0.first == "d" }) else { throw SafariExportError.invalid }
        _ = try tar(["-xf", snapshot.path, "-C", unpacked.path, "--no-same-owner", "--no-same-permissions", "--no-xattrs", "--no-acls", "--no-mac-metadata"])
        let children = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        let candidates = [unpacked] + children.filter { $0.lastPathComponent != "__MACOSX" }
        guard let site = candidates.first(where: { folder in
            ["index.html", "EaselExportViewer.js", "EaselExportViewer.css"].allSatisfy {
                (try? folder.appendingPathComponent($0).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
        }) else { throw SafariExportError.missingFiles }
        let package = work.appendingPathComponent("package", isDirectory: true)
        try fm.createDirectory(at: package, withIntermediateDirectories: true)
        try fm.moveItem(at: site, to: package.appendingPathComponent("site"))
        try zip.deletingPathExtension().lastPathComponent.write(to: package.appendingPathComponent("title.txt"), atomically: true, encoding: .utf8)
        do { try fm.moveItem(at: package, to: destination) }
        catch { if let existing = collection(in: destination) { return existing }; throw error }
        guard let entry = collection(in: destination) else { throw SafariExportError.invalid }
        return entry
    }
}
