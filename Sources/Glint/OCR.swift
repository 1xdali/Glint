import AppKit
import CoreImage
import Vision

struct OCRBlock: Equatable, Sendable {
    /// Normalized bounding box in top-left origin coordinates (0...1 × 0...1).
    let box: CGRect
    /// Paragraph text joined into a single clean line.
    let text: String
    /// Original line-broken text before paragraph joining.
    let rawText: String
}

struct OCRDocument: Equatable, Sendable {
    let blocks: [OCRBlock]
    let fullText: String
    let joinedText: String
}

private struct RawOCRLine {
    /// Top-left normalized coordinates (0...1).
    var box: CGRect
    var text: String
    var confidence: Float
}

enum TextRecognition {
    private static let ambiguousStrokes: Set<Character> = ["一", "丨", "二", "十", "卜", "口", "工", "ー", "エ", "ト", "ロ"]

    static func read(_ image: CGImage) async throws -> String {
        try await analyze(image).fullText
    }

    static func analyze(_ image: CGImage) async throws -> OCRDocument {
        try await Task.detached(priority: .userInitiated) {
            var lines = try recognizeMultistage(image)

            // Low-confidence / empty fallback: boost contrast slightly and retry once
            let avgConf = lines.isEmpty ? 0 : lines.reduce(Float(0)) { $0 + $1.confidence } / Float(lines.count)
            if lines.isEmpty || avgConf < 0.45 {
                if let boosted = enhanceContrast(image),
                   let retry = try? recognizeMultistage(boosted), !retry.isEmpty {
                    let retryConf = retry.reduce(Float(0)) { $0 + $1.confidence } / Float(retry.count)
                    if lines.isEmpty || retryConf > avgConf + 0.08 {
                        lines = retry
                    }
                }
            }

            // Also detect QR / barcodes (zero-dependency native Vision)
            let barcodes = detectBarcodes(in: image)
            for code in barcodes where !lines.contains(where: { $0.text.contains(code.text) }) {
                lines.append(code)
            }

            guard !lines.isEmpty else { throw CaptureError.emptyText }
            return assembleDocument(from: lines)
        }.value
    }

    private static func recognizeMultistage(_ image: CGImage) throws -> [RawOCRLine] {
        // Tall images (e.g. scrolling captures): split into overlapping horizontal bands
        // so Vision does not aggressively downscale and lose small text.
        if image.height > 2400 {
            return try recognizeBanded(image)
        }
        return try recognizeSingle(image)
    }

    private static func recognizeBanded(_ image: CGImage) throws -> [RawOCRLine] {
        let bandH = 1600, overlap = 160
        let totalH = CGFloat(image.height)
        var all: [RawOCRLine] = []
        var y = 0
        while y < image.height {
            let h = min(bandH, image.height - y)
            let cropRect = CGRect(x: 0, y: y, width: image.width, height: h)
            if let slice = image.cropping(to: cropRect) {
                let sliceLines = try recognizeSingle(slice)
                for var line in sliceLines {
                    let mappedY = (CGFloat(y) + line.box.minY * CGFloat(h)) / totalH
                    let mappedH = (line.box.height * CGFloat(h)) / totalH
                    line.box = CGRect(x: line.box.minX, y: mappedY, width: line.box.width, height: mappedH)
                    // Deduplicate lines captured twice in the overlap strip
                    let isDup = all.contains { existing in
                        abs(existing.box.midY - line.box.midY) < max(existing.box.height, line.box.height) * 0.55
                            && abs(existing.box.midX - line.box.midX) < 0.15
                            && (existing.text == line.text || existing.text.contains(line.text) || line.text.contains(existing.text))
                    }
                    if !isDup { all.append(line) }
                }
            }
            if y + h >= image.height { break }
            y += bandH - overlap
        }
        return all
    }

    private static func recognizeSingle(_ image: CGImage) throws -> [RawOCRLine] {
        // Upscale small crops (e.g. a single line of small UI text) 2x with padding so Vision keeps edge glyphs sharp
        let small = min(image.width, image.height) < 320 || (image.width * image.height) < 180_000
        let padPx = small ? 24 : 0
        let scale = small ? 2 : 1
        let workImage: CGImage
        let padNormX: CGFloat, padNormY: CGFloat, contentNormW: CGFloat, contentNormH: CGFloat
        if small, let prepped = prepareSmallImage(image, scale: scale, pad: padPx) {
            workImage = prepped
            padNormX = CGFloat(padPx) / CGFloat(prepped.width)
            padNormY = CGFloat(padPx) / CGFloat(prepped.height)
            contentNormW = CGFloat(image.width * scale) / CGFloat(prepped.width)
            contentNormH = CGFloat(image.height * scale) / CGFloat(prepped.height)
        } else {
            workImage = image
            padNormX = 0; padNormY = 0; contentNormW = 1; contentNormH = 1
        }

        func unmap(_ box: CGRect) -> CGRect {
            let x = max(0, min(1, (box.minX - padNormX) / contentNormW))
            let y = max(0, min(1, (box.minY - padNormY) / contentNormH))
            let maxX = max(x, min(1, (box.maxX - padNormX) / contentNormW))
            let maxY = max(y, min(1, (box.maxY - padNormY) / contentNormH))
            return CGRect(x: x, y: y, width: maxX - x, height: maxY - y)
        }

        // Primary pass: Revision 3 + CJK & English + automatic language detection
        var primary = try performVision(workImage, languages: ["zh-Hans", "zh-Hant", "en-US"], autoDetect: true)
            .map { RawOCRLine(box: unmap($0.box), text: $0.text, confidence: $0.confidence) }

        // English/code companion pass: if almost no real CJK characters were detected (ignoring ASCII-like strokes),
        // re-run with pure English model so code, terminal output, and symbols are not mangled by the CJK model.
        let allChars = primary.flatMap(\.text)
        let realCJK = allChars.filter { ch in
            !ambiguousStrokes.contains(ch) && ch.unicodeScalars.contains(where: { isCJK($0) })
        }.count
        if !allChars.isEmpty && realCJK <= 1 {
            let enPass = try performVision(workImage, languages: ["en-US"], autoDetect: false)
                .map { RawOCRLine(box: unmap($0.box), text: $0.text, confidence: $0.confidence) }
            if !enPass.isEmpty {
                let pConf = primary.reduce(Float(0)) { $0 + $1.confidence } / Float(max(1, primary.count))
                let eConf = enPass.reduce(Float(0)) { $0 + $1.confidence } / Float(max(1, enPass.count))
                if eConf >= pConf - 0.05 { primary = enPass }
            }
        }
        return primary
    }

