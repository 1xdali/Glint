import AppKit

@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: NSView
    private let statusDot = PermissionDot()
    private let status = NSTextField(labelWithString: "")
    private let primary = ActionPillButton(title: "打开系统设置", style: .primary)
    private let access: () -> Bool
    private let requestAccess: () -> Void
    private let done: (Bool) -> Void
    private var requested = false

    init(shortcut: String, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        self.access = access
        self.requestAccess = requestAccess
        self.done = done
        let frame = CGRect(x: 0, y: 0, width: 492, height: 422)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = CanvasView(frame: frame)
        super.init()
        window.title = "Glint"
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.delegate = self

        // Hero icon + centered title/subtitle
        let appIcon = GlintIcon.selected.image(size: 128)
        let icon = NSImageView(image: appIcon)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame = CGRect(x: (frame.width - 62) / 2, y: 18, width: 62, height: 62)
        content.addSubview(icon)

        let title = NSTextField(labelWithString: "从一次截图开始")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.alignment = .center
        title.frame = CGRect(x: 24, y: 84, width: frame.width - 48, height: 26)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "轻快、克制的 macOS 截图与标注工具")
        subtitle.font = .systemFont(ofSize: 12.5, weight: .regular)
        subtitle.textColor = .secondaryLabelColor
        subtitle.alignment = .center
        subtitle.frame = CGRect(x: 24, y: 112, width: frame.width - 48, height: 18)
        content.addSubview(subtitle)

        // Refined selection + glass toolbar illustration
        let guide = SelectionIllustration(frame: CGRect(x: 24, y: 142, width: frame.width - 48, height: 164))
        content.addSubview(guide)
        guide.setAccessibilityElement(true)
        guide.setAccessibilityRole(.image)
        guide.setAccessibilityLabel("蓝色边框框选画面，标注、保存和复制工具位于选区下方")

        // Centered shortcut callout with individual keycaps
        let keycaps = KeycapRow(shortcut: shortcut, height: 24, fontSize: 12.5)
        let leadText = "按"
        let trailText = "框选屏幕，即可标注或复制"
        let calloutFont = NSFont.systemFont(ofSize: 12.5)
        let leadW = ceil((leadText as NSString).size(withAttributes: [.font: calloutFont]).width)
        let trailW = ceil((trailText as NSString).size(withAttributes: [.font: calloutFont]).width)
        let totalW = leadW + 8 + keycaps.frame.width + 8 + trailW
        let startX = (frame.width - totalW) / 2

        let begin = NSTextField(labelWithString: leadText)
        begin.font = calloutFont
        begin.textColor = .secondaryLabelColor
        begin.frame = CGRect(x: startX, y: 322, width: leadW + 2, height: 18)
        content.addSubview(begin)

        keycaps.frame.origin = CGPoint(x: startX + leadW + 8, y: 318)
        content.addSubview(keycaps)

        let tip = NSTextField(labelWithString: trailText)
        tip.font = calloutFont
        tip.textColor = .secondaryLabelColor
        tip.frame = CGRect(x: keycaps.frame.maxX + 8, y: 322, width: trailW + 4, height: 18)
        content.addSubview(tip)

        // Subtle footer divider
        content.addSubview(HairlineView(frame: CGRect(x: 24, y: 356, width: frame.width - 48, height: 1)))

        // Permission status pill on bottom-left
        statusDot.frame = CGRect(x: 24, y: 384, width: 8, height: 8)
        content.addSubview(statusDot)

        status.font = .systemFont(ofSize: 11.5)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.frame = CGRect(x: 38, y: 380, width: 220, height: 18)
        content.addSubview(status)

        // Footer action buttons (direct subviews of content)
        let later = ActionPillButton(title: "稍后", style: .secondary, target: self, action: #selector(skip))
        later.cornerRadius = 8
        later.frame = CGRect(x: 272, y: 372, width: 68, height: 32)
        content.addSubview(later)

        primary.target = self
        primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary")
        primary.keyEquivalent = "\r"
        primary.cornerRadius = 8
        primary.frame = CGRect(x: 348, y: 372, width: 120, height: 32)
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
        let granted = access()
        statusDot.granted = granted
        if granted {
            primary.title = "试一次"
            primary.symbolName = "viewfinder"
            status.stringValue = "已授权屏幕录制"
        } else {
            primary.title = "打开系统设置"
            primary.symbolName = nil
            status.stringValue = requested ? "授权后如有提示请重启 Glint" : "需要屏幕录制权限"
        }
        primary.needsDisplay = true
    }
}

