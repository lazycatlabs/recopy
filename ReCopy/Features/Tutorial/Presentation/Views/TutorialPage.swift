import SwiftUI

/// A hands-on tour of ReCopy: copy something, open the history, paste from it. Shown once after the first install, and
/// again from Settings › General.
struct TutorialPage: View {
    let session: ClipboardSession
    let model: TutorialModel
    let onFinish: () -> Void
    @State private var pasted = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Scrolls when large text doesn't fit, instead of stretching the window.
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(.tutorialTitle).font(.scaled(.largeTitle, weight: .bold))
                        Text(.tutorialSubtitle).font(.scaled(.body)).foregroundStyle(.secondary)
                    }
                    copyStep
                    openStep
                    pasteStep
                    if model.step == .done { TipsSection().transition(.opacity) }
                }
                .padding(Spacing.hero)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(model.step == .done ? .bottom : .top, for: .sizeChanges)
            Divider()
            footer.padding(.horizontal, Spacing.hero).padding(.vertical, Spacing.xxl)
        }
        .animation(.snappy, value: model.step)
        .onChange(of: ClipUseCases.latest(session.items)?.lastCopied ?? .distantPast) { old, new in
            // Earlier when the latest entry was deleted.
            if new > old { model.copied() }
        }
        .onChange(of: pasted) { old, new in model.fieldChanged(from: old, to: new) }
        // So the paste lands in the field once the clipboard window closes and this one has the keyboard again.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if model.step == .paste { fieldFocused = true }
        }
    }

    private var copyStep: some View {
        StepItem(step: .copy, current: model.step, title: L(.tutorialCopyTitle), message: L(.tutorialCopy)) {
            Text(.tutorialSample)
                .font(.scaled(.body, weight: .medium))
                .textSelection(.enabled)
                .padding(Spacing.lg)
                .card()
                .accessibilityIdentifier("tutorial.sample")
            if session.isPaused {
                Button(L(.tutorialResume)) { session.isPaused = false }.accessibilityIdentifier("tutorial.resume")
            }
        }
    }

    private var openStep: some View {
        StepItem(step: .open, current: model.step, title: L(.tutorialOpenTitle), message: L(.tutorialOpen)) {
            KeyCaps(keys: HotKeyStore.shared.binding.keys)
        }
    }

    private var pasteStep: some View {
        StepItem(step: .paste, current: model.step, title: L(.tutorialPasteTitle), message: pasteMessage) {
            TextField(L(.tutorialPasteField), text: $pasted)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .disabled(model.step < .paste)
                .accessibilityIdentifier("tutorial.field")
        }
    }

    /// ReCopy pastes by itself only with Accessibility access, which a new install doesn't have yet.
    private var pasteMessage: String {
        let key = HotKeyStore.shared[.paste].displayText
        guard session.settings.pastesDirectly, PasteSimulator.isAvailable else { return L(.tutorialPasteCopies(key)) }
        return PasteSimulator.isTrusted ? L(.tutorialPaste(key)) : L(.tutorialPasteAccess(key))
    }

    private var footer: some View {
        HStack {
            Spacer()
            if model.step == .done {
                Button(L(.actionDone), action: onFinish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("tutorial.finish")
            } else {
                Button(L(.onboardingSkip), action: onFinish)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("tutorial.skip")
            }
        }
        .controlSize(.large)
    }
}

/// One step: its number (a check mark once done), what to do, and something to do it with.
private struct StepItem<Practice: View>: View {
    let step: TutorialStep
    let current: TutorialStep
    let title: String
    let message: String
    @ViewBuilder let practice: Practice

    private var isDone: Bool { step < current }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xl) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle.fill")
                .font(.scaled(.title2))
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityLabel(isDone ? L(.actionDone) : "\(step.rawValue + 1)")
                .accessibilityIdentifier(isDone ? "tutorial.done.\(step.id)" : "tutorial.todo.\(step.id)")
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text(title).font(.scaled(.headline))
                Text(message).font(.scaled(.callout)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                practice
            }
        }
        .opacity(step > current ? Opacity.muted : 1)
    }
}

/// What to try next, once the steps are done.
private struct TipsSection: View {
    private let shortcuts: [Shortcut] = [.actions, .pasteSpecial, .receiveFromPhone]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(.tutorialDone).font(.scaled(.headline))
            ForEach(shortcuts) { shortcut in
                HStack {
                    Text(shortcut.title).font(.scaled(.callout))
                    Spacer()
                    KeyCaps(keys: HotKeyStore.shared[shortcut].keys)
                }
            }
        }
        .padding(Spacing.xxl)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorial.tips")
    }
}
