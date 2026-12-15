import AppKit
import SwiftUI

/// A transient, non-interactive status toast shown near the bottom of the screen.
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var timer: Timer?

    func show(_ text: String) {
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 46),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            self.panel = panel
        }
        guard let panel else { return }

        panel.contentView = NSHostingView(rootView: ToastView(text: text))
        let width = min(460, max(240, CGFloat(text.count) * 9 + 64))
        panel.setContentSize(NSSize(width: width, height: 46))
        positionBottomCenter(panel)
        panel.orderFrontRegardless()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.panel?.orderOut(nil)
            }
        }
    }

    private func positionBottomCenter(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 40))
    }
}

private struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
    }
}
