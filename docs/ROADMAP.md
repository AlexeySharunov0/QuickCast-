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
- **Video**: convert MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV via FFmpeg (plus GIF
  and audio extraction), compress, resolution presets, trim, split, merge, speed, frame
  extraction, and local transcription.
- **Audio**: MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA conversion via FFmpeg, compress,
  trim, split, merge, speed, extraction from video, and local transcription.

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

## Phase 6 — Extraction, fonts & complete media matrix ✅ (implemented)

- **Extract Text**: universal action across DOC/DOCX/DOCM/ODT/RTF/TXT/HTML/XML/Markdown,
  XLS/XLSX/XLSM/ODS/CSV, PPT/PPTX/PPTM/ODP (tables, shapes, headers/footers, notes, all
  sheets/slides), PDF (PDFKit + Vision OCR fallback for scans), images (Vision OCR),
  audio/video (whisper.cpp transcription + OCR of video frames), EPUB/MOBI ebooks,
  ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR archives (recursive), and JSON/YAML/TOML/SQL/log/INI/code.
- **Font management**: builds a persistent local catalog from system, user, application/
  Office/LibreOffice, embedded and cached fonts (family, style, weight, width, metrics,
  script coverage and source) and preflights every layout-preserving document conversion
  (including legacy DOC/XLS/PPT via LibreOffice-converted OOXML). Embedded fonts are
  validated and, when their OS/2 flags permit rendering, extracted into a per-document
  directory and used directly without system installation; restricted or bitmap-only
  embedded fonts are reported instead of silently used. Missing fonts are matched by
  category, metrics/character widths, weight, style and language coverage, preferring
  metric-compatible open families over an Inter default. A compact, non-modal, scrollable
  missing-font dialog reports each missing font's exact name, reason, proposed replacement,
  matcher rationale and legal install availability; the user can install open-source
  families from Google Fonts with permission, review substitutions, retry the conversion,
  continue after accepting the layout warning, or close. Explicitly accepted substitutions
  are remembered in the persistent local cache, so repeat conversions do not prompt again;
  Settings → Fonts refreshes the catalog/Google availability cache and resets remembered
  substitutions. Proprietary originals are never downloaded, no font is replaced silently,
  and original documents are never modified.
- **FFmpeg media matrix**: audio MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA and video
  MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV, GIF and audio extraction, with codec,
  bitrate, resolution and sample-rate settings in Settings → Media Conversion.
- **PDF → DOCX/ODT**: not available — no reliable local layout-preserving engine exists
  (LibreOffice has no export filter for PDF imports). Best alternatives: PDF → TXT (with
  OCR), PNG and JPG; these targets are advertised instead.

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
- **TXT extraction** → OOXML/ODF parsers, `textutil`, LibreOffice-converted OOXML for
  legacy DOC/XLS/PPT, PDFKit (+Vision OCR), Vision OCR for images.
- **Images** → ImageIO/CoreGraphics (FFmpeg fallback for WebP encoding); **PDF** → PDFKit;
  **audio/video** → **FFmpeg** with AVFoundation fallback; **transcription** → whisper.cpp.

Visual regression tests (`Tests/QuickCastTests/VisualRegressionTests.swift`) convert
realistic fixtures (`Tests/Fixtures/rich_cv.docx`, `rich_sheet.xlsx`, `rich_slides.pptx`)
and compare rendered pages pixel-for-pixel against a LibreOffice reference render.

## Known limitations

- **PDF → editable DOCX/ODT** is not available: a PDF stores positioned glyphs and images,
  not an editable document model, and LibreOffice has no export filter for PDF-imported
  documents. QuickCast advertises and supports PDF → TXT (with OCR), PNG and JPG instead.
- **Fonts**: the original proprietary fonts (Aptos, Calibri, Cambria, Segoe UI, Consolas,
  …) cannot be legally redistributed; QuickCast offers to install the closest open-source
  families (Inter, Carlito, Caladea, Source Code Pro, …) with all available weights/styles
  with the user's permission, after showing the exact name, reason and suggested replacement.
  Embedded fonts are used for rendering only when their OS/2 embedding flags permit it;
  restricted or bitmap-only embedded fonts are reported with their flags and replaced only
  after the user accepts the warning. Embedded fonts are document-scoped and never installed
  system-wide. Choosing "Continue with Available Fonts" explicitly accepts possible
  differences in width, weight, line breaks and layout; remembered choices apply
  automatically to later conversions until reset in Settings → Fonts. Pixel-identical
  output to Microsoft Word still requires Word and the original licensed fonts; LibreOffice
  is the closest free engine.
- **Embedded font formats**: DOCX `.odttf` obfuscation, raw SFNT files, PPTX EOT
  `.fntdata` (uncompressed or `0x50`-XOR variants), XLSX `xl/fonts` and ODF `Fonts/` are
  decoded and integrity-checked by QuickCast. MicroType Express-compressed EOT (used by
  some PowerPoint files) is recognized as an embedded declaration but not decoded by
  QuickCast; those faces are left to LibreOffice's own embedded-font importer rather than
  forcing an install or substitution prompt. Restricted-license and bitmap-only embedded
  outlines are never extracted for rendering.
- Font matching for an original that is not installed and has no metric-compatible open
  counterpart cannot know the original's exact character widths; it ranks local families
  by category-typical metrics, width/weight/style hints and script coverage, and shows the
  rationale before substitution. Pixel-identical output still requires the original font.
- Office conversions require LibreOffice (`brew install --cask libreoffice`) for layout
  preservation; without it those targets are hidden.
- **PDF password removal** uses the free `qpdf` CLI when installed; PDFKit cannot remove
  passwords. Adding a password works without dependencies.
- **Media codecs**: AVFoundation cannot encode FLAC/OGG/Opus/WMA or most containers; those
  targets require FFmpeg and are hidden without it. Conversions always transcode (no
  container-renaming); codec/bitrate/sample-rate/resolution settings apply.
- **Transcription**: audio/video Extract Text requires whisper.cpp; the ~148 MB base model
  is downloaded on first use. Long media transcription time grows with duration. No audio
  leaves the machine once the model is present.
- **Ebooks**: EPUB and MOBI (uncompressed/PalmDOC) are parsed; HUFF/CDIC MOBI and KF8/AZW3
  are not supported. RAR/7Z archive extraction requires 7-Zip or unar; archive recursion is
  capped at depth 2 and 250 MB per file. DRM-protected files are not supported.
- **PDF compress** re-rasterizes pages (most effective for image-heavy PDFs).
- Per-action custom shortcuts are not yet implemented; the global Quick Tools shortcut
  is configurable.
- The synchronous AVFoundation APIs are deprecated on macOS 13+; they still function and
  a migration to the async `load` API is planned.
