import AppKit

final class CaptureWindow: NSPanel {
    weak var session: CaptureSession?
    private(set) var isSpaceHeld = false
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyUp, event.keyCode == 49 {
            isSpaceHeld = false
            super.sendEvent(event)
            return
        }
        if event.type == .keyDown, let session {
            if let v = contentView as? OverlayView, v.isEnteringText {
                let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if !v.isComposingIME {
                    if event.keyCode == 53 { v.finishText(commit: false); return }
                    if (event.keyCode == 36 || event.keyCode == 76) && f.contains(.command) { v.finishText(commit: true); return }
                }
                super.sendEvent(event); return
            }
            if event.keyCode == 49, case .select = session.gesture {
                isSpaceHeld = true
                return
            }
            let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let ov = contentView as? OverlayView
            if event.keyCode == 53 {
                if let ov, !ov.recordBar.isHidden { ov.hideRecordBar(); return }
                if session.editing && (session.tool != nil || session.selectedMarkIndex != nil) {
                    session.tool = nil; session.selectedMarkIndex = nil; session.onChange(); return
                }
                session.onCancel(); return
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                if let ov, !ov.recordBar.isHidden { ov.recordBar.triggerStart(); return }
                session.onCommit(false); return
            }
            if (event.keyCode == 51 || event.keyCode == 117), session.deleteSelectedMark() { return }
            // Arrow key pixel-nudge for selection or selected mark (Shift = 10pt, Option = resize selection)
            if (123...126).contains(event.keyCode), !f.contains(.command), !f.contains(.control) {
                let step: CGFloat = f.contains(.shift) ? 10 : 1
                let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
                let dy: CGFloat = event.keyCode == 126 ? -step : event.keyCode == 125 ? step : 0
                if session.nudge(dx: dx, dy: dy, resize: f.contains(.option)) { return }
            }
            if f.contains(.command) {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "c": session.onCommit(false); return
                case "s": session.onCommit(true); return
                case "d": if session.duplicateSelectedMark() { return }
                case "z": if f.contains(.shift) { session.redo() } else { session.undo() }; return
                default: break
                }
            } else if !f.contains(.control), !f.contains(.option), !session.editing {
                if event.keyCode == 49 {
                    ov?.hideRecordBar()
                    session.activate(session.mode == .window ? .region : .window)
                    return
                }
                let modes = session.orderedModes
                if let k = event.charactersIgnoringModifiers, let num = Int(k),
                   (1...modes.count).contains(num) {
                    ov?.hideRecordBar()
                    session.activate(modes[num - 1])
                    return
                }
            } else if !f.contains(.control), !f.contains(.option), session.editing,
                      let k = event.charactersIgnoringModifiers?.lowercased() {
                if let t = MarkTool(rawValue: k) { session.use(t); return }
                if k == "[" { if session.stepActiveSize(delta: -1) { return } }
                if k == "]" { if session.stepActiveSize(delta: 1) { return } }
                if k == "v" { session.tool = nil; session.selectedMarkIndex = nil; session.onChange(); return }
                if k == "i" { session.onPin(); return }
                if k == "x" { session.onRecognize(); return }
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
    let recordBar = RecordOptionsBar()
    let tooltipView = HUDTooltipView()
    private let backdropLayer = CALayer()
    private let assetLayer = CALayer()
    private let scrimView: OverlayScrimView
    private let marksCanvasView: MarksCanvasView
    private let selectionChromeView: SelectionChromeView
    private let guidesView: CrosshairGuidesView
    private let dimPill = OverlayPillView(mono: true, fontSize: 11, alpha: 0.88, cornerRadius: 7)
    private let hintPill = OverlayPillView(mono: false, fontSize: 11.5, alpha: 0.78, cornerRadius: 12)
    private var lastCursor: NSCursor?
    private var cursorHidden = false
    private var displayLink: CADisplayLink?
    private var lastDisplayLinkPoint: CGPoint?
    private var gripStart: CGPoint = .zero
    private var textEntry: (editor: InlineTextEditor, point: CGPoint, idx: Int?)?
    private var tracking: NSTrackingArea?
    private weak var hoveredTipTarget: NSView?
    private weak var hoveredToolbarButton: HoverButton?
    private var tipTimer: Timer?
    private var tipHideTimer: Timer?
    private var screen: ScreenFrame { session.screens[screenIndex] }

    var isEnteringText: Bool { textEntry != nil }
    var isComposingIME: Bool { textEntry?.editor.hasMarkedText() == true }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(session: CaptureSession, screenIndex: Int, safeRect: CGRect) {
        self.session = session; self.screenIndex = screenIndex; self.safeRect = safeRect
        shelf = ToolShelf(session: session); markup = MarkupShelf(session: session); optionsBar = MarkupOptionsBar(session: session)
        let size = session.screens[screenIndex].rect.size
        let fullRect = CGRect(origin: .zero, size: size)
        scrimView = OverlayScrimView(frame: fullRect)
        marksCanvasView = MarksCanvasView(session: session, screenIndex: screenIndex)
        selectionChromeView = SelectionChromeView(frame: fullRect)
        guidesView = CrosshairGuidesView(frame: fullRect, scale: session.screens[screenIndex].scale)
        super.init(frame: fullRect)
        wantsLayer = true

        // Direct GPU-backed CGImage layer (zero NSImage wrapper overhead)
        backdropLayer.frame = bounds
        backdropLayer.contents = session.screens[screenIndex].image
        backdropLayer.contentsGravity = .resize
        layer?.addSublayer(backdropLayer)

        assetLayer.isHidden = true
        assetLayer.contentsGravity = .resize
        layer?.addSublayer(assetLayer)

        marksCanvasView.isHidden = true
        marksCanvasView.editingTextIndexProvider = { [weak self] in self?.textEntry?.idx }
        dimPill.isHidden = true
        hintPill.isHidden = true
        addSubview(scrimView)
        addSubview(marksCanvasView)
        addSubview(selectionChromeView)
        addSubview(guidesView)
        addSubview(dimPill)
        addSubview(shelf); addSubview(markup); addSubview(optionsBar); recordBar.isHidden = true; addSubview(recordBar)
        addSubview(hintPill)
        tooltipView.isHidden = true; addSubview(tooltipView)

        optionsBar.onStyleChange = { [weak self] in self?.syncLiveTextStyle() }
        optionsBar.onDeleteSelected = { [weak self] in guard let self else { return }; _ = self.session.deleteSelectedMark(); self.window?.makeFirstResponder(self) }
        markup.configureGrip { [weak self] loc, start in
            guard let self else { return }
            let p = self.convert(loc, from: nil)
            if start { self.gripStart = CGPoint(x: p.x - self.markup.frame.minX, y: p.y - self.markup.frame.minY) }
            else {
                self.session.shelfOrigin = CGPoint(x: p.x - self.gripStart.x + self.screen.rect.minX, y: p.y - self.gripStart.y + self.screen.rect.minY)
                self.session.onChange()
            }
        }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        displayLink?.invalidate()
    }

    func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = self.displayLink(target: self, selector: #selector(onDisplayLink(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        lastDisplayLinkPoint = nil
        setSystemCursorHidden(false)
    }

    private func setSystemCursorHidden(_ hidden: Bool) {
        guard hidden != cursorHidden else { return }
        cursorHidden = hidden
        if hidden { NSCursor.hide() } else { NSCursor.unhide() }
    }

    @objc private func onDisplayLink(_ link: CADisplayLink) {
        guard let window, window.isVisible, screenIndex == session.toolbarScreen else { return }
        let mouse = NSEvent.mouseLocation
        let winPt = window.convertPoint(fromScreen: mouse)
        let loc = convert(winPt, from: nil)
        guard loc != lastDisplayLinkPoint else { return }
        lastDisplayLinkPoint = loc
        updateCursor(at: loc)
        handlePointerMove(at: loc)
    }

    func refresh() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let asset = session.asset {
            assetLayer.contents = asset.image
            assetLayer.frame = asset.rect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            assetLayer.isHidden = false
        } else { assetLayer.isHidden = true }
        CATransaction.commit()

        let active = screenIndex == session.toolbarScreen
        shelf.isHidden = !active || session.gesture != nil || session.editing
        let keepTools: Bool
        switch session.gesture { case .draw, .moveMark, .resizeMark, nil: keepTools = true; default: keepTools = false }
        markup.isHidden = !active || !session.editing || !keepTools

        if !markup.isHidden, let sel = session.validSelection {
            let sz = CGSize(width: min(MarkupShelf.naturalWidth, safeRect.width - 24), height: MarkupShelf.height)
            var bar = toolbarFrame(selection: sel, visible: safeRect, size: sz)
            if let o = session.shelfOrigin {
                bar.origin = clamp(o, to: CGRect(x: safeRect.minX + 12, y: safeRect.minY + 12,
                                                 width: max(0, safeRect.width - sz.width - 24), height: max(0, safeRect.height - sz.height - 24)))
            }
            let nextFrame = bar.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            if markup.frame != nextFrame { markup.frame = nextFrame; markup.layoutSubtreeIfNeeded() }
            markup.refresh()
        }
        if !markup.isHidden, let opt = session.optionsTool, opt.hasWidth || opt.hasColor {
            let w = optionsBar.preferredWidth(for: opt), h = MarkupOptionsBar.totalHeight
            let vis = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            let ax = markup.frame.minX + (markup.activeToolMidX() ?? 60)
            let minX = max(vis.minX + 12, markup.frame.minX), maxX = min(vis.maxX - w - 12, markup.frame.maxX - w)
            let sx = maxX >= minX ? min(max(minX, ax - w / 2), maxX) : max(vis.minX + 12, min(ax - w / 2, vis.maxX - w - 12))
            let below = markup.frame.maxY + 4 + h <= vis.maxY - 8
            optionsBar.isHidden = false; optionsBar.pointsUp = below
            optionsBar.frame = CGRect(x: sx, y: below ? markup.frame.maxY + 4 : markup.frame.minY - h - 4, width: w, height: h)
            optionsBar.caretX = ax - sx; optionsBar.refresh()
        } else { optionsBar.isHidden = true }

        if active && !shelf.isHidden {
            let sz = ToolShelf.size(for: session)
            let r = (session.validSelection != nil && session.mode != .window && session.mode != .display)
                ? toolbarFrame(selection: session.validSelection!, visible: safeRect, size: sz)
                : CGRect(x: safeRect.midX - sz.width / 2, y: safeRect.maxY - sz.height - 80, width: sz.width, height: sz.height)
            shelf.frame = r.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
            shelf.refresh()
        }
        if session.validSelection == nil { recordBar.isHidden = true }
        updateOverlayChrome()
        updateGuides(at: CGPoint(x: session.hoverPoint.x - screen.rect.minX, y: session.hoverPoint.y - screen.rect.minY))
    }