    private static func performVision(_ image: CGImage, languages: [String], autoDetect: Bool) throws -> [RawOCRLine] {
        let req = VNRecognizeTextRequest()
        req.revision = VNRecognizeTextRequestRevision3
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.automaticallyDetectsLanguage = autoDetect
        let supported = try req.supportedRecognitionLanguages()
        let picked = languages.filter { supported.contains($0) }
        if !picked.isEmpty { req.recognitionLanguages = picked }
        try VNImageRequestHandler(cgImage: image).perform([req])
        return (req.results ?? []).compactMap { obs in
            guard let cand = obs.topCandidates(1).first else { return nil }
            let trimmed = cand.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            // Convert Vision bottom-left normalized box to top-left normalized box
            let b = obs.boundingBox
            let topLeft = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
            return RawOCRLine(box: topLeft, text: trimmed, confidence: cand.confidence)
        }
    }

    private static func detectBarcodes(in image: CGImage) -> [RawOCRLine] {
        let req = VNDetectBarcodesRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([req])) != nil else { return [] }
        return (req.results ?? []).compactMap { obs in
            guard let payload = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !payload.isEmpty else { return nil }
            let b = obs.boundingBox
            return RawOCRLine(box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), text: payload, confidence: 1.0)
        }
    }

    private static func prepareSmallImage(_ image: CGImage, scale: Int, pad: Int) -> CGImage? {
        let outW = image.width * scale + pad * 2
        let outH = image.height * scale + pad * 2
        guard let ctx = makeBitmap(width: outW, height: outH) else { return nil }
        // Fill border with neutral light background matching corner pixel
        let bg = sampleCornerColor(image) ?? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        ctx.setFillColor(bg)
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: pad, y: pad, width: image.width * scale, height: image.height * scale))
        return ctx.makeImage()
    }

    private static func sampleCornerColor(_ image: CGImage) -> CGColor? {
        guard let ctx = makeBitmap(width: 1, height: 1), let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self),
              let corner = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return nil }
        ctx.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGColor(srgbRed: CGFloat(ptr[0]) / 255, green: CGFloat(ptr[1]) / 255, blue: CGFloat(ptr[2]) / 255, alpha: 1)
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    private static func enhanceContrast(_ image: CGImage) -> CGImage? {
        let ci = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(1.35, forKey: kCIInputContrastKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        guard let out = filter.outputImage else { return nil }
        return ciContext.createCGImage(out, from: out.extent)
    }

    /// Groups Vision lines by reading order (same-row merging, then paragraph clustering)
    /// so multi-line paragraphs become single clickable blocks joined into one clean line.
    private static func assembleDocument(from rawLines: [RawOCRLine]) -> OCRDocument {
        // 1. Sort top-to-bottom and group fragments on the same horizontal row
        let sorted = rawLines.sorted { a, b in
            if abs(a.box.midY - b.box.midY) < min(a.box.height, b.box.height) * 0.5 {
                return a.box.minX < b.box.minX
            }
            return a.box.midY < b.box.midY
        }
        var rows: [[RawOCRLine]] = []
        for line in sorted {
            if let lastIdx = rows.indices.last, let anchor = rows[lastIdx].first {
                let overlapY = min(anchor.box.maxY, line.box.maxY) - max(anchor.box.minY, line.box.minY)
                let minH = max(0.001, min(anchor.box.height, line.box.height))
                if overlapY / minH > 0.5 {
                    rows[lastIdx].append(line)
                    continue
                }
            }
            rows.append([line])
        }

        // Merge fragments within each row from left to right (splitting wide column gaps into separate lines)
        var mergedLines: [RawOCRLine] = []
        for row in rows {
            let ordered = row.sorted { $0.box.minX < $1.box.minX }
            var current: RawOCRLine?
            for seg in ordered {
                if var cur = current {
                    let gap = seg.box.minX - cur.box.maxX
                    let threshold = max(0.04, cur.box.height * 2.2)
                    if gap <= threshold {
                        let sep = (isCJK(cur.text.unicodeScalars.last) && isCJK(seg.text.unicodeScalars.first)) ? "" : " "
                        cur.text += sep + seg.text
                        cur.box = cur.box.union(seg.box)
                        cur.confidence = min(cur.confidence, seg.confidence)
                        current = cur
                    } else {
                        mergedLines.append(cur)
                        current = seg
                    }
                } else {
                    current = seg
                }
            }
            if let cur = current { mergedLines.append(cur) }
        }

        // 2. Cluster vertically adjacent wrapped lines of the SAME paragraph into a single OCRBlock.
        // Split cleanly on list bullets, numbered items, headings (size change), indentation shifts,
        // short preceding lines (paragraph/heading end), or paragraph-sized vertical gaps.
        var clusters: [[RawOCRLine]] = []
        for line in mergedLines {
            var matchedIndex: Int?
            if !startsNewBlock(line.text) {
                for i in clusters.indices.reversed() {
                    guard let prev = clusters[i].last else { continue }
                    let refH = max(0.005, min(prev.box.height, line.box.height))
                    let vGap = line.box.minY - prev.box.maxY
                    // Wrapped lines inside the same paragraph have tight leading (<= 0.58 * lineHeight)
                    guard vGap >= -refH * 0.30 && vGap <= refH * 0.58 else { continue }
                    // Different font size (e.g. heading vs body) -> separate block
                    let heightRatio = max(prev.box.height, line.box.height) / refH
                    guard heightRatio <= 1.28 else { continue }
                    // Previous line ended with a colon or ended much shorter than the current line -> likely heading or paragraph end
                    if prev.text.hasSuffix(":") || prev.text.hasSuffix("：") { continue }
                    if prev.box.maxX < line.box.maxX - refH * 4.5 { continue }
                    // Left edge must align cleanly (allowing hanging bullet indent up to ~2.2 * lineHeight)
                    let leftDelta = abs(prev.box.minX - line.box.minX)
                    let hangingBullet = clusters[i].count == 1 && startsNewBlock(prev.text)
                        && line.box.minX >= prev.box.minX - refH * 0.5
                        && line.box.minX <= prev.box.minX + refH * 2.5
                    let hOverlap = min(prev.box.maxX, line.box.maxX) - max(prev.box.minX, line.box.minX)
                    let minW = max(0.01, min(prev.box.width, line.box.width))
                    if leftDelta <= max(0.02, refH * 1.1) || hangingBullet {
                        if hOverlap / minW > 0.30 {
                            matchedIndex = i
                            break
                        }
                    }
                }
            }
            if let idx = matchedIndex {
                clusters[idx].append(line)
            } else {
                clusters.append([line])
            }
        }

        let blocks: [OCRBlock] = clusters.map { cluster in
            let unionBox = cluster.dropFirst().reduce(cluster[0].box) { $0.union($1.box) }
            let raw = cluster.map(\.text).joined(separator: "\n")
            let singleLine = joinLines(raw)
            return OCRBlock(box: unionBox, text: singleLine, rawText: raw)
        }
        let full = blocks.map(\.rawText).joined(separator: "\n")
        let joined = blocks.map(\.text).joined(separator: "\n")
        return OCRDocument(blocks: blocks, fullText: full, joinedText: joined)
    }

    /// Shottr-style smart line joining: collapses wrapped lines into clean paragraphs
    /// (no extra spaces between CJK characters, single space between Latin/digit tokens).
    static func joinLines(_ text: String) -> String {
        let rawLines = text.components(separatedBy: .newlines)
        var paragraphs: [String] = []
        var current = ""
        for raw in rawLines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current); current = "" }
                continue
            }
            if current.isEmpty {
                current = line
            } else {
                let needsSpace = !(isCJK(current.unicodeScalars.last) || isCJK(line.unicodeScalars.first))
                current += needsSpace ? " " + line : line
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.joined(separator: "\n\n")
    }

    static func firstURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first {
            let scheme = $0.scheme?.lowercased()
            return scheme == "http" || scheme == "https"
        }
    }

    static func startsNewBlock(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard let first = s.first else { return false }
        if "•·▪▫◦‣⁃-–—*✓✔✘✗→▶▸#".contains(first) {
            if first == "-" || first == "*" || first == "#" {
                return s.dropFirst().first == " "
            }
            return true
        }
        // Numbered list or heading: "1. ", "1、", "(1)", "（1）", "一、"
        let chars = Array(s.prefix(4))
        if chars.count >= 2, chars[0].isNumber {
            if chars[1] == "." || chars[1] == "、" || chars[1] == ")" || chars[1] == "）" { return true }
            if chars.count >= 3, chars[1].isNumber, (chars[2] == "." || chars[2] == "、" || chars[2] == ")" || chars[2] == "）") { return true }
        }
        if (first == "(" || first == "（"), chars.count >= 3, chars[1].isNumber { return true }
        if "一二三四五六七八九十".contains(first), chars.count >= 2, (chars[1] == "、" || chars[1] == ".") { return true }
        return false
    }

    private static func isCJK(_ scalar: Unicode.Scalar?) -> Bool {
        guard let v = scalar?.value else { return false }
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
            || (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v)
    }
}

