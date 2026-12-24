import Foundation
import OSLog
import Security

/// Downloads a release's zip and puts the app inside it in the place of an installed one.
nonisolated enum UpdateInstaller {
    enum Failure: Error, Equatable {
        case unzip, missingApp, untrusted, wrongVersion
    }

    /// Replaces the app at `installed` with `version`, downloaded from `archive`. Nothing changes unless the download is
    /// signed by the same developer as the installed app and really is that version. With `reopeningWith`, the new app opens
    /// with that argument once this process quits.
    @concurrent static func install(_ archive: URL, version: String, over installed: URL,
                                    reopeningWith argument: String? = nil) async throws {
        // On the same volume as the app, so the last step is a swap instead of a copy.
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                 appropriateFor: installed, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let (download, response) = try await URLSession.shared.download(from: archive)
        defer { try? FileManager.default.removeItem(at: download) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        try unzip(download, into: folder)

        let contents = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard let app = contents.first(where: { $0.pathExtension == "app" }) else { throw Failure.missingApp }
        try verify(app, version: version, replacing: installed)
        // Started before the swap: if it can't start, the installed app is still the old one.
        let reopener = try argument.map { try reopenAfterQuit(installed, argument: $0) }
        do {
            try replace(installed, with: app)
        } catch where self.version(of: installed) != version {
            reopener?.terminate()
            throw error
        } catch {
            // Swapped after all: only removing the old app failed (e.g. a locked file in it).
            Log.updates.error("Old app left behind: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Swaps the apps. A failed swap can leave the old one somewhere else; it's put back.
    static func replace(_ installed: URL, with app: URL) throws {
        do {
            _ = try FileManager.default.replaceItemAt(installed, withItemAt: app)
        } catch {
            if let original = (error as NSError).userInfo["NSFileOriginalItemLocationKey"] as? URL,
               !FileManager.default.fileExists(atPath: installed.path(percentEncoded: false)) {
                try? FileManager.default.moveItem(at: original, to: installed)
            }
            throw error
        }
    }

    /// Opens the app at `url` again once this process has quit, passing `argument` to it.
    @discardableResult
    static func reopenAfterQuit(_ url: URL, argument: String) throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open "$2" --args "$3""#,
                             "sh", String(ProcessInfo.processInfo.processIdentifier), url.path(percentEncoded: false), argument]
        try process.run()
        return process
    }

    private static func unzip(_ archive: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path(percentEncoded: false), folder.path(percentEncoded: false)]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unzip }
    }

    /// The installed app's designated requirement names its bundle ID and developer team, so only an intact ReCopy from
    /// that team passes. An ad-hoc signed build only matches itself, so it never updates this way.
    static func verify(_ app: URL, version: String, replacing installed: URL) throws {
        var current: SecStaticCode?
        var update: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(installed as CFURL, [], &current) == errSecSuccess, let current,
              SecCodeCopyDesignatedRequirement(current, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &update) == errSecSuccess, let update,
              SecStaticCodeCheckValidity(update, flags, requirement) == errSecSuccess
        else { throw Failure.untrusted }

        // Also keeps an older signed release from being passed off as the new one.
        guard self.version(of: app) == version else { throw Failure.wrongVersion }
    }

    /// Read from disk: `Bundle` would answer from its cache after the swap.
    private static func version(of app: URL) -> String? {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }
}
