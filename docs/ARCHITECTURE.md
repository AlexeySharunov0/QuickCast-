# QuickCast — Technical Architecture

## Overview

QuickCast is a menu-bar (accessory) macOS application written in Swift, using AppKit for
window management and low-level system integration and SwiftUI for the overlay and
settings UI. It is packaged as a Swift Package Manager workspace and assembled into a
real, ad-hoc-signed `.app` bundle by `Scripts/build.sh`.

## Targets

```
QuickCast (SwiftPM package)
├── QuickCastCore   (library)      pure, UI-free logic — unit tested
├── QuickCast       (executable)   AppKit/SwiftUI application shell
└── QuickCastTests  (test)         XCTest suite for QuickCastCore
```

### QuickCastCore

- `FileType.swift` / `FileTypeDetector.swift` — map a URL to a broad `FileType`
  (image / pdf / video / audio / document / archive / other), preferring path
  extensions with a Uniform Type Identifiers fallback.
- `RingModel.swift` — `ActionKind`, `RingItem`, `RingDefinition`, `RingKind`.
- `RingCatalog.swift` — which items appear in each ring. Only implemented actions are
  listed, so the UI never advertises fake functionality.
- `RingGeometry.swift` — segment/angle math and hit-testing. Angles are measured
  clockwise from 12 o'clock in a `+y`-up coordinate space (matching AppKit global screen
  coordinates).
- `Appearance.swift` — `AppTheme` and `RingVisualStyle` enums.
- `SettingsStore.swift` — `UserDefaults`-backed, `ObservableObject` preferences.
- `ImageConversionService.swift` — on-device image conversion via ImageIO/CoreGraphics.
- `FileMetadataService.swift` — file info (size, kind, dates, image dimensions).

### QuickCast

- `main.swift` — `@main` entry point that drives `NSApplication` programmatically.
- `AppDelegate.swift` — startup wiring, appearance application, and the developer-only
  `--render-preview` command.
- `MenuBarController.swift` — the status-bar item and menu.
- `GlobalInputMonitor.swift` — a `CGEventTap` that watches modifier flags and the mouse,
  publishing `State` snapshots on the main actor.
- `OverlayController.swift` — ring lifecycle: trigger evaluation, drag-pasteboard reading,
  hover tracking, commit/dismiss.
- `RadialMenuWindow.swift` — a borderless, non-activating, mouse-transparent `NSPanel`.
- `RadialMenuView.swift` / `SectorShape.swift` / `VisualEffectView.swift` — the SwiftUI
  rendering and the five visual styles.
- `ActionDispatcher.swift` — executes `ActionKind` values with real, local handlers.
- `SystemActions.swift`, `KeepAwakeController.swift`, `ToastController.swift`,
  `PermissionManager.swift` — system helpers.
- `SettingsWindowController.swift` / `SettingsView.swift` — the settings UI.
- `PreviewRenderer.swift` — headless `ImageRenderer`-based rendering for visual QA.

## How the core interaction works

1. `GlobalInputMonitor` installs a `CGEventTap` (`.listenOnly`) for
   `flagsChanged`, `leftMouseDown/Up`, `mouseMoved` and `leftMouseDragged`. This requires
   the Accessibility trust grant, so `PermissionManager` onboards it on first launch.
2. Each relevant event produces an immutable `State { option, command, mouseDown, cursor }`
   snapshot, delivered to `OverlayController` on the main actor.
3. `OverlayController`:
   - **Option + mouseDown** → reads `NSPasteboard(name: .drag)` (the system drag
     pasteboard) to obtain the dragged file URLs, then shows the contextual ring.
   - **Option + Command (no drag)** → shows the Quick Tools ring.
4. The ring is a mouse-transparent `NSPanel` positioned so its center is under the
   cursor. Hover is computed from the global cursor position via `RingGeometry.index`,
   so the panel never interferes with an in-progress drag.
5. Releasing the trigger modifier with a highlighted segment commits that action;
   releasing with none highlighted (or finishing the drag) dismisses the ring.

## Concurrency

The Swift 6.0 compiler is used with the Swift 5 language mode. The UI layer is annotated
`@MainActor`; the pure core is nonisolated. The only nonisolated boundary is the
`CGEventTap` callback, which runs on the main run loop and hops back onto the main actor
via `MainActor.assumeIsolated`. Image conversion is offloaded off the main thread via
`Task.detached` so large files do not freeze the UI.

## Permissions and API limitations

| Capability | Mechanism | Permission |
| --- | --- | --- |
| Option-drag detection | `CGEventTap` + drag pasteboard | Accessibility |
| Quick Tools | same `CGEventTap` flagsChanged | Accessibility |
| Keep Awake | `IOPMAssertion` | none |
| Color Picker | `NSColorSampler` | none |
| Dark/Light toggle | AppleScript → System Events | Automation |
| Lock Screen | AppleScript keystroke | Automation + Accessibility |
| Screenshot | `/usr/sbin/screencapture` | Screen Recording |
| Launch at login | `SMAppService.mainApp` | signed bundle |
