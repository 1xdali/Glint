import AppKit
import ScreenCaptureKit
import ApplicationServices

struct RowSignature {
    let values: [UInt8]
    let height: Int
    let channels: Int
    private let bandCount: Int
    private let bandHashes: [UInt32]
    private let bandPlain: [Bool]

    init?(_ image: CGImage) {
        let leftInset = min(image.width / 12, 36), rightInset = min(image.width / 8, 40)
        let cropW = max(1, image.width - leftInset - rightInset)
        let source = image.cropping(to: CGRect(x: leftInset, y: 0, width: cropW, height: image.height)) ?? image
        let cols = min(32, source.width)
        guard let ctx = makeBitmap(width: cols, height: source.height), let data = ctx.data else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: cols, height: source.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        height = source.height; channels = cols * 3
        let bands = cols >= 16 ? 4 : (cols >= 8 ? 2 : 1)
        bandCount = bands

        var vals = [UInt8](); vals.reserveCapacity(height * channels)
        var hashes = [UInt32](); hashes.reserveCapacity(height * bands)
        var plains = [Bool](); plains.reserveCapacity(height * bands)

        for y in 0..<height {
            let rowBase = y * ctx.bytesPerRow
            for x in 0..<cols {
                let o = rowBase + x * 4
                vals.append(bytes[o]); vals.append(bytes[o + 1]); vals.append(bytes[o + 2])
            }
            for b in 0..<bands {
                let x0 = b * cols / bands, x1 = (b + 1) * cols / bands
                var h: UInt32 = 2166136261
                var minR: UInt8 = 255, maxR: UInt8 = 0
                var minG: UInt8 = 255, maxG: UInt8 = 0
                var minB: UInt8 = 255, maxB: UInt8 = 0
                for x in x0..<x1 {
                    let o = rowBase + x * 4
                    let r = bytes[o], g = bytes[o + 1], bl = bytes[o + 2]
                    if r < minR { minR = r }; if r > maxR { maxR = r }
                    if g < minG { minG = g }; if g > maxG { maxG = g }
                    if bl < minB { minB = bl }; if bl > maxB { maxB = bl }
                    // Quantize to 5-bit per channel so minor subpixel AA jitter hashes identically
                    h = (h ^ UInt32(r >> 3)) &* 16777619
                    h = (h ^ UInt32(g >> 3)) &* 16777619
                    h = (h ^ UInt32(bl >> 3)) &* 16777619
                }
                let isPlain = (maxR - minR <= 6) && (maxG - minG <= 6) && (maxB - minB <= 6)
                hashes.append(h)
                plains.append(isPlain)
            }
        }
        values = vals
        bandHashes = hashes
        bandPlain = plains
    }

    enum Direction { case any, down, up }
    enum Match: Equatable {
        case unchanged
        case advanceDown(shift: Int, stickyTop: Int)
        case advanceUp(shift: Int)
        case unaligned
    }

