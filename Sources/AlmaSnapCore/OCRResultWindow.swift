import AppKit
import CoreGraphics
import SwiftUI

// MARK: - ViewModel

private final class OCRResultState: ObservableObject {
    @Published var text: String = ""
    @Published var lines: [OCRLine] = []
    @Published var isLoading: Bool = true
    @Published var errorMessage: String? = nil
    @Published var hasCopyableContent: Bool = false
    @Published var copiedFeedback: Bool = false
    @Published var zoomScale: CGFloat = 1.0
    @Published var showBoxes: Bool = true
    @Published var hoveredLineIndex: Int? = nil
    @Published var compactParagraphs: Bool = false

    let cgImage: CGImage?
    let nsImage: NSImage?
    /// Text snapshot captured before the most recent line merge (initially the recognized text).
    private var uncompactedSnapshot: String = ""
    /// Exact output produced by the most recent merge, used to detect manual edits while merged.
    private var lastCompactedOutput: String? = nil

    init(initialText: String, loading: Bool, image: CGImage?) {
        self.isLoading = loading
        self.cgImage = image
        if let image {
            self.nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        } else {
            self.nsImage = nil
        }
        let trimmed = initialText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.hasCopyableContent = !loading && !trimmed.isEmpty
        self.text = loading ? "" : initialText
        self.uncompactedSnapshot = self.text
        self.lastCompactedOutput = nil
    }

    func applyText(_ newText: String, lines newLines: [OCRLine] = []) {
        isLoading = false
        errorMessage = nil
        lines = newLines
        uncompactedSnapshot = newText
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        hasCopyableContent = !trimmed.isEmpty
        guard hasCopyableContent else {
            lastCompactedOutput = nil
            text = ""
            return
        }
        if compactParagraphs {
            let merged = Self.mergeLines(newText)
            lastCompactedOutput = merged
            text = merged
        } else {
            lastCompactedOutput = nil
            text = newText
        }
    }

    func applyError(_ message: String) {
        isLoading = false
        errorMessage = message
        hasCopyableContent = false
        lines = []
        text = ""
        uncompactedSnapshot = ""
        lastCompactedOutput = nil
    }

    func toggleCompactParagraphs() {
        if compactParagraphs {
            if text == lastCompactedOutput {
                text = uncompactedSnapshot
            } else {
                // Keep manual edits made while compacted and treat them as the new uncompacted baseline.
                uncompactedSnapshot = text
            }
            lastCompactedOutput = nil
            compactParagraphs = false
        } else {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            uncompactedSnapshot = text
            let merged = Self.mergeLines(text)
            lastCompactedOutput = merged
            text = merged
            compactParagraphs = true
        }
    }

    /// Merge hard line-breaks inside paragraphs while preserving blank-line paragraph breaks.
    static func mergeLines(_ input: String) -> String {
        let rawLines = input.components(separatedBy: .newlines)
        var paragraphs: [String] = []
        var current = ""

        for raw in rawLines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty {
                    paragraphs.append(current)
                    current = ""
                }
                continue
            }
            if current.isEmpty {
                current = line
            } else {
                // Insert a space between ASCII words, join directly for CJK text.
                let lastASCII = current.unicodeScalars.last?.isASCII ?? false
                let firstASCII = line.unicodeScalars.first?.isASCII ?? false
                current += (lastASCII && firstASCII) ? " \(line)" : line
            }
        }
        if !current.isEmpty {
            paragraphs.append(current)
        }
        return paragraphs.joined(separator: "\n\n")
    }

    var charCount: Int {
        text.filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    var lineCount: Int {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        return text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }
}

// MARK: - SwiftUI Views (Side-by-side Left Image / Right Text)

