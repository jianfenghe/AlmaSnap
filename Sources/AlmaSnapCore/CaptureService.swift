import Foundation
import CoreGraphics
import AppKit
import ScreenCaptureKit

public enum CaptureError: Error, LocalizedError {
    case permissionDenied
    case noDisplays
    case underlying(Error)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied: return "没有屏幕录制权限，请在 系统设置 → 隐私与安全性 → 屏幕录制 里勾选 AlmaSnap。"
        case .noDisplays: return "没有找到可用的显示器。"
        case .underlying(let e): return "截图失败：\(e.localizedDescription)"
        }
    }
}

private struct ScreenSnapshot: Sendable {
    let displayID: CGDirectDisplayID
    let frameCG: CGRect
}

public enum CaptureService {
    /// Check screen recording permission without prompting.
    public static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Request / check screen recording permission.
    @discardableResult
    public static func requestPermissionIfNeeded() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        return CGPreflightScreenCaptureAccess()
    }

    /// Build a ScreenCaptureKit stream configuration for a display filter.
    /// width/height must be expressed in image pixels (points * pointPixelScale).
    public static func configuration(for displayWidthPoints: Int, displayHeightPoints: Int, scale: CGFloat, showsCursor: Bool = false) -> SCStreamConfiguration {
        let s = max(1, scale)
        let cfg = SCStreamConfiguration()
        cfg.width = max(1, Int((CGFloat(displayWidthPoints) * s).rounded()))
        cfg.height = max(1, Int((CGFloat(displayHeightPoints) * s).rounded()))
        cfg.showsCursor = showsCursor
        cfg.captureResolution = .best
        cfg.scalesToFit = false
        return cfg
    }

    @MainActor
    private static func snapshotScreens() -> (primaryHeight: CGFloat, map: [CGDirectDisplayID: ScreenSnapshot]) {
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 0
        var map: [CGDirectDisplayID: ScreenSnapshot] = [:]
        for s in screens {
            if let num = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let id = CGDirectDisplayID(num.uint32Value)
                map[id] = ScreenSnapshot(displayID: id, frameCG: cgRect(fromAppKit: s.frame, primaryHeight: primaryHeight))
            }
        }
        return (primaryHeight, map)
    }

    @MainActor
    private static func snapshotCaptureContext() -> (
        primaryHeight: CGFloat,
        map: [CGDirectDisplayID: ScreenSnapshot],
        pinnedWindowIDs: Set<CGWindowID>,
        pinnedImageRectsCG: [CGWindowID: CGRect]
    ) {
        PinWindowController.hideAllHoverUI()
        let (primaryHeight, map) = snapshotScreens()
        return (
            primaryHeight,
            map,
            PinWindowController.activeWindowIDs(),
            PinWindowController.activeImageRectsCG(primaryHeight: primaryHeight)
        )
    }

    /// Determine which window IDs belonging to this process should be excluded from screen capture.
    /// Excludes overlays, menus, and auxiliary windows while preserving pinned screenshots (`PinPanel`).
    public static func excludedWindowIDs(
        ownWindowIDs: [CGWindowID],
        preservedWindowIDs: Set<CGWindowID>,
        excludingOwnWindows: Bool
    ) -> Set<CGWindowID> {
        guard excludingOwnWindows else { return [] }
        return Set(ownWindowIDs).subtracting(preservedWindowIDs)
    }

    private static func excludedOwnWindows(
        from windows: [SCWindow],
        pid: pid_t,
        preservedWindowIDs: Set<CGWindowID>,
        excludingOwnWindows: Bool
    ) -> [SCWindow] {
        guard excludingOwnWindows else { return [] }
        let own = windows.filter { $0.owningApplication?.processID == pid }
        let excludedIDs = excludedWindowIDs(
            ownWindowIDs: own.map(\.windowID),
            preservedWindowIDs: preservedWindowIDs,
            excludingOwnWindows: excludingOwnWindows
        )
        return own.filter { excludedIDs.contains($0.windowID) }
    }

    private static func bundleIDMap(from windows: [SCWindow]) -> [pid_t: String] {
        var map: [pid_t: String] = [:]
        for w in windows {
            guard let app = w.owningApplication, !app.bundleIdentifier.isEmpty else { continue }
            map[app.processID] = app.bundleIdentifier
        }
        return map
    }

    /// Capture every display at full pixel resolution. Returns displays sorted with primary (origin 0,0) first.
    public static func captureAllDisplays(excludingOwnWindows: Bool = true) async throws -> [DisplayInfo] {
        guard CGPreflightScreenCaptureAccess() else { throw CaptureError.permissionDenied }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.underlying(error)
        }
        guard !content.displays.isEmpty else { throw CaptureError.noDisplays }

        let (_, screenMap, pinnedWindowIDs, pinnedImageRectsCG) = await snapshotCaptureContext()
        let pid = getpid()
        let ownWindows = excludedOwnWindows(
            from: content.windows,
            pid: pid,
            preservedWindowIDs: pinnedWindowIDs,
            excludingOwnWindows: excludingOwnWindows
        )
        let selectableWindows = WindowDetector.captureSelectableWindows(
            ownPID: excludingOwnWindows ? pid : -1,
            preservedWindowIDs: pinnedWindowIDs,
            preservedWindowBoundsCG: pinnedImageRectsCG,
            bundleIDByPID: bundleIDMap(from: content.windows)
        )

        // Capture all displays concurrently to minimize startup latency on multi-monitor setups.
        var results: [DisplayInfo] = []
        results.reserveCapacity(content.displays.count)
        var lastError: Error?

        await withTaskGroup(of: Result<DisplayInfo, Error>.self) { group in
            for scDisplay in content.displays {
                let displayID = scDisplay.displayID
                let frameCG = screenMap[displayID]?.frameCG ?? scDisplay.frame
                let filter = SCContentFilter(display: scDisplay, excludingWindows: ownWindows)
                let scale = max(1, CGFloat(filter.pointPixelScale))
                let cfg = configuration(for: scDisplay.width, displayHeightPoints: scDisplay.height, scale: scale)
                let displayWindows = WindowDetector.windows(selectableWindows, intersecting: frameCG)

                group.addTask {
                    do {
                        let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                        let info = DisplayInfo(
                            displayID: displayID,
                            frameCG: frameCG,
                            pixelWidth: img.width,
                            pixelHeight: img.height,
                            scale: scale,
                            image: img,
                            windows: displayWindows
                        )
                        return .success(info)
                    } catch {
                        return .failure(error)
                    }
                }
            }

            for await outcome in group {
                switch outcome {
                case .success(let info):
                    results.append(info)
                case .failure(let error):
                    lastError = error
                }
            }
        }

        if results.isEmpty {
            if let lastError { throw CaptureError.underlying(lastError) }
            throw CaptureError.noDisplays
        }

        // primary-first order: the display whose frame origin is (0,0) comes first
        results.sort { a, b in
            let ap = a.frameCG.origin == .zero ? 0 : 1
            let bp = b.frameCG.origin == .zero ? 0 : 1
            if ap != bp { return ap < bp }
            return a.frameCG.minX < b.frameCG.minX
        }
        return results
    }

    /// Capture only the primary display (faster & lighter for full-screen capture shortcut).
    public static func capturePrimaryDisplay(excludingOwnWindows: Bool = true) async throws -> DisplayInfo {
        guard CGPreflightScreenCaptureAccess() else { throw CaptureError.permissionDenied }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.underlying(error)
        }
        guard !content.displays.isEmpty else { throw CaptureError.noDisplays }

        let (_, screenMap, pinnedWindowIDs, _) = await snapshotCaptureContext()
        let scDisplay = content.displays.first {
            (screenMap[$0.displayID]?.frameCG ?? $0.frame).origin == .zero
        } ?? content.displays[0]

        let frameCG = screenMap[scDisplay.displayID]?.frameCG ?? scDisplay.frame
        let pid = getpid()
        let ownWindows = excludedOwnWindows(
            from: content.windows,
            pid: pid,
            preservedWindowIDs: pinnedWindowIDs,
            excludingOwnWindows: excludingOwnWindows
        )
        let filter = SCContentFilter(display: scDisplay, excludingWindows: ownWindows)
        let scale = max(1, CGFloat(filter.pointPixelScale))
        let cfg = configuration(for: scDisplay.width, displayHeightPoints: scDisplay.height, scale: scale)
        do {
            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return DisplayInfo(displayID: scDisplay.displayID,
                               frameCG: frameCG,
                               pixelWidth: img.width,
                               pixelHeight: img.height,
                               scale: scale,
                               image: img,
                               windows: [])
        } catch {
            throw CaptureError.underlying(error)
        }
    }
}
