import AppKit

final class ShelfGrip: NSView {
    var move: (CGPoint, Bool) -> Void = { _, _ in }
    var reset: () -> Void = {}
    var movesWindow = false
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        for dy in [-5.0, 0.0, 5.0] {
            NSBezierPath(ovalIn: CGRect(x: bounds.midX - 1.25, y: bounds.midY + dy - 1.25,
                                        width: 2.5, height: 2.5)).fill()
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

private func crispTextToolImage() -> NSImage {
    let image = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { _ in
        NSColor.black.setStroke()
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 3.2, y: 11.2))
        path.line(to: CGPoint(x: 3.2, y: 13.0))
        path.line(to: CGPoint(x: 12.8, y: 13.0))
        path.line(to: CGPoint(x: 12.8, y: 11.2))
        path.move(to: CGPoint(x: 8.0, y: 13.0))
        path.line(to: CGPoint(x: 8.0, y: 2.8))
        path.move(to: CGPoint(x: 5.8, y: 2.8))
        path.line(to: CGPoint(x: 10.2, y: 2.8))
        path.lineWidth = 1.55
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
        return true
    }
    image.isTemplate = true
    return image
}

/// Plush CleanShot X / macOS Sequoia frosted-glass floating annotation dock matching ToolShelf's premium feel.
final class MarkupShelf: NSView {
    static let naturalWidth: CGFloat = 749
    static let height: CGFloat = 48
    private let session: CaptureSession
    private let shell = NSView()
    private let material = NSVisualEffectView()
    private let grip = ShelfGrip()
    private var items: [(ToolbarButton, CGFloat, CGFloat)] = []
    private var tools: [ToolbarButton] = []
    private var groups: [(HairlineView, CGFloat)] = []
    private var undoButton: ToolbarButton!
    private var redoButton: ToolbarButton!
    private var scrollButton: ToolbarButton!
    private var recordButton: ToolbarButton!

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: Self.naturalWidth, height: Self.height))
        wantsLayer = true
        layer?.masksToBounds = false
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 18
        layer?.shadowOffset = CGSize(width: 0, height: -6)

        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 15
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
            if i == 7 { divide(at: x + 4); x += 12 }
            let button = add(tool.icon, tool.title, "\(tool.title) (\(tool.rawValue.uppercased()))", at: x,
                             action: #selector(pick(_:)))
            button.tag = i
            tools.append(button)
            x += 33
        }
        divide(at: x + 4)
        x += 12
        _ = add("pin", "钉图", "钉在桌面 (I)", at: x, action: #selector(pin))
        _ = add("text.viewfinder", "识别文字", "识别并复制文字 (X)", at: x + 33, action: #selector(ocr))
        scrollButton = add("arrow.up.and.down.text.horizontal", "滚动长图", "滚动截长图", at: x + 66, action: #selector(scrollCapture))
        recordButton = add("record.circle", "选区录屏", "选区录屏", at: x + 99, action: #selector(record))
        x += 134
        divide(at: x + 4)
        x += 12
        undoButton = add("arrow.uturn.backward", "撤销", "撤销 (⌘Z)", at: x, action: #selector(undo))
        redoButton = add("arrow.uturn.forward", "重做", "重做 (⇧⌘Z)", at: x + 32, action: #selector(redo))
        _ = add("arrow.down.to.line", "保存", "保存 PNG (⌘S)", at: x + 65, action: #selector(save))
        let cancel = add("xmark", "取消", "取消 (Esc)", at: x + 98, action: #selector(cancel))
        cancel.accent = .secondaryLabelColor

        let done = ToolbarButton(icon: "checkmark", label: "复制", hint: "复制并退出 (↩ / ⌘C)", primary: true)
        done.target = self
        done.action = #selector(copyImage)
        shell.addSubview(done)
        items.append((done, x + 134, 70))

        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func configureGrip(_ move: @escaping (CGPoint, Bool) -> Void) { grip.move = move }

    /// Returns the horizontal center (in MarkupShelf's own coordinates) of the tool driving optionsBar.
    func activeToolMidX() -> CGFloat? {
        guard let active = session.optionsTool, let index = MarkTool.allCases.firstIndex(of: active),
              tools.indices.contains(index) else { return nil }
        return tools[index].frame.midX
    }

    override func layout() {
        super.layout()
        let scale = bounds.width / Self.naturalWidth
        grip.frame = CGRect(x: 4, y: 7, width: 18 * scale, height: 34)
        for (button, x, width) in items {
            button.frame = CGRect(x: (x * scale).rounded(), y: 8, width: (width * scale).rounded(.down), height: 32)
        }
        for (line, x) in groups {
            line.frame = CGRect(x: (x * scale).rounded(), y: 14, width: 1, height: 20)
        }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 15, cornerHeight: 15, transform: nil)
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); surface() }

    func refresh() {
        for (button, tool) in zip(tools, MarkTool.allCases) { button.chosen = session.tool == tool }
        undoButton.isEnabled = session.canUndo
        undoButton.needsDisplay = true
        redoButton.isEnabled = session.canRedo
        redoButton.needsDisplay = true
        scrollButton.isEnabled = session.asset == nil
        scrollButton.needsDisplay = true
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
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.32
        }
    }

    private func add(_ icon: String, _ name: String, _ hint: String, at x: CGFloat, action: Selector) -> ToolbarButton {
        let button = ToolbarButton(icon: icon, label: name, hint: hint)
        button.target = self
        button.action = action
        shell.addSubview(button)
        items.append((button, x, 31))
        return button
    }

    private func divide(at x: CGFloat) {
        let line = HairlineView()
        shell.addSubview(line)
        groups.append((line, x))
    }

    @objc private func pick(_ sender: NSButton) {
        let tool = MarkTool.allCases[sender.tag]
        session.use(tool)
    }

    @objc private func undo() { session.undo() }
    @objc private func redo() { session.redo() }
    @objc private func pin() { session.onPin() }
    @objc private func ocr() { session.onRecognize() }
    @objc private func scrollCapture() { session.onScroll() }
    @objc private func save() { session.onCommit(true) }
    @objc private func cancel() { session.onCancel() }
    @objc private func copyImage() { session.onCommit(false) }
    @objc private func record() { session.onRecord(recordButton) }
}

/// Plush frosted-glass secondary attribute dock matching MarkupShelf & ToolShelf's aesthetic,
/// with a directional caret, tactile size dots, and circular CleanShot-style color jewels.
final class MarkupOptionsBar: NSView {
    static let bodyHeight: CGFloat = 42
    static let caretHeight: CGFloat = 6
    static let totalHeight: CGFloat = bodyHeight + caretHeight

    private let session: CaptureSession
    var onStyleChange: () -> Void = {}
    var onDeleteSelected: () -> Void = {}
    private var textStyleButtons: [TextStyleButton] = []
    private let textStyleDivider = HairlineView()
    private var sizeButtons: [SizeDotButton] = []
    private var swatchButtons: [ColorJewelButton] = []
    private let divider = HairlineView()
    private let deleteDivider = HairlineView()
    private let deleteButton = SubBarTrashButton()

    var pointsUp = true { didSet { needsDisplay = true; layoutControls() } }
    var caretX: CGFloat = 44 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    static let palette: [(NSColor, String)] = [
        (NSColor(srgbRed: 0.96, green: 0.29, blue: 0.27, alpha: 1), "红色"),
        (NSColor(srgbRed: 1.00, green: 0.78, blue: 0.04, alpha: 1), "黄色"),
        (NSColor(srgbRed: 0.18, green: 0.77, blue: 0.39, alpha: 1), "绿色"),
        (NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1), "蓝色"),
        (NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1), "黑色"),
        (NSColor(srgbRed: 0.56, green: 0.58, blue: 0.62, alpha: 1), "灰色"),
        (NSColor.white, "白色")
    ]

    private static let thicknesses: [(CGFloat, CGFloat, String)] = [
        (1.5, 5.5, "细"),
        (3.0, 8.5, "中"),
        (6.0, 12.0, "粗")
    ]

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: 316, height: Self.totalHeight))
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 15
        layer?.shadowOffset = CGSize(width: 0, height: -4)

        for style in TextStyle.allCases {
            let btn = TextStyleButton(style: style)
            btn.tag = style.rawValue
            btn.target = self
            btn.action = #selector(selectTextStyle(_:))
            addSubview(btn)
            textStyleButtons.append(btn)
        }
        addSubview(textStyleDivider)
        for (i, (_, diameter, label)) in Self.thicknesses.enumerated() {
            let dot = SizeDotButton(diameter: diameter, label: label)
            dot.tag = i
            dot.target = self
            dot.action = #selector(selectThickness(_:))
            addSubview(dot)
            sizeButtons.append(dot)
        }
        addSubview(divider)
        for (i, (color, label)) in Self.palette.enumerated() {
            let swatch = ColorJewelButton(color: color, label: label)
            swatch.tag = i
            swatch.target = self
            swatch.action = #selector(selectColor(_:))
            addSubview(swatch)
            swatchButtons.append(swatch)
        }
        addSubview(deleteDivider)
        deleteButton.target = self
        deleteButton.action = #selector(triggerDelete)
        addSubview(deleteButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var showsDelete: Bool {
        guard let idx = session.selectedMarkIndex else { return false }
        return session.marks.indices.contains(idx)
    }

    func preferredWidth(for tool: MarkTool) -> CGFloat {
        let hasW = tool.hasWidth
        let hasC = tool.hasColor
        var w: CGFloat = 14
        if tool == .text { w += 3 * 27 + 15 }
        if hasW { w += 3 * 27 }
        if hasW && hasC { w += 17 }
        if hasC { w += CGFloat(Self.palette.count) * 28 }
        if showsDelete { w += 15 + 26 }
        w += 10
        return w
    }

    func refresh() {
        guard let tool = session.optionsTool else { return }
        let hasW = tool.hasWidth
        let hasC = tool.hasColor
        let isText = tool == .text

        let activeStyle: TextStyle
        let activeWidth: CGFloat
        let currentColor: NSColor
        if let idx = session.selectedMarkIndex, session.marks.indices.contains(idx) {
            activeWidth = session.marks[idx].width
            currentColor = session.marks[idx].color
            activeStyle = session.marks[idx].textStyle
        } else {
            activeWidth = session.thickness
            currentColor = session.ink[tool] ?? tool.defaultColor
            activeStyle = session.textStyle
        }

        for (i, btn) in textStyleButtons.enumerated() {
            btn.isHidden = !isText
            btn.chosen = i == activeStyle.rawValue
        }
        textStyleDivider.isHidden = !isText

        let textLabels = ["小", "中", "大"]
        let activeThicknessIndex = activeWidth < 2.2 ? 0 : activeWidth > 4.5 ? 2 : 1
        for (i, button) in sizeButtons.enumerated() {
            button.isHidden = !hasW
            button.textLabel = isText ? textLabels[i] : nil
            button.chosen = i == activeThicknessIndex
        }
        divider.isHidden = !(hasW && hasC)

        for (i, button) in swatchButtons.enumerated() {
            button.isHidden = !hasC
            button.chosen = Self.colorsMatch(currentColor, Self.palette[i].0)
        }
        let del = showsDelete
        deleteDivider.isHidden = !del
        deleteButton.isHidden = !del
        layoutControls()
        needsDisplay = true
    }

    private func layoutControls() {
        guard let tool = session.optionsTool else { return }
        let bodyTop: CGFloat = pointsUp ? Self.caretHeight : 0
        let hasW = tool.hasWidth
        let hasC = tool.hasColor
        var x: CGFloat = 12
        if tool == .text {
            for btn in textStyleButtons {
                btn.frame = CGRect(x: x, y: bodyTop + 8, width: 26, height: 26)
                x += 27
            }
            textStyleDivider.frame = CGRect(x: x + 4, y: bodyTop + 12, width: 1, height: 18)
            x += 15
        }
        if hasW {
            for button in sizeButtons {
                button.frame = CGRect(x: x, y: bodyTop + 8, width: 26, height: 26)
                x += 27
            }
        }
        if hasW && hasC {
            divider.frame = CGRect(x: x + 6, y: bodyTop + 12, width: 1, height: 18)
            x += 17
        }
        if hasC {
            for button in swatchButtons {
                button.frame = CGRect(x: x, y: bodyTop + 8, width: 26, height: 26)
                x += 28
            }
        }
        if showsDelete {
            deleteDivider.frame = CGRect(x: x + 4, y: bodyTop + 12, width: 1, height: 18)
            x += 15
            deleteButton.frame = CGRect(x: x, y: bodyTop + 8, width: 26, height: 26)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bodyTop: CGFloat = pointsUp ? Self.caretHeight : 0
        let bodyRect = CGRect(x: 0.5, y: bodyTop + 0.5, width: bounds.width - 1, height: Self.bodyHeight - 1)
        let r: CGFloat = 12
        let cx = min(max(r + 10, caretX), bounds.width - r - 10)
        let cw: CGFloat = 7

        let path = NSBezierPath()
        if pointsUp {
            path.move(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY))
            path.line(to: CGPoint(x: cx - cw, y: bodyRect.minY))
            path.line(to: CGPoint(x: cx, y: 0.5))
            path.line(to: CGPoint(x: cx + cw, y: bodyRect.minY))
            path.line(to: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY))
            path.appendArc(withCenter: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY + r),
                           radius: r, startAngle: 270, endAngle: 360)
            path.line(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - r))
            path.appendArc(withCenter: CGPoint(x: bodyRect.maxX - r, y: bodyRect.maxY - r),
                           radius: r, startAngle: 0, endAngle: 90)
            path.line(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY))
            path.appendArc(withCenter: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY - r),
                           radius: r, startAngle: 90, endAngle: 180)
            path.line(to: CGPoint(x: bodyRect.minX, y: bodyRect.minY + r))
            path.appendArc(withCenter: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY + r),
                           radius: r, startAngle: 180, endAngle: 270)
        } else {
            path.move(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY))
            path.line(to: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY))
            path.appendArc(withCenter: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY + r),
                           radius: r, startAngle: 270, endAngle: 360)
            path.line(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - r))
            path.appendArc(withCenter: CGPoint(x: bodyRect.maxX - r, y: bodyRect.maxY - r),
                           radius: r, startAngle: 0, endAngle: 90)
            path.line(to: CGPoint(x: cx + cw, y: bodyRect.maxY))
            path.line(to: CGPoint(x: cx, y: bounds.height - 0.5))
            path.line(to: CGPoint(x: cx - cw, y: bodyRect.maxY))
            path.line(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY))
            path.appendArc(withCenter: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY - r),
                           radius: r, startAngle: 90, endAngle: 180)
            path.line(to: CGPoint(x: bodyRect.minX, y: bodyRect.minY + r))
            path.appendArc(withCenter: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY + r),
                           radius: r, startAngle: 180, endAngle: 270)
        }
        path.close()

        GlintTheme.hudSurface.setFill()
        path.fill()
        GlintTheme.hudBorder.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    @objc private func selectTextStyle(_ sender: NSButton) {
        if let style = TextStyle(rawValue: sender.tag) {
            session.setActiveTextStyle(style)
            refresh()
            onStyleChange()
        }
    }

    @objc private func selectThickness(_ sender: NSButton) {
        session.setActiveThickness(Self.thicknesses[sender.tag].0)
        refresh()
        onStyleChange()
    }

    @objc private func selectColor(_ sender: NSButton) {
        session.setActiveColor(Self.palette[sender.tag].0)
        refresh()
        onStyleChange()
    }

    @objc private func triggerDelete() {
        onDeleteSelected()
    }

    private static func colorsMatch(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return a == b }
        return abs(ca.redComponent - cb.redComponent) < 0.04
            && abs(ca.greenComponent - cb.greenComponent) < 0.04
            && abs(ca.blueComponent - cb.blueComponent) < 0.04
    }
}

