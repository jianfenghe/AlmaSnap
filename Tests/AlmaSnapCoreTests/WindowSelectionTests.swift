import XCTest
import AppKit
import CoreGraphics
@testable import AlmaSnapCore

final class WindowSelectionTests: XCTestCase {
    private func makeSolidImage(width: Int, height: Int, r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [r, g, b, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    func testFilterExcludesSystemChromeHiddenTinyAndOwnNonPinnedWindows() {
        let ownPID: pid_t = 4242
        let pinID: CGWindowID = 700
        let pinImageRect = CGRect(x: 318, y: 214, width: 120, height: 90)

        let raw: [WindowCandidate] = [
            // Valid normal app window (front-most)
            WindowCandidate(
                windowID: 100,
                frameCG: CGRect(x: 50, y: 40, width: 800, height: 600),
                layer: 0,
                alpha: 1.0,
                ownerPID: 1001,
                ownerName: "Google Chrome",
                bundleIdentifier: "com.google.Chrome"
            ),
            // Valid preserved PinWindow (own process, floating layer) -> bounds replaced by image rect
            WindowCandidate(
                windowID: pinID,
                frameCG: CGRect(x: 300, y: 200, width: 156, height: 128),
                layer: Int(CGWindowLevelForKey(.floatingWindow)),
                alpha: 1.0,
                ownerPID: ownPID,
                ownerName: "AlmaSnap"
            ),
            // Excluded: own overlay / settings window (not preserved)
            WindowCandidate(
                windowID: 701,
                frameCG: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                layer: 0,
                alpha: 1.0,
                ownerPID: ownPID,
                ownerName: "AlmaSnap"
            ),
            // Excluded: Menu Bar (layer 24)
            WindowCandidate(
                windowID: 200,
                frameCG: CGRect(x: 0, y: 0, width: 1920, height: 30),
                layer: Int(CGWindowLevelForKey(.mainMenuWindow)),
                alpha: 1.0,
                ownerPID: 1,
                ownerName: "Window Server"
            ),
            // Excluded: Dock (layer 20, localized Chinese name)
            WindowCandidate(
                windowID: 201,
                frameCG: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                layer: Int(CGWindowLevelForKey(.dockWindow)),
                alpha: 1.0,
                ownerPID: 2,
                ownerName: "程序坞",
                bundleIdentifier: "com.apple.dock"
            ),
            // Excluded: Control Center even at layer 0
            WindowCandidate(
                windowID: 202,
                frameCG: CGRect(x: 1500, y: 30, width: 400, height: 500),
                layer: 0,
                alpha: 1.0,
                ownerPID: 3,
                ownerName: "控制中心",
                bundleIdentifier: "com.apple.controlcenter"
            ),
            // Excluded: Wallpaper / Desktop layer < 0
            WindowCandidate(
                windowID: 203,
                frameCG: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                layer: -20,
                alpha: 1.0,
                ownerPID: 4,
                ownerName: "Finder",
                bundleIdentifier: "com.apple.finder"
            ),
            // Excluded: invisible alpha == 0 helper window
            WindowCandidate(
                windowID: 204,
                frameCG: CGRect(x: 100, y: 100, width: 400, height: 400),
                layer: 0,
                alpha: 0.0,
                ownerPID: 1002,
                ownerName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap"
            ),
            // Excluded: tiny 10x10 helper window
            WindowCandidate(
                windowID: 205,
                frameCG: CGRect(x: 100, y: 100, width: 10, height: 10),
                layer: 0,
                alpha: 1.0,
                ownerPID: 1002,
                ownerName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap"
            ),
            // Excluded: offscreen
            WindowCandidate(
                windowID: 206,
                frameCG: CGRect(x: 100, y: 100, width: 300, height: 300),
                layer: 0,
                alpha: 1.0,
                ownerPID: 1003,
                ownerName: "Notes",
                bundleIdentifier: "com.apple.Notes",
                isOnscreen: false
            ),
            // Valid regular Finder window (layer 0)
            WindowCandidate(
                windowID: 101,
                frameCG: CGRect(x: 200, y: 120, width: 700, height: 500),
                layer: 0,
                alpha: 1.0,
                ownerPID: 4,
                ownerName: "Finder",
                bundleIdentifier: "com.apple.finder"
            ),
        ]

        let filtered = WindowDetector.filterSelectableWindows(
            raw,
            ownPID: ownPID,
            preservedWindowIDs: [pinID],
            preservedWindowBoundsCG: [pinID: pinImageRect]
        )

        XCTAssertEqual(filtered.map(\.windowID), [100, pinID, 101])
        XCTAssertEqual(filtered[1].frameCG, pinImageRect, "Preserved pin window should snap to its visible image bounds without shadow padding")
    }

    func testHitTestRespectsZOrderAndFallsBackToFullDisplay() {
        let displayFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frontWindow = WindowCandidate(windowID: 1, frameCG: CGRect(x: 100, y: 100, width: 400, height: 300))
        let backWindow = WindowCandidate(windowID: 2, frameCG: CGRect(x: 250, y: 200, width: 500, height: 400))
        let windows = [frontWindow, backWindow]

        // Overlap area -> front window wins
        XCTAssertEqual(
            WindowDetector.hitTest(atViewPoint: CGPoint(x: 300, y: 250), displayFrameCG: displayFrame, windows: windows),
            frontWindow.frameCG
        )

        // Exposed area of back window -> back window wins
        XCTAssertEqual(
            WindowDetector.hitTest(atViewPoint: CGPoint(x: 600, y: 450), displayFrameCG: displayFrame, windows: windows),
            backWindow.frameCG
        )

        // Empty desktop / menu bar area (y = 10) -> falls back to full display bounds
        XCTAssertEqual(
            WindowDetector.hitTest(atViewPoint: CGPoint(x: 20, y: 10), displayFrameCG: displayFrame, windows: windows),
            CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
    }

    func testHitTestMultiDisplayAndOffScreenClipping() {
        // Left secondary display at negative CG coordinates
        let leftDisplay = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
        // Window partially off-screen to the left and spanning onto the primary display on the right
        let spanningWindow = WindowCandidate(
            windowID: 10,
            frameCG: CGRect(x: -300, y: 50, width: 600, height: 500)
        )
        let offLeftWindow = WindowCandidate(
            windowID: 11,
            frameCG: CGRect(x: -2020, y: 100, width: 400, height: 300)
        )

        let leftWindows = WindowDetector.windows([spanningWindow, offLeftWindow], intersecting: leftDisplay)
        XCTAssertEqual(leftWindows.count, 2)

        // Hover over spanningWindow on left display -> local x = (-300 - (-1920)) = 1620, width clipped to 300; local y = 50 - (-100) = 150
        let hitSpan = WindowDetector.hitTest(
            atViewPoint: CGPoint(x: 1700, y: 200),
            displayFrameCG: leftDisplay,
            windows: leftWindows
        )
        XCTAssertEqual(hitSpan, CGRect(x: 1620, y: 150, width: 300, height: 500))

        // Hover over offLeftWindow -> clipped at left edge x=0, width=300 (100pt off-screen trimmed)
        let hitOffLeft = WindowDetector.hitTest(
            atViewPoint: CGPoint(x: 50, y: 250),
            displayFrameCG: leftDisplay,
            windows: leftWindows
        )
        XCTAssertEqual(hitOffLeft, CGRect(x: 0, y: 200, width: 300, height: 300))
    }

    func testOverlayHoverSwitchesBetweenWindowsAndSingleClickLocks() {
        let img = makeSolidImage(width: 800, height: 600)
        let winA = WindowCandidate(windowID: 1, frameCG: CGRect(x: 40, y: 50, width: 300, height: 220))
        let winB = WindowCandidate(windowID: 2, frameCG: CGRect(x: 420, y: 100, width: 320, height: 300))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 800, height: 600),
            pixelWidth: 800,
            pixelHeight: 600,
            scale: 1,
            image: img,
            windows: [winA, winB]
        )
        let view = OverlayView(display: display)

        var lockedRect: CGRect?
        view.onSelectionLocked = { lockedRect = $0 }

        // Move over App A -> highlights App A
        view.handleMouseMoved(to: CGPoint(x: 100, y: 100))
        XCTAssertEqual(view.hoveredWindowRect, winA.frameCG)
        XCTAssertFalse(view.isLocked)

        // Move over App B -> switches immediately to App B
        view.handleMouseMoved(to: CGPoint(x: 500, y: 200))
        XCTAssertEqual(view.hoveredWindowRect, winB.frameCG)

        // Move to empty desktop -> falls back to full display
        view.handleMouseMoved(to: CGPoint(x: 10, y: 10))
        XCTAssertEqual(view.hoveredWindowRect, CGRect(x: 0, y: 0, width: 800, height: 600))

        // Move back to App A and single-click (with tiny 1.5pt trackpad jitter < dragThreshold) -> locks App A
        view.handleMouseMoved(to: CGPoint(x: 150, y: 120))
        view.handleMouseDown(at: CGPoint(x: 150, y: 120))
        view.handleMouseDragged(to: CGPoint(x: 151, y: 121))
        XCTAssertEqual(view.hoveredWindowRect, winA.frameCG, "Sub-threshold jitter should keep window highlight steady")
        view.handleMouseUp(at: CGPoint(x: 151, y: 121))

        XCTAssertTrue(view.isLocked)
        XCTAssertNil(view.hoveredWindowRect)
        XCTAssertEqual(lockedRect, winA.frameCG)
        XCTAssertEqual(view.lockedSelection, winA.frameCG)
        XCTAssertEqual(view.croppedBase?.width, 300)
        XCTAssertEqual(view.croppedBase?.height, 220)
    }

    func testOverlaySingleClickOnEmptyDesktopLocksFullDisplay() {
        let img = makeSolidImage(width: 600, height: 400)
        let winA = WindowCandidate(windowID: 1, frameCG: CGRect(x: 100, y: 100, width: 200, height: 150))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 600, height: 400),
            pixelWidth: 600,
            pixelHeight: 400,
            scale: 1,
            image: img,
            windows: [winA]
        )
        let view = OverlayView(display: display)

