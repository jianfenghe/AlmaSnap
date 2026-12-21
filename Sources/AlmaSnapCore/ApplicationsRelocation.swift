import AppKit
import Foundation

/// Detects when AlmaSnap.app is launched from a temporary/install location (Downloads,
/// Desktop, mounted DMG volume, or AppTranslocation) and copies it into Applications.
public enum ApplicationsRelocation {
    public static let suppressPromptDefaultsKey = "AlmaSnap.suppressMoveToApplicationsPrompt"

    /// Returns true if `bundleURL` lives inside `/Applications` or `~/Applications`.
    public static func isInsideApplicationsFolder(
        _ bundleURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let resolvedPath = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let systemApps = "/Applications/"
        let userApps = homeDirectory.appendingPathComponent("Applications").resolvingSymlinksInPath().standardizedFileURL.path + "/"
        return resolvedPath.hasPrefix(systemApps) || resolvedPath.hasPrefix(userApps)
    }

    /// Returns true when the `.app` sits inside a SwiftPM repository checkout (e.g. `./dist/AlmaSnap.app`)
    /// so local development and E2E runs are never interrupted by install prompts.
    public static func isInsideRepositoryBuild(
        _ bundleURL: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        var dir = bundleURL.standardizedFileURL.deletingLastPathComponent()
        for _ in 0..<4 {
            let pkg = dir.appendingPathComponent("Package.swift")
            if fileManager.fileExists(atPath: pkg.path) {
                return true
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        return false
    }

    /// Returns true when the app is a `.app` bundle running outside `/Applications` and `~/Applications`
    /// and should offer to move into Applications.
    public static func shouldOfferMoveBanner(
        for bundleURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        guard bundleURL.pathExtension.lowercased() == "app" else { return false }
        if environment["ALMASNAP_SKIP_MOVE_PROMPT"] == "1" { return false }
        return !isInsideApplicationsFolder(bundleURL, homeDirectory: homeDirectory)
    }

    /// Returns true when we should proactively show the "Move to Applications?" alert on launch.
    public static func shouldPromptOnLaunch(
        for bundleURL: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        guard !defaults.bool(forKey: suppressPromptDefaultsKey) else { return false }
        return shouldOfferMoveBanner(
            for: bundleURL,
            homeDirectory: homeDirectory,
            fileManager: fileManager,
            environment: environment
        )
    }

    /// Copies `sourceURL` into `/Applications` (falling back to `~/Applications` if `/Applications`
    /// is not writable), strips any `com.apple.quarantine` attribute so macOS stops translocating it,
    /// and optionally moves a writable Downloads/Desktop original to the Trash.
    @discardableResult
    public static func installToApplications(
        from sourceURL: URL,
        systemApplicationsURL: URL = URL(fileURLWithPath: "/Applications", isDirectory: true),
        userApplicationsURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        removeQuarantine: ((URL) -> Void)? = nil
    ) throws -> URL {
        let targetDir = try resolveDestinationDirectory(
            systemApplicationsURL: systemApplicationsURL,
            userApplicationsURL: userApplicationsURL,
            fileManager: fileManager
        )
        let destinationURL = targetDir.appendingPathComponent(sourceURL.lastPathComponent)

        if sourceURL.standardizedFileURL == destinationURL.standardizedFileURL {
            return destinationURL
        }

        if fileManager.fileExists(atPath: destinationURL.path) {
            do {
                try fileManager.trashItem(at: destinationURL, resultingItemURL: nil)
            } catch {
                try fileManager.removeItem(at: destinationURL)
            }
        }

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        if let removeQuarantine {
            removeQuarantine(destinationURL)
        } else {
            stripQuarantineAttribute(at: destinationURL)
        }

        if shouldTrashOriginalAfterInstall(sourceURL, homeDirectory: homeDirectory, fileManager: fileManager) {
            try? fileManager.trashItem(at: sourceURL, resultingItemURL: nil)
        }

        return destinationURL
    }

    /// Prompts the user on launch if appropriate and triggers relocation + relaunch if confirmed.
    /// Returns `true` if relocation succeeded and the app is terminating to relaunch from Applications.
    public static func promptAndRelocateIfNeeded(
        bundleURL: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        relaunchHandler: ((URL) -> Void)? = nil
    ) -> Bool {
        guard shouldPromptOnLaunch(for: bundleURL, defaults: defaults) else { return false }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "建议将 AlmaSnap 移到“应用程序”文件夹"
        alert.informativeText = "当前未在「应用程序」文件夹中运行，可能导致屏幕录制权限或开机自启失效。"
        alert.alertStyle = .informational
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "不再提示"
        alert.addButton(withTitle: "移到“应用程序”并打开")
        alert.addButton(withTitle: "暂不移动")

        let response = alert.runModal()
        if alert.suppressionButton?.state == .on {
            defaults.set(true, forKey: suppressPromptDefaultsKey)
        }

        guard response == .alertFirstButtonReturn else { return false }
        return performMoveAndRelaunch(from: bundleURL, relaunchHandler: relaunchHandler)
    }

    /// Copies the running app bundle into Applications and launches the installed copy.
    @discardableResult
    public static func performMoveAndRelaunch(
        from bundleURL: URL = Bundle.main.bundleURL,
        relaunchHandler: ((URL) -> Void)? = nil
    ) -> Bool {
        do {
            let installedURL = try installToApplications(from: bundleURL)
            if let relaunchHandler {
                relaunchHandler(installedURL)
            } else {
                relaunchAndTerminate(bundleURL: installedURL)
            }
            return true
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let errAlert = NSAlert()
            errAlert.messageText = "未能自动移入“应用程序”"
            errAlert.informativeText = "\(error.localizedDescription)\n\n请手动将 AlmaSnap.app 拖入「应用程序」文件夹后再打开。"
            errAlert.alertStyle = .warning
            errAlert.addButton(withTitle: "打开“应用程序”文件夹")
            errAlert.addButton(withTitle: "好")
            if errAlert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
                NSWorkspace.shared.activateFileViewerSelecting([bundleURL])
            }
            return false
        }
    }

    /// Launches a fresh instance of `bundleURL` (or the current executable when running outside a `.app`)
    /// and terminates the current process.
    public static func relaunchAndTerminate(bundleURL: URL = Bundle.main.bundleURL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        if bundleURL.pathExtension.lowercased() == "app" {
            task.arguments = ["-c", "sleep 0.4; /usr/bin/open -n \"$1\"", "_", bundleURL.path]
        } else {
            let execPath = Bundle.main.executablePath ?? CommandLine.arguments[0]
            task.arguments = ["-c", "sleep 0.4; exec \"$1\"", "_", execPath]
        }
        try? task.run()
        NSApp.terminate(nil)
    }

    private static func resolveDestinationDirectory(
        systemApplicationsURL: URL,
        userApplicationsURL: URL,
        fileManager: FileManager
    ) throws -> URL {
        if fileManager.fileExists(atPath: systemApplicationsURL.path),
           fileManager.isWritableFile(atPath: systemApplicationsURL.path) {
            return systemApplicationsURL
        }
        if !fileManager.fileExists(atPath: userApplicationsURL.path) {
            try fileManager.createDirectory(at: userApplicationsURL, withIntermediateDirectories: true)
        }
        return userApplicationsURL
    }

    private static func shouldTrashOriginalAfterInstall(
        _ sourceURL: URL,
        homeDirectory: URL,
        fileManager: FileManager
    ) -> Bool {
        if isInsideRepositoryBuild(sourceURL, fileManager: fileManager) {
            return false
        }
        let path = sourceURL.standardizedFileURL.path
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            return false
        }
        let downloadsPrefix = homeDirectory.appendingPathComponent("Downloads").standardizedFileURL.path + "/"
        let desktopPrefix = homeDirectory.appendingPathComponent("Desktop").standardizedFileURL.path + "/"
        guard path.hasPrefix(downloadsPrefix) || path.hasPrefix(desktopPrefix) else {
            return false
        }
        return fileManager.isWritableFile(atPath: sourceURL.deletingLastPathComponent().path)
    }

    private static func stripQuarantineAttribute(at url: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        task.arguments = ["-d", "-r", "com.apple.quarantine", url.path]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        try? task.run()
        task.waitUntilExit()
    }
}
