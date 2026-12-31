import AppKit

public enum AnnotationTool: Int, CaseIterable {
    case rect, ellipse, arrow, pen, mosaic, text, step

    public var symbolName: String {
        switch self {
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .mosaic: return "qrcode"
        case .text: return "textformat"
        case .step: return "1.circle"
        }
    }
    public var tooltip: String {
        switch self {
        case .rect: return "矩形 (R)"
        case .ellipse: return "椭圆 (O)"
        case .arrow: return "箭头 (A)"
        case .pen: return "画笔 (P)"
        case .mosaic: return "马赛克 (M)"
        case .text: return "文字 (T)"
        case .step: return "序号 (N)"
        }
    }
}

/// Horizontal floating toolbar shown near the locked selection.
public final class ToolbarView: NSView {
    public static let height: CGFloat = 44

    public var onSelectTool: ((AnnotationTool?) -> Void)?
    public var onSelectColor: ((RGBA) -> Void)?
    public var onCycleWidth: (() -> Void)?
    public var onUndo: (() -> Void)?
    public var onRedo: (() -> Void)?
    public var onCopy: (() -> Void)?
    public var onSave: (() -> Void)?
    public var onPin: (() -> Void)?
    public var onOCR: (() -> Void)?
    public var onCancel: (() -> Void)?

    private var selectedTool: AnnotationTool?
    private var toolButtons: [AnnotationTool: NSButton] = [:]
    private var colorButton: NSButton!
    private var currentColor: RGBA = .red
    private var colorPopover: NSPopover?
    private var undoButton: NSButton!
    private var redoButton: NSButton!
    private var widthButton: NSButton!
    private var trackingArea: NSTrackingArea?

