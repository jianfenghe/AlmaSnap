import AppKit
import Foundation
import SwiftUI

// MARK: - SwiftUI Bridge & ViewModel

private final class PermissionGuideState: ObservableObject {
    @Published var screenGranted: Bool = false
    @Published var accessibilityGranted: Bool = false
    @Published var doubleTapEnabled: Bool = true
    @Published var showMoveToApplicationsBanner: Bool = false

    let appURL: URL

    init(appURL: URL) {
        self.appURL = appURL
        self.showMoveToApplicationsBanner = ApplicationsRelocation.shouldOfferMoveBanner(for: appURL)
    }
}

private struct PermissionGuideRootView: View {
    @ObservedObject var state: PermissionGuideState
    let onOpenScreenSettings: () -> Void
    let onOpenAccessibilitySettings: () -> Void
    let onMoveToApplications: () -> Void
    let onRevealInFinder: () -> Void
    let onRelaunch: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("权限引导")
                        .font(.system(size: 19, weight: .semibold))
                    Text("窗口已置顶")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Text("点击下方「去设置」，在系统设置中开启对应权限即可。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if state.showMoveToApplicationsBanner {
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("建议先移入「应用程序」再授权")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("当前在临时或下载目录运行，移入后权限与开机自启更稳定。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    Button("移入并重启", action: onMoveToApplications)
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.75)
                )
            }

            // Grouped macOS Settings-style permission cards
            VStack(spacing: 0) {
                PermissionRowView(
                    symbolName: "viewfinder",
                    symbolTint: .blue,
                    title: "屏幕录制",
                    subtitle: state.screenGranted
                        ? "已就绪，可以正常截图"
                        : "截图必需 · 在系统设置开启后需重启生效",
                    badgeText: state.screenGranted ? "已授权" : "未授权",
                    badgeStyle: state.screenGranted ? .granted : .pending,
                    buttonTitle: "去设置",
                    action: onOpenScreenSettings
                )

                Divider()
                    .padding(.leading, 56)

                PermissionRowView(
                    symbolName: "command",
                    symbolTint: .indigo,
                    title: "辅助功能",
                    subtitle: !state.doubleTapEnabled
                        ? "当前已关闭双击修饰键触发"
                        : (state.accessibilityGranted
                           ? "已就绪，全局双击 ⌘ 触发已生效"
                           : "用于全局双击 ⌘ 触发 · 勾选后自动生效"),
                    badgeText: !state.doubleTapEnabled
                        ? "未启用"
                        : (state.accessibilityGranted ? "已授权" : "未授权"),
                    badgeStyle: !state.doubleTapEnabled
                        ? .optional
                        : (state.accessibilityGranted ? .granted : .pending),
                    buttonTitle: "去设置",
                    action: onOpenAccessibilitySettings
                )
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

            // Footer
            HStack(spacing: 10) {
                Button(action: onRevealInFinder) {
                    Label(Self.revealInFinderButtonTitle, systemImage: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.link)
                .foregroundStyle(.secondary)
                .help("在 Finder 中定位 \(state.appURL.lastPathComponent)")

                Spacer()

                if state.screenGranted {
                    Button("开始使用", action: onClose)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                } else {
                    Button("稍后", action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                    Button("已授权，重启生效", action: onRelaunch)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                }
            }
        }
        .padding(.top, 34)
        .padding(.horizontal, 22)
        .padding(.bottom, 20)
        .frame(width: 444)
    }

    static let revealInFinderButtonTitle = "在 Finder 中显示应用位置"
}

private enum BadgeStyle {
    case granted
    case pending
    case optional
}

