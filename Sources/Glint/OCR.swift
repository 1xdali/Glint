import AppKit
import Vision

enum TextRecognition {
    static func read(_ image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let supported = try request.supportedRecognitionLanguages()
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"].filter { supported.contains($0) }
            try VNImageRequestHandler(cgImage: image).perform([request])
            let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
            guard !text.isEmpty else { throw CaptureError.emptyText }
            return text
        }.value
    }
}

@MainActor
final class OCRWindow: NSObject {
    let window: NSWindow
    let content: NSView
    let value: String

    init(text: String) {
        value = text
        let bounds = CGRect(x: 0, y: 0, width: 460, height: 320)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "识别结果"
        window.isReleasedWhenClosed = false
        content = CanvasView(frame: bounds)
        super.init()
        window.contentView = content

        // Header strip
        content.addSubview(IconBadge(symbol: "text.viewfinder", tint: glintBlue,
                                     frame: CGRect(x: 20, y: 16, width: 26, height: 26)))
        let heading = NSTextField(labelWithString: "识别到文字")
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        heading.frame = CGRect(x: 56, y: 19, width: 160, height: 20)
        content.addSubview(heading)

        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).count
        let chars = text.filter { !$0.isWhitespace }.count
        let meta = NSTextField(labelWithString: "\(lines) 行 · \(chars) 字")
        meta.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        meta.textColor = .secondaryLabelColor
        meta.alignment = .right
        meta.frame = CGRect(x: 260, y: 21, width: 180, height: 16)
        content.addSubview(meta)

        // Elevated rounded text card
        let card = CardView(frame: CGRect(x: 20, y: 54, width: 420, height: 204), radius: 11)
        content.addSubview(card)

        let scroll = NSTextView.scrollableTextView()
        let result = scroll.documentView as! NSTextView
        result.string = text
        result.font = .systemFont(ofSize: 14)
        result.textColor = .labelColor
        result.drawsBackground = false
        result.isEditable = false
        result.textContainerInset = CGSize(width: 14, height: 12)
        result.setAccessibilityLabel("识别结果")
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.frame = card.bounds.insetBy(dx: 2, dy: 2)
        card.addSubview(scroll)

        // Bottom bar
        let tip = NSTextField(labelWithString: "可直接选中部分文字")
        tip.font = .systemFont(ofSize: 11.5)
        tip.textColor = .tertiaryLabelColor
        tip.frame = CGRect(x: 22, y: 280, width: 200, height: 16)
        content.addSubview(tip)

        let button = ActionPillButton(title: "复制全部", symbol: "doc.on.doc", style: .primary,
                                      target: self, action: #selector(copyText))
        button.cornerRadius = 8
        button.fontSize = 12.5
        button.frame = CGRect(x: 334, y: 272, width: 106, height: 32)
        button.keyEquivalent = "\r"
        content.addSubview(button)

        window.initialFirstResponder = result
        window.center()
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(value, forType: .string) { window.close() }
    }
}
