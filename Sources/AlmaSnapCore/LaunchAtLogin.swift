import AppKit
import Foundation
import ServiceManagement

/// Represents the current macOS Login Item registration state for AlmaSnap.
public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound

    public var isEnabled: Bool {
        self == .enabled
    }

    public var menuState: NSControl.StateValue {
        switch self {
        case .enabled:
            return .on
        case .requiresApproval:
            return .mixed
        case .notRegistered, .notFound:
            return .off
        }
    }

    public var menuTitle: String {
        switch self {
        case .requiresApproval:
            return "登录时自动启动（需在系统设置允许）"
        case .enabled, .notRegistered, .notFound:
            return "登录时自动启动"
        }
    }
}

public protocol LaunchAtLoginControlling: AnyObject {
    /// True when running from an installed `.app` bundle where `SMAppService.mainApp` can register.
    var isSupportedInCurrentRuntime: Bool { get }
    var status: LaunchAtLoginStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

/// Native macOS 14+ Login Item controller backed by `SMAppService.mainApp`.
public final class SystemLaunchAtLoginController: LaunchAtLoginControlling {
    public init() {}

    public var isSupportedInCurrentRuntime: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public var status: LaunchAtLoginStatus {
        guard isSupportedInCurrentRuntime else { return .notFound }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .notRegistered
        case .notFound:
            return .notFound
        @unknown default:
            return .notRegistered
        }
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