private final class TextStyleButton: NSButton {
    let style: TextStyle
    var chosen = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(style: TextStyle) {
        self.style = style
        super.init(frame: .zero)
        isBordered = false
        toolTip = style == .plain ? "纯文字" : style == .filled ? "背景底色文字" : "描边文字"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        if chosen {
            accent.withAlphaComponent(dark ? 0.22 : 0.12).setFill()
            rounded(bounds, 7).fill()
        } else if hover {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            rounded(bounds, 7).fill()
        }
        let fg: NSColor = chosen ? accent : .labelColor
        let font = NSFont.systemFont(ofSize: 13.5, weight: .bold)
        let glyph: NSString = "T"
        let size = glyph.size(withAttributes: [.font: font])
        let pt = CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)

        switch style {
        case .plain:
            glyph.draw(at: pt, withAttributes: [.font: font, .foregroundColor: fg])
        case .filled:
            let pill = bounds.insetBy(dx: 4, dy: 4)
            fg.setFill()
            rounded(pill, 4).fill()
            let inner: NSColor = dark ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1) : .white
            glyph.draw(at: pt, withAttributes: [.font: font, .foregroundColor: inner])
        case .outlined:
            glyph.draw(at: pt, withAttributes: [
                .font: font,
                .foregroundColor: NSColor.clear,
                .strokeColor: fg,
                .strokeWidth: 2.4
            ])
        }
    }
}