private final class OCRKeyWindow: NSWindow {
    var onReturn: () -> Void = {}
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.keyCode == 36 || event.keyCode == 76 {
            onReturn()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close(); return }
        if event.keyCode == 36 || event.keyCode == 76 { onReturn(); return }
        super.keyDown(with: event)
    }
}

private final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class OCRSurfaceView: NSView {
    enum Tone { case chrome, sheet, footer }
    let tone: Tone
    let topHairline: Bool
    let bottomHairline: Bool
    override var isFlipped: Bool { true }

    init(frame: CGRect = .zero, tone: Tone, topHairline: Bool = false, bottomHairline: Bool = false) {
        self.tone = tone
        self.topHairline = topHairline
        self.bottomHairline = bottomHairline
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let bg: NSColor
        switch tone {
        case .chrome:
            bg = dark ? NSColor(srgbRed: 0.098, green: 0.102, blue: 0.114, alpha: 1)
                      : NSColor(srgbRed: 0.988, green: 0.989, blue: 0.992, alpha: 1)
        case .sheet:
            bg = dark ? NSColor(srgbRed: 0.108, green: 0.112, blue: 0.125, alpha: 1)
                      : NSColor.white
        case .footer:
            bg = dark ? NSColor(srgbRed: 0.086, green: 0.090, blue: 0.102, alpha: 1)
                      : NSColor(srgbRed: 0.978, green: 0.980, blue: 0.984, alpha: 1)
        }
        bg.setFill()
        bounds.fill()

        let line = dark ? NSColor.white.withAlphaComponent(0.085) : NSColor.black.withAlphaComponent(0.075)
        line.setFill()
        if topHairline { CGRect(x: 0, y: 0, width: bounds.width, height: 0.5).fill() }
        if bottomHairline { CGRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5).fill() }
    }
}

private final class OCRPrimaryButton: HoverView {
    var title: String { didSet { needsDisplay = true } }
    var onClick: () -> Void = {}
    private var pressed = false

    init(title: String) {
        self.title = title
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        pressed = true; needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false; needsDisplay = true
        if inside { onClick() }
    }
    override func mouseExited(with event: NSEvent) {
        pressed = false
        super.mouseExited(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let base = dark ? frameBlue : glintBlue
        let path = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 8)

        let topColor: NSColor
        let bottomColor: NSColor
        if pressed {
            topColor = base.blended(withFraction: 0.14, of: .black) ?? base
            bottomColor = base.blended(withFraction: 0.22, of: .black) ?? base
        } else if hover {
            topColor = base.blended(withFraction: 0.12, of: .white) ?? base
            bottomColor = base.blended(withFraction: 0.04, of: .black) ?? base
        } else {
            topColor = base.blended(withFraction: 0.06, of: .white) ?? base
            bottomColor = base.blended(withFraction: 0.08, of: .black) ?? base
        }
        if let grad = NSGradient(starting: topColor, ending: bottomColor) {
            grad.draw(in: path, angle: 90)
        } else {
            base.setFill(); path.fill()
        }

        // Crisp subtle top specular rim
        NSColor.white.withAlphaComponent(dark ? 0.18 : 0.22).setStroke()
        path.lineWidth = 0.75; path.stroke()

        let fg: NSColor = base.isLight ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1) : .white
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: fg
        ]
        let tNS = title as NSString
        let tSz = tNS.size(withAttributes: titleAttrs)
        let iconSize: CGFloat = 12
        let gap: CGFloat = 6
        let totalW = iconSize + gap + tSz.width
        let startX = ((bounds.width - totalW) / 2).rounded()

        if let img = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            let tinted = img.withSymbolConfiguration(cfg) ?? img
            tinted.isTemplate = true
            let rect = CGRect(x: startX, y: ((bounds.height - iconSize) / 2).rounded(), width: iconSize, height: iconSize)
            if let cg = tinted.cgImage(forProposedRect: nil, context: nil, hints: nil), let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.clip(to: rect, mask: cg)
                fg.withAlphaComponent(0.92).setFill()
                ctx.fill(rect)
                ctx.restoreGState()
            }
        }
        tNS.draw(at: CGPoint(x: startX + iconSize + gap, y: ((bounds.height - tSz.height) / 2).rounded()), withAttributes: titleAttrs)
    }
}

