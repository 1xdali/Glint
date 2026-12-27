import AppKit

/// Ultra-minimal Craft macOS welcome experience — minimal copy, crisp icon hierarchy, wireframe constellation.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow, content: NSView
    private let statusDot = WelcomeStatusPill()
    private let primary = ActionPillButton(title: "", style: .primary)
    private let access: () -> Bool, requestAccess: () -> Void, done: (Bool) -> Void
    private var requested = false
    private let shortcutDisplay: String?

    init(shortcut: String?, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        shortcutDisplay = shortcut; self.access = access; self.requestAccess = requestAccess; self.done = done
        let frame = CGRect(x: 0, y: 0, width: 480, height: 374)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        content = WelcomeHeroCanvas(frame: frame); super.init()
        window.title = "Glint"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.contentView = content; window.delegate = self

        let iconView = NSImageView(image: GlintIcon.selected.image(size: 128))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: (frame.width - 58) / 2, y: 40, width: 58, height: 58)
        content.addSubview(iconView)

        let center = NSMutableParagraphStyle(); center.alignment = .center
        let full = NSMutableAttributedString(string: "Welcome to ", attributes: [
            .font: NSFont.systemFont(ofSize: 24, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: center
        ])
        full.append(NSAttributedString(string: "Glint", attributes: [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold),
            .foregroundColor: dynamicColor(light: glintBlue, dark: frameBlue), .paragraphStyle: center
        ]))
        let headline = NSTextField(labelWithString: ""); headline.attributedStringValue = full
        headline.frame = CGRect(x: 40, y: 108, width: frame.width - 80, height: 32); content.addSubview(headline)

        // 3-Up minimal icon + title cards (zero subtitle noise!)
        let margin: CGFloat = 24, gap: CGFloat = 10, cardW = (frame.width - margin * 2 - gap * 2) / 3
        let features: [(String, String)] = [
            ("crop", t("截图与标注", "Capture")),
            ("arrow.up.and.down.text.horizontal", t("滚动与 OCR", "Scroll & OCR")),
            ("record.circle", t("选区录屏", "Record"))
        ]
        for (i, (icon, title)) in features.enumerated() {
            let card = WelcomeFeatureCard(icon: icon, title: title)
            card.frame = CGRect(x: margin + CGFloat(i) * (cardW + gap), y: 160, width: cardW, height: 68)
            content.addSubview(card)
        }

        // Clean shortcut + status bar
        let strip = CardView(frame: CGRect(x: margin, y: 242, width: frame.width - margin * 2, height: 46), radius: 10)
        content.addSubview(strip)
        strip.addSubview(MenuBarIdentityBadge(frame: CGRect(x: 13, y: 11, width: 24, height: 24)))
        if let shortcut, !shortcut.isEmpty {
            let keys = KeycapRow(shortcut: shortcut, height: 24, fontSize: 11.5)
            keys.frame.origin = CGPoint(x: 47, y: 11); strip.addSubview(keys)
        } else {
            strip.addSubview(makeLabel(t("菜单栏启动", "Menu bar"), size: 12, color: .secondaryLabelColor, frame: CGRect(x: 47, y: 14, width: 120, height: 18)))
        }
        statusDot.frame = CGRect(x: strip.bounds.width - 134, y: 11, width: 122, height: 24)
        strip.addSubview(statusDot)

        // Action Row
        let btnW: CGFloat = 136, btnH: CGFloat = 36, btnGap: CGFloat = 12, leftX = (frame.width - (btnW * 2 + btnGap)) / 2
        let later = ActionPillButton(title: t("稍后", "Later"), style: .secondary, target: self, action: #selector(skip))
        later.cornerRadius = 9; later.fontSize = 13; later.frame = CGRect(x: leftX, y: 310, width: btnW, height: btnH)
        content.addSubview(later)

        primary.target = self; primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary"); primary.keyEquivalent = "\r"
        primary.cornerRadius = 9; primary.fontSize = 13; primary.frame = CGRect(x: leftX + btnW + btnGap, y: 310, width: btnW, height: btnH)
        content.addSubview(primary)

        refreshPermission()
        NotificationCenter.default.addObserver(self, selector: #selector(appActive), name: NSApplication.didBecomeActiveNotification, object: NSApp)
        window.center()
    }

    func windowDidBecomeKey(_ n: Notification) { refreshPermission() }
    @objc private func appActive() { if window.isVisible { refreshPermission() } }
    func windowShouldClose(_ s: NSWindow) -> Bool { done(false); return false }
    @objc private func skip() { done(false) }
    @objc private func performPrimary() { if access() { done(true) } else { requested = true; requestAccess(); refreshPermission() } }

    private func refreshPermission() {
        let granted = access()
        primary.title = granted ? t("试一次", "Try Glint") : t("打开系统设置", "Open Settings")
        statusDot.granted = granted; statusDot.requested = requested
        primary.needsDisplay = true
    }
}

