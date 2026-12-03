import AppKit
import MediaInfoCore

final class MainWindowController: NSWindowController {
    static let defaultTitle = "Media Info Viewer"
    private static let defaultSubtitle = "Multi-select copy · Smart M3U8 skip"
    private static let defaultHint = "or press ⌘O to choose files and folders"

    /// Set by `AppDelegate` after ffprobe has been resolved.
    var scanner: MediaScanner?
    var ffprobeURL: URL? {
        didSet {
            statusLabel.toolTip = ffprobeURL.map { "ffprobe: \($0.path)" }
                ?? "ffprobe was not found"
        }
    }

    private struct Row {
        let info: MediaInfo
        let url: URL
    }

    private let containerView = DropContainerView()
    private let tableView = MediaTableView()
    private let scrollView = NSScrollView()
    private let statusBar = NSVisualEffectView()
    private let spinner = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "Ready")
    private let shortcutLabel = NSTextField(labelWithString: "⌘C Copy    ⌘O Open")
    private let emptyStateStack = NSStackView()
    private let emptySubtitleLabel = NSTextField(
        wrappingLabelWithString: MainWindowController.defaultHint
    )
    private let dragOverlay = DragHighlightView()

    private var rows: [Row] = []
    private var lastScanInputs: [URL] = []
    private var isScanning = false
    private var restoreTitleWorkItem: DispatchWorkItem?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        super.init(window: window)

        window.title = Self.defaultTitle
        window.subtitle = Self.defaultSubtitle
        window.minSize = NSSize(width: 760, height: 320)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.initialFirstResponder = tableView

        buildInterface()

        if !window.setFrameAutosaveName("MediaInfoViewerMainWindow") {
            window.center()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Interface

    private func buildInterface() {
        guard let window else { return }

        containerView.dropDelegate = self
        window.contentView = containerView

        buildTable()
        buildStatusBar()
        buildEmptyState()

        containerView.addSubview(scrollView)
        containerView.addSubview(emptyStateStack)
        containerView.addSubview(statusBar)
        containerView.addSubview(dragOverlay)

        dragOverlay.translatesAutoresizingMaskIntoConstraints = false
        dragOverlay.isHidden = true
        containerView.dragStateDidChange = { [weak self] highlighted in
            self?.dragOverlay.isHidden = !highlighted
        }

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 30),

            emptyStateStack.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyStateStack.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            emptyStateStack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),

            dragOverlay.topAnchor.constraint(equalTo: containerView.topAnchor),
            dragOverlay.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            dragOverlay.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            dragOverlay.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])

        emptyStateStack.isHidden = false
    }

    private func buildTable() {
        let columnWidths: [CGFloat] = [220, 80, 90, 110, 180, 110, 100]

        for (index, title) in MediaInfo.columnTitles.enumerated() {
            let column = NSTableColumn(
                identifier: NSUserInterfaceItemIdentifier("column-\(index)")
            )
            column.title = title
            column.width = columnWidths[index]
            column.minWidth = index == 0 ? 120 : 60
            tableView.addTableColumn(column)
        }

        tableView.headerView = NSTableHeaderView()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.gridStyleMask = []
        tableView.rowHeight = 22
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.allowsColumnSelection = false
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.selectionHighlightStyle = .regular
        if #available(macOS 11.0, *) {
            tableView.style = .fullWidth
        }
        tableView.autosaveTableColumns = true
        tableView.autosaveName = "MediaInfoViewerColumns"

        tableView.menu = makeContextMenu()

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        tableView.autoresizingMask = [.width]
        tableView.frame = NSRect(x: 0, y: 0, width: 900, height: 400)
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = true

        let copy = NSMenuItem(
            title: "Copy",
            action: #selector(copySelection(_:)),
            keyEquivalent: ""
        )
        copy.target = self
        menu.addItem(copy)

        let copyPaths = NSMenuItem(
            title: "Copy File Path",
            action: #selector(copyFilePaths(_:)),
            keyEquivalent: ""
        )
        copyPaths.target = self
        menu.addItem(copyPaths)

        menu.addItem(.separator())

        let reveal = NSMenuItem(
            title: "Reveal in Finder",
            action: #selector(revealSelection(_:)),
            keyEquivalent: ""
        )
        reveal.target = self
        menu.addItem(reveal)

        return menu
    }

    private func buildStatusBar() {
        statusBar.material = .underWindowBackground
        statusBar.blendingMode = .withinWindow
        statusBar.state = .followsWindowActiveState
        statusBar.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        shortcutLabel.font = NSFont.systemFont(ofSize: 11)
        shortcutLabel.textColor = .tertiaryLabelColor
        shortcutLabel.alignment = .right
        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        shortcutLabel.setContentHuggingPriority(.required, for: .horizontal)

        statusBar.addSubview(separator)
        statusBar.addSubview(spinner)
        statusBar.addSubview(statusLabel)
        statusBar.addSubview(shortcutLabel)

        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: statusBar.topAnchor),
            separator.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor),

            spinner.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 12),
            spinner.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            spinner.widthAnchor.constraint(equalToConstant: 14),
            spinner.heightAnchor.constraint(equalToConstant: 14),

            statusLabel.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutLabel.leadingAnchor,
                constant: -12
            ),

            shortcutLabel.trailingAnchor.constraint(
                equalTo: statusBar.trailingAnchor,
                constant: -12
            ),
            shortcutLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])
    }

    private func buildEmptyState() {
        emptyStateStack.orientation = .vertical
        emptyStateStack.alignment = .centerX
        emptyStateStack.spacing = 8
        emptyStateStack.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = applicationIcon()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "Drop audio or video files here")
        titleLabel.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .labelColor

        emptySubtitleLabel.font = NSFont.systemFont(ofSize: 12)
        emptySubtitleLabel.textColor = .secondaryLabelColor
        emptySubtitleLabel.alignment = .center
        emptySubtitleLabel.maximumNumberOfLines = 2

        let chooseButton = NSButton(
            title: "Choose Files…",
            target: self,
            action: #selector(openDocument(_:))
        )
        chooseButton.bezelStyle = .rounded
        chooseButton.keyEquivalent = ""

        emptyStateStack.addArrangedSubview(iconView)
        emptyStateStack.addArrangedSubview(titleLabel)
        emptyStateStack.addArrangedSubview(emptySubtitleLabel)
        emptyStateStack.addArrangedSubview(chooseButton)
        emptyStateStack.setCustomSpacing(14, after: emptySubtitleLabel)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 72),
            iconView.heightAnchor.constraint(equalToConstant: 72),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            emptySubtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
        ])
    }

    private func applicationIcon() -> NSImage? {
        if let iconPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let image = NSImage(contentsOfFile: iconPath) {
            return image
        }
        return NSApp.applicationIconImage
    }

    // MARK: - Window

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
        window?.makeFirstResponder(tableView)
    }

    // MARK: - Scanning

    /// Replace the current list with the result of scanning `urls`.
    func importURLs(_ urls: [URL], clear: Bool = true) {
        let uniqueURLs = deduplicated(urls)
        guard !uniqueURLs.isEmpty else { return }

        lastScanInputs = uniqueURLs

        if clear {
            rows.removeAll(keepingCapacity: true)
            tableView.reloadData()
        }

        guard let scanner else {
            isScanning = false
            spinner.stopAnimation(nil)
            emptyStateStack.isHidden = false
            emptySubtitleLabel.stringValue =
                "Install FFmpeg, or choose ffprobe from the Media Info Viewer menu."
            statusLabel.stringValue = "ffprobe not found — install FFmpeg or choose it from the app menu."
            return
        }

        isScanning = true
        emptyStateStack.isHidden = true
        emptySubtitleLabel.stringValue = Self.defaultHint
        window?.title = Self.defaultTitle
        statusLabel.stringValue = "Scanning…"
        spinner.startAnimation(nil)

        scanner.scan(paths: uniqueURLs) { [weak self] event in
            // MediaScanner always delivers on the main queue.
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
    }

    private func handle(_ event: ScanEvent) {
        switch event {
        case let .started(total, _):
            guard isScanning else { return }
            if total == 0 {
                statusLabel.stringValue = "No files to scan."
            } else {
                statusLabel.stringValue =
                    "Scanning \(total) file\(total == 1 ? "" : "s")…"
            }
            emptyStateStack.isHidden = true

        case let .media(info, url):
            rows.append(Row(info: info, url: url))
            let insertedIndex = rows.count - 1
            tableView.insertRows(
                at: IndexSet(integer: insertedIndex),
                withAnimation: []
            )
            statusLabel.stringValue = "Scanning… \(rows.count) found"

        case let .finished(summary):
            finish(summary)
        }
    }

    private func finish(_ summary: ScanSummary) {
        isScanning = false
        spinner.stopAnimation(nil)
        emptySubtitleLabel.stringValue = Self.defaultHint

        var parts: [String] = []
        if summary.found == 0 {
            parts.append("No media files found")
        } else {
            parts.append("\(summary.found) media file\(summary.found == 1 ? "" : "s")")
        }

        if summary.ignored > 0 {
            parts.append("\(summary.ignored) ignored")
        }
        if summary.skippedSegments > 0 {
            parts.append(
                "\(summary.skippedSegments) HLS segment\(summary.skippedSegments == 1 ? "" : "s") skipped"
            )
        }
        if summary.missingPaths > 0 {
            parts.append(
                "\(summary.missingPaths) path\(summary.missingPaths == 1 ? "" : "s") missing"
            )
        }

        statusLabel.stringValue = parts.joined(separator: " · ")
        emptyStateStack.isHidden = !rows.isEmpty
        window?.title = Self.defaultTitle
    }

    func showMissingFFprobeState() {
        isScanning = false
        spinner.stopAnimation(nil)
        if rows.isEmpty {
            emptyStateStack.isHidden = false
            emptySubtitleLabel.stringValue =
                "Install FFmpeg, or choose ffprobe from the Media Info Viewer menu."
        }
        statusLabel.stringValue = "ffprobe not found — install FFmpeg or choose it from the app menu."
    }

    func showIdleState() {
        isScanning = false
        spinner.stopAnimation(nil)
        emptyStateStack.isHidden = !rows.isEmpty
        emptySubtitleLabel.stringValue = Self.defaultHint
        statusLabel.stringValue = "Drop files or press ⌘O to scan."
    }

    func applyFFprobeURL(_ url: URL?) {
        ffprobeURL = url
        if url == nil {
            showMissingFFprobeState()
        } else {
            emptySubtitleLabel.stringValue = Self.defaultHint
        }
    }

    private func deduplicated(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.compactMap { rawURL in
            let url = rawURL.standardizedFileURL
            guard seen.insert(url.path).inserted else { return nil }
            return url
        }
    }

    // MARK: - Actions

    @objc func closeWindow(_ sender: Any?) {
        window?.performClose(sender)
    }

    @objc func rescan(_ sender: Any?) {
        var inputs = lastScanInputs
        if inputs.isEmpty {
            let currentDirectory = URL(
                fileURLWithPath: FileManager.default.currentDirectoryPath
            ).standardizedFileURL
            if currentDirectory.path != "/" {
                inputs = [currentDirectory]
            }
        }

        guard !inputs.isEmpty else {
            NSSound.beep()
            statusLabel.stringValue = "Nothing to rescan — drop files or press ⌘O."
            return
        }

        importURLs(inputs, clear: true)
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Open Media Files"
        panel.message = "Choose media files or folders to scan. Non-media files are ignored."
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true

        if let window {
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK else { return }
                self?.importURLs(panel.urls, clear: true)
            }
        } else if panel.runModal() == .OK {
            importURLs(panel.urls, clear: true)
        }
    }

    @objc func copySelection(_ sender: Any?) {
        let selected = tableView.selectedRowIndexes
        guard !selected.isEmpty else { return }

        let text = selected.compactMap { index -> String? in
            guard index < rows.count else { return nil }
            return rows[index].info.tsvRow
        }.joined()

        guard !text.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            NSSound.beep()
            statusLabel.stringValue = "Could not write to the clipboard."
            return
        }

        flashTitle("✅ Successfully copied to clipboard!")
        statusLabel.stringValue =
            "Copied \(selected.count) row\(selected.count == 1 ? "" : "s") to the clipboard."
    }

    @objc func copyFilePaths(_ sender: Any?) {
        let selected = tableView.selectedRowIndexes
        guard !selected.isEmpty else { return }

        let paths = selected.compactMap { index -> String? in
            guard index < rows.count else { return nil }
            return rows[index].url.path
        }

        guard !paths.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(paths.joined(separator: "\n") + "\n", forType: .string) else {
            NSSound.beep()
            return
        }

        statusLabel.stringValue =
            "Copied \(paths.count) file path\(paths.count == 1 ? "" : "s")."
    }

    @objc func revealSelection(_ sender: Any?) {
        let selected = tableView.selectedRowIndexes
        guard !selected.isEmpty else { return }

        let urls = selected.compactMap { index -> URL? in
            guard index < rows.count else { return nil }
            return rows[index].url
        }

        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc func selectAllRows(_ sender: Any?) {
        guard !rows.isEmpty else { return }
        tableView.selectRowIndexes(
            IndexSet(integersIn: 0..<rows.count),
            byExtendingSelection: false
        )
    }

    private func flashTitle(_ title: String) {
        restoreTitleWorkItem?.cancel()
        window?.title = title

        let workItem = DispatchWorkItem { [weak self] in
            self?.window?.title = Self.defaultTitle
        }
        restoreTitleWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: workItem)
    }
}

