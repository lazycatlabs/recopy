import AppKit

extension ShareHTTP {
    /// The look of recopy.lazycatlabs.com, whose colors these are, so the phone's pages follow it in light and dark.
    /// Everything is inline: the phone may have no internet, and nothing about the share leaves the network.
    nonisolated static let themeHead = """
    <meta name="theme-color" content="#fbfaf8" media="(prefers-color-scheme: light)">
    <meta name="theme-color" content="#0b0b0d" media="(prefers-color-scheme: dark)">
    <style>
    :root{--accent:#ff8c3c;--glow:#ff8c3c24;--grad:linear-gradient(160deg,#f6a35c 0%,#ef7a3c 55%,#e3602b 100%);
    --bg:#fbfaf8;--fg:#1d1d1f;--fg-2:#6e6e73;--line:#00000014;--fill:#0000000d;--card:#ffffffb3;
    --shadow:0 1px 2px #0000000a,0 12px 32px -12px #00000024}
    @media (prefers-color-scheme:dark){:root{--glow:#ff8c3c2e;--bg:#0b0b0d;--fg:#f5f5f7;--fg-2:#a1a1a6;--line:#ffffff17;
    --fill:#ffffff0f;--card:#ffffff09;--shadow:0 1px 2px #0000004d,0 12px 32px -12px #0009}}
    *{box-sizing:border-box}
    html{-webkit-text-size-adjust:100%;background:var(--bg)}
    body{margin:0 auto;max-width:560px;min-height:100vh;padding:20px 16px 32px;color:var(--fg);line-height:1.55;
    background:radial-gradient(90vmin 70vmin at 0 0,var(--glow),transparent) no-repeat;
    font:16px -apple-system,BlinkMacSystemFont,"SF Pro Text","Inter","Segoe UI",system-ui,sans-serif}
    header{display:flex;align-items:center;gap:10px;font-weight:700;margin-bottom:24px}
    header img{width:32px;height:32px}
    h1{font-size:22px;letter-spacing:-.025em;line-height:1.15;margin:0 0 16px;overflow-wrap:anywhere}
    .card{background:var(--card);border:1px solid var(--line);border-radius:22px;box-shadow:var(--shadow);
    padding:16px;margin-bottom:16px}
    .card img{display:block;max-width:100%;margin:0 auto 16px;border-radius:14px}
    textarea{display:block;width:100%;height:50vh;padding:12px;font:inherit;color:inherit;background:var(--fill);
    border:1px solid var(--line);border-radius:14px;resize:vertical}
    textarea.short{height:26vh}
    textarea::placeholder{color:var(--fg-2);opacity:1}
    :focus-visible{outline:2px solid var(--accent);outline-offset:2px}
    .btn{display:block;width:100%;margin-top:12px;padding:13px 22px;border:0;border-radius:24px;font:inherit;font-weight:600;
    text-align:center;text-decoration:none;overflow-wrap:anywhere;color:#fff;background:var(--grad);
    box-shadow:0 8px 24px -8px #e8642cb3,inset 0 1px #ffffff40}
    .btn:first-child{margin-top:0}
    .btn:active:enabled,a.btn:active{transform:scale(.97)}
    .btn:disabled{opacity:.45;box-shadow:none}
    .ghost{color:var(--fg);background:var(--fill);box-shadow:inset 0 0 0 1px var(--line)}
    input[type=file]{width:100%;font:inherit;color:var(--fg-2)}
    ::file-selector-button{font:inherit;font-weight:600;color:var(--fg);background:var(--fill);border:1px solid var(--line);
    border-radius:99px;padding:8px 16px;margin-right:10px}
    #s{color:var(--fg-2);text-align:center;margin:0;min-height:1.55em}
    </style>
    """

    /// ReCopy's icon for the page header, small enough to sit in the page itself.
    @MainActor static let iconPNG: Data? = {
        guard let icon = NSImage(named: NSImage.applicationIconName) else { return nil }
        let size = NSSize(width: Metrics.Share.webIconSize, height: Metrics.Share.webIconSize)
        // Drawn into a bitmap of its own: an NSImage would come out at the screen's scale.
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }()
}
