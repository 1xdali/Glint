import AppKit

final class CaptureWindow: NSPanel {
    weak var session: CaptureSession?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let session {
            if let editor = contentView as? OverlayView, editor.isEnteringText {
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // Always let active IME composition (Chinese/Japanese pinyin) handle Enter/Esc!
                if !editor.isComposingIME {
                    if event.keyCode == 53 { editor.finishText(commit: false); return }
                    if (event.keyCode == 36 || event.keyCode == 76) && flags.contains(.command) {
                        editor.finishText(commit: true)
                        return
                    }
                }
                super.sendEvent(event)
                return
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 { session.onCancel(); return }
            if event.keyCode == 36 || event.keyCode == 76 { session.onCommit(false); return }
            if (event.keyCode == 51 || event.keyCode == 117), session.deleteSelectedMark() { return }
            if flags.contains(.command) {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "c": session.onCommit(false); return
                case "s": session.onCommit(true); return
                case "z":
                    if flags.contains(.shift) { session.redo() } else { session.undo() }
                    return
                default: break
                }
            } else if !flags.contains(.control), !flags.contains(.option),
                      let key = event.charactersIgnoringModifiers?.lowercased(), session.editing {
                if let tool = MarkTool(rawValue: key) { session.use(tool); return }
                if key == "v" { session.tool = nil; session.selectedMarkIndex = nil; session.onChange(); return }
                if key == "i" { session.onPin(); return }
                if key == "x" { session.onRecognize(); return }
            }
        }
        super.sendEvent(event)
    }
}

final class OverlayView: NSView, NSTextViewDelegate {
    let session: CaptureSession
    let screenIndex: Int
    let safeRect: CGRect
    let shelf: ToolShelf
    let markup: MarkupShelf
    let optionsBar: MarkupOptionsBar

    private let backdropView = NSImageView()
    private let assetView = NSImageView()
    private let canvasLayerView: OverlayCanvasView

