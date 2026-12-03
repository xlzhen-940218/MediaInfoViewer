import AppKit

protocol DropContainerViewDelegate: AnyObject {
    func dropContainerView(_ view: DropContainerView, didReceiveFileURLs urls: [URL])
}

/// Content view that accepts file/folder drops across the whole window.
///
/// Keeping the drop target on the container (instead of the table view) means
/// dropping onto the empty-state hint or the status bar works too.
final class DropContainerView: NSView {
    weak var dropDelegate: DropContainerViewDelegate?

    /// Called when the drag highlight should be shown/hidden. The actual
    /// drawing lives in `DragHighlightView`, which sits above the table and
    /// status bar; drawing here would be covered by those subviews.
    var dragStateDidChange: ((Bool) -> Void)?

    private var isDragHighlighted = false {
        didSet {
            if isDragHighlighted != oldValue {
                dragStateDidChange?(isDragHighlighted)
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    private func fileURLs(from sender: NSDraggingInfo) -> [URL] {
        let pasteboard = sender.draggingPasteboard
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) ?? []

        return objects.compactMap { object in
            guard let nsURL = object as? NSURL else { return nil }
            let url = nsURL as URL
            return url.isFileURL ? url : nil
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(from: sender).isEmpty else { return [] }
        isDragHighlighted = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragHighlighted = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !fileURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        isDragHighlighted = false

        guard !urls.isEmpty else { return false }
        dropDelegate?.dropContainerView(self, didReceiveFileURLs: urls)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        isDragHighlighted = false
    }

}
