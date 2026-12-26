import AppKit

final class CaptureWindow: NSPanel {
    weak var session: CaptureSession?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let session {
            if let editor = contentView as? OverlayView, editor.isEnteringText {
                if event.keyCode == 53 { editor.finishText(commit: false); return }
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
                      let key = event.charactersIgnoringModifiers?.lowercased() {
                if !session.editing && session.mode == .region && key == "c",
                   let hex = session.sampleHex(at: session.hoverPoint) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hex, forType: .string)
                    session.hintOverride = "已复制颜色 \(hex)"
                    session.onChange()
                    return
                }
                if session.editing {
                    if let tool = MarkTool(rawValue: key) { session.use(tool); return }
                    if key == "v" { session.tool = nil; session.selectedMarkIndex = nil; session.onChange(); return }
                    if key == "i" { session.onPin(); return }
                    if key == "x" { session.onRecognize(); return }
                }
            }
        }
        super.sendEvent(event)
    }
}

final class OverlayView: NSView, NSTextFieldDelegate {
    let session: CaptureSession
    let screenIndex: Int
    let safeRect: CGRect
    let shelf: ToolShelf
    let markup: MarkupShelf
    let optionsBar: MarkupOptionsBar
    private var gripStart: CGPoint = .zero
    private var textEntry: (InlineTextField, CGPoint)?
    var isEnteringText: Bool { textEntry != nil }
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
        super.init(frame: CGRect(origin: .zero, size: session.screens[screenIndex].rect.size))
        addSubview(shelf)
        addSubview(markup)
        addSubview(optionsBar)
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
        let active = screenIndex == session.toolbarScreen
        shelf.isHidden = !active || session.gesture != nil || session.editing
        let gestureKeepsTools: Bool
        switch session.gesture {
        case .draw, .moveMark, nil: gestureKeepsTools = true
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
        if !markup.isHidden, let tool = session.tool, tool.hasWidth || tool.hasColor {
            let width = optionsBar.preferredWidth(for: tool)
            let height = MarkupOptionsBar.totalHeight
            let visible = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            let anchorX = markup.frame.minX + (markup.activeToolMidX() ?? 60)
            let subX = min(max(visible.minX + 12, markup.frame.minX), visible.maxX - width - 12)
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
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        drawTopDown(screen.image, in: context, rect: bounds)
        if let asset = session.asset {
            drawTopDown(asset.image, in: context, rect: asset.rect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY))
        }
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
            context.saveGState()
            context.translateBy(x: -screen.rect.minX, y: -screen.rect.minY)
            context.clip(to: output)
            drawMarks(session.marks + (session.draft.map { [$0] } ?? []), in: context, sources: session.sources)
            if let idx = session.selectedMarkIndex, session.marks.indices.contains(idx) {
                let box = session.marks[idx].boundingBox
                context.setStrokeColor(frameBlue.cgColor)
                context.setLineWidth(1.2)
                context.setLineDash(phase: 0, lengths: [4, 3])
                context.stroke(box)
            }
            context.restoreGState()
        }
        if let local, local.intersects(bounds) { drawSelection(local, in: context) }
        if screenIndex == session.toolbarScreen {
            if let local, let output, session.editing || (session.mode != .display && session.mode != .window) {
                drawDimensions(output, local: local)
            }
            if session.gesture == nil && (output == nil || session.hintOverride != nil) {
                drawHint()
            }
            if shouldShowLoupe() {
                drawLoupe(in: context)
            }
        }
    }

    private func shouldShowLoupe() -> Bool {
        guard screen.rect.contains(session.hoverPoint) else { return false }
        let localHover = CGPoint(x: session.hoverPoint.x - screen.rect.minX,
                                 y: session.hoverPoint.y - screen.rect.minY)
        if !shelf.isHidden && shelf.frame.insetBy(dx: -8, dy: -8).contains(localHover) { return false }
        switch session.gesture {
        case .select, .resize: return true
        case nil: return !session.editing && session.mode == .region
        default: return false
        }
    }

    private func drawLoupe(in context: CGContext) {
        let local = CGPoint(x: session.hoverPoint.x - screen.rect.minX,
                            y: session.hoverPoint.y - screen.rect.minY)
        let cardW: CGFloat = 122
        let previewH: CGFloat = 68
        let footerH: CGFloat = 38
        let cardH = previewH + footerH
        let visible = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)

        var x = local.x + 18
        var y = local.y + 18
        if x + cardW > visible.maxX - 10 { x = local.x - cardW - 18 }
        if y + cardH > visible.maxY - 10 { y = local.y - cardH - 18 }
        let card = CGRect(x: x, y: y, width: cardW, height: cardH)

        // Card backdrop + shadow
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 4), blur: 14,
                          color: NSColor.black.withAlphaComponent(0.42).cgColor)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.94).setFill()
        rounded(card, 10).fill()
        context.restoreGState()

        // Zoomed pixel sample (15×9 source pixels -> crisp nearest-neighbor)
        let previewRect = CGRect(x: card.minX + 1, y: card.minY + 1, width: cardW - 2, height: previewH - 1)
        let scale = screen.scale
        let sampleW = 15, sampleH = 9
        let cx = Int(local.x * scale), cy = Int(local.y * scale)
        let cropRect = CGRect(x: max(0, min(screen.image.width - sampleW, cx - sampleW / 2)),
                              y: max(0, min(screen.image.height - sampleH, cy - sampleH / 2)),
                              width: sampleW, height: sampleH)
        if let zoomed = screen.image.cropping(to: cropRect) {
            context.saveGState()
            rounded(previewRect, 9).addClip()
            context.interpolationQuality = .none
            drawTopDown(zoomed, in: context, rect: previewRect)

            // Center crosshair reticle
            let midX = previewRect.midX, midY = previewRect.midY
            context.setStrokeColor(frameBlue.withAlphaComponent(0.85).cgColor)
            context.setLineWidth(1)
            context.move(to: CGPoint(x: previewRect.minX, y: midY))
            context.addLine(to: CGPoint(x: previewRect.maxX, y: midY))
            context.move(to: CGPoint(x: midX, y: previewRect.minY))
            context.addLine(to: CGPoint(x: midX, y: previewRect.maxY))
            context.strokePath()
            context.setStrokeColor(NSColor.white.cgColor)
            context.stroke(CGRect(x: midX - 4, y: midY - 4, width: 8, height: 8))
            context.restoreGState()
        }

        // Hairline between preview and footer
        NSColor.white.withAlphaComponent(0.12).setFill()
        CGRect(x: card.minX, y: card.minY + previewH, width: cardW, height: 1).fill()

        // Footer: coordinates + sampled hex color
        let hex = session.sampleHex(at: session.hoverPoint) ?? "#000000"
        let coord = "\(Int(local.x * scale)), \(Int(local.y * scale))"
        let coordAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.68)
        ]
        (coord as NSString).draw(at: CGPoint(x: card.minX + 8, y: card.minY + previewH + 5), withAttributes: coordAttrs)

        // Tiny color swatch + hex + "C" copy badge
        let swatchColor = colorFromHex(hex)
        let dotRect = CGRect(x: card.minX + 8, y: card.minY + previewH + 21, width: 9, height: 9)
        swatchColor.setFill()
        rounded(dotRect, 2.5).fill()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        rounded(dotRect, 2.5).stroke()

        let hexAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        (hex as NSString).draw(at: CGPoint(x: card.minX + 21, y: card.minY + previewH + 19), withAttributes: hexAttrs)

        let copyTagAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.50)
        ]
        ("C 复制" as NSString).draw(at: CGPoint(x: card.maxX - 32, y: card.minY + previewH + 20), withAttributes: copyTagAttrs)

        // Outer hairline border
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let border = rounded(card.insetBy(dx: 0.5, dy: 0.5), 10)
        border.lineWidth = 1
        border.stroke()
    }

    private func colorFromHex(_ hex: String) -> NSColor {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard let value = UInt32(clean, radix: 16) else { return .black }
        return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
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
        let bar = session.editing ? markup.frame : shelf.frame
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
    override func rightMouseDown(with event: NSEvent) { session.onCancel() }

    func enterText(at point: CGPoint) {
        finishText(commit: true)
        let color = session.ink[.text] ?? MarkTool.text.defaultColor
        let fontSize = MarkTool.textFontSize(for: session.thickness)
        let field = InlineTextField(color: color, fontSize: fontSize)
        let height = ceil(fontSize * 1.45) + 8
        let x = min(max(8, point.x - screen.rect.minX - 4), bounds.width - 180)
        let y = min(max(8, point.y - screen.rect.minY - 4), bounds.height - height - 8)
        field.frame = CGRect(x: x, y: y, width: 170, height: height)
        field.delegate = self
        textEntry = (field, point)
        addSubview(field)
        window?.makeFirstResponder(field)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let (field, _) = textEntry else { return }
        let measured = (field.stringValue as NSString).size(withAttributes: [.font: field.font ?? NSFont.systemFont(ofSize: 18)]).width
        let newWidth = min(bounds.width - field.frame.minX - 12, max(170, ceil(measured) + 32))
        field.frame.size.width = newWidth
    }

    func controlTextDidEndEditing(_ obj: Notification) { finishText(commit: true) }

    func finishText(commit: Bool) {
        guard let (field, point) = textEntry else { return }
        textEntry = nil
        if commit { session.addText(field.stringValue, at: point) }
        field.removeFromSuperview()
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x + screen.rect.minX, y: p.y + screen.rect.minY)
    }
}

final class InlineTextField: NSTextField {
    init(color: NSColor, fontSize: CGFloat) {
        super.init(frame: .zero)
        font = .systemFont(ofSize: fontSize, weight: .semibold)
        textColor = color
        placeholderString = "输入文字，回车确认"
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.42).cgColor
        layer?.borderWidth = 1.2
        layer?.borderColor = frameBlue.withAlphaComponent(0.85).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }
}
