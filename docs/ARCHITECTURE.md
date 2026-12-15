# QuickCast — Technical Architecture

## Overview

QuickCast is a menu-bar (accessory) macOS application written in Swift, using AppKit for
window management and system integration and SwiftUI for the overlay and settings UI. It
is a Swift Package Manager workspace assembled into an ad-hoc-signed `.app` bundle by
`Scripts/build.sh` and packaged as a DMG by `Scripts/make-dmg.sh`.

## Targets

```
QuickCast (SwiftPM package)
├── QuickCastCore   (library)      pure processing + logic — unit tested
├── QuickCast       (executable)   AppKit/SwiftUI application shell
└── QuickCastTests  (test)         XCTest suite
```

## QuickCastCore

- `FileType/FileTypeDetector` — URL → broad file type (extension + UTType fallback).
- `RingModel/RingCatalog/ActionCatalog` — the action model and the master list of every
  action with its ring scope. Rings are built from `ActionCatalog` and the user's
  enabled-action preferences.
- `RingGeometry` — segment/angle math and hit-testing.
- `Appearance` — theme, ring style, and hotkey presets.
- `SettingsStore` — `UserDefaults`-backed preferences (theme, accent, ring style, enabled
  actions, hotkey, launch-at-login).
- `ImageProcessingService` — ImageIO/CoreImage/Vision: conversion, compression, resize,
  crop, batch, QR, metadata, face blur, redaction, subject-mask background removal,
  shadows, collages, annotations.
- `PDFProcessingService` — PDFKit/Vision: merge, split, reorder, delete, rotate, compress,
  page numbers, signature annotation, form fill, encryption, PDF↔image, text, OCR.
- `VideoProcessingService` / `AudioProcessingService` / `AVSupport` — AVFoundation:
  transcode, compress, trim, split, merge, speed, audio/frame/GIF extraction.
- `FileOperationsService` — move/copy/rename/duplicate, ZIP (via `ditto`), organize with
  a non-destructive preview plan.
- `FileMetadataService` — file info.

## QuickCast (application shell)

- `main.swift` / `AppDelegate` — programmatic `NSApplication` lifecycle, wiring, and
  the developer-only `--render-preview` / `--check-permission` flags.
- `GlobalInputMonitor` — a `CGEventTap` publishing modifier/mouse state and key codes.
- `OverlayController` — ring lifecycle: trigger evaluation, drag-pasteboard reading,
  hover, keyboard navigation, commit/dismiss.
- `RadialMenuWindow` / `RadialMenuView` / `SectorShape` / `VisualEffectView` — overlay UI.
- `ActionDispatcher` — executes every `ActionKind`, offloading work off the main thread
  with a progress HUD and reveal-on-success.
- `Prompts` / `CropEditor` — modal parameter input and interactive cropping.
- `ClipboardController`, `FileShelf`, `EmojiPickerController`, `CleanKeyboardController`,
  `HotKeyManager`, `KeepAwakeController`, `SystemActions`, `ToastController`,
  `PermissionManager`, `SettingsWindowController`, `WelcomeWindowController`.

## How the core interaction works

1. `GlobalInputMonitor` installs a `.listenOnly` `CGEventTap` for flags/mouse/key events.
2. Each relevant event produces an immutable `State` delivered to `OverlayController` on
   the main actor; key codes are delivered separately for keyboard navigation.
3. `OverlayController` reads `NSPasteboard(name: .drag)` on Option+drag, or shows Quick
   Tools on Option+Command / the Carbon hotkey.
4. The ring is a mouse-transparent `NSPanel` centered on the cursor; hover is computed via
   `RingGeometry.index`. Releasing the trigger modifier with a highlighted segment commits
   the action.
5. `ActionDispatcher` runs engine calls on a detached task and reports progress/errors.

## Concurrency

Swift 6.0 compiler with Swift 5 language mode. The UI layer is annotated `@MainActor`;
the pure engines are nonisolated. The `CGEventTap` callback hops back to the main actor
via `MainActor.assumeIsolated`. Processing is offloaded with `Task.detached`, and
AVFoundation exports run on a background thread.

## Permissions and API limitations

| Capability | Mechanism | Permission |
| --- | --- | --- |
| Option-drag detection | `CGEventTap` + drag pasteboard | Accessibility |
| Keyboard navigation | `CGEventTap` keyDown | Accessibility |
| Global hotkey | Carbon `RegisterEventHotKey` | none |
| Keep Awake | `IOPMAssertion` | none |
| Color Picker | `NSColorSampler` | none |
| Background removal / OCR / face blur | Vision | none |
| Dark/Light, Lock, Mute, Mission Control | AppleScript | Automation |
| Screenshot | `/usr/sbin/screencapture` | Screen Recording |
| AirDrop | `NSSharingService` | none |
| Launch at login | `SMAppService.mainApp` | signed bundle |
| ZIP create/extract | `/usr/bin/ditto` | none |
