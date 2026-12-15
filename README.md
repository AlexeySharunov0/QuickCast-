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
| **PDF** | Merge · Split · Reorder · Delete pages · Rotate · Compress · Page numbers · Sign (image) · Fill forms · Protect with password · PDF↔images · Extract Text (OCR fallback) · OCR (Vision) |
| **Documents** | Layout-preserving Office conversion via **LibreOffice headless** — DOC/DOCX/DOCM/RTF/ODT/HTML/XLS/XLSX/XLSM/ODS/CSV/PPT/PPTX/PPTM/ODP → PDF and other Office formats · Plain text/Markdown → PDF (built-in) · Extract Text |
| **Video** | Convert MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV via **FFmpeg** (codec, bitrate and resolution from Settings) · Extract audio (all audio formats) · GIF · Compress · Resolution · Trim · Split · Merge · Speed · Extract frames · Transcribe |
| **Audio** | Convert MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA via **FFmpeg** (codec, bitrate and sample rate from Settings) · Compress · Trim · Split · Merge · Speed · Extract from video · Transcribe |
| **Extract Text** | Documents (DOC/DOCX/DOCM/ODT/RTF/TXT/HTML/XML/Markdown, XLS/XLSX/XLSM/ODS/CSV, PPT/PPTX/PPTM/ODP), PDF (OCR fallback for scans), images (Vision OCR), audio/video (local Whisper + frame OCR), EPUB/MOBI, ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR (recursive), JSON/YAML/TOML/SQL/log/INI/source code |
| **Files** | Organize by type (with preview) · Undo organize · File Shelf |
| **Quick Tools** | Clipboard history (search + favorites) · Keep Awake · Clean Keyboard |

QuickCast deliberately omits actions macOS already provides: Duplicate, Rename, Move,
Copy, Compress/Extract archive, AirDrop, Get Info, Open, Show in Finder, Copy Path,
Screenshot, Emoji picker, Color picker, Dark/Light, Lock, Mute, Mission Control and Focus.

All actions are configurable from **Settings → Ring Actions**.

File types are detected by **content (magic bytes)** first, then extension, then UTType —
so a PNG renamed to `.jpg` is still treated correctly, and unsupported/corrupted files
produce a specific, actionable error instead of a generic "could not decode".

**Extract Text** writes a `.txt` file next to the source and works across every supported
category. Office text is parsed from the document XML (tables, shapes, headers/footers,
notes, multiple slides/sheets); scanned PDFs and images are OCR'd with Vision; audio and
video are transcribed locally with whisper.cpp (video frames are also OCR'd); archives are
unpacked and their supported files are extracted recursively; EPUB and MOBI ebooks are
parsed. Empty results are errors, and batch extraction reports per-file failures. Actions
whose engine is missing (Whisper for audio/video, 7-Zip/unar for RAR/7Z) are hidden rather
than advertised.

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
user-installed fonts, fonts bundled with installed applications (including Microsoft Office
and LibreOffice resource folders), document-embedded fonts and previously downloaded/
cached fonts. The catalog records family, style, weight, width, metrics, language/glyph
coverage and source, is stored locally and is reused offline. Before every layout-preserving
document conversion QuickCast inspects the fonts the document uses (OOXML/ODF font tables,
RTF/HTML font declarations, and legacy DOC/XLS/PPT through LibreOffice-converted OOXML) and
validates embedded fonts. Legally usable embedded fonts are extracted into a per-document
cache, never installed system-wide and never shared with another conversion, and are used
directly for rendering. OS/2 `fsType` permissions are distinguished: restricted-license or
bitmap-only embedded fonts are not used for rendering and are reported with their flags;
preview/print, editable and installable embedding may be used for the source document;
only installable embedding (`fsType == 0`) is treated as permitting system installation or
redistribution. Missing fonts are matched by category, character widths/metrics, weight,
style and script coverage, preferring metric-compatible open families
(Calibri→Carlito, Cambria→Caladea, Arial→Arimo, Arial Narrow→Liberation Sans Narrow,
Times New Roman→Tinos, Courier New→Cousine, Georgia→Gelasio, …) rather than defaulting
everything to Inter. If fonts remain missing, a compact, non-modal, scrollable dialog lists
each missing font with its exact name, why it is unavailable, the proposed replacement and
why the matcher chose it, and whether a legal install is possible. You can install
open-source fonts (OFL/Apache/UFL, all available weights/styles) from Google Fonts into
`~/Library/Fonts` with your permission, review substitutions, retry the conversion, or
continue with the available fonts after accepting the layout warning — or close the dialog
to cancel. Substitutions you explicitly accept are remembered in the local font cache so
the same fonts do not prompt again; Settings → Fonts shows the catalog, can refresh it
(clearing cached Google Fonts availability) and can reset remembered substitutions.
Proprietary originals (Aptos, Calibri, Segoe UI, Consolas, …) are never downloaded or
bundled; original documents are never modified. Generated PDFs embed the used fonts
(LibreOffice default).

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
- **7-Zip** and/or **unar** (free, optional) — for 7Z/RAR archive extraction
  (`brew install sevenzip unar`).
- **Accessibility** — required for Option-drag detection and keyboard navigation.
- **Desktop / Documents / Downloads** — macOS asks when QuickCast processes files in
  those folders (requested on first launch). Full Disk Access is optional and can be
  granted manually.

QuickCast requests no other permissions. Files are never uploaded; network access is used
only for on-demand downloads of open-source fonts (Google Fonts) and the local speech model
(Hugging Face), and can be avoided by using already-installed fonts/models.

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
the source, and originals are never overwritten. Nothing is uploaded. The only network
requests are explicit, on-demand downloads of open-source fonts (Google Fonts) and the
local Whisper model (Hugging Face).