    private func updateOverlayChrome() {
        let output = session.outputRect ?? (session.mode == .window ? nil : session.selection)
        let local = output?.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let clipped = local.map { $0.intersection(bounds) }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }

        scrimView.update(cutout: clipped)

        let showKnobs = (session.editing || (session.mode != .window && session.mode != .display))
            && session.validSelection != nil && session.gesture == nil
        let windowStyle = !session.editing && session.mode == .window
        selectionChromeView.update(selection: (local != nil && local!.intersects(bounds)) ? local : nil,
                                   showKnobs: showKnobs, rounded: windowStyle)

        let hasMarks = session.editing && output != nil && (!session.marks.isEmpty || session.draft != nil)
        if hasMarks, let clipped {
            let padded = clipped.insetBy(dx: -6, dy: -6).intersection(bounds)
            if marksCanvasView.frame != padded { marksCanvasView.frame = padded }
            marksCanvasView.isHidden = false
            marksCanvasView.needsDisplay = true
        } else {
            marksCanvasView.isHidden = true
        }

        if screenIndex == session.toolbarScreen {
            if let local, let output, session.editing || (session.mode != .display && session.mode != .window) {
                let sc = session.sources.filter { $0.rect.intersects(output) }.map(\.scale).max() ?? 1
                let px = CGRect(x: output.minX * sc, y: output.minY * sc, width: output.width * sc, height: output.height * sc).integral
                let vis = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
                let txt = "\(Int(px.width)) × \(Int(px.height))"
                let pillSz = dimPill.measure(text: txt)
                var origin = CGPoint(x: max(vis.minX + 12, min(local.minX, vis.maxX - pillSz.width - 12)),
                                     y: local.minY - 32 >= vis.minY + 10 ? local.minY - 32 : max(vis.minY + 10, local.minY + 10))
                let obstacles = [shelf, markup, optionsBar, recordBar].filter { !$0.isHidden }.map(\.frame)
                for bar in obstacles where CGRect(origin: origin, size: pillSz).intersects(bar.insetBy(dx: -6, dy: -6)) {
                    let below = bar.maxY + 8
                    let above = bar.minY - pillSz.height - 8
                    origin.y = above >= vis.minY + 8 ? above : min(vis.maxY - pillSz.height - 8, below)
                }
                dimPill.update(text: txt, origin: origin)
            } else {
                dimPill.isHidden = true
            }

            if session.gesture == nil && (output == nil || session.hintOverride != nil || (session.mode == .record && session.validSelection == nil)) {
                let bar = session.editing ? markup.frame : shelf.frame
                let anchor = (session.editing && !optionsBar.isHidden) ? bar.union(optionsBar.frame) : bar
                let txt = session.hintOverride ?? (session.mode.hint + t("  ·  Esc 取消", "  ·  Esc to cancel"))
                let sz = hintPill.measure(text: txt)
                let origin = CGPoint(x: max(8, min(bar.midX - sz.width / 2, bounds.width - sz.width - 8)),
                                     y: anchor.minY > 36 ? anchor.minY - 32 : anchor.maxY + 8)
                hintPill.update(text: txt, origin: origin)
            } else {
                hintPill.isHidden = true
            }
        } else {
            dimPill.isHidden = true
            hintPill.isHidden = true
        }
    }

    var isShowingCrosshairGuides: Bool { !guidesView.isHidden }

    func shouldShowCrosshairGuides(at loc: CGPoint) -> Bool {
        guard screenIndex == session.toolbarScreen, bounds.contains(loc) else { return false }
        if (!markup.isHidden && markup.frame.contains(loc)) || (!optionsBar.isHidden && optionsBar.frame.contains(loc)) ||
           (!recordBar.isHidden && recordBar.frame.contains(loc)) || (!shelf.isHidden && shelf.frame.contains(loc)) {
            return false
        }
        if case .select = session.gesture { return true }
        return session.gesture == nil && session.validSelection == nil && session.mode != .window && session.mode != .display
    }

    private func updateGuides(at loc: CGPoint?) {
        guard let loc, shouldShowCrosshairGuides(at: loc) else {
            guidesView.update(point: nil)
            return
        }
        guidesView.update(point: loc)
    }

    func showRecordBar(anchoredTo anchor: NSView, onStart: @escaping (MovieOptions) -> Void) {
        if !recordBar.isHidden { recordBar.isHidden = true; return }
        recordBar.reloadSaved()
        recordBar.onStart = { [weak self] opts in
            self?.recordBar.isHidden = true
            onStart(opts)
        }
        let anchorFrame = anchor.convert(anchor.bounds, to: self)
        let barFrame = session.editing ? markup.frame : shelf.frame
        let localSel = session.outputRect?.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let vis = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let placed = RecordOptionsBar.placement(anchorFrame: anchorFrame, barFrame: barFrame, selection: localSel, visible: vis)
        recordBar.pointsUp = placed.pointsUp
        recordBar.caretX = placed.caretX
        recordBar.frame = placed.frame
        recordBar.isHidden = false
        recordBar.needsDisplay = true
    }

    func hideRecordBar() { recordBar.isHidden = true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }

    func syncInitialCursor() {
        let loc = CGPoint(x: session.hoverPoint.x - screen.rect.minX, y: session.hoverPoint.y - screen.rect.minY)
        lastCursor = nil
        updateCursor(at: loc)
    }

    override func mouseEntered(with event: NSEvent) { lastCursor = nil; updateCursor(event) }
    private func updateCursor(_ event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    private func updateCursor(at loc: CGPoint) {
        let next = cursor(at: loc)
        let wantHidden = (next === Self.blankCursor)
        setSystemCursorHidden(wantHidden)
        if wantHidden {
            // Re-assert blank cursor on moves so foreground apps cannot flash their cursor over our overlay
            lastCursor = next
            next.set()
        } else if lastCursor !== next {
            lastCursor = next
            next.set()
        }
    }

    private static let blankCursor: NSCursor = {
        let img = NSImage(size: CGSize(width: 16, height: 16))
        return NSCursor(image: img, hotSpot: .zero)
    }()

    func isOverToolbar(desktopPoint p: CGPoint) -> Bool {
        let loc = CGPoint(x: p.x - screen.rect.minX, y: p.y - screen.rect.minY)
        return isOverToolbar(localPoint: loc)
    }

    private func isOverToolbar(localPoint loc: CGPoint) -> Bool {
        (!markup.isHidden && markup.frame.contains(loc)) || (!optionsBar.isHidden && optionsBar.frame.contains(loc)) ||
        (!recordBar.isHidden && recordBar.frame.contains(loc)) || (!shelf.isHidden && shelf.frame.contains(loc))
    }

    func cursor(at loc: CGPoint) -> NSCursor {
        if case let .resize(_, _, handle) = session.gesture { return handle.resizeCursor }
        if isOverToolbar(localPoint: loc) { return .arrow }
        if shouldShowCrosshairGuides(at: loc) { return Self.blankCursor }
        if !session.editing && (session.mode == .window || session.mode == .display) { return .pointingHand }
        if let sel = session.validSelection {
            let p = desktopPoint(loc)
            if let i = session.selectedMarkIndex, session.marks.indices.contains(i),
               session.marks[i].hitHandle(p) != nil { return .crosshair }
            if let handle = BoxHandle.hit(p, in: sel) { return handle.resizeCursor }
            if sel.contains(p) {
                if session.tool?.isFreehand != true, session.marks.contains(where: { $0.hitTest(p) }) { return .openHand }
                if session.tool == .text { return .iBeam }
                if session.tool == nil { return .openHand }
            }
        }
        return .crosshair
    }

    override func mouseMoved(with e: NSEvent) {
        updateCursor(e)
        handlePointerMove(at: convert(e.locationInWindow, from: nil))
    }

    func handlePointerMove(at loc: CGPoint) {
        syncToolbarHover(at: loc)
        updateTooltip(at: loc)
        if !isOverToolbar(localPoint: loc) { session.hover(at: desktopPoint(loc)) }
        updateGuides(at: loc)
    }
    override func mouseExited(with e: NSEvent) {
        hoveredToolbarButton?.setHover(false)
        hoveredToolbarButton = nil
        hideTooltip()
        updateGuides(at: nil)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        hideTooltip()
        let loc = convert(e.locationInWindow, from: nil)
        if !optionsBar.isHidden && optionsBar.frame.contains(loc) { return }
        if !recordBar.isHidden && recordBar.frame.contains(loc) { return }
        if !recordBar.isHidden { recordBar.isHidden = true }
        finishText(commit: true); window?.makeFirstResponder(self); session.begin(at: pt(e), clicks: e.clickCount)
        if case .resize = session.gesture { updateCursor(e) }
    }

    private func syncToolbarHover(at loc: CGPoint) {
        let hit = toolbarHitButton(at: loc)
        if hit !== hoveredToolbarButton {
            hoveredToolbarButton?.setHover(false)
            hit?.setHover(true)
            hoveredToolbarButton = hit
        }
    }

    private func toolbarHitButton(at loc: CGPoint) -> HoverButton? {
        for bar in [recordBar as NSView, optionsBar as NSView, markup as NSView, shelf as NSView] where !bar.isHidden && bar.frame.contains(loc) {
            let p = convert(loc, to: bar)
            if let hit = deepestHoverButton(in: bar, at: p) { return hit }
        }
        return nil
    }

    private func deepestHoverButton(in view: NSView, at p: CGPoint) -> HoverButton? {
        for sub in view.subviews.reversed() where !sub.isHidden && sub.frame.contains(p) {
            let local = sub.convert(p, from: view)
            if let deeper = deepestHoverButton(in: sub, at: local) { return deeper }
            if let btn = sub as? HoverButton { return btn }
        }
        return nil
    }

    private func updateTooltip(at loc: CGPoint) {
        let target = tooltipTarget(at: loc)
        if target === hoveredTipTarget {
            if let target, !tooltipView.isHidden, let tip = target.toolTip, !tip.isEmpty, tooltipView.text != tip {
                showTooltip(for: target, text: tip)
            }
            return
        }
        hoveredTipTarget = target
        tipTimer?.invalidate(); tipTimer = nil
        if let target, let tip = target.toolTip, !tip.isEmpty {
            tipHideTimer?.invalidate(); tipHideTimer = nil
            if !tooltipView.isHidden {
                showTooltip(for: target, text: tip)
            } else {
                tipTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self, weak target] _ in
                    Task { @MainActor in
                        guard let self, let target, self.hoveredTipTarget === target,
                              let currentTip = target.toolTip, !currentTip.isEmpty else { return }
                        self.showTooltip(for: target, text: currentTip)
                    }
                }
            }
            return
        }
        // Grace period when crossing 2-3pt gaps between adjacent buttons inside a toolbar
        if !tooltipView.isHidden && isOverToolbar(localPoint: loc) {
            if tipHideTimer == nil {
                tipHideTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.hoveredTipTarget == nil else { return }
                        self.tipHideTimer = nil
                        self.tooltipView.isHidden = true
                    }
                }
            }
        } else {
            tipHideTimer?.invalidate(); tipHideTimer = nil
            tooltipView.isHidden = true
        }
    }

    private func tooltipTarget(at loc: CGPoint) -> NSView? {
        for bar in [recordBar as NSView, optionsBar as NSView, markup as NSView, shelf as NSView] where !bar.isHidden && bar.frame.contains(loc) {
            let p = convert(loc, to: bar)
            if let hit = deepestTooltipView(in: bar, at: p) { return hit }
        }
        return nil
    }

    private func deepestTooltipView(in view: NSView, at p: CGPoint) -> NSView? {
        for sub in view.subviews.reversed() where !sub.isHidden && sub.frame.contains(p) {
            let local = sub.convert(p, from: view)
            if let deeper = deepestTooltipView(in: sub, at: local) { return deeper }
            if let tip = sub.toolTip, !tip.isEmpty { return sub }
        }
        return nil
    }

    private func showTooltip(for target: NSView, text: String) {
        let size = tooltipView.configure(text: text)
        let targetFrame = target.convert(target.bounds, to: self)
        let barFrame = [recordBar as NSView, optionsBar as NSView, markup as NSView, shelf as NSView]
            .first(where: { !$0.isHidden && target.isDescendant(of: $0) })?.frame ?? targetFrame
        let vis = safeRect.offsetBy(dx: -screen.rect.minX, dy: -screen.rect.minY)
        let x = max(vis.minX + 8, min(targetFrame.midX - size.width / 2, vis.maxX - size.width - 8))
        let blockedBelow = (target.isDescendant(of: shelf) && !recordBar.isHidden && recordBar.pointsUp)
            || (target.isDescendant(of: markup) && !optionsBar.isHidden && optionsBar.pointsUp)
        let belowY = barFrame.maxY + 6
        let aboveY = barFrame.minY - size.height - 6
        let y = (!blockedBelow && belowY + size.height <= vis.maxY - 6) ? belowY : aboveY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tooltipView.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        tooltipView.isHidden = false
        CATransaction.commit()
        tooltipView.needsDisplay = true
    }

    func hideTooltip() {
        tipTimer?.invalidate(); tipTimer = nil
        tipHideTimer?.invalidate(); tipHideTimer = nil
        hoveredTipTarget = nil
        tooltipView.isHidden = true
    }
    override func mouseDragged(with e: NSEvent) {
        let space = (window as? CaptureWindow)?.isSpaceHeld == true
        session.drag(to: pt(e), shift: e.modifierFlags.contains(.shift), space: space)
        if case .resize = session.gesture { updateCursor(e) }
        updateGuides(at: convert(e.locationInWindow, from: nil))
    }
    override func mouseUp(with e: NSEvent) { session.end(at: pt(e), shift: e.modifierFlags.contains(.shift)); updateCursor(e) }
    override func rightMouseDown(with e: NSEvent) {
        let p = pt(e)
        if session.editing, let i = session.marks.indices.reversed().first(where: { session.marks[$0].hitTest(p) }) {
            session.selectedMarkIndex = i; _ = session.deleteSelectedMark(); return
        }
        session.onCancel()
    }

    func enterText(at p: CGPoint, editing idx: Int? = nil) {
        finishText(commit: true)
        let ex = idx.flatMap { session.marks.indices.contains($0) ? session.marks[$0] : nil }
        let color = ex?.color ?? session.ink[.text] ?? MarkTool.text.defaultColor
        let fs = ex?.resolvedTextPointSize ?? session.textPointSize
        let ed = InlineTextEditor(color: color, fontSize: fs, style: ex?.textStyle ?? session.textStyle)
        ed.delegate = self
        if let ex { ed.string = ex.label; ed.applyStyle(color: color, fontSize: fs, style: ex.textStyle) }
        let x = min(max(8, p.x - screen.rect.minX - 10), bounds.width - 36)
        let y = min(max(8, p.y - screen.rect.minY - 7), bounds.height - ceil(fs * 1.38) - 20)
        ed.frame = CGRect(x: x, y: y, width: 28, height: ceil(fs * 1.38) + 14)
        textEntry = (ed, CGPoint(x: x + 10 + screen.rect.minX, y: y + 7 + screen.rect.minY), idx)
        addSubview(ed); resizeTextEditor(ed); window?.makeFirstResponder(ed); refresh()
    }

    private func syncLiveTextStyle() {
        guard let e = textEntry else { return }
        e.editor.applyStyle(color: session.ink[.text] ?? MarkTool.text.defaultColor,
                            fontSize: session.textPointSize, style: session.textStyle)
        resizeTextEditor(e.editor); window?.makeFirstResponder(e.editor)
    }

    func textDidChange(_ n: Notification) { guard let e = textEntry else { return }; e.editor.needsDisplay = true; resizeTextEditor(e.editor) }

    private func resizeTextEditor(_ ed: InlineTextEditor) {
        let font = ed.font ?? NSFont.systemFont(ofSize: 19, weight: .semibold)
        let maxW = max(140, (session.validSelection.map { $0.maxX - screen.rect.minX - 6 } ?? (bounds.width - 12)) - ed.frame.minX)
        let w: CGFloat = ed.string.isEmpty ? 28 : min(maxW, max(28, (ed.string.components(separatedBy: "\n").map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }.max() ?? 0) + 24))
        ed.textContainer?.containerSize = CGSize(width: max(8, w - 20), height: 1200)
        ed.layoutManager?.ensureLayout(for: ed.textContainer!)
        let h = max(ceil(font.ascender - font.descender + font.leading), ceil(ed.layoutManager?.usedRect(for: ed.textContainer!).height ?? font.pointSize * 1.35)) + 14
        ed.frame.size = CGSize(width: w, height: h)
    }

    func finishText(commit: Bool) {
        guard let e = textEntry else { return }
        textEntry = nil; let val = e.editor.string; e.editor.removeFromSuperview()
        if commit { session.addText(val, at: e.point, replacing: e.idx) }
        window?.makeFirstResponder(self); updateOverlayChrome()
    }

    private func pt(_ e: NSEvent) -> CGPoint {
        desktopPoint(convert(e.locationInWindow, from: nil))
    }

    private func desktopPoint(_ p: CGPoint) -> CGPoint {
        return CGPoint(x: p.x + screen.rect.minX, y: p.y + screen.rect.minY)
    }
}

