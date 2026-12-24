import AppKit
import SwiftUI

/// Shows a toast near the bottom of the screen the pointer is on, or next to the pointer, over every app, then fades it out.
/// It never takes the keyboard or the mouse.
final class ToastPresenter {
    static let shared = ToastPresenter()

    /// Whether toasts appear next to the pointer; set by the app delegate from the settings.
    var followsPointer: () -> Bool = { false }

    var isVisible: Bool { panel?.isVisible == true }

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ message: String) {
        let panel = panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: ToastLabel(message: message).fixedSize().padding(Spacing.xxl))
        panel.contentView = host
        let size = host.fittingSize
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let origin = followsPointer()
                ? PanelPlacement.origin(topLeftAt: pointer, size: size, in: visible)
                : CGPoint(x: visible.midX - size.width / 2, y: visible.minY + Metrics.Toast.bottomOffset)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: .seconds(Metrics.Panel.toastDuration))
            guard !Task.isCancelled, let panel else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = Metrics.Toast.fadeDuration; panel.animator().alphaValue = 0 }
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        return panel
    }
}
