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

    private func redImage() -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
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

    /// Reading an image takes a while: what counts is whether the entry is hidden by the time the text is recorded.
    @Test func hidingTheSourceMeanwhileHidesWhatIsMadeFromIt() throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        session.handle(Capture(content: .text("secret")))
        let before = try #require(session.items.first)
        session.toggleHidden(before)
        #expect(!before.isHidden)
        #expect(session.writeFormatted("SECRET", monospaced: false, for: [before], pasting: false)?.isHidden == true)
    }

    /// Hidden and then deleted while the text is still being read.
    @Test func deletingAHiddenSourceKeepsWhatIsMadeFromItHidden() throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        session.handle(Capture(content: .text("secret")))
        session.handle(Capture(content: .text("plain")))
        let secret = try #require(session.items.first { $0.text == "secret" })
        let plain = try #require(session.items.first { $0.text == "plain" })
        session.toggleHidden(secret)
        session.delete(secret)
        session.delete(plain)
        #expect(session.writeFormatted("SECRET", monospaced: false, for: [secret], pasting: false)?.isHidden == true)
        #expect(session.writeFormatted("PLAIN", monospaced: false, for: [plain], pasting: false)?.isHidden == false)
    }

    @Test func revealingAnEntryClearsTheFiltersHidingIt() throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        session.handle(Capture(content: .text("a")))
        let id = try #require(session.items.first?.id)
        let model = ClipboardViewModel()
        model.query = "a"
        model.reveal(id, in: session)
        #expect(model.query == "a", "Already in the list")
        model.group = session.addGroup(named: "Work").id
        model.reveal(id, in: session)
        #expect(model.group == nil && model.query.isEmpty)
        #expect(model.selected(in: session)?.id == id)
    }

    /// Hide Content takes away a toast that may still show what the entry holds, in the window and over the screen.
    @Test func hidingAnEntryTakesAwayToasts() throws {
        let (_, board, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = AppContainer(vaults: TemporaryVault()) { SystemPasteboard(pasteboard: board) }
        container.open(root)
        let session = try #require(container.session)
        session.handle(Capture(content: .text("secret")))
        let item = try #require(session.items.first)
        let controller = ClipboardPanelController(container: container)
        controller.showToast("“secret” copied")
        ToastPresenter.shared.show("“secret” copied")
        #expect(controller.model.toast != nil && ToastPresenter.shared.isVisible)

        controller.perform(.hide, on: item)
        #expect(session.isHidden(item))
        #expect(controller.model.toast == nil)
        #expect(!ToastPresenter.shared.isVisible)
    }

    @Test func aFailedSaveIsNotConfirmed() throws {
        let board = NSPasteboard(name: .init(UUID().uuidString))
        let session = ClipboardSession(root: .temporaryDirectory, repository: FailingClipRepository(),
                                       pasteboard: SystemPasteboard(pasteboard: board))
        var toasts: [String] = []
        session.onToast = { toasts.append($0) }

        #expect(session.writeFormatted("text", monospaced: false, for: [], pasting: false) == nil)
        #expect(board.string(forType: .string) == "text")
        session.moveToGroup(ClipGroup(name: "Work"), FailingClipRepository.item)
        #expect(session.items.first?.groupID == nil)
        #expect(!session.confirmAdded(session.addGroup(named: "Work")))
        #expect(toasts.isEmpty)

        // The annotation isn't lost: it's still copied.
        let png = try #require(redImage().pngRepresentation)
        #expect(session.addImage(png, width: 64, height: 64) == nil)
        #expect(NSImage(pasteboard: board) != nil)
    }

    /// Hosted Macs can hang inside Vision's accurate text model.
    @Test(.disabled(if: ProcessInfo.processInfo.environment["RECOPY_SKIP_ENCODING"] != nil))
    func extractingFromAnImageWithoutTextSaysSo() async throws {
        let (session, _, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        var toasts: [String] = []
        session.onToast = { toasts.append($0) }
        session.settings.showToasts = false
        let png = try #require(redImage().pngRepresentation)
        let item = try #require(session.addImage(png, width: 64, height: 64))
        #expect(await session.recognizeText(in: item) == nil)
        #expect(session.items.count == 1)
        #expect(toasts == [L(.pasteSpecialNoText)])
    }

    /// The image's text on show: ⌘↩ copies the selected part, or everything, and hiding the image takes it away.
    @Test func copiesThePartOfAnImagesTextThatIsSelected() throws {
        let (_, board, root) = makeSession()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = AppContainer(vaults: TemporaryVault()) { SystemPasteboard(pasteboard: board) }
        container.open(root)
        let session = try #require(container.session)
        let png = try #require(redImage().pngRepresentation)
        let item = try #require(session.addImage(png, width: 64, height: 64))
        let controller = ClipboardPanelController(container: container)

        controller.model.extracted = ExtractedText(item: item, text: "one\ntwo")
        controller.perform(.copy, on: item)
        #expect(board.string(forType: .string) == "one\ntwo")
        controller.model.extracted?.selection = "two"
        controller.perform(.copy, on: item)
        #expect(board.string(forType: .string) == "two")
        #expect(session.items.contains { $0.text == "two" })

        controller.perform(.hide, on: item)
        #expect(controller.model.extracted == nil)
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

        #expect(session.confirmAdded(work))
        #expect(toasts.last == L(.toastGroupAdded("Work")))

        #expect(!session.hasDuplicateName(work))
        session.settings.groups.append(ClipGroup(name: " work "))
        #expect(session.hasDuplicateName(work))
    }
}

/// A vault that can be read but not written. The error is "cancelled by the user", which AppKit doesn't show as an alert.
private nonisolated struct FailingClipRepository: ClipRepository {
    static let item = ClipItem(kind: .text, hash: "a", firstCopied: .now, lastCopied: .now)

    func loadAll() -> [ClipItem] { [Self.item] }
    func save(_ item: ClipItem) throws { throw CocoaError(.userCancelled) }
    func delete(_ item: ClipItem) throws { throw CocoaError(.userCancelled) }
    func writeBlob(_ data: Data, name: String) throws -> String { name }
    func blobURL(_ path: String) -> URL { .temporaryDirectory.appending(path: path) }
    func loadSettings() -> AppSettings { AppSettings() }
    func saveSettings(_ settings: AppSettings) throws { throw CocoaError(.userCancelled) }
    func size(of items: [ClipItem]) -> Int64 { 0 }
    func totalSize() -> Int64 { 0 }
}

/// A vault folder that isn't remembered anywhere.
final class TemporaryVault: VaultRepository {
    func resolveVault() -> URL? { nil }
    func prepare(_ url: URL) throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    func forget() {}
}
