import AppKit

@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: NSView
    private let status = NSTextField(wrappingLabelWithString: "")
    private let primary = NSButton()
    private let access: () -> Bool
    private let requestAccess: () -> Void
    private let done: (Bool) -> Void
    private var requested = false

    init(shortcut: String, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        self.access = access
        self.requestAccess = requestAccess
        self.done = done
        let frame = CGRect(x: 0, y: 0, width: 466, height: 366)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = FlippedView(frame: frame)
        super.init()
        window.title = "Glint"
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.delegate = self

        let appIcon = Bundle.main.url(forResource: "Glint", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
            ?? GlintIcon.selected.image(size: 64)
        let icon = NSImageView(image: appIcon)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame = CGRect(x: 18, y: 14, width: 66, height: 66)
        content.addSubview(icon)

        let title = NSTextField(labelWithString: "从一次截图开始")
        title.font = .systemFont(ofSize: 23, weight: .medium)
        title.frame = CGRect(x: 94, y: 26, width: 324, height: 30)
        content.addSubview(title)

        let guide = SelectionIllustration(frame: CGRect(x: 25, y: 94, width: 416, height: 153))
        content.addSubview(guide)
        guide.setAccessibilityElement(true)
        guide.setAccessibilityRole(.image)
        guide.setAccessibilityLabel("蓝色边框框选画面，标注、保存和复制工具位于选区下方")

        let begin = NSTextField(labelWithString: "按")
        begin.font = .systemFont(ofSize: 13)
        begin.frame = CGRect(x: 26, y: 265, width: 19, height: 19)
        content.addSubview(begin)
        let key = ShortcutBadge(value: shortcut)
        key.frame.origin = CGPoint(x: 49, y: 261)
        content.addSubview(key)
        let tip = NSTextField(labelWithString: "拖出选区，即可标注或复制。")
        tip.font = .systemFont(ofSize: 13)
        tip.textColor = .secondaryLabelColor
        tip.frame = CGRect(x: key.frame.maxX + 9, y: 265, width: 232, height: 19)
        content.addSubview(tip)

        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.frame = CGRect(x: 26, y: 319, width: 218, height: 28)
        content.addSubview(status)
        let later = NSButton(title: "稍后", target: self, action: #selector(skip))
        later.frame = CGRect(x: 245, y: 311, width: 69, height: 32)
        content.addSubview(later)

        primary.target = self
        primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary")
        primary.bezelColor = glintBlue
        primary.keyEquivalent = "\r"
        primary.frame = CGRect(x: 318, y: 311, width: 124, height: 32)
        content.addSubview(primary)
        refreshPermission()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationActivated),
                                               name: NSApplication.didBecomeActiveNotification, object: NSApp)
        window.center()
    }

    func windowDidBecomeKey(_ notification: Notification) { refreshPermission() }
    @objc private func applicationActivated() {
        if window.isVisible { refreshPermission() }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { done(false); return false }

    @objc private func skip() { done(false) }

    @objc private func performPrimary() {
        if access() {
            done(true)
        } else {
            requested = true
            requestAccess()
            refreshPermission()
        }
    }

    private func refreshPermission() {
        if access() {
            primary.title = "试一次"
            status.stringValue = "已允许屏幕录制"
        } else {
            primary.title = "打开系统设置"
            status.stringValue = requested ? "授权后如有提示，请重新打开 Glint。" : "截图需要屏幕录制权限。"
        }
    }
}

private final class ShortcutBadge: NSView {
    let value: String
    private let font = NSFont.systemFont(ofSize: 16, weight: .medium)

    init(value: String) {
        self.value = value
        let size = (value as NSString).size(withAttributes: [.font: font])
        super.init(frame: CGRect(x: 0, y: 0, width: max(53, size.width + 16), height: 26))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("快捷键 \(value)")
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 6)
        NSColor.controlBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        shape.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.labelColor, .font: font]
        let size = (value as NSString).size(withAttributes: attributes)
        (value as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                                 withAttributes: attributes)
    }
}

private final class SelectionIllustration: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                    blue: Double(hex & 255) / 255, alpha: 1)
        }
        let canvas = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12)
        NSGradient(starting: color(dark ? 0x18223A : 0xDCE8F7),
                   ending: color(dark ? 0x25374C : 0xECF4F4))?.draw(in: canvas, angle: 25)
        color(dark ? 0x303D58 : 0xCFDDEB).setStroke()
        canvas.stroke()

        let mock = CGRect(x: 80, y: 19, width: 254, height: 114)
        let selection = CGRect(x: 111, y: 32, width: 187, height: 75)
        let page = rounded(mock, 9)
        color(dark ? 0x35485B : 0xEFF4F8).setFill()
        page.fill()
        color(dark ? 0x586A7D : 0xC0CCDA).setFill()
        rounded(CGRect(x: 93, y: 60, width: 107, height: 5), 2.5).fill()

        let tiles: [(CGFloat, UInt32, UInt32)] = [
            (93, 0x73A9C9, 0x5379AD), (167, 0x7AB6AD, 0x347989), (241, 0x8FA9D4, 0x725B9F)
        ]
        for (x, a, b) in tiles {
            let tile = rounded(CGRect(x: x, y: 74, width: 66, height: 25), 4)
            NSGradient(starting: color(a), ending: color(b))?.draw(in: tile, angle: 18)
        }

        let scrim = NSBezierPath(rect: mock)
        scrim.appendRect(selection)
        scrim.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        page.addClip()
        color(0x11182E).withAlphaComponent(dark ? 0.43 : 0.30).setFill()
        scrim.fill()
        NSGraphicsContext.restoreGraphicsState()

        let outline = NSBezierPath(rect: selection)
        color(dark ? 0x7AB5FF : 0x397BE7).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        for x in [selection.minX, selection.midX, selection.maxX] {
            for y in [selection.minY, selection.midY, selection.maxY] where x != selection.midX || y != selection.midY {
                let handle = NSBezierPath(ovalIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5))
                color(0x397BE7).setFill()
                handle.fill()
                NSColor.white.setStroke()
                handle.lineWidth = 0.8
                handle.stroke()
            }
        }

        let bar = CGRect(x: 161, y: 113, width: 137, height: 25)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = CGSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 7
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.set()
        color(dark ? 0x202635 : 0xFEFEFF).setFill()
        rounded(bar, 6).fill()
        NSGraphicsContext.restoreGraphicsState()
        let icons = ["rectangle", "arrow.up.right", "text.cursor", "arrow.down.to.line", "checkmark"]
        for (index, icon) in icons.enumerated() {
            let x = bar.minX + 10 + CGFloat(index) * 25
            if index == 0 {
                color(dark ? 0x354B72 : 0xE5EDFC).setFill()
                rounded(CGRect(x: x - 4, y: bar.minY + 4, width: 19, height: 17), 4).fill()
            }
            if let image = symbol(icon, "", size: 11) {
                let imageRect = CGRect(x: x, y: bar.midY - image.size.height / 2,
                                       width: image.size.width, height: image.size.height)
                tint(image, in: imageRect, color: color(index == 4 ? (dark ? 0x72CC9A : 0x178754) :
                    index == 0 ? (dark ? 0x9DC6FF : 0x2D61BF) : (dark ? 0xD6E3F4 : 0x405068)))
            }
        }
    }

    private func tint(_ image: NSImage, in rect: CGRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        context.setBlendMode(.sourceIn)
        context.setFillColor(color.cgColor)
        context.fill(rect)
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(),
       let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
