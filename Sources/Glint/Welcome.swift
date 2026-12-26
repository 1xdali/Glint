import AppKit

@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: NSView
    private let status = NSTextField(labelWithString: "")
    private let primary = ShottrButton(title: "打开系统设置", emphasized: true)
    private let access: () -> Bool
    private let requestAccess: () -> Void
    private let done: (Bool) -> Void
    private var requested = false
    private let shortcutDisplay: String

    init(shortcut: String, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        self.shortcutDisplay = shortcut
        self.access = access
        self.requestAccess = requestAccess
        self.done = done
        let frame = CGRect(x: 0, y: 0, width: 520, height: 356)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = ShottrWelcomeCanvas(frame: frame)
        super.init()
        window.title = "Glint"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.delegate = self

        // Editorial two-tone headline: "Welcome to Glint"
        let headline = NSTextField(labelWithString: "")
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let full = NSMutableAttributedString()
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 27, weight: .regular),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: centered
        ]
        let brandAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 27, weight: .semibold),
            .foregroundColor: NSColor(name: nil) { app in
                GlintTheme.isDark(app)
                    ? NSColor(srgbRed: 0.36, green: 0.65, blue: 1.0, alpha: 1)
                    : glintBlue
            },
            .paragraphStyle: centered
        ]
        full.append(NSAttributedString(string: "Welcome to ", attributes: baseAttrs))
        full.append(NSAttributedString(string: "Glint", attributes: brandAttrs))
        headline.attributedStringValue = full
        headline.frame = CGRect(x: 40, y: 54, width: frame.width - 80, height: 36)
        content.addSubview(headline)

        // Poised two-line indie subtitle
        let subtitle = NSTextField(wrappingLabelWithString: "驻留在菜单栏的轻盈截图与标注工具\n按 \(shortcut) 随时框选屏幕")
        subtitle.font = .systemFont(ofSize: 13.5, weight: .regular)
        subtitle.textColor = .secondaryLabelColor
        subtitle.alignment = .center
        subtitle.frame = CGRect(x: 80, y: 100, width: frame.width - 160, height: 42)
        content.addSubview(subtitle)

        // Signature menu-bar G-monitor glyph badge (like Shottr's tiny [S] badge)
        let badge = MenuBarIdentityBadge(frame: CGRect(x: (frame.width - 26) / 2, y: 152, width: 26, height: 26))
        content.addSubview(badge)

        // Two calm, hairline-bordered centered buttons (direct subviews of content)
        let buttonW: CGFloat = 148
        let buttonH: CGFloat = 38
        let gap: CGFloat = 14
        let leftX = (frame.width - (buttonW * 2 + gap)) / 2

        let later = ShottrButton(title: "稍后", emphasized: false)
        later.target = self
        later.action = #selector(skip)
        later.frame = CGRect(x: leftX, y: 214, width: buttonW, height: buttonH)
        content.addSubview(later)

        primary.target = self
        primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary")
        primary.keyEquivalent = "\r"
        primary.frame = CGRect(x: leftX + buttonW + gap, y: 214, width: buttonW, height: buttonH)
        content.addSubview(primary)

        // Quiet centered status caption
        status.font = .systemFont(ofSize: 11.5)
        status.textColor = .tertiaryLabelColor
        status.alignment = .center
        status.frame = CGRect(x: 60, y: 268, width: frame.width - 120, height: 18)
        content.addSubview(status)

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
            status.stringValue = "已授权屏幕录制 · 随时按下 \(shortcutDisplay) 开始"
        } else {
            primary.title = "打开系统设置"
            status.stringValue = requested ? "授权后如有提示，请重新打开 Glint" : "截图需要系统「屏幕录制」权限"
        }
        primary.needsDisplay = true
    }
}