    private var gripStart: CGPoint = .zero
    private var textEntry: (editor: InlineTextEditor, point: CGPoint, editingIndex: Int?)?
    var isEnteringText: Bool { textEntry != nil }
    var isComposingIME: Bool { textEntry?.editor.hasMarkedText() == true }
    private var tracking: NSTrackingArea?
    private var screen: ScreenFrame { session.screens[screenIndex] }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(session: CaptureSession, screenIndex: Int, safeRect: CGRect) {
        self.session = session
        self.screenIndex = screenIndex
        self.safeRect = safeRect
        shelf = ToolShelf(session: session)
        markup = MarkupShelf(session: session)
        optionsBar = MarkupOptionsBar(session: session)
        canvasLayerView = OverlayCanvasView(session: session, screenIndex: screenIndex, safeRect: safeRect)
        let size = session.screens[screenIndex].rect.size
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true

        backdropView.frame = bounds
        backdropView.imageScaling = .scaleAxesIndependently
        backdropView.image = NSImage(cgImage: session.screens[screenIndex].image, size: size)
        addSubview(backdropView)

        assetView.imageScaling = .scaleAxesIndependently
        assetView.isHidden = true
        addSubview(assetView)

        canvasLayerView.frame = bounds
        canvasLayerView.shelfFrameProvider = { [weak self] in
            guard let self else { return .zero }
            return self.session.editing ? self.markup.frame : self.shelf.frame
        }
        canvasLayerView.editingTextIndexProvider = { [weak self] in self?.textEntry?.editingIndex }
        addSubview(canvasLayerView)

        addSubview(shelf)
        addSubview(markup)
        addSubview(optionsBar)

        optionsBar.onStyleChange = { [weak self] in
            self?.syncLiveTextStyle()
        }
        optionsBar.onDeleteSelected = { [weak self] in
            guard let self else { return }
            _ = self.session.deleteSelectedMark()
            self.window?.makeFirstResponder(self)
        }

        markup.configureGrip { [weak self] location, start in
            guard let self else { return }
            let p = self.convert(location, from: nil)
            if start {
                self.gripStart = CGPoint(x: p.x - self.markup.frame.minX, y: p.y - self.markup.frame.minY)
            } else {
                self.session.shelfOrigin = CGPoint(x: p.x - self.gripStart.x + self.screen.rect.minX,
                                                   y: p.y - self.gripStart.y + self.screen.rect.minY)
                self.session.onChange()
            }
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        if let asset = session.asset {
            assetView.image = NSImage(cgImage: asset.image, size: asset.rect.size)
            assetView.frame = asset.rect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            assetView.isHidden = false
        } else {
            assetView.isHidden = true
        }

        let active = screenIndex == session.toolbarScreen
        shelf.isHidden = !active || session.gesture != nil || session.editing
        let gestureKeepsTools: Bool
        switch session.gesture {
        case .draw, .moveMark, .resizeMark, nil: gestureKeepsTools = true
        default: gestureKeepsTools = false
        }
        markup.isHidden = !active || !session.editing || !gestureKeepsTools
        if !markup.isHidden, let selection = session.validSelection {
            let size = CGSize(width: min(MarkupShelf.naturalWidth, safeRect.width - 24), height: MarkupShelf.height)
            var bar = toolbarFrame(selection: selection, visible: safeRect, size: size)
            if let origin = session.shelfOrigin {
                bar.origin = clamp(origin, to: CGRect(x: safeRect.minX + 12, y: safeRect.minY + 12,
                    width: max(0, safeRect.width - size.width - 24), height: max(0, safeRect.height - size.height - 24)))
            }
            markup.frame = bar.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            markup.layoutSubtreeIfNeeded()
            markup.refresh()
        }
        if !markup.isHidden, let optTool = session.optionsTool, optTool.hasWidth || optTool.hasColor {
            let width = optionsBar.preferredWidth(for: optTool)
            let height = MarkupOptionsBar.totalHeight
            let visible = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            let anchorX = markup.frame.minX + (markup.activeToolMidX() ?? 60)
            let desiredX = anchorX - width / 2
            let minX = max(visible.minX + 12, markup.frame.minX)
            let maxX = min(visible.maxX - width - 12, markup.frame.maxX - width)
            let subX = maxX >= minX ? min(max(minX, desiredX), maxX) : max(visible.minX + 12, min(desiredX, visible.maxX - width - 12))
            let belowY = markup.frame.maxY + 4
            let placeBelow = belowY + height <= visible.maxY - 8
            let subY = placeBelow ? belowY : markup.frame.minY - height - 4
            optionsBar.isHidden = false
            optionsBar.pointsUp = placeBelow
            optionsBar.frame = CGRect(x: subX, y: subY, width: width, height: height)
            optionsBar.caretX = anchorX - subX
            optionsBar.refresh()
        } else {
            optionsBar.isHidden = true
        }
        if active && !shelf.isHidden {
            let shelfSize = ToolShelf.size(for: session.mode)
            let rect: CGRect
            if let selection = session.validSelection, session.mode != .window && session.mode != .display {
                rect = toolbarFrame(selection: selection, visible: safeRect, size: shelfSize)
            } else {
                rect = CGRect(x: safeRect.midX - shelfSize.width / 2,
                              y: safeRect.maxY - shelfSize.height - 44,
                              width: shelfSize.width, height: shelfSize.height)
            }
            shelf.frame = rect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            shelf.refresh()
        }

        canvasLayerView.needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .cursorUpdate, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if !markup.isHidden && markup.frame.contains(loc) { NSCursor.arrow.set(); return }
        if !optionsBar.isHidden && optionsBar.frame.contains(loc) { NSCursor.arrow.set(); return }
        if !shelf.isHidden && shelf.frame.contains(loc) { NSCursor.arrow.set(); return }
        if !session.editing && (session.mode == .window || session.mode == .display) {
            NSCursor.pointingHand.set()
            return
        }
        if let selection = session.validSelection {
            let p = point(event)
            // Selected mark handles
            if let idx = session.selectedMarkIndex, session.marks.indices.contains(idx),
               session.marks[idx].hitHandle(p) != nil {
                NSCursor.crosshair.set()
                return
            }
            // Existing mark hover
            let allowPick = session.tool == nil || !(session.tool?.isFreehand ?? false)
            if allowPick, session.marks.contains(where: { $0.hitTest(p) }) {
                NSCursor.openHand.set()
                return
            }
            switch BoxHandle.hit(p, in: selection) {
            case .n, .s: NSCursor.resizeUpDown.set(); return
            case .e, .w: NSCursor.resizeLeftRight.set(); return
            case .nw, .ne, .sw, .se: NSCursor.crosshair.set(); return
            case nil:
                if selection.contains(p) {
                    if session.tool == .text { NSCursor.iBeam.set(); return }
                    if session.tool == nil { NSCursor.openHand.set(); return }
                }
            }
        }
        NSCursor.crosshair.set()
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(event)
        if shelf.isHidden || !shelf.frame.contains(convert(event.locationInWindow, from: nil)) {
            session.hover(at: point(event))
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if !optionsBar.isHidden && optionsBar.frame.contains(loc) { return }
        finishText(commit: true)
        window?.makeFirstResponder(self)
        session.begin(at: point(event), clicks: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        session.drag(to: point(event), shift: event.modifierFlags.contains(.shift))
    }

    override func mouseUp(with event: NSEvent) {
        session.end(at: point(event), shift: event.modifierFlags.contains(.shift))
        updateCursor(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = point(event)
        if session.editing, let idx = session.marks.indices.reversed().first(where: { session.marks[$0].hitTest(p) }) {
            session.selectedMarkIndex = idx
            _ = session.deleteSelectedMark()
            return
        }
        session.onCancel()
    }

    func enterText(at point: CGPoint, editing index: Int? = nil) {
        finishText(commit: true)
        let existing = index.flatMap { session.marks.indices.contains($0) ? session.marks[$0] : nil }
        let color = existing?.color ?? session.ink[.text] ?? MarkTool.text.defaultColor
        let width = existing?.width ?? session.thickness
        let fontSize = MarkTool.textFontSize(for: width)

        let editor = InlineTextEditor(color: color, fontSize: fontSize, style: existing?.textStyle ?? session.textStyle)
        editor.delegate = self
        if let existing { editor.string = existing.label }
        let lineH = ceil(fontSize * 1.38)
        let initW: CGFloat = 28
        // Align editor inset (10, 7) so the first character matches Mark.draw(at: point) to the exact pixel
        let x = min(max(8, point.x - screen.rect.minX - 10), bounds.width - initW - 8)
        let y = min(max(8, point.y - screen.rect.minY - 7), bounds.height - lineH - 20)
        editor.frame = CGRect(x: x, y: y, width: initW, height: lineH + 14)
        textEntry = (editor, CGPoint(x: x + 10 + screen.rect.minX, y: y + 7 + screen.rect.minY), index)
        addSubview(editor)
        resizeTextEditor(editor)
        window?.makeFirstResponder(editor)
        canvasLayerView.needsDisplay = true
    }

    private func syncLiveTextStyle() {
        guard let entry = textEntry else { return }
        let color = session.ink[.text] ?? MarkTool.text.defaultColor
        let fontSize = MarkTool.textFontSize(for: session.thickness)
        entry.editor.applyStyle(color: color, fontSize: fontSize, style: session.textStyle)
        resizeTextEditor(entry.editor)
        window?.makeFirstResponder(entry.editor)
    }

    func textDidChange(_ notification: Notification) {
        guard let entry = textEntry else { return }
        entry.editor.needsDisplay = true
        resizeTextEditor(entry.editor)
    }

    private func resizeTextEditor(_ editor: InlineTextEditor) {
        let font = editor.font ?? NSFont.systemFont(ofSize: 19, weight: .semibold)
        let selectionRight = session.validSelection.map { $0.maxX - screen.rect.minX - 6 } ?? (bounds.width - 12)
        let maxW = max(140, selectionRight - editor.frame.minX)
        // Feishu-exact tight-hugging pill: 28px around the blinking cursor when empty, grows smoothly with every glyph!
        let newW: CGFloat
        if editor.string.isEmpty {
            newW = 28
        } else {
            let lines = editor.string.components(separatedBy: "\n")
            let longestLine = lines.map {
                ceil(($0 as NSString).size(withAttributes: [.font: font]).width)
            }.max() ?? 0
            newW = min(maxW, max(28, longestLine + 24))
        }
        editor.textContainer?.containerSize = CGSize(width: max(8, newW - 20), height: 1200)
        editor.layoutManager?.ensureLayout(for: editor.textContainer!)
        let usedH = editor.layoutManager?.usedRect(for: editor.textContainer!).height ?? ceil(font.pointSize * 1.35)
        let minLineH = ceil(font.ascender - font.descender + font.leading)
        let newH = max(minLineH, ceil(usedH)) + 14
        editor.frame.size = CGSize(width: newW, height: newH)
    }

    func finishText(commit: Bool) {
        guard let entry = textEntry else { return }
        textEntry = nil
        let value = entry.editor.string
        entry.editor.removeFromSuperview()
        if commit { session.addText(value, at: entry.point, replacing: entry.editingIndex) }
        window?.makeFirstResponder(self)
        canvasLayerView.needsDisplay = true
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x + screen.rect.minX, y: p.y + screen.rect.minY)
    }
}

/// Lightweight transparent drawing layer for dim scrim, selection handles, and vector annotations.
private final class OverlayCanvasView: NSView {
    let session: CaptureSession
    let screenIndex: Int
    let safeRect: CGRect
    var shelfFrameProvider: () -> CGRect = { .zero }
    var editingTextIndexProvider: () -> Int? = { nil }
    private var screen: ScreenFrame { session.screens[screenIndex] }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(session: CaptureSession, screenIndex: Int, safeRect: CGRect) {
        self.session = session
        self.screenIndex = screenIndex
        self.safeRect = safeRect
        super.init(frame: CGRect(origin: .zero, size: session.screens[screenIndex].rect.size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let output = session.outputRect ?? (session.mode == .window ? nil : session.selection)
        let local = output?.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        context.saveGState()
        context.addRect(bounds)
        if let local {
            let cutout = local.intersection(bounds)
            if !cutout.isNull { context.addRect(cutout) }
        }
        context.setFillColor(CGColor(srgbRed: 0.025, green: 0.04, blue: 0.08, alpha: 0.50))
        context.drawPath(using: .eoFill)
        context.restoreGState()

        if session.editing, let output {
            let hiddenIndex = editingTextIndexProvider()
            let visibleMarks = session.marks.enumerated().compactMap { $0.offset == hiddenIndex ? nil : $0.element }
            context.saveGState()
            context.translateBy(x: -screen.rect.minX, y: -screen.rect.minY)
            context.clip(to: output)
            drawMarks(visibleMarks + (session.draft.map { [$0] } ?? []), in: context, sources: session.sources)

            // Draw dashed selection box + interactive resize/reshape handles on the selected mark
            if let idx = session.selectedMarkIndex, idx != hiddenIndex, session.marks.indices.contains(idx) {
                let mark = session.marks[idx]
                let box = mark.boundingBox
                context.saveGState()
                context.setStrokeColor(frameBlue.withAlphaComponent(0.9).cgColor)
                context.setLineWidth(1.1)
                context.setLineDash(phase: 0, lengths: [4, 3])
                context.stroke(box)
                context.restoreGState()

                for (_, pos) in mark.handles {
                    let dot = CGRect(x: pos.x - 4.5, y: pos.y - 4.5, width: 9, height: 9)
                    context.saveGState()
                    context.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                                      color: NSColor.black.withAlphaComponent(0.32).cgColor)
                    NSColor.white.setFill()
                    let circle = NSBezierPath(ovalIn: dot)
                    circle.fill()
                    context.restoreGState()
                    frameBlue.setStroke()
                    circle.lineWidth = 1.6
                    circle.stroke()
                }
            }
            context.restoreGState()
        }
        if let local, local.intersects(bounds) { drawSelection(local, in: context) }
        if screenIndex == session.toolbarScreen {
            if let local, let output, session.editing || (session.mode != .display && session.mode != .window) {
                drawDimensions(output, local: local)
            }
            if session.gesture == nil && (output == nil || session.hintOverride != nil || (session.mode == .record && session.validSelection == nil)) {
                drawHint()
            }
        }
    }

    private func drawSelection(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.32).cgColor)
        context.setLineWidth(2.6)
        context.stroke(rect.insetBy(dx: 0.7, dy: 0.7))
        context.setStrokeColor(frameBlue.cgColor)
        context.setLineWidth(1.5)
        context.stroke(rect.insetBy(dx: 0.7, dy: 0.7))
        context.restoreGState()
        guard (session.editing || (session.mode != .window && session.mode != .display)), session.validSelection != nil,
              session.gesture == nil else { return }
        for handle in BoxHandle.allCases {
            let center = handle.point(in: rect)
            let grip = CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                              color: NSColor.black.withAlphaComponent(0.32).cgColor)
            NSColor.white.setFill()
            let path = NSBezierPath(ovalIn: grip)
            path.fill()
            context.restoreGState()
            frameBlue.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
    }

    private func drawDimensions(_ rect: CGRect, local: CGRect) {
        let scale = session.sources.filter { $0.rect.intersects(rect) }.map(\.scale).max() ?? 1
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale).integral
        let text = "\(Int(pixels.width)) × \(Int(pixels.height))"
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white.withAlphaComponent(0.95),
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let visible = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let width = textSize.width + 18
        let x = max(visible.minX + 12, min(local.minX, visible.maxX - width - 12))
        let y = local.minY - 32 >= visible.minY + 10 ? local.minY - 32 : max(visible.minY + 10, local.minY + 10)
        let pill = CGRect(x: x, y: y, width: width, height: 24)
        let shape = rounded(pill, 7)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.88).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        (text as NSString).draw(at: CGPoint(x: x + 9, y: y + (24 - textSize.height) / 2), withAttributes: attrs)
    }

