import AppKit
import Combine
import QuickCastCore

/// Observable view-state for the radial overlay. Lives on the main actor.
@MainActor
final class OverlayState: ObservableObject {
    @Published var isPresented = false
    @Published var ring: RingDefinition?
    @Published var center: CGPoint = .zero
    @Published var cursor: CGPoint = .zero
    @Published var hoveredIndex: Int?
    @Published var files: [URL] = []
    /// When true the view swaps translucent materials for solid fills so the UI can be
    /// rasterized headlessly (used by the `--render-preview` development command).
    @Published var previewMode = false

    func reset() {
        isPresented = false
        ring = nil
        files = []
        hoveredIndex = nil
    }
}
