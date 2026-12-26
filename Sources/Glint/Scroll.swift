import AppKit
import ScreenCaptureKit
import ApplicationServices

struct RowSignature {
    let values: [UInt8]
    let height: Int
    let channels: Int

    init?(_ image: CGImage) {
        // Sample the middle 86% horizontally to avoid macOS overlay scrollbars on the right edge
        let leftInset = image.width / 25
        let rightInset = image.width / 10
        let cropWidth = max(1, image.width - leftInset - rightInset)
        let source = image.cropping(to: CGRect(x: leftInset, y: 0, width: cropWidth, height: image.height)) ?? image
        let columns = min(32, source.width)
        guard let context = makeBitmap(width: columns, height: source.height), let data = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: columns, height: source.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        height = source.height
        channels = columns * 3
        var values = [UInt8]()
        values.reserveCapacity(height * channels)
        for y in 0..<height {
            for x in 0..<columns {
                let offset = y * context.bytesPerRow + x * 4
                values.append(bytes[offset])
                values.append(bytes[offset + 1])
                values.append(bytes[offset + 2])
            }
        }
        self.values = values
    }

    enum Match: Equatable { case unchanged, advanceDown(Int), advanceUp(Int), unaligned }

    func match(_ next: RowSignature) -> Match {
        guard height == next.height, channels == next.channels, height >= 50 else { return .unaligned }
        let lastShift = height * 3 / 4
        let stationary = scoreDown(next, shift: 0)
        if stationary <= 0.8 { return .unchanged }

        let downScores = (1...lastShift).map { scoreDown(next, shift: $0) }
        let upScores = (1...lastShift).map { scoreUp(next, shift: $0) }

        let bestDownIdx = downScores.indices.min(by: { downScores[$0] < downScores[$1] }) ?? 0
        let bestDown = downScores[bestDownIdx]
        let bestUpIdx = upScores.indices.min(by: { upScores[$0] < upScores[$1] }) ?? 0
        let bestUp = upScores[bestUpIdx]

        if bestDown <= bestUp {
            let alt = downScores.indices.filter { abs($0 - bestDownIdx) > 4 }.map { downScores[$0] }.min() ?? .infinity
            guard bestDown < 9, bestDown < stationary * 0.64,
                  alt - bestDown > max(0.65, bestDown * 0.13) else { return .unaligned }
            return .advanceDown(bestDownIdx + 1)
        } else {
            let alt = upScores.indices.filter { abs($0 - bestUpIdx) > 4 }.map { upScores[$0] }.min() ?? .infinity
            guard bestUp < 9, bestUp < stationary * 0.64,
                  alt - bestUp > max(0.65, bestUp * 0.13) else { return .unaligned }
            return .advanceUp(bestUpIdx + 1)
        }
    }

    private func scoreDown(_ next: RowSignature, shift: Int) -> Double {
        let overlap = height - shift
        let inset = overlap / 10
        let stride = max(1, (overlap - 2 * inset) / 24)
        var difference = 0
        var count = 0
        for row in Swift.stride(from: inset, to: overlap - inset, by: stride) {
            let a = (row + shift) * channels
            let b = row * channels
            for c in 0..<channels {
                difference += abs(Int(values[a + c]) - Int(next.values[b + c]))
            }
            count += channels
        }
        return Double(difference) / Double(count)
    }

    private func scoreUp(_ next: RowSignature, shift: Int) -> Double {
        let overlap = height - shift
        let inset = overlap / 10
        let stride = max(1, (overlap - 2 * inset) / 24)
        var difference = 0
        var count = 0
        for row in Swift.stride(from: inset, to: overlap - inset, by: stride) {
            let a = row * channels
            let b = (row + shift) * channels
            for c in 0..<channels {
                difference += abs(Int(values[a + c]) - Int(next.values[b + c]))
            }
            count += channels
        }
        return Double(difference) / Double(count)
    }
}

final class ScrollStitcher {
    enum Progress: Equatable { case first, unchanged, added(Int), unaligned, limit }
    private var topStrips: [CGImage] = []
    private var last: CGImage?
    private var bottomStrips: [CGImage] = []
    private var signature: RowSignature?
    private(set) var addedHeight = 0

    var dimensions: (width: Int, height: Int)? {
        guard let last else { return nil }
        return (last.width, addedHeight + last.height)
    }

