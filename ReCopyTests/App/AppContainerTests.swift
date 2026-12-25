import AppKit
import Testing
@testable import ReCopy

@MainActor
struct AppContainerTests {
    private func copy(_ text: String, to board: NSPasteboard) {
        board.clearContents()
        board.setString(text, forType: .string)
    }

    /// Something (a window) may still hold the old session.
    @Test func changingVaultStopsRecordingIntoTheOldOne() throws {
        let roots = (0..<2).map { _ in FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
        defer { roots.forEach { try? FileManager.default.removeItem(at: $0) } }
        let board = NSPasteboard(name: .init(UUID().uuidString))
        let container = AppContainer(vaults: TemporaryVault()) { SystemPasteboard(pasteboard: board) }
        container.open(roots[0])
        let old = try #require(container.session)
        container.open(roots[1])
        let new = try #require(container.session)
        copy("after the change", to: board)
        old.pasteboard.checkNow()
        new.pasteboard.checkNow()
        #expect(old.items.isEmpty)
        #expect(new.items.count == 1)
    }

    /// Right away, so opening the history straight after a copy counts both; and also in the vault opened next.
    @Test func everyRecordedCopyIsReported() throws {
        let roots = (0..<2).map { _ in FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
        defer { roots.forEach { try? FileManager.default.removeItem(at: $0) } }
        let board = NSPasteboard(name: .init(UUID().uuidString))
        let container = AppContainer(vaults: TemporaryVault()) { SystemPasteboard(pasteboard: board) }
        var captures = 0
        container.onCapture = { captures += 1 }
        for (index, root) in roots.enumerated() {
            container.open(root)
            let session = try #require(container.session)
            for _ in 0..<2 {
                copy("same text", to: board)
                session.pasteboard.checkNow()
            }
            #expect(session.items.count == 1)
            #expect(captures == (index + 1) * 2)
        }
    }
}