private final class OCRSubtleButton: HoverView {
    var title: String { didSet { needsDisplay = true } }
    var symbol: String?
    var bordered: Bool
    var active: Bool = false { didSet { needsDisplay = true } }
    var onClick: () -> Void = {}

    init(title: String, symbol: String? = nil, bordered: Bool = true) {
        self.title = title
        self.symbol = symbol
        self.bordered = bordered
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let path = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bordered ? 7 : 5.5)

        if bordered {
            let fill: NSColor
            if active {
                fill = dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.075)
            } else if hover {
                fill = dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.04)
            } else {
                fill = dark ? NSColor.white.withAlphaComponent(0.04) : NSColor.white
            }
            fill.setFill(); path.fill()
            let stroke = active
                ? (dark ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.18))
                : (dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.10))
            stroke.setStroke(); path.lineWidth = 0.8; path.stroke()
        } else if hover {
            (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.055)).setFill()
            path.fill()
        }

        let fg: NSColor = (bordered || active || hover) ? .labelColor : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bordered ? 11.5 : 11, weight: .medium),
            .foregroundColor: fg
        ]
        let tNS = title as NSString
        let tSz = tNS.size(withAttributes: attrs)
        let iconSize: CGFloat = symbol != nil ? 11 : 0
        let gap: CGFloat = symbol != nil ? 4.5 : 0
        let totalW = iconSize + gap + tSz.width
        let startX = ((bounds.width - totalW) / 2).rounded()

        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: bordered ? 10.5 : 9.5, weight: .medium)
            let tinted = img.withSymbolConfiguration(cfg) ?? img
            tinted.isTemplate = true
            let rect = CGRect(x: startX, y: ((bounds.height - iconSize) / 2).rounded(), width: iconSize, height: iconSize)
            if let cg = tinted.cgImage(forProposedRect: nil, context: nil, hints: nil), let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.clip(to: rect, mask: cg)
                fg.withAlphaComponent(0.75).setFill()
                ctx.fill(rect)
                ctx.restoreGState()
            }
        }
        tNS.draw(at: CGPoint(x: startX + iconSize + gap, y: ((bounds.height - tSz.height) / 2).rounded()), withAttributes: attrs)
    }
}

private final class OCRKeycapHintsView: NSView {
    override var isFlipped: Bool { true }
    var hints: [(keys: [String], label: String)] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let keyBg = dark ? NSColor.white.withAlphaComponent(0.07) : NSColor.black.withAlphaComponent(0.045)
        let keyBorder = dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.09)
        let keyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let lblAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]

        var x: CGFloat = 0
        for (i, item) in hints.enumerated() {
            if i > 0 { x += 14 }
            for (kIdx, key) in item.keys.enumerated() {
                if kIdx > 0 { x += 3 }
                let kNS = key as NSString
                let kSz = kNS.size(withAttributes: keyAttrs)
                let capH: CGFloat = 18
                let capW = max(18, kSz.width + 9)
                let capRect = CGRect(x: x, y: ((bounds.height - capH) / 2).rounded(), width: capW, height: capH)
                let capPath = rounded(capRect, 4.5)
                keyBg.setFill(); capPath.fill()
                keyBorder.setStroke(); capPath.lineWidth = 0.7; capPath.stroke()
                kNS.draw(at: CGPoint(x: capRect.midX - kSz.width / 2, y: capRect.midY - kSz.height / 2), withAttributes: keyAttrs)
                x += capW
            }
            x += 5

            let lNS = item.label as NSString
            let lSz = lNS.size(withAttributes: lblAttrs)
            lNS.draw(at: CGPoint(x: x, y: ((bounds.height - lSz.height) / 2).rounded()), withAttributes: lblAttrs)
            x += lSz.width
        }
    }
}

private final class OCRModeSegmentPill: HoverView {
    var showingVisual: Bool
    var onSelect: (Bool) -> Void = { _ in }

    init(showingVisual: Bool) {
        self.showingVisual = showingVisual
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        let pickVisual = convert(event.locationInWindow, from: nil).x < bounds.midX
        guard pickVisual != showingVisual else { return }
        showingVisual = pickVisual
        needsDisplay = true
        onSelect(pickVisual)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shell = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        (dark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.045)).setFill(); shell.fill()
        (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)).setStroke()
        shell.lineWidth = 0.75; shell.stroke()

        let segW = (bounds.width - 4) / 2
        let activeX: CGFloat = showingVisual ? 2 : 2 + segW
        let thumbRect = CGRect(x: activeX, y: 2, width: segW, height: bounds.height - 4)
        let thumb = rounded(thumbRect, 5.5)
        if let ctx = NSGraphicsContext.current?.cgContext, !dark {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 2, color: NSColor.black.withAlphaComponent(0.08).cgColor)
            NSColor.white.setFill(); thumb.fill()
            ctx.restoreGState()
        } else {
            (dark ? NSColor.white.withAlphaComponent(0.15) : .white).setFill(); thumb.fill()
        }

        let titles = [t("点选", "Pick"), t("纯文本", "Text")]
        for (i, label) in titles.enumerated() {
            let active = (i == 0 && showingVisual) || (i == 1 && !showingVisual)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: active ? .medium : .regular),
                .foregroundColor: active ? NSColor.labelColor : NSColor.secondaryLabelColor
            ]
            let txt = label as NSString
            let sz = txt.size(withAttributes: attrs)
            txt.draw(at: CGPoint(x: 2 + CGFloat(i) * segW + (segW - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        }
    }
}

