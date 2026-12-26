import AppKit

@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: NSView
    private let status = NSTextField(labelWithString: "")
    private let permission = NSButton()
    private let access: () -> Bool
    private let done: (Bool) -> Void

    init(shortcut: String, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         done: @escaping (Bool) -> Void) {
        self.access = access
        self.done = done
        let frame = CGRect(x: 0, y: 0, width: 482, height: 354)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = FlippedView(frame: frame)
        super.init()
        window.title = "Glint"
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.delegate = self
        let glyph = NSImageView(image: glintGlyph(size: 42, color: glintBlue))
        glyph.frame = CGRect(x: 26, y: 20, width: 42, height: 42)
        content.addSubview(glyph)
        let title = NSTextField(labelWithString: "从一次截图开始")
        title.font = .systemFont(ofSize: 25, weight: .semibold)
        title.frame = CGRect(x: 27, y: 76, width: 425, height: 36)
        content.addSubview(title)
        let intro = NSTextField(wrappingLabelWithString: "按 \(shortcut) 冻结画面并拖动框选。选区旁的工具栏可以标注、保存和复制。")
        intro.font = .systemFont(ofSize: 14)
        intro.textColor = .secondaryLabelColor
        intro.frame = CGRect(x: 27, y: 120, width: 418, height: 51)
        content.addSubview(intro)
        let card = NSBox(frame: CGRect(x: 26, y: 180, width: 430, height: 82))
        card.boxType = .custom
        card.cornerRadius = 12
        card.borderColor = .separatorColor
        card.borderWidth = 1
        card.fillColor = .controlBackgroundColor
        content.addSubview(card)
        let label = NSTextField(labelWithString: "屏幕录制权限")
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.frame = CGRect(x: 42, y: 195, width: 230, height: 20)
        content.addSubview(label)
        status.font = .systemFont(ofSize: 12)
        status.frame = CGRect(x: 42, y: 222, width: 245, height: 18)
        content.addSubview(status)
        permission.target = self
        permission.action = #selector(authorize)
        permission.frame = CGRect(x: 304, y: 202, width: 134, height: 32)
        content.addSubview(permission)
        let later = NSButton(title: "稍后", target: self, action: #selector(skip))
        later.frame = CGRect(x: 275, y: 292, width: 70, height: 32)
        content.addSubview(later)
        let start = NSButton(title: "试一次", target: self, action: #selector(tryIt))
        start.bezelColor = glintBlue
        start.keyEquivalent = "\r"
        start.frame = CGRect(x: 350, y: 292, width: 107, height: 32)
        content.addSubview(start)
        refresh()
        window.center()
    }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { done(false); return false }
    @objc private func skip() { done(false) }
    @objc private func tryIt() { done(true) }
    @objc private func authorize() {
        openScreenPermissionSettings()
        refresh()
    }

    private func refresh() {
        let allowed = access()
        status.stringValue = allowed ? "●  已授权" : "●  待授权"
        status.textColor = allowed ? .systemGreen : .secondaryLabelColor
        permission.title = allowed ? "已允许" : "打开系统设置"
        permission.isEnabled = !allowed
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(),
       let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
