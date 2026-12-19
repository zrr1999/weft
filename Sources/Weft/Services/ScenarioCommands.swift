import Foundation

/// Commands arrive in an append-only file. The smoke test can already be writing when the
/// file appears, before Dispatch registers the watch. Drain it on registration as well.
@MainActor
final class ScenarioCommands {
    private let changes: DispatchSourceFileSystemObject
    private var pending = Data()

    init?(path: String, ready: @escaping @MainActor () -> Void, receive: @escaping @MainActor (String) -> Void) {
        guard FileManager.default.createFile(atPath: path, contents: nil),
              let file = FileHandle(forReadingAtPath: path) else { return nil }
        changes = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file.fileDescriptor, eventMask: .write, queue: .main)
        let drain = { @MainActor [weak self] in
            guard let self, let bytes = try? file.readToEnd() else { return }
            pending.append(bytes)
            // Wait for a complete line, including when a write splits a UTF-8 character.
            guard let end = pending.lastIndex(of: 10) else { return }
            let lines = pending[...end].split(separator: 10)
            pending.removeSubrange(...end)
            for line in lines { receive(String(decoding: line, as: UTF8.self)) }
        }
        changes.setRegistrationHandler { MainActor.assumeIsolated { ready(); drain() } }
        changes.setEventHandler { MainActor.assumeIsolated { drain() } }
        changes.setCancelHandler { try? file.close() }
        changes.activate()
    }

    deinit { changes.cancel() }
}