private final class MenuBarIdentityBadge: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let bg = dark ? NSColor(srgbRed: 0.24, green: 0.27, blue: 0.34, alpha: 1)
            : NSColor(srgbRed: 0.28, green: 0.31, blue: 0.37, alpha: 1)
        bg.setFill()
        rounded(bounds, 6).fill()
        let glyph = glintGlyph(size: 16, color: .white)
        glyph.isTemplate = false
        glyph.draw(in: CGRect(x: 5, y: 5, width: 16, height: 16))
    }
}

private final class ShottrButton: NSButton {
    let emphasized: Bool
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(title: String, emphasized: Bool) {
        self.emphasized = emphasized
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 8)

        let fill: NSColor
        let border: NSColor
        let textColor: NSColor

        if emphasized {
            let accent = dark ? NSColor(srgbRed: 0.24, green: 0.50, blue: 0.98, alpha: 1) : glintBlue
            fill = hover ? accent.withAlphaComponent(dark ? 0.24 : 0.12)
                : (dark ? accent.withAlphaComponent(0.16) : accent.withAlphaComponent(0.06))
            border = accent.withAlphaComponent(hover ? 0.65 : 0.40)
            textColor = dark ? NSColor(srgbRed: 0.55, green: 0.78, blue: 1.0, alpha: 1) : accent
        } else {
            fill = hover
                ? (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.035))
                : (dark ? NSColor.white.withAlphaComponent(0.03) : NSColor.white)
            border = dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.11)
            textColor = .secondaryLabelColor
        }

        fill.setFill()
        shape.fill()
        border.setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let font = NSFont.systemFont(ofSize: 13.5, weight: emphasized ? .medium : .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                             y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }
}

/// Pure serene white/obsidian canvas with ultra-delicate architectural line-art doodles along the bottom edge,
/// inspired by Shottr's iconic handcrafted indie-Mac welcome card.
private final class ShottrWelcomeCanvas: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.10, green: 0.11, blue: 0.135, alpha: 1) : NSColor.white).setFill()
        bounds.fill()

        let stroke = (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? 0.10 : 0.11)
        stroke.setStroke()

        // Delicate craft line-art vignettes framing bottom-left & bottom-right
        drawDoodle(symbol: "viewfinder", at: CGPoint(x: 24, y: 294), size: 32, angle: -12, color: stroke)
        drawDoodle(symbol: "crop", at: CGPoint(x: 78, y: 314), size: 26, angle: 14, color: stroke)
        drawDoodle(symbol: "magnifyingglass", at: CGPoint(x: 132, y: 318), size: 28, angle: -18, color: stroke)
        drawDoodle(symbol: "pencil.and.outline", at: CGPoint(x: 42, y: 244), size: 24, angle: 22, color: stroke)
        drawDoodle(symbol: "scissors", at: CGPoint(x: 196, y: 322), size: 24, angle: -8, color: stroke)

        drawDoodle(symbol: "ruler", at: CGPoint(x: 314, y: 322), size: 26, angle: 16, color: stroke)
        drawDoodle(symbol: "arrow.up.right.square", at: CGPoint(x: 374, y: 316), size: 25, angle: -14, color: stroke)
        drawDoodle(symbol: "camera", at: CGPoint(x: 432, y: 306), size: 30, angle: 12, color: stroke)
        drawDoodle(symbol: "sparkles", at: CGPoint(x: 472, y: 254), size: 22, angle: -10, color: stroke)
        drawDoodle(symbol: "eyedropper", at: CGPoint(x: 476, y: 314), size: 24, angle: 24, color: stroke)
    }

    private func drawDoodle(symbol name: String, at point: CGPoint, size: CGFloat, angle: CGFloat, color: NSColor) {
        guard let image = symbol(name, "", size: size, weight: .ultraLight),
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: angle * .pi / 180)
        let rect = CGRect(x: -image.size.width / 2, y: -image.size.height / 2,
                          width: image.size.width, height: image.size.height)
        drawTinted(image, in: rect, color: color)
        context.restoreGState()
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(),
       let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
