import AppKit
import CoreGraphics
import ApplicationServices

/// Monitors global keyboard modifiers and mouse state through a low-level CGEventTap,
/// which is how QuickCast detects “Option held while dragging” and “Option + Command”.
final class GlobalInputMonitor {
    /// A snapshot of the relevant global input state.
    struct State: Equatable {
        var option = false
        var command = false
        var mouseDown = false
        var cursor: CGPoint = .zero
    }

    private(set) var state = State()
    private(set) var isRunning = false
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let onStateChange: @MainActor (State) -> Void
    private let onKeyDown: @MainActor (UInt16) -> Void

    init(
        onStateChange: @escaping @MainActor (State) -> Void,
        onKeyDown: @escaping @MainActor (UInt16) -> Void = { _ in }
    ) {
        self.onStateChange = onStateChange
        self.onKeyDown = onKeyDown
    }

    /// Installs the event tap if Accessibility is granted. Safe to call repeatedly.
    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        guard AXIsProcessTrusted() else {
            QCLog.log("event tap: not trusted, not started")
            return false
        }

        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.tapDisabledByTimeout.rawValue) |
            (1 << CGEventType.tapDisabledByUserInput.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, userInfo -> Unmanaged<CGEvent>? in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<GlobalInputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            monitor.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            QCLog.log("event tap: tapCreate failed")
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        QCLog.log("event tap: installed")
        return true
    }

    func stop() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
    }

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return
        }

        var next = state
        next.cursor = NSEvent.mouseLocation

        switch type {
        case .flagsChanged:
            let flags = event.flags
            next.option = flags.contains(.maskAlternate)
            next.command = flags.contains(.maskCommand)
            // Keep the button state in sync even if a mouse event was missed.
            next.mouseDown = (NSEvent.pressedMouseButtons & 1) != 0
        case .leftMouseDown:
            next.mouseDown = true
        case .leftMouseUp:
            next.mouseDown = false
        case .keyDown:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            DispatchQueue.main.async { [onKeyDown] in
                MainActor.assumeIsolated { onKeyDown(keyCode) }
            }
            return
        case .mouseMoved, .leftMouseDragged:
            break
        default:
            break
        }

        if next != state {
            state = next
            DispatchQueue.main.async { [onStateChange] in
                MainActor.assumeIsolated {
                    onStateChange(next)
                }
            }
        }
    }
}
