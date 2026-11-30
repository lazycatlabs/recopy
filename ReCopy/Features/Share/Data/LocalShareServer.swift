import Darwin
import Foundation
import Network
import Observation
import os

/// Serves one entry to phones on the same network, at `http://<this Mac>:<port>/<token>/#<key>`, until stopped. Token
/// and key are random for every share, so the URL (shown as a QR code) is the only way in, and everything but the empty
/// page is encrypted.
@Observable
final class LocalShareServer {
    enum State: Equatable {
        case starting
        case ready(URL)
        case failed
    }

    let title: String
    private(set) var state = State.starting
    private let content: ShareContent
    private let cipher: ShareCipher
    /// Short, to keep the QR code easy to scan: the key is what protects the content.
    private let token = Data((0..<8).map { _ in UInt8.random(in: .min ... .max) }).base64URL
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [NWConnection] = []
    @ObservationIgnored private var isStopped = false

    init(content: ShareContent, title: String) {
        self.content = content
        self.title = title
        cipher = ShareCipher()
    }

    func start() {
        guard listener == nil, !isStopped else { return }
        guard let host = Self.localAddress(), let listener = try? NWListener(using: .tcp) else {
            state = .failed
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] update in
            MainActor.assumeIsolated { self?.listenerChanged(update, host: host) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.serve(connection) }
        }
        listener.start(queue: .main)
    }

    /// For good: open connections are cut.
    func stop() {
        isStopped = true
        listener?.cancel()
        listener = nil
        connections.forEach { $0.cancel() }
        connections = []
    }

    private func listenerChanged(_ update: NWListener.State, host: String) {
        switch update {
        case .ready:
            guard let port = listener?.port?.rawValue else { return }
            state = URL(string: "http://\(host):\(port)/\(token)/#\(cipher.fragment)").map(State.ready) ?? .failed
        case .failed(let error):
            Log.clipboard.error("Share server failed: \(error.localizedDescription, privacy: .public)")
            state = .failed
            stop()
        default:
            break
        }
    }

    private func serve(_ connection: NWConnection) {
        guard !isStopped else { return connection.cancel() }
        // Over the limit the oldest one goes, so connections left open can't keep a phone out.
        if connections.count >= Metrics.Share.maxConnections { close(connections[0]) }
        connections.append(connection)
        connection.start(queue: .main)
        read(connection, into: RequestBuffer())
    }

    private func close(_ connection: NWConnection) {
        connection.cancel()
        connections.removeAll { $0 === connection }
    }

    /// Reads until the whole request is in, then answers and closes.
    private func read(_ connection: NWConnection, into buffer: RequestBuffer) {
        let chunk = Metrics.Share.chunkBytes
        connection.receive(minimumIncompleteLength: 1, maximumLength: chunk) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.isStopped else { return connection.cancel() }
                if let data { buffer.data.append(data) }
                switch ShareRequest(buffer.data, maxHead: Metrics.Share.maxRequestBytes,
                                    maxBody: 0) {
                case .incomplete:
                    guard !isComplete, error == nil else { return self.close(connection) }
                    self.read(connection, into: buffer)
                case .tooLarge:
                    self.reply(Self.status("413 Content Too Large"), on: connection)
                case let .complete(head, _):
                    buffer.data = Data()
                    let route = ShareRoute(request: head, token: self.token, fileCount: self.content.files.count)
                    Task { self.reply(await self.respond(to: route), on: connection) }
                }
            }
        }
    }

    private func reply(_ response: (head: Data, body: Data?), on connection: NWConnection) {
        connection.send(content: response.head, completion: .idempotent)
        connection.send(content: response.body, completion: .contentProcessed { [weak self] _ in
            MainActor.assumeIsolated { self?.close(connection) ?? connection.cancel() }
        })
    }

    private func respond(to route: ShareRoute) async -> (head: Data, body: Data?) {
        switch route {
        case .page:
            return Self.ok(Data(ShareHTTP.page(icon: ShareHTTP.iconPNG).utf8), type: "text/html; charset=utf-8")
        case .meta:
            guard let sealed = try? cipher.seal(ShareHTTP.meta(content, title: title), context: route.context)
            else { return Self.status("500 Internal Server Error") }
            return Self.ok(sealed)
        case let .chunk(file, index):
            guard let sealed = await Self.chunk(index, of: content.files[file].url, cipher: cipher, context: route.context)
            else { return Self.status("404 Not Found") }
            return Self.ok(sealed)
        case .notFound:
            return Self.status("404 Not Found")
        }
    }

    /// One sealed piece of a file, read in the background.
    @concurrent private nonisolated static func chunk(_ index: Int, of url: URL, cipher: ShareCipher, context: String) async -> Data? {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(index) * UInt64(Metrics.Share.chunkBytes))
            guard let data = try handle.read(upToCount: Metrics.Share.chunkBytes), !data.isEmpty else { return nil }
            return try cipher.seal(data, context: context)
        } catch {
            return nil
        }
    }

    private static func ok(_ body: Data, type: String = "application/octet-stream") -> (head: Data, body: Data?) {
        (ShareHTTP.header(status: "200 OK", type: type, length: body.count), body)
    }

    private static func status(_ status: String) -> (head: Data, body: Data?) {
        (ShareHTTP.header(status: status, type: "text/plain", length: 0), nil)
    }

    /// This Mac's IPv4 address on Wi-Fi or Ethernet (en0 first), which a phone on the same network can reach.
    private static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard let addr = entry.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            found.append((name, host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }))
        }
        return (found.first { $0.name == "en0" } ?? found.first)?.address
    }
}

/// A request as it arrives. A class, so appending a piece doesn't copy what's already in.
private final class RequestBuffer {
    var data = Data()
}
