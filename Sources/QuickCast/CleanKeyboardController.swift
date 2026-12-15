import AppKit
import SwiftUI
import CoreGraphics

/// Observable countdown state for the Clean Keyboard HUD.
final class CleanKeyboardState: ObservableObject {
    @Published var remaining = 15
}

/// "Clean Keyboard" mode: swallows all key events for a short duration (so the keyboard
/// can be wiped) and shows a floating countdown with a Stop button. Mouse input is
/// unaffected. The event tap runs on the main run loop.
final class CleanKeyboardController {
    static let shared = CleanKeyboardController()

    let state = CleanKeyboardState()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var timer: Timer?
    private var countdownWindow: NSWindow?
    private(set) var isActive = false

    func toggle() {
        isActive ? stop() : start()
    }

    func start(duration: TimeInterval = 15) {
        guard !isActive else { return }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)

        let callback: CGEventTapCallBack = { _, _, event, userInfo -> Unmanaged<CGEvent>? in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<CleanKeyboardController>.fromOpaque(userInfo).takeUnretainedValue()
            // Returning nil consumes the event, swallowing the keystroke.
            return controller.isActive ? nil : Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            QCLog.log("clean keyboard: tapCreate failed")
            return
        }
        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        if let source { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes) }
        CGEvent.tapEnable(tap: tap, enable: true)
        isActive = true
        state.remaining = Int(duration)
        showCountdown()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        QCLog.log("clean keyboard: started \(Int(duration))s")
    }

    func stop() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes) }
        eventTap = nil
        runLoopSource = nil
        timer?.invalidate()
        timer = nil
        isActive = false
        countdownWindow?.close()
        countdownWindow = nil
        QCLog.log("clean keyboard: stopped")
    }

    private func tick() {
        state.remaining -= 1
        if state.remaining <= 0 { stop() }
    }

    private func showCountdown() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 130),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Clean Keyboard"
        window.level = .floating
        window.contentViewController = NSHostingController(rootView: CleanKeyboardView(state: state) { [weak self] in
            self?.stop()
        })
        window.isReleasedWhenClosed = false
        window.center()
        countdownWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}

struct CleanKeyboardView: View {
    @ObservedObject var state: CleanKeyboardState
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("Cleaning keyboard… \(state.remaining)s")
                .font(.headline)
            Text("Keystrokes are blocked until the timer ends.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Stop now", action: onStop)
        }
        .padding(16)
        .frame(width: 260, height: 130)
    }
}
