import AppKit
import SwiftUI

/// Metadata and resource helpers for the AlmaSnap About window.
public enum AboutMetadata {
    public static let appName = "AlmaSnap"
    public static let fallbackVersion = "0.1.2"
    public static let tagline = "轻量原生 macOS 截图、标注与 OCR 工具"
    public static let primaryAuthor = "zafda"
    public static let primaryAuthorSubtitle = "开源作者 · GitHub @zafda"
    public static let coAuthors: [CoAuthor] = [
        CoAuthor(name: "Gemini 4 Neon", badge: "G", tint: .blue),
        CoAuthor(name: "DeepSeek V4.1 Flash (1214)", badge: "D", tint: .indigo)
    ]

    public struct CoAuthor: Equatable {
        public let name: String
        public let badge: String
        public let tint: Color
    }

    /// Reads the semantic version from `Info.plist` when running inside an `.app` bundle,
    /// falling back to `fallbackVersion` for bare CLI / SwiftPM test runs.
    public static func appVersion(bundle: Bundle = .main) -> String {
        if bundle.bundleURL.pathExtension == "app",
           let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !short.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return short
        }
        return fallbackVersion
    }

    public static func formattedVersion(bundle: Bundle = .main) -> String {
        "v\(appVersion(bundle: bundle))"
    }

    public static func versionSummaryForCopy(bundle: Bundle = .main) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return "\(appName) \(formattedVersion(bundle: bundle)) (macOS \(os))"
    }

    /// Loads the application icon when running as an `.app` bundle, with an SF Symbol fallback for dev runs.
    public static func loadAppIcon(bundle: Bundle = .main) -> NSImage {
        if bundle.bundleURL.pathExtension == "app" {
            return NSWorkspace.shared.icon(forFile: bundle.bundleURL.path)
        }
        if let icnsURL = bundle.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: icnsURL) {
            return image
        }
        return NSApp?.applicationIconImage ?? NSImage(size: NSSize(width: 72, height: 72))
    }
}

// MARK: - SwiftUI View

private struct AboutRootView: View {
    let appIcon: NSImage
    let versionText: String
    let onCopyVersion: () -> Void
    let onClose: () -> Void

    @State private var copiedVersion = false

    var body: some View {
        ZStack(alignment: .top) {
            // Subtle studio backdrop glow behind the hero icon
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.10),
                    Color.accentColor.opacity(0.03),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)
            .allowsHitTesting(false)

            VStack(spacing: 18) {
                // Hero: Icon + Name + Version Pill + Tagline
                VStack(spacing: 8) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 72, height: 72)
                        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)

                    Text(AboutMetadata.appName)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text(versionText)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())

                    Text(AboutMetadata.tagline)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }

                // Authors Card
                VStack(alignment: .leading, spacing: 0) {
                    // Primary author: bin
                    HStack(spacing: 12) {
                        authorAvatarView

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                Text(AboutMetadata.primaryAuthor)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)

                                Text("想法提供")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                            }

                            Text(AboutMetadata.primaryAuthorSubtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)

                    Divider()
                        .padding(.horizontal, 14)

                    // Primary AI authors row: Gemini 4 Neon, DeepSeek V4.1 Flash (1214)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("主要作者")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("硅基主力")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }

                        HStack(spacing: 8) {
                            ForEach(AboutMetadata.coAuthors, id: \.name) { author in
                                CoAuthorChip(author: author)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .background(
                    Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

                // Footer: Tech stack + Copy version + Close
                VStack(spacing: 10) {
                    Text("Swift · ScreenCaptureKit · Vision OCR · macOS 14+")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)

                    HStack {
                        Button {
                            onCopyVersion()
                            copiedVersion = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                                copiedVersion = false
                            }
                        } label: {
                            Label(
                                copiedVersion ? "已复制版本信息" : "复制版本信息",
                                systemImage: copiedVersion ? "checkmark" : "doc.on.doc"
                            )
                            .font(.system(size: 11.5))
                        }
                        .buttonStyle(.link)
                        .foregroundStyle(copiedVersion ? Color.green : Color.secondary)

                        Spacer()

                        Button("关闭", action: onClose)
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
            .padding(.top, 30)
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
        }
        .frame(width: 428)
    }

    @ViewBuilder
    private var authorAvatarView: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text(String(AboutMetadata.primaryAuthor.prefix(1)).uppercased())
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Color.accentColor)
        }
        .frame(width: 46, height: 46)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.10), radius: 4, y: 2)
    }
}

private struct CoAuthorChip: View {
    let author: AboutMetadata.CoAuthor

    var body: some View {
        HStack(spacing: 6) {
            Text(author.badge)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(author.tint)
                .frame(width: 17, height: 17)
                .background(author.tint.opacity(0.14), in: Circle())

            Text(author.name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.045), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }
}

// MARK: - Window Controller

private final class AboutPanelWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

/// Native About window displaying AlmaSnap version, maintainer info, and co-authors.
public final class AboutWindowController: NSObject, NSWindowDelegate {
    public let window: NSWindow
    private let hostingController: NSHostingController<AboutRootView>
    public var onClosed: (() -> Void)?

    public override init() {
        let w = AboutPanelWindow(
            contentRect: NSRect(x: 0, y: 0, width: 428, height: 380),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        w.title = "关于 AlmaSnap"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        self.window = w

        var closeHandler: (() -> Void)?
        let rootView = AboutRootView(
            appIcon: AboutMetadata.loadAppIcon(),
            versionText: AboutMetadata.formattedVersion(),
            onCopyVersion: {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(AboutMetadata.versionSummaryForCopy(), forType: .string)
            },
            onClose: {
                closeHandler?()
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = .preferredContentSize
        self.hostingController = hosting
        super.init()

        closeHandler = { [weak self] in
            self?.close()
        }
        w.delegate = self
        w.contentViewController = hosting
        syncWindowSize()
        w.center()
    }

    deinit {
        window.delegate = nil
        window.contentViewController = nil
    }

    public func show() {
        syncWindowSize()
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func syncWindowSize() {
        let fitted = hostingController.sizeThatFits(in: CGSize(width: 428, height: 1000))
        if fitted.width > 0, fitted.height > 0 {
            window.setContentSize(fitted)
        }
    }

    public func close() {
        window.close()
    }

    public func windowWillClose(_ notification: Notification) {
        onClosed?()
    }
}
