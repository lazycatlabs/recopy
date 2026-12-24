import AppKit

/// A panel that takes the keyboard without bringing ReCopy to the front, so the app the user was in
/// stays active and can receive the paste (like Spotlight).
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
