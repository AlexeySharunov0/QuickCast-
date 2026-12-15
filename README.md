# QuickCast

A free, native macOS radial-menu utility — a Luma Ring alternative. Drag a file, hold
**⌥ Option**, and the right tools appear in a polished ring under your cursor. Press
**⌥ Option + ⌘ Command** with nothing selected for the global Quick Tools ring.

Everything runs **locally on your Mac**. There are no subscriptions, no accounts, no
analytics, no cloud processing, and no uploads.

## Current status — Phase 1

Phase 1 delivers a working, build-tested foundation:

- **Menu-bar app** (no Dock icon) with a status-item menu.
- **Global input monitoring** that detects *Option while dragging* and
  *Option + Command*.
- **Radial overlay** that appears exactly at the cursor, with a hover highlight, smooth
  entrance animation, and five visual styles (Classic Wheel, Glass, Liquid, Minimal
  Monochrome, Rounded Tiles).
- **Contextual rings** per file type (image / PDF / video / audio / document / archive).
- **Settings window** — theme, accent color, ring style, launch at login, and
  permission status.
- **Real, working actions** (see below). Unimplemented tools are *not* shown as fake
  buttons; they are added to the rings as they land in later phases.

### Implemented actions

| Ring | Actions |
| --- | --- |
| Files (any) | Copy Path, Show in Finder, Open, Get Info |
| Image | Convert to PNG, Convert to JPEG (+ file actions) |
| Quick Tools | Keep Awake, Color Picker, Dark/Light toggle, Lock Screen, Screenshot |

### Interaction model

- **Contextual ring** — start dragging a file, then hold **⌥ Option**. The ring opens at
  the cursor. Move the mouse over a segment to highlight it, then **release Option** to
  run the highlighted action. Release Option with nothing highlighted (or finish the
  drag) to dismiss. The drag itself is never disturbed — the ring is a mouse-transparent
  HUD.
- **Quick Tools ring** — hold **⌥ Option + ⌘ Command**. Highlight a tool and release the
  modifiers to run it.

## Requirements

- macOS 14 or later
- Apple Silicon (the build targets `arm64`)

## Permissions

- **Accessibility** — required to watch the Option key while a drag is in progress and to
  read the dragged file paths. On first launch QuickCast offers to open the relevant
  System Settings pane. Without it, the menu-bar "Open Quick Tools" item still works.
- **Screen Recording** — prompted by macOS only if you use the Screenshot tool.
- **Automation (System Events)** — prompted only if you use the Dark/Light toggle or
  Lock Screen tools.

QuickCast uses no other permissions and never touches the network.

## Build

```bash
# Build, assemble and ad-hoc sign QuickCast.app into ./build
./Scripts/build.sh

# Build and launch
./Scripts/run.sh

# Run the unit tests
swift test
```

The project is a Swift Package Manager workspace (no Xcode project file required). The
Swift 6.0 compiler is used; the language mode is pinned to Swift 5 for the
C-interop-heavy AppKit code, with a concurrency audit planned for Phase 5.

## Install locally

1. `./Scripts/build.sh`
2. Move `build/QuickCast.app` to `/Applications`.
3. Launch it once and grant Accessibility access when prompted.

For code signing / notarization and a DMG installer, see
[`docs/ROADMAP.md`](docs/ROADMAP.md) (Phase 5).

## Privacy

- All file processing is local.
- Originals are never overwritten; converted files are saved as new copies next to the
  original.
- No analytics, no tracking, no network calls.

## Layout

- `Sources/QuickCastCore` — pure logic (file-type detection, ring model/geometry,
  settings, image conversion, file metadata). Unit-tested.
- `Sources/QuickCast` — the AppKit/SwiftUI app shell.
- `Tests/QuickCastTests` — XCTest suite.
- `docs/` — [architecture](docs/ARCHITECTURE.md) and [roadmap](docs/ROADMAP.md).

## License

Private project. See the commit history for authorship details.
