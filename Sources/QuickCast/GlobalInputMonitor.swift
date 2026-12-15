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
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let onStateChange: @MainActor (State) -> Void

    init(onStateChange: @escaping @MainActor (State) -> Void) {
        self.onStateChange = onStateChange
    }

    func start() {
        guard AXIsProcessTrusted() else { return }

        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue)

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
        ) else { return }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func handle(type: CGEventType, event: CGEvent) {
        var next = state
        next.cursor = NSEvent.mouseLocation

        switch type {
        case .flagsChanged:
            let flags = event.flags
            next.option = flags.contains(.maskAlternate)
            next.command = flags.contains(.maskCommand)
        case .leftMouseDown:
            next.mouseDown = true
        case .leftMouseUp:
            next.mouseDown = false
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
