import AppKit

/// Modern craft macOS welcome experience (inspired by recent.design / Raycast / Shottr):
/// atmospheric hero icon, 3-up Duotone Bento capability cards, tactile keycap bar, and live permission CTA.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow, content: NSView
    private let statusDot = WelcomeStatusPill()
    private let primary = ActionPillButton(title: "打开系统设置", style: .primary)
    private let access: () -> Bool, requestAccess: () -> Void, done: (Bool) -> Void
    private var requested = false
    private let shortcutDisplay: String?

    init(shortcut: String?, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        shortcutDisplay = shortcut; self.access = access; self.requestAccess = requestAccess; self.done = done
        let frame = CGRect(x: 0, y: 0, width: 520, height: 432)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        content = WelcomeHeroCanvas(frame: frame); super.init()
        window.title = "欢迎使用 Glint"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.contentView = content; window.delegate = self

        // 1. Centered App Icon + Two-Tone Editorial Headline
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 128))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: (frame.width - 62) / 2, y: 38, width: 62, height: 62)
        content.addSubview(iconView)

        let center = NSMutableParagraphStyle(); center.alignment = .center
        let full = NSMutableAttributedString(string: "Welcome to ", attributes: [
            .font: NSFont.systemFont(ofSize: 25, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: center
        ])
        full.append(NSAttributedString(string: "Glint", attributes: [
            .font: NSFont.systemFont(ofSize: 25, weight: .bold),
            .foregroundColor: dynamicColor(light: glintBlue, dark: frameBlue), .paragraphStyle: center
        ]))
        let headline = NSTextField(labelWithString: ""); headline.attributedStringValue = full
        headline.frame = CGRect(x: 40, y: 108, width: frame.width - 80, height: 34); content.addSubview(headline)

        content.addSubview(makeLabel("驻留菜单栏的轻量原生截图、标注与录屏工具", size: 13, color: .secondaryLabelColor,
                                     align: .center, frame: CGRect(x: 40, y: 144, width: frame.width - 80, height: 18)))

        // 2. 3-Up Tactile Duotone Bento Capability Cards
        let margin: CGFloat = 24, gap: CGFloat = 10, cardW = (frame.width - margin * 2 - gap * 2) / 3
        let features: [(String, String, String)] = [
            ("crop", "即时框选标注", "箭头、文字、打码与钉图"),
            ("arrow.up.and.down.text.horizontal", "双向滚动长图", "无缝拼接与离线 OCR"),
            ("record.circle", "智能选区录屏", "识窗全屏、MP4 与 GIF")
        ]
        for (i, (icon, title, sub)) in features.enumerated() {
            let card = WelcomeFeatureCard(icon: icon, title: title, subtitle: sub)
            card.frame = CGRect(x: margin + CGFloat(i) * (cardW + gap), y: 182, width: cardW, height: 84)
            content.addSubview(card)
        }

        // 3. Recessed Shortcut & Permission Strip
        let strip = CardView(frame: CGRect(x: margin, y: 280, width: frame.width - margin * 2, height: 48), radius: 11)
        content.addSubview(strip)

        let badge = MenuBarIdentityBadge(frame: CGRect(x: 14, y: 12, width: 24, height: 24))
        strip.addSubview(badge)
        if let shortcut, !shortcut.isEmpty {
            strip.addSubview(makeLabel("随时按", size: 12.5, color: .secondaryLabelColor, frame: CGRect(x: 46, y: 15, width: 42, height: 18)))
            let keys = KeycapRow(shortcut: shortcut, height: 24, fontSize: 11.5)
            keys.frame.origin = CGPoint(x: 90, y: 12); strip.addSubview(keys)
            strip.addSubview(makeLabel("开始截图", size: 12.5, color: .secondaryLabelColor, frame: CGRect(x: keys.frame.maxX + 8, y: 15, width: 64, height: 18)))
        } else {
            strip.addSubview(makeLabel("点击菜单栏图标开始，或前往设置绑定快捷键", size: 12, color: .secondaryLabelColor,
                                       frame: CGRect(x: 46, y: 15, width: 264, height: 18)))
        }
        statusDot.frame = CGRect(x: strip.bounds.width - 144, y: 12, width: 132, height: 24)
        strip.addSubview(statusDot)

        // 4. Calm Action Row
        let btnW: CGFloat = 136, btnH: CGFloat = 36, btnGap: CGFloat = 12
        let leftX = (frame.width - (btnW * 2 + btnGap)) / 2
        let later = ActionPillButton(title: "稍后", style: .secondary, target: self, action: #selector(skip))
        later.cornerRadius = 9; later.fontSize = 13; later.frame = CGRect(x: leftX, y: 348, width: btnW, height: btnH)
        content.addSubview(later)

        primary.target = self; primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary"); primary.keyEquivalent = "\r"
        primary.cornerRadius = 9; primary.fontSize = 13; primary.frame = CGRect(x: leftX + btnW + btnGap, y: 348, width: btnW, height: btnH)
        content.addSubview(primary)

        content.addSubview(makeLabel("100% 本地离线运行 · 无网络请求 · 截图默认仅写入剪贴板", size: 11, color: .tertiaryLabelColor,
                                     align: .center, frame: CGRect(x: 30, y: 398, width: frame.width - 60, height: 16)))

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
        primary.title = granted ? "试一次" : "打开系统设置"
        statusDot.granted = granted
        statusDot.requested = requested
        primary.needsDisplay = true
    }
}

