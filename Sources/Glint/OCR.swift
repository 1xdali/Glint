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
}

@MainActor
final class OCRWindow: NSObject {
    let window: NSWindow, content: NSView, value: String

    init(text: String) {
        value = text
        let b = CGRect(x: 0, y: 0, width: 460, height: 320)
        window = NSWindow(contentRect: b, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = t("识别结果", "Recognized Text"); window.isReleasedWhenClosed = false
        content = CanvasView(frame: b); super.init(); window.contentView = content

        content.addSubview(IconBadge(symbol: "text.viewfinder", tint: glintBlue, frame: CGRect(x: 20, y: 16, width: 26, height: 26)))
        content.addSubview(makeLabel(t("识别到文字", "Text Detected"), size: 14, weight: .semibold, frame: CGRect(x: 56, y: 19, width: 160, height: 20)))
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).count
        let chars = text.filter { !$0.isWhitespace }.count
        content.addSubview(makeLabel(t("\(lines) 行 · \(chars) 字", "\(lines) lines · \(chars) chars"), size: 11.5, weight: .medium, color: .secondaryLabelColor,
                                     align: .right, mono: true, frame: CGRect(x: 250, y: 21, width: 190, height: 16)))

        let card = CardView(frame: CGRect(x: 20, y: 54, width: 420, height: 204), radius: 11); content.addSubview(card)
        let scroll = NSTextView.scrollableTextView(), tv = scroll.documentView as! NSTextView
        tv.string = text; tv.font = .systemFont(ofSize: 14); tv.textColor = .labelColor
        tv.drawsBackground = false; tv.isEditable = false; tv.textContainerInset = CGSize(width: 14, height: 12)
        tv.setAccessibilityLabel(t("识别结果", "Recognized text"))
        scroll.drawsBackground = false; scroll.borderType = .noBorder; scroll.frame = card.bounds.insetBy(dx: 2, dy: 2); card.addSubview(scroll)

        content.addSubview(makeLabel(t("可直接选中部分文字", "Select any portion to copy"), size: 11.5, color: .tertiaryLabelColor, frame: CGRect(x: 22, y: 280, width: 220, height: 16)))
        let btn = ActionPillButton(title: t("复制全部", "Copy All"), symbol: "doc.on.doc", style: .primary, target: self, action: #selector(copyText))
        btn.cornerRadius = 8; btn.fontSize = 12.5; btn.frame = CGRect(x: 334, y: 272, width: 106, height: 32); btn.keyEquivalent = "\r"
        content.addSubview(btn)
        window.initialFirstResponder = tv; window.center()
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(value, forType: .string) { window.close() }
    }
}
