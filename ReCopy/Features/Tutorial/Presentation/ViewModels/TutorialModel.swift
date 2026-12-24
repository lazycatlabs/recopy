import Foundation
import Observation

/// Whether this Mac has been shown the tutorial. Per Mac, so it lives in `AppDefaults.store`.
nonisolated enum Tutorial {
    static let storageKey = "tutorialSeen"

    static var isSeen: Bool {
        get { AppDefaults.store.bool(forKey: storageKey) }
        set { AppDefaults.store.set(newValue, forKey: storageKey) }
    }
}

nonisolated enum TutorialStep: Int, Comparable, Sendable {
    case copy, open, paste, done

    var id: String { String(describing: self) }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Which step of the tutorial the user is on. Each step ends when the user really does it, in order: something done
/// ahead of its step is ignored.
@Observable
final class TutorialModel {
    private(set) var step = TutorialStep.copy

    /// Something was added to the history.
    func copied() {
        if step == .copy { step = .open }
    }

    /// The clipboard window opened.
    func openedHistory() {
        if step == .open { step = .paste }
    }

    /// The practice field's text changed.
    func fieldChanged(from old: String, to new: String) {
        // ponytail: a paste is told from typing by adding several characters at once, so a one-character paste isn't seen.
        if step == .paste, new.count > old.count + 1 { step = .done }
    }
}
