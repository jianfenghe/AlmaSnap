import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// Supported modifier double-tap options.
public enum DoubleTapKey: String, CaseIterable, Codable, Equatable {
    case off
    case command
    case rightCommand
    case leftCommand
    case option
    case rightOption
    case control
    case shift

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .command: return "双击 ⌘（任意 Command）"
        case .rightCommand: return "双击右 ⌘（Right Command）"
        case .leftCommand: return "双击左 ⌘（Left Command）"
        case .option: return "双击 ⌥（任意 Option）"
        case .rightOption: return "双击右 ⌥（Right Option）"
        case .control: return "双击 ⌃（Control）"
        case .shift: return "双击 ⇧（Shift）"
        }
    }

    public var shortLabel: String {
        switch self {
        case .off: return ""
        case .command: return "⌘⌘"
        case .rightCommand: return "右⌘⌘"
        case .leftCommand: return "左⌘⌘"
        case .option: return "⌥⌥"
        case .rightOption: return "右⌥⌥"
        case .control: return "⌃⌃"
        case .shift: return "⇧⇧"
        }
    }

    public var targetModifierFlag: NSEvent.ModifierFlags {
        switch self {
        case .off: return []
        case .command, .rightCommand, .leftCommand: return .command
        case .option, .rightOption: return .option
        case .control: return .control
        case .shift: return .shift
        }
    }

    public var acceptedKeyCodes: Set<UInt16> {
        switch self {
        case .off: return []
        case .command: return [UInt16(kVK_Command), UInt16(kVK_RightCommand)]
        case .rightCommand: return [UInt16(kVK_RightCommand)]
        case .leftCommand: return [UInt16(kVK_Command)]
        case .option: return [UInt16(kVK_Option), UInt16(kVK_RightOption)]
        case .rightOption: return [UInt16(kVK_RightOption)]
        case .control: return [UInt16(kVK_Control), UInt16(kVK_RightControl)]
        case .shift: return [UInt16(kVK_Shift), UInt16(kVK_RightShift)]
        }
    }
}

/// Pure, testable state machine that detects clean double-taps of a modifier key
/// while rejecting shortcuts like ⌘C, ⌘Tab, ⌘+Click, long holds, or multi-modifier combos.
public struct DoubleTapDetector {
    private enum State: Equatable {
        case idle
        case firstDown(downTime: TimeInterval, keyCode: UInt16)
        case firstUp(upTime: TimeInterval, keyCode: UInt16)
        case secondDown(downTime: TimeInterval, keyCode: UInt16)
    }

    public var target: DoubleTapKey {
        didSet {
            if oldValue != target {
                reset()
            }
        }
    }
    public var maxHoldDuration: TimeInterval
    public var maxTapGap: TimeInterval
    public var cooldown: TimeInterval

    private var state: State = .idle
    private var lastTriggerTime: TimeInterval = -.greatestFiniteMagnitude

    private static let trackedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    public init(
        target: DoubleTapKey = .command,
        maxHoldDuration: TimeInterval = 0.25,
        maxTapGap: TimeInterval = 0.30,
        cooldown: TimeInterval = 0.50
    ) {
        self.target = target
        self.maxHoldDuration = maxHoldDuration
        self.maxTapGap = maxTapGap
        self.cooldown = cooldown
    }

    public var isIdle: Bool {
        state == .idle
    }

    public mutating func reset() {
        state = .idle
    }

    /// Call on any non-modifier keyDown or mouse button press so shortcuts like ⌘C / ⌘+Click never false-trigger.
    public mutating func handleInterrupt(timestamp: TimeInterval = 0) {
        _ = timestamp
        state = .idle
    }

    /// Process a flagsChanged event. Returns true exactly once when a clean double-tap completes.
    @discardableResult
    public mutating func handleFlagsChanged(
        keyCode: UInt16,
        flags: NSEvent.ModifierFlags,
        timestamp: TimeInterval
    ) -> Bool {
        guard target != .off else {
            state = .idle
            return false
        }

        let activeMods = flags.intersection(Self.trackedModifiers)
        let targetFlag = target.targetModifierFlag

        // Case 1: Only the target modifier is currently pressed.
        if activeMods == targetFlag {
            guard target.acceptedKeyCodes.contains(keyCode) else {
                state = .idle
                return false
            }

            switch state {
            case .idle:
                if timestamp - lastTriggerTime < cooldown {
                    return false
                }
                state = .firstDown(downTime: timestamp, keyCode: keyCode)
                return false

            case .firstUp(let upTime, _):
                if timestamp - upTime >= 0 && timestamp - upTime <= maxTapGap {
                    state = .secondDown(downTime: timestamp, keyCode: keyCode)
                } else {
                    // Timed out: treat this press as the start of a new double-tap sequence.
                    state = .firstDown(downTime: timestamp, keyCode: keyCode)
                }
                return false

            case .firstDown, .secondDown:
                // e.g. pressing both left and right Command simultaneously -> cancel.
                state = .idle
                return false
            }
        }

        // Case 2: All tracked modifiers are released.
        if activeMods.isEmpty {
            switch state {
            case .firstDown(let downTime, let firstKeyCode):
                let held = timestamp - downTime
                if keyCode == firstKeyCode && held >= 0 && held <= maxHoldDuration {
                    state = .firstUp(upTime: timestamp, keyCode: firstKeyCode)
                } else {
                    state = .idle
                }
                return false

            case .secondDown(let downTime, let secondKeyCode):
                let held = timestamp - downTime
                state = .idle
                if keyCode == secondKeyCode && held >= 0 && held <= maxHoldDuration {
                    lastTriggerTime = timestamp
                    return true
                }
                return false

            case .idle, .firstUp:
                state = .idle
                return false
            }
        }

        // Case 3: Another modifier (or combination of modifiers) is pressed -> interrupt.
        state = .idle
        return false
    }
}

