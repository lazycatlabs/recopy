import AppKit
import SwiftUI

/// A text field that tells a paste from typing, which SwiftUI's doesn't. While it's enabled and empty, it takes the
/// keyboard whenever its window gets it, so a paste lands in it once the clipboard window closes.
struct PasteField: NSViewRepresentable {
    let placeholder: String
    let isEnabled: Bool
    let onPaste: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = PasteTextField()
        field.placeholderString = placeholder
        field.setAccessibilityIdentifier("tutorial.field")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        field.isEnabled = isEnabled
        field.font = .systemFont(ofSize: NSFont.systemFontSize * TextScale.shared.factor)
        (field.cell as? PasteFieldCell)?.editor.onPaste = onPaste
    }
}

private final class PasteTextField: NSTextField {
    override static var cellClass: AnyClass? {
        get { PasteFieldCell.self }
        set {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBezeled = true
        bezelStyle = .roundedBezel
        isEditable = true
        NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey),
                                               name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func windowBecameKey(_ note: Notification) {
        guard let window, note.object as? NSWindow === window, isEnabled, stringValue.isEmpty else { return }
        window.makeFirstResponder(self)
    }
}

private final class PasteFieldCell: NSTextFieldCell {
    let editor: PasteEditor = {
        let editor = PasteEditor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}

private final class PasteEditor: NSTextView {
    var onPaste: () -> Void = {}

    /// Every paste goes through here; typing doesn't.
    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let pasted = super.readSelection(from: pasteboard, type: type)
        if pasted { onPaste() }
        return pasted
    }
}
