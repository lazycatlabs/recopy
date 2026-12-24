import SwiftUI

struct GroupsSettingsPage: View {
    @Bindable var session: ClipboardSession

    @FocusState private var editedGroup: UUID?
    /// The group just added: its name is ready to be typed, which also shows where it went.
    @State private var addedGroup: UUID?

    var body: some View {
        SettingsGroup(L(.settingsGroups), footer: L(.settingsGroupsFooter)) {
            Button(L(.groupAdd), systemImage: "plus") { addedGroup = session.addGroup().id }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("settings.addGroup")
        } content: {
            if session.settings.groups.isEmpty {
                SettingsRow(L(.groupsEmpty), symbol: "folder.badge.questionmark") { EmptyView() }
            }
            ForEach($session.settings.groups) { $group in row($group) }
        }
    }

    private func row(_ group: Binding<ClipGroup>) -> some View {
        let id = group.wrappedValue.id
        let count = session.items.count { $0.groupID == id }
        return SettingsRow(L(.groupEntries(count)), symbol: "folder", subtitle: hint(for: group.wrappedValue)) {
            TextField(L(.groupNewName), text: group.name)
                .textFieldStyle(.roundedBorder)
                .frame(width: Metrics.Settings.groupNameWidth)
                .focused($editedGroup, equals: id)
                .onSubmit { confirm(group.wrappedValue) }
                .task {
                    guard id == addedGroup else { return }
                    #if DEBUG
                    E2EFixtures.onNewGroupFocusWait?(group.wrappedValue)
                    #endif
                    // Until the new field is in the window, the first field would take the keyboard instead.
                    // Cancelled if the group is deleted meanwhile.
                    guard (try? await Task.sleep(for: Metrics.Settings.newFieldFocusDelay)) != nil else { return }
                    editedGroup = id
                }
                .accessibilityIdentifier("settings.groupName")
                // After the identifier, which would otherwise replace the button's own.
                .overlay(alignment: .trailing) {
                    if editedGroup == id { confirmButton(group.wrappedValue) }
                }
            Button(L(.actionDelete), systemImage: "trash") { session.deleteGroup(group.wrappedValue) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }

    /// The ↩ key at the end of the name being typed, which can be clicked too.
    private func confirmButton(_ group: ClipGroup) -> some View {
        Button { confirm(group) } label: { KeyCap(text: "↩") }
            .buttonStyle(.plain)
            .padding(.trailing, Spacing.xs)
            .accessibilityLabel(group.id == addedGroup ? L(.groupAdd) : L(.groupSaveName))
            .accessibilityIdentifier("settings.groupConfirm")
    }

    private func hint(for group: ClipGroup) -> String? {
        if session.hasDuplicateName(group) { return L(.groupNameTaken) }
        guard group.id == editedGroup else { return nil }
        return group.id == addedGroup ? L(.groupAddHint) : L(.groupSaveHint)
    }

    /// ↩: the name is done. Names are saved as they're typed, so this ends the typing and says the group was added.
    private func confirm(_ group: ClipGroup) {
        guard !group.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if group.id == addedGroup {
            // Not saved: still being added, so ↩ tries again.
            guard session.confirmAdded(group) else { return }
            addedGroup = nil
        }
        editedGroup = nil
    }
}
