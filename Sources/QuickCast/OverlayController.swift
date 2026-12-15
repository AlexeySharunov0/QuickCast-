import AppKit
import SwiftUI
import QuickCastCore

/// Coordinates the radial overlay's lifecycle: showing the correct ring at the cursor,
/// tracking hover, and committing the selected action when the trigger is released.
@MainActor
final class OverlayController {
    let state = OverlayState()
    private let window: RadialMenuWindow
    private let dispatcher: ActionDispatcher
    private var triggeredByDrag = false

    init(dispatcher: ActionDispatcher) {
        self.dispatcher = dispatcher
        self.window = RadialMenuWindow()
        let root = RadialMenuView(state: state) { [weak self] index in
            self?.commit(index: index)
        }
        window.contentView = NSHostingView(rootView: root)
    }

    func handle(input: GlobalInputMonitor.State) {
        state.cursor = input.cursor
        updateHover()

        let presented = state.isPresented

        if !presented {
            if input.option && input.mouseDown {
                let urls = Self.readDragPasteboard()
                if urls.isEmpty {
                    QCLog.log("option + mouse down, but drag pasteboard is empty")
                    return
                }
                showContextual(files: urls, at: input.cursor)
                triggeredByDrag = true
            } else if input.option && input.command && !input.mouseDown {
                QCLog.log("quick tools trigger")
                showQuickTools(at: input.cursor)
                triggeredByDrag = false
            }
            return
        }

        // Ring already presented — commit or dismiss based on trigger release.
        if triggeredByDrag {
            if !input.mouseDown {
                dismiss() // drag finished: the file was dropped normally
            } else if !input.option {
                commitHoveredOrDismiss()
            }
        } else {
            if !input.option || !input.command {
                commitHoveredOrDismiss()
            }
        }
    }

    private func updateHover() {
        guard state.isPresented, let ring = state.ring else { return }
        let angles = RingGeometry.segmentAngles(count: ring.items.count)
        state.hoveredIndex = RingGeometry.index(
            of: state.cursor,
            center: state.center,
            innerRadius: RadialLayout.innerRadius,
            outerRadius: RadialLayout.outerRadius,
            angles: angles
        )
    }

    func showContextual(files: [URL], at cursor: CGPoint) {
        let types = Set(files.map { FileTypeDetector.type(of: $0) })
        let type = types.count == 1 ? (types.first ?? .other) : .other
        QCLog.log("contextual ring: type=\(type.rawValue) files=\(files.count)")
        present(ring: RingCatalog.ring(for: type), files: files, at: cursor)
    }

    func showQuickTools(at cursor: CGPoint) {
        present(ring: RingCatalog.quickTools, files: [], at: cursor)
    }

    /// Handles arrow-key navigation and Enter/Escape while the ring is open.
    func handleKey(code: UInt16) {
        guard state.isPresented, let ring = state.ring else { return }
        switch code {
        case 123, 125: // left, down → previous
            moveSelection(by: -1)
        case 124, 126: // right, up → next
            moveSelection(by: 1)
        case 36, 76, 49: // return, keypad enter, space → commit
            if let index = state.hoveredIndex { commit(index: index) }
        case 53: // escape → dismiss
            dismiss()
        default:
            break
        }
    }

    private func moveSelection(by delta: Int) {
        guard let ring = state.ring, !ring.items.isEmpty else { return }
        let count = ring.items.count
        let current = state.hoveredIndex ?? 0
        state.hoveredIndex = (current + delta + count) % count
    }

    private func present(ring: RingDefinition, files: [URL], at cursor: CGPoint) {
        state.ring = ring
        state.files = files
        state.center = cursor
        state.cursor = cursor
        state.hoveredIndex = nil
        window.positionCenter(at: cursor)
        window.appearance = NSApp.appearance
        state.isPresented = true
        window.orderFrontRegardless()
        QCLog.log("ring presented: \(ring.title) items=\(ring.items.count) at=\(cursor)")
    }

    private func dismiss() {
        window.orderOut(nil)
        state.reset()
        triggeredByDrag = false
    }

    private func commitHoveredOrDismiss() {
        if let index = state.hoveredIndex, let item = state.ring?.items[index] {
            let files = state.files
            QCLog.log("commit: \(item.action.rawValue) files=\(files.count)")
            dismiss()
            Task { await dispatcher.perform(item.action, files: files) }
        } else {
            dismiss()
        }
    }

    private func commit(index: Int) {
        guard let item = state.ring?.items[index] else { return }
        let files = state.files
        QCLog.log("commit: \(item.action.rawValue) files=\(files.count)")
        dismiss()
        Task { await dispatcher.perform(item.action, files: files) }
    }

    /// Reads the file URLs currently being dragged, from the system drag pasteboard.
    static func readDragPasteboard() -> [URL] {
        let pasteboard = NSPasteboard(name: .drag)
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [NSURL] else {
            return []
        }
        return objects.map { $0 as URL }
    }
}
