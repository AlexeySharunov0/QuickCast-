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
  actions, hotkey, launch-at-login, transcription language, and media conversion
  codec/bitrate/resolution/sample-rate settings).
- `ImageProcessingService` — ImageIO/CoreImage/Vision: conversion, compression, resize,
  crop, batch, QR, metadata, face blur, redaction, subject-mask background removal,
  shadows, collages, annotations. Encoding formats ImageIO lacks (WebP) fall back to
  FFmpeg.
- `PDFProcessingService` — PDFKit/Vision: merge, split, reorder, delete, rotate, compress,
  page numbers, signature annotation, form fill, encryption, PDF↔image, text, OCR.
- `VideoProcessingService` / `AudioProcessingService` / `AVSupport` — AVFoundation fallback:
  transcode, compress, trim, split, merge, speed, audio/frame/GIF extraction.
- `FFmpegSupport` / `MediaConversionService` — discovery, probing (`ffprobe`), transcoding
  with codec/bitrate/resolution/sample-rate settings, GIF creation, audio extraction and
  image encoding.
- `TextExtractionService` / `OCRService` — universal extraction: OOXML/ODF parsers (tables,
  shapes, headers/footers, notes), legacy DOC/XLS/PPT through LibreOffice-converted OOXML,
  PDFKit + Vision OCR, image OCR, EPUB/MOBI parsers, recursive archive extraction
  (ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR), and recursive handling of nested archives.
- `SpeechTranscriptionService` — local whisper.cpp (`whisper-cli`) transcription with a
  GGML model in Application Support, plus OCR of sampled video frames.
- `FontManager` / `FontPreflight` / `FontAudit` / `FontConfigBuilder` — detects referenced
  fonts (including legacy DOC/XLS/PPT via LibreOffice-converted OOXML), extracts embedded
  fonts (OS/2 fsType aware; used for rendering when permitted), checks legal Google Fonts
  availability (OFL/Apache/UFL), installs with explicit user permission into
  `~/Library/Fonts`, refreshes fontconfig/CoreText, writes the LibreOffice fontconfig
  (system fonts + open substitutes) and reports exact limitations.
- `FontWarningDialog` — the single compact, non-modal missing-font dialog
  (`NSScrollView` + `NSTextView` content, fixed button bar, screen-clamped frame, Close /
  red close button / Escape). `FontWarningPresenter` serialises presentations so only one
  dialog can exist at a time. Every layout-preserving document conversion in
  `ActionDispatcher` runs the font preflight before invoking `ConversionEngine`.
- `ConversionEngine` — selects the engine per (source, target) pair and filters advertised
  targets by engine availability.
- `DocumentConversionService` / `BuiltInTextPDF` — LibreOffice-headless Office conversions,
  textutil routing, and the built-in plain-text CoreText PDF renderer.
- `FileOperationsService` — organize with a non-destructive preview plan (Finder built-ins
  are intentionally not exposed).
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
- `ClipboardController`, `FileShelf`, `CleanKeyboardController`, `HotKeyManager`,
  `KeepAwakeController`, `ToastController`, `PermissionManager`,
  `SettingsWindowController`, `WelcomeWindowController`.

## Optional external engines (free, not bundled)

| Engine | Used for | Install |
| --- | --- | --- |
| LibreOffice | Layout-preserving Office conversion, legacy Office text extraction | `brew install --cask libreoffice` |
| FFmpeg / ffprobe | Full audio/video codec matrix, WebP encoding, GIF, probing | `brew install ffmpeg` |
| whisper.cpp + GGML model | Local speech transcription (Extract Text) | `brew install whisper-cpp`; model auto-downloaded |
| 7-Zip / unar | 7Z/RAR archive extraction | `brew install sevenzip unar` |
| Google Fonts (network) | Legally redistributable missing-font downloads | automatic (OFL/Apache/UFL) |

Actions requiring a missing engine are hidden from the rings; their status is shown in
Settings → Conversion Engine / Transcription. Network access is used only for those
on-demand font and model downloads; no file ever leaves the machine.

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
| Background removal / OCR / face blur | Vision | none |
| Launch at login | `SMAppService.mainApp` | signed bundle |
| Protected folders | macOS Files & Folders prompts | per-folder |
| Font installation | `~/Library/Fonts` + fontconfig/CoreText refresh | none |
| Font/model downloads | `/usr/bin/curl` to Google Fonts / Hugging Face | none (opt-out in Settings) |
