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
        #expect(route("POST /abc/up/x/0 HTTP/1.1") == .notFound)
    }

    /// The page's own cipher against CryptoKit, at the sizes where blocks begin and end.
    @Test func phoneReadsWhatTheMacEncrypts() throws {
        let js = try #require(JSContext())
        js.evaluateScript("""
        var TextEncoder = function() {};
        TextEncoder.prototype.encode = t => Uint8Array.from([...t].map(c => c.charCodeAt(0)));
        \(ShareHTTP.cryptoScript)
        const hex = h => Uint8Array.from(h.match(/../g) || [], x => parseInt(x, 16));
        const str = b => [...b].map(x => x.toString(16).padStart(2, '0')).join('');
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
}
