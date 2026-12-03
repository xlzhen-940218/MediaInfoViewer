import XCTest
@testable import MediaInfoCore

final class ScanningTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaInfoViewerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
    }

    @discardableResult
    private func makeFile(_ name: String, contents: String = "x") throws -> URL {
        let url = temporaryDirectory.appendingPathComponent(name)
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true
        )
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testDirectoryScanSkipsTransportStreamsWhenPlaylistPresent() throws {
        try makeFile("movie.mp4")
        try makeFile("segment.ts")
        try makeFile("playlist.m3u8")
        try makeFile(".hidden.mp4")
        try makeFile("nested/other.mp4")

        let result = ScanInput.collectFiles(from: [temporaryDirectory])
        let names = Set(result.targets.map(\.displayName))

        XCTAssertEqual(names, ["movie.mp4", "playlist.m3u8"])
        XCTAssertEqual(result.skippedSegments, 1)
        XCTAssertTrue(result.missingPaths.isEmpty)
    }

    func testDirectoryScanKeepsTransportStreamsWithoutPlaylist() throws {
        try makeFile("segment.ts")
        try makeFile("movie.mp4")

        let result = ScanInput.collectFiles(from: [temporaryDirectory])
        XCTAssertEqual(Set(result.targets.map(\.displayName)), ["segment.ts", "movie.mp4"])
        XCTAssertEqual(result.skippedSegments, 0)
    }

    func testLoosePlaylistSkipsLooseTransportStreamsInSameBatch() throws {
        let ts = try makeFile("segment.ts")
        let playlist = try makeFile("playlist.m3u8")
        let movie = try makeFile("movie.mp4")

        let result = ScanInput.collectFiles(from: [ts, playlist, movie])
        let names = Set(result.targets.map(\.displayName))

        XCTAssertEqual(names, ["playlist.m3u8", "movie.mp4"])
        XCTAssertEqual(result.skippedSegments, 1)
    }

    func testLooseTransportStreamsAreKeptWithoutPlaylist() throws {
        let ts = try makeFile("segment.ts")
        let movie = try makeFile("movie.mp4")

        let result = ScanInput.collectFiles(from: [ts, movie])
        XCTAssertEqual(Set(result.targets.map(\.displayName)), ["segment.ts", "movie.mp4"])
        XCTAssertEqual(result.skippedSegments, 0)
    }

    func testExplicitHiddenFileIsStillScanned() throws {
        let hidden = try makeFile(".secret.mp4")
        let result = ScanInput.collectFiles(from: [hidden])
        XCTAssertEqual(result.targets.map(\.displayName), [".secret.mp4"])
    }

    func testMissingPathsAreReported() {
        let missing = temporaryDirectory.appendingPathComponent("does-not-exist.mp4")
        let result = ScanInput.collectFiles(from: [missing])

        XCTAssertTrue(result.targets.isEmpty)
        XCTAssertEqual(result.missingPaths, [missing])
    }

    func testScannerEmitsRowsAndSummary() throws {
        try makeFile("movie.mp4")
        try makeFile("readme.txt")
        try makeFile("playlist.m3u8")
        try makeFile("segment.ts")

        let scanner = MediaScanner { url in
            guard url.pathExtension.lowercased() == "mp4" else { return nil }
            return MediaInfo(
                fileName: url.lastPathComponent,
                type: "Video",
                codec: "h264",
                duration: "00:00:01.000",
                resolutionOrSampleRate: "640 x 360",
                fpsOrChannels: "25.00 fps",
                bitrate: "100 kbps"
            )
        }

        let finished = expectation(description: "scan finished")
        let recorder = ScanRecorder()

        scanner.scan(paths: [temporaryDirectory]) { event in
            XCTAssertTrue(Thread.isMainThread)
            switch event {
            case let .started(total, skipped):
                recorder.startedEvent = (total, skipped)
            case let .media(info, _):
                recorder.mediaEvents.append(info)
            case let .finished(scanSummary):
                recorder.summary = scanSummary
                finished.fulfill()
            }
        }

        wait(for: [finished], timeout: 10)

        XCTAssertEqual(recorder.startedEvent?.total, 3)
        XCTAssertEqual(recorder.startedEvent?.skipped, 1)
        XCTAssertEqual(recorder.mediaEvents.map(\.fileName), ["movie.mp4"])
        XCTAssertEqual(recorder.summary?.scanned, 3)
        XCTAssertEqual(recorder.summary?.found, 1)
        XCTAssertEqual(recorder.summary?.ignored, 2)
        XCTAssertEqual(recorder.summary?.skippedSegments, 1)
        XCTAssertEqual(recorder.summary?.missingPaths, 0)
    }

    func testScannerCancellationSuppressesLaterEvents() throws {
        try makeFile("slow.mp4")
        try makeFile("other.mp4")

        let scanning = expectation(description: "first scan started")
        let finished = expectation(description: "scan finished")
        finished.isInverted = true

        let semaphore = DispatchSemaphore(value: 0)
        let scanner = MediaScanner { _ in
            scanning.fulfill()
            semaphore.wait()
            return nil
        }

        scanner.scan(paths: [temporaryDirectory]) { event in
            if case .finished = event {
                finished.fulfill()
            }
        }

        wait(for: [scanning], timeout: 5)
        scanner.cancel()
        semaphore.signal()

        wait(for: [finished], timeout: 0.5)
    }
}


/// Test-only mutable state; every access happens on the main thread because
/// `MediaScanner` delivers its events there.
private final class ScanRecorder: @unchecked Sendable {
    var startedEvent: (total: Int, skipped: Int)?
    var mediaEvents: [MediaInfo] = []
    var summary: ScanSummary?
}
