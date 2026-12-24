import AppKit
import Carbon.HIToolbox
import SwiftUI

/// ReCopy lives in the menu bar: a global shortcut (⇧⌘V unless changed in Settings) opens the floating clipboard window,
/// others open Paste Special for the latest copy (⌃⌘V), receive from a phone (⌥⌃⌘R) or share the latest copy (⌥⌃⌘S).
/// ⌥↩ in the window opens Paste Special for the selected entry.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    let container: AppContainer = {
        #if DEBUG
        if E2EMode.isActive { return E2EFixtures.makeContainer() }
        #endif
        return AppContainer()
    }()
    private(set) lazy var panel = ClipboardPanelController(container: container)
    private var hotKeys: [GlobalHotKey] = []
    private var pasteWatcher: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.showSettings = { [weak self] in self?.showSettings() }
        ToastPresenter.shared.followsPointer = { [weak self] in self?.container.session?.settings.toastAtPointer == true }
        container.onToast = { [weak self] message in
            // Next turn of the run loop: pasting hides the window first, so the toast goes on screen instead.
            DispatchQueue.main.async {
                guard let self else { return }
                if self.panel.isVisible { self.panel.showToast(message) } else { ToastPresenter.shared.show(message) }
            }
        }
        #if DEBUG
        if E2EMode.isActive { return E2EFixtures.start(self) }
        #endif
        registerHotKeys()
        pasteWatcher = PasteSimulator.watchPastes { [weak self] in self?.container.session?.userPasted() ?? UsageStats.pastes.record() }
        HotKeyStore.shared.onChange = { [weak self] in self?.registerHotKeys() }
        if container.session == nil { showWelcome() }
        if ProcessInfo.processInfo.arguments.contains(AppUpdater.updatedArgument) {
            ToastPresenter.shared.show(L(.updateDone(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")))
        }
    }

    private func registerHotKeys() {
        hotKeys.forEach { $0.unregister() }
        hotKeys = [
            register(.openHistory) { [weak self] in
                guard let self else { return }
                // Before a vault is chosen, the introduction's "try the shortcut" page takes the press.
                if container.session == nil, MacWindows.isVisible(id: "welcome") {
                    NotificationCenter.default.post(name: Onboarding.shortcutPressed, object: nil)
                } else {
                    panel.toggle()
                }
            },
            register(.pasteSpecialLatest) { [weak self] in self?.panel.pasteSpecialLatest() },
            register(.receiveFromPhone) { [weak self] in self?.receiveFromPhone() },
            register(.shareLatest) { [weak self] in self?.panel.shareLatest() },
        ]
    }

    private func register(_ shortcut: Shortcut, action: @escaping () -> Void) -> GlobalHotKey {
        let binding = HotKeyStore.shared[shortcut]
        return GlobalHotKey(keyCode: Int(binding.keyCode), modifiers: binding.carbonModifiers, action: action)
    }

    func showSettings() {
        MacWindows.show(id: "settings", title: L(.settingsTitle), size: Metrics.Settings.windowSize, fullSize: true) {
            SettingsPage { [weak self] in self?.showTutorial() }.environment(container)
        }
    }

    /// Shows the QR code a phone scans to send text, photos or files to ReCopy, until the window closes.
    func receiveFromPhone() {
        guard let session = container.session else { return }
        let server = LocalShareServer(content: .inbox, title: L(.receiveTitle))
        server.onReceive = { await session.receive($0) }
        MacWindows.show(id: SharePage.windowID, title: L(.receiveTitle), size: Metrics.Share.windowSize,
                        onClose: server.stop) {
            SharePage(server: server)
        }
    }

    func showWelcome() {
        MacWindows.show(id: "welcome", title: L(.appName), size: Metrics.Settings.welcomeSize) {
            VaultPickerPage { [weak self] in self?.finishWelcome() }.environment(container)
        }
    }

    /// The first vault was picked: on to the tutorial, once per Mac.
    func finishWelcome() {
        // Before closing the welcome window, so ReCopy doesn't turn back into a menu bar app in between.
        if !Tutorial.isSeen { showTutorial() }
        MacWindows.close(id: "welcome")
    }

    func showTutorial() {
        guard container.session != nil else { return }
        Tutorial.isSeen = true
        let model = TutorialModel()
        MacWindows.show(id: "tutorial", title: L(.settingsTutorial), size: Metrics.Tutorial.windowSize,
                        onClose: { [weak self] in
                            self?.panel.onShow = nil
                            self?.container.onCapture = nil
                        }, content: { [container] in
            TutorialPage(container: container, model: model) { MacWindows.close(id: "tutorial") }
        })
        // After `show`, which ends a tutorial that was already open.
        container.onCapture = { model.copied() }
        panel.onShow = { [weak self] in
            model.openedHistory()
            guard model.step == .paste else { return }
            // Opened from another app or not, the entry goes to the practice field.
            self?.panel.previousApp = nil
            MacWindows.orderFront(id: "tutorial")
            // The clipboard window covers the tutorial, so it says what to do next.
            self?.panel.showToast(L(.tutorialPanelHint(HotKeyStore.shared[.paste].displayText)))
        }
    }
}

/// The menu bar item's menu.
struct MacMenu: View {
    let delegate: MacAppDelegate

    var body: some View {
        Button(L(.menuOpenHistory(HotKeyStore.shared.binding.displayText))) { delegate.panel.show() }
        if let session = delegate.container.session {
            Toggle(L(.menuPause), isOn: Binding(get: { session.isPaused }, set: { session.isPaused = $0 }))
        }
        Button(L(.menuReceiveFromPhone(HotKeyStore.shared[.receiveFromPhone].displayText))) { delegate.receiveFromPhone() }
        Divider()
        Button(L(.supportFeedback)) { SupportLinks.feedback().map { _ = NSWorkspace.shared.open($0) } }
        Button(L(.supportBugReport)) { SupportLinks.bugReport().map { _ = NSWorkspace.shared.open($0) } }
        Button(L(.supportWebsite)) { NSWorkspace.shared.open(SupportLinks.website) }
        Divider()
        Button(L(.menuSettings)) { delegate.showSettings() }.keyboardShortcut(",")
        Button(L(.menuQuit)) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