private final class SizeDotButton: NSButton {
    let diameter: CGFloat
    var textLabel: String? { didSet { needsDisplay = true } }
    var chosen = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?

    init(diameter: CGFloat, label: String) {
        self.diameter = diameter
        super.init(frame: .zero)
        isBordered = false
        toolTip = label
        setAccessibilityLabel("线条粗细 \(label)")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        if chosen {
            accent.withAlphaComponent(dark ? 0.22 : 0.12).setFill()
            rounded(bounds, 7).fill()
        } else if hover {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            rounded(bounds, 7).fill()
        }
        let fill: NSColor = chosen ? accent
            : (dark ? NSColor.white.withAlphaComponent(0.55) : NSColor(srgbRed: 0.50, green: 0.53, blue: 0.58, alpha: 1))
        if let textLabel {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: chosen ? .semibold : .medium),
                .foregroundColor: chosen ? accent : NSColor.secondaryLabelColor
            ]
            let size = (textLabel as NSString).size(withAttributes: attrs)
            (textLabel as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                                     y: (bounds.height - size.height) / 2),
                                         withAttributes: attrs)
        } else {
            let dotRect = CGRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2,
                                 width: diameter, height: diameter)
            fill.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }
}

private final class SubBarTrashButton: NSButton {
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        isBordered = false
        toolTip = "删除选中标注 (⌫)"
        setAccessibilityLabel("删除选中标注")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if hover {
            glintRed.withAlphaComponent(0.14).setFill()
            rounded(bounds, 7).fill()
        }
        let tint: NSColor = hover ? glintRed : .secondaryLabelColor
        let r = CGRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        _ = DuotoneIcons.draw("trash", in: r, primary: tint, secondaryAlpha: hover ? 0.28 : 0.20)
    }
}

