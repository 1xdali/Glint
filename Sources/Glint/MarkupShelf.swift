import AppKit

final class ShelfGrip: NSView {
    var move: (CGPoint, Bool) -> Void = { _, _ in }
    var reset: () -> Void = {}
    var movesWindow = false
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.setFill()
        for x in [9.0, 14.0] {
            for y in [12.0, 17.0, 22.0] {
                NSBezierPath(ovalIn: CGRect(x: x, y: y, width: 2, height: 2)).fill()
            }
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
    static let naturalWidth: CGFloat = 636
    static let height: CGFloat = 42
    private let session: CaptureSession
    private let shell = NSView()
    private let grip = ShelfGrip()
    private var items: [(ToolbarButton, CGFloat, CGFloat)] = []
    private var tools: [ToolbarButton] = []
    private var groups: [(NSBox, CGFloat)] = []
    private let options = NSPopover()
    private var undoButton: ToolbarButton!
    private var recordButton: ToolbarButton!

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: Self.naturalWidth, height: Self.height))
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.33
        layer?.shadowRadius = 9
        layer?.shadowOffset = CGSize(width: 0, height: -3)
        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 10
        shell.layer?.borderWidth = 1
        addSubview(shell)
        shell.addSubview(grip)
        grip.reset = { [weak session] in session?.shelfOrigin = nil; session?.onChange() }
        grip.toolTip = "拖动工具栏，双击复位"
        var x: CGFloat = 33
        for (i, tool) in MarkTool.allCases.enumerated() {
            if i == 7 { divide(at: x + 2); x += 8 }
            let button = add(tool.icon, tool.title, "\(tool.title)  \(tool.rawValue.uppercased())", at: x,
                             action: #selector(pick(_:)))
            button.tag = i
            tools.append(button)
            x += 33
        }
        divide(at: x + 2)
        x += 9
        _ = add("pin", "钉图", "钉在桌面  I", at: x, action: #selector(pin))
        _ = add("text.viewfinder", "识别文字", "识别并复制文字  X", at: x + 33, action: #selector(ocr))
        recordButton = add("record.circle", "选区录屏", "选区录屏", at: x + 66, action: #selector(record))
        x += 100
        divide(at: x + 2)
        x += 9
        undoButton = add("arrow.uturn.backward", "撤销", "撤销标注  ⌘Z", at: x, action: #selector(undo))
        _ = add("arrow.down.to.line", "保存", "保存 PNG  ⌘S", at: x + 34, action: #selector(save))
        let cancel = add("xmark", "取消", "取消  Esc", at: x + 68, action: #selector(cancel))
        cancel.accent = .systemRed
        let done = add("checkmark", "复制完成", "复制并退出  ↩ / ⌘C", at: x + 102, action: #selector(copyImage))
        done.accent = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ?
                NSColor(srgbRed: 0.38, green: 0.84, blue: 0.58, alpha: 1) :
                NSColor(srgbRed: 0.08, green: 0.47, blue: 0.26, alpha: 1)
        }
        options.behavior = .transient
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func configureGrip(_ move: @escaping (CGPoint, Bool) -> Void) { grip.move = move }

    override func layout() {
        super.layout()
        let scale = bounds.width / Self.naturalWidth
        grip.frame = CGRect(x: 4, y: 4, width: 27 * scale, height: 34)
        for (button, x, width) in items {
            button.frame = CGRect(x: (x * scale).rounded(), y: 5, width: (width * scale).rounded(.down), height: 32)
        }
        for (line, x) in groups {
            line.frame = CGRect(x: (x * scale).rounded(), y: 13, width: 1, height: 16)
        }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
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
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            shell.layer?.backgroundColor = (dark ? NSColor(srgbRed: 0.15, green: 0.16, blue: 0.19, alpha: 1) :
                NSColor(srgbRed: 0.99, green: 0.99, blue: 0.995, alpha: 1)).cgColor
            shell.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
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
        let box = NSBox()
        box.boxType = .separator
        shell.addSubview(box)
        groups.append((box, x))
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
    private var swatches: [NSButton] = []
    private var colors: [NSColor] {
        [tool.defaultColor, .systemBlue, .systemGreen, .systemYellow, .white, .black]
    }
    init(session: CaptureSession, tool: MarkTool) {
        self.session = session
        self.tool = tool
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        let size = CGSize(width: 231, height: tool.hasWidth ? 76 : 43)
        view = NSView(frame: CGRect(origin: .zero, size: size))
        preferredContentSize = size
        for (i, color) in colors.enumerated() {
            let button = NSButton(image: NSImage(size: CGSize(width: 20, height: 20), flipped: false) { frame in
                color.setFill()
                let circle = NSBezierPath(ovalIn: frame.insetBy(dx: 1, dy: 1))
                circle.fill()
                NSColor.separatorColor.setStroke()
                circle.stroke()
                return true
            }, target: self, action: #selector(selectColor(_:)))
            button.tag = i
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.setAccessibilityLabel(["默认色", "蓝色", "绿色", "黄色", "白色", "黑色"][i])
            button.frame = CGRect(x: 12 + i * 35, y: Int(size.height) - 36, width: 29, height: 27)
            view.addSubview(button)
            swatches.append(button)
        }
        refreshColors()
        if tool.hasWidth {
            let widths = NSSegmentedControl(labels: tool == .text ? ["小字", "中字", "大字"] : ["细", "中", "粗"],
                                            trackingMode: .selectOne, target: self, action: #selector(selectWidth(_:)))
            widths.selectedSegment = session.thickness < 3 ? 0 : session.thickness > 3 ? 2 : 1
            widths.frame = CGRect(x: 12, y: 9, width: 207, height: 23)
            view.addSubview(widths)
        }
    }
    @objc private func selectColor(_ sender: NSButton) { session.ink[tool] = colors[sender.tag]; refreshColors() }
    private func refreshColors() {
        let current = session.ink[tool] ?? tool.defaultColor
        for (i, swatch) in swatches.enumerated() {
            swatch.layer?.backgroundColor = current == colors[i] ? glintBlue.withAlphaComponent(0.20).cgColor : nil
        }
    }
    @objc private func selectWidth(_ sender: NSSegmentedControl) {
        session.thickness = [1.5, 3.0, 6.0][sender.selectedSegment]
    }
}
