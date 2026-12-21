# Changelog

All notable changes to AlmaSnap will be documented in this file.

## [v0.1.2] - 2026-12-21

### Added
- **Pin from Clipboard** (`⌥⇧V` / menu bar / `almasnap://pin`): Float images or Finder-copied image files directly onto the screen without entering capture overlay or requiring screen recording permission.
- Seamless upgrade for v0.1.1 trigger settings JSON payloads to include `pinClipboardHotKey`.

## [v0.1.1] - 2026-12-18

### Added
- **Trigger & System Integration**: Double-tap modifier trigger (`⌘`/`⌥`/`⌃`/`⇧` with anti-accidental state machine), customizable Carbon hotkeys, Shortcut Settings panel, `almasnap://` URL scheme (`capture` / `fullscreen`), native `SMAppService` Launch at Login, and `/Applications` auto-relocation prompt.
- **Permission Onboarding**: Always-on-top permission guide window with live Screen Recording & Accessibility status checks and one-click relaunch.
- **Capture & Selection**: Multi-display ScreenCaptureKit capture (preserving existing pinned windows and shadows), hover window detection with click-to-select, 8× pixel magnifier with HEX color picker, and 8-handle selection resizing/dragging.
- **Annotations & Editing**: Rectangles (`R`), Ellipses (`O`), Tapered arrows (`A`) with draggable endpoints, Pen (`P`), Mosaic (`M`), Inline Text (`T`), auto-incrementing Numbered Steps (`N`), inline move/resize/re-edit, and standard Edit menu shortcuts inside text inputs.
- **Output & OCR**: Native `NSSavePanel` with remembered save directory, immediate PNG + lazy TIFF clipboard copy, proportional corner & scroll/trackpad zoom for pinned floating windows, and split-view local Vision OCR (`I`) isolated in an `--ocr-worker` subprocess to reclaim model memory.
- **About Window**: Native About AlmaSnap panel with version copy support.
