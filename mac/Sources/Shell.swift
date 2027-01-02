import Foundation

enum Shell {
    /// Apps started from the Finder have no PATH, so this checks the folders Homebrew installs to.
    static func ghPath() throws -> String {
        let candidates = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
        guard let path = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw GitHubError("Pawproval needs the GitHub CLI. Install it with “brew install gh”.", affectsEverything: true)
        }
        return path
    }

    /// Returns the trimmed output, or nil if the command failed. The command can read the file `input`.
    static func run(_ executable: String, _ arguments: String..., input: URL? = nil) throws -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        if let input { process.standardInput = try FileHandle(forReadingFrom: input) }
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
