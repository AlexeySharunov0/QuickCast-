# QuickCast

A free, native macOS radial-menu utility — a Luma Ring alternative. Drag a file, hold
**⌥ Option**, and the right tools appear in a polished ring under your cursor. Press
**⌥ Option + ⌘ Command** (or the configurable global hotkey) with nothing selected for
the Quick Tools ring.

Files are processed **locally on your Mac**. No subscriptions, no accounts, no analytics
and no uploads. Network access is used only to download open-source fonts or the local
speech model when needed (both optional and configurable).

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
| **Image** | Convert HEIC/PNG/JPEG/WebP/GIF/TIFF/BMP/PDF · Compress (quality) · Resize (aspect) · Crop · Remove/replace background (Vision) · Add shadow · Blur faces · Redact · Annotate · Read QR · Collage · Image info · batch · Extract Text (OCR) |
| **PDF** | Reorder · Delete pages · Compress · Page numbers · **Sign Document** (draw/type/import, place, move, resize, zoom) · Fill forms · Protect with password · PDF↔images · Extract Text (per-page OCR fallback) · OCR (Vision) |
| **Documents** | Layout-preserving Office conversion via **LibreOffice headless** — DOC/DOCX/DOCM/RTF/ODT/HTML/XLS/XLSX/XLSM/ODS/CSV/PPT/PPTX/PPTM/ODP → PDF and other Office formats · Plain text/Markdown → PDF (built-in) · Extract Text (documents, PDF, images, iWork, ebooks, archives, media) |
| **Video** | Convert MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV via **FFmpeg** (codec, bitrate and resolution from Settings) · Extract audio (all audio formats) · GIF · Compress · Resolution · Trim · Speed · Extract frames · Transcribe |
| **Audio** | Convert MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA via **FFmpeg** (codec, bitrate and sample rate from Settings) · Compress · Trim · Speed · Extract from video · Transcribe |
| **Extract Text** | DOC/DOCX/DOCM/RTF/ODT/TXT/HTML/XML/Markdown, XLS/XLSX/XLSM/ODS/CSV, PPT/PPTX/PPTM/ODP, Pages/Numbers/Keynote (legacy XML, or local app export with Automation permission), PDF (page-by-page OCR for scans), images (PNG/JPEG/HEIC/TIFF/BMP/GIF/WebP via Vision OCR), audio/video (local Whisper + frame OCR), EPUB/MOBI, ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR (recursive), JSON/YAML/TOML/SQL/log/INI/source code |
| **Files** | File Shelf (floating staging area) |
| **Quick Tools** | Clipboard history (search + favorites) · Keep Awake · Clean Keyboard |

QuickCast deliberately omits actions macOS already provides: Duplicate, Rename, Move,
Copy, Compress/Extract archive, AirDrop, Get Info, Open, Show in Finder, Copy Path,
Screenshot, Emoji picker, Color picker, Dark/Light, Lock, Mute, Mission Control and Focus.

All actions are configurable from **Settings → Ring Actions**.

File types are detected by **content (magic bytes)** first, then extension, then UTType —
so a PNG renamed to `.jpg` is still treated correctly, and unsupported/corrupted files
produce a specific, actionable error instead of a generic "could not decode".

