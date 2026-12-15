import AppKit
import SwiftUI
import QuickCastCore

enum ImageMarkupMode {
    case crop, redact, annotate

    var title: String {
        switch self {
        case .crop: return L10n.string("Crop", ru: "Кадрировать")
        case .redact: return L10n.string("Redact Area", ru: "Закрасить")
        case .annotate: return L10n.string("Annotate", ru: "Подписать")
        }
    }

    var confirm: String {
        switch self {
        case .crop: return L10n.string("Crop", ru: "Обрезать")
        case .redact: return L10n.string("Redact", ru: "Закрасить")
        case .annotate: return L10n.string("Add", ru: "Добавить")
        }
    }
}

struct ImageMarkupResult {
    let rect: CGRect
    let text: String
}

/// Interactive editor: crop, redact or annotate with a top-left normalized rectangle.
@MainActor
final class CropEditorController: NSWindowController, NSWindowDelegate {
    private var completion: ((CGRect?) -> Void)?
    private var markupCompletion: ((ImageMarkupResult?) -> Void)?
    private var finished = false
    private static var active: CropEditorController?

    init(image: NSImage, mode: ImageMarkupMode = .crop, completion: @escaping (ImageMarkupResult?) -> Void) {
        self.markupCompletion = completion
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = mode.title
        super.init(window: window)
        window.delegate = self
        let view = CropEditorView(image: image, mode: mode) { [weak self] result in
            self?.finishMarkup(result)
        } onCancel: { [weak self] in
            self?.finishMarkup(nil)
        }
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
    }

    convenience init(image: NSImage, completion: @escaping (CGRect?) -> Void) {
        self.init(image: image, mode: .crop) { result in
            completion(result?.rect)
        }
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

    static func requestMarkup(for image: NSImage, mode: ImageMarkupMode) async -> ImageMarkupResult? {
        await withCheckedContinuation { continuation in
            let controller = CropEditorController(image: image, mode: mode) { result in
                continuation.resume(returning: result)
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
        finishMarkup(rect.map { ImageMarkupResult(rect: $0, text: "") })
    }

    private func finishMarkup(_ result: ImageMarkupResult?) {
        guard !finished else { return }
        finished = true
        let callback = completion
        let markup = markupCompletion
        completion = nil
        markupCompletion = nil
        window?.close()
        NSApp.setActivationPolicy(.accessory)
        Self.active = nil
        markup?(result)
        callback?(result?.rect)
    }

    func windowWillClose(_ notification: Notification) {
        finishMarkup(nil)
    }
}

struct CropEditorView: View {
    let image: NSImage
    var mode: ImageMarkupMode = .crop
    var onMarkup: ((ImageMarkupResult) -> Void)?
    let onCrop: (CGRect) -> Void
    let onCancel: () -> Void

    @State private var rect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    @State private var moveStart: (rect: CGRect, origin: CGPoint)?
    @State private var resizeStart: (rect: CGRect, origin: CGPoint)?
    @State private var annotation = ""

    init(image: NSImage, onCrop: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.image = image
        self.onCrop = onCrop
        self.onCancel = onCancel
    }

    init(image: NSImage, mode: ImageMarkupMode, onMarkup: @escaping (ImageMarkupResult) -> Void, onCancel: @escaping () -> Void) {
        self.image = image
        self.mode = mode
        self.onMarkup = onMarkup
        self.onCrop = { onMarkup(ImageMarkupResult(rect: $0, text: "")) }
        self.onCancel = onCancel
    }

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
                        .stroke(mode == .redact ? Color.red : Color.white, lineWidth: 2)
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
            if mode == .annotate {
                TextField(L10n.string("Text to draw", ru: "Текст"), text: $annotation)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
            }
            HStack {
                Spacer()
                Button(L10n.string("Cancel", ru: "Отмена"), action: onCancel)
                Button(mode.confirm) {
                    let result = ImageMarkupResult(rect: rect, text: annotation)
                    if let onMarkup {
                        onMarkup(result)
                    } else {
                        onCrop(rect)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(mode == .annotate && annotation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
