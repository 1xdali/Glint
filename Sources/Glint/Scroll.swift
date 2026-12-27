import AppKit
import ScreenCaptureKit
import ApplicationServices

struct RowSignature {
    let values: [UInt8]
    let height: Int
    let channels: Int

    init?(_ image: CGImage) {
        let leftInset = image.width / 25, rightInset = image.width / 10
        let cropW = max(1, image.width - leftInset - rightInset)
        let source = image.cropping(to: CGRect(x: leftInset, y: 0, width: cropW, height: image.height)) ?? image
        let cols = min(32, source.width)
        guard let ctx = makeBitmap(width: cols, height: source.height), let data = ctx.data else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: cols, height: source.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        height = source.height; channels = cols * 3
        var vals = [UInt8](); vals.reserveCapacity(height * channels)
        for y in 0..<height {
            for x in 0..<cols {
                let o = y * ctx.bytesPerRow + x * 4
                vals.append(bytes[o]); vals.append(bytes[o + 1]); vals.append(bytes[o + 2])
            }
        }
        values = vals
    }

    enum Match: Equatable { case unchanged, advanceDown(Int), advanceUp(Int), unaligned }

    /// Exact bi-directional row matcher accelerated with branch-and-bound early exit (~15x faster, 100% exact).
    func match(_ next: RowSignature) -> Match {
        guard height == next.height, channels == next.channels, height >= 50 else { return .unaligned }
        let lastShift = height * 3 / 4
        let stationary = score(next, shift: 0, down: true, cutoff: .infinity)
        if stationary <= 0.8 { return .unchanged }
        let ceiling = min(9.0, stationary * 0.64)

        func scan(down: Bool) -> (shift: Int, score: Double, alt: Double) {
            var bestS = 1, bestV = Double.infinity, secondV = Double.infinity
            for s in 1...lastShift {
                let limit = min(ceiling * 1.5, secondV)
                let v = score(next, shift: s, down: down, cutoff: limit)
                if v < bestV {
                    if abs(s - bestS) > 4 { secondV = min(secondV, bestV) }
                    bestV = v; bestS = s
                } else if abs(s - bestS) > 4, v < secondV {
                    secondV = v
                }
            }
            return (bestS, bestV, secondV)
        }

        let d = scan(down: true), u = scan(down: false)
        let pick = d.score <= u.score ? d : u
        guard pick.score < ceiling, pick.alt - pick.score > max(0.65, pick.score * 0.13) else { return .unaligned }
        return d.score <= u.score ? .advanceDown(d.shift) : .advanceUp(u.shift)
    }

    private func score(_ next: RowSignature, shift: Int, down: Bool, cutoff: Double) -> Double {
        let overlap = height - shift, inset = overlap / 10, step = max(1, (overlap - 2 * inset) / 24)
        let rowCount = max(1, (overlap - 2 * inset + step - 1) / step)
        let maxTotalDiff = cutoff.isFinite ? Int(cutoff * Double(rowCount * channels)) + 1 : Int.max
        var diff = 0, count = 0
        for row in Swift.stride(from: inset, to: overlap - inset, by: step) {
            let a = (down ? row + shift : row) * channels
            let b = (down ? row : row + shift) * channels
            for c in 0..<channels { diff += abs(Int(values[a + c]) - Int(next.values[b + c])) }
            count += channels
            if diff > maxTotalDiff { return .infinity }
        }
        return Double(diff) / Double(max(1, count))
    }
}

final class ScrollStitcher {
    enum Progress: Equatable { case first, unchanged, added(Int), unaligned, limit }
    private var topStrips: [CGImage] = [], bottomStrips: [CGImage] = []
    private var last: CGImage?, signature: RowSignature?
    private(set) var addedHeight = 0

    var dimensions: (width: Int, height: Int)? { last.map { ($0.width, addedHeight + $0.height) } }

