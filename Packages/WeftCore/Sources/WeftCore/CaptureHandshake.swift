import Foundation

/// One visible selection per local connection. A four-byte big-endian length, then
/// this JSON header. Only a result is followed by a body: exactly byteCount PNG bytes.
public struct CaptureHandshake: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case prepare, ready, begin, cancel, result }
    public static let headerLimit = 1024
    public static let pngLimit = 32 * 1024 * 1024

    public let version: Int
    public let capability: String
    public let kind: Kind
    public let id: UUID
    public let windowID: UInt32?
    public let byteCount: Int?

    public init(_ kind: Kind, id: UUID, windowID: UInt32? = nil, byteCount: Int? = nil) {
        version = 1
        capability = "pickVisible"
        self.kind = kind
        self.id = id
        self.windowID = windowID
        self.byteCount = byteCount
    }

    public func frame() throws -> Data {
        let header = try JSONEncoder().encode(self)
        var size = UInt32(header.count).bigEndian
        return withUnsafeBytes(of: &size) { Data($0) } + header
    }

    /// Waiting for a complete request is distinct from a bad request. Each
    /// transition needs an acknowledgement, so pipelined input is invalid.
    public static func request(_ frame: Data, prepared: UUID?) throws -> CaptureHandshake? {
        guard frame.count >= 4 else { return nil }
        let size = frame.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...headerLimit).contains(size), frame.count <= size + 4 else { throw CocoaError(.fileReadCorruptFile) }
        guard frame.count == size + 4 else { return nil }
        let message = try JSONDecoder().decode(Self.self, from: frame.dropFirst(4))
        if let prepared {
            guard message == Self(.begin, id: prepared) else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            guard let window = message.windowID, window > 0, message == Self(.prepare, id: message.id, windowID: window)
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        return message
    }
}
