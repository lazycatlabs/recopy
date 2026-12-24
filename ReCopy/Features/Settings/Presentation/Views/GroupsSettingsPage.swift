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
            ForEach($session.settings.groups) { $group in
                let count = session.items.count { $0.groupID == group.id }
                SettingsRow(L(.groupEntries(count)), symbol: "folder",
                            subtitle: session.hasDuplicateName(group) ? L(.groupNameTaken) : nil) {
                    TextField(L(.groupNewName), text: $group.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: Metrics.Settings.groupNameWidth)
                        .focused($editedGroup, equals: group.id)
                        .task {
                            let id = group.id
                            guard id == addedGroup else { return }
                            // Until the new field is in the window, the first field would take the keyboard instead.
                            // Cancelled if the group is deleted meanwhile.
                            guard (try? await Task.sleep(for: Metrics.Settings.newFieldFocusDelay)) != nil else { return }
                            editedGroup = id
                        }
                        .accessibilityIdentifier("settings.groupName")
                    Button(L(.actionDelete), systemImage: "trash") { session.deleteGroup(group) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}
