import AppKit
import CryptoKit
import Foundation
import JavaScriptCore
import Testing
@testable import ReCopy

struct ShareTests {
    @Test func onlyTheTokenOpensTheEntry() {
        func route(_ line: String) -> ShareRoute { ShareRoute(request: line + "\r\nHost: x\r\n\r\n", token: "abc", fileCount: 2) }
        #expect(route("GET /abc/ HTTP/1.1") == .page)
        #expect(route("GET /abc/meta HTTP/1.1") == .meta)
        #expect(route("GET /abc/f/1/7 HTTP/1.1") == .chunk(file: 1, index: 7))
        #expect(route("GET /abc/f/2/0 HTTP/1.1") == .notFound)
        #expect(route("GET /abc/f/0/-1 HTTP/1.1") == .notFound)
        #expect(route("GET /abc/f/0/99999999999999999 HTTP/1.1") == .notFound)
        #expect(route("GET /abd/ HTTP/1.1") == .notFound)
        #expect(route("GET / HTTP/1.1") == .notFound)
        #expect(route("POST /abc/up/x/0 HTTP/1.1") == .notFound, "Uploads only when receiving")
        #expect(ShareRoute(request: "POST /abc/up/x/0 HTTP/1.1", token: "abc", fileCount: 0, receives: true) == .upload(id: "x", index: 0))
    }

    @Test func sentNamesCantLeaveTheFolder() {
        #expect(ShareRoute.safeName("../../Library/evil.sh") == "evil.sh")
        #expect(ShareRoute.safeName("..hidden") == "hidden")
        #expect(ShareRoute.safeName("a:b.txt") == "a-b.txt")
        #expect(ShareRoute.safeName("/") == "-" && ShareRoute.safeName("") == "File")
    }

    /// The page's own cipher against CryptoKit, both ways, at the sizes where blocks begin and end.
    @Test func phoneAndMacEncryptTheSame() throws {
        let js = try #require(JSContext())
        js.evaluateScript("""
        var TextEncoder = function() {};
        TextEncoder.prototype.encode = t => Uint8Array.from([...t].map(c => c.charCodeAt(0)));
        \(ShareHTTP.cryptoScript)
        const hex = h => Uint8Array.from(h.match(/../g) || [], x => parseInt(x, 16));
        const str = b => [...b].map(x => x.toString(16).padStart(2, '0')).join('');
        var sealHex = (k, n, d, c) => str(seal(hex(k), hex(n), hex(d), c));
        var openHex = (k, d, c) => { try { return str(open(hex(k), hex(d), c)); } catch (e) { return 'refused'; } };
        """)
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        let sizes = [0, 1, 15, 16, 17, 63, 64, 65, 1_000, 5_000] + (0..<60).map { $0 * 3 }
        for size in sizes {
            // All ones is where carries go wrong.
            let data = size % 2 == 0
                ? Data((0..<size).map { _ in UInt8.random(in: 0...255) }) : Data(repeating: 255, count: size)
            let cipher = ShareCipher()
            let key = hex(cipher.key.withUnsafeBytes { Data($0) })
            let context = "f/0/\(size)"
            let sealed = try cipher.seal(data, context: context)
            #expect(js.objectForKeyedSubscript("openHex").call(withArguments: [key, hex(sealed), context]).toString() == hex(data))
            let nonce = hex(sealed.prefix(12))
            #expect(js.objectForKeyedSubscript("sealHex").call(withArguments: [key, nonce, hex(data), context]).toString() == hex(sealed))
            var changed = sealed
            changed[changed.count - 1 - Int.random(in: 0..<(changed.count - 12))] ^= 1
            #expect(js.objectForKeyedSubscript("openHex").call(withArguments: [key, hex(changed), context]).toString() == "refused")
            #expect(js.objectForKeyedSubscript("openHex").call(withArguments: [key, hex(sealed), "f/1/0"]).toString() == "refused")
        }
    }