    public override var isFlipped: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.15).cgColor
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .cursorUpdate, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    public override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    public override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    public override func mouseMoved(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    // Swallow all mouse events landing on toolbar background, separators, gaps, or disabled buttons
    // so they NEVER propagate to OverlayView and trigger outside-selection copy/cancel.
    public override func mouseDown(with event: NSEvent) {}
    public override func mouseDragged(with event: NSEvent) {}
    public override func mouseUp(with event: NSEvent) {}
    public override func rightMouseDown(with event: NSEvent) {}

    private func makeButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
        let b = NSButton(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        b.isBordered = false
        b.imagePosition = .imageOnly
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            b.image = img.withSymbolConfiguration(cfg)
        }
        b.contentTintColor = .white
        b.toolTip = tooltip
        b.target = self
        b.action = action
        b.wantsLayer = true
        b.layer?.cornerRadius = 6
        return b
    }

    private func build() {
        var x: CGFloat = 8
        let step: CGFloat = 34
        let y: CGFloat = 6

        for tool in AnnotationTool.allCases {
            let b = makeButton(tool.symbolName, tooltip: tool.tooltip, action: #selector(toolClicked(_:)))
            b.tag = tool.rawValue
            b.frame.origin = CGPoint(x: x, y: y)
            addSubview(b)
            toolButtons[tool] = b
            x += step
        }
        x += 4
        x = addSeparator(at: x, y: y)

        colorButton = NSButton(frame: NSRect(x: x, y: y, width: 32, height: 32))
        colorButton.isBordered = false
        colorButton.title = ""
        colorButton.wantsLayer = true
        colorButton.target = self
        colorButton.action = #selector(colorButtonClicked)
        colorButton.toolTip = "颜色"
        addSubview(colorButton)
        x += step
        x += 4
        x = addSeparator(at: x, y: y)

        widthButton = makeButton("circle.fill", tooltip: "线宽：中", action: #selector(widthClicked))
        widthButton.frame.origin = CGPoint(x: x, y: y)
        addSubview(widthButton)
        x += step

        x = addSeparator(at: x, y: y)
        undoButton = makeButton("arrow.uturn.backward", tooltip: "撤销 ⌘Z", action: #selector(undoClicked))
        undoButton.frame.origin = CGPoint(x: x, y: y); addSubview(undoButton); x += step
        redoButton = makeButton("arrow.uturn.forward", tooltip: "重做 ⇧⌘Z", action: #selector(redoClicked))
        redoButton.frame.origin = CGPoint(x: x, y: y); addSubview(redoButton); x += step

        x = addSeparator(at: x, y: y)
        let copyB = makeButton("doc.on.doc", tooltip: "复制 ⌘C / Enter", action: #selector(copyClicked))
        copyB.frame.origin = CGPoint(x: x, y: y); addSubview(copyB); x += step
        let saveB = makeButton("arrow.down.to.line", tooltip: "保存 ⌘S", action: #selector(saveClicked))
        saveB.frame.origin = CGPoint(x: x, y: y); addSubview(saveB); x += step
        let pinB = makeButton("pin", tooltip: "贴图 D / ⌘D", action: #selector(pinClicked))
        pinB.frame.origin = CGPoint(x: x, y: y); addSubview(pinB); x += step
        let ocrB = makeButton("text.viewfinder", tooltip: "提取文字 I", action: #selector(ocrClicked))
        ocrB.frame.origin = CGPoint(x: x, y: y); addSubview(ocrB); x += step
        let cancelB = makeButton("xmark", tooltip: "取消 Esc", action: #selector(cancelClicked))
        cancelB.frame.origin = CGPoint(x: x, y: y); addSubview(cancelB); x += step

        x = addSeparator(at: x, y: y)
        let confirmB = makeButton("checkmark", tooltip: "完成并复制 Enter", action: #selector(confirmClicked))
        confirmB.contentTintColor = .white
        confirmB.frame.origin = CGPoint(x: x, y: y); addSubview(confirmB); x += step + 4

        self.setFrameSize(NSSize(width: x, height: Self.height))
        setSelectedTool(nil)
        setColor(.red)
        setLineWidthIndex(OverlayController.defaultLineWidthIndex)
        setUndoRedo(canUndo: false, canRedo: false)
    }

    private func addSeparator(at x: CGFloat, y: CGFloat) -> CGFloat {
        let v = NSView(frame: NSRect(x: x + 2, y: y + 4, width: 1, height: 24))
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(calibratedWhite: 1, alpha: 0.18).cgColor
        addSubview(v)
        return x + 8
    }

    public func setSelectedTool(_ tool: AnnotationTool?) {
        selectedTool = tool
        for (t, b) in toolButtons {
            b.layer?.backgroundColor = (t == tool ? NSColor(calibratedWhite: 1, alpha: 0.25) : NSColor.clear).cgColor
        }
    }

    public func setColor(_ color: RGBA) {
        currentColor = color
        guard let colorButton else { return }
        let inset: CGFloat = 7
        let circle = CALayer()
        circle.frame = CGRect(x: inset, y: inset, width: 18, height: 18)
        circle.backgroundColor = color.nsColor.cgColor
        circle.cornerRadius = 9
        circle.borderWidth = 1.5
        circle.borderColor = NSColor.white.cgColor
        colorButton.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        colorButton.layer?.addSublayer(circle)
        colorButton.toolTip = "颜色 \(color.hexString)"
    }

    public func setLineWidthIndex(_ index: Int) {
        let sizes: [CGFloat] = [7, 11, 15]
        let names = ["小", "中", "大"]
        let idx = max(0, min(index, sizes.count - 1))
        if let img = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "线宽：\(names[idx])") {
            let cfg = NSImage.SymbolConfiguration(pointSize: sizes[idx], weight: .medium)
            widthButton?.image = img.withSymbolConfiguration(cfg)
        }
        widthButton?.toolTip = "线宽：\(names[idx])（点击切换）"
    }

    public func setUndoRedo(canUndo: Bool, canRedo: Bool) {
        undoButton?.isEnabled = canUndo
        redoButton?.isEnabled = canRedo
        undoButton?.alphaValue = canUndo ? 1 : 0.35
        redoButton?.alphaValue = canRedo ? 1 : 0.35
    }

    @objc private func toolClicked(_ sender: NSButton) {
        guard let t = AnnotationTool(rawValue: sender.tag) else { return }
        let next: AnnotationTool? = (selectedTool == t) ? nil : t
        setSelectedTool(next)
        onSelectTool?(next)
    }

    @objc private func colorButtonClicked() {
        if colorPopover?.isShown == true {
            colorPopover?.close()
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = makeColorPickerController()
        popover.show(relativeTo: colorButton.bounds, of: colorButton, preferredEdge: .maxY)
        colorPopover = popover
    }

    private func makeColorPickerController() -> NSViewController {
        let controller = NSViewController()
        let width = CGFloat(RGBA.palette.count) * 28 + 16
        let view = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 40))
        for (i, color) in RGBA.palette.enumerated() {
            let button = NSButton(frame: NSRect(x: 8 + CGFloat(i) * 28, y: 11, width: 18, height: 18))
            button.isBordered = false
            button.title = ""
            button.wantsLayer = true
            button.layer?.backgroundColor = color.nsColor.cgColor
            button.layer?.cornerRadius = 9
            button.layer?.borderWidth = (color == currentColor) ? 2.5 : 1
            button.layer?.borderColor = NSColor.white.cgColor
            button.tag = i
            button.target = self
            button.action = #selector(colorClicked(_:))
            button.toolTip = "颜色 \(color.hexString)"
            view.addSubview(button)
        }
        controller.view = view
        return controller
    }

    @objc private func colorClicked(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < RGBA.palette.count else { return }
        let c = RGBA.palette[sender.tag]
        setColor(c)
        onSelectColor?(c)
        colorPopover?.close()
    }

    @objc private func widthClicked() { onCycleWidth?() }
    @objc private func undoClicked() { onUndo?() }
    @objc private func redoClicked() { onRedo?() }
    @objc private func copyClicked() { onCopy?() }
    @objc private func saveClicked() { onSave?() }
    @objc private func pinClicked() { onPin?() }
    @objc private func ocrClicked() { onOCR?() }
    @objc private func cancelClicked() { onCancel?() }
    @objc private func confirmClicked() { onCopy?() }

    /// Total width of the toolbar as laid out (keep in sync with `build()`).
    public static func estimatedWidth() -> CGFloat {
        var w: CGFloat = 8
        w += CGFloat(AnnotationTool.allCases.count) * 34
        w += 4 + 8
        w += 34
        w += 4 + 8
        w += 34
        w += 8
        w += 2 * 34
        w += 8
        w += 5 * 34
        w += 8
        w += 34 + 4
        return w
    }
}
