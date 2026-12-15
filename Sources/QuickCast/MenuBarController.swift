import AppKit

/// The menu-bar (status bar) item and its dropdown menu.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let overlay: OverlayController
    private let onOpenSettings: () -> Void

    init(overlay: OverlayController, onOpenSettings: @escaping () -> Void) {
        self.overlay = overlay
        self.onOpenSettings = onOpenSettings

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "command.circle",
                accessibilityDescription: "QuickCast"
            )
            button.image?.isTemplate = true
            button.toolTip = "QuickCast"
        }

        let menu = NSMenu()
        let quick = NSMenuItem(title: "Open Quick Tools", action: #selector(openQuickTools), keyEquivalent: "")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        let quit = NSMenuItem(title: "Quit QuickCast", action: #selector(quit), keyEquivalent: "q")
        for item in [quick, settings, quit] { item.target = self }

        menu.addItem(quick)
        menu.addItem(.separator())
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func openQuickTools() {
        overlay.showQuickTools(at: NSEvent.mouseLocation)
    }

    @objc private func openSettings() {
        onOpenSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
