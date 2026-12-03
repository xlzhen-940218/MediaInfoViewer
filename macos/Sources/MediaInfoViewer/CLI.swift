import Darwin
import Foundation
import MediaInfoCore

/// Command line mode: print the same seven columns as TSV, one row per media
/// file. This mirrors `mediainfoviewer <path>...` on Linux and keeps the GUI
/// out of the way for scripting.
enum CLI {
    static func run(paths: [URL]) -> Int32 {
        // If stdout is piped into `head`, writing after it exits must not crash
        // the process with SIGPIPE.
        signal(SIGPIPE, SIG_IGN)

        let runner: FFprobeRunner
        do {
            runner = try FFprobeRunner()
        } catch let error as FFprobeNotFoundError {
            writeStandardError("MediaInfoViewer: \(error.errorDescription ?? "ffprobe was not found.")\n")
            if let suggestion = error.recoverySuggestion {
                writeStandardError(suggestion + "\n")
            }
            return 2
        } catch {
            writeStandardError("MediaInfoViewer: \(error.localizedDescription)\n")
            return 2
        }

        let fileList = ScanInput.collectFiles(from: paths)
        for missing in fileList.missingPaths {
            writeStandardError("MediaInfoViewer: \(missing.path): no such file or directory\n")
        }

        if !paths.isEmpty && fileList.missingPaths.count == paths.count {
            return 1
        }

        for target in fileList.targets {
            guard let output = runner.probe(fileAt: target.url),
                  let info = FFprobeOutput.parse(
                    flatOutput: output,
                    fileName: target.displayName
                  ) else {
                continue
            }

            // TSV with LF endings, like the Linux CLI. The GUI clipboard uses
            // CRLF instead, which is what spreadsheet apps consume when pasted.
            writeStandardOutput(info.columns.joined(separator: "\t") + "\n")
        }

        return 0
    }

    static func diagnoseFFprobe() {
        signal(SIGPIPE, SIG_IGN)

        let environment = ProcessInfo.processInfo.environment
        let bundle = Bundle.main

        writeStandardOutput("bundleURL:      \(bundle.bundleURL.path)\n")
        writeStandardOutput("executableURL:  \(bundle.executableURL?.path ?? "-")\n")
        writeStandardOutput("resourceURL:    \(bundle.resourceURL?.path ?? "-")\n")
        writeStandardOutput("currentDirectory: \(FileManager.default.currentDirectoryPath)\n")
        writeStandardOutput("PATH:           \(environment["PATH"] ?? "-")\n")
        if let savedPath = UserDefaults.standard.string(
            forKey: AppDelegate.ffprobePathDefaultsKey
        ), !savedPath.isEmpty {
            writeStandardOutput("saved path:     \(savedPath)\n")
        } else {
            writeStandardOutput("saved path:     (none)\n")
        }
        writeStandardOutput("\nffprobe search paths:\n")

        for path in FFprobeRunner.candidatePaths() {
            let status = FileManager.default.isExecutableFile(atPath: path)
                ? "executable"
                : "missing"
            writeStandardOutput("  [\(status)] \(path)\n")
        }

        if let resolved = FFprobeRunner.locate() {
            writeStandardOutput("\nresolved: \(resolved.path)\n")
        } else {
            writeStandardOutput("\nresolved: (not found)\n")
        }
    }

    private static func writeStandardOutput(_ string: String) {
        if let data = string.data(using: .utf8) {
            try? FileHandle.standardOutput.write(contentsOf: data)
        }
    }

    private static func writeStandardError(_ string: String) {
        if let data = string.data(using: .utf8) {
            try? FileHandle.standardError.write(contentsOf: data)
        }
    }
}
