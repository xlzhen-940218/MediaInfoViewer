import Foundation

/// Parsing and formatting of `ffprobe -print_format flat` output.
///
/// The implementation intentionally mirrors the Windows/Linux ports so all
/// three platforms produce the same seven columns:
///
///     ffprobe -v quiet -print_format flat -show_format -show_streams <file>
///
/// Known parity quirk: the stream fields are read from `streams.stream.0.*`,
/// while `Type` is derived from the whole output. A file whose first stream is
/// audio but which also contains a video stream will therefore be labelled
/// "Video" with audio-only details. This is the same behaviour as the other
/// ports and is documented in the README.
public enum FFprobeOutput {
    /// Parse complete flat output and build one table row.
    /// Returns `nil` when the file has neither an audio nor a video stream.
    public static func parse(flatOutput: String, fileName: String) -> MediaInfo? {
        guard !flatOutput.isEmpty else { return nil }

        // Same detection rule as the Win32 build: look for the quoted value
        // anywhere in the output, not just inside the stream section.
        let hasVideo = flatOutput.contains("codec_type=\"video\"")
        let hasAudio = flatOutput.contains("codec_type=\"audio\"")
        guard hasVideo || hasAudio else { return nil }

        var info = MediaInfo(
            fileName: fileName,
            type: "-",
            codec: "-",
            duration: formatDuration(value(in: flatOutput, for: "format.duration")),
            resolutionOrSampleRate: "-",
            fpsOrChannels: "-",
            bitrate: formatBitrate(value(in: flatOutput, for: "format.bit_rate"))
        )

        if hasVideo {
            info.type = "Video"
            info.codec = value(in: flatOutput, for: "streams.stream.0.codec_name")

            let width = value(in: flatOutput, for: "streams.stream.0.width")
            let height = value(in: flatOutput, for: "streams.stream.0.height")
            info.resolutionOrSampleRate =
                (width != "-" && height != "-") ? "\(width) x \(height)" : "-"

            var frameRate = value(in: flatOutput, for: "streams.stream.0.avg_frame_rate")
            if frameRate == "-" || frameRate == "0/0" {
                frameRate = value(in: flatOutput, for: "streams.stream.0.r_frame_rate")
            }
            info.fpsOrChannels = formatFrameRate(frameRate)
        } else {
            info.type = "Audio"
            info.codec = value(in: flatOutput, for: "streams.stream.0.codec_name")

            let sampleRate = value(in: flatOutput, for: "streams.stream.0.sample_rate")
            info.resolutionOrSampleRate = sampleRate == "-" ? "-" : "\(sampleRate) Hz"

            let channels = value(in: flatOutput, for: "streams.stream.0.channels")
            info.fpsOrChannels = channels == "-" ? "-" : "\(channels) ch"
        }

        return info
    }

    /// Locate `key=` inside ffprobe's flat output and strip the surrounding
    /// quotes. Returns "-" when the key is absent, matching the other ports.
    public static func value(in text: String, for key: String) -> String {
        let prefix = key + "="

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            if line.hasSuffix("\r") { line.removeLast() }
            guard line.hasPrefix(prefix) else { continue }
            let rawValue = String(line.dropFirst(prefix.count))
            return unquote(rawValue)
        }

        return "-"
    }

    /// ffprobe's flat writer quotes string values and escapes special
    /// characters with a backslash. Values we consume are numeric/codec names,
    /// but handling escapes keeps tags and odd file metadata intact.
    public static func unquote(_ raw: String) -> String {
        guard raw.first == "\"" else { return raw }

        var result = ""
        var escaped = false

        for character in raw.dropFirst() {
            if escaped {
                switch character {
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                default: result.append(character)
                }
                escaped = false
                continue
            }

            switch character {
            case "\\":
                escaped = true
            case "\"":
                return result
            default:
                result.append(character)
            }
        }

        if escaped { result.append("\\") }
        return result
    }

    /// `format.duration` (seconds, decimal string) -> `HH:MM:SS.mmm`.
    public static func formatDuration(_ raw: String) -> String {
        if raw == "-" || raw == "N/A" { return raw }
        guard let totalSeconds = Double(raw), totalSeconds.isFinite, totalSeconds >= 0,
              totalSeconds < Double(Int.max) else {
            return "-"
        }

        let wholeSeconds = Int(totalSeconds)
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let seconds = wholeSeconds % 60
        let milliseconds = Int((totalSeconds - Double(wholeSeconds)) * 1000)

        return String(
            format: "%02d:%02d:%02d.%03d",
            locale: Locale(identifier: "en_US_POSIX"),
            hours, minutes, seconds, milliseconds
        )
    }

    /// `avg_frame_rate` / `r_frame_rate` (`num/den`) -> `xx.xx fps`.
    public static func formatFrameRate(_ raw: String) -> String {
        if raw == "-" { return "-" }

        let parts = raw.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2,
           let numerator = Double(parts[0]),
           let denominator = Double(parts[1]),
           denominator != 0,
           numerator.isFinite,
           denominator.isFinite {
            return String(
                format: "%.2f fps",
                locale: Locale(identifier: "en_US_POSIX"),
                numerator / denominator
            )
        }

        return raw + " fps"
    }

    /// `format.bit_rate` (bits per second) -> `kbps`.
    public static func formatBitrate(_ raw: String) -> String {
        if raw == "N/A" { return "N/A" }
        if raw == "-" { return "-" }
        guard let bitsPerSecond = Int64(raw) else { return "-" }
        return "\(bitsPerSecond / 1000) kbps"
    }
}