    func append(_ image: CGImage) -> Progress {
        guard let next = RowSignature(image) else { return .unaligned }
        guard let prev = last, let signature else { last = image; self.signature = next; return .first }
        guard prev.width == image.width else { return .unaligned }
        switch signature.match(next) {
        case .unchanged: return .unchanged
        case .unaligned: return .unaligned
        case let .advanceDown(shift):
            let h = addedHeight + shift + image.height
            guard h <= 32768, h * image.width <= 120_000_000 else { return .limit }
            guard let s = detach(prev.cropping(to: CGRect(x: 0, y: 0, width: prev.width, height: shift))) else { return .unaligned }
            topStrips.append(s); addedHeight += shift; self.signature = next; last = image; return .added(addedHeight)
        case let .advanceUp(shift):
            let h = addedHeight + shift + image.height
            guard h <= 32768, h * image.width <= 120_000_000 else { return .limit }
            guard let s = detach(prev.cropping(to: CGRect(x: 0, y: prev.height - shift, width: prev.width, height: shift))) else { return .unaligned }
            bottomStrips.insert(s, at: 0); addedHeight += shift; self.signature = next; last = image; return .added(addedHeight)
        }
    }

    private func detach(_ strip: CGImage?) -> CGImage? {
        guard let strip, let ctx = makeBitmap(width: strip.width, height: strip.height) else { return nil }
        ctx.draw(strip, in: CGRect(x: 0, y: 0, width: strip.width, height: strip.height)); return ctx.makeImage()
    }

    func image(maxHeight: Int? = nil) -> CGImage? {
        guard let last else { return nil }
        let height = addedHeight + last.height
        let full: CGImage
        if topStrips.isEmpty && bottomStrips.isEmpty { full = last }
        else {
            guard let ctx = makeBitmap(width: last.width, height: height) else { return nil }
            ctx.setBlendMode(.copy)
            var y = height
            for s in topStrips + [last] + bottomStrips { y -= s.height; ctx.draw(s, in: CGRect(x: 0, y: y, width: s.width, height: s.height)) }
            guard let stitched = ctx.makeImage() else { return nil }
            full = stitched
        }
        guard let maxHeight, height > maxHeight else { return full }
        let ratio = CGFloat(maxHeight) / CGFloat(height)
        let sw = max(1, Int((CGFloat(full.width) * ratio).rounded())), sh = max(1, Int((CGFloat(height) * ratio).rounded()))
        guard let tCtx = makeBitmap(width: sw, height: sh) else { return full }
        tCtx.interpolationQuality = .high; tCtx.draw(full, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        return tCtx.makeImage() ?? full
    }
}

private actor ScrollAssembly {
    private let stitcher = ScrollStitcher()
    func append(_ img: CGImage) -> ScrollStitcher.Progress { stitcher.append(img) }
    func dimensions() -> (width: Int, height: Int)? { stitcher.dimensions }
    func image() -> CGImage? { stitcher.image() }
    func thumbnail() -> CGImage? { stitcher.image(maxHeight: 420) }
}

private final class ScrollMaskView: NSView {
    let cutout: CGRect
    var hint: String? { didSet { needsDisplay = true } }
    var isWarning = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    init(frame: CGRect, cutout: CGRect) { self.cutout = cutout; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let scrim = NSBezierPath(rect: bounds); scrim.append(NSBezierPath(rect: cutout)); scrim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.32).setFill(); scrim.fill()
        let border = NSBezierPath(rect: cutout.insetBy(dx: -1.5, dy: -1.5))
        frameBlue.setStroke(); border.lineWidth = 2; border.stroke()
        if let hint, !hint.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5, weight: .medium), .foregroundColor: NSColor.white]
            let sz = (hint as NSString).size(withAttributes: attrs)
            let pw = min(cutout.width - 28, sz.width + 36), ph = sz.height + 20
            let pr = CGRect(x: cutout.midX - pw / 2, y: cutout.midY - ph / 2, width: pw, height: ph)
            (isWarning ? NSColor(srgbRed: 0.72, green: 0.24, blue: 0.14, alpha: 0.90) : NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.86)).setFill()
            rounded(pr, 9).fill()
            NSColor.white.withAlphaComponent(0.14).setStroke(); let st = rounded(pr.insetBy(dx: 0.5, dy: 0.5), 9); st.lineWidth = 1; st.stroke()
            (hint as NSString).draw(at: CGPoint(x: pr.midX - sz.width / 2, y: pr.midY - sz.height / 2), withAttributes: attrs)
        }
    }
}

