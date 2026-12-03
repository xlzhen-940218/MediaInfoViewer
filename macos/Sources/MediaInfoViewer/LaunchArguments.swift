import Foundation

/// Parsed command line. With no arguments the GUI opens and scans the current
/// working directory. Supplying paths switches to the same TSV command line
/// mode that the Linux port offers; `--gui` forces the window open instead.
enum LaunchArguments {
    case gui(paths: [URL])
    case cli(paths: [URL])
    case help
    case version
    case diagnoseFFprobe
    case failure(String)

    static func parse(_ arguments: [String]) -> LaunchArguments {
        var forceGUI = false
        var optionParsingEnabled = true
        var pathStrings: [String] = []

        for argument in arguments {
            if optionParsingEnabled {
                switch argument {
                case "--help", "-h":
                    return .help
                case "--version", "-V":
                    return .version
                case "--diagnose-ffprobe":
                    return .diagnoseFFprobe
                case "--gui", "-g":
                    forceGUI = true
                    continue
                case "--":
                    optionParsingEnabled = false
                    continue
                default:
                    if argument.hasPrefix("-") {
                        return .failure("Unknown option: \(argument)")
                    }
                }
            }
            pathStrings.append(argument)
        }

        let paths = pathStrings.map {
            URL(fileURLWithPath: $0).standardizedFileURL
        }

        if forceGUI || paths.isEmpty {
            return .gui(paths: paths)
        }
        return .cli(paths: paths)
    }

    static let helpText = """
    Media Info Viewer — native macOS media metadata viewer

    USAGE
      MediaInfoViewer                     Open the window and scan the current folder
      MediaInfoViewer [--gui] [PATH ...]  Open the window and scan PATHs
      MediaInfoViewer PATH [...]          Print TSV rows to stdout (CLI mode)

    OPTIONS
      -g, --gui       Force GUI mode even when paths are supplied
      -h, --help      Show this help
      -V, --version   Show the version
      --diagnose-ffprobe
                      Print the ffprobe search paths and the resolved binary
      --              Treat all remaining arguments as paths

    ffprobe (part of FFmpeg) is resolved from MEDIAINFOVIEWER_FFPROBE, the app
    bundle, the current folder, PATH, /opt/homebrew/bin, /usr/local/bin,
    /opt/local/bin and /usr/bin.
    """
}
