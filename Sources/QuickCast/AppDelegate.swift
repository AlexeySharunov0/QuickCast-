import AppKit
import QuickCastCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?
    private var inputMonitor: GlobalInputMonitor?
    private var overlay: OverlayController?
    private var dispatcher: ActionDispatcher?
    private var settingsController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SettingsStore.shared
        applyAppearance(SettingsStore.shared.theme)

        // Hidden CLI entry points used for development and visual verification.
        if handleCommandLine() { return }

        let dispatcher = ActionDispatcher()
        self.dispatcher = dispatcher
        let overlay = OverlayController(dispatcher: dispatcher)
        self.overlay = overlay
        self.menuBar = MenuBarController(
            overlay: overlay,
            onOpenSettings: { [weak self] in self?.openSettings() }
        )
        let monitor = GlobalInputMonitor { [weak overlay] state in
            overlay?.handle(input: state)
        }
        self.inputMonitor = monitor
        monitor.start()

        PermissionManager.ensureAccessibilityIfNeeded()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.show()
    }

    private func applyAppearance(_ theme: AppTheme) {
        switch theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Command line (development helpers)

    /// Handles developer-only CLI flags. Returns `true` when normal startup should be
    /// skipped (e.g. for headless preview rendering).
    private func handleCommandLine() -> Bool {
        let args = CommandLine.arguments
        guard let flagIndex = args.firstIndex(of: "--render-preview") else { return false }

        let output = args.indices.contains(flagIndex + 1) ? args[flagIndex + 1] : "/tmp/quickcast-preview.png"
        var style = RingVisualStyle.glass
        if let styleIndex = args.firstIndex(of: "--style"),
           args.indices.contains(styleIndex + 1),
           let parsed = RingVisualStyle(rawValue: args[styleIndex + 1]) {
            style = parsed
        }
        let outputURL = URL(fileURLWithPath: output)
        PreviewRenderer.renderAll(to: outputURL, style: style)
        exit(0)
    }
}
