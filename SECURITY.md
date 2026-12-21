# Security Policy

## Privacy & Permissions Model

AlmaSnap runs **100% locally** on your macOS device with **zero network requests, analytics, or telemetry**:

- **Screen Recording (`ScreenCaptureKit`)**: Used solely when you trigger a region or fullscreen screenshot. Captured images remain in memory, on your clipboard, or in files you explicitly save via `NSSavePanel`.
- **Accessibility (Optional)**: Used only when the global double-tap modifier trigger (`⌘` / `⌥` / `⌃` / `⇧`) is enabled, solely to observe modifier flag transitions (`NSEvent` / `CGEvent`). Keystrokes are never recorded or persisted.
- **Vision OCR**: Performed completely offline via Apple's on-device `Vision` framework inside a short-lived `--ocr-worker` subprocess. During recognition the worker writes a short-lived temporary PNG (`almasnap-ocr-<UUID>.png`) in the macOS system temporary directory and deletes it immediately after recognition completes or is cancelled (`defer`).

## Reporting a Vulnerability

If you discover a security or privacy issue, please **do not** open a public GitHub issue with exploit details. Instead, report it privately via GitHub Security Advisories on this repository, and we will investigate and address it promptly.
