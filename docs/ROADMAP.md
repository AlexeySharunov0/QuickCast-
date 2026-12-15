# QuickCast — Roadmap

The application is developed in phases. Only actions with a real, implemented handler
appear in the rings — nothing is shipped as a fake button.

## Phase 1 — Foundation ✅ (delivered)

- [x] Native macOS menu-bar application (accessory, no Dock icon).
- [x] Global input monitoring (Option-drag detection + Option+Command Quick Tools).
- [x] Radial overlay appearing at the cursor, with hover highlight and animation.
- [x] Contextual rings per file type.
- [x] Five visual styles, dark/light theme, accent color.
- [x] Settings window.
- [x] Real seed actions: file ops (copy path / reveal / open / info), image
      convert-to-PNG/JPEG, Quick Tools (Keep Awake, Color Picker, Dark/Light, Lock,
      Screenshot).
- [x] Unit tests and a headless preview-render command for visual QA.

## Phase 2 — Image, PDF & file tools

### Image ring
- [ ] Convert HEIC/WebP/… (full format matrix)
- [ ] Compress (with size preview)
- [ ] Resize
- [ ] Crop
- [ ] Remove background (Vision subject-lifting)
- [ ] Add background/shadow
- [ ] Annotate & redact
- [ ] Blur faces (Vision face detection)
- [ ] Extract QR codes (CIDetector)
- [ ] Collage
- [ ] Batch conversion

### PDF ring
- [ ] Merge, split, reorder, rotate, delete pages (PDFKit)
- [ ] Compress
- [ ] Page numbers
- [ ] Sign, fill forms
- [ ] Add/remove passwords (where supported)
- [ ] Convert to images / images+docs to PDF
- [ ] Extract text, OCR scanned PDFs (Vision)

### File ring
- [ ] Move, copy, rename, duplicate
- [ ] ZIP archives
- [ ] Organize by file type (with preview)
- [ ] Undo file operations
- [ ] AirDrop integration
- [ ] File Shelf

## Phase 3 — Video & audio tools

- [ ] Compress / convert (AVFoundation)
- [ ] Trim, split, merge, speed
- [ ] Extract audio / remove audio / extract frames / video→GIF
- [ ] Output resolution selection
- [ ] Batch conversion

- [ ] Audio convert (WAV/M4A/AIFF/FLAC), compress, trim, split, merge, speed
- [ ] Extract audio from video

## Phase 4 — Clipboard, floating files & Quick Tools

- [ ] Clipboard manager with searchable history and favorites
- [ ] Floating files (stay above other windows)
- [ ] Quick Tools expansion: emoji picker, Mission Control, Focus, Clean Keyboard
- [ ] Customizable keyboard shortcuts
- [ ] Configurable ring actions

## Phase 5 — Polish & distribution

- [ ] Performance optimization and a strict-concurrency audit
- [ ] App icon
- [ ] DMG installer
- [ ] Launch at login hardening (SMAppService in the signed bundle)
- [ ] Code signing / notarization instructions