/// Global + local NSEvent monitor wrapping `DoubleTapDetector`.
/// Note: Global keyboard monitoring requires macOS Accessibility permission (`AXIsProcessTrusted()`).
public final class DoubleTapMonitor {
    public var onTrigger: (() -> Void)?
    public var shouldIgnore: (() -> Bool)?
    public var onPermissionStateChanged: ((Bool) -> Void)?

    public var target: DoubleTapKey {
        get { detector.target }
        set {
            detector.target = newValue
            reconfigure()
        }
    }

    private var detector: DoubleTapDetector
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var permissionPollTimer: Timer?
    private var permissionPollAttempt = 0
    private var lastKnownTrusted: Bool = false

    private static let permissionPollBackoffIntervals: [TimeInterval] = [2.0, 4.0, 8.0, 15.0, 30.0]

    public init(target: DoubleTapKey = .command, onTrigger: (() -> Void)? = nil) {
        self.detector = DoubleTapDetector(target: target)
        self.onTrigger = onTrigger
    }

    deinit {
        stop()
    }

    /// Explicitly clear any in-flight tap state (e.g. after closing a modal alert).
    public func resetDetector() {
        detector.reset()
    }

    /// Returns whether the process is trusted for Accessibility (required for global modifier monitoring).
    public static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    /// Prompts the macOS Accessibility permission sheet if not already trusted.
    @discardableResult
    public static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func start() {
        reconfigure()
    }

    public func stop() {
        removeMonitors()
        stopPermissionPolling()
        detector.reset()
    }

    /// Call when app becomes active or menu opens so newly granted permissions take effect immediately.
    public func refreshPermissionStatus() {
        guard target != .off else {
            stopPermissionPolling()
            return
        }
        let trusted = Self.hasAccessibilityPermission()
        if trusted != lastKnownTrusted {
            lastKnownTrusted = trusted
            if trusted {
                installEventMonitors()
                stopPermissionPolling()
            } else {
                removeEventMonitors()
                startPermissionPolling()
            }
            onPermissionStateChanged?(trusted)
        } else if trusted && globalMonitor == nil {
            installEventMonitors()
        }
    }

    private func reconfigure() {
        removeMonitors()
        stopPermissionPolling()
        detector.reset()

        guard target != .off else { return }

        installWorkspaceObservers()
        let trusted = Self.hasAccessibilityPermission()
        lastKnownTrusted = trusted
        if trusted {
            installEventMonitors()
        } else {
            startPermissionPolling()
        }
    }

    private func installEventMonitors() {
        removeEventMonitors()
        let mask: NSEvent.EventTypeMask = [
            .flagsChanged,
            .keyDown,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown
        ]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.process(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.process(event)
            return event
        }
    }

    private func removeEventMonitors() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
    }

    private func installWorkspaceObservers() {
        removeWorkspaceObservers()
        // Reset detector whenever frontmost app switches (prevents ⌘Tab from ever false-triggering
        // when WindowServer intercepts the Tab keyDown). Also opportunistically re-check Accessibility
        // permission on app switch when untrusted so zero background polling is needed long-term.
        let wsCenter = NSWorkspace.shared.notificationCenter
        let activateObs = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.detector.reset()
            if !self.lastKnownTrusted {
                self.refreshPermissionStatus()
            }
        }
        let deactivateObs = wsCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.detector.reset()
        }
        workspaceObservers = [activateObs, deactivateObs]
    }

    private func removeWorkspaceObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    private func removeMonitors() {
        removeEventMonitors()
        removeWorkspaceObservers()
    }

    private func startPermissionPolling() {
        stopPermissionPolling()
        permissionPollAttempt = 0
        scheduleNextPermissionPoll()
    }

    private func scheduleNextPermissionPoll() {
        guard target != .off, !lastKnownTrusted,
              permissionPollAttempt < Self.permissionPollBackoffIntervals.count else {
            return
        }
        let interval = Self.permissionPollBackoffIntervals[permissionPollAttempt]
        permissionPollAttempt += 1
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.permissionPollTimer = nil
            self.refreshPermissionStatus()
            if !self.lastKnownTrusted {
                self.scheduleNextPermissionPoll()
            }
        }
        timer.tolerance = interval * 0.4
        permissionPollTimer = timer
    }

    private func stopPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        permissionPollAttempt = 0
    }

    private func process(_ event: NSEvent) {
        // Fast-path: ignore non-modifier keystrokes & mouse clicks when no tap sequence is in progress,
        // avoiding unnecessary AppKit/closure work on 99% of global input events.
        if event.type != .flagsChanged && detector.isIdle {
            return
        }
        if shouldIgnore?() == true {
            detector.reset()
            return
        }
        switch event.type {
        case .flagsChanged:
            if detector.handleFlagsChanged(
                keyCode: event.keyCode,
                flags: event.modifierFlags,
                timestamp: event.timestamp
            ) {
                DispatchQueue.main.async { [weak self] in
                    self?.onTrigger?()
                }
            }
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown:
            detector.handleInterrupt(timestamp: event.timestamp)
        default:
            break
        }
    }
}
