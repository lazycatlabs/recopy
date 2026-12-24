import AppKit
import OSLog

/// Installs an update and reopens ReCopy. Shared, so an update keeps going (and can't start twice) when the user leaves
/// Settings › Updates.
@Observable
final class AppUpdater {
    enum Phase { case idle, installing, failed }

    static let shared = AppUpdater()
    /// Passed to the reopened app, which then confirms the update.
    static let updatedArgument = "-updated"

    private(set) var phase = Phase.idle

    func install(_ release: AppRelease) async {
        guard phase != .installing, let archive = release.archive else { return }
        phase = .installing
        do {
            let app = Bundle.main.bundleURL
            try await UpdateInstaller.install(archive, version: release.version, over: app)
            try UpdateInstaller.reopenAfterQuit(app, argument: Self.updatedArgument)
            NSApp.terminate(nil)
        } catch {
            Log.updates.error("Update failed: \(String(describing: error), privacy: .public)")
            phase = .failed
        }
    }

    /// Forgets a failure, so the update can be tried again.
    func reset() {
        if phase == .failed { phase = .idle }
    }
}