    private func drawHint() {
        let text = session.hintOverride ?? (session.mode.hint + "  ·  Esc 取消")
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let pillWidth = size.width + 22
        let pillHeight: CGFloat = 24
        let bar = shelfFrameProvider()
        let x = max(8, min(bar.midX - pillWidth / 2, bounds.width - pillWidth - 8))
        let y = bar.minY > 36 ? bar.minY - 32 : bar.maxY + 8
        let pill = CGRect(x: x, y: y, width: pillWidth, height: pillHeight)
        let shape = rounded(pill, 12)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.78).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.12).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        (text as NSString).draw(at: CGPoint(x: x + 11, y: y + (pillHeight - size.height) / 2), withAttributes: attrs)
    }
}

/// Feishu-exact tight-hugging, IME-safe, multi-line transparent NSTextView with a sleek rounded solid blue outline.
final class InlineTextEditor: NSTextView {
    private let outlineLayer = CAShapeLayer()
    private var currentStyle: TextStyle = .plain
    private var inkColor: NSColor = frameBlue

    init(color: NSColor, fontSize: CGFloat, style: TextStyle = .plain) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 1000, height: 1000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        super.init(frame: .zero, textContainer: container)

        isRichText = false
        importsGraphics = false
        drawsBackground = false
        backgroundColor = .clear
        textContainerInset = CGSize(width: 10, height: 7)
        insertionPointColor = frameBlue
        isHorizontallyResizable = false
        isVerticallyResizable = false
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.clear.cgColor

