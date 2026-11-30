import CoreImage.CIFilterBuiltins
import SwiftUI

/// The QR code a phone on the same network scans to open the entry. Sharing stops when the window closes, or on its
/// own after `Metrics.Share.lifetime`.
struct SharePage: View {
    let server: LocalShareServer

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Text(server.title)
                .font(.scaled(.headline))
                .lineLimit(1)
            switch server.state {
            case .starting:
                ProgressView().frame(width: Metrics.Share.qrSize, height: Metrics.Share.qrSize)
            case .ready(let url):
                ReadySection(url: url, hint: server.receives ? L(.receiveHint) : L(.shareHint))
                if server.receivedCount > 0 {
                    Label(L(.receiveCount(server.receivedCount)), systemImage: "checkmark.circle.fill")
                        .font(.scaled(.callout))
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("share.received")
                }
            case .failed:
                ContentUnavailableView(L(.shareFailed), systemImage: "wifi.exclamationmark",
                                       description: Text(.shareFailedDetail))
                    .frame(height: Metrics.Share.qrSize)
            }
            Button(L(.shareStop)) { MacWindows.close(id: Self.windowID) }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("share.stop")
        }
        .padding(Spacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            server.start()
            try? await Task.sleep(for: Metrics.Share.lifetime)
            if !Task.isCancelled { MacWindows.close(id: Self.windowID) }
        }
    }

    static let windowID = "share"
}

private struct ReadySection: View {
    let url: URL
    let hint: String

    var body: some View {
        VStack(spacing: Spacing.lg) {
            if let image = Self.qrCode(url.absoluteString) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: Metrics.Share.qrSize, height: Metrics.Share.qrSize)
                    .padding(Spacing.md)
                    .background(.white, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityLabel(L(.shareQRCode))
                    .accessibilityIdentifier("share.qr")
            }
            Text(url.absoluteString)
                .font(.scaled(.callout, design: .monospaced))
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .accessibilityIdentifier("share.url")
            Text(hint)
                .font(.scaled(.callout))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    /// Black on white whatever the appearance, as phone cameras read it best.
    private static func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
