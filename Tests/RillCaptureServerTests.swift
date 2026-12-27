import Darwin
import Foundation

/// Exercise the real listener and framing without an app profile or Chromium.
/// Only the successful identity decision is injected. The default must refuse this harness.
@main
enum RillCaptureServerTests {
    enum Scenario: CaseIterable { case image, empty, denied, unsigned, wrongID, disconnected, silent }

    @MainActor static func main() async throws {
        let dir = URL(fileURLWithPath: "/tmp").appendingPathComponent("weft-picker-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("capture.sock")
        for scenario in Scenario.allCases {
            try runStartStop(url)
            try await exercise(scenario, url)
            precondition(!FileManager.default.fileExists(atPath: url.path))
        }
        print("Rill capture transport: identity, timeout, handoff, one reply and cancellation passed")
    }

    @MainActor static func runStartStop(_ url: URL) throws {
        let server = RillCaptureServer(socketURL: url, prepare: { _, _ in false }, begin: { _, _ in fatalError() }, cancel: { _ in fatalError() })
        try server.start()
        try server.start()
        server.stop()
    }

    @MainActor static func exercise(_ scenario: Scenario, _ url: URL) async throws {
        let id = UUID(), image = Data(repeating: 0x7b, count: 2 * 1024 * 1024)
        let fd = MCPConnection.socket()
        precondition(fd >= 0)
        defer { close(fd) }
        var prepared = false, cancelled = false
        var pending: RillCaptureServer.Reply?
        let prepare: RillCaptureServer.Prepare = { request, window in
            precondition(request == id && window == 42 && !prepared)
            prepared = true
            return scenario != .denied
        }
        let begin: RillCaptureServer.Begin = { request, reply in
            precondition(request == id && prepared)
            switch scenario {
            case .disconnected:
                pending = reply
                shutdown(fd, SHUT_WR)
            case .image: reply(image); reply(nil)
            case .empty: reply(nil)
            default: fatalError("unexpected begin")
            }
        }
        let cancel: RillCaptureServer.Cancel = { request in
            precondition(request == id && !cancelled)
            cancelled = true
        }
        let server = scenario == .unsigned
            ? RillCaptureServer(socketURL: url, prepare: prepare, begin: begin, cancel: cancel)
            : RillCaptureServer(socketURL: url, prepare: prepare, begin: begin, cancel: cancel,
                                handshakeTimeout: scenario == .silent ? .milliseconds(50) : .seconds(3),
                                authenticate: { !$0.isEmpty })
        try server.start()
        defer { server.stop() }
        try await Task.detached {
            var address = try MCPConnection.address(url.path)
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            precondition(connected == 0)
            var timeout = timeval(tv_sec: 10, tv_usec: 0)
            precondition(setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))) == 0)
            if scenario != .silent {
                let request = try CaptureHandshake(.prepare, id: id, windowID: 42).frame()
                _ = MCPConnection.write(request, to: fd)
            }
            switch scenario {
            case .silent, .unsigned, .denied: break
            default:
                let ready = try readHeader(fd)
                precondition(ready == CaptureHandshake(.ready, id: id))
                let proceed = try CaptureHandshake(.begin, id: scenario == .wrongID ? UUID() : id).frame()
                precondition(MCPConnection.write(proceed, to: fd))
                if scenario == .image {
                    let result = try readHeader(fd)
                    precondition(result == CaptureHandshake(.result, id: id, byteCount: image.count))
                    precondition(readBytes(fd, image.count) == image)
                } else if scenario == .empty {
                    let error = try readHeader(fd)
                    precondition(error == CaptureHandshake(.cancel, id: id))
                }
            }
            var last: UInt8 = 0
            let count = recv(fd, &last, 1, 0)
            precondition(count == 0 || (count < 0 && errno == ECONNRESET), "extra reply or timed out")
        }.value
        precondition(prepared == (scenario != .unsigned && scenario != .silent))
        precondition(cancelled == (scenario == .wrongID || scenario == .disconnected))
        if scenario == .disconnected {
            precondition(pending != nil)
            pending?(image) // a late image must not reopen the socket
        }
    }

    static func readBytes(_ fd: Int32, _ n: Int) -> Data {
        var bytes = Data(count: n)
        let count = bytes.withUnsafeMutableBytes { recv(fd, $0.baseAddress, n, MSG_WAITALL) }
        precondition(count == n)
        return bytes
    }

    static func readHeader(_ fd: Int32) throws -> CaptureHandshake {
        let count = readBytes(fd, 4).reduce(0) { $0 * 256 + Int($1) }
        precondition((1...1024).contains(count))
        return try JSONDecoder().decode(CaptureHandshake.self, from: readBytes(fd, count))
    }
}