        view.handleMouseMoved(to: CGPoint(x: 15, y: 15))
        XCTAssertEqual(view.hoveredWindowRect, CGRect(x: 0, y: 0, width: 600, height: 400))

        view.handleMouseDown(at: CGPoint(x: 15, y: 15))
        view.handleMouseUp(at: CGPoint(x: 15, y: 15))

        XCTAssertTrue(view.isLocked)
        XCTAssertEqual(view.lockedSelection, CGRect(x: 0, y: 0, width: 600, height: 400))
        XCTAssertEqual(view.croppedBase?.width, 600)
        XCTAssertEqual(view.croppedBase?.height, 400)
    }

    func testOverlayDragOverridesWindowHoverForFreeformSelection() {
        let img = makeSolidImage(width: 800, height: 600)
        let bigWindow = WindowCandidate(windowID: 1, frameCG: CGRect(x: 20, y: 20, width: 760, height: 560))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 800, height: 600),
            pixelWidth: 800,
            pixelHeight: 600,
            scale: 1,
            image: img,
            windows: [bigWindow]
        )
        let view = OverlayView(display: display)

        // 1. Hover bigWindow, start dragging past threshold, then pull back to < minSelectionSize -> cancels instead of locking whole window
        view.handleMouseMoved(to: CGPoint(x: 100, y: 100))
        XCTAssertEqual(view.hoveredWindowRect, bigWindow.frameCG)
        view.handleMouseDown(at: CGPoint(x: 100, y: 100))
        view.handleMouseDragged(to: CGPoint(x: 140, y: 140))
        XCTAssertNil(view.hoveredWindowRect, "Crossing dragThreshold should switch cleanly to freeform drag")
        view.handleMouseDragged(to: CGPoint(x: 102, y: 102))
        view.handleMouseUp(at: CGPoint(x: 102, y: 102))
        XCTAssertFalse(view.isLocked, "Aborted freeform drag should not accidentally lock the underlying window")
        XCTAssertEqual(view.hoveredWindowRect, bigWindow.frameCG, "Aborted drag should restore hover preview")

        // 2. Drag a custom 120x90 region inside bigWindow -> locks custom region, not bigWindow
        view.handleMouseDown(at: CGPoint(x: 200, y: 150))
        view.handleMouseDragged(to: CGPoint(x: 320, y: 240))
        view.handleMouseUp(at: CGPoint(x: 320, y: 240))
        XCTAssertTrue(view.isLocked)
        XCTAssertEqual(view.lockedSelection, CGRect(x: 200, y: 150, width: 120, height: 90))
        XCTAssertEqual(view.croppedBase?.width, 120)
        XCTAssertEqual(view.croppedBase?.height, 90)
    }

    func testOverlayCrossDisplayHoverClearing() {
        let img = makeSolidImage(width: 400, height: 300)
        let d1 = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 400, height: 300),
            pixelWidth: 400,
            pixelHeight: 300,
            scale: 1,
            image: img,
            windows: [WindowCandidate(windowID: 1, frameCG: CGRect(x: 50, y: 50, width: 200, height: 150))]
        )
        let d2 = DisplayInfo(
            displayID: 2,
            frameCG: CGRect(x: 400, y: 0, width: 400, height: 300),
            pixelWidth: 400,
            pixelHeight: 300,
            scale: 1,
            image: img,
            windows: [WindowCandidate(windowID: 2, frameCG: CGRect(x: 460, y: 40, width: 220, height: 180))]
        )
        let v1 = OverlayView(display: d1)
        let v2 = OverlayView(display: d2)
        v1.onHoverActivated = { v2.clearHover() }
        v2.onHoverActivated = { v1.clearHover() }

        v1.handleMouseMoved(to: CGPoint(x: 100, y: 100))
        XCTAssertEqual(v1.hoveredWindowRect, CGRect(x: 50, y: 50, width: 200, height: 150))
        XCTAssertNil(v2.hoveredWindowRect)

        // Moving onto display 2 clears stale hover on display 1
        v2.handleMouseMoved(to: CGPoint(x: 100, y: 100))
        XCTAssertNil(v1.hoveredWindowRect)
        XCTAssertEqual(v2.hoveredWindowRect, CGRect(x: 60, y: 40, width: 220, height: 180))

        // Mouse exit clears hover cleanly
        v2.handleMouseExited()
        XCTAssertNil(v2.hoveredWindowRect)
    }

    func testOverlayHoverDrawsHighlightAndEdgeClampedBorderForFullScreen() {
        // Pure white snapshot makes dimmed (0.58) vs undimmed (1.0) and blue border trivial to assert
        let img = makeSolidImage(width: 200, height: 200, r: 1, g: 1, b: 1)
        let win = WindowCandidate(windowID: 1, frameCG: CGRect(x: 50, y: 50, width: 100, height: 100))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 200, height: 200),
            pixelWidth: 200,
            pixelHeight: 200,
            scale: 1,
            image: img,
            windows: [win]
        )
        let view = OverlayView(display: display)

        func renderBuffer() -> (CGImage, PixelBuffer)? {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let rendered = rep.cgImage, let buf = PixelBuffer(image: rendered) else { return nil }
            return (rendered, buf)
        }

        // 1. Hover over win (50..150, 50..150)
        view.handleMouseMoved(to: CGPoint(x: 100, y: 100))
        guard let (img1, buf1) = renderBuffer() else { return XCTFail("Failed to render hover preview") }
        let sx1 = CGFloat(img1.width) / view.bounds.width
        let sy1 = CGFloat(img1.height) / view.bounds.height

        let inside = buf1.color(x: Int(100 * sx1), y: Int(100 * sy1)).components!
        let outside = buf1.color(x: Int(15 * sx1), y: Int(15 * sy1)).components!
        let border = buf1.color(x: Int(100 * sx1), y: Int(48 * sy1)).components!
        XCTAssertGreaterThan(inside[0], 0.95, "Hovered window interior should stay bright, got \(inside)")
        XCTAssertLessThan(outside[0], 0.7, "Area outside hovered window should be dimmed, got \(outside)")
        XCTAssertGreaterThan(border[2], 0.75, "Hovered window border should be blue, got \(border)")
        XCTAssertLessThan(border[0], 0.3, "Hovered window border should be blue, got \(border)")

        // 2. Hover over empty desktop -> full-screen fallback; edge-clamped blue border must remain visible at screen rim (y = 1)
        view.handleMouseMoved(to: CGPoint(x: 10, y: 10))
        guard let (img2, buf2) = renderBuffer() else { return XCTFail("Failed to render full-screen hover") }
        let sx2 = CGFloat(img2.width) / view.bounds.width
        let sy2 = CGFloat(img2.height) / view.bounds.height

        let rimTop = buf2.color(x: Int(150 * sx2), y: Int(1 * sy2)).components!
        XCTAssertGreaterThan(rimTop[2], 0.75, "Full-screen hover border at screen top edge should remain visible blue, got \(rimTop)")
        XCTAssertLessThan(rimTop[0], 0.3, "Full-screen hover border at screen top edge should be blue, got \(rimTop)")
    }

    @MainActor
    func testPinWindowActiveImageRectsCGExcludesShadowInsets() {
        _ = NSApplication.shared
        let img = makeSolidImage(width: 120, height: 80, r: 0.2, g: 0.6, b: 0.9)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let expectedCG = CGRect(x: 140, y: 120, width: 120, height: 80)
        let pin = PinWindowController(image: img, atScreenRect: expectedCG, primaryHeight: primaryHeight)
        pin.show()
        defer { pin.close() }

        guard let pinID = pin.windowID else {
            return XCTFail("Expected valid PinWindowController windowID")
        }
        let rects = PinWindowController.activeImageRectsCG(primaryHeight: primaryHeight)
        guard let actual = rects[pinID] else {
            return XCTFail("Expected activeImageRectsCG to include active pin window")
        }
        XCTAssertEqual(actual.minX, expectedCG.minX, accuracy: 0.5)
        XCTAssertEqual(actual.minY, expectedCG.minY, accuracy: 0.5)
        XCTAssertEqual(actual.width, expectedCG.width, accuracy: 0.5)
        XCTAssertEqual(actual.height, expectedCG.height, accuracy: 0.5)
    }

    func testOverlayStartsDimmedUntilPointerMovesAndIgnoresStationaryClick() {
        let img = makeSolidImage(width: 800, height: 600, r: 1, g: 1, b: 1)
        let winA = WindowCandidate(windowID: 1, frameCG: CGRect(x: 40, y: 50, width: 300, height: 220))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 800, height: 600),
            pixelWidth: 800,
            pixelHeight: 600,
            scale: 1,
            image: img,
            windows: [winA]
        )
        let view = OverlayView(display: display)

        // Armed at initial cursor inside winA -> stays uniformly dimmed (no hover highlight yet)
        view.armHoverAfterPointerMotion(from: CGPoint(x: 150, y: 120))
        XCTAssertNil(view.hoveredWindowRect)

        // Synthetic mouseEntered at (0, 0) (which AppKit fires when a new overlay opens under the cursor)
        // must NOT activate hover or select full screen.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        if let enterEvent = NSEvent.enterExitEvent(
            with: .mouseEntered,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            trackingNumber: 1,
            userData: nil
        ) {
            view.mouseEntered(with: enterEvent)
        }
        XCTAssertNil(view.hoveredWindowRect, "Synthetic mouseEntered at (0,0) on window open must keep dimmed waiting state")

        // Synthetic zero-delta / sub-threshold mouseMoved at initial point must NOT activate hover
        view.handleMouseMoved(to: CGPoint(x: 150, y: 120))
        XCTAssertNil(view.hoveredWindowRect)
        view.handleMouseMoved(to: CGPoint(x: 152, y: 122))
        XCTAssertNil(view.hoveredWindowRect)

        // Stationary single-click before moving mouse is ignored (WYSIWYG)
        view.handleMouseDown(at: CGPoint(x: 150, y: 120))
        view.handleMouseUp(at: CGPoint(x: 150, y: 120))
        XCTAssertFalse(view.isLocked)
        XCTAssertNil(view.hoveredWindowRect)

        // Moving pointer past activation distance highlights winA immediately
        view.handleMouseMoved(to: CGPoint(x: 160, y: 120))
        XCTAssertEqual(view.hoveredWindowRect, winA.frameCG)

        // Now single-clicking locks winA
        view.handleMouseDown(at: CGPoint(x: 160, y: 120))
        view.handleMouseUp(at: CGPoint(x: 160, y: 120))
        XCTAssertTrue(view.isLocked)
        XCTAssertEqual(view.lockedSelection, winA.frameCG)
    }

    func testOverlayFreeformDragWorksDirectlyFromInitialDimmedState() {
        let img = makeSolidImage(width: 800, height: 600)
        let winA = WindowCandidate(windowID: 1, frameCG: CGRect(x: 20, y: 20, width: 760, height: 560))
        let display = DisplayInfo(
            displayID: 1,
            frameCG: CGRect(x: 0, y: 0, width: 800, height: 600),
            pixelWidth: 800,
            pixelHeight: 600,
            scale: 1,
            image: img,
            windows: [winA]
        )
        let view = OverlayView(display: display)

        view.armHoverAfterPointerMotion(from: CGPoint(x: 100, y: 100))
        XCTAssertNil(view.hoveredWindowRect)

        // Directly dragging from the initial dimmed state creates a freeform selection
        view.handleMouseDown(at: CGPoint(x: 100, y: 100))
        view.handleMouseDragged(to: CGPoint(x: 260, y: 220))
        view.handleMouseUp(at: CGPoint(x: 260, y: 220))
        XCTAssertTrue(view.isLocked)
        XCTAssertEqual(view.lockedSelection, CGRect(x: 100, y: 100, width: 160, height: 120))
    }
}
