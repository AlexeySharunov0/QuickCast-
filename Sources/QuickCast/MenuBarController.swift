import AppKit

/// The menu-bar (status bar) item and its dropdown menu.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let overlay: OverlayController
    private let onOpenSettings: () -> Void
    private let onOpenWelcome: () -> Void
    private let onOpenAccessibility: () -> Void

    init(
        overlay: OverlayController,
        onOpenSettings: @escaping () -> Void,
        onOpenWelcome: @escaping () -> Void,
        onOpenAccessibility: @escaping () -> Void
    ) {
        self.overlay = overlay
        self.onOpenSettings = onOpenSettings
        self.onOpenWelcome = onOpenWelcome
        self.onOpenAccessibility = onOpenAccessibility

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "command.circle",
                accessibilityDescription: "QuickCast"
            )
            button.image?.isTemplate = true
            button.toolTip = "QuickCast — drag a file and hold ⌥"
        }

        let menu = NSMenu()
        let quick = NSMenuItem(title: "Open Quick Tools", action: #selector(openQuickTools), keyEquivalent: "")
        let howTo = NSMenuItem(title: "How to Use…", action: #selector(openWelcome), keyEquivalent: "")
        let access = NSMenuItem(title: "Accessibility Access…", action: #selector(checkAccessibility), keyEquivalent: "")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        let quit = NSMenuItem(title: "Quit QuickCast", action: #selector(quit), keyEquivalent: "q")
        for item in [quick, howTo, access, settings, quit] { item.target = self }

        menu.addItem(quick)
        menu.addItem(howTo)
        menu.addItem(access)
        menu.addItem(.separator())
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func openQuickTools() {
        overlay.showQuickTools(at: NSEvent.mouseLocation)
    }

    @objc private func openWelcome() {
        onOpenWelcome()
    }

    @objc private func checkAccessibility() {
        onOpenAccessibility()
    }

    @objc private func openSettings() {
        onOpenSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