/// Interactive visual OCR canvas: edge-to-edge Figma/Linear studio stage with subtle dot grid,
/// elevated source screenshot, and whisper-quiet clickable paragraph highlights.
private final class OCRVisualCanvasView: HoverView {
    private let image: CGImage
    let blocks: [OCRBlock]
    private(set) var selectedOrder: [Int] = []
    private var hoveredIndex: Int?
    private var moveTracking: NSTrackingArea?
    private var imageRect: CGRect = .zero
    private var blockRects: [CGRect] = []
    private var cachedBackdrop: CGImage?
    private var cachedBackdropKey: (w: Int, h: Int, scale: Int, dark: Bool)?
    var onBlockToggled: (Int, Bool) -> Void = { _, _ in }
    var onCleared: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }

    init(image: CGImage, blocks: [OCRBlock]) {
        self.image = image
        self.blocks = blocks
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func clearSelection() {
        guard !selectedOrder.isEmpty else { return }
        selectedOrder.removeAll()
        needsDisplay = true
        onCleared()
    }

    var selectedText: String {
        selectedOrder.compactMap { blocks.indices.contains($0) ? blocks[$0].text : nil }.joined(separator: "\n")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let moveTracking { removeTrackingArea(moveTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        moveTracking = area
    }

    func toggleBlock(at index: Int) {
        guard blocks.indices.contains(index) else { return }
        let added: Bool
        if let existing = selectedOrder.firstIndex(of: index) {
            selectedOrder.remove(at: existing)
            added = false
        } else {
            selectedOrder.append(index)
            added = true
        }
        needsDisplay = true
        onBlockToggled(index, added)
    }

    override func layout() {
        super.layout()
        recomputeRects()
    }

    private func recomputeRects() {
        let padX: CGFloat = 24, padY: CGFloat = 20
        let avail = bounds.insetBy(dx: padX, dy: padY)
        guard avail.width > 10, avail.height > 10, image.width > 0, image.height > 0 else {
            imageRect = .zero; blockRects = []; return
        }
        let imgW = CGFloat(image.width), imgH = CGFloat(image.height)
        let scale = min(avail.width / imgW, avail.height / imgH)
        let w = (imgW * scale).rounded(), h = (imgH * scale).rounded()
        imageRect = CGRect(x: (avail.midX - w / 2).rounded(), y: (avail.midY - h / 2).rounded(), width: w, height: h)
        blockRects = blocks.map { b in
            let r = CGRect(
                x: imageRect.minX + b.box.minX * imageRect.width,
                y: imageRect.minY + b.box.minY * imageRect.height,
                width: max(24, b.box.width * imageRect.width),
                height: max(18, b.box.height * imageRect.height)
            )
            return r.insetBy(dx: -4, dy: -2.5).intersection(imageRect.insetBy(dx: -2, dy: -2))
        }
    }

    private func hitBlock(at p: CGPoint) -> Int? {
        for i in blockRects.indices.reversed() where blockRects[i].contains(p) { return i }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let idx = hitBlock(at: convert(event.locationInWindow, from: nil))
        if idx != hoveredIndex {
            hoveredIndex = idx
            needsDisplay = true
            (idx != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if hoveredIndex != nil {
            hoveredIndex = nil
            needsDisplay = true
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        guard let idx = hitBlock(at: p) else { return }
        toggleBlock(at: idx)
    }

    override func rightMouseDown(with event: NSEvent) {
        clearSelection()
    }

    private func backdropImage(dark: Bool) -> CGImage? {
        let scale = max(1, Int((window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2).rounded()))
        let pw = Int(bounds.width.rounded()) * scale
        let ph = Int(bounds.height.rounded()) * scale
        guard pw > 0, ph > 0 else { return nil }
        if let cachedBackdrop, let k = cachedBackdropKey, k.w == pw && k.h == ph && k.scale == scale && k.dark == dark {
            return cachedBackdrop
        }
        guard let bctx = makeBitmap(width: pw, height: ph) else { return nil }
        bctx.translateBy(x: 0, y: CGFloat(ph))
        bctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        let prev = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bctx, flipped: true)
        defer { NSGraphicsContext.current = prev }

        // Edge-to-edge architectural matte studio stage (no outer box border)
        let stageBg = dark ? NSColor(srgbRed: 0.068, green: 0.072, blue: 0.084, alpha: 1)
                           : NSColor(srgbRed: 0.955, green: 0.958, blue: 0.966, alpha: 1)
        stageBg.setFill()
        bounds.fill()

        // Whisper-quiet Figma/Linear 16pt studio dot grid (rendered once per resize/theme)
        let dotColor = dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.black.withAlphaComponent(0.055)
        bctx.setFillColor(dotColor.cgColor)
        let step: CGFloat = 16
        var y: CGFloat = 8
        while y < bounds.height {
            var x: CGFloat = 8
            while x < bounds.width {
                bctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                x += step
            }
            y += step
        }

        // Soft multi-layered ambient elevation behind the screenshot
        bctx.saveGState()
        bctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24,
                       color: NSColor.black.withAlphaComponent(dark ? 0.50 : 0.10).cgColor)
        NSColor.white.setFill()
        rounded(imageRect, 10).fill()
        bctx.restoreGState()

        bctx.saveGState()
        bctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3,
                       color: NSColor.black.withAlphaComponent(dark ? 0.30 : 0.07).cgColor)
        NSColor.white.setFill()
        rounded(imageRect, 10).fill()
        bctx.restoreGState()

        // Crisp full-clarity source screenshot
        bctx.saveGState()
        let clip = CGPath(roundedRect: imageRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        bctx.addPath(clip); bctx.clip()
        bctx.interpolationQuality = .high
        drawTopDown(image, in: bctx, rect: imageRect)
        bctx.restoreGState()

        let imgBorder = rounded(imageRect.insetBy(dx: 0.5, dy: 0.5), 10)
        (dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).setStroke()
        imgBorder.lineWidth = 0.75; imgBorder.stroke()

        let rendered = bctx.makeImage()
        cachedBackdrop = rendered
        cachedBackdropKey = (pw, ph, scale, dark)
        return rendered
    }

    override func draw(_ dirtyRect: NSRect) {
        if blockRects.count != blocks.count { recomputeRects() }
        guard let ctx = NSGraphicsContext.current?.cgContext, !imageRect.isEmpty else { return }

        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue

        if let backdrop = backdropImage(dark: dark) {
            drawTopDown(backdrop, in: ctx, rect: bounds)
        }

        // Editorial paragraph highlights: whisper-quiet idle, refined indigo hover/select
        for (i, rect) in blockRects.enumerated() {
            let order = selectedOrder.firstIndex(of: i).map { $0 + 1 }
            let isHovered = hoveredIndex == i
            let cardPath = rounded(rect, 5)

            if order != nil {
                accent.withAlphaComponent(dark ? 0.18 : 0.095).setFill(); cardPath.fill()
                accent.withAlphaComponent(0.88).setStroke(); cardPath.lineWidth = 1.25; cardPath.stroke()
            } else if isHovered {
                accent.withAlphaComponent(dark ? 0.12 : 0.065).setFill(); cardPath.fill()
                accent.withAlphaComponent(0.48).setStroke(); cardPath.lineWidth = 1.0; cardPath.stroke()
            } else {
                (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.065)).setStroke()
                cardPath.lineWidth = 0.75; cardPath.stroke()
            }

            if let order {
                let d: CGFloat = 17
                // Anchor badge outside top-left of text rect so it never covers the first glyph
                let bx = max(bounds.minX + 6, rect.minX - 11)
                let by = max(bounds.minY + 6, rect.minY - 8)
                let badgeRect = CGRect(x: bx, y: by, width: d, height: d)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: NSColor.black.withAlphaComponent(0.22).cgColor)
                accent.setFill(); NSBezierPath(ovalIn: badgeRect).fill()
                ctx.restoreGState()
                NSColor.white.withAlphaComponent(0.95).setStroke()
                let ring = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.25; ring.stroke()
                let numAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold),
                    .foregroundColor: NSColor.white
                ]
                let ns = "\(order)" as NSString
                let sz = ns.size(withAttributes: numAttrs)
                ns.draw(at: CGPoint(x: badgeRect.midX - sz.width / 2, y: badgeRect.midY - sz.height / 2), withAttributes: numAttrs)
            }
        }
    }
}