private final class WelcomeHeroCanvas: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.082, green: 0.088, blue: 0.105, alpha: 1) : NSColor(srgbRed: 0.962, green: 0.966, blue: 0.976, alpha: 1)).setFill()
        bounds.fill()
        // Silky edge-free radial ambient halo behind the Glint app icon
        if let ctx = NSGraphicsContext.current?.cgContext,
           let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [(dark ? frameBlue : glintBlue).withAlphaComponent(dark ? 0.16 : 0.09).cgColor,
                                          (dark ? frameBlue : glintBlue).withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 1]) {
            let center = CGPoint(x: bounds.midX, y: 74)
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 8, endCenter: center, endRadius: 230, options: [])
        }

        // Handcrafted Shottr-inspired ultra-light line-art icon constellation framing the canvas
        let stroke = (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? 0.095 : 0.09)
        let doodles: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            // Top-left & top-right airy constellation (avoiding traffic lights at top-left)
            ("crop", 96, 46, 24, -14),
            ("sparkles", 148, 30, 18, 12),
            ("pencil.and.outline", 36, 102, 24, 18),
            ("viewfinder", 76, 148, 22, -10),
            ("camera", 424, 46, 26, 14),
            ("arrow.up.right.square", 478, 92, 22, -16),
            ("highlighter", 374, 34, 19, -8),
            ("macwindow", 448, 146, 22, 10),
            // Bottom-left & bottom-right craft vignettes flanking the buttons
            ("magnifyingglass", 32, 354, 26, -16),
            ("scissors", 86, 376, 22, 14),
            ("pin", 44, 404, 20, -22),
            ("ruler", 140, 396, 20, 8),
            ("doc.text.viewfinder", 386, 394, 20, -10),
            ("record.circle", 436, 374, 22, 12),
            ("eyedropper", 482, 352, 24, 22),
            ("wand.and.stars", 476, 404, 20, -14)
        ]
        for (name, x, y, sz, ang) in doodles {
            guard let img = symbol(name, "", size: sz, weight: .ultraLight),
                  let ctx = NSGraphicsContext.current?.cgContext else { continue }
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: ang * .pi / 180)
            drawTinted(img, in: CGRect(x: -img.size.width / 2, y: -img.size.height / 2,
                                       width: img.size.width, height: img.size.height), color: stroke)
            ctx.restoreGState()
        }
    }
}

private final class WelcomeFeatureCard: NSView {
    let icon: String, title: String, subtitle: String
    override var isFlipped: Bool { true }
    init(icon: String, title: String, subtitle: String) {
        self.icon = icon; self.title = title; self.subtitle = subtitle; super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 11)
        GlintTheme.cardFill.setFill(); s.fill()
        GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
        let accent = dark ? frameBlue : glintBlue
        _ = DuotoneIcons.draw(icon, in: CGRect(x: 13, y: 13, width: 20, height: 20), primary: accent, secondaryAlpha: 0.18)
        (title as NSString).draw(at: CGPoint(x: 13, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: NSColor.labelColor])
        (subtitle as NSString).draw(at: CGPoint(x: 13, y: 58), withAttributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: NSColor.secondaryLabelColor])
    }
}

private final class WelcomeStatusPill: NSView {
    var granted = false { didSet { needsDisplay = true } }
    var requested = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let txt = granted ? "屏幕录制已就绪" : (requested ? "授权后请重启" : "需开启屏幕录制")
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
        (GlintTheme.isDark(effectiveAppearance) ? NSColor(srgbRed: 0.24, green: 0.27, blue: 0.34, alpha: 1) : NSColor(srgbRed: 0.28, green: 0.31, blue: 0.37, alpha: 1)).setFill()
        rounded(bounds, 6).fill()
        let g = glintGlyph(size: 14, color: .white); g.isTemplate = false; g.draw(in: CGRect(x: 5, y: 5, width: 14, height: 14))
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