    @MainActor @Test func everyoneGetsTheSamePage() {
        let page = ShareHTTP.page(icon: ShareHTTP.iconPNG)
        #expect(ShareHTTP.iconPNG != nil && page.contains("data:image/png;base64,"))
    }

    @Test func requestIsCompleteOnceItsBodyIsIn() {
        let line = "POST /abc/text HTTP/1.1\r\ncontent-length: 5", head = line + "\r\n\r\n"
        #expect(ShareRequest(Data((head + "hel").utf8), maxHead: 1_000, maxBody: 10) == .incomplete)
        #expect(ShareRequest(Data((head + "hello").utf8), maxHead: 1_000, maxBody: 10)
                == .complete(head: line, body: Data("hello".utf8)))
        #expect(ShareRequest(Data(head.utf8), maxHead: 1_000, maxBody: 4) == .tooLarge)
        #expect(ShareRequest(Data(repeating: 65, count: 100), maxHead: 100, maxBody: 0) == .tooLarge)
    }

    @Test func inboxTakesAnUploadOnceAndInOrder() async throws {
        let cipher = ShareCipher(), inbox = ShareInbox(cipher: cipher)
        func take(_ text: String, _ id: String, _ index: Int) async throws -> ShareInbox.Result {
            await inbox.take(try cipher.seal(Data(text.utf8), context: "up/\(id)/\(index)"), id: id, index: index)
        }
        func start(_ size: Int) -> String { #"{"kind":"text","name":"","size":\#(size)}"# }
        #expect(try await take("x", "a", 1) == .rejected, "Nothing was begun")
        #expect(try await take(start(6), "a", 0) == .stored)
        #expect(try await take("bar", "a", 2) == .rejected, "Out of order")
        #expect(try await take("foo", "a", 1) == .stored)
        #expect(try await take("foo", "a", 1) == .rejected, "The same piece again")
        #expect(try await take("bar", "a", 2) == .finished(.text("foobar")))
        #expect(try await take(start(6), "a", 0) == .rejected, "A finished upload can't be sent again")
        #expect(try await take(start(3), "b", 0) == .stored)
        #expect(try await take("more than 3", "b", 1) == .rejected)
        #expect(try await take(start(Metrics.Share.maxTextBytes + 1), "c", 0) == .rejected)
        let other = try ShareCipher().seal(Data(start(1).utf8), context: "up/d/0")
        #expect(await inbox.take(other, id: "d", index: 0) == .rejected, "Another key")
        for n in 0..<10 { #expect(try await take(start(1), "e\(n)", 0) == .stored, "Abandoned uploads make room") }
        await inbox.close()
        #expect(try await take("x", "e9", 1) == .rejected, "Nothing once it's closed")
    }

    /// Serves a file over the network, when this Mac has one (otherwise there's nothing to check), and never in the clear.
    @MainActor @Test func servesEncrypted() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        let content = Data((0..<2_500_000).map { UInt8($0 % 251) })
        try content.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = LocalShareServer(content: .files([SharedFile(url: file, name: "Secret.txt")]), title: "Secret title")
        guard let (url, cipher) = try await start(server) else { return }
        defer { server.stop() }
        let (page, _) = try await URLSession.shared.data(from: url)
        let html = try #require(String(bytes: page, encoding: .utf8))
        #expect(!html.contains("Secret") && !html.contains(cipher.fragment))
        let sealed = try await URLSession.shared.data(from: url.appending(path: "meta")).0
        #expect(sealed.range(of: Data("Secret".utf8)) == nil)
        let meta = try #require(String(bytes: try cipher.open(sealed, context: "meta"), encoding: .utf8))
        #expect(meta.contains("Secret title") && meta.contains("Secret.txt") && meta.contains("2500000"))
        var received = Data()
        for n in 0..<3 {
            received += try cipher.open(await URLSession.shared.data(from: url.appending(path: "f/0/\(n)")).0, context: "f/0/\(n)")
        }
        #expect(received == content)
        let (_, missing) = try await URLSession.shared.data(from: url.appending(path: "f/0/3"))
        #expect((missing as? HTTPURLResponse)?.statusCode == 404)
    }

    @MainActor @Test func receivesUntilItsStopped() async throws {
        let server = LocalShareServer(content: .inbox, title: "Inbox")
        var received: [String] = []
        server.onReceive = { item in
            if case .text(let text) = item { received.append(text) }
            if case let .file(name, url) = item { received.append("\(name) \((try? Data(contentsOf: url).count) ?? 0)") }
            return true
        }
        guard let (url, cipher) = try await start(server) else { return }
        func post(_ data: Data, _ path: String) async throws -> Int {
            var request = URLRequest(url: url.appending(path: path))
            request.httpMethod = "POST"
            request.httpBody = try cipher.seal(data, context: path)
            return try await (URLSession.shared.data(for: request).1 as? HTTPURLResponse)?.statusCode ?? 0
        }
        let chunk = Data(repeating: 7, count: Metrics.Share.chunkBytes)
        #expect(try await post(Data(#"{"kind":"file","name":"../n.bin","size":\#(2 * chunk.count)}"#.utf8), "up/a/0") == 200)
        #expect(try await post(chunk, "up/a/1") == 200)
        #expect(try await post(chunk, "up/a/2") == 200)
        #expect(received == ["n.bin \(2 * chunk.count)"] && server.receivedCount == 1)
        #expect(try await post(Data(#"{"kind":"text","name":"","size":2}"#.utf8), "up/b/0") == 200)
        server.stop()
        await #expect(throws: (any Error).self) { try await post(Data("hi".utf8), "up/b/1") }
        #expect(received.count == 1, "An upload under way isn't kept after Stop")
    }

    @MainActor private func start(_ server: LocalShareServer) async throws -> (URL, ShareCipher)? {
        server.start()
        for _ in 0..<50 where server.state == .starting { try await Task.sleep(for: .milliseconds(50)) }
        guard case .ready(let url) = server.state else { return nil }
        var fragment = try #require(url.fragment).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        fragment += "="
        let key = try #require(Data(base64Encoded: fragment))
        #expect(key.count == 32)
        var components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        components.fragment = nil
        return (try #require(components.url), ShareCipher(key: SymmetricKey(data: key)))
    }

    @MainActor @Test func sessionKeepsWhatThePhoneSent() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard(name: .init(UUID().uuidString))
        let session = ClipboardSession(root: root, pasteboard: SystemPasteboard(pasteboard: board))
        session.receivedFilesFolder = root
        // Reading text in the photo can hang hosted Macs, and every other test with it.
        session.settings.textRecognition = false
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: root.appending(path: "Report.pdf"))
        func sent(_ name: String, _ data: Data) throws -> ReceivedItem {
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try data.write(to: url)
            return .file(name: name, url: url)
        }

        #expect(await session.receive(.text("hello from phone")))
        #expect(board.string(forType: .string) == "hello from phone", "It's on the clipboard")
        let image = try #require(NSImage(size: NSSize(width: 8, height: 4), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }.tiffRepresentation)
        #expect(await session.receive(try sent("IMG_1.jpg", image)))
        #expect(await session.receive(try sent("Report.pdf", Data("new".utf8))))

        let kinds = session.items.map(\.kind)
        #expect(kinds.filter { $0 == .text }.count == 1 && kinds.contains(.image) && kinds.contains(.file))
        #expect(session.items.allSatisfy { $0.sourceName == "Phone" })
        let saved = try #require(session.items.first { $0.kind == .file }?.files?.first)
        #expect(saved.name == "Report 2.pdf" && saved.size == 3, "An existing file isn't overwritten")
        let url = URL(filePath: saved.path)
        #expect(try Data(contentsOf: url) == Data("new".utf8))
        #expect(try url.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil, "macOS checks it when opened")

        session.isPaused = true
        #expect(await session.receive(.text("while paused")))
        #expect(board.string(forType: .string) == "while paused" && session.items.count == 3, "Copied, but not recorded")
    }
}
