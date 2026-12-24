import AppKit
import OSLog

/// Installs an update and reopens ReCopy. Shared, so an update keeps going (and can't start twice) when the user leaves
/// Settings › Updates.
@Observable
final class AppUpdater {
    enum Phase: Equatable {
        case idle, installing
        /// Keeps the release, so it can still be downloaded by hand.
        case failed(AppRelease)
    }

    static let shared = AppUpdater()
    /// Passed to the reopened app, which then confirms the update.
    static let updatedArgument = "-updated"

    private(set) var phase = Phase.idle

    func install(_ release: AppRelease) async {
        guard phase != .installing, let archive = release.archive else { return }
        phase = .installing
        do {
            try await UpdateInstaller.install(archive, version: release.version, over: Bundle.main.bundleURL,
                                              reopeningWith: Self.updatedArgument)
            NSApp.terminate(nil)
        } catch {
            Log.updates.error("Update failed: \(String(describing: error), privacy: .public)")
            phase = .failed(release)
        }
    }

    /// Forgets a failure, so the update can be tried again.
    func reset() {
        if case .failed = phase { phase = .idle }
    }
}
