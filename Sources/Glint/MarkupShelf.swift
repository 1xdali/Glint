import AppKit

final class ShelfGrip: NSView {
    var move: (CGPoint, Bool) -> Void = { _, _ in }
    var reset: () -> Void = {}
    var movesWindow = false
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        let cx = bounds.midX
        for dy in [-5.0, 0.0, 5.0] {
            NSBezierPath(ovalIn: CGRect(x: cx - 1.25, y: bounds.midY + dy - 1.25, width: 2.5, height: 2.5)).fill()
        }
    }
    override func mouseDown(with event: NSEvent) {
        if movesWindow {
            window?.performDrag(with: event)
            return
        }
        if event.clickCount == 2 { reset(); return }
        move(event.locationInWindow, true)
    }
    override func mouseDragged(with event: NSEvent) { move(event.locationInWindow, false) }
}

final class MarkupShelf: NSView {
    static let naturalWidth: CGFloat = 656
    static let height: CGFloat = 44
    private let session: CaptureSession
    private let shell = NSView()
    private let material = NSVisualEffectView()
    private let grip = ShelfGrip()
    private var items: [(ToolbarButton, CGFloat, CGFloat)] = []
    private var tools: [ToolbarButton] = []
    private var groups: [(HairlineView, CGFloat)] = []
    private let options = NSPopover()
    private var undoButton: ToolbarButton!
    private var recordButton: ToolbarButton!

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: Self.naturalWidth, height: Self.height))
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 16
        layer?.shadowOffset = CGSize(width: 0, height: -5)

        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 13
        shell.layer?.masksToBounds = true
        shell.layer?.borderWidth = 1
        addSubview(shell)

        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        shell.addSubview(material)

        shell.addSubview(grip)
        grip.reset = { [weak session] in session?.shelfOrigin = nil; session?.onChange() }
        grip.toolTip = "拖动工具栏，双击复位"

        var x: CGFloat = 24
        for (i, tool) in MarkTool.allCases.enumerated() {
            if i == 7 { divide(at: x + 3); x += 10 }
            let button = add(tool.icon, tool.title, "\(tool.title)  \(tool.rawValue.uppercased())", at: x,
                             action: #selector(pick(_:)))
            button.tag = i
            tools.append(button)
            x += 32
        }
        divide(at: x + 3)
        x += 10
        _ = add("pin", "钉图", "钉在桌面  I", at: x, action: #selector(pin))
        _ = add("text.viewfinder", "识别文字", "识别并复制文字  X", at: x + 32, action: #selector(ocr))
        recordButton = add("record.circle", "选区录屏", "选区录屏", at: x + 64, action: #selector(record))
        x += 98
        divide(at: x + 3)
        x += 10
        undoButton = add("arrow.uturn.backward", "撤销", "撤销标注  ⌘Z", at: x, action: #selector(undo))
        _ = add("arrow.down.to.line", "保存", "保存 PNG  ⌘S", at: x + 32, action: #selector(save))
        let cancel = add("xmark", "取消", "取消  Esc", at: x + 64, action: #selector(cancel))
        cancel.accent = .secondaryLabelColor
        let done = ToolbarButton(icon: "checkmark", label: "复制", hint: "复制并退出  ↩ / ⌘C", primary: true)
        done.target = self
        done.action = #selector(copyImage)
        shell.addSubview(done)
        items.append((done, x + 98, 66))

        options.behavior = .transient
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func configureGrip(_ move: @escaping (CGPoint, Bool) -> Void) { grip.move = move }

    override func layout() {
        super.layout()
        let scale = bounds.width / Self.naturalWidth
        grip.frame = CGRect(x: 4, y: 5, width: 18 * scale, height: 34)
        for (button, x, width) in items {
            button.frame = CGRect(x: (x * scale).rounded(), y: 6, width: (width * scale).rounded(.down), height: 32)
        }
        for (line, x) in groups {
            line.frame = CGRect(x: (x * scale).rounded(), y: 12, width: 1, height: 20)
        }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 13, cornerHeight: 13, transform: nil)
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); surface() }
    func refresh() {
        for (button, tool) in zip(tools, MarkTool.allCases) { button.chosen = session.tool == tool }
        undoButton.isEnabled = !session.marks.isEmpty
        undoButton.needsDisplay = true
        if #available(macOS 15, *) {
            recordButton.isEnabled = session.asset == nil
        } else {
            recordButton.isEnabled = false
            recordButton.toolTip = "选区录屏需要 macOS 15"
        }
        recordButton.needsDisplay = true
        surface()
    }

    private func surface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            shell.layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            shell.layer?.borderColor = GlintTheme.hudBorder.cgColor
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.30
        }
    }

    private func add(_ icon: String, _ name: String, _ hint: String, at x: CGFloat, action: Selector) -> ToolbarButton {
        let button = ToolbarButton(icon: icon, label: name, hint: hint)
        button.target = self
        button.action = action
        shell.addSubview(button)
        items.append((button, x, 30))
        return button
    }

    private func divide(at x: CGFloat) {
        let line = HairlineView()
        shell.addSubview(line)
        groups.append((line, x))
    }

    @objc private func pick(_ sender: NSButton) {
        let tool = MarkTool.allCases[sender.tag]
        if session.tool != tool { session.use(tool) }
        guard tool.hasColor, sender.window?.isVisible == true else { return }
        if options.isShown { options.close(); return }
        let controller = MarkOptions(session: session, tool: tool)
        options.contentViewController = controller
        options.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    @objc private func undo() { session.undo() }
    @objc private func pin() { session.onPin() }
    @objc private func ocr() { session.onRecognize() }
    @objc private func save() { session.onCommit(true) }
    @objc private func cancel() { session.onCancel() }
    @objc private func copyImage() { session.onCommit(false) }
    @objc private func record() { session.onRecord(recordButton) }
}

final class MarkOptions: NSViewController {
    let session: CaptureSession
    let tool: MarkTool
    private var swatches: [SwatchButton] = []
    private var colors: [NSColor] {
        [tool.defaultColor, glintBlue, .systemGreen, .systemYellow, .white, .black]
    }
    init(session: CaptureSession, tool: MarkTool) {
        self.session = session
        self.tool = tool
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let size = CGSize(width: 224, height: tool.hasWidth ? 82 : 46)
        view = FlippedView(frame: CGRect(origin: .zero, size: size))
        preferredContentSize = size
        let labels = ["默认色", "蓝色", "绿色", "黄色", "白色", "黑色"]
        for (i, color) in colors.enumerated() {
            let button = SwatchButton(color: color)
            button.tag = i
            button.target = self
            button.action = #selector(selectColor(_:))
            button.setAccessibilityLabel(labels[i])
            button.frame = CGRect(x: 12 + i * 34, y: 10, width: 28, height: 28)
            view.addSubview(button)
            swatches.append(button)
        }
        refreshColors()
        if tool.hasWidth {
            let widths = NSSegmentedControl(labels: tool == .text ? ["小", "中", "大"] : ["细", "中", "粗"],
                                            trackingMode: .selectOne, target: self, action: #selector(selectWidth(_:)))
            widths.selectedSegment = session.thickness < 3 ? 0 : session.thickness > 3 ? 2 : 1
            widths.frame = CGRect(x: 12, y: 46, width: 200, height: 24)
            view.addSubview(widths)
        }
    }

    @objc private func selectColor(_ sender: NSButton) { session.ink[tool] = colors[sender.tag]; refreshColors() }
    private func refreshColors() {
        let current = session.ink[tool] ?? tool.defaultColor
        for (i, swatch) in swatches.enumerated() {
            swatch.chosen = current == colors[i]
        }
    }
    @objc private func selectWidth(_ sender: NSSegmentedControl) {
        session.thickness = [1.5, 3.0, 6.0][sender.selectedSegment]
    }
}

private final class SwatchButton: NSButton {
    let swatch: NSColor
    var chosen = false { didSet { needsDisplay = true } }
    init(color: NSColor) {
        self.swatch = color
        super.init(frame: .zero)
        isBordered = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if chosen {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            frameBlue.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
        let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 5))
        swatch.setFill()
        dot.fill()
        NSColor.labelColor.withAlphaComponent(0.18).setStroke()
        dot.lineWidth = 0.75
        dot.stroke()
    }
}
