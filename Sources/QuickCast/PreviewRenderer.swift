import AppKit
import SwiftUI
import QuickCastCore

/// Headless rendering of the radial menu for visual verification and iteration. Invoked
/// via the `--render-preview` command-line flag; not part of normal app flow.
@MainActor
enum PreviewRenderer {
    static func renderAll(to output: URL, style: RingVisualStyle) {
        SettingsStore.shared.ringStyle = style
        let directory = output.deletingLastPathComponent()
        let base = output.deletingPathExtension().lastPathComponent
        let quickURL = directory.appendingPathComponent("\(base)-quick.png")
        let imageURL = directory.appendingPathComponent("\(base)-image.png")

        writePNG(makeImage(ring: RingCatalog.quickTools, hovered: 2), to: quickURL)
        writePNG(makeImage(ring: RingCatalog.ring(for: .image), hovered: 0), to: imageURL)
    }

    private static func makeImage(ring: RingDefinition, hovered: Int?) -> NSImage? {
        let state = OverlayState()
        state.isPresented = true
        state.previewMode = true
        state.ring = ring
        state.center = CGPoint(x: RadialLayout.canvas / 2, y: RadialLayout.canvas / 2)
        state.hoveredIndex = hovered

        let view = RadialMenuView(state: state, onSelect: { _ in })
            .frame(width: RadialLayout.canvas, height: RadialLayout.canvas)

        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: RadialLayout.canvas, height: RadialLayout.canvas)
        renderer.scale = 2
        return renderer.nsImage
    }

    private static func writePNG(_ image: NSImage?, to url: URL) {
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            print("preview: no image produced for \(url.lastPathComponent)")
            return
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
            print("preview: wrote \(url.path)")
        }
    }
}
