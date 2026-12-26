import AppKit

@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow, content: NSView
    private let status = makeLabel("", size: 11.5, color: .tertiaryLabelColor, align: .center)
    private let primary = ShottrButton(title: "打开系统设置", emphasized: true)
    private let access: () -> Bool, requestAccess: () -> Void, done: (Bool) -> Void
    private var requested = false
    private let shortcutDisplay: String

    init(shortcut: String, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings, done: @escaping (Bool) -> Void) {
        shortcutDisplay = shortcut; self.access = access; self.requestAccess = requestAccess; self.done = done
        let frame = CGRect(x: 0, y: 0, width: 520, height: 356)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = ShottrWelcomeCanvas(frame: frame); super.init()
        window.title = "Glint"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.contentView = content; window.delegate = self

        let center = NSMutableParagraphStyle(); center.alignment = .center
        let full = NSMutableAttributedString(string: "Welcome to ", attributes: [.font: NSFont.systemFont(ofSize: 27), .foregroundColor: NSColor.labelColor, .paragraphStyle: center])
        full.append(NSAttributedString(string: "Glint", attributes: [.font: NSFont.systemFont(ofSize: 27, weight: .semibold),
                                                                     .foregroundColor: dynamicColor(light: glintBlue, dark: frameBlue), .paragraphStyle: center]))
        let headline = NSTextField(labelWithString: ""); headline.attributedStringValue = full
        headline.frame = CGRect(x: 40, y: 54, width: frame.width - 80, height: 36); content.addSubview(headline)

        let sub = NSTextField(wrappingLabelWithString: "驻留在菜单栏的轻盈截图与标注工具\n按 \(shortcut) 随时框选屏幕")
        sub.font = .systemFont(ofSize: 13.5); sub.textColor = .secondaryLabelColor; sub.alignment = .center
        sub.frame = CGRect(x: 80, y: 100, width: frame.width - 160, height: 42); content.addSubview(sub)
        content.addSubview(MenuBarIdentityBadge(frame: CGRect(x: (frame.width - 26) / 2, y: 152, width: 26, height: 26)))

        let leftX = (frame.width - 310) / 2
        let later = ShottrButton(title: "稍后", emphasized: false)
        later.target = self; later.action = #selector(skip); later.frame = CGRect(x: leftX, y: 214, width: 148, height: 38); content.addSubview(later)
        primary.target = self; primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary"); primary.keyEquivalent = "\r"
        primary.frame = CGRect(x: leftX + 162, y: 214, width: 148, height: 38); content.addSubview(primary)
        status.frame = CGRect(x: 60, y: 268, width: frame.width - 120, height: 18); content.addSubview(status)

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
        primary.title = access() ? "试一次" : "打开系统设置"
        status.stringValue = access() ? "已授权屏幕录制 · 随时按下 \(shortcutDisplay) 开始" : (requested ? "授权后如有提示，请重新打开 Glint" : "截图需要系统「屏幕录制」权限")
        primary.needsDisplay = true
    }
}

private final class MenuBarIdentityBadge: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        (GlintTheme.isDark(effectiveAppearance) ? NSColor(srgbRed: 0.24, green: 0.27, blue: 0.34, alpha: 1) : NSColor(srgbRed: 0.28, green: 0.31, blue: 0.37, alpha: 1)).setFill()
        rounded(bounds, 6).fill()
        let g = glintGlyph(size: 16, color: .white); g.isTemplate = false; g.draw(in: CGRect(x: 5, y: 5, width: 16, height: 16))
    }
}

private final class ShottrButton: HoverButton {
    let emphasized: Bool
    init(title: String, emphasized: Bool) { self.emphasized = emphasized; super.init(frame: .zero); self.title = title; isBordered = false; setAccessibilityLabel(title) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 8), accent = dark ? frameBlue : glintBlue
        let (fill, border, fg): (NSColor, NSColor, NSColor) = emphasized
            ? (accent.withAlphaComponent(hover ? (dark ? 0.24 : 0.12) : (dark ? 0.16 : 0.06)), accent.withAlphaComponent(hover ? 0.65 : 0.40), accent)
            : (hover ? (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.035)) : (dark ? NSColor.white.withAlphaComponent(0.03) : .white),
               dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.11), .secondaryLabelColor)
        fill.setFill(); s.fill(); border.setStroke(); s.lineWidth = 1; s.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5, weight: emphasized ? .medium : .regular), .foregroundColor: fg]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class ShottrWelcomeCanvas: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.10, green: 0.11, blue: 0.135, alpha: 1) : .white).setFill(); bounds.fill()
        let stroke = (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.11)
        let doodles: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            ("viewfinder", 24, 294, 32, -12), ("crop", 78, 314, 26, 14), ("magnifyingglass", 132, 318, 28, -18),
            ("pencil.and.outline", 42, 244, 24, 22), ("scissors", 196, 322, 24, -8), ("ruler", 314, 322, 26, 16),
            ("arrow.up.right.square", 374, 316, 25, -14), ("camera", 432, 306, 30, 12), ("sparkles", 472, 254, 22, -10), ("eyedropper", 476, 314, 24, 24)
        ]
        for (name, x, y, sz, ang) in doodles {
            guard let img = symbol(name, "", size: sz, weight: .ultraLight), let ctx = NSGraphicsContext.current?.cgContext else { continue }
            ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.rotate(by: ang * .pi / 180)
            drawTinted(img, in: CGRect(x: -img.size.width / 2, y: -img.size.height / 2, width: img.size.width, height: img.size.height), color: stroke)
            ctx.restoreGState()
        }
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