private final class OCRSplitContainer: NSView {
    let topView: NSView
    let bottomView: NSView
    var onLayoutBottom: (CGRect) -> Void = { _ in }
    override var isFlipped: Bool { true }

    init(frame: CGRect, topView: NSView, bottomView: NSView) {
        self.topView = topView
        self.bottomView = bottomView
        super.init(frame: frame)
        addSubview(topView)
        addSubview(bottomView)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let availH = max(120, bounds.height)
        let bottomH = max(128, min(230, (availH * 0.37).rounded()))
        let topH = max(120, availH - bottomH)
        topView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: topH)
        bottomView.frame = CGRect(x: 0, y: topH, width: bounds.width, height: bottomH)
        onLayoutBottom(bottomView.bounds)
    }
}

@MainActor
final class OCRWindow: NSObject, NSTextViewDelegate {
    let window: NSWindow, content: NSView, value: String
    private let document: OCRDocument
    private let visualCanvas: OCRVisualCanvasView?
    private let visualContainer: NSView?
    private let previewDrawer: OCRSurfaceView
    let previewScrollView: NSScrollView
    let previewTextView: NSTextView
    private let previewPlaceholder: PassThroughLabel
    private let drawerStatusDot: NSView
    private let drawerStatusLabel: NSTextField
    private let clearButton: OCRSubtleButton
    private let textSheet: OCRSurfaceView
    private let textMetaLabel: NSTextField
    let textView: NSTextView
    private let modePill: OCRModeSegmentPill?
    private let joinButton: OCRSubtleButton
    private var linkButton: OCRSubtleButton?
    private let keycapHints: OCRKeycapHintsView
    private let copyButton: OCRPrimaryButton
    private var showingVisual: Bool
    private var joined = false
    private var previewEditedManually = false
    private var textEditedManually = false
    private let detectedURL: URL?
    var onCopied: () -> Void = {}

    var currentText: String {
        if showingVisual {
            let edited = previewTextView.string
            if !edited.isEmpty { return edited }
            if let visualCanvas, !visualCanvas.selectedOrder.isEmpty { return visualCanvas.selectedText }
            return value
        }
        return textView.string
    }

    convenience init(text: String) {
        let doc = OCRDocument(blocks: [], fullText: text, joinedText: TextRecognition.joinLines(text))
        self.init(image: nil, document: doc)
    }