    func append(_ image: CGImage) -> Progress {
        guard let next = RowSignature(image) else { return .unaligned }
        guard let previous = last, let signature else {
            last = image
            signature = next
            return .first
        }
        guard previous.width == image.width else { return .unaligned }
        switch signature.match(next) {
        case .unchanged: return .unchanged
        case .unaligned: return .unaligned
        case let .advanceDown(shift):
            let height = addedHeight + shift + image.height
            guard height <= 32768, height * image.width <= 120_000_000 else { return .limit }
            guard let strip = detach(previous.cropping(to: CGRect(x: 0, y: 0, width: previous.width, height: shift)))
            else { return .unaligned }
            topStrips.append(strip)
            addedHeight += shift
            self.signature = next
            last = image
            return .added(addedHeight)
        case let .advanceUp(shift):
            let height = addedHeight + shift + image.height
            guard height <= 32768, height * image.width <= 120_000_000 else { return .limit }
            let cropY = previous.height - shift
            guard let strip = detach(previous.cropping(to: CGRect(x: 0, y: cropY, width: previous.width, height: shift)))
            else { return .unaligned }
            bottomStrips.insert(strip, at: 0)
            addedHeight += shift
            self.signature = next
            last = image
            return .added(addedHeight)
        }
    }

    private func detach(_ strip: CGImage?) -> CGImage? {
        guard let strip, let context = makeBitmap(width: strip.width, height: strip.height) else { return nil }
        context.draw(strip, in: CGRect(x: 0, y: 0, width: strip.width, height: strip.height))
        return context.makeImage()
    }

    func image(maxHeight: Int? = nil) -> CGImage? {
        guard let last else { return nil }
        let height = addedHeight + last.height
        let full: CGImage
        if topStrips.isEmpty && bottomStrips.isEmpty {
            full = last
        } else {
            // Composite all strips at exact 1:1 integer pixel coordinates first so
            // downscaling for preview NEVER introduces sub-pixel alpha seam lines.
            guard let context = makeBitmap(width: last.width, height: height) else { return nil }
            context.setBlendMode(.copy)
            var y = height
            for strip in topStrips + [last] + bottomStrips {
                y -= strip.height
                context.draw(strip, in: CGRect(x: 0, y: y, width: strip.width, height: strip.height))
            }
            guard let stitched = context.makeImage() else { return nil }
            full = stitched
        }
        guard let maxHeight, height > maxHeight else { return full }
        let ratio = CGFloat(maxHeight) / CGFloat(height)
        let scaledW = max(1, Int((CGFloat(full.width) * ratio).rounded()))
        let scaledH = max(1, Int((CGFloat(height) * ratio).rounded()))
        guard let thumbCtx = makeBitmap(width: scaledW, height: scaledH) else { return full }
        thumbCtx.interpolationQuality = .high
        thumbCtx.draw(full, in: CGRect(x: 0, y: 0, width: scaledW, height: scaledH))
        return thumbCtx.makeImage() ?? full
    }
}

private actor ScrollAssembly {
    private let stitcher = ScrollStitcher()

    func append(_ image: CGImage) -> ScrollStitcher.Progress { stitcher.append(image) }
    func dimensions() -> (width: Int, height: Int)? { stitcher.dimensions }
    func image() -> CGImage? { stitcher.image() }
    func thumbnail() -> CGImage? { stitcher.image(maxHeight: 420) }
}

/// Full-display click-through dimmed mask with a crisp accent-bordered clear cutout around the scroll region
/// + Feishu-style center floating guidance pill (automatically excluded from ScreenCaptureKit capture).
private final class ScrollMaskView: NSView {
    let cutout: CGRect
    var hint: String? { didSet { needsDisplay = true } }
    var isWarning = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    init(frame: CGRect, cutout: CGRect) {
        self.cutout = cutout
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // Soft dimmed surround outside cutout (Feishu-style focus)
        let scrim = NSBezierPath(rect: bounds)
        scrim.append(NSBezierPath(rect: cutout))
        scrim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.32).setFill()
        scrim.fill()

        // Crisp accent border sitting just outside the cutout
        let borderRect = cutout.insetBy(dx: -1.5, dy: -1.5)
        let border = NSBezierPath(rect: borderRect)
        frameBlue.setStroke()
        border.lineWidth = 2.0
        border.stroke()

