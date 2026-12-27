import Darwin
import Foundation
import Security

/// A separate, opt-in local socket. Only the profile lock and Unix socket
/// primitives are shared with MCP; no browser-control dispatch or approvals.
@MainActor
final class RillCaptureServer {
    typealias Reply = @MainActor (Data?) -> Void
    typealias Prepare = @MainActor (UUID, UInt32) -> Bool
    typealias Begin = @MainActor (UUID, @escaping Reply) -> Void
    typealias Cancel = @MainActor (UUID) -> Void

    private let socketURL: URL
    private let prepare: Prepare
    private let begin: Begin
    private let cancel: Cancel
    private let authenticate: @Sendable (Data) -> Bool
    private let handshakeTimeout: DispatchTimeInterval
    private var endpoint: MCPListener?
    private var listener: DispatchSourceRead?
    private var current: Session?

    private final class Session {
        let generation = UUID()
        let fd: Int32
        let token: Data
        var reader: DispatchSourceRead?
        var timer: DispatchWorkItem?
        var input = Data()
        var id: UUID?
        var picking = false
        var sending = false

        init(fd: Int32, token: Data) {
            self.fd = fd
            self.token = token
        }

        func finish() {
            timer?.cancel()
            shutdown(fd, SHUT_RDWR)
            if let reader { reader.cancel() } else { close(fd) }
        }
    }

    init(socketURL: URL, prepare: @escaping Prepare, begin: @escaping Begin, cancel: @escaping Cancel,
         handshakeTimeout: DispatchTimeInterval = .seconds(3),
         authenticate: @escaping @Sendable (Data) -> Bool = { RillCapturePeer.validate($0, identifier: "dev.zrr.Rill") }) {
        self.socketURL = socketURL
        self.prepare = prepare
        self.begin = begin
        self.cancel = cancel
        self.handshakeTimeout = handshakeTimeout
        self.authenticate = authenticate
    }

    func start() throws {
        guard listener == nil else { return }
        let endpoint = try MCPListener(path: socketURL.path)
        let fd = try endpoint.bind()
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.acceptClient(fd) }
        source.setCancelHandler { close(fd) }
        listener = source
        self.endpoint = endpoint
        source.resume()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        endpoint?.stop()
        endpoint = nil
        if let current { finish(current) }
    }

    deinit {
        listener?.cancel()
        current?.finish()
    }

    private func acceptClient(_ socket: Int32) {
        let fd = Darwin.accept(socket, nil, nil)
        guard fd >= 0 else { return }
        var one: Int32 = 1
        var uid: uid_t = 0, gid: gid_t = 0
        guard current == nil, fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one))) == 0,
              getpeereid(fd, &uid, &gid) == 0, uid == geteuid(), let token = RillCapturePeer.token(fd)
        else { close(fd); return }
        let client = Session(fd: fd, token: token)
        current = client
        expire(client, after: handshakeTimeout)
        let verify = authenticate, generation = client.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let trusted = verify(token)
            DispatchQueue.main.async { [weak self] in
                guard let self, let client = current, client.generation == generation else { return }
                guard trusted, RillCapturePeer.token(fd) == token else { return finish(client) }
                let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
                source.setEventHandler { [weak self, weak client] in
                    guard let self, let client, current === client else { return }
                    read(client)
                }
                source.setCancelHandler { close(fd) }
                client.reader = source
                source.resume()
            }
        }
    }

    private func read(_ client: Session) {
        var bytes = [UInt8](repeating: 0, count: CaptureHandshake.headerLimit + 4)
        let n = recv(client.fd, &bytes, bytes.count, MSG_DONTWAIT)
        if n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) { return }
        // During selection EOF or any input (including cancel) ends this one-shot session.
        guard n > 0, !client.picking, RillCapturePeer.token(client.fd) == client.token else { return finish(client) }
        client.input.append(contentsOf: bytes.prefix(n))
        do {
            guard let message = try CaptureHandshake.request(client.input, prepared: client.id) else { return }
            client.input.removeAll()
            if let window = message.windowID {
                guard prepare(message.id, window) else { return finish(client) }
                client.id = message.id
                let frame = try CaptureHandshake(.ready, id: message.id).frame()
                let sent = frame.withUnsafeBytes { send(client.fd, $0.baseAddress, $0.count, MSG_DONTWAIT) }
                if sent != frame.count { finish(client) }
            } else {
                client.picking = true
                expire(client, after: .seconds(120))
                begin(message.id) { [weak self, weak client] png in
                    guard let self, let client, current === client, !client.sending else { return }
                    reply(png, to: client, id: message.id)
                }
            }
        } catch { finish(client) }
    }

    private func reply(_ png: Data?, to client: Session, id: UUID) {
        client.sending = true
        let image = png.flatMap { (1...CaptureHandshake.pngLimit).contains($0.count) ? $0 : nil }
        let header = CaptureHandshake(image == nil ? .cancel : .result, id: id, byteCount: image?.count)
        guard RillCapturePeer.token(client.fd) == client.token, let frame = try? header.frame() else { return finish(client) }
        // A duplicate keeps the worker's descriptor alive even if stop() tears
        // down the read source. shutdown() interrupts both sides of the socket.
        let writer = fcntl(client.fd, F_DUPFD_CLOEXEC, 0)
        guard writer >= 0 else { return finish(client) }
        expire(client, after: .seconds(5))
        let generation = client.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if fcntl(writer, F_SETFL, 0) == 0, MCPConnection.write(frame, to: writer), let image {
                _ = MCPConnection.write(image, to: writer)
            }
            close(writer)
            DispatchQueue.main.async { [weak self] in
                if let self, let client = current, client.generation == generation { finish(client) }
            }
        }
    }

    private func expire(_ client: Session, after timeout: DispatchTimeInterval) {
        client.timer?.cancel()
        let timer = DispatchWorkItem { [weak self, weak client] in
            if let self, let client { finish(client) }
        }
        client.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
    }

    private func finish(_ client: Session) {
        guard current === client else { return }
        current = nil
        client.finish()
        if let id = client.id, !client.sending { cancel(id) }
    }
}

enum RillCapturePeer {
    static func token(_ fd: Int32) -> Data? {
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout.size(ofValue: token))
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0, length == MemoryLayout.size(ofValue: token) else { return nil }
        return withUnsafeBytes(of: token) { Data($0) }
    }

    /// Resolve the connected process by its kernel audit token, never a claimed PID or path.
    static func validate(_ token: Data, identifier: String) -> Bool {
        let flags = SecCSFlags(rawValue: 0)
        var own: SecCode?, peer: SecCode?, binary: SecStaticCode?, info: CFDictionary?
        var requirement: SecRequirement?
        guard SecCodeCopySelf(flags, &own) == errSecSuccess, let own,
              SecCodeCopyStaticCode(own, flags, &binary) == errSecSuccess, let binary,
              SecCodeCopySigningInformation(binary, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.utf8.count == 10, team.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }),
              SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit as String: token] as CFDictionary, flags, &peer) == errSecSuccess,
              let peer else { return false }
        let rule = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
        guard SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess, let requirement else { return false }
        return SecCodeCheckValidity(peer, flags, requirement) == errSecSuccess
    }
}