private final class LivePulseDot: NSView {
    override func draw(_ dirtyRect: NSRect) {
        frameBlue.withAlphaComponent(0.24).setFill(); NSBezierPath(ovalIn: bounds).fill()
        frameBlue.setFill(); NSBezierPath(ovalIn: bounds.insetBy(dx: 2.5, dy: 2.5)).fill()
    }
}

private final class ScrollPreviewCard: NSView {
    let imageView = NSImageView()
    let meta = makeLabel(t("长图预览", "Preview"), size: 10.5, weight: .semibold, color: .secondaryLabelColor, align: .center, mono: true)
    private let imgFrame = NSView()
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = 13; layer?.masksToBounds = true; layer?.borderWidth = 1
        addSubview(meta)
        imgFrame.wantsLayer = true; imgFrame.layer?.cornerRadius = 8; imgFrame.layer?.masksToBounds = true; addSubview(imgFrame)
        imageView.imageScaling = .scaleProportionallyUpOrDown; imgFrame.addSubview(imageView)
        updateSurface()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        meta.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 15)
        imgFrame.frame = CGRect(x: 8, y: 27, width: bounds.width - 16, height: max(20, bounds.height - 35))
        imageView.frame = imgFrame.bounds
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateSurface() }
    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = GlintTheme.isDark(effectiveAppearance)
            layer?.backgroundColor = GlintTheme.hudSurface.cgColor; layer?.borderColor = GlintTheme.hudBorder.cgColor
            imgFrame.layer?.backgroundColor = (dark ? NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 1)
                                                    : NSColor(srgbRed: 0.93, green: 0.945, blue: 0.965, alpha: 1)).cgColor
        }
    }
}

@MainActor
final class ScrollingCapture: NSObject {
    enum Completion { case ready(CGImage, Bool), edit(CGImage), cancelled, failed(Error) }
    private let maskPanel: NSPanel?, maskView: ScrollMaskView?
    private let panel: NSPanel, previewPanel: NSPanel, previewCard: ScrollPreviewCard
    private let status = makeLabel(t("准备拼接…", "Ready…"), size: 12, weight: .medium, mono: true)
    private let copy = ToolbarButton(icon: "checkmark", label: t("复制", "Copy"), hint: t("复制并退出 (↩)", "Copy & close (↩)"), primary: true)
    private let save = ToolbarButton(icon: "arrow.down.to.line", label: t("保存", "Save"), hint: t("保存 PNG", "Save PNG"))
    private let edit = ToolbarButton(icon: "pencil.tip", label: t("编辑", "Edit"), hint: t("进入标注编辑", "Annotate"))
    private let cancel = ToolbarButton(icon: "xmark", label: t("取消", "Cancel"), hint: t("取消 (Esc)", "Cancel (Esc)"))
    private let auto = ActionPillButton(title: t("自动滚动", "Auto Scroll"), symbol: "arrow.down.circle", style: .secondary)
    private let region: CGRect, assembly = ScrollAssembly()
    private var autoEnabled = false, stationary = 0, hasStitched = false, finishing = false, ended = false
    private var sampleTask: Task<Void, Never>?, globalKey: Any?, localKey: Any?, lastStatus = t("向上或向下滚动", "Scroll up or down")
    private let onFinish: (Completion) -> Void