private extension BoxHandle {
    var resizeCursor: NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch self {
            case .nw: position = .topLeft
            case .n: position = .top
            case .ne: position = .topRight
            case .e: position = .right
            case .se: position = .bottomRight
            case .s: position = .bottom
            case .sw: position = .bottomLeft
            case .w: position = .left
            }
            return .frameResize(position: position, directions: .all)
        }
        switch self {
        case .n, .s: return .resizeUpDown
        case .e, .w: return .resizeLeftRight
        case .nw, .se: return Self.downwardDiagonalCursor
        case .ne, .sw: return Self.upwardDiagonalCursor
        }
    }

    private static let downwardDiagonalCursor = diagonalCursor(angle: -45)
    private static let upwardDiagonalCursor = diagonalCursor(angle: 45)

    private static func diagonalCursor(angle: CGFloat) -> NSCursor {
        let center = CGPoint(x: 10, y: 10)
        let image = NSImage(size: CGSize(width: 20, height: 20), flipped: false) { _ in
            let transform = AffineTransform(translationByX: center.x, byY: center.y)
            var rotation = AffineTransform(rotationByDegrees: angle)
            rotation.append(transform)

            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: -8, y: 0))
            arrow.line(to: CGPoint(x: 8, y: 0))
            for end in [CGFloat(-8), 8] {
                arrow.move(to: CGPoint(x: end / 2, y: -4))
                arrow.line(to: CGPoint(x: end, y: 0))
                arrow.line(to: CGPoint(x: end / 2, y: 4))
            }
            arrow.transform(using: rotation)
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            NSColor.white.setStroke()
            arrow.lineWidth = 4
            arrow.stroke()
            NSColor.black.setStroke()
            arrow.lineWidth = 2
            arrow.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: center)
    }
}