// MARK: - Table data source & delegate

extension MainWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        guard let tableColumn,
              row < rows.count,
              let columnIndex = tableView.tableColumns.firstIndex(of: tableColumn)
        else {
            return nil
        }

        let identifier = NSUserInterfaceItemIdentifier("MediaInfoCell-\(columnIndex)")
        let cell: MediaCellView

        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? MediaCellView {
            cell = reused
        } else {
            cell = MediaCellView()
            cell.identifier = identifier

            let textField = NSTextField(labelWithString: "")
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.lineBreakMode = .byTruncatingTail
            textField.maximumNumberOfLines = 1

            let numericColumn = columnIndex >= 3
            textField.font = numericColumn
                ? NSFont.monospacedDigitSystemFont(
                    ofSize: NSFont.systemFontSize,
                    weight: .regular
                )
                : NSFont.systemFont(ofSize: NSFont.systemFontSize)

            cell.addSubview(textField)
            cell.textField = textField

            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }

        let value = rows[row].info.columns[columnIndex]
        cell.textField?.stringValue = value
        cell.textField?.toolTip = value
        return cell
    }
}

// MARK: - Selection validation

extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copySelection(_:)),
             #selector(copyFilePaths(_:)),
             #selector(revealSelection(_:)):
            return !tableView.selectedRowIndexes.isEmpty
        case #selector(selectAllRows(_:)):
            return !rows.isEmpty
        default:
            return true
        }
    }
}

// MARK: - Drag & drop

extension MainWindowController: DropContainerViewDelegate {
    func dropContainerView(_ view: DropContainerView, didReceiveFileURLs urls: [URL]) {
        importURLs(urls, clear: true)
    }
}

// MARK: - Cell

/// Keeps text readable on the accent-coloured selection background.
private final class MediaCellView: NSTableCellView {
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            switch backgroundStyle {
            case .emphasized:
                textField?.textColor = .alternateSelectedControlTextColor
            case .lowered, .raised:
                textField?.textColor = .selectedControlTextColor
            case .normal:
                textField?.textColor = .labelColor
            @unknown default:
                textField?.textColor = .labelColor
            }
        }
    }
}