        outlineLayer.fillColor = NSColor.clear.cgColor
        outlineLayer.strokeColor = frameBlue.cgColor
        outlineLayer.lineWidth = 1.6
        layer?.addSublayer(outlineLayer)

        applyStyle(color: color, fontSize: fontSize, style: style)
    }
    required init?(coder: NSCoder) { fatalError() }

    func applyStyle(color: NSColor, fontSize: CGFloat, style: TextStyle) {
        currentStyle = style
        inkColor = color
        let styledFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        font = styledFont
        let rgb = color.usingColorSpace(.sRGB)
        let lum = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 0.5

        var attrs: [NSAttributedString.Key: Any] = [.font: styledFont]
        switch style {
        case .plain:
            layer?.backgroundColor = NSColor.clear.cgColor
            textColor = color
            attrs[.foregroundColor] = color
        case .filled:
            layer?.backgroundColor = color.cgColor
            let fg: NSColor = lum > 0.72 ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 1) : .white
            textColor = fg
            attrs[.foregroundColor] = fg
        case .outlined:
            layer?.backgroundColor = NSColor.clear.cgColor
            textColor = color
            attrs[.foregroundColor] = color
            attrs[.strokeColor] = lum > 0.72 ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 0.95) : NSColor.white
            attrs[.strokeWidth] = -3.2
        }
        typingAttributes = attrs
        if let storage = textStorage, storage.length > 0 {
            storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
        }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        outlineLayer.frame = bounds
        outlineLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.8, dy: 0.8),
                                   cornerWidth: 8, cornerHeight: 8, transform: nil)
    }
}
