# QuickCast

A free, native macOS radial-menu utility — a Luma Ring alternative. Drag a file, hold
**⌥ Option**, and the right tools appear in a polished ring under your cursor. Press
**⌥ Option + ⌘ Command** (or the configurable global hotkey) with nothing selected for
the Quick Tools ring.

Everything runs **locally on your Mac**. No subscriptions, no accounts, no analytics,
no cloud processing, no uploads.

## Interaction

- **Contextual ring** — start dragging a file, then hold **⌥ Option**. The ring opens at
  the cursor. Move the mouse over a segment to highlight it, then **release Option** to
  run the highlighted action (or use **←/→** to move and **Return** to confirm). Release
  Option with nothing highlighted to dismiss. The ring never disturbs the drag.
- **Quick Tools ring** — hold **⌥ Option + ⌘ Command**, or the configurable global
  hotkey (⌥⌘/ by default).

## Feature summary

| Ring | Actions |
| --- | --- |
| **Image** | Convert HEIC/PNG/JPEG/WebP · Compress (quality) · Resize (aspect) · Crop · Remove/replace background (Vision) · Add shadow · Blur faces · Redact · Annotate · Read QR · Collage · Image info · batch |
| **PDF** | Merge · Split · Reorder · Delete pages · Rotate · Compress · Page numbers · Sign (image) · Fill forms · Protect with password · PDF↔images · Extract text · OCR (Vision) |
| **Documents** | Layout-preserving Office conversion via **LibreOffice headless** — DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP → PDF and other Office formats · TXT extraction (textutil) · Plain text/Markdown → PDF (built-in) |
| **Video** | Convert MP4/MOV · Compress · Resolution · Trim · Split · Merge · Speed · Extract/remove audio · Extract frames · Video→GIF |
| **Audio** | Convert M4A/WAV/AIFF/CAF · Compress · Trim · Split · Merge · Speed · Extract from video |
| **Files** | Organize by type (with preview) · Undo organize · File Shelf |
| **Quick Tools** | Clipboard history (search + favorites) · Keep Awake · Clean Keyboard |

QuickCast deliberately omits actions macOS already provides: Duplicate, Rename, Move,
Copy, Compress/Extract archive, AirDrop, Get Info, Open, Show in Finder, Copy Path,
Screenshot, Emoji picker, Color picker, Dark/Light, Lock, Mute, Mission Control and Focus.

All actions are configurable from **Settings → Ring Actions**.

File types are detected by **content (magic bytes)** first, then extension, then UTType —
so a PNG renamed to `.jpg` is still treated correctly, and unsupported/corrupted files
produce a specific, actionable error instead of a generic "could not decode".

## Conversion engines

QuickCast selects the engine that actually understands each format:

| Source → target | Engine |
| --- | --- |
| Images → images / PDF | ImageIO, Core Graphics |
| PDF → images / text | PDFKit |
| Audio / video | AVFoundation |
| **Office documents (DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP)** | **LibreOffice headless** — preserves columns, tables, shapes, images, headers/footers, fonts and page layout |
| Plain text / Markdown → PDF | Built-in CoreText renderer |
| TXT extraction | `textutil` |

Office conversions are hidden from the ring when LibreOffice is not installed, so no
broken output is advertised. Install it once for free:

```bash
brew install --cask libreoffice
```

**Font fidelity:** conversions run LibreOffice with a fontconfig that exposes all system
fonts and maps common Word fonts to metric-compatible faces (Calibri→Carlito,
Cambria→Caladea, Aptos→Liberation Sans, Times New Roman→Liberation Serif, …). If a
document references a font that is not installed and has no known substitute, the app
reports the substituted fonts after conversion instead of silently changing typography.

**Image fidelity:** format conversion preserves EXIF/GPS/ICC metadata, orientation, alpha
(where the target supports it) and aspect ratio. Conversions never resize or crop.

**Lossy targets:** formats that cannot represent all source information (TXT, CSV, GIF,
raster PDF pages) show an explicit note about what was not preserved.

## Requirements & permissions

- macOS 14 or later, Apple Silicon.
- **LibreOffice** (free) — required for layout-preserving Office document conversions
  (`brew install --cask libreoffice`).
- **Accessibility** — required for Option-drag detection and keyboard navigation.
- **Desktop / Documents / Downloads** — macOS asks when QuickCast processes files in
  those folders (requested on first launch). Full Disk Access is optional and can be
  granted manually.

QuickCast uses no other permissions and never touches the network.

## Build & install

```bash
./Scripts/build.sh        # build + assemble + ad-hoc sign QuickCast.app into ./build
./Scripts/make-dmg.sh     # package into build/QuickCast.dmg
swift test                # run the unit test suite
```

To install: move `build/QuickCast.app` to `/Applications`, launch once, and grant
Accessibility when prompted. For code signing / notarization, see `docs/ROADMAP.md`.

## Layout

- `Sources/QuickCastCore` — pure processing engines (image, PDF, video, audio, files),
  the action catalog, ring geometry, and settings. Unit-tested.
- `Sources/QuickCast` — the AppKit/SwiftUI app shell (overlay, input monitor, settings,
  clipboard, file shelf, quick tools).
- `Tests/QuickCastTests` — XCTest suite.
- `docs/` — [architecture](docs/ARCHITECTURE.md) and [roadmap](docs/ROADMAP.md).

## Privacy

All processing is local and non-destructive: outputs are written as new files next to
the source, and originals are never overwritten.
