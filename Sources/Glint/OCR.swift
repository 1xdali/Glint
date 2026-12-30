import AppKit
import Vision

enum TextRecognition {
    static func read(_ image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate; req.usesLanguageCorrection = true
            let supported = try req.supportedRecognitionLanguages()
            req.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"].filter { supported.contains($0) }
            try VNImageRequestHandler(cgImage: image).perform([req])
            let text = req.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
            guard !text.isEmpty else { throw CaptureError.emptyText }
            return text
        }.value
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

    private static func isCJK(_ scalar: Unicode.Scalar?) -> Bool {
        guard let v = scalar?.value else { return false }
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
            || (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v)
    }
}

private final class OCRKeyWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close(); return }
        super.keyDown(with: event)
    }
}

@MainActor
final class OCRWindow: NSObject {
    let window: NSWindow, content: NSView, value: String
    private let textView: NSTextView
    private let statsLabel: NSTextField
    private let joinButton: ActionPillButton
    private var joined = false
    private let detectedURL: URL?

    var currentText: String { joined ? TextRecognition.joinLines(value) : value }

    init(text: String) {
        value = text
        detectedURL = TextRecognition.firstURL(in: text)
        let b = CGRect(x: 0, y: 0, width: 480, height: 340)
        window = OCRKeyWindow(contentRect: b, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = t("识别结果", "Recognized Text"); window.isReleasedWhenClosed = false
        window.minSize = CGSize(width: 420, height: 260)
        content = CanvasView(frame: b)
        statsLabel = makeLabel("", size: 11.5, weight: .medium, color: .secondaryLabelColor,
                               align: .right, mono: true, frame: CGRect(x: 250, y: 21, width: 210, height: 16))
        joinButton = ActionPillButton(title: t("合并换行", "Join Lines"), symbol: "text.alignleft", style: .secondary)
        let scroll = NSTextView.scrollableTextView()
        textView = scroll.documentView as! NSTextView
        super.init()
        window.contentView = content

        let badge = IconBadge(symbol: "text.viewfinder", tint: glintBlue, frame: CGRect(x: 20, y: 16, width: 26, height: 26))
        badge.autoresizingMask = [.maxXMargin, .maxYMargin]
        content.addSubview(badge)
        let titleLbl = makeLabel(t("识别到文字", "Text Detected"), size: 14, weight: .semibold, frame: CGRect(x: 56, y: 19, width: 160, height: 20))
        titleLbl.autoresizingMask = [.maxXMargin, .maxYMargin]
        content.addSubview(titleLbl)

        statsLabel.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(statsLabel)

        let card = CardView(frame: CGRect(x: 20, y: 54, width: 440, height: 222), radius: 11)
        card.autoresizingMask = [.width, .height]
        content.addSubview(card)

        textView.string = text; textView.font = .systemFont(ofSize: 14); textView.textColor = .labelColor
        textView.drawsBackground = false; textView.isEditable = false; textView.textContainerInset = CGSize(width: 14, height: 12)
        textView.setAccessibilityLabel(t("识别结果", "Recognized text"))
        scroll.drawsBackground = false; scroll.borderType = .noBorder; scroll.frame = card.bounds.insetBy(dx: 2, dy: 2)
        scroll.autoresizingMask = [.width, .height]
        card.addSubview(scroll)

        joinButton.target = self; joinButton.action = #selector(toggleJoin)
        joinButton.cornerRadius = 8; joinButton.fontSize = 12
        joinButton.frame = CGRect(x: 20, y: 290, width: 96, height: 32)
        joinButton.autoresizingMask = [.maxXMargin, .minYMargin]
        content.addSubview(joinButton)

        if detectedURL != nil {
            let linkBtn = ActionPillButton(title: t("打开链接", "Open Link"), symbol: "safari", style: .secondary, target: self, action: #selector(openDetectedLink))
            linkBtn.cornerRadius = 8; linkBtn.fontSize = 12
            linkBtn.frame = CGRect(x: 124, y: 290, width: 96, height: 32)
            linkBtn.autoresizingMask = [.maxXMargin, .minYMargin]
            content.addSubview(linkBtn)
        }

        let btn = ActionPillButton(title: t("复制全部", "Copy All"), symbol: "doc.on.doc", style: .primary, target: self, action: #selector(copyText))
        btn.cornerRadius = 8; btn.fontSize = 12.5; btn.frame = CGRect(x: 354, y: 290, width: 106, height: 32); btn.keyEquivalent = "\r"
        btn.autoresizingMask = [.minXMargin, .minYMargin]
        content.addSubview(btn)

        refreshText()
        window.initialFirstResponder = textView; window.center()
    }

    private func refreshText() {
        let shown = currentText
        textView.string = shown
        let lines = shown.split(separator: "\n", omittingEmptySubsequences: true).count
        let chars = shown.filter { !$0.isWhitespace }.count
        statsLabel.stringValue = t("\(lines) 行 · \(chars) 字", "\(lines) lines · \(chars) chars")
        joinButton.activeHighlight = joined
    }

    @objc private func toggleJoin() {
        joined.toggle()
        refreshText()
    }

    @objc private func openDetectedLink() {
        if let url = detectedURL { NSWorkspace.shared.open(url) }
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(currentText, forType: .string) { window.close() }
    }
}
