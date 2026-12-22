import Foundation

// Extract Text.
extension ClipboardSession {
    /// Reads the text in an image entry, puts it on the clipboard and keeps it as its own entry. Read accurately even if
    /// the history already read it fast (Settings › History); what the history found is only the fallback.
    /// - Returns: the text's entry; nil if the image holds no text, which the user is told.
    @discardableResult
    func extractText(from item: ClipItem) async -> ClipItem? {
        var text = item.recognizedText
        if let url = imageURL(of: item),
           let data = await Task.detached(operation: { try? Data(contentsOf: url) }).value,
           let found = await TextRecognitionDataSource.recognize(data, accurate: true) {
            text = found
        }
        guard let text else {
            // A failure, not a confirmation: shown even with confirmation toasts turned off.
            onToast?(L(.pasteSpecialNoText))
            return nil
        }
        return writeFormatted(text, monospaced: false, for: [item], pasting: false)
    }
}
