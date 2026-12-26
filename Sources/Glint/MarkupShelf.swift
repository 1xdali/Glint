import AppKit

final class ShelfGrip: NSView {
    var move: (CGPoint, Bool) -> Void = { _, _ in }
    var reset: () -> Void = {}
    var movesWindow = false
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        for dx in [-2.5, 2.5] {
            for dy in [-5.0, 0.0, 5.0] {
                NSBezierPath(ovalIn: CGRect(x: bounds.midX + dx - 1.1, y: bounds.midY + dy - 1.1,
                                            width: 2.2, height: 2.2)).fill()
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

private func crispTextToolImage() -> NSImage {
    let image = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { _ in
        NSColor.black.setStroke()
        let path = NSBezierPath()
        // Crisp geometric serif-inspired T matching Feishu's text tool icon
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

final class MarkupShelf: NSView {
    static let naturalWidth: CGFloat = 688
    static let height: CGFloat = 44
    private let session: CaptureSession
    private let shell = NSView()
    private let material = NSVisualEffectView()
    private let grip = ShelfGrip()
    private var items: [(ToolbarButton, CGFloat, CGFloat)] = []
    private var tools: [ToolbarButton] = []
    private var groups: [(HairlineView, CGFloat)] = []
    private var undoButton: ToolbarButton!
    private var redoButton: ToolbarButton!
    private var recordButton: ToolbarButton!

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: Self.naturalWidth, height: Self.height))
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)

        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 10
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

        var x: CGFloat = 28
        for (i, tool) in MarkTool.allCases.enumerated() {
            if i == 7 { divide(at: x + 4); x += 12 }
            let button = add(tool.icon, tool.title, "\(tool.title)  \(tool.rawValue.uppercased())", at: x,
                             action: #selector(pick(_:)))
            if tool == .text { button.image = crispTextToolImage() }
            button.tag = i
            tools.append(button)
            x += 34
        }
        divide(at: x + 4)
        x += 12
        _ = add("pin", "钉图", "钉在桌面  I", at: x, action: #selector(pin))
        _ = add("text.viewfinder", "识别文字", "识别并复制文字  X", at: x + 34, action: #selector(ocr))
        recordButton = add("record.circle", "选区录屏", "选区录屏", at: x + 68, action: #selector(record))
        x += 104
        divide(at: x + 4)
        x += 12
        undoButton = add("arrow.uturn.backward", "撤销", "撤销标注  ⌘Z", at: x, action: #selector(undo))
        redoButton = add("arrow.uturn.forward", "重做", "重做标注  ⇧⌘Z", at: x + 32, action: #selector(redo))
        _ = add("arrow.down.to.line", "保存", "保存 PNG  ⌘S", at: x + 66, action: #selector(save))
        let cancel = add("xmark", "取消", "取消  Esc", at: x + 100, action: #selector(cancel))
        cancel.accent = NSColor(srgbRed: 0.94, green: 0.30, blue: 0.30, alpha: 1)
        let done = add("checkmark", "复制完成", "复制并退出  ↩ / ⌘C", at: x + 134, action: #selector(copyImage))
        done.accent = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0.24, green: 0.84, blue: 0.50, alpha: 1)
                : NSColor(srgbRed: 0.10, green: 0.68, blue: 0.36, alpha: 1)
        }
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
        grip.frame = CGRect(x: 4, y: 5, width: 22 * scale, height: 34)
        for (button, x, width) in items {
            button.frame = CGRect(x: (x * scale).rounded(), y: 6, width: (width * scale).rounded(.down), height: 32)
        }
        for (line, x) in groups {
            line.frame = CGRect(x: (x * scale).rounded(), y: 12, width: 1, height: 20)
        }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); surface() }

    func refresh() {
        for (button, tool) in zip(tools, MarkTool.allCases) { button.chosen = session.tool == tool }
        undoButton.isEnabled = !session.marks.isEmpty
        undoButton.needsDisplay = true
        redoButton.isEnabled = session.canRedo
        redoButton.needsDisplay = true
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
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.25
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
    @objc private func save() { session.onCommit(true) }
    @objc private func cancel() { session.onCancel() }
    @objc private func copyImage() { session.onCommit(false) }
    @objc private func record() { session.onRecord(recordButton) }
}

/// Feishu-style inline floating secondary options bar docked directly below (or above) MarkupShelf,
/// featuring a directional caret pointing at the active tool, 3 tactile size dots, and 7 square color swatches.
final class MarkupOptionsBar: NSView {
    static let bodyHeight: CGFloat = 38
    static let caretHeight: CGFloat = 6
    static let totalHeight: CGFloat = bodyHeight + caretHeight

    private let session: CaptureSession
    var onStyleChange: () -> Void = {}
    private var sizeButtons: [SizeDotButton] = []
    private var swatchButtons: [SquareSwatchButton] = []
    private let divider = HairlineView()

    /// Whether the caret points UP (sub-bar is below MarkupShelf) or DOWN (sub-bar is above MarkupShelf).
    var pointsUp = true { didSet { needsDisplay = true; layoutControls() } }
    /// Caret horizontal center in this view's local coordinates.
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
        (1.5, 5.0, "细"),
        (3.0, 8.0, "中"),
        (6.0, 11.0, "粗")
    ]

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: 296, height: Self.totalHeight))
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: -3)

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
            let swatch = SquareSwatchButton(color: color, label: label)
            swatch.tag = i
            swatch.target = self
            swatch.action = #selector(selectColor(_:))
            addSubview(swatch)
            swatchButtons.append(swatch)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func preferredWidth(for tool: MarkTool) -> CGFloat {
        let hasW = tool.hasWidth
        let hasC = tool.hasColor
        var w: CGFloat = 12
        if hasW { w += 3 * 26 }
        if hasW && hasC { w += 15 }
        if hasC { w += CGFloat(Self.palette.count) * 26 }
        w += 10
        return w
    }

    func refresh() {
        guard let tool = session.optionsTool else { return }
        let hasW = tool.hasWidth
        let hasC = tool.hasColor

        let activeWidth: CGFloat
        let currentColor: NSColor
        if let idx = session.selectedMarkIndex, session.marks.indices.contains(idx) {
            activeWidth = session.marks[idx].width
            currentColor = session.marks[idx].color
        } else {
            activeWidth = session.thickness
            currentColor = session.ink[tool] ?? tool.defaultColor
        }

        let activeThicknessIndex = activeWidth < 2.2 ? 0 : activeWidth > 4.5 ? 2 : 1
        for (i, button) in sizeButtons.enumerated() {
            button.isHidden = !hasW
            button.chosen = i == activeThicknessIndex
        }
        divider.isHidden = !(hasW && hasC)

        for (i, button) in swatchButtons.enumerated() {
            button.isHidden = !hasC
            button.chosen = Self.colorsMatch(currentColor, Self.palette[i].0)
        }
        layoutControls()
        needsDisplay = true
    }

    private func layoutControls() {
        guard let tool = session.optionsTool else { return }
        let bodyTop: CGFloat = pointsUp ? Self.caretHeight : 0
        let hasW = tool.hasWidth
        let hasC = tool.hasColor
        var x: CGFloat = 10

        if hasW {
            for button in sizeButtons {
                button.frame = CGRect(x: x, y: bodyTop + 7, width: 24, height: 24)
                x += 26
            }
        }
        if hasW && hasC {
            divider.frame = CGRect(x: x + 5, y: bodyTop + 10, width: 1, height: 18)
            x += 15
        }
        if hasC {
            for button in swatchButtons {
                button.frame = CGRect(x: x, y: bodyTop + 7, width: 24, height: 24)
                x += 26
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bodyTop: CGFloat = pointsUp ? Self.caretHeight : 0
        let bodyRect = CGRect(x: 0.5, y: bodyTop + 0.5, width: bounds.width - 1, height: Self.bodyHeight - 1)
        let r: CGFloat = 9
        let cx = min(max(r + 10, caretX), bounds.width - r - 10)
        let cw: CGFloat = 6.5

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

    private static func colorsMatch(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return a == b }
        return abs(ca.redComponent - cb.redComponent) < 0.04
            && abs(ca.greenComponent - cb.greenComponent) < 0.04
            && abs(ca.blueComponent - cb.blueComponent) < 0.04
    }
}

private final class SizeDotButton: NSButton {
    let diameter: CGFloat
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
        if hover && !chosen {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            rounded(bounds, 6).fill()
        }
        let fill: NSColor = chosen ? (dark ? frameBlue : NSColor(srgbRed: 0.20, green: 0.44, blue: 1.0, alpha: 1))
            : (dark ? NSColor.white.withAlphaComponent(0.45) : NSColor(srgbRed: 0.56, green: 0.58, blue: 0.62, alpha: 1))
        let dotRect = CGRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2,
                             width: diameter, height: diameter)
        fill.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
    }
}

private final class SquareSwatchButton: NSButton {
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
        let box = CGRect(x: 3, y: 3, width: bounds.width - 6, height: bounds.height - 6)
        let shape = rounded(box, 4)
        swatch.setFill()
        shape.fill()

        let dark = GlintTheme.isDark(effectiveAppearance)
        let rgb = swatch.usingColorSpace(.sRGB)
        let luminance = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 0.5
        if luminance > 0.85 || (dark && luminance < 0.18) || hover {
            NSColor.labelColor.withAlphaComponent(hover ? 0.38 : 0.22).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }

        if chosen {
            let checkColor: NSColor = luminance > 0.72 ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1) : .white
            let check = NSBezierPath()
            // NSButton is flipped (top-down y)
            check.move(to: CGPoint(x: box.minX + 4.3, y: box.midY + 0.3))
            check.line(to: CGPoint(x: box.minX + 7.4, y: box.maxY - 4.6))
            check.line(to: CGPoint(x: box.maxX - 4.0, y: box.minY + 4.8))
            checkColor.setStroke()
            check.lineWidth = 1.8
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        }
    }
}