private final class CrosshairGuidesView: NSView {
    private let hLine = CALayer()
    private let vLine = CALayer()
    private let crosshairLayer = CALayer()
    private let pixelScale: CGFloat
    private var lastSnapped: CGPoint?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(frame: NSRect, scale: CGFloat) {
        pixelScale = max(1, scale.rounded())
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true

        let thickness = 1 / pixelScale
        hLine.contentsScale = pixelScale
        hLine.anchorPoint = CGPoint(x: 0, y: 0.5)
        hLine.bounds = CGRect(x: 0, y: 0, width: frame.width, height: thickness)
        hLine.position = CGPoint(x: 0, y: -10)
        hLine.contents = Self.makeDashedLine(length: Int(ceil(frame.width * pixelScale)), horizontal: true, scale: pixelScale)
        layer?.addSublayer(hLine)

        vLine.contentsScale = pixelScale
        vLine.anchorPoint = CGPoint(x: 0.5, y: 0)
        vLine.bounds = CGRect(x: 0, y: 0, width: thickness, height: frame.height)
        vLine.position = CGPoint(x: -10, y: 0)
        vLine.contents = Self.makeDashedLine(length: Int(ceil(frame.height * pixelScale)), horizontal: false, scale: pixelScale)
        layer?.addSublayer(vLine)

        // Synchronized crisp custom '+' crosshair rendered in the same CALayer transaction
        // so the crosshair and dashed guides never detach from each other.
        let crossSize: CGFloat = 23
        crosshairLayer.contentsScale = pixelScale
        crosshairLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        crosshairLayer.bounds = CGRect(x: 0, y: 0, width: crossSize, height: crossSize)
        crosshairLayer.position = CGPoint(x: -20, y: -20)
        crosshairLayer.contents = Self.makeCrosshair(size: crossSize, scale: pixelScale)
        layer?.addSublayer(crosshairLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func makeCrosshair(size: CGFloat, scale: CGFloat) -> CGImage? {
        let px = Int((size * scale).rounded())
        guard px > 0,
              let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let mid = size / 2
        let arm: CGFloat = 9
        // Subtle dark halo for legibility on pure-white areas
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45))
        ctx.setLineWidth(2.2)
        ctx.move(to: CGPoint(x: mid - arm, y: mid)); ctx.addLine(to: CGPoint(x: mid + arm, y: mid))
        ctx.move(to: CGPoint(x: mid, y: mid - arm)); ctx.addLine(to: CGPoint(x: mid, y: mid + arm))
        ctx.strokePath()
        // Razor-sharp 1pt white core
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96))
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: mid - arm, y: mid)); ctx.addLine(to: CGPoint(x: mid + arm, y: mid))
        ctx.move(to: CGPoint(x: mid, y: mid - arm)); ctx.addLine(to: CGPoint(x: mid, y: mid + arm))
        ctx.strokePath()
        return ctx.makeImage()
    }

    private static func makeDashedLine(length: Int, horizontal: Bool, scale: CGFloat) -> CGImage? {
        guard length > 0 else { return nil }
        let w = horizontal ? length : 1
        let h = horizontal ? 1 : length
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        memset(ptr, 0, h * ctx.bytesPerRow)
        let dashPx = max(2, Int((2.0 * scale).rounded()))
        let gapPx = max(3, Int((3.0 * scale).rounded()))
        let period = dashPx + gapPx
        let alpha: UInt8 = 165
        let rgb: UInt8 = alpha
        for i in 0..<length {
            let on = (i % period) < dashPx
            let offset = horizontal ? (i * 4) : (i * ctx.bytesPerRow)
            if on {
                ptr[offset] = rgb
                ptr[offset + 1] = rgb
                ptr[offset + 2] = rgb
                ptr[offset + 3] = alpha
            }
        }
        return ctx.makeImage()
    }

    func update(point: CGPoint?) {
        guard let point else {
            if !isHidden {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                isHidden = true
                CATransaction.commit()
                lastSnapped = nil
            }
            return
        }
        let snapped = CGPoint(
            x: (floor(point.x * pixelScale) + 0.5) / pixelScale,
            y: (floor(point.y * pixelScale) + 0.5) / pixelScale
        )
        if !isHidden && snapped == lastSnapped { return }
        lastSnapped = snapped
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = false
        hLine.position = CGPoint(x: 0, y: snapped.y)
        vLine.position = CGPoint(x: snapped.x, y: 0)
        crosshairLayer.position = snapped
        CATransaction.commit()
    }
}

