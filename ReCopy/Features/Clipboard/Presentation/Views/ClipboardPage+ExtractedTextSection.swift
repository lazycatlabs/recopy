import AppKit
import SwiftUI

/// Text read from an image entry, on show in place of the image.
struct ExtractedText {
    let item: ClipItem
    let text: String
    /// The part the user selected; empty for none.
    var selection = ""

    /// What copying and pasting use: the selected part, or everything.
    var chosen: String { selection.isEmpty ? text : selection }
}

extension ClipboardPage {
    /// The text found in an image, to select and copy from. Copying keeps the window open, so several parts can be
    /// copied one after another; each becomes its own entry.
    struct ExtractedTextSection: View {
        @Environment(ClipboardSession.self) private var session
        let model: ClipboardViewModel
        let extracted: ExtractedText

        var body: some View {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                SelectableText(text: extracted.text) { model.extracted?.selection = $0 } onCopy: { copy() }
                HStack {
                    Button(extracted.selection.isEmpty ? L(.extractedCopyAll) : L(.extractedCopySelection), action: copy)
                        .accessibilityIdentifier("panel.copyExtracted")
                    Button(L(.extractedShowImage)) { model.extracted = nil }
                        .accessibilityIdentifier("panel.showImage")
                }
                .controlSize(.small)
            }
        }

        private func copy() {
            guard let extracted = model.extracted else { return }
            session.writeFormatted(extracted.chosen, monospaced: false, for: [extracted.item], pasting: false)
        }
    }
}

/// Read-only text that reports its selection. ⌘C goes through `onCopy`, so ReCopy records the copy itself: a part of a
/// hidden image stays hidden.
private struct SelectableText: NSViewRepresentable {
    let text: String
    let onSelect: (String) -> Void
    let onCopy: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let view = CopyingTextView(usingTextLayoutManager: true)
        view.string = text
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.autoresizingMask = .width
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textColor = .labelColor
        view.font = .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize * TextScale.shared.factor,
                                          weight: .regular)
        view.delegate = context.coordinator
        view.setAccessibilityIdentifier("panel.extractedText")
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onSelect = onSelect
        guard let view = scroll.documentView as? CopyingTextView else { return }
        view.onCopy = onCopy
        if view.string != text { view.string = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onSelect: ((String) -> Void)?

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            onSelect?((view.string as NSString).substring(with: view.selectedRange()))
        }
    }
}

private final class CopyingTextView: NSTextView {
    var onCopy: (() -> Void)?

    override func copy(_ sender: Any?) { onCopy?() }

    /// ⌘C works without a selection too: it copies everything.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(copy(_:)) || super.validateUserInterfaceItem(item)
    }

    /// Takes the keyboard from the search field, so ⌘C and ⌘A work at once.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }
}
