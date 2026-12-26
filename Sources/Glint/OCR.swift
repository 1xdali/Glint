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
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 440, height: 290),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "识别结果"
        window.isReleasedWhenClosed = false
        content = NSView(frame: CGRect(x: 0, y: 0, width: 440, height: 290))
        super.init()
        window.contentView = content

        let scroll = NSTextView.scrollableTextView()
        let result = scroll.documentView as! NSTextView
        result.string = text
        result.font = .systemFont(ofSize: 15)
        result.isEditable = false
        result.textContainerInset = CGSize(width: 10, height: 8)
        result.setAccessibilityLabel("识别结果")
        scroll.borderType = .bezelBorder
        scroll.frame = CGRect(x: 18, y: 54, width: 404, height: 218)
        content.addSubview(scroll)

        let button = NSButton(title: "复制文字", target: self, action: #selector(copyText))
        button.frame = CGRect(x: 322, y: 13, width: 100, height: 32)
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