    /// Band-hashed non-plain row voting (inspired by OhMyShot) with full-row verification,
    /// sticky-header detection, and fallback exact scan.
    func match(_ next: RowSignature, direction: Direction = .any) -> Match {
        guard height == next.height, channels == next.channels, height >= 50 else { return .unaligned }
        let lastShift = height * 4 / 5
        let stationary = score(next, shift: 0, down: true, cutoff: .infinity)
        if stationary <= 0.8 { return .unchanged }
        let ceiling = min(7.5, stationary * 0.55)

        // Stage 1: O(N) non-plain band-hash voting (ignores blank white rows completely!)
        var voteDown: [Int: Int] = [:]
        var voteUp: [Int: Int] = [:]
        var index = Array(repeating: [UInt32: [Int]](), count: bandCount)
        for row in 0..<height {
            let base = row * bandCount
            for b in 0..<bandCount where !bandPlain[base + b] {
                let h = bandHashes[base + b]
                if var list = index[b][h] {
                    if list.count < 8 { list.append(row); index[b][h] = list }
                } else {
                    index[b][h] = [row]
                }
            }
        }
        for row in 0..<height {
            let base = row * bandCount
            for b in 0..<bandCount where !next.bandPlain[base + b] {
                guard let rows = index[b][next.bandHashes[base + b]] else { continue }
                for prevRow in rows {
                    let delta = prevRow - row
                    if delta >= 1 && delta <= lastShift { voteDown[delta, default: 0] += 1 }
                    else if delta <= -1 && -delta <= lastShift { voteUp[-delta, default: 0] += 1 }
                }
            }
        }

        func verifyCandidate(_ shift: Int, down: Bool) -> (score: Double, stickyTop: Int) {
            // Detect sticky header rows at top that stayed fixed while the rest moved
            let stickyTop = down ? detectStickyTop(next, shift: shift) : 0
            let v = score(next, shift: shift, down: down, cutoff: .infinity, skipTop: stickyTop)
            return (v, stickyTop)
        }

        func bestVoted(in votes: [Int: Int], down: Bool) -> (shift: Int, score: Double, stickyTop: Int)? {
            let top = votes.sorted { $0.value > $1.value }.prefix(6)
            var best: (shift: Int, score: Double, stickyTop: Int)?
            for (s, count) in top where count >= 4 {
                let (v, st) = verifyCandidate(s, down: down)
                if v < (best?.score ?? .infinity) { best = (s, v, st) }
            }
            return best
        }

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

        // Fast path: strong hash-voted match
        let votedD = bestVoted(in: voteDown, down: true)
        let votedU = bestVoted(in: voteUp, down: false)

        if direction == .down, let vd = votedD, vd.score < min(3.5, ceiling) {
            if let vu = votedU, vu.score < vd.score { return .unchanged }
            return .advanceDown(shift: vd.shift, stickyTop: vd.stickyTop)
        }
        if direction == .up, let vu = votedU, vu.score < min(3.5, ceiling) {
            if let vd = votedD, vd.score < vu.score { return .unchanged }
            return .advanceUp(shift: vu.shift)
        }
        if direction == .any {
            if let vd = votedD, vd.score < min(3.5, ceiling), vd.score <= (votedU?.score ?? .infinity) {
                return .advanceDown(shift: vd.shift, stickyTop: vd.stickyTop)
            }
            if let vu = votedU, vu.score < min(3.5, ceiling) {
                return .advanceUp(shift: vu.shift)
            }
        }

        // Fallback: exact full-row scan (handles smooth gradients or low-vote frames)
        switch direction {
        case .down:
            let d = scan(down: true)
            if d.score < 1.0, d.alt - d.score > max(0.85, d.score * 0.20) {
                return .advanceDown(shift: d.shift, stickyTop: detectStickyTop(next, shift: d.shift))
            }
            let u = scan(down: false)
            if u.score < d.score, u.score < ceiling { return .unchanged }
            guard d.score < ceiling, d.alt - d.score > max(0.85, d.score * 0.20) else { return .unaligned }
            return .advanceDown(shift: d.shift, stickyTop: detectStickyTop(next, shift: d.shift))
        case .up:
            let u = scan(down: false)
            if u.score < 1.0, u.alt - u.score > max(0.85, u.score * 0.20) { return .advanceUp(shift: u.shift) }
            let d = scan(down: true)
            if d.score < u.score, d.score < ceiling { return .unchanged }
            guard u.score < ceiling, u.alt - u.score > max(0.85, u.score * 0.20) else { return .unaligned }
            return .advanceUp(shift: u.shift)
        case .any:
            let d = scan(down: true), u = scan(down: false)
            let pick = d.score <= u.score ? d : u
            guard pick.score < ceiling, pick.alt - pick.score > max(0.85, pick.score * 0.20) else { return .unaligned }
            return d.score <= u.score ? .advanceDown(shift: d.shift, stickyTop: detectStickyTop(next, shift: d.shift)) : .advanceUp(shift: u.shift)
        }
    }

    private func detectStickyTop(_ next: RowSignature, shift: Int) -> Int {
        let maxHeader = min(height / 3, height - shift - 24)
        guard maxHeader > 8 else { return 0 }
        var sticky = 0
        var seenFixedText = false
        for row in 0..<maxHeader {
            let sameD = rowDiff(row, next, row)
            let movedD = rowDiff(row + shift, next, row)
            if sameD <= 1.5 && movedD > 6.0 {
                sticky = row + 1
                seenFixedText = true
            } else if sameD <= 1.5 && movedD <= 1.5 {
                // Plain row inside header — extend only if we already saw fixed content or next rows are fixed
                if seenFixedText { sticky = row + 1 }
            } else {
                break
            }
        }
        return seenFixedText && sticky >= 8 ? sticky : 0
    }

    private func rowDiff(_ rowA: Int, _ next: RowSignature, _ rowB: Int) -> Double {
        let a = rowA * channels, b = rowB * channels
        var diff = 0
        for c in 0..<channels { diff += abs(Int(values[a + c]) - Int(next.values[b + c])) }
        return Double(diff) / Double(max(1, channels))
    }

