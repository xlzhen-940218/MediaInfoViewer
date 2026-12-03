import Foundation

/// One row of the media table.
///
/// Field names mirror the Win32/Linux builds, including the mixed spelling of
/// "bitrate" versus the visible "Bitrate" column title.
public struct MediaInfo: Equatable, Sendable {
    public var fileName: String
    public var type: String
    public var codec: String
    public var duration: String
    public var resolutionOrSampleRate: String
    public var fpsOrChannels: String
    public var bitrate: String

    public init(
        fileName: String,
        type: String,
        codec: String,
        duration: String,
        resolutionOrSampleRate: String,
        fpsOrChannels: String,
        bitrate: String
    ) {
        self.fileName = fileName
        self.type = type
        self.codec = codec
        self.duration = duration
        self.resolutionOrSampleRate = resolutionOrSampleRate
        self.fpsOrChannels = fpsOrChannels
        self.bitrate = bitrate
    }

    public static let columnTitles = [
        "File Name",
        "Type",
        "Codec",
        "Duration",
        "Resolution/Sample Rate",
        "FPS/Channels",
        "Bitrate",
    ]

    public var columns: [String] {
        [
            fileName,
            type,
            codec,
            duration,
            resolutionOrSampleRate,
            fpsOrChannels,
            bitrate,
        ]
    }

    /// Clipboard row: seven tab-separated columns terminated with CRLF.
    /// CRLF is what desktop spreadsheet applications expect when pasting.
    public var tsvRow: String {
        columns.joined(separator: "\t") + "\r\n"
    }
}
