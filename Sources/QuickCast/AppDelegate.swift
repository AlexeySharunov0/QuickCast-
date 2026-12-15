import AppKit
import Combine
import QuickCastCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?
    private var inputMonitor: GlobalInputMonitor?
    private var overlay: OverlayController?
    private var dispatcher: ActionDispatcher?
    private var settingsController: SettingsWindowController?
    private var welcomeController: WelcomeWindowController?
    private var permissionTimer: Timer?
    private var toastController: ToastController?
    private var monitorStarted = false
    private var cancellables = Set<AnyCancellable>()

    private static let welcomedKey = "quickcast.welcomed"

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SettingsStore.shared
        applyAppearance(SettingsStore.shared.theme)

        // Hidden CLI entry points used for development and visual verification.
        if handleCommandLine() { return }

        QCLog.log("launch: trusted=\(PermissionManager.isTrusted)")

        let dispatcher = ActionDispatcher()
        self.dispatcher = dispatcher
        let overlay = OverlayController(dispatcher: dispatcher)
        self.overlay = overlay
        self.menuBar = MenuBarController(
            overlay: overlay,
            dispatcher: dispatcher,
            onOpenSettings: { [weak self] in self?.openSettings() },
            onOpenWelcome: { [weak self] in self?.openWelcome() },
            onOpenAccessibility: { [weak self] in self?.checkAccessibility() }
        )
        let monitor = GlobalInputMonitor(
            onStateChange: { [weak overlay] state in
                overlay?.handle(input: state)
            },
            onKeyDown: { [weak overlay] code in
                overlay?.handleKey(code: code)
            }
        )
        self.inputMonitor = monitor
        startMonitorIfPermitted(announce: false)
        startPermissionWatcher()
        PermissionManager.requestAllOnFirstLaunch()
        ClipboardController.shared.start()
        registerGlobalHotKey()

        if !UserDefaults.standard.bool(forKey: Self.welcomedKey) {
            UserDefaults.standard.set(true, forKey: Self.welcomedKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.openWelcome()
            }
        }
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

    func openWelcome() {
        if welcomeController == nil {
            welcomeController = WelcomeWindowController()
        }
        welcomeController?.show()
    }

    func checkAccessibility() {
        if PermissionManager.isTrusted {
            notify("Accessibility access is granted — QuickCast is active")
        } else {
            PermissionManager.requestAccessibilityPrompt()
            PermissionManager.openAccessibilitySettings()
            notify("Enable QuickCast in Accessibility, then come back")
        }
    }

    private func startMonitorIfPermitted(announce: Bool) {
        guard let monitor = inputMonitor, !monitor.isRunning, PermissionManager.isTrusted else { return }
        guard monitor.start() else { return }
        let firstTime = !monitorStarted
        monitorStarted = true
        QCLog.log("monitor started (firstTime=\(firstTime))")
        if announce, firstTime {
            notify("QuickCast is active — drag a file and hold ⌥ Option")
        }
    }

    private func startPermissionWatcher() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.startMonitorIfPermitted(announce: true)
            }
        }
    }

    private func notify(_ text: String) {
        if toastController == nil { toastController = ToastController() }
        toastController?.show(text)
    }

    private func registerGlobalHotKey() {
        SettingsStore.shared.$hotKey
            .receive(on: DispatchQueue.main)
            .sink { [weak self] preset in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    HotKeyManager.shared.register(preset: preset) { [weak self] in
                        self?.overlay?.showQuickTools(at: NSEvent.mouseLocation)
                    }
                }
            }
            .store(in: &cancellables)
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

        if args.contains("--check-permission") {
            print("AXIsProcessTrusted=\(PermissionManager.isTrusted)")
            exit(0)
        }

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
