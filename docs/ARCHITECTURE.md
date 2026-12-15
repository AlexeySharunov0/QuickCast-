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
- `PDFProcessingService` — PDFKit/Vision: reorder, delete pages, compress, page numbers,
  form fill, encryption/decryption (qpdf), PDF↔image, text and OCR.
- `SignatureService` — signature stroke/typed/import rendering (transparent, trimmed),
  local SignatureStore, placement geometry for rotated pages, corner-handle resize math, and
  visual stamp-annotation signing to a new PDF copy.
- `VideoProcessingService` / `AudioProcessingService` / `AVSupport` — AVFoundation fallback:
  transcode, compress, trim, speed, audio/frame/GIF extraction.
- `FFmpegSupport` / `MediaConversionService` — discovery, probing (`ffprobe`), transcoding
  with codec/bitrate/resolution/sample-rate settings, GIF creation, audio extraction and
  image encoding.
- `TextExtractionService` / `OCRService` — universal extraction: OOXML/ODF parsers (tables,
  shapes, headers/footers, notes, sheet names), legacy DOC/XLS/PPT through
  LibreOffice-converted OOXML, per-page PDFKit + Vision OCR for scanned/mixed PDFs, image OCR
  (with ImageIO→FFmpeg fallback for formats such as WebP), EPUB/MOBI parsers, recursive
  archive extraction, and Pages/Numbers/Keynote via legacy XML or a private local export
  through the installed Apple app. Markup extraction preserves heading/list markers.
- `SpeechTranscriptionService` — local whisper.cpp (`whisper-cli`) transcription with a
  GGML model in Application Support, plus OCR of sampled video frames.
- `FontCatalog` / `FontCache` — discovers local fonts from CoreText-registered system,
  user, application/Office/LibreOffice fonts and cached downloads. Persists a JSON catalog
  (family, style, weight, width, metrics, scale, full/PostScript names, script/glyph coverage,
  source, path), verified source metadata/license, source-miss bookkeeping, QuickCast font
  installation manifests and explicitly accepted alternatives under
  `~/Library/Application Support/QuickCast/Fonts/`. Embedded fonts are scoped per document
  under `Fonts/Embedded/<document-hash>/` and excluded from global matching.
- `FontSources` — verified-source resolver: Google Fonts official metadata/CDN first,
  Fontsource API/CDN second. Accepts only OFL/Apache/UFL licenses; verifies license metadata
  before offering installation; caches source metadata and only caches definitive misses
  (not network failures). Distinguishes local, cached-file, requires-internet and
  requires-verification states; offline uncached fonts are not declared unavailable.
- `FontUsage` / `FontUsageAudit` — style-slot audit (Regular/Bold/Italic/Bold Italic) from
  OOXML runs/styles/theme, ODF properties and legacy converted documents, plus local
  PostScript/full-name alias resolution so equivalent installed names are not missing.
- `FontMatcher` / `FontDocumentProfile` — analyzes scripts, style/weight/width and character
  coverage; ranks locally available candidates by category, script coverage, style/weight/
  width hints, metrics, name similarity and common-family priority. Metric-compatible
  mappings (Calibri→Carlito, Cambria→Caladea, Arial→Arimo, Times New Roman→Tinos, …) are
  preferred first. Embedded-only faces are excluded. These mappings are **alternatives**,
  never installed as originals.
- `FontManager` / `FontPreflight` / `FontConfigBuilder` — detects referenced families and
  style slots (legacy DOC/XLS/PPT via LibreOffice-converted OOXML); extracts only legally
  usable embedded fonts for rendering; distinguishes rendering and installation permissions
  (`fsType == 0` for installation); installs missing original faces only from verified sources
  into `~/Library/Fonts` when explicitly requested, validates SFNT/family identity, never
  overwrites existing files, records QuickCast-installed files for rollback, refreshes
  fontconfig/CoreText and writes a per-conversion fontconfig with dynamic aliases matching
  the dialog's proposed alternatives. Direct full-family installs remain available for
  open-source fonts; conversion preflight installs one original face per missing style slot.
- `FontWarningDialog` — the single compact, non-modal missing-font dialog. It lists missing
  family/style slots, installation status, availability, official source URL, license, reason
  and alternatives. Buttons are **Install Original Fonts**, **Use Alternative Fonts**
  (requires an explicit second confirmation showing each mapping and rationale), **Continue
  Without Replacement** (explicit warning) and Cancel. Installation runs asynchronously,
  shows progress/status, rechecks the document and automatically resumes the conversion when
  everything is resolved; failures keep the dialog open with the explanation. Previously
  accepted alternatives are displayed but do not block. `FontWarningPresenter` serialises
  dialogs. `ActionDispatcher` records alternatives only after explicit confirmation and
  carries a `FontConversionPolicy` so “continue without replacement” converts without
  applying substitutions.
- `ConversionEngine` — selects the engine per (source, target) pair and filters advertised
  targets by engine availability.
- `DocumentConversionService` / `BuiltInTextPDF` — LibreOffice-headless Office conversions,
  textutil routing, and the built-in plain-text CoreText PDF renderer.
- `FileMetadataService` — file info.

## QuickCast (application shell)

- `main.swift` / `AppDelegate` — programmatic `NSApplication` lifecycle, wiring, and
  the developer-only `--render-preview` / `--check-permission` flags.
- `GlobalInputMonitor` — a `CGEventTap` publishing modifier/mouse state and key codes.
- `OverlayController` — ring lifecycle: trigger evaluation, drag-pasteboard reading,
  hover, keyboard navigation, commit/dismiss.
- `RadialMenuWindow` / `RadialMenuView` / `SectorShape` / `VisualEffectView` — overlay UI.
- `ActionDispatcher` — executes every `ActionKind`, offloading work off the main thread
  with a progress HUD and reveal-on-success. Extract Text opens `TextResultWindowController`
  (copy/save/reveal) and Sign Document opens the signature flow.
- `SignatureFlowModel` / `SignatureFlowView` / `SignatureFlowWindowController` — SwiftUI
  three-step signing UI, AppKit drawing surface with pressure fallback, checkerboard
  transparency preview, PDF placement canvas with cursor ghost and corner handles, and
  presenter window lifecycle.
- `TextResultWindowController` — non-modal extracted-text window with engine/warnings/saved
  path details, Copy Text, Save TXT…, Reveal in Finder.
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
| Google Fonts / Fontsource (network) | Verified, legally redistributable missing original fonts | explicit user action (OFL/Apache/UFL only); source metadata and downloads cached locally |
| Pages / Numbers / Keynote | Text extraction from modern iWork `.iwa` files | optional app + macOS Automation permission; private copy is exported locally |

Actions requiring a missing engine are hidden from the rings; their status is shown in
Settings → Conversion Engine / Transcription. Network access is used only for explicit
font verification/downloads and the optional speech model; iWork export is local and no file
ever leaves the machine.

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
| Font installation | Explicit user action; `~/Library/Fonts` + fontconfig/CoreText refresh | none |
| Font/model downloads | `/usr/bin/curl` to Google Fonts, Fontsource, Hugging Face (on demand) | none |
| Font catalog/cache | `~/Library/Application Support/QuickCast/Fonts/` | none |
| Signature library | `~/Library/Application Support/QuickCast/Signatures/` (0600 files, 0700 dir) | none |
| Modern iWork Extract Text | Local AppleScript export by Pages/Numbers/Keynote | Automation (optional) |
| PDF signing | PDFKit stamp annotations written to a new copy | none |
