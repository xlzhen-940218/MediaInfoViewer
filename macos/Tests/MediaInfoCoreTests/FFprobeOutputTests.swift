import XCTest
@testable import MediaInfoCore

final class FFprobeOutputTests: XCTestCase {
    private let videoOutput = #"""
    streams.stream.0.index=0
    streams.stream.0.codec_name="h264"
    streams.stream.0.codec_type="video"
    streams.stream.0.width=1920
    streams.stream.0.height=1080
    streams.stream.0.avg_frame_rate="30000/1001"
    streams.stream.0.r_frame_rate="30/1"
    format.duration="125.250000"
    format.bit_rate="5000000"
    """#

    private let audioOutput = #"""
    streams.stream.0.index=0
    streams.stream.0.codec_name="aac"
    streams.stream.0.codec_type="audio"
    streams.stream.0.sample_rate="44100"
    streams.stream.0.channels="2"
    format.duration="N/A"
    format.bit_rate="N/A"
    """#

    func testVideoRow() throws {
        let info = try XCTUnwrap(
            FFprobeOutput.parse(flatOutput: videoOutput, fileName: "movie.mp4")
        )

        XCTAssertEqual(info.fileName, "movie.mp4")
        XCTAssertEqual(info.type, "Video")
        XCTAssertEqual(info.codec, "h264")
        XCTAssertEqual(info.duration, "00:02:05.250")
        XCTAssertEqual(info.resolutionOrSampleRate, "1920 x 1080")
        XCTAssertEqual(info.fpsOrChannels, "29.97 fps")
        XCTAssertEqual(info.bitrate, "5000 kbps")
    }

    func testAudioRow() throws {
        let info = try XCTUnwrap(
            FFprobeOutput.parse(flatOutput: audioOutput, fileName: "song.m4a")
        )

        XCTAssertEqual(info.type, "Audio")
        XCTAssertEqual(info.codec, "aac")
        XCTAssertEqual(info.duration, "N/A")
        XCTAssertEqual(info.resolutionOrSampleRate, "44100 Hz")
        XCTAssertEqual(info.fpsOrChannels, "2 ch")
        XCTAssertEqual(info.bitrate, "N/A")
    }

    func testFrameRateFallsBackToRFrameRateForZeroOverZero() throws {
        let output = #"""
        streams.stream.0.codec_type="video"
        streams.stream.0.codec_name="vp9"
        streams.stream.0.width=640
        streams.stream.0.height=360
        streams.stream.0.avg_frame_rate="0/0"
        streams.stream.0.r_frame_rate="25/1"
        format.duration="1.0"
        """#

        let info = try XCTUnwrap(
            FFprobeOutput.parse(flatOutput: output, fileName: "clip.webm")
        )
        XCTAssertEqual(info.fpsOrChannels, "25.00 fps")
    }

    func testMissingFieldsBecomeDashes() throws {
        let output = #"""
        streams.stream.0.codec_type="video"
        streams.stream.0.codec_name="hevc"
        streams.stream.0.avg_frame_rate="0/0"
        """#

        let info = try XCTUnwrap(
            FFprobeOutput.parse(flatOutput: output, fileName: "clip.mkv")
        )
        XCTAssertEqual(info.codec, "hevc")
        XCTAssertEqual(info.duration, "-")
        XCTAssertEqual(info.resolutionOrSampleRate, "-")
        XCTAssertEqual(info.fpsOrChannels, "-")
        XCTAssertEqual(info.bitrate, "-")
    }

    func testNonMediaAndEmptyOutputAreIgnored() {
        XCTAssertNil(FFprobeOutput.parse(flatOutput: "", fileName: "empty"))
        XCTAssertNil(
            FFprobeOutput.parse(
                flatOutput: "format.filename=\"notes.txt\"\nformat.duration=\"0.0\"\n",
                fileName: "notes.txt"
            )
        )
    }

    func testQuotedValuesAndEscapes() {
        let output = #"""
        x.quoted="hello world"
        x.escaped="a\"b\\c"
        x.unquoted=42
        """#

        XCTAssertEqual(FFprobeOutput.value(in: output, for: "x.quoted"), "hello world")
        XCTAssertEqual(FFprobeOutput.value(in: output, for: "x.escaped"), #"a"b\c"#)
        XCTAssertEqual(FFprobeOutput.value(in: output, for: "x.unquoted"), "42")
        XCTAssertEqual(FFprobeOutput.value(in: output, for: "x.missing"), "-")
    }

    func testDurationFormatting() {
        XCTAssertEqual(FFprobeOutput.formatDuration("0"), "00:00:00.000")
        XCTAssertEqual(FFprobeOutput.formatDuration("61.5"), "00:01:01.500")
        XCTAssertEqual(FFprobeOutput.formatDuration("3661.001"), "01:01:01.001")
        XCTAssertEqual(FFprobeOutput.formatDuration("N/A"), "N/A")
        XCTAssertEqual(FFprobeOutput.formatDuration("-"), "-")
        XCTAssertEqual(FFprobeOutput.formatDuration("not-a-number"), "-")
    }

    func testFrameRateFormatting() {
        XCTAssertEqual(FFprobeOutput.formatFrameRate("30000/1001"), "29.97 fps")
        XCTAssertEqual(FFprobeOutput.formatFrameRate("25/1"), "25.00 fps")
        XCTAssertEqual(FFprobeOutput.formatFrameRate("0/0"), "0/0 fps")
        XCTAssertEqual(FFprobeOutput.formatFrameRate("-"), "-")
        XCTAssertEqual(FFprobeOutput.formatFrameRate("30"), "30 fps")
    }

    func testBitrateFormatting() {
        XCTAssertEqual(FFprobeOutput.formatBitrate("5000000"), "5000 kbps")
        XCTAssertEqual(FFprobeOutput.formatBitrate("999"), "0 kbps")
        XCTAssertEqual(FFprobeOutput.formatBitrate("N/A"), "N/A")
        XCTAssertEqual(FFprobeOutput.formatBitrate("-"), "-")
        XCTAssertEqual(FFprobeOutput.formatBitrate("oops"), "-")
    }

    func testTSVRowHasSevenColumnsAndCRLF() {
        let info = MediaInfo(
            fileName: "a.mp4",
            type: "Video",
            codec: "h264",
            duration: "00:00:01.000",
            resolutionOrSampleRate: "640 x 360",
            fpsOrChannels: "25.00 fps",
            bitrate: "100 kbps"
        )

        let row = info.tsvRow
        XCTAssertTrue(row.hasSuffix("\r\n"))
        XCTAssertEqual(row.components(separatedBy: "\t").count, 7)
        XCTAssertEqual(row, "a.mp4\tVideo\th264\t00:00:01.000\t640 x 360\t25.00 fps\t100 kbps\r\n")
    }
}
