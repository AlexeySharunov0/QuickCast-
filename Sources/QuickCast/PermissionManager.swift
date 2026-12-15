import AppKit
import ApplicationServices

/// Accessibility (and related) permission helpers. Detecting the Option key while a
/// drag is in progress requires the Accessibility trust grant, which this type checks
/// and onboards.
enum PermissionManager {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func ensureAccessibilityIfNeeded() {
        guard !AXIsProcessTrusted() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            promptForAccessibility()
        }
    }

    static func promptForAccessibility() {
        let alert = NSAlert()
        alert.messageText = "QuickCast needs Accessibility access"
        alert.informativeText = """
        QuickCast detects the ⌥ Option key while you drag a file so the right tools can \
        appear under your cursor. Nothing you drag is ever uploaded or shared.

        Open System Settings, enable “QuickCast” under Privacy & Security → Accessibility, \
        then relaunch QuickCast.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            ?? URL(string: "x-apple.systempreferences:com.apple.preference.security")
        if let url { NSWorkspace.shared.open(url) }
    }
}
