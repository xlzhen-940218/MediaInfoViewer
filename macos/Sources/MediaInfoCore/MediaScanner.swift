import Foundation

/// One concrete file that should be handed to ffprobe.
public struct ScanTarget: Equatable, Sendable {
    public let url: URL
    public let displayName: String

    public init(url: URL, displayName: String) {
        self.url = url
        self.displayName = displayName
    }
}

/// Result of expanding user input (files and folders) into a probe list.
public struct ScanFileList: Sendable {
    public let targets: [ScanTarget]
    public let skippedSegments: Int
    public let missingPaths: [URL]

    public init(targets: [ScanTarget], skippedSegments: Int, missingPaths: [URL]) {
        self.targets = targets
        self.skippedSegments = skippedSegments
        self.missingPaths = missingPaths
    }
}

/// Expands dropped/opened paths exactly like the Windows and Linux builds:
///
/// * folders are scanned at the top level only (no recursion),
/// * if a folder contains an `.m3u8` playlist, its `.ts` segments are skipped,
/// * a loose `.m3u8` in a drop batch also hides loose `.ts` files from that
///   batch (the Win32/Linux behaviour),
/// * extension matching is case-insensitive.
public enum ScanInput {
    public static func collectFiles(
        from paths: [URL],
        fileManager: FileManager = .default
    ) -> ScanFileList {
        var directoryTargets: [ScanTarget] = []
        var looseTargets: [ScanTarget] = []
        var skippedSegments = 0
        var missingPaths: [URL] = []
        var looseBatchHasPlaylist = false

        for rawPath in paths {
            let url = rawPath.standardizedFileURL
            var isDirectory: ObjCBool = false

            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                missingPaths.append(url)
                continue
            }

            if isDirectory.boolValue {
                let result = scanDirectory(url, fileManager: fileManager)
                directoryTargets.append(contentsOf: result.targets)
                skippedSegments += result.skippedSegments
            } else {
                looseTargets.append(
                    ScanTarget(url: url, displayName: url.lastPathComponent)
                )
                if isPlaylist(url) {
                    looseBatchHasPlaylist = true
                }
            }
        }

        var targets = directoryTargets
        for target in looseTargets {
            if looseBatchHasPlaylist && isTransportStream(target.url) {
                skippedSegments += 1
                continue
            }
            targets.append(target)
        }

        return ScanFileList(
            targets: targets,
            skippedSegments: skippedSegments,
            missingPaths: missingPaths
        )
    }

    private static func scanDirectory(
        _ directory: URL,
        fileManager: FileManager
    ) -> (targets: [ScanTarget], skippedSegments: Int) {
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return ([], 0)
        }

        var files: [URL] = []
        for entry in entries {
            let isDirectory = (try? entry.resourceValues(forKeys: Set(keys)))?.isDirectory
            if isDirectory == true { continue }
            files.append(entry)
        }

        files.sort {
            let result = $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
            if result == .orderedSame {
                return $0.lastPathComponent < $1.lastPathComponent
            }
            return result == .orderedAscending
        }

        let hasPlaylist = files.contains(where: isPlaylist)
        var targets: [ScanTarget] = []
        var skippedSegments = 0

        for file in files {
            if hasPlaylist && isTransportStream(file) {
                skippedSegments += 1
                continue
            }
            targets.append(
                ScanTarget(url: file, displayName: file.lastPathComponent)
            )
        }

        return (targets, skippedSegments)
    }

    private static func isPlaylist(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8"
    }

    private static func isTransportStream(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "ts"
    }
}

/// Summary delivered when a scan finishes.
public struct ScanSummary: Equatable, Sendable {
    public let scanned: Int
    public let found: Int
    public let ignored: Int
    public let skippedSegments: Int
    public let missingPaths: Int

    public init(
        scanned: Int,
        found: Int,
        ignored: Int,
        skippedSegments: Int,
        missingPaths: Int
    ) {
        self.scanned = scanned
        self.found = found
        self.ignored = ignored
        self.skippedSegments = skippedSegments
        self.missingPaths = missingPaths
    }
}

/// Events emitted by `MediaScanner`. Every event is delivered on the main
/// queue, and events belonging to a superseded scan are dropped automatically.
public enum ScanEvent: Sendable {
    case started(total: Int, skippedSegments: Int)
    case media(MediaInfo, URL)
    case finished(ScanSummary)
}

/// Serial background scanner.
///
/// Files are probed one at a time, mirroring the other ports (large folders are
/// slower, but the UI stays responsive and rows appear in a stable order). A
/// new scan cancels the previous one between two files.
public final class MediaScanner: @unchecked Sendable {
    public typealias Probe = @Sendable (URL) -> MediaInfo?

    private let queue = DispatchQueue(
        label: "com.xlzhen.MediaInfoViewer.scan",
        qos: .userInitiated
    )
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private let probe: Probe

    public init(probe: @escaping Probe) {
        self.probe = probe
    }

    /// Start a new scan. Any scan already running is cancelled.
    public func scan(
        paths: [URL],
        handler: @escaping @Sendable (ScanEvent) -> Void
    ) {
        lock.lock()
        generation &+= 1
        let token = generation
        lock.unlock()

        let probe = self.probe

        queue.async { [weak self] in
            guard let self else { return }

            let fileList = ScanInput.collectFiles(from: paths)
            guard self.isCurrent(token) else { return }

            self.deliver(
                .started(
                    total: fileList.targets.count,
                    skippedSegments: fileList.skippedSegments
                ),
                token: token,
                handler: handler
            )

            var scanned = 0
            var found = 0
            var ignored = 0

            for target in fileList.targets {
                guard self.isCurrent(token) else { return }

                scanned += 1
                if let info = probe(target.url) {
                    found += 1
                    self.deliver(.media(info, target.url), token: token, handler: handler)
                } else {
                    ignored += 1
                }
            }

            guard self.isCurrent(token) else { return }

            self.deliver(
                .finished(
                    ScanSummary(
                        scanned: scanned,
                        found: found,
                        ignored: ignored,
                        skippedSegments: fileList.skippedSegments,
                        missingPaths: fileList.missingPaths.count
                    )
                ),
                token: token,
                handler: handler
            )
        }
    }

    /// Cancel the running scan. No `.finished` event is delivered for it.
    public func cancel() {
        lock.lock()
        generation &+= 1
        lock.unlock()
    }

    private func isCurrent(_ token: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == token
    }

    private func deliver(
        _ event: ScanEvent,
        token: UInt64,
        handler: @escaping @Sendable (ScanEvent) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrent(token) else { return }
            handler(event)
        }
    }
}
