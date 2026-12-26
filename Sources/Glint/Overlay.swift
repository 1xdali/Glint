import AppKit

final class CaptureWindow: NSWindow {
    weak var session: CaptureSession?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let session {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 { session.onCancel(); return }
            if event.keyCode == 36 || event.keyCode == 76 { session.onCommit(false); return }
            if flags.contains(.command) {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "c": session.onCommit(false); return
                case "s": session.onCommit(true); return
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
}

final class OverlayView: NSView {
    let session: CaptureSession
    let screenIndex: Int
    let safeRect: CGRect
    let shelf: ToolShelf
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
        super.init(frame: CGRect(origin: .zero, size: session.screens[screenIndex].rect.size))
        addSubview(shelf)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        let active = screenIndex == session.toolbarScreen
        shelf.isHidden = !active || session.gesture != nil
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
        if let local, local.intersects(bounds) { drawSelection(local, in: context) }
        if screenIndex == session.toolbarScreen {
            if let local, let output, session.mode != .display && session.mode != .window {
                drawDimensions(output, local: local)
            }
            if session.gesture == nil && (output == nil || session.hintOverride != nil) {
                drawHint()
            }
        }
    }

    private func drawSelection(_ rect: CGRect, in context: CGContext) {
        context.setStrokeColor(frameBlue.cgColor)
        context.setLineWidth(1.35)
        context.stroke(rect.insetBy(dx: 0.7, dy: 0.7))
        guard session.mode != .window && session.mode != .display, session.validSelection != nil,
              session.gesture == nil else { return }
        for handle in BoxHandle.allCases {
            let center = handle.point(in: rect)
            let grip = CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)
            NSColor.white.setFill()
            let path = rounded(grip, 1.5)
            path.fill()
            frameBlue.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawDimensions(_ rect: CGRect, local: CGRect) {
        let scale = session.screens.filter { $0.rect.intersects(rect) }.map(\.scale).max() ?? 1
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale).integral
        let text = "\(Int(pixels.width)) × \(Int(pixels.height))"
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white,
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let visible = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let width = textSize.width + 16
        let x = max(visible.minX + 12, min(local.minX, visible.maxX - width - 12))
        let y = local.minY - 29 >= visible.minY + 10 ? local.minY - 29 : max(visible.minY + 10, local.minY + 8)
        NSColor(srgbRed: 0.10, green: 0.12, blue: 0.17, alpha: 0.93).setFill()
        rounded(CGRect(x: x, y: y, width: width, height: 22), 6).fill()
        (text as NSString).draw(at: CGPoint(x: x + 8, y: y + (22 - textSize.height) / 2), withAttributes: attrs)
    }

    private func drawHint() {
        let text = session.hintOverride ?? (session.mode.hint + "   ·   Esc 取消")
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white.withAlphaComponent(0.90),
            .font: NSFont.systemFont(ofSize: 12, weight: .medium)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let x = max(8, min(shelf.frame.midX - size.width / 2, bounds.width - size.width - 8))
        let y = shelf.frame.minY > 31 ? shelf.frame.minY - 22 : shelf.frame.maxY + 6
        (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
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
        if !shelf.isHidden && shelf.frame.contains(convert(event.locationInWindow, from: nil)) {
            NSCursor.arrow.set()
            return
        }
        if session.mode == .window || session.mode == .display {
            NSCursor.pointingHand.set()
            return
        }
        if let selection = session.validSelection {
            switch BoxHandle.hit(point(event), in: selection) {
            case .n, .s: NSCursor.resizeUpDown.set(); return
            case .e, .w: NSCursor.resizeLeftRight.set(); return
            case .nw, .ne, .sw, .se: NSCursor.crosshair.set(); return
            case nil:
                if selection.contains(point(event)) { NSCursor.openHand.set(); return }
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
        window?.makeFirstResponder(self)
        session.begin(at: point(event), clicks: event.clickCount)
    }
    override func mouseDragged(with event: NSEvent) { session.drag(to: point(event)) }
    override func mouseUp(with event: NSEvent) { session.end(at: point(event)); updateCursor(event) }
    override func rightMouseDown(with event: NSEvent) { session.onCancel() }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x + screen.rect.minX, y: p.y + screen.rect.minY)
    }
}
