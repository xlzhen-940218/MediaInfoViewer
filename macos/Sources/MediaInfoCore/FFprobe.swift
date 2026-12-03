import Foundation

/// Error raised when no usable `ffprobe` executable can be found.
public struct FFprobeNotFoundError: LocalizedError, Sendable {
    public let searchedPaths: [String]

    public init(searchedPaths: [String]) {
        self.searchedPaths = searchedPaths
    }

    public var errorDescription: String? {
        "ffprobe was not found."
    }

    public var recoverySuggestion: String? {
        """
        Install FFmpeg (for example `brew install ffmpeg`), place an ffprobe \
        binary inside MediaInfoViewer.app/Contents/Resources, or choose the \
        ffprobe executable from the app menu.

        Locations searched:
        \(searchedPaths.map { "  • \($0)" }.joined(separator: "\n"))
        """
    }
}

/// Locates and runs the external `ffprobe` binary.
///
/// `ffprobe` is the only runtime dependency. The Win32/Linux ports search the
/// current directory and `PATH`; a GUI app on macOS is normally launched by
/// LaunchServices with a minimal `PATH`, so Homebrew's usual install folders
/// are searched explicitly as well.
public struct FFprobeRunner: Sendable {
    public let executableURL: URL

    /// Ordered list of locations that will be checked, with duplicates removed.
    public static func candidatePaths(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main,
        currentDirectory: String = FileManager.default.currentDirectoryPath
    ) -> [String] {
        var candidates: [String] = []

        if let override = environment["MEDIAINFOVIEWER_FFPROBE"], !override.isEmpty {
            candidates.append(override)
        }

        let executableDirectory = bundle.executableURL?.deletingLastPathComponent()
        let bundleURL = bundle.bundleURL

        if let resourceURL = bundle.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("ffprobe").path)
        }
        if let executableDirectory {
            candidates.append(executableDirectory.appendingPathComponent("ffprobe").path)
        }
        candidates.append(
            bundleURL.appendingPathComponent("Contents/Resources/ffprobe").path
        )
        candidates.append(
            bundleURL.appendingPathComponent("Contents/MacOS/ffprobe").path
        )
        candidates.append(
            bundleURL.appendingPathComponent("Contents/Helpers/ffprobe").path
        )

        candidates.append(
            URL(fileURLWithPath: currentDirectory).appendingPathComponent("ffprobe").path
        )

        let pathDirectories = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        let standardDirectories = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/opt/local/bin",
            "/usr/bin",
        ]

        for directory in pathDirectories + standardDirectories {
            guard !directory.isEmpty else { continue }
            candidates.append(
                URL(fileURLWithPath: directory).appendingPathComponent("ffprobe").path
            )
        }

        var seen = Set<String>()
        return candidates.compactMap { path in
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
            guard seen.insert(normalized).inserted else { return nil }
            return normalized
        }
    }

    /// Locate an executable `ffprobe`. Returns `nil` if none of the candidate
    /// paths exists and is executable.
    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main,
        currentDirectory: String = FileManager.default.currentDirectoryPath,
        fileManager: FileManager = .default
    ) -> URL? {
        for path in candidatePaths(
            environment: environment,
            bundle: bundle,
            currentDirectory: currentDirectory
        ) where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// - Parameter executableURL: An explicit binary (for example one chosen in
    ///   the GUI). Pass `nil` to search the standard locations.
    public init(
        executableURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main,
        currentDirectory: String = FileManager.default.currentDirectoryPath,
        fileManager: FileManager = .default
    ) throws {
        if let executableURL {
            guard fileManager.isExecutableFile(atPath: executableURL.path) else {
                throw FFprobeNotFoundError(searchedPaths: [executableURL.path])
            }
            self.executableURL = executableURL.standardizedFileURL
            return
        }

        guard let located = Self.locate(
            environment: environment,
            bundle: bundle,
            currentDirectory: currentDirectory,
            fileManager: fileManager
        ) else {
            throw FFprobeNotFoundError(
                searchedPaths: Self.candidatePaths(
                    environment: environment,
                    bundle: bundle,
                    currentDirectory: currentDirectory
                )
            )
        }

        self.executableURL = located
    }

    /// Checks that a user-selected binary really is ffprobe (and not, for
    /// example, the ffmpeg binary next to it) by running `-version`.
    public static func isFFprobe(
        at url: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard fileManager.isExecutableFile(atPath: url.path) else { return false }

        let process = Process()
        process.executableURL = url
        process.arguments = ["-version"]

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return false
        }

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            return false
        }

        let output = String(data: data, encoding: .utf8)?.lowercased() ?? ""
        return output.contains("ffprobe version")
    }

    /// Run ffprobe on one file and return its stdout.
    ///
    /// Returns `nil` when the process cannot be launched or produces no output.
    /// The exit status is deliberately not used as a filter: the Win32/Linux
    /// ports also consume whatever ffprobe wrote, and some slightly damaged files
    /// yield useful metadata with a non-zero status.
    public func probe(fileAt url: URL) -> String? {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = [
            "-v", "quiet",
            "-print_format", "flat",
            "-show_format",
            "-show_streams",
            url.path,
        ]

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        // Read until EOF before waiting: a large ffprobe output must never
        // fill the pipe buffer and dead-lock the child process.
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard !data.isEmpty else { return nil }

        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
    }

    /// Convenience helper used by the GUI: probe and parse in one step.
    public func mediaInfo(fileAt url: URL) -> MediaInfo? {
        guard let output = probe(fileAt: url) else { return nil }
        return FFprobeOutput.parse(
            flatOutput: output,
            fileName: url.lastPathComponent
        )
    }
}
