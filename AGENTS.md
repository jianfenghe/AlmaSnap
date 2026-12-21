# AGENTS.md

Guidelines for AI coding agents and contributors working in the AlmaSnap repository.

## Project Overview

AlmaSnap is a lightweight native macOS menu-bar screenshot, annotation, pin-to-screen, and offline OCR utility written in Swift (`macOS 14.0+`, SwiftPM, `swiftLanguageMode(.v5)`).

- Core library: `Sources/AlmaSnapCore/` (imported with `@testable` by tests)
- Executable entrypoint: `Sources/AlmaSnap/main.swift` (supports `--ocr-worker` subprocess mode)
- Unit tests: `Tests/AlmaSnapCoreTests/` (`swift test`)
- App bundle packager: `scripts/build_app.sh` (`dist/AlmaSnap.app`)

## Documentation Standards (Strict)

All documentation is tracked in Git and shared across worktrees and contributors. Follow these five rules for every change:

1. **Single Source of Truth (No Duplication)**:
   - User quick-start, shortcuts, & privacy notes → `README.md` (English) & `README_CN.md` (Simplified Chinese). Do **not** duplicate full source file trees or internal specs here.
   - Product features, triggers, & interaction rules → `docs/SPEC.md` only.
   - Module layout, state machines, & engineering invariants → `docs/ARCHITECTURE.md` only. Do **not** copy-paste Swift function signatures into Markdown (code is the source of truth; list responsibilities and invariants instead).
   - Test suites & verification workflows → `docs/TESTING.md` only.
   - Known edge cases & roadmap → `docs/TODO.md` only.
   - Version history → `CHANGELOG.md` only.
2. **Language Split**:
   - Repository root files (`README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, `AGENTS.md`, `.github/`) use **English** (`README_CN.md` mirrors `README.md` in Simplified Chinese).
   - Technical design docs (`docs/*.md`) use **Simplified Chinese** (keep Swift/macOS API identifiers in English).
3. **Avoid Fragile or Ambiguous Phrasing**:
   - Never use relative time words (`"first version"`, `"just added"`, `"soon"`); reference explicit semantic versions (e.g., `v0.1.2`).
   - Describe UI behavior objectively instead of referencing third-party brand names (avoid brand-specific style names).
4. **Update Docs with Code (Definition of Done)**:
   - Adding/changing shortcuts, menu items, or URL schemes → update `README.md`, `README_CN.md`, and `docs/SPEC.md`.
   - Adding/removing source files or changing coordinate/rendering invariants → update `docs/ARCHITECTURE.md`.
   - Adding/removing test suites or changing test counts significantly → update `docs/TESTING.md`.
   - Resolving a `docs/TODO.md` item → remove/check it off in the same change and record user-facing changes in `CHANGELOG.md`.
5. **Privacy & Neutrality**:
   - Keep all tracked files free of local machine names, hostnames, SSH commands, absolute local user paths (`/Users/...`), personal photos, or sprint schedules.

## Key Engineering Contracts

- **Coordinate systems**:
  - ScreenCaptureKit & `Selection.rectCG` use **CG global points** (top-left of primary screen = `(0, 0)`, +Y down).
  - AppKit `NSScreen` / `NSWindow` use bottom-left origin (+Y up). Always convert via `Sources/AlmaSnapCore/Geometry.swift` (`cgRect(fromAppKit:primaryHeight:)`, `appKitRect(fromCG:primaryHeight:)`).
  - `Annotation` coordinates are stored in **selection image pixels** (top-left origin).
- **ScreenCaptureKit scaling**:
  - Multiply `SCStreamConfiguration.width` / `height` by `filter.pointPixelScale` (via `SCScreenshotManager.captureImage`). Never use deprecated `CGWindowListCreateImage` or `CGDisplayCreateImage`.
- **Rendering & anti-flip**:
  - `AnnotationRenderer.render(base:annotations:)` must draw `base` unflipped and apply local flips only for annotation drawing (`testRenderDoesNotFlipBase` guards against regressions).
  - Mosaic annotations must sample from the pre-mosaic `base` snapshot, not a flipped `CGContext`.
- **Swift 6 compiler type-checking**:
  - Avoid long chained arithmetic expressions inside view layout calculations (e.g., `ToolbarView.estimatedWidth()`); use explicit step-by-step accumulation so Swift 6.2+ type-checking stays fast.
- **Overlay dismissal, focus & global Escape safety (Never Regress)**:
  - `OverlayPanel` must use `isOpaque = false` and `isReleasedWhenClosed = false`. Order overlay panels on-screen before activating `NSApp` and calling `makeKeyAndOrderFront` on the cursor's panel.
  - Keep both local key monitoring and a global `Esc` fallback monitor active while the overlay is open so `Esc` exits even if macOS denies or steals focus.
  - `OverlayController.finish()` must thoroughly tear down every panel (`ignoresMouseEvents = true`, `alphaValue = 0`, `orderOut`, `contentView = nil`, `close()`), restore `NSCursor.arrow`, reset `DoubleTapMonitor`, and return frontmost focus to the previous app after copy/save/cancel while ignoring non-key system windows such as `NSStatusBarWindow` and `PinPanel` (`testOverlayEnterCopyClosesPanelsAndGlobalEscapeExits` and `testOverlayFocusRestoreIgnoresNonKeyStatusBarAndPinWindows` guard against regressions).
- **OCR editor synchronization**:
  - Before merging/restoring line breaks or copying in `OCRResultWindowController`, flush active `NSTextView` / IME marked text into `state.text` and write the updated text back to `NSTextView` (`testOCRCompactParagraphsFlushesRealNSTextViewAndIMEMarkedText` guards against regressions).
- **Performance & memory**:
  - Use native `NSCursor` states across overlay phases and reset to `NSCursor.arrow` on exit (`OverlayController.finish()`).
  - Run Vision OCR via `--ocr-worker` subprocess so model memory is reclaimed on exit.
  - Color sampling (`hexColor`) must crop a 1×1 region rather than reading full-screen pixel buffers.

## Verification

Before finishing code changes, run:

```bash
swift test
./scripts/build_app.sh
```