        // Center guidance pill (hidden once scrolling starts smoothly)
        if let hint, !hint.isEmpty {
            let font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let size = (hint as NSString).size(withAttributes: attrs)
            let padX: CGFloat = 18, padY: CGFloat = 10
            let pillW = min(cutout.width - 28, size.width + padX * 2)
            let pillH = size.height + padY * 2
            let pillRect = CGRect(x: cutout.midX - pillW / 2, y: cutout.midY - pillH / 2, width: pillW, height: pillH)
            let bg = isWarning
                ? NSColor(srgbRed: 0.72, green: 0.24, blue: 0.14, alpha: 0.90)
                : NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.86)
            bg.setFill()
            rounded(pillRect, 9).fill()
            NSColor.white.withAlphaComponent(0.14).setStroke()
            let stroke = rounded(pillRect.insetBy(dx: 0.5, dy: 0.5), 9)
            stroke.lineWidth = 1
            stroke.stroke()
            (hint as NSString).draw(at: CGPoint(x: pillRect.midX - size.width / 2,
                                                y: pillRect.midY - size.height / 2),
                                    withAttributes: attrs)
        }
    }
}

private final class ScrollHudShell: NSView {
    private let material = NSVisualEffectView()
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        material.material = .popover
        material.state = .active
        addSubview(material)
        updateSurface()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurface()
    }

    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            layer?.borderColor = GlintTheme.hudBorder.cgColor
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.32
        }
    }
}

private final class LivePulseDot: NSView {
    var active = true { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let color = active ? frameBlue : NSColor.tertiaryLabelColor
        color.withAlphaComponent(0.24).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        color.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 2.5, dy: 2.5)).fill()
    }
}

private final class ScrollPreviewCard: NSView {
    let imageView = NSImageView()
    let meta = NSTextField(labelWithString: "长图预览")
    private let imageFrame = NSView()
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.masksToBounds = true
        layer?.borderWidth = 1

        meta.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        meta.textColor = .secondaryLabelColor
        meta.alignment = .center
        addSubview(meta)

        imageFrame.wantsLayer = true
        imageFrame.layer?.cornerRadius = 8
        imageFrame.layer?.masksToBounds = true
        addSubview(imageFrame)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageFrame.addSubview(imageView)
        updateSurface()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        meta.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 15)
        imageFrame.frame = CGRect(x: 8, y: 27, width: bounds.width - 16, height: max(20, bounds.height - 35))
        imageView.frame = imageFrame.bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurface()
    }

    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = GlintTheme.isDark(effectiveAppearance)
            layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            layer?.borderColor = GlintTheme.hudBorder.cgColor
            imageFrame.layer?.backgroundColor = (dark
                ? NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 1)
                : NSColor(srgbRed: 0.93, green: 0.945, blue: 0.965, alpha: 1)).cgColor
        }
    }
}

@MainActor
final class ScrollingCapture: NSObject {
    enum Completion { case ready(CGImage, Bool), edit(CGImage), cancelled, failed(Error) }
    private let maskPanel: NSPanel?
    private let maskView: ScrollMaskView?
    private let panel: NSPanel
    private let pulseDot = LivePulseDot(frame: CGRect(x: 0, y: 0, width: 11, height: 11))
    private let status = NSTextField(labelWithString: "准备拼接…")
    private let copy = ToolbarButton(icon: "checkmark", label: "复制", hint: "复制并退出 (↩)", primary: true)
    private let save = ToolbarButton(icon: "arrow.down.to.line", label: "保存", hint: "保存 PNG")
    private let edit = ToolbarButton(icon: "pencil.tip", label: "编辑", hint: "进入标注编辑")
    private let cancel = ToolbarButton(icon: "xmark", label: "取消", hint: "取消 (Esc)")
    private let auto = ActionPillButton(title: "自动滚动", symbol: "arrow.down.circle", style: .secondary)
    private let previewCard: ScrollPreviewCard
    private let previewPanel: NSPanel
    private let region: CGRect
    private var autoEnabled = false
    private var stationarySamples = 0
    private var hasStitched = false
    private let assembly = ScrollAssembly()
    private var sampleTask: Task<Void, Never>?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var finishing = false
    private var ended = false
    private var lastStatus = "向上或向下滚动"
    private var onFinish: (Completion) -> Void