private struct OCRSplitRootView: View {
    @ObservedObject var state: OCRResultState
    let initialLeftWidth: CGFloat
    let initialRightWidth: CGFloat
    let onToggleCompactParagraphs: () -> Void
    let onCopyAll: () -> Void
    let onCopyLine: (String) -> Void
    let onCopyImage: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if state.nsImage != nil {
                HSplitView {
                    leftImagePane
                        .frame(minWidth: 380, idealWidth: initialLeftWidth, maxWidth: .infinity, maxHeight: .infinity)
                    rightTextPane
                        .frame(minWidth: 320, idealWidth: initialRightWidth, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                rightTextPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Left Pane — Captured Image + OCR Box Overlay + Zoom

    private var leftImagePane: some View {
        VStack(spacing: 0) {
            // Left pane subtle top bar
            HStack(spacing: 8) {
                Text("原图对照")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                if let cg = state.cgImage {
                    Text("\(cg.width) × \(cg.height)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if !state.lines.isEmpty {
                    Button {
                        state.showBoxes.toggle()
                    } label: {
                        Label(state.showBoxes ? "隐藏框线" : "显示框线", systemImage: "text.viewfinder")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(state.showBoxes ? Color.accentColor : Color.secondary)
                    .help("在原图上显示或隐藏识别区域框线，点击单个框线可复制该行")
                }
            }
            .padding(.top, 34)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider()

            // Image viewport
            GeometryReader { geo in
                ZStack {
                    Color(nsColor: .underPageBackgroundColor)

                    if let nsImage = state.nsImage {
                        let fitted = fittedSize(for: nsImage.size, in: CGSize(
                            width: max(120, geo.size.width - 20),
                            height: max(120, geo.size.height - 64)
                        ))
                        let displaySize = CGSize(
                            width: fitted.width * state.zoomScale,
                            height: fitted.height * state.zoomScale
                        )

                        ScrollView([.horizontal, .vertical], showsIndicators: true) {
                            ZStack(alignment: .topLeading) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: displaySize.width, height: displaySize.height)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .shadow(color: .black.opacity(0.16), radius: 8, y: 2)
                                    .onTapGesture(count: 2) {
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            state.zoomScale = (state.zoomScale > 1.05) ? 1.0 : 1.5
                                        }
                                    }

                                if state.showBoxes && !state.lines.isEmpty {
                                    ocrBoxOverlay(size: displaySize)
                                }
                            }
                            .frame(
                                minWidth: geo.size.width,
                                minHeight: geo.size.height,
                                alignment: .center
                            )
                        }
                    }

                    // Bottom floating zoom & image actions bar
                    VStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    state.zoomScale = max(0.5, (state.zoomScale - 0.25).rounded(toPlaces: 2))
                                }
                            } label: {
                                Image(systemName: "minus.magnifyingglass")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                            .disabled(state.zoomScale <= 0.5)

                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    state.zoomScale = 1.0
                                }
                            } label: {
                                Text("\(Int((state.zoomScale * 100).rounded()))%")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .frame(minWidth: 38)
                            }
                            .buttonStyle(.plain)
                            .help("恢复适应窗口大小")

                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    state.zoomScale = min(3.0, (state.zoomScale + 0.25).rounded(toPlaces: 2))
                                }
                            } label: {
                                Image(systemName: "plus.magnifyingglass")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                            .disabled(state.zoomScale >= 3.0)

                            Divider()
                                .frame(height: 12)

                            Button(action: onCopyImage) {
                                Label("复制原图", systemImage: "photo.on.rectangle")
                                    .font(.system(size: 11.5))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6)
                        )
                        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func ocrBoxOverlay(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(state.lines.enumerated()), id: \.offset) { idx, line in
                // Vision boundingBox uses normalized bottom-left origin; convert to SwiftUI top-left.
                let b = line.boundingBox
                let x = b.minX * size.width
                let y = (1.0 - b.maxY) * size.height
                let w = max(4, b.width * size.width)
                let h = max(4, b.height * size.height)
                let isHovered = state.hoveredLineIndex == idx

                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.24) : Color.accentColor.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(
                                isHovered ? Color.accentColor : Color.accentColor.opacity(0.45),
                                lineWidth: isHovered ? 1.5 : 1.0
                            )
                    )
                    .frame(width: w, height: h)
                    .offset(x: x, y: y)
                    .onHover { hovering in
                        state.hoveredLineIndex = hovering ? idx : (state.hoveredLineIndex == idx ? nil : state.hoveredLineIndex)
                    }
                    .onTapGesture {
                        onCopyLine(line.text)
                    }
                    .help("点击复制该行：\(line.text)")
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    // MARK: Right Pane — Extracted Editable Text

