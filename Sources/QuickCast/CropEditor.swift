import AppKit
import SwiftUI

/// Presents an interactive crop editor and returns the chosen normalized rectangle
/// (top-left origin, 0...1).
@MainActor
final class CropEditorController: NSWindowController, NSWindowDelegate {
    private var completion: ((CGRect?) -> Void)?
    private var finished = false
    private static var active: CropEditorController?

    init(image: NSImage, completion: @escaping (CGRect?) -> Void) {
        self.completion = completion
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Crop"
        super.init(window: window)
        window.delegate = self
        let view = CropEditorView(image: image) { [weak self] rect in
            self?.finish(rect)
        } onCancel: { [weak self] in
            self?.finish(nil)
        }
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func requestRect(for image: NSImage) async -> CGRect? {
        await withCheckedContinuation { continuation in
            let controller = CropEditorController(image: image) { rect in
                continuation.resume(returning: rect)
            }
            controller.present()
        }
    }

    func present() {
        Self.active = self
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish(_ rect: CGRect?) {
        guard !finished else { return }
        finished = true
        let callback = completion
        completion = nil
        window?.close()
        NSApp.setActivationPolicy(.accessory)
        Self.active = nil
        callback?(rect)
    }

    func windowWillClose(_ notification: Notification) {
        finish(nil)
    }
}

struct CropEditorView: View {
    let image: NSImage
    let onCrop: (CGRect) -> Void
    let onCancel: () -> Void

    @State private var rect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    @State private var moveStart: (rect: CGRect, origin: CGPoint)?
    @State private var resizeStart: (rect: CGRect, origin: CGPoint)?

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let fitted = fitRect(imageSize: image.size, in: geo.size)
                let crop = viewRect(rect, fitted: fitted)
                ZStack {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: fitted.width, height: fitted.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)

                    Rectangle()
                        .fill(Color.black.opacity(0.45))
                        .mask(holeMask(full: CGRect(origin: .zero, size: geo.size), hole: crop))

                    Rectangle()
                        .stroke(Color.white, lineWidth: 2)
                        .frame(width: crop.width, height: crop.height)
                        .position(x: crop.midX, y: crop.midY)
                        .gesture(moveGesture(fitted: fitted))

                    Circle()
                        .fill(Color.white)
                        .frame(width: 22, height: 22)
                        .position(x: crop.maxX, y: crop.maxY)
                        .gesture(resizeGesture(fitted: fitted))
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Crop") { onCrop(rect) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom])
        }
    }

    private func moveGesture(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if moveStart == nil { moveStart = (rect, value.startLocation) }
                guard let start = moveStart else { return }
                let dx = (value.location.x - start.origin.x) / fitted.width
                let dy = (value.location.y - start.origin.y) / fitted.height
                rect = clamp(start.rect.offsetBy(dx: dx, dy: dy))
            }
            .onEnded { _ in moveStart = nil }
    }

    private func resizeGesture(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if resizeStart == nil { resizeStart = (rect, value.startLocation) }
                guard let start = resizeStart else { return }
                let dx = (value.location.x - start.origin.x) / fitted.width
                let dy = (value.location.y - start.origin.y) / fitted.height
                let width = max(0.05, start.rect.width + dx)
                let height = max(0.05, start.rect.height + dy)
                rect = clamp(CGRect(x: start.rect.minX, y: start.rect.minY, width: width, height: height))
            }
            .onEnded { _ in resizeStart = nil }
    }

    private func viewRect(_ r: CGRect, fitted: CGRect) -> CGRect {
        CGRect(
            x: fitted.minX + r.minX * fitted.width,
            y: fitted.minY + r.minY * fitted.height,
            width: r.width * fitted.width,
            height: r.height * fitted.height
        )
    }

    private func clamp(_ r: CGRect) -> CGRect {
        var result = r
        result.origin.x = max(0, min(result.origin.x, 1 - result.width))
        result.origin.y = max(0, min(result.origin.y, 1 - result.height))
        result.size.width = min(1, result.width)
        result.size.height = min(1, result.height)
        return result
    }

    private func fitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: container) }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(x: (container.width - width) / 2, y: (container.height - height) / 2, width: width, height: height)
    }

    private func holeMask(full: CGRect, hole: CGRect) -> some View {
        Path { path in
            path.addRect(full)
            path.addRect(hole)
        }
        .fill(style: FillStyle(eoFill: true))
    }
}
