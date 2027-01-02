import AppKit

final class ShelfGrip: NSView {
    var move: (CGPoint, Bool) -> Void = { _, _ in }, reset: () -> Void = {}, movesWindow = false
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        for dy in [-5.0, 0.0, 5.0] { NSBezierPath(ovalIn: CGRect(x: bounds.midX - 1.25, y: bounds.midY + dy - 1.25, width: 2.5, height: 2.5)).fill() }
    }
    override func mouseDown(with e: NSEvent) {
        if movesWindow { window?.performDrag(with: e); return }
        if e.clickCount == 2 { reset(); return }
        move(e.locationInWindow, true)
    }
    override func mouseDragged(with e: NSEvent) { move(e.locationInWindow, false) }
}

final class MarkupShelf: NSView {
    static let naturalWidth: CGFloat = 657, height: CGFloat = 44
    private let session: CaptureSession
    private let shell: GlassShell
    private let grip = ShelfGrip()
    private var items: [(ToolbarButton, CGFloat, CGFloat)] = []
    private var tools: [ToolbarButton] = []
    private var groups: [(HairlineView, CGFloat)] = []
    private var undoBtn: ToolbarButton!, redoBtn: ToolbarButton!, scrollBtn: ToolbarButton!, recordBtn: ToolbarButton!

