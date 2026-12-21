import AppKit
import CoreGraphics
import Foundation

/// Metadata for a single on-screen window captured in front-to-back Z-order.
public struct WindowCandidate: Equatable, Sendable {
    public let windowID: CGWindowID
    /// Window bounds in CG global points (primary display top-left origin, y down).
    public let frameCG: CGRect
    public let layer: Int
    public let alpha: CGFloat
    public let ownerPID: pid_t
    public let ownerName: String
    public let bundleIdentifier: String?
    public let title: String
    public let isOnscreen: Bool

    public init(
        windowID: CGWindowID,
        frameCG: CGRect,
        layer: Int = 0,
        alpha: CGFloat = 1.0,
        ownerPID: pid_t = 0,
        ownerName: String = "",
        bundleIdentifier: String? = nil,
        title: String = "",
        isOnscreen: Bool = true
    ) {
        self.windowID = windowID
        self.frameCG = frameCG
        self.layer = layer
        self.alpha = alpha
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.isOnscreen = isOnscreen
    }
}

/// Window-level detection, system chrome filtering, and front-to-back hit-testing
/// for WeChat-style hover-to-highlight window selection.
public enum WindowDetector {
    /// Minimum width/height (in points) for a window to be considered selectable.
    public static let minWindowSize: CGFloat = 20.0

    /// Upper bound (exclusive) for selectable window layers: excludes Dock (20),
    /// Menu Bar (24), Status items (25), popups, IME bars, and screen overlays.
    public static let maxSelectableLayerExclusive: Int = Int(CGWindowLevelForKey(.dockWindow))

