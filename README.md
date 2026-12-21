# AlmaSnap (v0.1.2)

**English** | [简体中文](README_CN.md)

A lightweight, native macOS menu-bar screenshot, annotation, pin-to-screen, and offline OCR utility built with Swift, ScreenCaptureKit, and Vision.

## Demo

<p align="center">
  <a href="docs/assets/region-annotate.png"><img src="docs/assets/region-annotate.png" alt="AlmaSnap region capture with annotation toolbar" width="100%"></a>
</p>
<p align="center">
  <a href="docs/assets/ocr-split.png"><img src="docs/assets/ocr-split.png" alt="AlmaSnap offline OCR split view" width="92%"></a>
</p>
<p align="center">
  <a href="docs/assets/quick-settings.png"><img src="docs/assets/quick-settings.png" alt="AlmaSnap shortcut and trigger settings" width="76%"></a>
</p>

## Features

- **Flexible Triggers**: Double-tap a modifier key (default **double-tap `⌘`**, configurable to `⌘` / `⌥` / `⌃` / `⇧` left/right), customizable global hotkeys (`⌥⇧A` region capture, `⌥⇧⌘A` fullscreen capture, `⌥⇧V` pin image from clipboard), or URL schemes (`almasnap://capture`, `almasnap://fullscreen`, `almasnap://pin`).
- **Smart Selection**: Hover over windows to highlight and click-to-capture, or drag freely with an 8× pixel magnifier, HEX color picker, and live pixel dimensions. Resize or drag locked selections via 8 handles.
- **Rich Annotations & Editing**: Rectangles (`R`), Ellipses (`O`), Tapered Arrows (`A`) with draggable endpoints, Freehand Pen (`P`), Mosaic (`M`), Inline Text (`T`), and Auto-incrementing Numbered Steps (`N`). Move, resize, and re-edit text inline with full Undo/Redo (`⌘Z` / `⇧⌘Z`).
- **Pin & Zoom (`D` / `⌘D` / `⌥⇧V`)**: Float screenshots or clipboard images above all windows with proportional corner resizing, scroll/trackpad zoom, hover close button, and quick copy/save context menu.
- **Local Vision OCR (`I`)**: Split-view window with interactive line overlays on the left and editable text on the right, executed inside an isolated `--ocr-worker` subprocess so model memory is reclaimed immediately after recognition.
- **100% Local & Private**: No network requests, no telemetry, no cloud uploads. Everything stays on your Mac.

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Apple Silicon (`arm64`)**: Current build targets Apple Silicon by default. Universal (`arm64` + `x86_64`) Intel Mac support is planned in [`docs/TODO.md`](docs/TODO.md).
- **Xcode / Swift 6.2+** (for building from source)

## Quick Start (Build from Source)

```bash
git clone https://github.com/zafda/AlmaSnap.git
cd AlmaSnap
./scripts/build_app.sh          # Produces dist/AlmaSnap.app (local cert or ad-hoc signed)
open dist/AlmaSnap.app
```

> **Note on Gatekeeper & Permissions**:
> - If you run an ad-hoc signed or unnotarized `.app` bundle downloaded or transferred from another Mac, macOS Gatekeeper may block it on first launch. After moving `AlmaSnap.app` to `/Applications`, clear the quarantine attribute if prompted:
>   ```bash
>   xattr -cr /Applications/AlmaSnap.app
>   ```
> - On first launch outside `/Applications` or `~/Applications`, AlmaSnap offers a one-click relocation prompt so macOS Screen Recording and Launch at Login (`SMAppService`) permissions remain stable.
> - **Screen Recording** is required to capture screens; **Accessibility** is optional and only needed for global double-tap modifier detection (standard hotkeys like `⌥⇧A` and clipboard pinning `⌥⇧V` work without Accessibility or Screen Recording permission).

## Shortcuts & Actions

| Action | Default Shortcut / Trigger |
|---|---|
| Region Capture | **Double-tap `⌘`** or **`⌥⇧A`** (customizable) |
| Fullscreen Capture & Copy | **`⌥⇧⌘A`** (customizable) |
| Pin Image from Clipboard | **`⌥⇧V`** (customizable) |
| URL Schemes | `open almasnap://capture` / `almasnap://fullscreen` / `almasnap://pin` |
| Tools | `R` (Rect) · `O` (Ellipse) · `A` (Arrow) · `P` (Pen) · `M` (Mosaic) · `T` (Text) · `N` (Step) |
| Undo / Redo | **`⌘Z`** / **`⇧⌘Z`** |
| Copy to Clipboard | **`Enter`** / **`⌘C`** / Double-click selection / Click outside selection |
| Save PNG | **`⌘S`** (native Save panel) |
| Pin to Screen | **`D`** / **`⌘D`** |
| Extract Text (OCR) | **`I`** |
| Cancel | **`Esc`** / Right-click |

## Testing

```bash
swift test            # Unit & regression test suite
./Tests/e2e.sh        # Desktop E2E script (requires unlocked GUI session & permissions)
```

## Documentation

Technical design documents under `docs/` are written in Simplified Chinese (with Swift/macOS API identifiers in English):

- [`docs/SPEC.md`](docs/SPEC.md) — Product specification & interaction rules
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — Module layout, coordinate contracts, state machine, & engineering invariants
- [`docs/TESTING.md`](docs/TESTING.md) — Unit test matrix & desktop E2E guide
- [`docs/TODO.md`](docs/TODO.md) — Roadmap & known edge cases
- [`CHANGELOG.md`](CHANGELOG.md) — Release history
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — Contributor & local code-signing guide

## License

[MIT](LICENSE) © 2026 zafda
