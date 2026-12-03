import AppKit

/// Table view with Finder-like contextual-menu behaviour: right-clicking an
/// unselected row selects it before the menu opens, so the menu always acts on
/// something visible.
final class MediaTableView: NSTableView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let clickedRow = row(at: point)

        if clickedRow >= 0, !selectedRowIndexes.contains(clickedRow) {
            selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
        }

        return super.menu(for: event)
    }
}
