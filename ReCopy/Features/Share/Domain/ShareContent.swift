import Foundation
import UniformTypeIdentifiers

/// A file a QR share serves, under the name the phone saves it as.
nonisolated struct SharedFile: Sendable, Equatable {
    var url: URL
    var name: String
}

/// Something a phone sent to ReCopy. A file is in a temporary place, for the receiver to move.
nonisolated enum ReceivedItem: Sendable, Equatable {
    case text(String)
    case file(name: String, url: URL)
}

/// What a QR share serves: an entry's text, or its files (an image entry is its PNG); or, the other way round, a page
/// where the phone sends text and files to ReCopy.
nonisolated enum ShareContent: Sendable, Equatable {
    case text(String, isLink: Bool)
    case files([SharedFile])
    case inbox

    var files: [SharedFile] {
        if case .files(let urls) = self { return urls }
        return []
    }
}

/// The few HTTP requests the share answers. Anything else, including a wrong token, is not found.
nonisolated enum ShareRoute: Equatable {
    case page
    /// What the share is, encrypted.
    case meta
    /// One piece of a file, encrypted.
    case chunk(file: Int, index: Int)
    /// When receiving: what's coming (index 0), then its pieces, encrypted.
    case upload(id: String, index: Int)
    case notFound

    /// Reads the request line ("GET /<token>/f/0/3 HTTP/1.1", "POST /<token>/up/<id>/1 HTTP/1.1").
    init(request: String, token: String, fileCount: Int, receives: Bool = false) {
        let parts = request.prefix { $0 != "\r" && $0 != "\n" }.split(separator: " ")
        let segments = parts.count < 2 ? [] : parts[1].split(separator: "/").map(String.init)
        guard segments.first == token else { self = .notFound; return }
        let index = segments.last.flatMap { UInt32($0) }.map(Int.init)
        switch (parts[0], segments.count) {
        case ("GET", 1): self = .page
        case ("GET", 2) where segments[1] == "meta": self = .meta
        case ("GET", 4) where segments[1] == "f":
            guard let file = Int(segments[2]), (0..<fileCount).contains(file), let index else { self = .notFound; return }
            self = .chunk(file: file, index: index)
        case ("POST", 4) where receives && segments[1] == "up":
            guard let index else { self = .notFound; return }
            self = .upload(id: segments[2], index: index)
        default: self = .notFound
        }
    }

    /// What its message is sealed with: the path after the token, as the page's script uses it.
    var context: String {
        switch self {
        case .page, .notFound: ""
        case .meta: "meta"
        case let .chunk(file, index): "f/\(file)/\(index)"
        case let .upload(id, index): "up/\(id)/\(index)"
        }
    }

    /// The last path component only, without leading dots or a colon (Finder's separator), so a name can't point
    /// outside the folder it's saved in or hide the file.
    static func safeName(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let trimmed = String(last.drop { $0 == "." }).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L(.receiveFileName) : trimmed
    }
}

/// How much of a request has arrived: its head (request line and headers) and body once Content-Length bytes are in.
nonisolated enum ShareRequest: Equatable {
    case incomplete
    case complete(head: String, body: Data)
    /// Headers longer than `maxHead`, or a body over `maxBody`: answered without reading the rest.
    case tooLarge

    init(_ data: Data, maxHead: Int, maxBody: Int) {
        guard let end = data.prefix(maxHead).range(of: Data("\r\n\r\n".utf8)) else {
            self = data.count >= maxHead ? .tooLarge : .incomplete
            return
        }
        let head = String(bytes: data[data.startIndex..<end.lowerBound], encoding: .utf8) ?? ""
        var length = 0
        for line in head.split(separator: "\r\n").dropFirst() {
            let field = line.split(separator: ":", maxSplits: 1)
            if field.count == 2, field[0].lowercased() == "content-length" {
                length = Int(field[1].trimmingCharacters(in: .whitespaces)) ?? -1
            }
        }
        guard length >= 0, length <= maxBody else { self = .tooLarge; return }
        let available = data.endIndex - end.upperBound
        guard available >= length else { self = .incomplete; return }
        self = .complete(head: head, body: Data(data[end.upperBound..<(end.upperBound + length)]))
    }
}

/// The HTTP responses and the page the phone opens.
nonisolated enum ShareHTTP {
    static func header(status: String, type: String, length: Int) -> Data {
        let lines = ["HTTP/1.1 \(status)", "Content-Type: \(type)", "Content-Length: \(length)",
                     "Cache-Control: no-store", "Connection: close", "X-Content-Type-Options: nosniff",
                     "Referrer-Policy: no-referrer",
                     "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
                        + "img-src data: blob:; connect-src 'self'; base-uri 'none'; form-action 'none'"]
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    static func mimeType(of name: String) -> String {
        UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
