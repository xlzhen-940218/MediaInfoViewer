import AppKit
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

switch LaunchArguments.parse(arguments) {
case .help:
    print(LaunchArguments.helpText)
    exit(0)

case .version:
    print("Media Info Viewer \(AppInfo.version) (build \(AppInfo.build))")
    exit(0)

case .diagnoseFFprobe:
    CLI.diagnoseFFprobe()
    exit(0)

case let .failure(message):
    FileHandle.standardError.write(Data(("MediaInfoViewer: " + message + "\n\n").utf8))
    FileHandle.standardError.write(Data((LaunchArguments.helpText + "\n").utf8))
    exit(2)

case let .cli(paths):
    exit(CLI.run(paths: paths))

case let .gui(paths):
    StartupConfiguration.initialPaths = paths

    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.regular)
    application.run()
}
