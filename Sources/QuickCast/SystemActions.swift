import AppKit

enum SystemActionError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

/// System-level Quick Tools helpers. A few of these (dark-mode toggle, lock screen)
/// drive macOS through AppleScript and therefore require the Automation/System Events
/// permission on first use; failures surface as clear, non-fatal messages.
enum SystemActions {
    static func toggleDarkMode() throws {
        try runAppleScript(
            "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        )
    }

    static func lockScreen() throws {
        try runAppleScript(
            "tell application \"System Events\" to keystroke \"q\" using {control down, command down}"
        )
    }

    static func captureScreenshotToClipboard() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-c"]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw SystemActionError.failed("screencapture failed (Screen Recording permission may be required)")
        }
    }

    static func hexString(for color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return "" }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func rgbString(for color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return "" }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        return "\(r), \(g), \(b)"
    }

    private static func runAppleScript(_ source: String) throws {
        guard let script = NSAppleScript(source: source) else {
            throw SystemActionError.failed("Could not build the AppleScript command")
        }
        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "AppleScript failed"
            throw SystemActionError.failed(message)
        }
    }
}
