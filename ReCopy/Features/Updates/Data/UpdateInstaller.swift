import Foundation
import Security

/// Downloads a release's zip and puts the app inside it in the place of an installed one.
nonisolated enum UpdateInstaller {
    enum Failure: Error, Equatable {
        case unzip, missingApp, untrusted, wrongVersion
    }

    /// Replaces the app at `installed` with `version`, downloaded from `archive`. Nothing changes unless the download is
    /// signed by the same developer as the installed app and really is that version.
    @concurrent static func install(_ archive: URL, version: String, over installed: URL) async throws {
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
        _ = try FileManager.default.replaceItemAt(installed, withItemAt: app)
    }

    /// Opens the app at `url` again once this process has quit, passing `argument` to it.
    static func reopenAfterQuit(_ url: URL, argument: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open "$2" --args "$3""#,
                             "sh", String(ProcessInfo.processInfo.processIdentifier), url.path(percentEncoded: false), argument]
        try process.run()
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
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else { throw Failure.wrongVersion }
    }
}
