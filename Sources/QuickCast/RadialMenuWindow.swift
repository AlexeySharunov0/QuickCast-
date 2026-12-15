import AppKit

/// A borderless, non-activating, mouse-transparent panel used to present the ring under
/// the cursor. It never steals focus from an in-progress drag.
final class RadialMenuWindow: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(
                origin: .zero,
                size: NSSize(width: RadialLayout.canvas, height: RadialLayout.canvas)
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
    }

    func positionCenter(at point: CGPoint) {
        let size = frame.size
        setFrameOrigin(NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
    }
}