/// Pure-GPU 4-rectangle dimmed scrim with zero CPU rasterization on 4K/144Hz displays.
private final class OverlayScrimView: NSView {
    private let top = CALayer(), bottom = CALayer(), left = CALayer(), right = CALayer()
    private var lastCutout: CGRect?
    private var initialized = false

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let color = CGColor(srgbRed: 0.025, green: 0.04, blue: 0.08, alpha: 0.50)
        for l in [top, bottom, left, right] {
            l.backgroundColor = color
            layer?.addSublayer(l)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(cutout: CGRect?) {
        if initialized && cutout == lastCutout { return }
        initialized = true
        lastCutout = cutout
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let c = cutout, !c.isNull, !c.isEmpty else {
            top.isHidden = false; top.frame = bounds
            bottom.isHidden = true; left.isHidden = true; right.isHidden = true
            return
        }
        let w = bounds.width, h = bounds.height
        let topH = max(0, c.minY)
        let botH = max(0, h - c.maxY)
        let leftW = max(0, c.minX)
        let rightW = max(0, w - c.maxX)

        top.isHidden = topH <= 0
        if !top.isHidden { top.frame = CGRect(x: 0, y: 0, width: w, height: topH) }
        bottom.isHidden = botH <= 0
        if !bottom.isHidden { bottom.frame = CGRect(x: 0, y: c.maxY, width: w, height: botH) }
        left.isHidden = leftW <= 0
        if !left.isHidden { left.frame = CGRect(x: 0, y: c.minY, width: leftW, height: c.height) }
        right.isHidden = rightW <= 0
        if !right.isHidden { right.frame = CGRect(x: c.maxX, y: c.minY, width: rightW, height: c.height) }
    }
}

/// Pure-GPU selection border and 8 resize knobs.
private final class SelectionChromeView: NSView {
    private let outerBorder = CALayer()
    private let innerBorder = CALayer()
    private let knobLayers: [CALayer]

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        let knobRadius: CGFloat = 4.75
        let knobSize = knobRadius * 2
        let knobShadow = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: knobSize, height: knobSize), transform: nil)
        knobLayers = BoxHandle.allCases.map { _ in
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: knobSize, height: knobSize)
            l.cornerRadius = knobRadius
            l.backgroundColor = NSColor.white.cgColor
            l.borderWidth = 1.5
            l.shadowColor = NSColor.black.cgColor
            l.shadowOpacity = 0.32
            l.shadowRadius = 2.5
            l.shadowOffset = CGSize(width: 0, height: 1)
            l.shadowPath = knobShadow
            l.isHidden = true
            return l
        }
        super.init(frame: frame)
        wantsLayer = true
        outerBorder.borderColor = NSColor.black.withAlphaComponent(0.32).cgColor
        outerBorder.borderWidth = 2.6
        outerBorder.isHidden = true
        innerBorder.borderWidth = 1.5
        innerBorder.isHidden = true
        layer?.addSublayer(outerBorder)
        layer?.addSublayer(innerBorder)
        for l in knobLayers { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(selection local: CGRect?, showKnobs: Bool, rounded: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let local else {
            outerBorder.isHidden = true
            innerBorder.isHidden = true
            for l in knobLayers { l.isHidden = true }
            return
        }
        let accent = frameBlue.cgColor
        let box = local.insetBy(dx: -0.6, dy: -0.6)
        let r: CGFloat = rounded ? 12 : 0
        outerBorder.isHidden = false
        outerBorder.frame = box
        outerBorder.cornerRadius = r > 0 ? r + 0.6 : 0
        outerBorder.cornerCurve = .continuous
        innerBorder.isHidden = false
        innerBorder.frame = local
        innerBorder.cornerRadius = r
        innerBorder.cornerCurve = .continuous
        innerBorder.borderColor = accent
        for (h, l) in zip(BoxHandle.allCases, knobLayers) {
            l.isHidden = !showKnobs
            if showKnobs {
                l.borderColor = accent
                l.position = h.point(in: local)
            }
        }
    }
}