    private func score(_ next: RowSignature, shift: Int, down: Bool, cutoff: Double, skipTop: Int = 0) -> Double {
        let overlap = height - shift
        let topInset = max(overlap / 10, skipTop)
        let botInset = overlap / 10
        guard overlap - topInset - botInset >= 12 else { return .infinity }
        let step = max(1, (overlap - topInset - botInset) / 32)
        let rowCount = max(1, (overlap - topInset - botInset + step - 1) / step)
        let maxTotalDiff = cutoff.isFinite ? Int(cutoff * Double(rowCount * channels)) + 1 : Int.max
        var diff = 0, count = 0
        for row in Swift.stride(from: topInset, to: overlap - botInset, by: step) {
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
    private var stickyHeader: CGImage?
    private var stickyHeaderHeight = 0
    private var topStrips: [CGImage] = [], bottomStrips: [CGImage] = []
    private var last: CGImage?, signature: RowSignature?
    private var direction: RowSignature.Direction = .any
    private(set) var addedHeight = 0

    var dimensions: (width: Int, height: Int)? { last.map { ($0.width, addedHeight + $0.height) } }

    func append(_ image: CGImage) -> Progress {
        guard let next = RowSignature(image) else { return .unaligned }
        guard let prev = last, let signature else { last = image; self.signature = next; return .first }
        guard prev.width == image.width else { return .unaligned }
        switch signature.match(next, direction: direction) {
        case .unchanged: return .unchanged
        case .unaligned: return .unaligned
        case let .advanceDown(shift, stickyTop):
            let h = addedHeight + shift + image.height
            guard h <= 32768, h * image.width <= 120_000_000 else { return .limit }
            let cropY: Int
            if stickyTop > 0 && stickyTop + shift <= prev.height {
                if stickyHeader == nil {
                    stickyHeader = detach(prev.cropping(to: CGRect(x: 0, y: 0, width: prev.width, height: stickyTop)))
                    stickyHeaderHeight = stickyTop
                }
                cropY = stickyHeaderHeight
            } else {
                cropY = stickyHeaderHeight
            }
            guard cropY + shift <= prev.height,
                  let s = detach(prev.cropping(to: CGRect(x: 0, y: cropY, width: prev.width, height: shift))) else { return .unaligned }
            direction = .down
            topStrips.append(s); addedHeight += shift; self.signature = next; last = image; return .added(addedHeight)
        case let .advanceUp(shift):
            let h = addedHeight + shift + image.height
            guard h <= 32768, h * image.width <= 120_000_000 else { return .limit }
            guard let s = detach(prev.cropping(to: CGRect(x: 0, y: prev.height - shift, width: prev.width, height: shift))) else { return .unaligned }
            direction = .up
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
        let ratio: CGFloat = maxHeight.map { height > $0 ? CGFloat($0) / CGFloat(height) : 1 } ?? 1
        if topStrips.isEmpty && bottomStrips.isEmpty && ratio == 1 { return last }
        let outW = max(1, Int((CGFloat(last.width) * ratio).rounded()))
        let outH = max(1, Int((CGFloat(height) * ratio).rounded()))
        guard let ctx = makeBitmap(width: outW, height: outH) else { return nil }
        ctx.interpolationQuality = ratio < 1 ? .high : .none
        ctx.setShouldAntialias(false)
        ctx.setBlendMode(.copy)

        var pieces: [CGImage] = []
        if let stickyHeader {
            pieces.append(stickyHeader)
        }
        pieces.append(contentsOf: topStrips)
        if stickyHeaderHeight > 0, stickyHeaderHeight < last.height,
           let body = last.cropping(to: CGRect(x: 0, y: stickyHeaderHeight, width: last.width, height: last.height - stickyHeaderHeight)) {
            pieces.append(body)
        } else {
            pieces.append(last)
        }
        pieces.append(contentsOf: bottomStrips)

        var srcTop = height
        for s in pieces {
            let srcBottom = srcTop - s.height
            let dstTop = Int((CGFloat(srcTop) * ratio).rounded())
            let dstBottom = Int((CGFloat(srcBottom) * ratio).rounded())
            srcTop = srcBottom
            let dstH = dstTop - dstBottom
            guard dstH > 0 else { continue }
            ctx.draw(s, in: CGRect(x: 0, y: dstBottom, width: outW, height: dstH))
        }
        return ctx.makeImage()
    }
}

private actor ScrollAssembly {
    private let stitcher = ScrollStitcher()
    func append(_ img: CGImage) -> ScrollStitcher.Progress { stitcher.append(img) }
    func dimensions() -> (width: Int, height: Int)? { stitcher.dimensions }
    func image() -> CGImage? { stitcher.image() }
    func thumbnail() -> CGImage? { stitcher.image(maxHeight: 680) }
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
            let para = NSMutableParagraphStyle(); para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
                .foregroundColor: NSColor.white,
                .paragraphStyle: para
            ]
            let maxTextW = max(80, cutout.width - 64)
            let rect = (hint as NSString).boundingRect(with: CGSize(width: maxTextW, height: 120),
                                                       options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
            let tw = ceil(rect.width), th = ceil(rect.height)
            let pw = tw + 36, ph = th + 20
            let pr = CGRect(x: cutout.midX - pw / 2, y: cutout.midY - ph / 2, width: pw, height: ph)
            (isWarning ? NSColor(srgbRed: 0.72, green: 0.24, blue: 0.14, alpha: 0.90) : NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.86)).setFill()
            rounded(pr, 9).fill()
            NSColor.white.withAlphaComponent(0.14).setStroke(); let st = rounded(pr.insetBy(dx: 0.5, dy: 0.5), 9); st.lineWidth = 1; st.stroke()
            (hint as NSString).draw(with: CGRect(x: pr.midX - tw / 2, y: pr.midY - th / 2, width: tw, height: th),
                                    options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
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
    private var lastThumbTime: CFAbsoluteTime = 0, thumbTask: Task<Void, Never>?
    private var sampleTask: Task<Void, Never>?, globalKey: Any?, localKey: Any?, userTakeoverMonitor: Any?
    private var lastStatus = t("向上或向下滚动", "Scroll up or down")
    private static let syntheticScrollTag: Int64 = 0x474C_4E54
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
                        status.stringValue = lastStatus; scheduleThumbnail(force: true)
                    case .added:
                        stationary = 0; hasStitched = true; maskView?.hint = nil; maskView?.isWarning = false
                        if let d = await assembly.dimensions() {
                            lastStatus = t("已拼接 \(d.width) × \(d.height)", "Stitched \(d.width) × \(d.height)")
                            previewCard.meta.stringValue = "\(d.width) × \(d.height) px"
                        }
                        status.stringValue = lastStatus; scheduleThumbnail(force: false)
                    case .unchanged:
                        maskView?.isWarning = false; if hasStitched { maskView?.hint = nil }; status.stringValue = lastStatus
                        if autoEnabled { stationary += 1; if stationary > 16 { stopAuto(); status.stringValue = t("已到达底部", "Reached bottom") } }
                    case .unaligned:
                        stopAuto(); status.stringValue = t("滚太快了，往回轻滚续接", "Too fast · Scroll back slightly")
                        maskView?.isWarning = true; maskView?.hint = t("滚动过快，稍微往回滚一点即可续接，或直接完成", "Scrolled too fast — scroll back slightly to realign, or finish")
                    case .limit:
                        stopAuto(); status.stringValue = t("已达长度上限", "Max height reached"); maskView?.hint = nil; return
                    }
                    if autoEnabled { advancePage() }
                    try await Task.sleep(for: .milliseconds(35))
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
        auto.title = t("停止滚动", "Stop"); auto.symbolName = "stop.circle"; auto.activeHighlight = true
        installUserTakeoverMonitor()
        advancePage()
    }

    private func installUserTakeoverMonitor() {
        removeUserTakeoverMonitor()
        userTakeoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] e in
            if e.type == .scrollWheel, e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.syntheticScrollTag { return }
            Task { @MainActor [weak self] in
                guard let self, self.autoEnabled else { return }
                self.stopAuto()
            }
        }
    }

    private func removeUserTakeoverMonitor() {
        if let m = userTakeoverMonitor { NSEvent.removeMonitor(m); userTakeoverMonitor = nil }
    }

    private func stopAuto() {
        removeUserTakeoverMonitor()
        autoEnabled = false; auto.title = t("自动滚动", "Auto Scroll"); auto.symbolName = "arrow.down.circle"; auto.activeHighlight = false
    }
    private func advancePage() {
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Int32(min(64, max(32, region.height / 7))), wheel2: 0, wheel3: 0)
        e?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticScrollTag)
        e?.location = CGPoint(x: region.midX, y: region.midY); e?.post(tap: .cghidEventTap)
    }
    private func scheduleThumbnail(force: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        guard force || now - lastThumbTime >= 0.14 else { return }
        lastThumbTime = now
        thumbTask?.cancel()
        thumbTask = Task { @MainActor [weak self] in
            guard let self, let img = await self.assembly.thumbnail(), !self.ended, !Task.isCancelled else { return }
            self.previewCard.imageView.image = NSImage(cgImage: img, size: CGSize(width: img.width, height: img.height))
        }
    }
    private func export(save: Bool, edit: Bool = false) {
        guard !finishing, copy.isEnabled else { return }
        finishing = true; sampleTask?.cancel(); thumbTask?.cancel(); copy.isEnabled = false; self.save.isEnabled = false; self.edit.isEnabled = false
        Task { if let img = await assembly.image() { close(edit ? .edit(img) : .ready(img, save)) } else { close(.failed(CaptureError.output)) } }
    }
    private func close(_ completion: Completion) {
        guard !ended else { return }; ended = true; sampleTask?.cancel(); thumbTask?.cancel(); removeUserTakeoverMonitor()
        if let globalKey { NSEvent.removeMonitor(globalKey); self.globalKey = nil }
        if let localKey { NSEvent.removeMonitor(localKey); self.localKey = nil }
        maskPanel?.orderOut(nil); panel.orderOut(nil); previewPanel.orderOut(nil); onFinish(completion)
    }
}
