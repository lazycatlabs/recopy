import Foundation

// Extract Text.
extension ClipboardSession {
    /// Reads the text in an image entry, accurately even if the history already read it fast (Settings › History); what
    /// the history found is only the fallback.
    /// - Returns: nil if the image holds no text, which the user is told.
    func recognizeText(in item: ClipItem) async -> String? {
        var text = item.recognizedText
        if let url = imageURL(of: item),
           let data = await Task.detached(operation: { try? Data(contentsOf: url) }).value,
           let found = await TextRecognitionDataSource.recognize(data, accurate: true) {
            text = found
        }
        // A failure, not a confirmation: shown even with confirmation toasts turned off.
        if text == nil { onToast?(L(.pasteSpecialNoText)) }
        return text
    }
}