/// Scoped markup canvas sized only to the active selection (hidden when there are no marks).
private final class MarksCanvasView: NSView {
    let session: CaptureSession
    let screenIndex: Int
    var editingTextIndexProvider: () -> Int? = { nil }
    private var screen: ScreenFrame { session.screens[screenIndex] }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(session: CaptureSession, screenIndex: Int) {
        self.session = session; self.screenIndex = screenIndex
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              session.editing, let output = session.outputRect else { return }
        let hidden = editingTextIndexProvider()
        let visible = session.marks.enumerated().compactMap { $0.offset == hidden ? nil : $0.element }
        ctx.saveGState()
        ctx.translateBy(x: -frame.minX - screen.rect.minX, y: -frame.minY - screen.rect.minY)
        ctx.saveGState()
        ctx.clip(to: output)
        drawMarks(visible + (session.draft.map { [$0] } ?? []), in: ctx, sources: session.sources)
        ctx.restoreGState()
        if let i = session.selectedMarkIndex, i != hidden, session.marks.indices.contains(i) {
            let m = session.marks[i]
            ctx.saveGState(); ctx.setStrokeColor(frameBlue.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1.1); ctx.setLineDash(phase: 0, lengths: [4, 3]); ctx.stroke(m.boundingBox); ctx.restoreGState()
            for (_, pos) in m.handles {
                let r: CGFloat = 4.5
                let c = NSBezierPath(ovalIn: CGRect(x: pos.x - r, y: pos.y - r, width: r * 2, height: r * 2))
                ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.32).cgColor)
                NSColor.white.setFill(); c.fill(); ctx.restoreGState()
                frameBlue.setStroke(); c.lineWidth = 1.5; c.stroke()
            }
        }
        ctx.restoreGState()
    }
}

