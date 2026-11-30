import CoreServices
import Foundation

// Receive from Phone.
extension ClipboardSession {
    /// Keeps what a phone sent as a new entry and puts it on the clipboard: text as text, a photo as an image, any other
    /// file saved to Downloads first. While recording is paused it's only put on the clipboard (and in Downloads).
    /// - Returns: whether it was kept; a failure is reported to the user.
    func receive(_ received: ReceivedItem) async -> Bool {
        let content: CapturedContent
        switch received {
        case .text(let text):
            content = .text(text)
        case let .file(name, url):
            if let image = await Self.image(at: url) {
                content = .image(png: image.data, width: image.width, height: image.height)
            } else {
                let folder = receivedFilesFolder
                let saved = await Self.saveToDownloads(url, name: name, folder: folder)
                guard let url = persist({ try saved.get() }) else { return false }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                content = .files([ClipFile(path: url.path, name: url.lastPathComponent, size: Int64(size))])
            }
        }
        if isPaused {
            switch content {
            case .text(let text): pasteboard.write(.text(text))
            case .image(let png, _, _): pasteboard.write(.png(png))
            case .files(let files): pasteboard.write(.files(files.map { URL(filePath: $0.path) }))
            }
        } else {
            guard let item = record(Capture(content: content, sourceName: L(.receiveSource))) else { return false }
            write(item)
        }
        copied()
        announce(L(.toastReceived))
        return true
    }

    /// Decoded in the background: a phone's photo takes a while.
    @concurrent private nonisolated static func image(at url: URL) async -> ConvertedImage? {
        (try? Data(contentsOf: url, options: .alwaysMapped)).flatMap(ImageConverter.png)
    }

    /// Moves the file into `folder` (Downloads if nil) under `name`, numbered ("Report 2.pdf") if that's taken, marked
    /// as downloaded so macOS checks it when it's opened.
    @concurrent private nonisolated static func saveToDownloads(_ file: URL, name: String, folder: URL?) async -> Result<URL, Error> {
        Result {
            let folder = try folder
                ?? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            // macOS marks what a sandboxed app writes itself.
            if !Distribution.isAppStore {
                var file = file
                var values = URLResourceValues()
                values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
                                               kLSQuarantineAgentNameKey as String: "ReCopy"]
                try file.setResourceValues(values)
            }
            let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
            var url = folder.appending(path: name)
            var number = 2
            while FileManager.default.fileExists(atPath: url.path) {
                url = folder.appending(path: ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
                number += 1
            }
            // Fails rather than replace a file that appeared meanwhile.
            try FileManager.default.moveItem(at: file, to: url)
            return url
        }
    }
}
