# QuickCast — Roadmap & completion status

## Phase 1 — Foundation ✅
Menu-bar app, global input monitoring, radial overlay at the cursor, contextual rings,
five visual styles, settings, seed actions, tests, and headless preview rendering.

## Phase 2 — Image, PDF & file tools ✅ (implemented)
- **Image**: HEIC/PNG/JPEG/WebP conversion, compression (quality), aspect-preserving
  resize, interactive crop, batch, QR extraction, EXIF/GPS metadata, Vision face blur,
  redaction, Vision subject-mask background removal/replacement, shadows, collages, and
  CoreGraphics annotations.
- **PDF**: reorder, delete pages, compress, page numbers, Sign Document, form-field
  filling, password encryption, PDF↔image conversion, text extraction, and Vision OCR.
- **Files**: File Shelf (floating staging area). Finder built-ins (move, copy, rename,
  duplicate, ZIP, AirDrop, file info) are intentionally omitted. Merge/split/rotate and
  organize/undo actions were removed so the ring contains only focused, non-duplicated tools.

## Phase 3 — Video & audio tools ✅ (implemented)
- **Video**: convert MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV via FFmpeg (plus GIF
  and audio extraction), compress, resolution presets, trim, speed, frame extraction, and
  local transcription.
- **Audio**: MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA conversion via FFmpeg, compress,
  trim, speed, extraction from video, and local transcription.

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

## Phase 6 — Extraction, fonts, signing & complete media matrix ✅ (implemented)

- **Extract Text**: universal action across TXT/Markdown/HTML/XML/JSON/YAML/TOML/SQL/log/INI/
  source, DOC/DOCX/DOCM/RTF/ODT, XLS/XLSX/XLSM/ODS/CSV, PPT/PPTX/PPTM/ODP, Pages/Numbers/
  Keynote (legacy XML, or modern `.iwa` via a private local app export with Automation
  permission), PDF (PDFKit page-by-page with Vision OCR only for pages lacking text),
  images (PNG/JPEG/HEIC/TIFF/BMP/GIF/WebP via Vision OCR with automatic language detection),
  audio/video (local Whisper + video-frame OCR), EPUB/MOBI, and recursive
  ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR extraction. Results open in a window with metadata/warnings,
  Copy Text, Save TXT…, automatic `.txt` output, and per-file batch failures.
- **Font management**: catalog built from system, user, application/Office/LibreOffice,
  embedded and cached fonts with full/PostScript names, styles, weight, width, metrics,
  script coverage and source. Every layout-preserving conversion audits referenced families
  **and style slots** (including legacy DOC/XLS/PPT via converted OOXML). Equivalent
  installed fonts are recognized by internal name; embedded fonts are validated and used
  only for their source document within OS/2 `fsType` rendering permissions (restricted and
  bitmap-only faces are reported, never used; only installable embedding is installable).
  Missing originals are resolved from verified Google Fonts/Fontsource metadata with
  OFL/Apache/UFL license verification, cached metadata/offline status, and a “Missing fonts
  detected” dialog. The dialog lists every missing family/style, installation/availability
  status, source, license, reason and alternatives, and offers install original fonts
  (only missing styles; validated; user directory; no overwrite; progress; auto-resume),
  explicitly confirmed alternatives (remembered), or continue without replacement (clear
  warning). QuickCast-installed fonts can be removed in Settings → Fonts; proprietary
  originals are never downloaded; no substitution is silent.
- **Document signing**: PDF → Sign Document opens a three-step local UI. Draw (mouse/
  trackpad with pressure when available; Clear/Undo/Redo; transparent), type (handwriting
  font previews), or import PNG/JPEG (optional background removal); preview and explicit
  consent to save locally; reusable local signature library with rename/delete. Placement
  shows the PDF with page navigation, click-to-place, drag, aspect-preserving corner resize,
  zoom, and a cursor-following ghost preview. Applying writes a new PDF (default
  `document_signed.pdf`), preserves the original and page geometry/rotation, supports
  multiple/rotated pages, refuses locked PDFs, and reveals the result in Finder. Visual
  stamp only—no cryptographic claim.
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
- **Fonts**: proprietary originals (Aptos, Calibri, Cambria, Segoe UI, Consolas, …) cannot
  legally be redistributed and are never downloaded. The dialog may offer **original** fonts
  only when a verified Google Fonts/Fontsource source with an OFL/Apache/UFL license is found;
  metric-compatible open families (Inter, Carlito, Caladea, Source Code Pro, …) are offered
  only as **alternatives** and are applied only after explicit confirmation. Installation
  downloads just the missing style faces, validates the file and internal family, never
  overwrites existing fonts and can be rolled back from Settings → Fonts. Embedded fonts are
  used for rendering only when their OS/2 flags permit it; restricted/bitmap-only embedded
  fonts are reported with their flags, and unsupported licenses are never claimed installable.
  Offline status distinguishes cached files, cached metadata requiring internet, and
  uncached metadata requiring internet verification. Pixel-identical output to Microsoft Word
  still requires Word and the original licensed fonts; LibreOffice is the closest free engine.
  Remembered alternatives apply automatically until reset in Settings → Fonts; “Continue
  Without Replacement” explicitly accepts layout differences.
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
- **Extract Text limits**: OCR runs only on PDF pages without a text layer and on image
  files; embedded images inside digital documents are not OCR'd. Password-protected PDFs are
  rejected. Text in charts/SmartArt/equations may be incomplete. See
  [`docs/TEXT_EXTRACTION.md`](TEXT_EXTRACTION.md) for the full matrix.
- **PDF compress** re-rasterizes pages (most effective for image-heavy PDFs).
- **Signing** is a visual stamp annotation, not a cryptographic/digital signature (no
  certificate, chain of custody or tamper-evidence is claimed). Signed files keep the original
  pages and metadata and add a new copy; page flattening is not performed.
- **iWork extraction**: modern Pages/Numbers/Keynote files require the corresponding Apple app
  and macOS Automation permission; QuickCast exports a private temporary copy locally, with a
  90-second timeout. The app may open during extraction. Legacy XML packages are parsed
  directly. Pages/Numbers/Keynote conversion to other formats is not advertised.
- **Image OCR WebP**: quick ImageIO decoding is used where available; otherwise FFmpeg decodes
  one frame before Vision OCR. Missing FFmpeg on a Mac without a WebP ImageIO codec produces a
  clear decode error.
- Per-action custom shortcuts are not yet implemented; the global Quick Tools shortcut
  is configurable.
- The synchronous AVFoundation APIs are deprecated on macOS 13+; they still function and
  a migration to the async `load` API is planned.
