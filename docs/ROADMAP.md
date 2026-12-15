# QuickCast — Roadmap & completion status

## Phase 1 — Foundation ✅
Menu-bar app, global input monitoring, radial overlay at the cursor, contextual rings,
five visual styles, settings, seed actions, tests, and headless preview rendering.

## Phase 2 — Image, PDF & file tools ✅ (implemented)
- **Image**: HEIC/PNG/JPEG/WebP conversion, compression (quality), aspect-preserving
  resize, interactive crop, batch, QR extraction, EXIF/GPS metadata, Vision face blur,
  redaction, Vision subject-mask background removal/replacement, shadows, collages, and
  CoreGraphics annotations.
- **PDF**: merge, split, reorder, delete pages, rotate, compress, page numbers, image
  signature, form-field filling, password encryption, PDF↔image conversion, text
  extraction, and Vision OCR.
- **Files**: move, copy, rename, duplicate, ZIP create/extract, organize by type with
  preview, file info, AirDrop, and the File Shelf.

## Phase 3 — Video & audio tools ✅ (implemented)
- **Video**: convert MP4/MOV, compress, resolution presets, trim, split, merge, speed,
  extract/remove audio, frame extraction, and GIF generation.
- **Audio**: M4A/WAV/AIFF/CAF conversion, compress, trim, split, merge, speed, and
  extraction from video.

## Phase 4 — Clipboard, floating files, Quick Tools & advanced ✅ (implemented)
- Searchable clipboard history with favorites.
- Floating File Shelf.
- Emoji picker, color picker, screenshot, Keep Awake, dark/light, lock, mute, Mission
  Control, Focus, Clean Keyboard.
- Configurable ring actions (Settings → Ring Actions).
- Configurable global Quick Tools hotkey (Carbon).
- Keyboard navigation, accessibility labels, progress HUD, persistent settings,
  launch-at-login, and multi-monitor positioning (global cursor coordinates).

## Phase 5 — Polish & distribution ✅ (partial)
- DMG packaging script (`Scripts/make-dmg.sh`).
- Ad-hoc code signing on build.
- **Remaining for a signed release**: a Developer ID identity for notarization (personal
  Apple Developer membership required — out of scope for a free, unsigned build).

## Format detection & decoding

A centralized `FileFormat` registry maps extensions, MIME types, categories, and magic-byte
signatures. Detection prefers **content** over extension (so wrong extensions are handled),
then falls back to UTType. The image decoding pipeline now checks the actual source and
reports a specific reason (SVG, unsupported RAW, corrupted, or mislabeled file) instead of
a generic "could not decode". Documents convert to PDF via LibreOffice headless and to TXT
via `textutil`.

## Known limitations

- **PDF password removal** uses the free `qpdf` CLI when installed; PDFKit cannot remove
  passwords. Adding a password works without dependencies.
- **Focus mode** opens Focus settings rather than toggling, because macOS exposes no
  public API to toggle a Focus mode directly.
- **FLAC output** is not supported by AVFoundation; WAV/AIFF/M4A/CAF are offered instead.
- **Mission Control** is triggered by simulating F3 (requires Accessibility) as there is
  no public launch API.
- **PDF compress** re-rasterizes pages (most effective for image-heavy PDFs).
- Per-action custom shortcuts are not yet implemented; the global Quick Tools shortcut
  is configurable.
- The synchronous AVFoundation APIs are deprecated on macOS 13+; they still function and
  a migration to the async `load` API is planned.