private struct PermissionRowView: View {
    let symbolName: String
    let symbolTint: Color
    let title: String
    let subtitle: String
    let badgeText: String
    let badgeStyle: BadgeStyle
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(symbolTint.opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(symbolTint)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                    statusPill
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(buttonTitle, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var statusPill: some View {
        let fg: Color = switch badgeStyle {
        case .granted: .green
        case .pending: .orange
        case .optional: .secondary
        }
        let bg: Color = switch badgeStyle {
        case .granted: Color.green.opacity(0.14)
        case .pending: Color.orange.opacity(0.14)
        case .optional: Color.primary.opacity(0.06)
        }

        HStack(spacing: 3) {
            if badgeStyle == .granted {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
            }
            Text(badgeText)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(bg, in: Capsule())
    }
}

// MARK: - Window Controller

/// Floating, always-on-top onboarding panel that tracks live Screen Recording and
/// Accessibility permission status and offers one-click relaunch.
public final class PermissionGuideWindowController: NSObject, NSWindowDelegate {
    public let panel: NSPanel
    public let appURL: URL

    private let state: PermissionGuideState
    private var pollTimer: Timer?
    private var hasTriggeredSystemScreenPrompt = false
    private var pendingInitialCenterScreen: NSScreen?
    private var lastAutoCenteredOrigin: NSPoint?
    private var isCentering = false

    public var onMoveToApplications: (() -> Void)?
    public var onRelaunch: (() -> Void)?
    public var onStatusRefreshed: (() -> Void)?
    public var onClosed: (() -> Void)?

    public var isVisible: Bool {
        panel.isVisible
    }

    public init(appURL: URL = Bundle.main.bundleURL) {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 444, height: 296),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.title = "AlmaSnap 权限引导"
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        self.panel = p
        self.appURL = appURL
        self.state = PermissionGuideState(appURL: appURL)
        super.init()
        p.delegate = self

        let rootView = PermissionGuideRootView(
            state: state,
            onOpenScreenSettings: { [weak self] in self?.openScreenRecordingSettings() },
            onOpenAccessibilitySettings: { [weak self] in self?.openAccessibilitySettings() },
            onMoveToApplications: { [weak self] in self?.onMoveToApplications?() },
            onRevealInFinder: { [weak self] in self?.revealInFinder() },
            onRelaunch: { [weak self] in self?.triggerRelaunch() },
            onClose: { [weak self] in self?.close() }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = .preferredContentSize
        p.contentViewController = hosting

        refreshStatus()
    }

    deinit {
        stopPolling()
        panel.delegate = nil
        panel.contentViewController = nil
    }

    public func show(doubleTapEnabled: Bool) {
        let wasVisible = panel.isVisible
        state.doubleTapEnabled = doubleTapEnabled
        refreshStatus()
        if !wasVisible {
            let screen = preferredTargetScreen()
            pendingInitialCenterScreen = screen
            centerOnScreen(screen: screen)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if !wasVisible {
            let screen = pendingInitialCenterScreen
            centerOnScreen(screen: screen)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.panel.isVisible else { return }
                // Only re-center after SwiftUI's async preferredContentSize pass if user hasn't moved it.
                if let expected = self.lastAutoCenteredOrigin,
                   hypot(self.panel.frame.origin.x - expected.x, self.panel.frame.origin.y - expected.y) < 1 {
                    self.centerOnScreen(screen: screen)
                }
                self.pendingInitialCenterScreen = nil
            }
        }
        startPolling()
    }

    public func close() {
        stopPolling()
        pendingInitialCenterScreen = nil
        lastAutoCenteredOrigin = nil
        panel.close()
    }

    public func windowWillClose(_ notification: Notification) {
        stopPolling()
        pendingInitialCenterScreen = nil
        lastAutoCenteredOrigin = nil
        onClosed?()
    }

    public func windowDidResize(_ notification: Notification) {
        guard !isCentering, let screen = pendingInitialCenterScreen else { return }
        centerOnScreen(screen: screen)
    }

    /// Updates UI badges from current macOS permission state. Returns true if any permission value changed.
    @discardableResult
    public func refreshStatus(
        screenGranted: Bool? = nil,
        accessibilityGranted: Bool? = nil
    ) -> Bool {
        let nextScreen = screenGranted ?? CaptureService.hasPermission()
        let nextAX = accessibilityGranted ?? DoubleTapMonitor.hasAccessibilityPermission()
        var changed = false
        if state.screenGranted != nextScreen {
            state.screenGranted = nextScreen
            changed = true
        }
        if state.accessibilityGranted != nextAX {
            state.accessibilityGranted = nextAX
            changed = true
        }
        return changed
    }

    internal static var revealInFinderTitleForTesting: String {
        PermissionGuideRootView.revealInFinderButtonTitle
    }

    internal static func centeredOrigin(
        for windowSize: NSSize,
        screenFrame: NSRect,
        visibleFrame: NSRect
    ) -> NSPoint {
        let rawX = screenFrame.midX - windowSize.width / 2
        let rawY = screenFrame.midY - windowSize.height / 2
        let minX = visibleFrame.minX
        let maxX = max(visibleFrame.minX, visibleFrame.maxX - windowSize.width)
        let minY = visibleFrame.minY
        let maxY = max(visibleFrame.minY, visibleFrame.maxY - windowSize.height)
        return NSPoint(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY)
        )
    }

    private func preferredTargetScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    internal func centerOnScreen(screen: NSScreen? = nil) {
        guard !isCentering else { return }
        isCentering = true
        defer { isCentering = false }

        let fittedContentSize: NSSize
        if let hosting = panel.contentViewController as? NSHostingController<PermissionGuideRootView> {
            hosting.view.layoutSubtreeIfNeeded()
            fittedContentSize = hosting.sizeThatFits(in: NSSize(width: 444, height: 2000))
        } else {
            fittedContentSize = .zero
        }
        let targetFrameSize: NSSize
        if fittedContentSize.width > 0 && fittedContentSize.height > 0 {
            targetFrameSize = panel.frameRect(forContentRect: NSRect(origin: .zero, size: fittedContentSize)).size
        } else {
            targetFrameSize = panel.frame.size
        }

        guard let targetScreen = screen ?? preferredTargetScreen() else {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: targetFrameSize), display: false)
            panel.center()
            return
        }

        let origin = Self.centeredOrigin(
            for: targetFrameSize,
            screenFrame: targetScreen.frame,
            visibleFrame: targetScreen.visibleFrame
        )
        lastAutoCenteredOrigin = origin
        panel.setFrame(NSRect(origin: origin, size: targetFrameSize), display: true)
    }

    private func startPolling() {
        stopPolling()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.refreshStatus() {
                self.onStatusRefreshed?()
            }
        }
        timer.tolerance = 0.5
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func openScreenRecordingSettings() {
        if !CaptureService.hasPermission() && !hasTriggeredSystemScreenPrompt {
            hasTriggeredSystemScreenPrompt = true
            _ = CaptureService.requestPermissionIfNeeded()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        refreshStatus()
    }

    private func openAccessibilitySettings() {
        if !DoubleTapMonitor.hasAccessibilityPermission() {
            _ = DoubleTapMonitor.requestAccessibilityPermission()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshStatus()
    }

    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([appURL])
    }

    private func triggerRelaunch() {
        onRelaunch?()
    }
}