    init(image: CGImage?, document: OCRDocument) {
        self.document = document
        value = document.fullText
        detectedURL = TextRecognition.firstURL(in: document.joinedText)
        let hasVisual = image != nil && !document.blocks.isEmpty
        showingVisual = hasVisual

        let headerH: CGFloat = 38
        let footerH: CGFloat = 48
        let drawerHeaderH: CGFloat = 30
        let winSize: CGSize
        if let image, hasVisual {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let screenVis = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let backingScale = max(1, screen?.backingScaleFactor ?? 2)
            let logicalW = CGFloat(image.width) / backingScale
            let logicalH = CGFloat(image.height) / backingScale
            let maxW = min(900, screenVis.width - 100)
            let maxImgH = min(500, (screenVis.height - 220) * 0.60)
            let fit = min(1, maxW / max(1, logicalW), maxImgH / max(1, logicalH))
            let winW = max(460, min(maxW, (logicalW * fit).rounded() + 48))
            let imgStageH = max(190, min(maxImgH, (logicalH * fit).rounded() + 40))
            let previewH = max(134, min(220, (imgStageH * 0.58).rounded()))
            winSize = CGSize(width: winW, height: headerH + imgStageH + previewH + footerH)
        } else {
            winSize = CGSize(width: 500, height: 360)
        }

        let b = CGRect(origin: .zero, size: winSize)
        let kw = OCRKeyWindow(contentRect: b, styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window = kw
        window.title = t("识别结果", "Recognized Text")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let toolbar = NSToolbar(identifier: "glint.ocr.toolbar")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false
        window.minSize = CGSize(width: 440, height: 340)
        content = OCRSurfaceView(frame: b, tone: .chrome)

        modePill = hasVisual ? OCRModeSegmentPill(showingVisual: true) : nil
        drawerStatusDot = NSView(frame: CGRect(x: 16, y: 12, width: 6, height: 6))
        drawerStatusDot.wantsLayer = true
        drawerStatusDot.layer?.cornerRadius = 3
        drawerStatusLabel = makeLabel("", size: 11, weight: .medium, color: .secondaryLabelColor, align: .left)
        textMetaLabel = makeLabel("", size: 11, weight: .medium, color: .secondaryLabelColor, align: .left, mono: true)
        clearButton = OCRSubtleButton(title: t("清空", "Clear"), symbol: "xmark", bordered: false)
        joinButton = OCRSubtleButton(title: t("合并换行", "Join Lines"), symbol: "text.alignleft", bordered: true)
        keycapHints = OCRKeycapHintsView(frame: .zero)
        copyButton = OCRPrimaryButton(title: t("复制全部", "Copy All"))

        let bodyFrame = CGRect(x: 0, y: headerH, width: winSize.width, height: winSize.height - headerH - footerH)

        // Pure text edge-to-edge sheet
        textSheet = OCRSurfaceView(frame: bodyFrame, tone: .sheet, topHairline: true)
        let scroll = NSTextView.scrollableTextView()
        textView = scroll.documentView as! NSTextView

        // Stitch preview edge-to-edge drawer
        previewDrawer = OCRSurfaceView(frame: CGRect(x: 0, y: 0, width: max(200, bodyFrame.width), height: 150), tone: .sheet, topHairline: true)
        let pScroll = NSTextView.scrollableTextView()
        previewScrollView = pScroll
        previewTextView = pScroll.documentView as! NSTextView
        previewPlaceholder = PassThroughLabel(labelWithString: t(
            "点击上方段落按序拼接，或直接在此输入编辑",
            "Click paragraphs above to stitch in order, or edit directly here"
        ))
        previewPlaceholder.font = .systemFont(ofSize: 12.5)
        previewPlaceholder.textColor = .tertiaryLabelColor
        previewPlaceholder.alignment = .left
        previewPlaceholder.lineBreakMode = .byTruncatingTail

        if let image, hasVisual {
            let canvas = OCRVisualCanvasView(image: image, blocks: document.blocks)
            previewTextView.font = .systemFont(ofSize: 13.5)
            previewTextView.textColor = .labelColor
            previewTextView.insertionPointColor = .labelColor
            previewTextView.drawsBackground = false
            previewTextView.isEditable = true
            previewTextView.isSelectable = true
            previewTextView.isRichText = false
            previewTextView.allowsUndo = true
            previewTextView.isAutomaticQuoteSubstitutionEnabled = false
            previewTextView.isAutomaticDashSubstitutionEnabled = false
            previewTextView.isAutomaticTextReplacementEnabled = false
            previewTextView.isVerticallyResizable = true
            previewTextView.isHorizontallyResizable = false
            previewTextView.textContainerInset = CGSize(width: 14, height: 6)
            previewTextView.textContainer?.widthTracksTextView = true
            pScroll.drawsBackground = false; pScroll.borderType = .noBorder
            pScroll.hasVerticalScroller = true

            previewDrawer.addSubview(drawerStatusDot)
            previewDrawer.addSubview(drawerStatusLabel)
            previewDrawer.addSubview(clearButton)
            previewDrawer.addSubview(pScroll)
            previewDrawer.addSubview(previewPlaceholder)

            let vc = OCRSplitContainer(frame: bodyFrame, topView: canvas, bottomView: previewDrawer)
            vc.autoresizingMask = [.width, .height]
            let pText = previewTextView
            let pPlaceholder = previewPlaceholder
            let dot = drawerStatusDot
            let statusLbl = drawerStatusLabel
            let clearBtn = clearButton
            vc.onLayoutBottom = { bounds in
                guard bounds.width > 16, bounds.height > drawerHeaderH + 16 else { return }
                dot.frame = CGRect(x: 18, y: ((drawerHeaderH - 6) / 2).rounded() + 2, width: 6, height: 6)
                let labelX: CGFloat = dot.isHidden ? 18 : 30
                statusLbl.frame = CGRect(x: labelX, y: ((drawerHeaderH - 14) / 2).rounded() + 2, width: max(80, bounds.width - 110), height: 14)
                clearBtn.frame = CGRect(x: bounds.width - 14 - 58, y: ((drawerHeaderH - 22) / 2).rounded() + 2, width: 58, height: 22)
                let scrollRect = CGRect(x: 4, y: drawerHeaderH + 2, width: bounds.width - 8, height: bounds.height - drawerHeaderH - 6)
                pScroll.frame = scrollRect
                let contentW = max(40, pScroll.contentSize.width)
                pText.frame.size.width = contentW
                pText.textContainer?.containerSize = CGSize(width: contentW, height: .greatestFiniteMagnitude)
                pPlaceholder.frame = CGRect(x: 20, y: drawerHeaderH + 8, width: max(40, bounds.width - 40), height: 18)
            }
            vc.layoutSubtreeIfNeeded()

            visualCanvas = canvas
            visualContainer = vc
        } else {
            visualCanvas = nil
            visualContainer = nil
        }

        super.init()
        window.contentView = content
        previewTextView.delegate = self
        textView.delegate = self
        kw.onReturn = { [weak self] in self?.copyText() }
        copyButton.onClick = { [weak self] in self?.copyText() }
        clearButton.onClick = { [weak self] in self?.clearSelected() }
        joinButton.onClick = { [weak self] in self?.toggleJoin() }
        visualCanvas?.onBlockToggled = { [weak self] index, added in
            self?.handleBlockToggle(index: index, added: added)
        }
        visualCanvas?.onCleared = { [weak self] in
            guard let self else { return }
            self.previewEditedManually = false
            self.setStyledText("", in: self.previewTextView, fontSize: 13.5)
            self.refreshUI()
        }

        // Translucent top chrome bar with hairline bottom separator, vertically centered on native traffic lights
        let trafficCenterY: CGFloat = {
            if let closeBtn = window.standardWindowButton(.closeButton), let sv = closeBtn.superview {
                let ptInWin = sv.convert(CGPoint(x: closeBtn.frame.midX, y: closeBtn.frame.midY), to: nil)
                return content.convert(ptInWin, from: nil).y
            }
            return headerH / 2
        }()
        let actualHeaderH = max(headerH, (trafficCenterY * 2).rounded())
        let headerBar = OCRSurfaceView(frame: CGRect(x: 0, y: 0, width: winSize.width, height: actualHeaderH), tone: .chrome, bottomHairline: true)
        headerBar.autoresizingMask = [.width, .maxYMargin]
        content.addSubview(headerBar)

        let titleLbl = makeLabel(hasVisual ? t("点选拼接", "Pick & Stitch") : t("识别文字", "OCR"),
                                 size: 12.5, weight: .medium, color: .labelColor,
                                 frame: CGRect(x: 78, y: (trafficCenterY - 8.5).rounded(), width: 160, height: 17))
        titleLbl.autoresizingMask = [.maxXMargin, .maxYMargin]
        headerBar.addSubview(titleLbl)

        if let modePill {
            let pillH: CGFloat = 22
            modePill.frame = CGRect(x: winSize.width - 14 - 104, y: (trafficCenterY - pillH / 2).rounded(), width: 104, height: pillH)
            modePill.autoresizingMask = [.minXMargin, .maxYMargin]
            modePill.onSelect = { [weak self] visual in
                guard let self else { return }
                self.showingVisual = visual
                self.refreshUI()
            }
            headerBar.addSubview(modePill)
        }

        let alignedBody = CGRect(x: 0, y: actualHeaderH, width: winSize.width, height: winSize.height - actualHeaderH - footerH)
        textSheet.frame = alignedBody
        visualContainer?.frame = alignedBody

        // Pure text edge-to-edge sheet
        textSheet.autoresizingMask = [.width, .height]
        content.addSubview(textSheet)

        textMetaLabel.frame = CGRect(x: 18, y: 10, width: 200, height: 14)
        textMetaLabel.autoresizingMask = [.maxXMargin, .maxYMargin]
        textSheet.addSubview(textMetaLabel)

        joinButton.frame = CGRect(x: alignedBody.width - 14 - 88, y: 5, width: 88, height: 24)
        joinButton.autoresizingMask = [.minXMargin, .maxYMargin]
        textSheet.addSubview(joinButton)

        textView.font = .systemFont(ofSize: 13.5); textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.drawsBackground = false; textView.isEditable = true; textView.isSelectable = true
        textView.isRichText = false; textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = CGSize(width: 14, height: 8)
        textView.setAccessibilityLabel(t("识别结果", "Recognized text"))
        setStyledText(value, in: textView, fontSize: 13.5)
        scroll.drawsBackground = false; scroll.borderType = .noBorder
        scroll.frame = CGRect(x: 4, y: drawerHeaderH + 2, width: alignedBody.width - 8, height: alignedBody.height - drawerHeaderH - 6)
        scroll.autoresizingMask = [.width, .height]
        textSheet.addSubview(scroll)

        if let visualContainer { content.addSubview(visualContainer) }

        // Minimalist bottom footer bar with hairline top separator
        let footerBar = OCRSurfaceView(frame: CGRect(x: 0, y: winSize.height - footerH, width: winSize.width, height: footerH), tone: .footer, topHairline: true)
        footerBar.autoresizingMask = [.width, .minYMargin]
        content.addSubview(footerBar)

        keycapHints.frame = CGRect(x: 16, y: 0, width: 260, height: footerH)
        keycapHints.autoresizingMask = [.maxXMargin, .height]
        footerBar.addSubview(keycapHints)

        let copyW: CGFloat = 122
        copyButton.frame = CGRect(x: winSize.width - 14 - copyW, y: ((footerH - 30) / 2).rounded(), width: copyW, height: 30)
        copyButton.autoresizingMask = [.minXMargin, .minYMargin, .maxYMargin]
        footerBar.addSubview(copyButton)

        if detectedURL != nil {
            let linkBtn = OCRSubtleButton(title: t("打开链接", "Open Link"), symbol: "safari", bordered: true)
            linkBtn.onClick = { [weak self] in self?.openDetectedLink() }
            linkBtn.frame = CGRect(x: copyButton.frame.minX - 8 - 88, y: ((footerH - 30) / 2).rounded(), width: 88, height: 30)
            linkBtn.autoresizingMask = [.minXMargin, .minYMargin, .maxYMargin]
            footerBar.addSubview(linkBtn)
            linkButton = linkBtn
        }

        refreshUI()
        window.initialFirstResponder = hasVisual ? visualCanvas : textView
        window.center()
    }

    private func setStyledText(_ string: String, in tv: NSTextView, fontSize: CGFloat) {
        let para = NSMutableParagraphStyle(); para.lineSpacing = 5
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: para
        ]
        tv.typingAttributes = attrs
        tv.textStorage?.setAttributedString(NSAttributedString(string: string, attributes: attrs))
    }

