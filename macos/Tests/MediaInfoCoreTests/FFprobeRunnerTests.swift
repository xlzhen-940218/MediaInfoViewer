import XCTest
@testable import MediaInfoCore

final class FFprobeRunnerTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaInfoViewerFFprobeTests-\(UUID().uuidString)", isDirectory: true)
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

    func testRunnerExecutesBinaryAndParsesOutput() throws {
        let scriptURL = temporaryDirectory.appendingPathComponent("fake-ffprobe")
        let script = #"""
        #!/bin/sh
        printf '%s\n' \
          'streams.stream.0.codec_name="h264"' \
          'streams.stream.0.codec_type="video"' \
          'streams.stream.0.width=1280' \
          'streams.stream.0.height=720' \
          'streams.stream.0.avg_frame_rate="24/1"' \
          'format.duration="2.0"' \
          'format.bit_rate="2000000"'
        """#
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )

        let runner = try FFprobeRunner(executableURL: scriptURL)
        let info = try XCTUnwrap(runner.mediaInfo(fileAt: URL(fileURLWithPath: "/tmp/never-read.mkv")))

        XCTAssertEqual(info.fileName, "never-read.mkv")
        XCTAssertEqual(info.type, "Video")
        XCTAssertEqual(info.codec, "h264")
        XCTAssertEqual(info.resolutionOrSampleRate, "1280 x 720")
        XCTAssertEqual(info.fpsOrChannels, "24.00 fps")
        XCTAssertEqual(info.duration, "00:00:02.000")
        XCTAssertEqual(info.bitrate, "2000 kbps")
    }

    func testRunnerReturnsNilForFailingExecutable() throws {
        let scriptURL = temporaryDirectory.appendingPathComponent("failing-ffprobe")
        try "#!/bin/sh\nexit 1\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )

        let runner = try FFprobeRunner(executableURL: scriptURL)
        XCTAssertNil(runner.probe(fileAt: URL(fileURLWithPath: "/tmp/whatever")))
    }

    func testExplicitNonExecutablePathIsRejected() {
        let textURL = temporaryDirectory.appendingPathComponent("ffprobe.txt")
        XCTAssertNoThrow(try "not a binary".write(to: textURL, atomically: true, encoding: .utf8))

        XCTAssertThrowsError(try FFprobeRunner(executableURL: textURL))
    }

    func testIsFFprobeRecognisesFFprobeAndRejectsFFmpeg() throws {
        let ffprobeURL = temporaryDirectory.appendingPathComponent("ffprobe")
        try "#!/bin/sh\necho 'ffprobe version 9.1 Copyright (c) 2007-2026'\n"
            .write(to: ffprobeURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: ffprobeURL.path
        )

        let ffmpegURL = temporaryDirectory.appendingPathComponent("ffmpeg")
        try "#!/bin/sh\necho 'ffmpeg version 9.1 Copyright (c) 2000-2026'\n"
            .write(to: ffmpegURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: ffmpegURL.path
        )

        XCTAssertTrue(FFprobeRunner.isFFprobe(at: ffprobeURL))
        XCTAssertFalse(FFprobeRunner.isFFprobe(at: ffmpegURL))
    }

    func testCandidatePathsHonourEnvironmentOverride() {
        let candidates = FFprobeRunner.candidatePaths(
            environment: [
                "MEDIAINFOVIEWER_FFPROBE": "/custom/bin/ffprobe",
                "PATH": "/one/bin:/two/bin",
            ],
            bundle: .main,
            currentDirectory: "/work/dir"
        )

        XCTAssertEqual(candidates.first, "/custom/bin/ffprobe")
        XCTAssertTrue(candidates.contains("/work/dir/ffprobe"))
        XCTAssertTrue(candidates.contains("/one/bin/ffprobe"))
        XCTAssertTrue(candidates.contains("/two/bin/ffprobe"))
        XCTAssertTrue(candidates.contains("/opt/homebrew/bin/ffprobe"))
        XCTAssertTrue(candidates.contains("/usr/local/bin/ffprobe"))
    }

    func testLocateFindsExecutableOnSyntheticPath() throws {
        let binDirectory = temporaryDirectory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: binDirectory, withIntermediateDirectories: true)
        let ffprobeURL = binDirectory.appendingPathComponent("ffprobe")
        XCTAssertNoThrow(try "#!/bin/sh\nexit 0\n".write(to: ffprobeURL, atomically: true, encoding: .utf8))
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: ffprobeURL.path
        )

        let located = FFprobeRunner.locate(
            environment: ["PATH": binDirectory.path],
            bundle: .main,
            currentDirectory: temporaryDirectory.path
        )

        XCTAssertEqual(located, ffprobeURL)
    }
}
