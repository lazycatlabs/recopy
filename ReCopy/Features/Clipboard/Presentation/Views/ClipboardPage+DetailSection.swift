import SwiftUI

extension ClipboardPage {
    /// The selected entry: its note, its content, and its information (type, source, counts, dates).
    struct DetailSection: View {
        @Environment(ClipboardSession.self) private var session
        let model: ClipboardViewModel
        var noteFocused: FocusState<Bool>.Binding
        /// ↩ in the note: back to the search field.
        let onSubmitNote: () -> Void
        /// A hidden entry shown for now, until another one is selected or the window closes.
        @State private var revealedID: UUID?

        var body: some View {
            if let item = model.selected(in: session) {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    TextField(L(.notePlaceholder), text: noteBinding(for: item), axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.scaled(.body))
                        .lineLimit(1...Metrics.Detail.noteLines)
                        .focused(noteFocused)
                        .onSubmit(onSubmitNote)
                        .accessibilityLabel(L(.infoNote))
                        .accessibilityIdentifier("panel.note")
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        Group {
                            if masks(item) {
                                hiddenPreview(item)
                            } else if let extracted = model.extracted, extracted.item.id == item.id {
                                ExtractedTextSection(model: model, extracted: extracted)
                            } else {
                                PreviewSection(item: item)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .frame(height: Metrics.Detail.previewHeight, alignment: .topLeading)
                        ScrollView {
                            InfoSection(item: item, masksContent: masks(item))
                        }
                        .scrollIndicators(.automatic)
                    }
                }
                .padding(Spacing.xxl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: item.id) {
                    revealedID = nil
                    model.extracted = nil
                }
                .onChange(of: item.isHidden) { revealedID = nil }
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }

        private func masks(_ item: ClipItem) -> Bool { item.isHidden && revealedID != item.id }

        private func hiddenPreview(_ item: ClipItem) -> some View {
            ContentUnavailableView {
                Label(L(.hiddenTitle), systemImage: "eye.slash")
            } description: {
                Text(.hiddenMessage)
            } actions: {
                Button(L(.hiddenReveal)) { revealedID = item.id }.accessibilityIdentifier("panel.reveal")
            }
        }

        private func noteBinding(for item: ClipItem) -> Binding<String> {
            Binding { item.note ?? "" } set: { session.setNote($0, for: item) }
        }
    }
}
