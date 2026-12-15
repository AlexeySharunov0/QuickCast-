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
- **Files**: organize by type with a non-destructive preview (undoable) and the File Shelf.
  Finder built-ins (move, copy, rename, duplicate, ZIP, AirDrop, file info) are
  intentionally omitted.

## Phase 3 — Video & audio tools ✅ (implemented)
- **Video**: convert MP4/MOV, compress, resolution presets, trim, split, merge, speed,
  extract/remove audio, frame extraction, and GIF generation.
- **Audio**: M4A/WAV/AIFF/CAF conversion, compress, trim, split, merge, speed, and
  extraction from video.

## Phase 4 — Clipboard, floating files, Quick Tools & advanced ✅ (implemented)
- Searchable clipboard history with favorites.
- Floating File Shelf.
- Quick Tools: searchable clipboard history with favorites, Keep Awake, Clean Keyboard —
  only features macOS does not provide natively (built-ins such as Screenshot, Emoji,
  Color Picker, Dark/Light, Lock, Mute, Mission Control and Focus are omitted).
- Configurable ring actions (Settings → Ring Actions).
- Configurable global Quick Tools hotkey (Carbon).
- Keyboard navigation, accessibility labels, progress HUD, persistent settings,
  launch-at-login, and multi-monitor positioning (global cursor coordinates).

## Phase 5 — Polish & distribution ✅ (partial)
- DMG packaging script (`Scripts/make-dmg.sh`).
- Ad-hoc code signing on build.
- **Remaining for a signed release**: a Developer ID identity for notarization (personal
  Apple Developer membership required — out of scope for a free, unsigned build).

## Format detection, decoding & conversion architecture

A centralized `FileFormat` registry maps extensions, MIME types, categories, and magic-byte
signatures. Detection prefers **content** over extension (so wrong extensions are handled),
then falls back to UTType. The image decoding pipeline checks the actual source and reports
a specific reason (SVG, unsupported RAW, corrupted, or mislabeled file).

Conversions are routed to the engine that understands each format:
- **Office documents** (DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP) →
  **LibreOffice headless**, preserving columns, tables, shapes, images, headers/footers,
  fonts and page layout. These targets are hidden when LibreOffice is not installed.
- **Plain text / Markdown** → built-in CoreText renderer (no rich layout to preserve).
- **TXT extraction** → `textutil`.
- **Images** → ImageIO/CoreGraphics; **PDF** → PDFKit; **audio/video** → AVFoundation.

Visual regression tests (`Tests/QuickCastTests/VisualRegressionTests.swift`) convert
realistic fixtures (`Tests/Fixtures/rich_cv.docx`, `rich_sheet.xlsx`, `rich_slides.pptx`)
and compare rendered pages pixel-for-pixel against a LibreOffice reference render.

## Known limitations

- **PDF → editable DOCX/ODT** is not available: LibreOffice has no export filter for
  PDF-imported documents. PDF → TXT/PNG/JPG is supported.
- **Font substitution**: a document that references a font not installed on the Mac (and
  with no metric-compatible alias) is rendered with a substitute font; QuickCast reports
  the affected fonts after conversion. Pixel-identical output to Microsoft Word requires
  the original fonts (and Microsoft Word itself); LibreOffice is the closest free engine.
- Office conversions require LibreOffice (`brew install --cask libreoffice`) for layout
  preservation; without it those targets are hidden.
- **PDF password removal** uses the free `qpdf` CLI when installed; PDFKit cannot remove
  passwords. Adding a password works without dependencies.
- **Focus mode** opens Focus settings rather than toggling, because macOS exposes no
  public API to toggle a Focus mode directly.
- **FLAC output** is not supported by AVFoundation; WAV/AIFF/M4A/CAF are offered instead.
- **PDF compress** re-rasterizes pages (most effective for image-heavy PDFs).
- Per-action custom shortcuts are not yet implemented; the global Quick Tools shortcut
  is configurable.
- The synchronous AVFoundation APIs are deprecated on macOS 13+; they still function and
  a migration to the async `load` API is planned.