    init(session: CaptureSession) {
        self.session = session
        let frame = CGRect(x: 0, y: 0, width: Self.naturalWidth, height: Self.height)
        shell = GlassShell(frame: frame, radius: 14, materialAlpha: 0.32, withinWindow: true)
        super.init(frame: frame)
        wantsLayer = true; layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 18; layer?.shadowOffset = CGSize(width: 0, height: -6)
        shell.autoresizingMask = [.width, .height]; addSubview(shell)
        shell.addSubview(grip)
        grip.reset = { [weak session] in session?.shelfOrigin = nil; session?.onChange() }
        grip.toolTip = t("拖动工具栏 · 双击复位", "Drag dock · Double-click to reset")

        var x: CGFloat = 22
        for (i, tool) in MarkTool.allCases.enumerated() {
            if i == 5 { divide(x + 4); x += 11 }
            let b = add(tool.icon, tool.title, "\(tool.title)  \(tool.rawValue.uppercased())", at: x, action: #selector(pick(_:)))
            b.tag = i; tools.append(b); x += 29
        }
        divide(x + 4); x += 11
        _ = add("pin", t("钉图", "Pin"), t("钉在桌面  I", "Pin to screen  I"), at: x, action: #selector(pin))
        _ = add("text.viewfinder", t("识别文字", "OCR"), t("识别并复制文字  X", "Recognize text  X"), at: x + 29, action: #selector(ocr))
        scrollBtn = add("arrow.up.and.down.text.horizontal", t("滚动长图", "Scroll"), t("滚动截长图", "Scrolling capture"), at: x + 58, action: #selector(scrollCap))
        recordBtn = add("record.circle", t("选区录屏", "Record"), t("选区录屏", "Record region"), at: x + 87, action: #selector(record))
        x += 116; divide(x + 4); x += 11
        undoBtn = add("arrow.uturn.backward", t("撤销", "Undo"), t("撤销  ⌘Z", "Undo  ⌘Z"), at: x, action: #selector(undo))
        redoBtn = add("arrow.uturn.forward", t("重做", "Redo"), t("重做  ⇧⌘Z", "Redo  ⇧⌘Z"), at: x + 29, action: #selector(redo))
        _ = add("arrow.down.to.line", t("保存", "Save"), t("保存 PNG  ⌘S", "Save PNG  ⌘S"), at: x + 58, action: #selector(save))
        add("xmark", t("取消", "Cancel"), t("取消  Esc", "Cancel  Esc"), at: x + 87, action: #selector(cancel)).accent = .secondaryLabelColor
        let done = ToolbarButton(icon: "checkmark", label: t("复制", "Copy"), hint: t("复制并退出  ↩", "Copy & close  ↩"), primary: true)
        done.target = self; done.action = #selector(copyImg); shell.addSubview(done); items.append((done, x + 120, 68))
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func configureGrip(_ move: @escaping (CGPoint, Bool) -> Void) { grip.move = move }
    func activeToolMidX() -> CGFloat? {
        session.optionsTool.flatMap { MarkTool.allCases.firstIndex(of: $0) }.flatMap { tools.indices.contains($0) ? tools[$0].frame.midX : nil }
    }

    override func layout() {
        super.layout()
        let s = bounds.width / Self.naturalWidth
        grip.frame = CGRect(x: 4, y: 6, width: 16 * s, height: 32)
        for (b, x, w) in items { b.frame = CGRect(x: (x * s).rounded(), y: 7, width: (w * s).rounded(.down), height: 30) }
        for (l, x) in groups { l.frame = CGRect(x: (x * s).rounded(), y: 12, width: 1, height: 20) }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 14, cornerHeight: 14, transform: nil)
    }

    func refresh() {
        for (b, t) in zip(tools, MarkTool.allCases) { b.chosen = session.tool == t }
        setEnabled(undoBtn, session.canUndo)
        setEnabled(redoBtn, session.canRedo)
        setEnabled(scrollBtn, session.asset == nil)
        if #available(macOS 15, *) { setEnabled(recordBtn, session.asset == nil) }
        else { setEnabled(recordBtn, false); recordBtn.toolTip = "选区录屏需要 macOS 15" }
    }

    private func setEnabled(_ button: ToolbarButton, _ enabled: Bool) {
        if button.isEnabled != enabled {
            button.isEnabled = enabled
            button.needsDisplay = true
        }
    }

    @discardableResult private func add(_ icon: String, _ name: String, _ hint: String, at x: CGFloat, action: Selector) -> ToolbarButton {
        let b = ToolbarButton(icon: icon, label: name, hint: hint); b.target = self; b.action = action
        shell.addSubview(b); items.append((b, x, 28)); return b
    }
    private func divide(_ x: CGFloat) { let l = HairlineView(); shell.addSubview(l); groups.append((l, x)) }
    private func commitInlineText() { (superview as? OverlayView)?.finishText(commit: true) }
    @objc private func pick(_ s: NSButton) { commitInlineText(); session.use(MarkTool.allCases[s.tag]) }
    @objc private func undo() { commitInlineText(); session.undo() }
    @objc private func redo() { commitInlineText(); session.redo() }
    @objc private func pin() { commitInlineText(); session.onPin() }
    @objc private func ocr() { commitInlineText(); session.onRecognize() }
    @objc private func scrollCap() { commitInlineText(); session.onScroll() }
    @objc private func save() { commitInlineText(); session.onCommit(true) }
    @objc private func cancel() { (superview as? OverlayView)?.finishText(commit: false); session.onCancel() }
    @objc private func copyImg() { commitInlineText(); session.onCommit(false) }
    @objc private func record() { commitInlineText(); session.onRecord(recordBtn) }
}

final class MarkupOptionsBar: NSView {
    static let bodyHeight: CGFloat = 42, caretHeight: CGFloat = 6, totalHeight: CGFloat = 48
    private let session: CaptureSession
    var onStyleChange: () -> Void = {}, onDeleteSelected: () -> Void = {}
    private var textStyleBtns: [TextStyleButton] = [], sizeBtns: [SizeDotButton] = [], swatchBtns: [ColorJewelButton] = []
    private let fontSizeStepper = FontSizeStepper()
    private let mainDiv = HairlineView(), delDiv = HairlineView(), delBtn = SubBarTrashButton()
    private var lastLayoutKey = ""
    private var lastShadowKey = ""
    var pointsUp = true { didSet { if oldValue != pointsUp { needsDisplay = true; layoutControls(); updateShadowPath() } } }
    var caretX: CGFloat = 44 { didSet { if abs(oldValue - caretX) > 0.5 { needsDisplay = true } } }
    override var isFlipped: Bool { true }

    static let palette: [(NSColor, String)] = [
        (NSColor(srgbRed: 0.96, green: 0.29, blue: 0.27, alpha: 1), "红色"),
        (NSColor(srgbRed: 1.00, green: 0.78, blue: 0.04, alpha: 1), "黄色"),
        (NSColor(srgbRed: 0.18, green: 0.77, blue: 0.39, alpha: 1), "绿色"),
        (NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1), "蓝色"),
        (NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1), "黑色"),
        (NSColor(srgbRed: 0.56, green: 0.58, blue: 0.62, alpha: 1), "灰色"),
        (.white, "白色")
    ]
    private static let thicknesses: [(CGFloat, CGFloat, String)] = [(1.5, 5.5, "细"), (3.0, 8.5, "中"), (6.0, 12.0, "粗")]

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: 316, height: Self.totalHeight))
        wantsLayer = true; layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 15; layer?.shadowOffset = CGSize(width: 0, height: -4)

        for s in TextStyle.allCases {
            let b = TextStyleButton(style: s); b.tag = s.rawValue; b.target = self; b.action = #selector(selTextStyle(_:))
            addSubview(b); textStyleBtns.append(b)
        }
        fontSizeStepper.onStep = { [weak self] delta in
            guard let self else { return }
            if self.session.stepActiveSize(delta: delta) {
                self.refresh()
                self.onStyleChange()
            }
        }
        addSubview(fontSizeStepper)
        for (i, (_, d, l)) in Self.thicknesses.enumerated() {
            let b = SizeDotButton(diameter: d, label: l); b.tag = i; b.target = self; b.action = #selector(selWidth(_:))
            addSubview(b); sizeBtns.append(b)
        }
        addSubview(mainDiv)
        for (i, (c, l)) in Self.palette.enumerated() {
            let b = ColorJewelButton(color: c, label: l); b.tag = i; b.target = self; b.action = #selector(selColor(_:))
            addSubview(b); swatchBtns.append(b)
        }
        addSubview(delDiv); delBtn.target = self; delBtn.action = #selector(triggerDel); addSubview(delBtn)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var showsDelete: Bool { session.selectedMarkIndex.map { session.marks.indices.contains($0) } ?? false }

    func preferredWidth(for tool: MarkTool) -> CGFloat {
        24 + (tool == .text ? 165 : tool.hasWidth ? 81 : 0) + (tool.hasWidth && tool.hasColor ? 17 : 0)
            + (tool.hasColor ? CGFloat(Self.palette.count) * 28 : 0) + (showsDelete ? 41 : 0)
    }

    func refresh() {
        guard let tool = session.optionsTool else { return }
        let m = session.selectedMarkIndex.flatMap { session.marks.indices.contains($0) ? session.marks[$0] : nil }
        let activeW = m?.width ?? session.thickness, activeC = m?.color ?? session.ink[tool] ?? tool.defaultColor
        let activeS = m?.textStyle ?? session.textStyle, isText = tool == .text
        for (i, b) in textStyleBtns.enumerated() { b.isHidden = !isText; b.chosen = i == activeS.rawValue }
        fontSizeStepper.isHidden = !isText
        if isText {
            fontSizeStepper.pointSize = Int((m?.resolvedTextPointSize ?? session.textPointSize).rounded())
        }
        let wIdx = activeW < 2.2 ? 0 : activeW > 4.5 ? 2 : 1
        for (i, b) in sizeBtns.enumerated() { b.isHidden = !tool.hasWidth || isText; b.chosen = i == wIdx }
        mainDiv.isHidden = !(tool.hasWidth && tool.hasColor)
        for (i, b) in swatchBtns.enumerated() { b.isHidden = !tool.hasColor; b.chosen = Self.match(activeC, Self.palette[i].0) }
        delDiv.isHidden = !showsDelete; delBtn.isHidden = !showsDelete
        let layoutKey = "\(tool.rawValue)-\(showsDelete)-\(pointsUp)-\(Int(bounds.width))"
        if layoutKey != lastLayoutKey {
            lastLayoutKey = layoutKey
            layoutControls()
            updateShadowPath()
            needsDisplay = true
        }
    }

    private func updateShadowPath() {
        let top: CGFloat = pointsUp ? Self.caretHeight : 0
        let key = "\(Int(bounds.width))-\(Int(bounds.height))-\(pointsUp)"
        guard key != lastShadowKey else { return }
        lastShadowKey = key
        let r = CGRect(x: 0, y: top, width: bounds.width, height: Self.bodyHeight)
        layer?.shadowPath = CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)
    }

    private func layoutControls() {
        guard let tool = session.optionsTool else { return }
        let top: CGFloat = pointsUp ? Self.caretHeight : 0; var x: CGFloat = 12
        if tool == .text {
            for b in textStyleBtns { b.frame = CGRect(x: x, y: top + 8, width: 26, height: 26); x += 27 }
            fontSizeStepper.frame = CGRect(x: x + 6, y: top + 8, width: 78, height: 26)
            x += 84
        } else if tool.hasWidth {
            for b in sizeBtns { b.frame = CGRect(x: x, y: top + 8, width: 26, height: 26); x += 27 }
        }
        if tool.hasWidth && tool.hasColor { mainDiv.frame = CGRect(x: x + 6, y: top + 12, width: 1, height: 18); x += 17 }
        if tool.hasColor { for b in swatchBtns { b.frame = CGRect(x: x, y: top + 8, width: 26, height: 26); x += 28 } }
        if showsDelete { delDiv.frame = CGRect(x: x + 4, y: top + 12, width: 1, height: 18); delBtn.frame = CGRect(x: x + 15, y: top + 8, width: 26, height: 26) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let top: CGFloat = pointsUp ? Self.caretHeight : 0
        let r = CGRect(x: 0.5, y: top + 0.5, width: bounds.width - 1, height: Self.bodyHeight - 1)
        let cx = min(max(22, caretX), bounds.width - 22), cw: CGFloat = 7
        let body = rounded(r, 12)
        let caret = NSBezierPath()
        if pointsUp {
            caret.move(to: CGPoint(x: cx - cw, y: r.minY + 1)); caret.line(to: CGPoint(x: cx, y: 0.5)); caret.line(to: CGPoint(x: cx + cw, y: r.minY + 1))
        } else {
            caret.move(to: CGPoint(x: cx - cw, y: r.maxY - 1)); caret.line(to: CGPoint(x: cx, y: bounds.height - 0.5)); caret.line(to: CGPoint(x: cx + cw, y: r.maxY - 1))
        }
        GlintTheme.hudSurface.setFill(); body.fill(); caret.fill()
        GlintTheme.hudBorder.setStroke(); body.lineWidth = 1; body.stroke()
        caret.lineWidth = 1; caret.stroke()
        // Cover the 1px seam under the caret base
        GlintTheme.hudSurface.setFill()
        CGRect(x: cx - cw + 1, y: pointsUp ? r.minY - 0.5 : r.maxY - 1.5, width: (cw - 1) * 2, height: 2).fill()
    }

    @objc private func selTextStyle(_ s: NSButton) { if let st = TextStyle(rawValue: s.tag) { session.setActiveTextStyle(st); refresh(); onStyleChange() } }
    @objc private func selWidth(_ s: NSButton) { session.setActiveThickness(Self.thicknesses[s.tag].0); refresh(); onStyleChange() }
    @objc private func selColor(_ s: NSButton) { session.setActiveColor(Self.palette[s.tag].0); refresh(); onStyleChange() }
    @objc private func triggerDel() { onDeleteSelected() }

    private static func match(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return a == b }
        return abs(ca.redComponent - cb.redComponent) < 0.04 && abs(ca.greenComponent - cb.greenComponent) < 0.04 && abs(ca.blueComponent - cb.blueComponent) < 0.04
    }
}

private final class TextStyleButton: HoverButton {
    let style: TextStyle; var chosen = false { didSet { if oldValue != chosen { needsDisplay = true } } }
    init(style: TextStyle) {
        self.style = style
        super.init(frame: .zero)
        isBordered = false
        let label: String
        switch style {
        case .plain: label = t("纯文字", "Plain")
        case .filled: label = t("底色", "Background")
        case .outlined: label = t("描边", "Outline")
        }
        toolTip = label
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), accent = dark ? frameBlue : glintBlue
        if chosen { accent.withAlphaComponent(dark ? 0.22 : 0.12).setFill(); rounded(bounds, 7).fill() }
        else if hover { NSColor.labelColor.withAlphaComponent(0.08).setFill(); rounded(bounds, 7).fill() }
        let ink: NSColor = chosen ? accent : .labelColor
        let glyph = NSBezierPath()
        let x = bounds.midX, y = bounds.midY
        let contour: [(CGFloat, CGFloat)] = [
            (-7, -7), (7, -7), (7, -2.8), (5.2, -2.8), (5.2, -5),
            (1.15, -5), (1.15, 5), (3.7, 5), (3.7, 7), (-3.7, 7),
            (-3.7, 5), (-1.15, 5), (-1.15, -5), (-5.2, -5), (-5.2, -2.8), (-7, -2.8)
        ]
        glyph.move(to: CGPoint(x: x - 7, y: y + (isFlipped ? -7 : 7)))
        for (dx, dy) in contour.dropFirst() {
            glyph.line(to: CGPoint(x: x + dx, y: y + (isFlipped ? dy : -dy)))
        }
        glyph.close()

        switch style {
        case .plain:
            ink.setFill(); glyph.fill()
        case .filled:
            ink.setFill(); rounded(bounds.insetBy(dx: 3.5, dy: 3.5), 4).fill()
            GlintTheme.hudSurface.setFill(); glyph.fill()
        case .outlined:
            ink.setStroke()
            glyph.lineWidth = 1.25; glyph.lineJoinStyle = .round
            glyph.stroke()
        }
    }
}

private final class SizeDotButton: HoverButton {
    let diameter: CGFloat; var chosen = false { didSet { if oldValue != chosen { needsDisplay = true } } }
    init(diameter: CGFloat, label: String) { self.diameter = diameter; super.init(frame: .zero); isBordered = false; toolTip = label; setAccessibilityLabel("线条粗细 \(label)") }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), accent = dark ? frameBlue : glintBlue
        if chosen { accent.withAlphaComponent(dark ? 0.22 : 0.12).setFill(); rounded(bounds, 7).fill() }
        else if hover { NSColor.labelColor.withAlphaComponent(0.08).setFill(); rounded(bounds, 7).fill() }
        (chosen ? accent : (dark ? NSColor.white.withAlphaComponent(0.55) : NSColor(srgbRed: 0.50, green: 0.53, blue: 0.58, alpha: 1))).setFill()
        NSBezierPath(ovalIn: CGRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2, width: diameter, height: diameter)).fill()
    }
}

