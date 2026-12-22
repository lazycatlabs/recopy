import AppKit
import Foundation
import Testing
@testable import ReCopy

@MainActor
struct HiddenEntryTests {
    private func makeSession() -> (ClipboardSession, NSPasteboard, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let board = NSPasteboard(name: .init(UUID().uuidString))
        return (ClipboardSession(root: root, pasteboard: SystemPasteboard(pasteboard: board)), board, root)
    }

    @Test func hiddenEntriesAreMaskedButStillCopy() throws {
        let (session, board, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        session.handle(Capture(content: .text("hunter2")))
        session.toggleHidden(try #require(session.items.first))
        session.setNote("router login", for: try #require(session.items.first))

        let hidden = try #require(session.items.first)
        #expect(!hidden.title.contains("hunter2"))
        #expect(!session.toastTitle(hidden).contains("hunter2"))
        #expect(ClipUseCases.filter(session.items, type: nil, query: "hunter").isEmpty)
        #expect(ClipUseCases.filter(session.items, type: nil, query: "router").count == 1)
        #expect(FileClipRepository(root: root).loadAll().first?.isHidden == true)

        session.copy(hidden)
        #expect(board.string(forType: .string) == "hunter2")

        // Copied again in another app: still hidden.
        session.handle(Capture(content: .text("hunter2")))
        #expect(session.items.count == 1)
        #expect(session.items.first?.isHidden == true)

        session.toggleHidden(try #require(session.items.first))
        #expect(session.items.first?.title == "hunter2")
    }

    @Test func whatIsMadeFromAHiddenEntryIsHiddenToo() throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        session.handle(Capture(content: .text("secret")))
        session.toggleHidden(try #require(session.items.first))
        let made = session.writeFormatted("SECRET", monospaced: false, for: session.items, pasting: false)
        #expect(made?.isHidden == true)
    }

    @Test func extractingFromAnImageWithoutTextSaysSo() async throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        var toasts: [String] = []
        session.onToast = { toasts.append($0) }
        session.settings.showToasts = false
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let png = try #require(image.pngRepresentation)
        let item = try #require(session.addImage(png, width: 64, height: 64))
        #expect(await session.extractText(from: item) == nil)
        #expect(session.items.count == 1)
        #expect(toasts == [L(.pasteSpecialNoText)])
    }

    @Test func movingToAGroupSaysSoOnce() throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        var toasts: [String] = []
        session.handle(Capture(content: .text("a")))
        session.onToast = { toasts.append($0) }
        let work = session.addGroup(named: "Work")
        session.moveToGroup(work, try #require(session.items.first))
        session.moveToGroup(work, try #require(session.items.first))
        session.moveToGroup(nil, try #require(session.items.first))
        #expect(toasts == [L(.toastAddedToGroup("Work")), L(.toastRemovedFromGroup("Work"))])

        #expect(!session.hasDuplicateName(work))
        session.settings.groups.append(ClipGroup(name: " work "))
        #expect(session.hasDuplicateName(work))
    }
}
