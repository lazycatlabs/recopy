import Foundation

// Extract Text.
extension ClipboardPanelController {
    /// Shows the text in the image in place of the image, to pick what to copy from.
    func extractText(_ item: ClipItem, session: ClipboardSession) {
        model.click(item.id, in: session)
        model.showToast(L(.pasteSpecialRecognizing))
        Task {
            guard let text = await session.recognizeText(in: item) else { return }
            // Otherwise the user has moved on, or hidden the image meanwhile.
            guard isVisible, model.selected(in: session)?.id == item.id, item.isHidden == session.isHidden(item) else { return }
            model.clearToast()
            model.extracted = ExtractedText(item: item, text: text)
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