private final class FontSizeStepper: HoverView {
    var pointSize: Int = 14 { didSet { if oldValue != pointSize { needsDisplay = true } } }
    var onStep: (Int) -> Void = { _ in }
    private var hoverZone: Int = 0 // -1 minus, 1 plus, 0 none
    private var moveTracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = t("字号  [ / ]", "Font size  [ / ]")
        setAccessibilityLabel(t("字号", "Font size"))
    }
    required init?(coder: NSCoder) { fatalError() }

    private func zone(at p: CGPoint) -> Int {
        p.x < 22 ? -1 : p.x > bounds.width - 22 ? 1 : 0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let moveTracking { removeTrackingArea(moveTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        moveTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let z = zone(at: convert(event.locationInWindow, from: nil))
        if z != hoverZone { hoverZone = z; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if hoverZone != 0 { hoverZone = 0; needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        let z = zone(at: convert(event.locationInWindow, from: nil))
        if z != 0 { onStep(z) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > 0.2 else { return }
        onStep(event.scrollingDeltaY > 0 ? 1 : -1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shell = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        GlintTheme.controlFill.setFill(); shell.fill()
        GlintTheme.controlBorder.setStroke(); shell.lineWidth = 0.85; shell.stroke()

        if hoverZone == -1 {
            GlintTheme.controlHover.setFill()
            rounded(CGRect(x: 1, y: 1, width: 21, height: bounds.height - 2), 6).fill()
        } else if hoverZone == 1 {
            GlintTheme.controlHover.setFill()
            rounded(CGRect(x: bounds.width - 22, y: 1, width: 21, height: bounds.height - 2), 6).fill()
        }

        let symAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        for (txt, cx) in [("−", CGFloat(11.5)), ("+", bounds.width - 11.5)] {
            let sz = (txt as NSString).size(withAttributes: symAttrs)
            (txt as NSString).draw(at: CGPoint(x: cx - sz.width / 2, y: (bounds.height - sz.height) / 2 - 0.5), withAttributes: symAttrs)
        }
        let valAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        let label = "\(pointSize)" as NSString
        let vsz = label.size(withAttributes: valAttrs)
        label.draw(at: CGPoint(x: (bounds.width - vsz.width) / 2, y: (bounds.height - vsz.height) / 2), withAttributes: valAttrs)
    }
}

private final class SubBarTrashButton: HoverButton {
    init() { super.init(frame: .zero); isBordered = false; toolTip = t("删除选中标注  ⌫", "Delete mark  ⌫"); setAccessibilityLabel(t("删除选中标注", "Delete mark")) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        if hover { glintRed.withAlphaComponent(0.14).setFill(); rounded(bounds, 7).fill() }
        let side: CGFloat = 20
        let iconFrame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        _ = DuotoneIcons.draw("trash", in: iconFrame,
                              primary: hover ? glintRed : .secondaryLabelColor, secondaryAlpha: hover ? 0.28 : 0.20)
    }
}

private final class ColorJewelButton: HoverButton {
    let swatch: NSColor; var chosen = false { didSet { if oldValue != chosen { needsDisplay = true } } }
    init(color: NSColor, label: String) { swatch = color; super.init(frame: .zero); isBordered = false; toolTip = label; setAccessibilityLabel(label) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), accent = dark ? frameBlue : glintBlue
        if chosen || hover {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            (chosen ? accent.withAlphaComponent(0.85) : NSColor.labelColor.withAlphaComponent(0.22)).setStroke()
            ring.lineWidth = chosen ? 1.6 : 1.2; ring.stroke()
        }
        let cRect = bounds.insetBy(dx: 4, dy: 4), c = NSBezierPath(ovalIn: cRect)
        swatch.setFill(); c.fill()
        if swatch.isLight || dark { NSColor.labelColor.withAlphaComponent(0.20).setStroke(); c.lineWidth = 0.85; c.stroke() }
        if chosen {
            let ck = NSBezierPath()
            ck.move(to: CGPoint(x: cRect.minX + 4.4, y: cRect.midY + 0.2))
            ck.line(to: CGPoint(x: cRect.minX + 7.4, y: cRect.maxY - 4.7))
            ck.line(to: CGPoint(x: cRect.maxX - 4.1, y: cRect.minY + 4.9))
            (swatch.isLight ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1) : .white).setStroke()
            ck.lineWidth = 1.75; ck.lineCapStyle = .round; ck.lineJoinStyle = .round; ck.stroke()
        }
    }
}