    private func handleBlockToggle(index: Int, added: Bool) {
        guard let visualCanvas else { return }
        if !previewEditedManually {
            setStyledText(visualCanvas.selectedText, in: previewTextView, fontSize: 13.5)
        } else if added, document.blocks.indices.contains(index) {
            let blockText = document.blocks[index].text
            let current = previewTextView.string
            let next = current.isEmpty ? blockText : current + "\n" + blockText
            setStyledText(next, in: previewTextView, fontSize: 13.5)
        } else if !added {
            if visualCanvas.selectedOrder.isEmpty {
                previewEditedManually = false
                setStyledText("", in: previewTextView, fontSize: 13.5)
            } else if document.blocks.indices.contains(index) {
                let target = document.blocks[index].text
                var lines = previewTextView.string.components(separatedBy: "\n")
                if let pos = lines.lastIndex(of: target) {
                    lines.remove(at: pos)
                    setStyledText(lines.joined(separator: "\n"), in: previewTextView, fontSize: 13.5)
                } else {
                    previewEditedManually = false
                    setStyledText(visualCanvas.selectedText, in: previewTextView, fontSize: 13.5)
                }
            }
        }
        if !previewTextView.string.isEmpty { previewTextView.scrollToEndOfDocument(nil) }
        refreshUI()
    }

    func textDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView else { return }
        if tv === previewTextView {
            previewEditedManually = !tv.string.isEmpty
            refreshUI()
        } else if tv === textView {
            textEditedManually = true
            refreshUI()
        }
    }

    private func refreshUI() {
        visualContainer?.isHidden = !showingVisual
        textSheet.isHidden = showingVisual

        let dark = GlintTheme.isDark(content.effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue

        let selectedCount = visualCanvas?.selectedOrder.count ?? 0
        let hasPreviewContent = !previewTextView.string.isEmpty
        clearButton.isHidden = !(showingVisual && (selectedCount > 0 || hasPreviewContent))

        if showingVisual {
            let total = document.blocks.count
            previewPlaceholder.isHidden = hasPreviewContent
            let active = selectedCount > 0 || hasPreviewContent
            drawerStatusDot.isHidden = !active
            drawerStatusDot.layer?.backgroundColor = accent.cgColor
            drawerStatusLabel.frame.origin.x = active ? 30 : 18

            if selectedCount > 0 {
                drawerStatusLabel.stringValue = t("已拼接 \(selectedCount) / \(total) 段 · 可直接编辑", "Stitched \(selectedCount) / \(total) · Editable")
                copyButton.title = t("复制已选 (\(selectedCount))", "Copy (\(selectedCount))")
            } else if hasPreviewContent {
                drawerStatusLabel.stringValue = t("自定义编辑", "Edited")
                copyButton.title = t("复制预览", "Copy Preview")
            } else {
                drawerStatusLabel.stringValue = t("共识别 \(total) 段", "\(total) blocks")
                copyButton.title = t("复制全部", "Copy All")
            }
            keycapHints.hints = [
                (["⌘", "↩"], t("复制", "Copy")),
                (["Esc"], t("关闭", "Close"))
            ]
        } else {
            if !textEditedManually {
                let shown = joined ? document.joinedText : value
                if textView.string != shown {
                    setStyledText(shown, in: textView, fontSize: 13.5)
                }
            }
            let shown = textView.string
            let lines = shown.split(separator: "\n", omittingEmptySubsequences: true).count
            let chars = shown.filter { !$0.isWhitespace }.count
            textMetaLabel.stringValue = t("\(lines) 行 · \(chars) 字", "\(lines) lines · \(chars) chars")
            joinButton.active = joined
            copyButton.title = t("复制全部", "Copy All")
            keycapHints.hints = [
                (["⌘", "↩"], t("复制", "Copy")),
                (["Esc"], t("关闭", "Close"))
            ]
        }
        copyButton.needsDisplay = true
    }

    func toggleBlockSelection(at index: Int) {
        visualCanvas?.toggleBlock(at: index)
    }

    @objc private func clearSelected() {
        if let visualCanvas, !visualCanvas.selectedOrder.isEmpty {
            visualCanvas.clearSelection()
        } else {
            previewEditedManually = false
            setStyledText("", in: previewTextView, fontSize: 13.5)
            refreshUI()
        }
    }

    @objc private func toggleJoin() {
        joined.toggle()
        textEditedManually = false
        refreshUI()
    }

    @objc private func openDetectedLink() {
        if let url = detectedURL { NSWorkspace.shared.open(url) }
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(currentText, forType: .string) {
            window.close()
            onCopied()
        }
    }
}