/// CleanShot X-inspired tactile circular color jewel with crisp outer ring & subtle inner check when selected.
private final class ColorJewelButton: NSButton {
    let swatch: NSColor
    var chosen = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?

    init(color: NSColor, label: String) {
        self.swatch = color
        super.init(frame: .zero)
        isBordered = false
        toolTip = label
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        if chosen {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            accent.withAlphaComponent(0.85).setStroke()
            ring.lineWidth = 1.6
            ring.stroke()
        } else if hover {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            ring.lineWidth = 1.2
            ring.stroke()
        }

        let circleRect = bounds.insetBy(dx: 4, dy: 4)
        let circle = NSBezierPath(ovalIn: circleRect)
        swatch.setFill()
        circle.fill()

        let rgb = swatch.usingColorSpace(.sRGB)
        let luminance = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 0.5
        if luminance > 0.85 || (dark && luminance < 0.18) {
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            circle.lineWidth = 0.9
            circle.stroke()
        }

        if chosen {
            let checkColor: NSColor = luminance > 0.72 ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1) : .white
            let check = NSBezierPath()
            // NSButton is flipped (top-down y)
            check.move(to: CGPoint(x: circleRect.minX + 4.4, y: circleRect.midY + 0.2))
            check.line(to: CGPoint(x: circleRect.minX + 7.4, y: circleRect.maxY - 4.7))
            check.line(to: CGPoint(x: circleRect.maxX - 4.1, y: circleRect.minY + 4.9))
            checkColor.setStroke()
            check.lineWidth = 1.75
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        }
    }
}
