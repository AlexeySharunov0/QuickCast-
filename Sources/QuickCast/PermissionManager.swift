import AppKit
import ApplicationServices

/// Accessibility permission helpers. Detecting the Option key while a drag is in
/// progress requires the Accessibility trust grant, which this type checks and onboards.
enum PermissionManager {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS to show the standard Accessibility prompt and register QuickCast in
    /// the Accessibility list. Returns the current trust state. This is what makes the
    /// app actually appear in System Settings → Privacy & Security → Accessibility.
    @discardableResult
    static func requestAccessibilityPrompt() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        let result = AXIsProcessTrustedWithOptions(options)
        QCLog.log("requestAccessibilityPrompt -> trusted=\(result)")
        return result
    }

    static func ensureAccessibilityIfNeeded() {
        guard !AXIsProcessTrusted() else { return }
        QCLog.log("ensureAccessibilityIfNeeded: showing system prompt")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            _ = requestAccessibilityPrompt()
        }
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            ?? URL(string: "x-apple.systempreferences:com.apple.preference.security")
        if let url { NSWorkspace.shared.open(url) }
    }
}