    /// Non-localized macOS system UI / chrome bundle identifiers to ignore so hovering them
    /// falls back to the underlying window or the full display.
    public static let ignoredBundleIdentifiers: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.wallpaper.agent",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.apple.loginwindow",
        "com.apple.UserNotificationCenter",
        "com.apple.OSDUIHelper",
        "com.apple.Siri",
    ]

    /// Fallback owner names for system daemons without a bundle identifier (e.g. WindowServer)
    /// or environments where bundle lookup returns nil.
    public static let ignoredOwnerNames: Set<String> = [
        "Window Server",
        "WindowServer",
        "Dock",
        "程序坞",
        "WindowManager",
        "Wallpaper",
        "WallpaperAgent",
        "SystemUIServer",
        "Control Center",
        "ControlCenter",
        "控制中心",
        "Notification Center",
        "NotificationCenter",
        "通知中心",
    ]

    /// Snapshot currently visible, selectable windows from WindowServer in strict front-to-back Z-order.
    public static func captureSelectableWindows(
        ownPID: pid_t = getpid(),
        preservedWindowIDs: Set<CGWindowID> = [],
        preservedWindowBoundsCG: [CGWindowID: CGRect] = [:],
        bundleIDByPID: [pid_t: String] = [:]
    ) -> [WindowCandidate] {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var resolvedBundleIDs = bundleIDByPID
        var candidates: [WindowCandidate] = []
        candidates.reserveCapacity(rawList.count)

        for entry in rawList {
            guard let idNum = entry[kCGWindowNumber as String] as? NSNumber else { continue }
            let windowID = CGWindowID(idNum.uint32Value)

            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary else { continue }
            var rect = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(boundsDict, &rect) else { continue }

            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = CGFloat((entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0)
            let ownerPID = pid_t((entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0)
            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? ""
            let title = (entry[kCGWindowName as String] as? String) ?? ""
            let isOnscreen = (entry[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true

            let bundleID: String?
            if let cached = resolvedBundleIDs[ownerPID] {
                bundleID = cached.isEmpty ? nil : cached
            } else if ownerPID > 0 {
                let lookedUp = NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier
                resolvedBundleIDs[ownerPID] = lookedUp ?? ""
                bundleID = lookedUp
            } else {
                bundleID = nil
            }

            candidates.append(WindowCandidate(
                windowID: windowID,
                frameCG: rect,
                layer: layer,
                alpha: alpha,
                ownerPID: ownerPID,
                ownerName: ownerName,
                bundleIdentifier: bundleID,
                title: title,
                isOnscreen: isOnscreen
            ))
        }

        return filterSelectableWindows(
            candidates,
            ownPID: ownPID,
            preservedWindowIDs: preservedWindowIDs,
            preservedWindowBoundsCG: preservedWindowBoundsCG
        )
    }

    /// Pure filtering & normalization step (preserving front-to-back Z-order).
    /// Excludes system UI/chrome, hidden/transparent/tiny windows, and own non-pinned windows.
    /// Replaces preserved pin windows' bounds with their exact visual image bounds when provided.
    public static func filterSelectableWindows(
        _ candidates: [WindowCandidate],
        ownPID: pid_t,
        preservedWindowIDs: Set<CGWindowID> = [],
        preservedWindowBoundsCG: [CGWindowID: CGRect] = [:],
        minSize: CGFloat = minWindowSize
    ) -> [WindowCandidate] {
        var result: [WindowCandidate] = []
        result.reserveCapacity(candidates.count)

        for candidate in candidates {
            guard candidate.isOnscreen else { continue }
            guard candidate.alpha > 0.01 else { continue }
            guard candidate.layer >= 0, candidate.layer < maxSelectableLayerExclusive else { continue }

            let isPreservedPin = candidate.ownerPID == ownPID && preservedWindowIDs.contains(candidate.windowID)
            if candidate.ownerPID == ownPID && !isPreservedPin {
                continue
            }

            if !isPreservedPin && isIgnoredSystemWindow(candidate) {
                continue
            }

            let effectiveFrame = (isPreservedPin ? preservedWindowBoundsCG[candidate.windowID] : nil) ?? candidate.frameCG
            guard isValidWindowFrame(effectiveFrame, minSize: minSize) else { continue }

            if effectiveFrame == candidate.frameCG {
                result.append(candidate)
            } else {
                result.append(WindowCandidate(
                    windowID: candidate.windowID,
                    frameCG: effectiveFrame,
                    layer: candidate.layer,
                    alpha: candidate.alpha,
                    ownerPID: candidate.ownerPID,
                    ownerName: candidate.ownerName,
                    bundleIdentifier: candidate.bundleIdentifier,
                    title: candidate.title,
                    isOnscreen: candidate.isOnscreen
                ))
            }
        }
        return result
    }

    /// Filter a Z-ordered window list to those intersecting a specific display's CG frame.
    public static func windows(_ windows: [WindowCandidate], intersecting displayFrameCG: CGRect) -> [WindowCandidate] {
        windows.filter { w in
            let clipped = w.frameCG.intersection(displayFrameCG)
            return !clipped.isNull && clipped.width >= minWindowSize && clipped.height >= minWindowSize
        }
    }

    /// Hit-test a display-local view point (top-left origin, matching `OverlayView` bounds)
    /// against Z-ordered windows on that display.
    /// Returns the front-most matching window's rect clipped to display-local bounds,
    /// or the full display bounds (`CGRect(origin: .zero, size: displayFrameCG.size)`) as fallback.
    public static func hitTest(
        atViewPoint viewPoint: CGPoint,
        displayFrameCG: CGRect,
        windows: [WindowCandidate],
        minSize: CGFloat = OverlayView.minSelectionSize
    ) -> CGRect {
        let localBounds = CGRect(origin: .zero, size: displayFrameCG.size)
        guard localBounds.width > 0, localBounds.height > 0, localBounds.contains(viewPoint) else {
            return localBounds
        }

        for window in windows {
            let localRect = window.frameCG.offsetBy(dx: -displayFrameCG.minX, dy: -displayFrameCG.minY)
            let clipped = localRect.intersection(localBounds)
            guard !clipped.isNull,
                  clipped.width >= minSize,
                  clipped.height >= minSize else {
                continue
            }
            if clipped.contains(viewPoint) {
                return clipped
            }
        }

        return localBounds
    }

    private static func isIgnoredSystemWindow(_ candidate: WindowCandidate) -> Bool {
        if let bundleID = candidate.bundleIdentifier, !bundleID.isEmpty {
            if ignoredBundleIdentifiers.contains(bundleID) {
                return true
            }
            if bundleID.hasPrefix("com.apple.wallpaper") || bundleID.hasPrefix("com.apple.Wallpaper") {
                return true
            }
        }
        if ignoredOwnerNames.contains(candidate.ownerName) {
            return true
        }
        return false
    }

    private static func isValidWindowFrame(_ rect: CGRect, minSize: CGFloat) -> Bool {
        guard !rect.isNull, !rect.isInfinite, !rect.isEmpty else { return false }
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite else { return false }
        return rect.width >= minSize && rect.height >= minSize
    }
}