private final class PermissionDot: NSView {
    var granted = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let color = granted ? glintGreen : NSColor(srgbRed: 0.94, green: 0.62, blue: 0.14, alpha: 1)
        color.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

private final class SelectionIllustration: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }

        // Atmospheric desktop stage card
        let stage = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 14)
        NSGradient(colors: dark
            ? [color(0x11192B), color(0x162540), color(0x1C3252)]
            : [color(0xDDE8F8), color(0xE8EFFB), color(0xEEF4F8)])?
            .draw(in: stage, angle: 28)

        // Miniature macOS app window
        let mock = CGRect(x: 64, y: 16, width: 316, height: 126)
        let selection = CGRect(x: 118, y: 30, width: 224, height: 84)
        let page = rounded(mock, 10)

        NSGraphicsContext.saveGraphicsState()
        let winShadow = NSShadow()
        winShadow.shadowOffset = CGSize(width: 0, height: -4)
        winShadow.shadowBlurRadius = 14
        winShadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.40 : 0.14)
        winShadow.set()
        color(dark ? 0x1E2534 : 0xFFFFFF).setFill()
        page.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        page.addClip()

        // Mini sidebar inside window
        color(dark ? 0x181E2B : 0xF5F7FA).setFill()
        CGRect(x: mock.minX, y: mock.minY, width: 58, height: mock.height).fill()
        color(dark ? 0xFFFFFF : 0x000000, alpha: dark ? 0.06 : 0.06).setFill()
        CGRect(x: mock.minX + 58, y: mock.minY, width: 1, height: mock.height).fill()

        // Traffic lights
        for (i, hex) in [UInt32(0xFF5F56), 0xFFBD2E, 0x27C93F].enumerated() {
            color(hex).setFill()
            NSBezierPath(ovalIn: CGRect(x: mock.minX + 10 + CGFloat(i) * 10, y: mock.minY + 10, width: 6, height: 6)).fill()
        }

        // Sidebar placeholder pills
        for row in 0..<3 {
            color(dark ? 0x334057 : 0xDCE3EE).setFill()
            rounded(CGRect(x: mock.minX + 10, y: mock.minY + 30 + CGFloat(row) * 14,
                           width: row == 0 ? 34 : 28, height: 5), 2.5).fill()
        }

        // Main content header bars
        color(dark ? 0x4E5F7A : 0xCBD5E4).setFill()
        rounded(CGRect(x: mock.minX + 74, y: mock.minY + 26, width: 88, height: 7), 3.5).fill()
        color(dark ? 0x354359 : 0xE2E8F0).setFill()
        rounded(CGRect(x: mock.minX + 74, y: mock.minY + 38, width: 132, height: 5), 2.5).fill()

        // Three colorful editorial preview cards
        let tiles: [(CGFloat, UInt32, UInt32)] = [
            (74, 0x4E94D4, 0x2C63B8),
            (152, 0x3BA99C, 0x1F7A7A),
            (230, 0x7A73D9, 0x5149A8)
        ]
        for (dx, a, b) in tiles {
            let tile = rounded(CGRect(x: mock.minX + dx, y: mock.minY + 54, width: 70, height: 48), 6)
            NSGradient(starting: color(a), ending: color(b))?.draw(in: tile, angle: 35)
        }

        // Darkened scrim outside selection inside the stage
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        stage.addClip()
        let scrim = NSBezierPath(rect: bounds)
        scrim.appendRect(selection)
        scrim.windingRule = .evenOdd
        color(0x070B14, alpha: dark ? 0.48 : 0.28).setFill()
        scrim.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Miniature dimension pill above selection
        let dimRect = CGRect(x: selection.minX, y: selection.minY - 17, width: 54, height: 14)
        color(0x0D111A, alpha: 0.86).setFill()
        rounded(dimRect, 4).fill()
        let dimAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]
        ("680 × 420" as NSString).draw(at: CGPoint(x: dimRect.minX + 5.5, y: dimRect.minY + 2), withAttributes: dimAttrs)

        // Selection outline & crisp white handles
        let outline = NSBezierPath(rect: selection)
        frameBlue.setStroke()
        outline.lineWidth = 1.4
        outline.stroke()
        for x in [selection.minX, selection.midX, selection.maxX] {
            for y in [selection.minY, selection.midY, selection.maxY] where x != selection.midX || y != selection.midY {
                let handle = NSBezierPath(ovalIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                NSColor.white.setFill()
                handle.fill()
                frameBlue.setStroke()
                handle.lineWidth = 1.2
                handle.stroke()
            }
        }

        // Sleek floating miniature glass toolbar
        let bar = CGRect(x: 184, y: 121, width: 158, height: 28)
        NSGraphicsContext.saveGraphicsState()
        let barShadow = NSShadow()
        barShadow.shadowOffset = CGSize(width: 0, height: -3)
        barShadow.shadowBlurRadius = 10
        barShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        barShadow.set()
        color(dark ? 0x1D222E : 0xFFFFFF, alpha: 0.96).setFill()
        rounded(bar, 8).fill()
        NSGraphicsContext.restoreGraphicsState()
        color(dark ? 0xFFFFFF : 0x000000, alpha: dark ? 0.14 : 0.08).setStroke()
        rounded(bar, 8).stroke()

        let icons = ["square", "arrow.up.right", "t.square", "arrow.down.to.line"]
        for (index, icon) in icons.enumerated() {
            let x = bar.minX + 10 + CGFloat(index) * 26
            if index == 1 {
                (dark ? frameBlue : glintBlue).withAlphaComponent(dark ? 0.22 : 0.13).setFill()
                rounded(CGRect(x: x - 4, y: bar.minY + 4, width: 20, height: 20), 5).fill()
            }
            if let image = symbol(icon, "", size: 11, weight: .medium) {
                let imageRect = CGRect(x: x + (12 - image.size.width) / 2, y: bar.midY - image.size.height / 2,
                                       width: image.size.width, height: image.size.height)
                let tint: NSColor = index == 1 ? (dark ? frameBlue : glintBlue)
                    : (dark ? color(0xD8E2F2) : color(0x374151))
                drawTinted(image, in: imageRect, color: tint)
            }
        }

        // Mini primary checkmark pill on right of toolbar
        let okRect = CGRect(x: bar.maxX - 36, y: bar.minY + 4, width: 30, height: 20)
        glintBlue.setFill()
        rounded(okRect, 5).fill()
        if let check = symbol("checkmark", "", size: 10, weight: .bold) {
            let r = CGRect(x: okRect.midX - check.size.width / 2, y: okRect.midY - check.size.height / 2,
                           width: check.size.width, height: check.size.height)
            drawTinted(check, in: r, color: .white)
        }

        // Outer crisp hairline border on stage
        GlintTheme.cardBorder.setStroke()
        stage.lineWidth = 1
        stage.stroke()
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(),
       let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