/// Lightweight cached pill badge for dimension readout and mode hint.
private final class OverlayPillView: NSView {
    private let mono: Bool, fontSize: CGFloat, bgAlpha: CGFloat, radius: CGFloat
    private var text = ""
    private var cachedSize: CGSize = .zero

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(mono: Bool, fontSize: CGFloat, alpha: CGFloat, cornerRadius: CGFloat) {
        self.mono = mono; self.fontSize = fontSize; self.bgAlpha = alpha; self.radius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private var attrs: [NSAttributedString.Key: Any] {
        [.foregroundColor: NSColor.white.withAlphaComponent(0.95),
         .font: mono ? NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
                     : NSFont.systemFont(ofSize: fontSize, weight: .medium)]
    }

    func measure(text: String) -> CGSize {
        if text == self.text && cachedSize.width > 0 { return cachedSize }
        let pad: CGFloat = mono ? 9 : 11
        let sz = (text as NSString).size(withAttributes: attrs)
        return CGSize(width: ceil(sz.width + pad * 2), height: 24)
    }

    func update(text: String, origin: CGPoint) {
        let changed = text != self.text
        if changed {
            cachedSize = measure(text: text)
            self.text = text
        }
        let nextFrame = CGRect(origin: origin, size: cachedSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != nextFrame { frame = nextFrame }
        isHidden = false
        CATransaction.commit()
        if changed { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), radius)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: bgAlpha).setFill(); pill.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke(); pill.lineWidth = 1; pill.stroke()
        let a = attrs
        let sz = (text as NSString).size(withAttributes: a)
        let pad: CGFloat = mono ? 9 : 11
        (text as NSString).draw(at: CGPoint(x: pad, y: (bounds.height - sz.height) / 2), withAttributes: a)
    }
}

