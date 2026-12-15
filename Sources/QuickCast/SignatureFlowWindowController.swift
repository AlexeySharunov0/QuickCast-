import AppKit
import SwiftUI
import QuickCastCore

@MainActor
final class SignatureFlowWindowController: NSWindowController, NSWindowDelegate {
    var onFinish: ((URL?) -> Void)?
    private var finished = false

    init(pdfURL: URL) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign Document"
        window.minSize = NSSize(width: 820, height: 620)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        let root = SignatureFlowView(pdfURL: pdfURL) { [weak self] url in
            self?.finish(url)
        }
        window.contentViewController = NSHostingController(rootView: root)
        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let width = min(1000, max(820, visible.width - 120))
            let height = min(740, max(620, visible.height - 100))
            window.setContentSize(NSSize(width: width, height: height))
            window.center()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish(_ url: URL?) {
        guard !finished else { return }
        finished = true
        let callback = onFinish
        onFinish = nil
        window?.delegate = nil
        window?.close()
        let otherVisible = NSApp.windows.contains { window in
            window !== self.window && window.isVisible && window.styleMask.contains(.titled)
        }
        if !otherVisible { NSApp.setActivationPolicy(.accessory) }
        callback?(url)
    }

    func windowWillClose(_ notification: Notification) {
        finish(nil)
    }
}

@MainActor
enum SignatureFlowPresenter {
    private static var active: SignatureFlowWindowController?

    static func present(pdfURL: URL) async -> URL? {
        if let active { active.window?.performClose(nil) }
        return await withCheckedContinuation { continuation in
            let controller = SignatureFlowWindowController(pdfURL: pdfURL)
            controller.onFinish = { [weak controller] url in
                if active === controller { active = nil }
                continuation.resume(returning: url)
            }
            active = controller
            controller.show()
        }
    }
}