    init(frame: CGRect, placement: CGRect, region: CGRect, visible: CGRect,
         displayFrame: CGRect? = nil, regionInDisplay: CGRect? = nil,
         onFinish: @escaping (Completion) -> Void) {
        self.onFinish = onFinish
        self.region = region

        // 1. Click-through dimmed surround + accent frame around the active scroll region
        if let displayFrame, let regionInDisplay {
            let mPanel = NSPanel(contentRect: displayFrame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            mPanel.level = .floating
            mPanel.hidesOnDeactivate = false
            mPanel.ignoresMouseEvents = true
            mPanel.hasShadow = false
            mPanel.isOpaque = false
            mPanel.backgroundColor = .clear
            mPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let mView = ScrollMaskView(frame: CGRect(origin: .zero, size: displayFrame.size), cutout: regionInDisplay)
            mView.hint = "缓慢向上或向下滚动页面，或点击「自动滚动」"
            mPanel.contentView = mView
            self.maskPanel = mPanel
            self.maskView = mView
        } else {
            self.maskPanel = nil
            self.maskView = nil
        }

        // 2. Plush frosted-glass control dock matching MarkupShelf
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        let previewWidth: CGFloat = 166
        let previewHeight = min(340, visible.height * 0.56)
        let previewX = placement.maxX + previewWidth + 14 <= visible.maxX ?
            placement.maxX + 10 : max(visible.minX + 12, placement.minX - previewWidth - 10)
        let previewY = max(visible.minY + 12, min(visible.maxY - previewHeight - 12, placement.minY))
        let previewFrame = CGRect(x: previewX, y: previewY, width: previewWidth, height: previewHeight)
        previewPanel = NSPanel(contentRect: previewFrame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        previewCard = ScrollPreviewCard(frame: CGRect(origin: .zero, size: previewFrame.size))
        super.init()

        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        previewPanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        previewPanel.hidesOnDeactivate = false
        previewPanel.ignoresMouseEvents = true
        previewPanel.hasShadow = true
        previewPanel.isOpaque = false
        previewPanel.backgroundColor = .clear
        previewPanel.collectionBehavior = panel.collectionBehavior
        previewPanel.contentView = previewCard
        panel.setFrame(placement, display: false)

        let background = ScrollHudShell(frame: CGRect(origin: .zero, size: frame.size))
        panel.contentView = background

        copy.target = self; copy.action = #selector(copyCapture)
        save.target = self; save.action = #selector(saveCapture)
        edit.target = self; edit.action = #selector(editCapture)
        cancel.target = self; cancel.action = #selector(cancelCapture)
        cancel.accent = .secondaryLabelColor
        auto.target = self; auto.action = #selector(toggleAuto)
        auto.cornerRadius = 8
        auto.fontSize = 12

        edit.isEnabled = false
        copy.isEnabled = false
        save.isEnabled = false

        status.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        status.textColor = .labelColor
        status.lineBreakMode = .byTruncatingTail

        let sep = HairlineView()
        sep.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [pulseDot, status, auto, sep, edit, save, cancel, copy])
        row.spacing = 6
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 13),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            pulseDot.widthAnchor.constraint(equalToConstant: 11),
            pulseDot.heightAnchor.constraint(equalToConstant: 11),
            auto.heightAnchor.constraint(equalToConstant: 30),
            auto.widthAnchor.constraint(greaterThanOrEqualToConstant: 82),
            sep.widthAnchor.constraint(equalToConstant: 1),
            sep.heightAnchor.constraint(equalToConstant: 20),
            edit.widthAnchor.constraint(equalToConstant: 32),
            edit.heightAnchor.constraint(equalToConstant: 32),
            save.widthAnchor.constraint(equalToConstant: 32),
            save.heightAnchor.constraint(equalToConstant: 32),
            cancel.widthAnchor.constraint(equalToConstant: 32),
            cancel.heightAnchor.constraint(equalToConstant: 32),
            copy.widthAnchor.constraint(equalToConstant: 68),
            copy.heightAnchor.constraint(equalToConstant: 32)
        ])
    }

    func start(source: @escaping () async throws -> (SCContentFilter, SCStreamConfiguration)) {
        maskPanel?.orderFrontRegardless()
        panel.orderFrontRegardless()
        previewPanel.orderFrontRegardless()

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { Task { @MainActor in self?.cancelCapture() } }
            else if event.keyCode == 36 || event.keyCode == 76 { Task { @MainActor in self?.copyCapture() } }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.cancelCapture(); return nil }
            if event.keyCode == 36 || event.keyCode == 76 { self?.copyCapture(); return nil }
            return event
        }

        sampleTask = Task { [weak self] in
            do {
                let (filter, configuration) = try await source()
                while !Task.isCancelled {
                    guard let self, !self.ended else { return }
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    guard !self.ended, !Task.isCancelled else { return }
                    let result = await self.assembly.append(image)
                    guard !self.ended, !Task.isCancelled else { return }
                    switch result {
                    case .first:
                        copy.isEnabled = true
                        save.isEnabled = true
                        edit.isEnabled = true
                        status.stringValue = lastStatus
                        await updateThumbnail()
                    case .added:
                        stationarySamples = 0
                        hasStitched = true
                        maskView?.hint = nil
                        maskView?.isWarning = false
                        if let dims = await assembly.dimensions() {
                            lastStatus = "已拼接 \(dims.width) × \(dims.height)"
                            previewCard.meta.stringValue = "\(dims.width) × \(dims.height) px"
                        }
                        status.stringValue = lastStatus
                        await updateThumbnail()
                    case .unchanged:
                        maskView?.isWarning = false
                        if hasStitched { maskView?.hint = nil }
                        status.stringValue = lastStatus
                        if autoEnabled {
                            stationarySamples += 1
                            if stationarySamples > 8 {
                                stopAuto()
                                status.stringValue = "已到达底部"
                            }
                        }
                    case .unaligned:
                        stopAuto()
                        status.stringValue = "滚动过快，请稍慢"
                        maskView?.isWarning = true
                        maskView?.hint = "滚动过快，请稍慢或直接完成"
                    case .limit:
                        stopAuto()
                        status.stringValue = "已达长度上限"
                        maskView?.hint = nil
                        return
                    }
                    if autoEnabled { advancePage() }
                    try await Task.sleep(for: .milliseconds(80))
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, !self.ended, !Task.isCancelled else { return }
                self.close(.failed(error))
            }
        }
    }

    func previewViews(image: CGImage) -> (controls: NSView, thumbnail: NSView)? {
        status.stringValue = "已拼接 1280 × 2140"
        auto.title = "停止滚动"
        auto.symbolName = "stop.circle"
        auto.activeHighlight = true
        copy.isEnabled = true
        save.isEnabled = true
        edit.isEnabled = true
        previewCard.meta.stringValue = "1280 × 2140 px"
        previewCard.imageView.image = NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        guard let controls = panel.contentView, let thumbnail = previewPanel.contentView else { return nil }
        panel.contentView = nil
        previewPanel.contentView = nil
        return (controls, thumbnail)
    }

    @objc func cancelCapture() { close(.cancelled) }
    @objc private func copyCapture() { export(save: false) }
    @objc private func saveCapture() { export(save: true) }
    @objc private func editCapture() { export(save: false, edit: true) }

    @objc private func toggleAuto() {
        if autoEnabled { stopAuto(); return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            status.stringValue = "需辅助功能权限，可手动滚动"
            return
        }
        autoEnabled = true
        stationarySamples = 0
        maskView?.hint = nil
        auto.title = "停止滚动"
        auto.symbolName = "stop.circle"
        auto.activeHighlight = true
        advancePage()
    }

    private func stopAuto() {
        autoEnabled = false
        auto.title = "自动滚动"
        auto.symbolName = "arrow.down.circle"
        auto.activeHighlight = false
    }

    private func advancePage() {
        let pixels = Int32(min(96, max(44, region.height / 5)))
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                            wheel1: -pixels, wheel2: 0, wheel3: 0)
        event?.location = CGPoint(x: region.midX, y: region.midY)
        event?.post(tap: .cghidEventTap)
    }

    private func updateThumbnail() async {
        guard let image = await assembly.thumbnail(), !ended else { return }
        previewCard.imageView.image = NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }

    private func export(save: Bool, edit: Bool = false) {
        guard !finishing, copy.isEnabled else { return }
        finishing = true
        sampleTask?.cancel()
        copy.isEnabled = false
        self.save.isEnabled = false
        self.edit.isEnabled = false
        Task {
            if let image = await assembly.image() { close(edit ? .edit(image) : .ready(image, save)) }
            else { close(.failed(CaptureError.output)) }
        }
    }

    private func close(_ completion: Completion) {
        guard !ended else { return }
        ended = true
        sampleTask?.cancel()
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor); self.globalKeyMonitor = nil }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor); self.localKeyMonitor = nil }
        maskPanel?.orderOut(nil)
        panel.orderOut(nil)
        previewPanel.orderOut(nil)
        onFinish(completion)
    }
}