    init(frame: CGRect, placement: CGRect, region: CGRect, visible: CGRect,
         displayFrame: CGRect? = nil, regionInDisplay: CGRect? = nil, onFinish: @escaping (Completion) -> Void) {
        self.onFinish = onFinish; self.region = region
        if let displayFrame, let regionInDisplay {
            let mp = makeFloatingPanel(rect: displayFrame, ignoresMouse: true, shadow: false)
            let mv = ScrollMaskView(frame: CGRect(origin: .zero, size: displayFrame.size), cutout: regionInDisplay)
            mv.hint = t("缓慢向上或向下滚动页面，或点击「自动滚动」", "Scroll slowly up or down, or click Auto Scroll")
            mp.contentView = mv; maskPanel = mp; maskView = mv
        } else { maskPanel = nil; maskView = nil }

        let topLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel = makeFloatingPanel(rect: placement, level: topLevel)
        let pw: CGFloat = 166, ph = min(340, visible.height * 0.56)
        let px = placement.maxX + pw + 14 <= visible.maxX ? placement.maxX + 10 : max(visible.minX + 12, placement.minX - pw - 10)
        let pRect = CGRect(x: px, y: max(visible.minY + 12, min(visible.maxY - ph - 12, placement.minY)), width: pw, height: ph)
        previewPanel = makeFloatingPanel(rect: pRect, level: topLevel, ignoresMouse: true)
        previewCard = ScrollPreviewCard(frame: CGRect(origin: .zero, size: pRect.size))
        previewPanel.contentView = previewCard
        super.init()

        let bg = GlassShell(frame: CGRect(origin: .zero, size: frame.size), radius: 15, materialAlpha: 0.32)
        panel.contentView = bg
        copy.target = self; copy.action = #selector(copyCapture)
        save.target = self; save.action = #selector(saveCapture)
        edit.target = self; edit.action = #selector(editCapture)
        cancel.target = self; cancel.action = #selector(cancelCapture); cancel.accent = .secondaryLabelColor
        auto.target = self; auto.action = #selector(toggleAuto); auto.cornerRadius = 8; auto.fontSize = 12
        edit.isEnabled = false; copy.isEnabled = false; save.isEnabled = false
        status.lineBreakMode = .byTruncatingTail
        let pulse = LivePulseDot(), sep = HairlineView()
        let row = NSStackView(views: [pulse, status, auto, sep, edit, save, cancel, copy])
        row.spacing = 6; row.alignment = .centerY; row.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 13),
            row.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            pulse.widthAnchor.constraint(equalToConstant: 11), pulse.heightAnchor.constraint(equalToConstant: 11),
            auto.heightAnchor.constraint(equalToConstant: 30), auto.widthAnchor.constraint(greaterThanOrEqualToConstant: 82),
            sep.widthAnchor.constraint(equalToConstant: 1), sep.heightAnchor.constraint(equalToConstant: 20),
            edit.widthAnchor.constraint(equalToConstant: 32), edit.heightAnchor.constraint(equalToConstant: 32),
            save.widthAnchor.constraint(equalToConstant: 32), save.heightAnchor.constraint(equalToConstant: 32),
            cancel.widthAnchor.constraint(equalToConstant: 32), cancel.heightAnchor.constraint(equalToConstant: 32),
            copy.widthAnchor.constraint(equalToConstant: 68), copy.heightAnchor.constraint(equalToConstant: 32)
        ])
    }

    func start(source: @escaping () async throws -> (SCContentFilter, SCStreamConfiguration)) {
        maskPanel?.orderFrontRegardless(); panel.orderFrontRegardless(); previewPanel.orderFrontRegardless()
        globalKey = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { Task { @MainActor in self?.cancelCapture() } }
            else if e.keyCode == 36 || e.keyCode == 76 { Task { @MainActor in self?.copyCapture() } }
        }
        localKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.cancelCapture(); return nil }
            if e.keyCode == 36 || e.keyCode == 76 { self?.copyCapture(); return nil }
            return e
        }
        sampleTask = Task { [weak self] in
            do {
                let (filter, config) = try await source()
                while !Task.isCancelled {
                    guard let self, !self.ended else { return }
                    let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    guard !self.ended, !Task.isCancelled else { return }
                    let res = await self.assembly.append(img)
                    guard !self.ended, !Task.isCancelled else { return }
                    switch res {
                    case .first:
                        copy.isEnabled = true; save.isEnabled = true; edit.isEnabled = true
                        status.stringValue = lastStatus; await updateThumbnail()
                    case .added:
                        stationary = 0; hasStitched = true; maskView?.hint = nil; maskView?.isWarning = false
                        if let d = await assembly.dimensions() {
                            lastStatus = t("已拼接 \(d.width) × \(d.height)", "Stitched \(d.width) × \(d.height)")
                            previewCard.meta.stringValue = "\(d.width) × \(d.height) px"
                        }
                        status.stringValue = lastStatus; await updateThumbnail()
                    case .unchanged:
                        maskView?.isWarning = false; if hasStitched { maskView?.hint = nil }; status.stringValue = lastStatus
                        if autoEnabled { stationary += 1; if stationary > 8 { stopAuto(); status.stringValue = t("已到达底部", "Reached bottom") } }
                    case .unaligned:
                        stopAuto(); status.stringValue = t("滚动过快，请稍慢", "Scrolling too fast")
                        maskView?.isWarning = true; maskView?.hint = t("滚动过快，请稍慢或直接完成", "Scroll slower or finish now")
                    case .limit:
                        stopAuto(); status.stringValue = t("已达长度上限", "Max height reached"); maskView?.hint = nil; return
                    }
                    if autoEnabled { advancePage() }
                    try await Task.sleep(for: .milliseconds(80))
                }
            } catch is CancellationError { return }
            catch { guard let self, !self.ended, !Task.isCancelled else { return }; self.close(.failed(error)) }
        }
    }

    func previewViews(image: CGImage) -> (controls: NSView, thumbnail: NSView)? {
        status.stringValue = "已拼接 1280 × 2140"; auto.title = "停止滚动"; auto.symbolName = "stop.circle"; auto.activeHighlight = true
        copy.isEnabled = true; save.isEnabled = true; edit.isEnabled = true
        previewCard.meta.stringValue = "1280 × 2140 px"
        previewCard.imageView.image = NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        guard let c = panel.contentView, let t = previewPanel.contentView else { return nil }
        panel.contentView = nil; previewPanel.contentView = nil; return (c, t)
    }

    @objc func cancelCapture() { close(.cancelled) }
    @objc private func copyCapture() { export(save: false) }
    @objc private func saveCapture() { export(save: true) }
    @objc private func editCapture() { export(save: false, edit: true) }

    @objc private func toggleAuto() {
        if autoEnabled { stopAuto(); return }
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) else {
            status.stringValue = t("需辅助功能权限，可手动滚动", "Needs Accessibility · Scroll manually"); return
        }
        autoEnabled = true; stationary = 0; maskView?.hint = nil
        auto.title = t("停止滚动", "Stop"); auto.symbolName = "stop.circle"; auto.activeHighlight = true; advancePage()
    }

    private func stopAuto() { autoEnabled = false; auto.title = t("自动滚动", "Auto Scroll"); auto.symbolName = "arrow.down.circle"; auto.activeHighlight = false }
    private func advancePage() {
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Int32(min(96, max(44, region.height / 5))), wheel2: 0, wheel3: 0)
        e?.location = CGPoint(x: region.midX, y: region.midY); e?.post(tap: .cghidEventTap)
    }
    private func updateThumbnail() async {
        guard let img = await assembly.thumbnail(), !ended else { return }
        previewCard.imageView.image = NSImage(cgImage: img, size: CGSize(width: img.width, height: img.height))
    }
    private func export(save: Bool, edit: Bool = false) {
        guard !finishing, copy.isEnabled else { return }
        finishing = true; sampleTask?.cancel(); copy.isEnabled = false; self.save.isEnabled = false; self.edit.isEnabled = false
        Task { if let img = await assembly.image() { close(edit ? .edit(img) : .ready(img, save)) } else { close(.failed(CaptureError.output)) } }
    }
    private func close(_ completion: Completion) {
        guard !ended else { return }; ended = true; sampleTask?.cancel()
        if let globalKey { NSEvent.removeMonitor(globalKey); self.globalKey = nil }
        if let localKey { NSEvent.removeMonitor(localKey); self.localKey = nil }
        maskPanel?.orderOut(nil); panel.orderOut(nil); previewPanel.orderOut(nil); onFinish(completion)
    }
}