    private var rightTextPane: some View {
        VStack(spacing: 0) {
            // Right pane top bar
            HStack(spacing: 8) {
                Text("提取文字")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                if state.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                    Text("识别中…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else if state.hasCopyableContent {
                    Text("\(state.lineCount) 行 · \(state.charCount) 字")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if state.hasCopyableContent && !state.isLoading {
                    Button {
                        onToggleCompactParagraphs()
                    } label: {
                        Label(
                            state.compactParagraphs ? "恢复换行" : "合并换行",
                            systemImage: state.compactParagraphs ? "text.alignleft" : "text.justify"
                        )
                        .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(state.compactParagraphs ? Color.accentColor : Color.secondary)
                    .help("一键去除段内多余换行，方便直接粘贴到文档")
                }
            }
            .padding(.top, 34)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider()

            // Main content area
            ZStack {
                Color(nsColor: .textBackgroundColor)

                if state.isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("正在本地识别图中文字…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMsg = state.errorMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 26))
                            .foregroundStyle(.orange)
                        Text("识别失败")
                            .font(.system(size: 14, weight: .semibold))
                        Text(errorMsg)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                } else if !state.hasCopyableContent {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("没有识别到文字")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TextEditor(text: $state.text)
                        .font(.system(size: 14.5))
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                }
            }

            Divider()

            // Bottom action bar
            HStack(spacing: 10) {
                if state.copiedFeedback {
                    Label("已复制到剪贴板", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                } else if let idx = state.hoveredLineIndex, idx < state.lines.count {
                    Text("点击左图框线可直接复制单行")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("关闭", action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .keyboardShortcut(.escape, modifiers: [])

                Button("复制全部", action: onCopyAll)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(!state.hasCopyableContent || state.isLoading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func fittedSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return container }
        // Fit comfortably inside the left canvas; gently scale up small snips up to 1.5x so text stays crisp & legible.
        let scale = min(container.width / imageSize.width, container.height / imageSize.height, 1.5)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }
}

private extension CGFloat {
    func rounded(toPlaces places: Int) -> CGFloat {
        let factor = pow(10.0, CGFloat(places))
        return (self * factor).rounded() / factor
    }
}

// MARK: - Window Controller

/// A side-by-side (left image, right editable text) floating OCR window.
public final class OCRResultWindowController: NSObject, NSWindowDelegate {
    private static var registry: [OCRResultWindowController] = []

    public private(set) var window: NSWindow?
    private let state: OCRResultState
    private var feedbackWorkItem: DispatchWorkItem?
    public private(set) var isClosed = false
    public var onClose: (() -> Void)?

    public var hasImage: Bool {
        state.cgImage != nil
    }

    public var recognizedLines: [OCRLine] {
        state.lines
    }

    private init(initialText: String, loading: Bool, image: CGImage?) {
        self.state = OCRResultState(initialText: initialText, loading: loading, image: image)
        super.init()
        build()
    }

    @discardableResult
    public static func showLoading(text: String = "识别中…", image: CGImage? = nil) -> OCRResultWindowController {
        let c = OCRResultWindowController(initialText: text, loading: true, image: image)
        registry.append(c)
        return c
    }

    @discardableResult
    public static func show(text: String, image: CGImage? = nil) -> OCRResultWindowController {
        if let c = registry.last(where: { $0.state.isLoading && !$0.isClosed }) {
            c.update(text: text)
            return c
        }
        let c = OCRResultWindowController(initialText: text, loading: false, image: image)
        registry.append(c)
        return c
    }

    /// Update this specific window instance with recognized OCR text.
    public func update(text: String) {
        guard !isClosed else { return }
        state.applyText(text, lines: [])
        window?.title = "提取文字"
    }

    /// Update this specific window instance with structured OCR lines (enables image bounding-box highlights).
    public func update(lines: [OCRLine]) {
        guard !isClosed else { return }
        let joined = lines.map(\.text).joined(separator: "\n")
        state.applyText(joined, lines: lines)
        window?.title = "提取文字"
    }

    /// Show an error message inside this window instance instead of silently showing empty results.
    public func showError(_ message: String) {
        guard !isClosed else { return }
        state.applyError(message)
        window?.title = "提取文字（出错）"
    }

    /// Current text displayed in the editor (read directly by Copy All and tests).
    public var currentTextForCopy: String {
        guard state.hasCopyableContent else { return "" }
        return state.text
    }

    /// Exposed for testing paragraph line-merging behavior.
    public static func mergeParagraphLines(_ input: String) -> String {
        OCRResultState.mergeLines(input)
    }

    /// Exposed for testing manual edits and compact-paragraph state transitions.
    internal func setTextForTesting(_ newText: String) {
        state.text = newText
        if let textView = activeTextView(), textView.string != newText {
            textView.string = newText
        }
    }

    internal func toggleCompactParagraphsForTesting() {
        toggleCompactParagraphs()
    }

    internal var isCompactParagraphsForTesting: Bool {
        state.compactParagraphs
    }

    internal func findTextViewForTesting() -> NSTextView? {
        activeTextView()
    }

    private func toggleCompactParagraphs() {
        flushActiveTextEditorIfNeeded()
        state.toggleCompactParagraphs()
        if let textView = activeTextView(), textView.string != state.text {
            textView.string = state.text
        }
    }

    /// Commit any uncommitted IME composition (e.g. Chinese Pinyin marked text) and synchronize
    /// the live `NSTextView` string into `state.text` before running toolbar actions, since
    /// borderless SwiftUI buttons do not resign first responder on macOS.
    private func flushActiveTextEditorIfNeeded() {
        guard let textView = activeTextView() else { return }
        let hadMarkedText = textView.hasMarkedText()
        if hadMarkedText {
            textView.unmarkText()
        }
        if hadMarkedText || window?.firstResponder === textView {
            let liveString = textView.string
            if state.text != liveString {
                state.text = liveString
            }
        }
    }

    private func activeTextView() -> NSTextView? {
        if let tv = window?.firstResponder as? NSTextView {
            return tv
        }
        guard let root = window?.contentView else { return nil }
        return Self.findTextView(in: root)
    }

    private static func findTextView(in view: NSView) -> NSTextView? {
        if let tv = view as? NSTextView {
            return tv
        }
        for subview in view.subviews {
            if let found = findTextView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func build() {
        let hasImg = state.nsImage != nil
        let mouseLoc = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let vf = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1600, height: 960)

        let size: NSSize
        if hasImg {
            let w = min(1520, max(1120, (vf.width * 0.80).rounded()))
            let h = min(940, max(720, (vf.height * 0.82).rounded()))
            size = NSSize(width: min(w, vf.width - 48), height: min(h, vf.height - 48))
        } else {
            size = NSSize(width: min(600, vf.width - 48), height: min(480, vf.height - 48))
        }
        let minSize = hasImg ? NSSize(width: 760, height: 480) : NSSize(width: 360, height: 280)

        let origin = NSPoint(
            x: (vf.midX - size.width / 2).rounded(),
            y: (vf.midY - size.height / 2).rounded()
        )
        let targetFrame = NSRect(origin: origin, size: size)

        let win = NSWindow(
            contentRect: targetFrame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = state.isLoading ? "提取文字（识别中…）" : "提取文字"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.minSize = minSize
        win.level = .floating
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.isReleasedWhenClosed = false
        win.delegate = self

        let rootView = OCRSplitRootView(
            state: state,
            initialLeftWidth: (size.width * 0.58).rounded(),
            initialRightWidth: (size.width * 0.42).rounded(),
            onToggleCompactParagraphs: { [weak self] in self?.toggleCompactParagraphs() },
            onCopyAll: { [weak self] in self?.copyAll() },
            onCopyLine: { [weak self] lineText in self?.copyString(lineText) },
            onCopyImage: { [weak self] in self?.copyImage() },
            onClose: { [weak self] in self?.close() }
        )
        let hosting = NSHostingController(rootView: rootView)
        // Prevent NSHostingController from shrinking the window back down to SwiftUI's minSize.
        hosting.sizingOptions = []
        win.contentViewController = hosting

        // Apply final centered frame AFTER attaching contentViewController.
        win.setFrame(targetFrame, display: true)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    @objc public func copyAll() {
        flushActiveTextEditorIfNeeded()
        let content = currentTextForCopy
        guard !content.isEmpty else { return }
        copyString(content)
    }

    private func copyString(_ content: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(content, forType: .string)
        showCopiedFeedback()
    }

    private func copyImage() {
        guard let cg = state.cgImage else { return }
        ExportService.copyToPasteboard(cg)
        showCopiedFeedback()
    }

    private func showCopiedFeedback() {
        feedbackWorkItem?.cancel()
        withAnimation(.easeOut(duration: 0.15)) {
            state.copiedFeedback = true
        }
        let item = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.25)) {
                self?.state.copiedFeedback = false
            }
        }
        feedbackWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        feedbackWorkItem?.cancel()
        feedbackWorkItem = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.contentViewController = nil
        window = nil
        let closeHandler = onClose
        onClose = nil
        Self.registry.removeAll { $0 === self || $0.isClosed }
        closeHandler?()
    }

    public func windowWillClose(_ notification: Notification) {
        guard !isClosed else { return }
        isClosed = true
        feedbackWorkItem?.cancel()
        feedbackWorkItem = nil
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
        let closeHandler = onClose
        onClose = nil
        Self.registry.removeAll { $0 === self || $0.isClosed }
        closeHandler?()
    }
}
