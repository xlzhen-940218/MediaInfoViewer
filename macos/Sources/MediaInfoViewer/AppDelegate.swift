import AppKit
import MediaInfoCore

/// Paths supplied on the command line with `--gui`.
enum StartupConfiguration {
    static var initialPaths: [URL] = []
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let ffprobePathDefaultsKey = "FFprobePath"

    private var windowController: MainWindowController?
    private var scanner: MediaScanner?
    private var pendingOpenURLs: [URL] = []
    private var didFinishLaunching = false
    private var didPromptForFFprobe = false

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true

        applyApplicationIcon()

        let controller = MainWindowController()
        windowController = controller

        configureScanner()
        buildMenu()

        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            controller.importURLs(urls)
        } else if !StartupConfiguration.initialPaths.isEmpty {
            controller.importURLs(StartupConfiguration.initialPaths)
        } else {
            let currentDirectory = URL(
                fileURLWithPath: FileManager.default.currentDirectoryPath
            ).standardizedFileURL

            if currentDirectory.path != "/" {
                controller.importURLs([currentDirectory])
            } else {
                // Launched from Finder/LaunchServices: the working directory is
                // "/" and scanning it would be pointless.
                controller.showIdleState()
            }
        }

        if scanner == nil {
            controller.showMissingFFprobeState()
            DispatchQueue.main.async { [weak self] in
                self?.promptForMissingFFprobeIfNeeded()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        scanner?.cancel()
    }

    /// Load the bundled icns explicitly so the Dock and About panel show the
    /// branded icon even when the app is launched from a terminal build or
    /// LaunchServices has a stale icon cache.
    private func applyApplicationIcon() {
        guard let iconPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
              let icon = NSImage(contentsOfFile: iconPath) else {
            return
        }
        NSApp.applicationIconImage = icon
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let fileURLs = urls.filter(\.isFileURL)
        guard !fileURLs.isEmpty else { return }

        if didFinishLaunching, let windowController {
            windowController.importURLs(fileURLs, clear: true)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            pendingOpenURLs.append(contentsOf: fileURLs)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            windowController?.showWindow(nil)
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - ffprobe

    private func configureScanner(preferredURL: URL? = nil) {
        // A scan belonging to an older scanner must not leak rows into the new
        // list when ffprobe is re-selected while a scan is still running.
        scanner?.cancel()
        var runner: FFprobeRunner?

        if let preferredURL {
            runner = try? FFprobeRunner(executableURL: preferredURL)
        }

        if runner == nil,
           let savedPath = UserDefaults.standard.string(
               forKey: Self.ffprobePathDefaultsKey
           ),
           !savedPath.isEmpty {
            runner = try? FFprobeRunner(
                executableURL: URL(fileURLWithPath: savedPath)
            )
        }

        if runner == nil {
            runner = try? FFprobeRunner()
        }

        guard let runner else {
            scanner = nil
            windowController?.scanner = nil
            windowController?.applyFFprobeURL(nil)
            return
        }

        let probeRunner = runner
        scanner = MediaScanner { url in
            probeRunner.mediaInfo(fileAt: url)
        }
        windowController?.scanner = scanner
        windowController?.applyFFprobeURL(runner.executableURL)
    }

    private func promptForMissingFFprobeIfNeeded() {
        guard scanner == nil, !didPromptForFFprobe else { return }
        didPromptForFFprobe = true

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "ffprobe Not Found"
        alert.informativeText = """
        Media Info Viewer uses ffprobe, part of FFmpeg, to read audio and video \
        metadata.

        Install FFmpeg with “brew install ffmpeg”, place ffprobe in the app’s \
        Resources folder, or choose the executable manually.
        """
        alert.addButton(withTitle: "Locate ffprobe…")
        alert.addButton(withTitle: "Open FFmpeg Website")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            chooseFFprobe()
        case .alertSecondButtonReturn:
            openFFmpegWebsite()
        default:
            break
        }
    }

    @objc private func chooseFFprobeFromMenu(_ sender: Any?) {
        chooseFFprobe()
    }

    private func chooseFFprobe() {
        let panel = NSOpenPanel()
        panel.title = "Choose ffprobe"
        panel.message = "Select the ffprobe executable (usually /opt/homebrew/bin/ffprobe or /usr/local/bin/ffprobe)."
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
            .map(URL.init(fileURLWithPath:))
            .first { FileManager.default.fileExists(atPath: $0.path) }

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        guard FFprobeRunner.isFFprobe(at: selectedURL) else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "That is not ffprobe"
            alert.informativeText = """
            “\(selectedURL.lastPathComponent)” is not an executable ffprobe \
            binary. Choose the ffprobe file itself, not its folder or ffmpeg.
            """
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }

        UserDefaults.standard.set(selectedURL.path, forKey: Self.ffprobePathDefaultsKey)
        didPromptForFFprobe = false
        configureScanner(preferredURL: selectedURL)

        guard scanner != nil else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not use ffprobe"
            alert.informativeText = "The selected executable could not be started."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }

        windowController?.rescan(nil)
    }

    @objc private func openFFmpegWebsite(_ sender: Any?) {
        openFFmpegWebsite()
    }

    private func openFFmpegWebsite() {
        if let url = URL(string: "https://ffmpeg.org/download.html") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showFFprobeHelp(_ sender: Any?) {
        let currentPath = windowController?.ffprobeURL?.path ?? "not found"
        let alert = NSAlert()
        alert.messageText = "ffprobe Setup"
        alert.informativeText = """
        Media Info Viewer does not link any media parsing library. It runs the \
        external ffprobe binary, just like the Windows and Linux builds.

        Current ffprobe: \(currentPath)

        Search order:
        1. $MEDIAINFOVIEWER_FFPROBE
        2. MediaInfoViewer.app/Contents/Resources/ffprobe
        3. ffprobe next to the executable
        4. ./ffprobe in the current folder
        5. PATH, /opt/homebrew/bin, /usr/local/bin, /opt/local/bin, /usr/bin
        """
        alert.addButton(withTitle: "Locate ffprobe…")
        alert.addButton(withTitle: "Open FFmpeg Website")
        alert.addButton(withTitle: "OK")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            chooseFFprobe()
        case .alertSecondButtonReturn:
            openFFmpegWebsite()
        default:
            break
        }
    }

    // MARK: - About

    @objc private func showAbout(_ sender: Any?) {
        let credits = NSAttributedString(
            string: """
            A native AppKit port of MediaInfoViewer.

            Reads media parameters with the external ffprobe (FFmpeg) and copies \
            selected rows as TSV for Excel or Numbers.

            \(AppInfo.copyright)
            """,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )

        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: AppInfo.displayName,
            .applicationVersion: AppInfo.version,
            .version: "Build \(AppInfo.build)",
            .credits: credits,
        ]

        if let icon = NSApp.applicationIconImage {
            options[.applicationIcon] = icon
        }

        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    // MARK: - Menu

    private func buildMenu() {
        guard let windowController else { return }

        let mainMenu = NSMenu(title: "Main Menu")

        // Application menu ---------------------------------------------------
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: AppInfo.displayName)
        appMenuItem.submenu = appMenu

        appMenu.addItem(
            menuItem(
                "About \(AppInfo.displayName)",
                action: #selector(showAbout(_:)),
                target: self
            )
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem(
                "Locate ffprobe…",
                action: #selector(chooseFFprobeFromMenu(_:)),
                target: self
            )
        )
        appMenu.addItem(.separator())

        let servicesMenu = NSMenu(title: "Services")
        NSApp.servicesMenu = servicesMenu
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)

        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem(
                "Hide \(AppInfo.displayName)",
                action: #selector(NSApplication.hide(_:)),
                key: "h",
                target: NSApp
            )
        )
        appMenu.addItem(
            menuItem(
                "Hide Others",
                action: #selector(NSApplication.hideOtherApplications(_:)),
                key: "h",
                modifiers: [.command, .option],
                target: NSApp
            )
        )
        appMenu.addItem(
            menuItem(
                "Show All",
                action: #selector(NSApplication.unhideAllApplications(_:)),
                target: NSApp
            )
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem(
                "Quit \(AppInfo.displayName)",
                action: #selector(NSApplication.terminate(_:)),
                key: "q",
                target: NSApp
            )
        )

        // File menu ----------------------------------------------------------
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        fileMenu.addItem(
            menuItem(
                "Open…",
                action: #selector(MainWindowController.openDocument(_:)),
                key: "o",
                target: windowController
            )
        )
        fileMenu.addItem(
            menuItem(
                "Rescan",
                action: #selector(MainWindowController.rescan(_:)),
                key: "r",
                target: windowController
            )
        )
        fileMenu.addItem(.separator())
        fileMenu.addItem(
            menuItem(
                "Close",
                action: #selector(MainWindowController.closeWindow(_:)),
                key: "w",
                target: windowController
            )
        )

        // Edit menu ----------------------------------------------------------
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu

        editMenu.addItem(
            menuItem(
                "Copy",
                action: #selector(MainWindowController.copySelection(_:)),
                key: "c",
                target: windowController
            )
        )
        editMenu.addItem(
            menuItem(
                "Copy File Path",
                action: #selector(MainWindowController.copyFilePaths(_:)),
                key: "c",
                modifiers: [.command, .shift],
                target: windowController
            )
        )
        editMenu.addItem(
            menuItem(
                "Reveal in Finder",
                action: #selector(MainWindowController.revealSelection(_:)),
                target: windowController
            )
        )
        editMenu.addItem(.separator())
        editMenu.addItem(
            menuItem(
                "Select All",
                action: #selector(MainWindowController.selectAllRows(_:)),
                key: "a",
                target: windowController
            )
        )

        // View menu ----------------------------------------------------------
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu
        viewMenu.addItem(
            menuItem(
                "Enter Full Screen",
                action: #selector(NSWindow.toggleFullScreen(_:)),
                key: "f",
                modifiers: [.command, .control]
            )
        )

        // Window menu --------------------------------------------------------
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        windowMenu.addItem(
            menuItem(
                "Minimize",
                action: #selector(NSWindow.performMiniaturize(_:)),
                key: "m"
            )
        )
        windowMenu.addItem(
            menuItem(
                "Zoom",
                action: #selector(NSWindow.performZoom(_:))
            )
        )
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            menuItem(
                "Bring All to Front",
                action: #selector(NSApplication.arrangeInFront(_:)),
                target: NSApp
            )
        )

        // Help menu ----------------------------------------------------------
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu
        NSApp.helpMenu = helpMenu

        helpMenu.addItem(
            menuItem(
                "ffprobe Setup…",
                action: #selector(showFFprobeHelp(_:)),
                target: self
            )
        )
        helpMenu.addItem(
            menuItem(
                "FFmpeg Download Page",
                action: #selector(openFFmpegWebsite(_:)),
                target: self
            )
        )

        NSApp.mainMenu = mainMenu
    }

    private func menuItem(
        _ title: String,
        action: Selector?,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = [.command],
        target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty {
            item.keyEquivalentModifierMask = modifiers
        }
        item.target = target
        return item
    }
}
