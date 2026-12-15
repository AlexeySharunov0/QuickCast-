import AppKit

// QuickCast entry point. We drive `NSApplication` directly (rather than a SwiftUI
// `@main App`) so the app is a true menu-bar/accessory utility with a programmatic
// lifecycle and custom global-event handling.
@main
struct QuickCastMain {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
