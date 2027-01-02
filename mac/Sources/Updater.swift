import AppKit
import Observation

/// Checks for new releases and installs them when the user asks for it.
@MainActor @Observable
final class Updater {
    /// "0" for a development build, which is never updated.
    nonisolated static let currentVersion =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private nonisolated static let repository = "CoWebSo/pawproval"
    private static let checkInterval: TimeInterval = 3600

    /// The state of a check started by the user.
    enum ManualCheck { case running, upToDate, failed }

    private(set) var availableVersion: String?
    /// Nil again a few seconds after the check has finished.
    private(set) var manualCheck: ManualCheck?
    private(set) var isInstalling = false
    private(set) var errorMessage: String?
    @ObservationIgnored private var nextCheck = Date.distantPast
    @ObservationIgnored private let api: any GitHubAPI
    @ObservationIgnored private let installedVersion: String

    init(_ api: any GitHubAPI, installedVersion: String = Updater.currentVersion) {
        self.api = api
        self.installedVersion = installedVersion
    }

    private struct Release: Decodable { let tagName: String }

    /// Checks once an hour. A failed check is ignored, because the next one will do.
    func checkIfDue() async {
        guard Date.now >= nextCheck else { return }
        try? await check()
    }

    /// Checks right away and shows the result, even if there is nothing new.
    func checkNow() async {
        guard manualCheck == nil else { return }
        manualCheck = .running
        do {
            try await check()
            manualCheck = availableVersion == nil ? .upToDate : nil
        } catch {
            manualCheck = .failed
        }
        guard manualCheck != nil else { return }
        try? await Task.sleep(for: .seconds(3))
        manualCheck = nil
    }

    private func check() async throws {
        nextCheck = .now + Self.checkInterval
        let latest: Release = try await api.get("/repos/\(Self.repository)/releases/latest")
        availableVersion = newerVersion(latest.tagName, than: installedVersion)
    }

    func install() async {
        guard let version = availableVersion, !isInstalling else { return }
        isInstalling = true
        errorMessage = nil
        let appURL = Bundle.main.bundleURL
        do {
            try await Task.detached { try Self.replaceApp(at: appURL, with: version) }.value
            try Self.relaunch(appURL)
        } catch {
            isInstalling = false
            errorMessage = "The update failed. \(error.localizedDescription)"
        }
    }

    /// Downloads and checks the release first, so a failure leaves the installed app untouched.
    private nonisolated static func replaceApp(at appURL: URL, with version: String) throws {
        let fileManager = FileManager.default
        let folder = try fileManager.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true)
        defer { try? fileManager.removeItem(at: folder) }
        let archive = folder.appending(path: "Pawproval.zip")
        let signature = folder.appending(path: "Pawproval.zip.sig")
        let newApp = folder.appending(path: "Pawproval.app")

        guard try Shell.run(
            Shell.ghPath(), "release", "download", "v\(version)", "--repo", "github.com/\(repository)",
            "--pattern", archive.lastPathComponent, "--pattern", signature.lastPathComponent, "--dir", folder.path) != nil
        else { throw UpdateError.downloadFailed }

        guard let key = Bundle.main.url(forResource: "release-key", withExtension: "pub"),
              try isSigned(archive, signature: signature, key: String(contentsOf: key, encoding: .utf8))
        else { throw UpdateError.notSigned }

        guard try Shell.run("/usr/bin/ditto", "-x", "-k", archive.path, folder.path) != nil,
              try Shell.run("/usr/bin/codesign", "--verify", "--strict", newApp.path) != nil
        else { throw UpdateError.damaged }

        let info = NSDictionary(contentsOf: newApp.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == version
        else { throw UpdateError.unexpectedContent }

        _ = try fileManager.replaceItemAt(appURL, withItemAt: newApp)
    }

    /// Whether the release workflow signed the archive. Whoever can change a release on GitHub still lacks the
    /// private half of the key.
    nonisolated static func isSigned(_ archive: URL, signature: URL, key: String) throws -> Bool {
        let signers = signature.appendingPathExtension("signers")
        try #"pawproval namespaces="pawproval-release" \#(key)"#.write(to: signers, atomically: true, encoding: .utf8)
        return try Shell.run(
            "/usr/bin/ssh-keygen", "-Y", "verify", "-I", "pawproval", "-n", "pawproval-release",
            "-f", signers.path, "-s", signature.path, input: archive) != nil
    }

    /// Quits and lets a small script open the new version. macOS can refuse that right after the app has quit,
    /// so the script tries a few times.
    private static func relaunch(_ appURL: URL) throws {
        let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.1; done
            for attempt in 1 2 3 4 5 6 7 8 9 10; do open "$2" && exit; sleep 0.3; done
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "relaunch", String(ProcessInfo.processInfo.processIdentifier), appURL.path]
        try process.run()
        NSApplication.shared.terminate(nil)
    }
}

private enum UpdateError: LocalizedError {
    case downloadFailed, notSigned, damaged, unexpectedContent

    var errorDescription: String? {
        switch self {
        case .downloadFailed: "The release couldn’t be downloaded."
        case .notSigned: "The download isn’t signed by Pawproval’s makers."
        case .damaged: "The downloaded app is damaged."
        case .unexpectedContent: "The download isn’t the expected version of Pawproval."
        }
    }
}

/// Returns the version of a release tag such as v1.2.0 if it is newer than the current one.
nonisolated func newerVersion(_ tag: String, than current: String) -> String? {
    guard current != "0", tag.wholeMatch(of: /v\d+\.\d+\.\d+/) != nil else { return nil }
    let version = String(tag.dropFirst())
    return version.compare(current, options: .numeric) == .orderedDescending ? version : nil
}
