# QuickCast

A free, native macOS radial-menu utility — a Luma Ring alternative. Drag a file, hold
**⌥ Option**, and the right tools appear in a polished ring under your cursor. Press
**⌥ Option + ⌘ Command** (or the configurable global hotkey) with nothing selected for
the Quick Tools ring.

Files are processed **locally on your Mac**. No subscriptions, no accounts, no analytics
and no uploads. Network access is used only to download open-source fonts or the local
speech model when needed (both optional and configurable).

**Prebuilt app:** download the latest ad-hoc-signed DMG from
[GitHub Releases](https://github.com/AlexeySharunov0/QuickCast-/releases/latest), or follow
the complete [step-by-step build and install guide](#install--build-from-zero) below.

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
| **Image** | Convert HEIC/PNG/JPEG/WebP/GIF/TIFF/BMP/SVG/RAW/PDF · Compress (quality) · Resize (width/height + aspect) · Crop · Remove/replace background (Vision) · Add shadow · Blur faces · Redact/Annotate (visual editor) · Read QR · Collage · Image info · batch · Extract Text (OCR) |
| **PDF** | Reorder/delete pages (visual) · Compress · Page numbers · **Sign Document** (draw/type/import, place, move, resize, zoom) · Fill forms · Protect / remove password · PDF↔images · Extract Text (per-page OCR fallback) · OCR (Vision) |
| **Documents** | Layout-preserving Office conversion via **LibreOffice headless** — DOC/DOCX/DOCM/RTF/ODT/HTML/XLS/XLSX/XLSM/ODS/CSV/PPT/PPTX/PPTM/ODP → PDF and other Office formats · Plain text/Markdown → PDF (built-in) · Extract Text (documents, PDF, images, iWork, ebooks, archives, media) |
| **Video** | Convert MP4/MOV/MKV/WebM/AVI/WMV/M4V/MPEG/3GP/TS/FLV via **FFmpeg** (codec, bitrate and resolution from Settings) · Extract audio (all audio formats) · GIF · Compress · Trim · Speed · Remove audio · Extract frames · Transcribe. Compress/Trim/Speed/Mute/Frames use FFmpeg so MKV/WebM/AVI/WMV work. |
| **Audio** | Convert MP3/M4A/AAC/WAV/AIFF/FLAC/OGG/Opus/CAF/WMA via **FFmpeg** (codec, bitrate and sample rate from Settings) · Compress · Trim · Speed · Extract from video · Transcribe. Trim/speed keep the original container when FFmpeg is installed. |
| **Extract Text** | DOC/DOCX/DOCM/RTF/ODT/TXT/HTML/XML/Markdown, XLS/XLSX/XLSM/ODS/CSV, PPT/PPTX/PPTM/ODP, Pages/Numbers/Keynote (legacy XML, or local app export with Automation permission), PDF (page-by-page OCR for scans), images (PNG/JPEG/HEIC/TIFF/BMP/GIF/WebP via Vision OCR), audio/video (local Whisper + frame OCR), EPUB/MOBI, ZIP/TAR/GZ/BZ2/XZ/ZST/7Z/RAR (recursive), JSON/YAML/TOML/SQL/log/INI/source code |
| **Files** | File Shelf (floating staging area) |
| **Quick Tools** | Clipboard history (search + favorites) · Keep Awake · Clean Keyboard |

QuickCast deliberately omits actions macOS already provides: Duplicate, Rename, Move,
Copy, Compress/Extract archive, AirDrop, Get Info, Open, Show in Finder, Copy Path,
Screenshot, Emoji picker, Color picker, Dark/Light, Lock, Mute, Mission Control and Focus.

All actions are configurable from **Settings → Ring Actions** (Enable all advertised actions is one click). Converted files are written next to the original, or into a folder chosen in **Settings → Behavior**. Long FFmpeg jobs show a Cancel button. The menu bar lists recent files and Repeat last action. UI language can be English or Russian.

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

## Requirements

### To build and run

| Requirement | Details |
| --- | --- |
| **Mac** | **Apple Silicon** (M1 or newer). `Scripts/build.sh` compiles only `arm64`; Intel Macs are not supported. |
| **macOS** | **14 Sonoma or later**. Use a macOS version supported by the Xcode version you install (current Xcode releases generally need the latest Sonoma/Sequoia release). |
| **Swift toolchain** | **Swift 6.x / Xcode 16 or newer** (full Xcode, or matching Command Line Tools for Xcode 16+). `Package.swift` declares `swift-tools-version:6.0`. Check with `swift --version`. |
| **Git** | To clone the repository (or download the ZIP from GitHub). Check with `git --version`. |
| **Network** | For cloning, installing Homebrew packages/fonts, optional speech-model download, and optional font-source checks. The app works offline once its dependencies are installed. |
| **Apple Developer account** | **Not required** for local builds. QuickCast is ad-hoc signed locally; it is not notarized. |

There are **no Swift package dependencies to fetch**; the build only needs the Swift
toolchain and macOS SDK.

### Optional runtime engines

QuickCast builds and runs without these. If an engine is missing, the related actions are
hidden or report a clear error; the rest of the app still works. Installing all of them
enables every advertised feature.

| Engine | Enables | Install (Homebrew, Apple Silicon) |
| --- | --- | --- |
| **LibreOffice** | Layout-preserving Office conversions (DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP) and legacy DOC/XLS/PPT text extraction | `brew install --cask libreoffice` |
| **FFmpeg / ffprobe** | Full audio/video codec matrix, GIF, WebP encoding, and WebP OCR fallback when ImageIO lacks a WebP codec | `brew install ffmpeg` |
| **whisper.cpp** (`whisper-cli`) | Local audio/video transcription; the ~148 MB base model downloads on first use | `brew install whisper-cpp` |
| **7-Zip and/or unar** | 7Z and RAR extraction | `brew install sevenzip unar` |
| **qpdf** | Removing passwords from encrypted PDFs (PDFKit cannot remove them) | `brew install qpdf` |
| **fontconfig** (`fc-cache`) | Refreshing the font cache after QuickCast installs an original font | `brew install fontconfig` |
| **Pages, Numbers, Keynote** | Extracting modern iWork `.iwa` documents through a private local Apple-app export | Install from the Mac App Store; requires macOS Automation permission |

Homebrew is not mandatory if you install these tools another way, but on Apple Silicon it is
the simplest route. Its default prefix is `/opt/homebrew`.

If **LibreOffice** or another GUI app is blocked by Gatekeeper after installation, launch it
once manually and approve it before using it from QuickCast.

## Install & build from zero

Follow these steps in order. They assume a fresh Apple Silicon Mac with macOS 14+ and an
internet connection.

### 1. Install Xcode / Command Line Tools and Git

```bash
xcode-select --install          # installs Command Line Tools (includes git)
# If you use full Xcode from the App Store or developer.apple.com instead:
# sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
# sudo xcodebuild -license accept

swift --version                 # must show Swift 6.x
git --version
```

If `swift --version` shows Swift 5.x, install **Xcode 16 or newer** (or the matching newer
Command Line Tools). Command Line Tools alone are enough when they provide Swift 6 and the
macOS SDK; full Xcode is the least surprising option. No iOS SDK or Apple Developer
membership is needed.

### 2. Install Homebrew and the optional engines

If Homebrew is not installed yet:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
```

Add the `eval ...` line to `~/.zprofile` if `brew` is not found in new terminals. Then:

```bash
brew install fontconfig ffmpeg whisper-cpp sevenzip unar qpdf
brew install --cask libreoffice
```

Install **Pages**, **Numbers** and **Keynote** from the Mac App Store only if you need
modern iWork Extract Text. The first iWork extraction will ask for Automation permission.

All of these are optional for launching QuickCast. Related features are hidden or explain
which engine is missing if you skip them.

### 3. Clone the repository

```bash
git clone https://github.com/AlexeySharunov0/QuickCast-.git
cd QuickCast-
```

The repository directory name ends with a hyphen (`QuickCast-`). If you downloaded a ZIP
instead, extract it and open a Terminal in that folder. The helper scripts in `Scripts/`
are executable in Git; if your copy lost that bit, run:

```bash
chmod +x Scripts/*.sh
```

### 4. Build the app

```bash
swift --version                 # Swift 6.x required
./Scripts/build.sh
```

This runs a release build for `arm64`, creates `build/QuickCast.app`, copies
`Resources/Info.plist`, and ad-hoc signs the bundle with `codesign --sign -`. The first
build may take a few minutes. No Apple Developer identity is needed.

Useful variants:

```bash
CONFIGURATION=debug ./Scripts/build.sh    # debug build
./Scripts/make-dmg.sh                     # package build/QuickCast.app into build/QuickCast.dmg
codesign --verify --deep --strict build/QuickCast.app   # sanity-check the bundle
```

### 5. Install and launch

Recommended — install into `/Applications` and launch:

```bash
./Scripts/install.sh
```

`install.sh` does **not** rebuild; it installs the existing `build/QuickCast.app`, replaces
any older `/Applications/QuickCast.app`, and opens it. (If `build/QuickCast.app` is missing,
the script builds it first.) Alternatively, drag `build/QuickCast.app` to Applications in
Finder, or test it in place with:

```bash
open build/QuickCast.app
```

`./Scripts/run.sh` rebuilds and opens the app from `build/` without copying it to
Applications. QuickCast is a menu-bar utility, so look for its icon in the menu bar rather
than the Dock.

### 6. Grant macOS permissions

On first launch:

1. **Accessibility (required)** — QuickCast asks you to enable it. Open **System Settings →
   Privacy & Security → Accessibility** and switch **QuickCast** on. This is required for
   Option-drag detection and keyboard navigation. You can open the pane directly with:

   ```bash
   open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
   ```

2. **Input Monitoring (optional, if keyboard features do not work)** — if Option-drag works
   but the global hotkey, ←/→ navigation, or Clean Keyboard do not, open **System Settings →
   Privacy & Security → Input Monitoring** and enable QuickCast, then relaunch the app.

3. **Desktop, Documents, Downloads** — macOS asks when QuickCast processes files in those
   folders. Approve the folders you use; you can manage this later in **Privacy & Security →
   Files and Folders**.

4. **Automation (optional)** — the first time you extract text from a modern Pages, Numbers
   or Keynote document, macOS asks whether QuickCast may control that app. Allow it for each
   app you use. QuickCast opens a private temporary copy and exports it locally. You can
   change this later in **System Settings → Privacy & Security → Automation**.

5. **Font installation** needs no admin permission: QuickCast installs explicitly requested
   original fonts into `~/Library/Fonts`. Network access is needed to verify/download from
   Google Fonts or Fontsource; proprietary fonts are never offered as downloads.

**After rebuilding the app** (including after `git pull` + `./Scripts/build.sh`), the
ad-hoc signature changes, so macOS may treat the existing Accessibility grant as stale.
If QuickCast no longer sees Option-drag after a rebuild, run:

```bash
tccutil reset Accessibility com.alexeysharunov.quickcast
open "/Applications/QuickCast.app"
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
```

Then switch QuickCast back on. A first-time install normally does not need this reset.

### 7. Verify the installation

1. The QuickCast icon is in the menu bar. Open its menu to reach Settings.
2. Hold **⌥ Option** while dragging a file; the contextual ring should appear under the
   cursor. Releasing Option over a segment runs the action.
3. Hold **⌥ Option + ⌘ Command** (or the configured global hotkey) with nothing selected to
   open Quick Tools.
4. Open **Settings → Conversion Engine** and **Settings → Transcription** to confirm which
   optional tools QuickCast found. **Settings → Fonts** builds the local font catalog.
5. Drag a PDF and check that **Sign Document** and **Extract Text** appear; drag a Word/Excel
   file and check that **Extract Text** appears.

Optional automated verification (from the repository root; takes several minutes):

```bash
swift test
```

The suite covers the core engines and reports skips when an optional engine/font/network
fixture is unavailable. It does not change your installed app or documents.

### 8. Update QuickCast later

From a source checkout:

```bash
cd QuickCast-
git pull --ff-only
./Scripts/build.sh
./Scripts/install.sh
```

If Accessibility stops working after the rebuild, use the reset steps in section 6. After
updating Homebrew dependencies (optional): `brew upgrade ffmpeg whisper-cpp sevenzip unar qpdf fontconfig`
and `brew upgrade --cask libreoffice`.

### 9. Uninstall (optional)

```bash
pkill -f "/Applications/QuickCast.app/Contents/MacOS/QuickCast" 2>/dev/null || true
rm -rf /Applications/QuickCast.app
tccutil reset Accessibility com.alexeysharunov.quickcast 2>/dev/null || true
# Optional — removes app data, signatures, font cache and remembered settings:
rm -rf "$HOME/Library/Application Support/QuickCast"
defaults delete com.alexeysharunov.quickcast 2>/dev/null || true
```

Installed fonts live in `~/Library/Fonts` and are intentionally **not** deleted by removing
the app. If you installed original fonts through QuickCast, remove them first in **Settings →
Fonts** (only QuickCast-tracked files are removed). To reset every permission prompt too, use
`tccutil reset All com.alexeysharunov.quickcast` (optional).

## Install from a GitHub Release (DMG)

The latest ad-hoc-signed DMG is at
[GitHub Releases](https://github.com/AlexeySharunov0/QuickCast-/releases/latest).

1. Download `QuickCast-0.1.0.dmg`.
2. Open the DMG and drag **QuickCast** to **Applications**.
3. Eject the DMG and open QuickCast from Applications.
4. Grant Accessibility as described in step 6.

The release is **not notarized by Apple** because this is a free, ad-hoc-signed build. On
first launch macOS may say it cannot verify the developer. If you trust the source, open
**System Settings → Privacy & Security**, find the blocked QuickCast message, and click
**Open Anyway**; then launch again. Alternatively remove the quarantine attribute from the
installed copy:

```bash
xattr -dr com.apple.quarantine /Applications/QuickCast.app
open /Applications/QuickCast.app
```

Only do this for a build you trust. The app remains ad-hoc signed; this removes the
download-quarantine flag, it does not turn it into a notarized app. For a signed/notarized
distribution, a paid Apple Developer ID is required (out of scope for this free build).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `swift: command not found` | Install Command Line Tools: `xcode-select --install`. For full Xcode: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`. |
| `swift-tools-version:6.0` / tools version error | Xcode/Command Line Tools are too old. Install Xcode 16 or newer (Swift 6.x); verify `swift --version`. |
| Build fails with unsupported architecture / Intel Mac | QuickCast's build script targets **arm64 only**. Use an Apple Silicon Mac. |
| Ring does not appear while dragging with Option | Accessibility is off or stale. Enable QuickCast in **Privacy & Security → Accessibility**; after a rebuild run `tccutil reset Accessibility com.alexeysharunov.quickcast`, relaunch, and re-enable. |
| Global hotkey / keyboard navigation does not work | Enable QuickCast in **Privacy & Security → Input Monitoring**, then relaunch. |
| An action is missing from the ring | The required optional engine is missing. Check **Settings → Conversion Engine / Transcription**, install it (see step 2), restart QuickCast. |
| LibreOffice conversions do nothing | Confirm `/Applications/LibreOffice.app` starts manually, then restart QuickCast. Without LibreOffice those conversion targets are intentionally hidden. |
| `Install Original Fonts` is disabled or locked | At least one missing font must have a verified Google Fonts/Fontsource original with an accepted OFL/Apache/UFL license and either cached files or an active network connection. Proprietary originals (Aptos, Calibri, …) are never downloadable; see the dialog's status/source/license lines. |
| Modern Pages/Numbers/Keynote extraction fails | Install the corresponding Apple app and allow QuickCast in **Privacy & Security → Automation**. The app may open during export; the export times out after 90 seconds. |
| macOS blocks the downloaded DMG/app | Ad-hoc builds are not notarized. Use **System Settings → Privacy & Security → Open Anyway**, or `xattr -dr com.apple.quarantine /Applications/QuickCast.app` only if you trust the build. |
| `brew: command not found` | Run `eval "$(/opt/homebrew/bin/brew shellenv)"`, or add it to `~/.zprofile`. |
| Whisper model download fails | Check network access; the model is downloaded on first transcription from Hugging Face. Retry from a stable connection. |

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
