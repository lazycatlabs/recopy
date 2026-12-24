import Foundation

// Extract Text.
extension ClipboardPanelController {
    /// Shows the text in the image in place of the image, to pick what to copy from. A hidden entry's text isn't shown:
    /// all of it is copied, as a hidden entry.
    func extractText(_ item: ClipItem, session: ClipboardSession) {
        model.showsActions = false
        model.click(item.id, in: session)
        model.showToast(L(.pasteSpecialRecognizing))
        Task {
            guard let text = await session.recognizeText(in: item) else { return }
            if session.isHidden(item) {
                let entry = session.writeFormatted(text, monospaced: false, for: [item], pasting: false)
                if let entry { model.reveal(entry.id, in: session) }
            } else if isVisible, model.selected(in: session)?.id == item.id {
                // Otherwise the user has moved on.
                model.clearToast()
                model.extracted = ExtractedText(item: item, text: text)
            }
        }
    }

    /// Copies or pastes the text on show, or the part selected, and closes the window.
    func use(_ extracted: ExtractedText, pasting: Bool, session: ClipboardSession) {
        let pasting = pasting && session.settings.pastesDirectly
        let pastes = pasting && PasteSimulator.isTrusted
        session.writeFormatted(extracted.chosen, monospaced: false, for: [extracted.item], pasting: pastes)
        close(pasting: pasting, pastes: pastes)
    }
}