private final class WelcomeHeroCanvas: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        GlintTheme.windowCanvas.setFill(); bounds.fill()
        if let ctx = NSGraphicsContext.current?.cgContext,
           let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [(dark ? frameBlue : glintBlue).withAlphaComponent(dark ? 0.13 : 0.07).cgColor,
                                          (dark ? frameBlue : glintBlue).withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 1]) {
            let center = CGPoint(x: bounds.midX, y: 72)
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 8, endCenter: center, endRadius: 210, options: [])
        }
        let stroke = (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? 0.095 : 0.085)
        let doodles: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            ("crop", 92, 42, 22, -14), ("arrow.up.right", 142, 30, 19, 10), ("pencil.tip", 34, 92, 22, 16),
            ("t.square", 72, 134, 20, -10), ("viewfinder", 390, 42, 22, 14), ("square", 442, 88, 20, -14),
            ("highlighter", 342, 32, 19, -8), ("macwindow", 412, 132, 20, 10),
            ("squareshape.split.3x3", 28, 314, 22, -14), ("pin", 74, 344, 20, 16), ("circle", 34, 354, 18, -18),
            ("text.viewfinder", 404, 344, 20, -10), ("record.circle", 446, 316, 20, 12), ("display", 444, 354, 20, -12)
        ]
        for (name, x, y, sz, ang) in doodles {
            guard let ctx = NSGraphicsContext.current?.cgContext else { continue }
            ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.rotate(by: ang * .pi / 180)
            _ = DuotoneIcons.draw(name, in: CGRect(x: -sz / 2, y: -sz / 2, width: sz, height: sz), primary: stroke, secondaryAlpha: 0)
            ctx.restoreGState()
        }
    }
}

private final class WelcomeFeatureCard: NSView {
    let icon: String, title: String
    override var isFlipped: Bool { true }
    init(icon: String, title: String) { self.icon = icon; self.title = title; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 10)
        GlintTheme.cardFill.setFill(); s.fill(); GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
        if dark { NSColor.white.withAlphaComponent(0.055).setFill(); CGRect(x: 10, y: 1, width: bounds.width - 20, height: 0.8).fill() }
        let accent = dark ? frameBlue : glintBlue
        _ = DuotoneIcons.draw(icon, in: CGRect(x: (bounds.width - 20) / 2, y: 13, width: 20, height: 20), primary: accent, secondaryAlpha: 0.16)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: 41), withAttributes: attrs)
    }
}

private final class WelcomeStatusPill: NSView {
    var granted = false { didSet { needsDisplay = true } }
    var requested = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let txt = granted ? t("已授权", "Ready") : (requested ? t("请重启", "Reopen") : t("未授权", "No Access"))
        let dotColor = granted ? glintGreen : NSColor(srgbRed: 0.92, green: 0.56, blue: 0.12, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                    .foregroundColor: granted ? glintGreen : NSColor.secondaryLabelColor]
        let sz = (txt as NSString).size(withAttributes: attrs), sx = bounds.width - 12 - sz.width
        dotColor.setFill(); NSBezierPath(ovalIn: CGRect(x: sx, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill()
        (txt as NSString).draw(at: CGPoint(x: sx + 12, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class MenuBarIdentityBadge: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        (GlintTheme.isDark(effectiveAppearance) ? NSColor(srgbRed: 0.20, green: 0.21, blue: 0.24, alpha: 1) : NSColor(srgbRed: 0.24, green: 0.25, blue: 0.29, alpha: 1)).setFill()
        rounded(bounds, 6).fill()
        let g = glintGlyph(size: 14, color: .white); g.isTemplate = false; g.draw(in: CGRect(x: 5, y: 5, width: 14, height: 14))
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
