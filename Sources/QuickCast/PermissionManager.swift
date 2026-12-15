import AppKit
import ApplicationServices
import CoreGraphics

/// Permission helpers. QuickCast requests every access it uses on first launch:
/// Accessibility (global input), Screen Recording (screenshots), Automation (System
/// Events for Dark/Light, Lock, Mute, Mission Control) and protected-folder access
/// (Desktop/Documents/Downloads).
enum PermissionManager {
    // MARK: - Status

    static var isTrusted: Bool { AXIsProcessTrusted() }
    static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() }

    // MARK: - Accessibility

    /// Asks macOS to show the standard Accessibility prompt and register QuickCast in
    /// the Accessibility list. Returns the current trust state.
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
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    // MARK: - Screen Recording

    @discardableResult
    static func requestScreenRecording() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        QCLog.log("requestScreenRecording -> granted=\(granted)")
        return granted
    }

    static func openScreenRecordingSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    // MARK: - Automation (System Events)

    /// Triggers the macOS Automation prompt for System Events with a harmless query.
    static func requestAutomation() {
        let script = "tell application \"System Events\" to get name of first process whose frontmost is true"
        var error: NSDictionary?
        if let appleScript = NSAppleScript(source: script) {
            _ = appleScript.executeAndReturnError(&error)
        }
        QCLog.log("requestAutomation -> error=\((error != nil))")
    }

    // MARK: - Protected folders

    /// Touching these folders triggers macOS's per-folder "Files and Folders" prompts.
    static func requestFolderAccess() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        for name in ["Desktop", "Documents", "Downloads"] {
            let url = home.appendingPathComponent(name, isDirectory: true)
            _ = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
        }
        QCLog.log("requestFolderAccess: done")
    }

    // MARK: - Orchestration

    /// On first launch requests every permission the app uses. On later launches it only
    /// re-prompts Accessibility if that is still missing.
    static func requestAllOnFirstLaunch() {
        let defaults = UserDefaults.standard
        let key = "quickcast.permissionsRequested"
        if !defaults.bool(forKey: key) {
            defaults.set(true, forKey: key)
            QCLog.log("requestAllOnFirstLaunch: requesting all permissions")
            requestAllNow()
        } else {
            ensureAccessibilityIfNeeded()
        }
    }

    /// Requests every permission now (onboarding and settings buttons).
    static func requestAllNow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            _ = requestAccessibilityPrompt()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            _ = requestScreenRecording()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            requestAutomation()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            requestFolderAccess()
        }
    }

    /// Full Disk Access can only be granted manually in System Settings.
    static func openFullDiskAccessSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    private static func open(_ urlString: String) {
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }
}