**Extract Text** opens a result window with the extracted text, the format/engine used,
warnings and failures. You can copy the text or save it as TXT, and a `.txt` copy is written
next to the source automatically. Office text is parsed from document XML (tables, shapes,
headers/footers, notes, all slides/sheets); HTML and EPUB preserve heading and list markers;
ODS and XLSX preserve sheet names; PDF pages with no text layer are OCR'd individually
(scanned/mixed PDFs keep digital text and report how many pages were OCR'd); images are OCR'd
with Vision using automatic language detection. Audio and video are transcribed locally with
whisper.cpp (video frames are also OCR'd); archives are unpacked and recursively extracted;
EPUB and MOBI ebooks are parsed. Pages, Numbers and Keynote use a legacy XML parser or, for
modern `.iwa` documents, a private export through the installed Apple app (requires Automation
permission; the original is never modified). Empty results are errors, batch extraction
reports per-file failures, and missing engines (Whisper for audio/video, 7-Zip/unar for
RAR/7Z, Pages/Numbers/Keynote for modern iWork) produce a specific explanation instead of
being silently skipped. The complete matrix is in [docs/TEXT_EXTRACTION.md](docs/TEXT_EXTRACTION.md).

## Document signing

**PDF → Sign Document** opens a three-step local flow:

1. **Create** — draw with mouse/trackpad (pressure used when available; Clear, Undo, Redo;
   transparent background), type a name with several handwriting-font previews, or import a
   PNG/JPEG (with optional background removal). Saved signatures can be reused.
2. **Preview** — check the transparent signature. Saving it to the local library is off by
   default and requires explicitly switching on “Save this signature for future use.” Saved
   signatures live only under `~/Library/Application Support/QuickCast/Signatures/`
   (restricted permissions), can be renamed/deleted, and are never uploaded.
3. **Place** — preview the PDF, navigate pages, click to place, drag to move, resize with
   corner handles (aspect ratio preserved), and zoom in/out. A ghost preview follows the
   cursor while no signature is placed; the actual overlay shows exact placement. Cancel at
   any time, or **Apply Signature**.

Applying writes a new PDF (Save dialog defaults to `document_signed.pdf`) and never changes
the original. Page count, page sizes, orientations and rotations are preserved; the signature
is placed correctly on rotated pages and can appear on multiple pages. Password-protected
PDFs are refused with an explanation. This is a **visual signature** (stamp annotation); no
cryptographic signature is created or claimed. On success QuickCast reveals the signed file
in Finder and shows a confirmation toast.

## Conversion engines

QuickCast selects the engine that actually understands each format:

| Source → target | Engine |
| --- | --- |
| Images → images / PDF | ImageIO + Core Graphics (WebP via FFmpeg when ImageIO cannot encode) |
| PDF → images / text | PDFKit (+ Vision OCR for scanned pages) |
| Audio / video | **FFmpeg** transcoding with configurable codec/bitrate/resolution; AVFoundation fallback |
| Audio / video → text | whisper.cpp + Vision OCR of video frames |
| **Office documents (DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP)** | **LibreOffice headless** — preserves columns, tables, shapes, images, headers/footers, fonts and page layout |
| Office/text → text | OOXML/ODF parser, `textutil`, and LibreOffice-converted OOXML for legacy DOC/XLS/PPT |
| Plain text / Markdown → PDF | Built-in CoreText renderer |

Office conversions are hidden from the ring when LibreOffice is not installed, so no
broken output is advertised. Install it once for free:

```bash
brew install --cask libreoffice
```

**Fonts:** QuickCast builds a persistent local font catalog from macOS system fonts,
user-installed fonts, fonts bundled with installed applications, document-embedded fonts
and cached downloads. It records family, style, weight, width, metrics, glyph/language
coverage, full/PostScript names and source, and reuses it offline. Equivalent installed
faces are recognized by internal/full/PostScript name, so a PostScript alias is not reported
as missing. Before layout-preserving document conversions QuickCast audits every referenced
font **and style slot** (Regular/Bold/Italic/Bold Italic) from OOXML styles and runs, ODF
styles, and legacy DOC/XLS/PPT via LibreOffice-converted OOXML.

Embedded fonts are content-scoped to their document: permitted faces are extracted into a
per-document cache under `Fonts/Embedded/<document-hash>/` and used for that conversion only;
they are never installed system-wide or shared. OS/2 `fsType` flags are distinguished:
restricted-license or bitmap-only fonts are reported and not used, while preview/print,
editable and installable embedding may be used for the source document; only installable
embedding (`fsType == 0`) is treated as permitting system installation. MicroType
Express-compressed EOT is recognized and left to LibreOffice's embedded-font importer.

Missing families and missing styles are resolved through verified distributors, never
unofficial sites: **Google Fonts** first, then **Fontsource**. Only OFL, Apache and UFL
licenses are accepted for automatic installation; other licenses are not installed. Source
metadata and license are cached locally. Status distinguishes a font available locally, a
font whose verified files are already in the local download cache, a font that needs an
internet connection to download, a font that needs internet **verification** because no
metadata is cached, and a font that is genuinely unavailable. Offline, an uncached open
font is never mislabeled as unavailable.

A compact **“Missing fonts detected”** dialog lists every missing family/style, its
installation status, availability, official source, license, reason and closest alternatives.
It offers exactly three paths:

1. **Install Original Fonts** — downloads only the missing style faces from the verified
   source, validates the SFNT and that the font's internal family matches, and installs into
   `~/Library/Fonts` with your permission (no administrator rights, never overwriting
   existing files). Progress is reported; after validation each font is rechecked and the
   conversion automatically resumes once nothing is missing.
2. **Use Alternative Fonts** — shows the original → alternative mapping and the matcher's
   rationale; alternatives are applied only after explicit confirmation. Choices you accept
   are remembered locally so the same alternatives do not prompt again.
3. **Continue Without Replacement** — warns clearly that missing fonts/styles may change
   formatting, spacing, pagination and appearance; the document is then converted with the
   locally available fonts. Nothing is substituted in the PDF without this consent.

There is no silent substitution, no download of proprietary fonts (Aptos, Calibri, Cambria,
Segoe UI, Consolas, …), and original documents are never modified. Settings → Fonts shows
the catalog, detects/reloads it, lets you remove **only fonts installed by QuickCast** (using
its local installation manifest), and resets remembered alternatives. Network access for
fonts happens only to verify or download open-source sources for missing fonts (for example
when a conversion needs to know whether an original can be installed), or when you explicitly
install one.

**Image fidelity:** format conversion preserves EXIF/GPS/ICC metadata, orientation, alpha
(where the target supports it) and aspect ratio. Conversions never resize or crop.

**Lossy targets:** formats that cannot represent all source information (TXT, CSV, GIF,
raster PDF pages) show an explicit note about what was not preserved.

**Media settings:** Settings → Media Conversion exposes video codec (H.264/HEVC/VP9),
video bitrate, maximum resolution, audio codec (AAC/MP3/Opus/Vorbis/FLAC/PCM), audio
bitrate and sample rate. Conversions always transcode with FFmpeg (no container renaming);
outputs are validated with ffprobe in the test suite.

## Requirements & permissions

- macOS 14 or later, Apple Silicon.
- **LibreOffice** (free) — required for layout-preserving Office document conversions
  (`brew install --cask libreoffice`).
- **FFmpeg** (free) — required for the full audio/video codec matrix, WebP output and GIF
  creation (`brew install ffmpeg`).
- **whisper.cpp** (free) — required for local audio/video transcription
  (`brew install whisper-cpp`). The GGML base model is downloaded automatically on first
  use (~148 MB).
- **Pages, Numbers, Keynote** (optional) — required for modern iWork extraction. The first
  use asks for macOS Automation permission; extraction opens a private temporary copy and
  never modifies the original.
- **7-Zip** and/or **unar** (free, optional) — for 7Z/RAR archive extraction
  (`brew install sevenzip unar`).
- **Accessibility** — required for Option-drag detection and keyboard navigation.
- **Desktop / Documents / Downloads** — macOS asks when QuickCast processes files in
  those folders (requested on first launch). Full Disk Access is optional and can be
  granted manually.
- **Automation** (optional) — only if you extract modern Pages/Numbers/Keynote documents.
  QuickCast opens a private copy in the corresponding Apple app and exports it locally.

QuickCast requests no other permissions. Files are never uploaded; network access is used
only for on-demand open-font source verification/downloads (Google Fonts and Fontsource) and
the optional local speech model (Hugging Face). iWork exports, OCR, signing and font
installation stay on this Mac.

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
- `docs/` — [architecture](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md) and
  [Extract Text format matrix](docs/TEXT_EXTRACTION.md).

## Privacy

All processing is local and non-destructive: outputs are written as new files next to
the source (or where you choose in a Save dialog), and originals are never overwritten.
Nothing is uploaded. The only network requests are on-demand Google Fonts/Fontsource
verification and downloads for missing open fonts, and the optional local Whisper model
download (Hugging Face). Signatures and installed-font metadata stay in Application Support.
