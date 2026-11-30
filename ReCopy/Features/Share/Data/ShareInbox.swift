import Foundation
import os

/// Puts together what a phone sends, piece by piece, in temporary files, so only one piece is in memory. An actor, so
/// decrypting and writing don't hold up the app.
actor ShareInbox {
    enum Result: Equatable {
        case rejected
        case stored
        case finished(ReceivedItem)
    }

    private struct Upload {
        var kind: String
        var name: String
        var size: Int
        var received = 0
        var next = 1
        var url: URL
        var handle: FileHandle
        var lastPiece = Date.now
    }

    /// What the first piece says is coming.
    private struct Start: Decodable {
        var kind: String
        var name: String
        var size: Int
    }

    private let cipher: ShareCipher
    private let folder = FileManager.default.temporaryDirectory.appending(path: "recopy-receive-\(UUID().uuidString)")
    private var uploads: [String: Upload] = [:]
    /// Every upload begun, so a recorded one can't be sent again.
    private var seen: Set<String> = []
    private var isClosed = false

    init(cipher: ShareCipher) { self.cipher = cipher }

    func take(_ sealed: Data, id: String, index: Int) -> Result {
        guard !isClosed, let data = try? cipher.open(sealed, context: ShareRoute.upload(id: id, index: index).context)
        else { return .rejected }
        do {
            return index == 0 ? try begin(data, id: id) : try append(data, id: id, index: index)
        } catch {
            Log.clipboard.error("Receiving failed: \(error.localizedDescription, privacy: .public)")
            discard(id)
            return .rejected
        }
    }

    /// Drops what's unfinished and takes nothing more. A finished file is its receiver's.
    func close() {
        isClosed = true
        for id in Array(uploads.keys) { discard(id) }
        try? FileManager.default.removeItem(at: folder)
    }

    private func begin(_ data: Data, id: String) throws -> Result {
        let start = try JSONDecoder().decode(Start.self, from: data)
        let limit = start.kind == "text" ? Metrics.Share.maxTextBytes : Metrics.Share.maxUploadBytes
        guard !seen.contains(id), ["text", "file"].contains(start.kind),
              start.size > 0, start.size <= limit else { return .rejected }
        // A page closed halfway never finishes its upload: the one quiet the longest makes room.
        if uploads.count >= Metrics.Share.maxUploads, let oldest = uploads.min(by: { $0.value.lastPiece < $1.value.lastPiece }) {
            discard(oldest.key)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: UUID().uuidString)
        try Data().write(to: url, options: .withoutOverwriting)
        seen.insert(id)
        uploads[id] = Upload(kind: start.kind, name: start.name, size: start.size, url: url,
                             handle: try FileHandle(forWritingTo: url))
        return .stored
    }

    private func append(_ data: Data, id: String, index: Int) throws -> Result {
        guard var upload = uploads[id], index == upload.next, !data.isEmpty, upload.received + data.count <= upload.size
        else { return .rejected }
        try upload.handle.write(contentsOf: data)
        upload.received += data.count
        upload.next += 1
        upload.lastPiece = .now
        uploads[id] = upload
        guard upload.received == upload.size else { return .stored }
        try upload.handle.close()
        uploads[id] = nil
        guard upload.kind == "text" else {
            // Out of the folder `close` removes.
            let url = FileManager.default.temporaryDirectory.appending(path: "recopy-received-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: upload.url, to: url)
            return .finished(.file(name: ShareRoute.safeName(upload.name), url: url))
        }
        defer { try? FileManager.default.removeItem(at: upload.url) }
        guard let text = String(bytes: try Data(contentsOf: upload.url), encoding: .utf8) else { return .rejected }
        return .finished(.text(text))
    }

    private func discard(_ id: String) {
        guard let upload = uploads.removeValue(forKey: id) else { return }
        try? upload.handle.close()
        try? FileManager.default.removeItem(at: upload.url)
    }
}
