import AppKit

/// Transparent overlay used to show the drop highlight above the table and
/// status bar. It never participates in hit testing, so drag destination
/// lookup still reaches `DropContainerView` underneath.
final class DragHighlightView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let highlightRect = bounds.insetBy(dx: 5, dy: 5)
        guard highlightRect.width > 0, highlightRect.height > 0 else { return }

        let path = NSBezierPath(
            roundedRect: highlightRect,
            xRadius: 10,
            yRadius: 10
        )
        path.lineWidth = 2
        path.setLineDash([7, 5], count: 2, phase: 0)

        NSColor.controlAccentColor.withAlphaComponent(0.05).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        path.stroke()
    }
}
