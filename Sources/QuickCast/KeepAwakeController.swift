import Foundation
import IOKit.pwr_mgt

/// Prevents the system from idling to sleep while active. Backed by an IOKit power
/// assertion, so it runs entirely locally with no network involvement.
final class KeepAwakeController {
    private var assertionID: IOPMAssertionID = 0
    private(set) var isActive = false

    func toggle() {
        isActive ? stop() : start()
    }

    func start() {
        let reason = "QuickCast Keep Awake" as CFString
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &assertionID
        )
        isActive = (result == kIOReturnSuccess)
    }

    func stop() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isActive = false
    }

    deinit {
        stop()
    }
}