final class InlineTextEditor: NSTextView {
    private let outlineLayer = CAShapeLayer()

    init(color: NSColor, fontSize: CGFloat, style: TextStyle = .plain) {
        let st = NSTextStorage(), lm = NSLayoutManager(), tc = NSTextContainer(size: CGSize(width: 1000, height: 1000))
        tc.lineFragmentPadding = 0; tc.widthTracksTextView = false; lm.addTextContainer(tc); st.addLayoutManager(lm)
        super.init(frame: .zero, textContainer: tc)
        isRichText = false; importsGraphics = false; drawsBackground = false; backgroundColor = .clear
        textContainerInset = CGSize(width: 10, height: 7); insertionPointColor = frameBlue
        isHorizontallyResizable = false; isVerticallyResizable = false; wantsLayer = true
        layer?.cornerRadius = 8; layer?.backgroundColor = NSColor.clear.cgColor
        outlineLayer.fillColor = NSColor.clear.cgColor; outlineLayer.strokeColor = frameBlue.cgColor; outlineLayer.lineWidth = 1.6
        layer?.addSublayer(outlineLayer)
        applyStyle(color: color, fontSize: fontSize, style: style)
    }
    required init?(coder: NSCoder) { fatalError() }

    func applyStyle(color: NSColor, fontSize: CGFloat, style: TextStyle) {
        let f = NSFont.systemFont(ofSize: fontSize, weight: .semibold); font = f
        let contrast: NSColor = color.isLight ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 1) : .white
        var attrs: [NSAttributedString.Key: Any] = [.font: f]
        switch style {
        case .plain: layer?.backgroundColor = NSColor.clear.cgColor; textColor = color; attrs[.foregroundColor] = color
        case .filled: layer?.backgroundColor = color.cgColor; textColor = contrast; attrs[.foregroundColor] = contrast
        case .outlined: layer?.backgroundColor = NSColor.clear.cgColor; textColor = color; attrs[.foregroundColor] = color; attrs[.strokeColor] = contrast; attrs[.strokeWidth] = -3.2
        }
        typingAttributes = attrs
        if let st = textStorage, st.length > 0 { st.setAttributes(attrs, range: NSRange(location: 0, length: st.length)) }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        outlineLayer.frame = bounds
        outlineLayer.path = CGPath(roundedRect: bounds.insetBy(dx: 0.8, dy: 0.8), cornerWidth: 8, cornerHeight: 8, transform: nil)
    }
}

final class HUDTooltipView: NSView {
    private(set) var text = ""
    private var labelPart = "", keyPart: String?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 8; layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    func configure(text: String) -> CGSize {
        self.text = text
        if let r = text.range(of: "  ", options: .backwards) {
            labelPart = String(text[..<r.lowerBound])
            keyPart = String(text[r.upperBound...])
        } else {
            labelPart = text
            keyPart = nil
        }
        let labelW = (labelPart as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)]).width
        let keyW: CGFloat = keyPart.map {
            max(16, ($0 as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)]).width + 8) + 6
        } ?? 0
        let size = CGSize(width: ceil(labelW + keyW + 18), height: 24)
        layer?.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 7, cornerHeight: 7, transform: nil)
        needsDisplay = true
        return size
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        GlintTheme.hudSurface.setFill(); s.fill()
        GlintTheme.hudBorder.setStroke(); s.lineWidth = 1; s.stroke()

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]
        let lsz = (labelPart as NSString).size(withAttributes: labelAttrs)
        (labelPart as NSString).draw(at: CGPoint(x: 9, y: (bounds.height - lsz.height) / 2), withAttributes: labelAttrs)

        if let keyPart {
            let keyAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let ksz = (keyPart as NSString).size(withAttributes: keyAttrs)
            let pillW = max(16, ceil(ksz.width) + 8)
            let pillRect = CGRect(x: bounds.width - 7 - pillW, y: 4, width: pillW, height: 16)
            let pill = rounded(pillRect, 4)
            (dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.06)).setFill(); pill.fill()
            (keyPart as NSString).draw(at: CGPoint(x: pillRect.minX + (pillW - ksz.width) / 2, y: pillRect.minY + (pillRect.height - ksz.height) / 2), withAttributes: keyAttrs)
        }
    }
}
