import AppKit
import ServiceManagement

/// Refined Linear/Raycast-grade macOS onboarding: Hero + 3-row actionable setup checklist
/// (Screen Permission, Editable Capture Shortcut, Launch at Login) + instant "Try once" CTA.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    let window: NSWindow, content: NSView
    private let permPill = WelcomePermissionControl()
    private let shortcutBtn: WelcomeShortcutButton
    private let loginSwitch = NSSwitch()
    private let primary = ActionPillButton(title: "", style: .primary)
    private let access: () -> Bool, requestAccess: () -> Void, done: (Bool) -> Void
    private let onRegisterShortcut: ((Shortcut) -> Bool)?
    private let onClearShortcut: (() -> Void)?
    private var requested = false
    private(set) var recording = false
    private var keyMonitor: Any?
    private(set) var shortcutDisplay: String?

    init(shortcut: String?, access: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         requestAccess: @escaping () -> Void = openScreenPermissionSettings,
         onRegisterShortcut: ((Shortcut) -> Bool)? = nil,
         onClearShortcut: (() -> Void)? = nil,
         done: @escaping (Bool) -> Void) {
        shortcutDisplay = shortcut; self.access = access; self.requestAccess = requestAccess
        self.onRegisterShortcut = onRegisterShortcut; self.onClearShortcut = onClearShortcut; self.done = done
        let frame = CGRect(x: 0, y: 0, width: 472, height: 420)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        content = WelcomeHeroCanvas(frame: frame)
        shortcutBtn = WelcomeShortcutButton(shortcut: shortcut, editable: onRegisterShortcut != nil)
        super.init()
        window.title = "Glint"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false; window.contentView = content; window.delegate = self

        // 1. Hero Icon + Localized Headline + Capability Strip
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 128))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: (frame.width - 54) / 2, y: 30, width: 54, height: 54)
        content.addSubview(iconView)

        let center = NSMutableParagraphStyle(); center.alignment = .center
        let full = NSMutableAttributedString(string: t("欢迎使用 ", "Welcome to "), attributes: [
            .font: NSFont.systemFont(ofSize: 22, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: center
        ])
        full.append(NSAttributedString(string: "Glint", attributes: [
            .font: NSFont.systemFont(ofSize: 22, weight: .bold),
            .foregroundColor: dynamicColor(light: glintBlue, dark: frameBlue), .paragraphStyle: center
        ]))
        let headline = NSTextField(labelWithString: ""); headline.attributedStringValue = full
        headline.frame = CGRect(x: 32, y: 92, width: frame.width - 64, height: 28); content.addSubview(headline)

        let capStrip = WelcomeCapabilityStrip(items: [
            t("截图标注", "Annotate"),
            t("滚动长图", "Scroll"),
            t("点选 OCR", "Pick OCR"),
            t("选区录屏", "Record")
        ])
        capStrip.frame = CGRect(x: 24, y: 126, width: frame.width - 48, height: 22)
        content.addSubview(capStrip)

        // 2. Unified 3-Row Actionable Setup Checklist Card
        let margin: CGFloat = 24, cardW = frame.width - margin * 2, rowH: CGFloat = 52
        let card = CardView(frame: CGRect(x: margin, y: 162, width: cardW, height: rowH * 3), radius: 12)
        content.addSubview(card)

        // Row 1: Screen Recording Permission
        addChecklistRow(to: card, y: 0, icon: "record.circle",
                        title: t("录屏权限", "Screen Access"),
                        subtitle: t("仅在你触发截图时读取画面", "Only read when you capture"))
        permPill.frame = CGRect(x: cardW - 110, y: 13, width: 96, height: 26)
        permPill.onGrant = { [weak self] in
            guard let self else { return }
            self.requested = true
            self.requestAccess()
            self.refreshPermission()
        }
        card.addSubview(permPill)
        card.addSubview(HairlineView(frame: CGRect(x: 16, y: rowH, width: cardW - 32, height: 1)))

        // Row 2: Capture Shortcut (Click to Record Inline)
        addChecklistRow(to: card, y: rowH, icon: "crop",
                        title: t("截图快捷键", "Capture Shortcut"),
                        subtitle: t("点击右侧可直接修改按键", "Click to customize hotkey"))
        shortcutBtn.frame = CGRect(x: cardW - 168, y: rowH + 11, width: 154, height: 30)
        shortcutBtn.onClick = { [weak self] in self?.toggleRecording() }
        card.addSubview(shortcutBtn)
        card.addSubview(HairlineView(frame: CGRect(x: 16, y: rowH * 2, width: cardW - 32, height: 1)))

        // Row 3: Launch at Login
        addChecklistRow(to: card, y: rowH * 2, icon: "power",
                        title: t("开机自动启动", "Launch at Login"),
                        subtitle: t("常驻顶部菜单栏，随按随截", "Stay ready in your menu bar"))
        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: cardW - 16 - loginSwitch.frame.width, y: rowH * 2 + (rowH - loginSwitch.frame.height) / 2))
        loginSwitch.target = self; loginSwitch.action = #selector(toggleLogin)
        card.addSubview(loginSwitch)

        // 3. Action Footer
        let btnW: CGFloat = 148, btnH: CGFloat = 36, btnGap: CGFloat = 12, leftX = (frame.width - (btnW * 2 + btnGap)) / 2
        let later = ActionPillButton(title: t("稍后再说", "Later"), style: .secondary, target: self, action: #selector(skip))
        later.cornerRadius = 9; later.fontSize = 13; later.frame = CGRect(x: leftX, y: 338, width: btnW, height: btnH)
        content.addSubview(later)

        primary.target = self; primary.action = #selector(performPrimary)
        primary.identifier = NSUserInterfaceItemIdentifier("welcome-primary"); primary.keyEquivalent = "\r"
        primary.cornerRadius = 9; primary.fontSize = 13; primary.frame = CGRect(x: leftX + btnW + btnGap, y: 338, width: btnW, height: btnH)
        content.addSubview(primary)

        let foot = makeLabel(t("可随时在顶部菜单栏的「设置」中调整所有选项", "Change any option anytime from the menu bar Settings"),
                             size: 11, color: .tertiaryLabelColor, align: .center,
                             frame: CGRect(x: 24, y: 388, width: frame.width - 48, height: 15))
        content.addSubview(foot)

        refreshPermission()
        refreshLogin()
        NotificationCenter.default.addObserver(self, selector: #selector(appActive), name: NSApplication.didBecomeActiveNotification, object: NSApp)
        window.center()
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        NotificationCenter.default.removeObserver(self)
    }

    private func addChecklistRow(to card: NSView, y: CGFloat, icon: String, title: String, subtitle: String) {
        card.addSubview(WelcomeRowIcon(name: icon, frame: CGRect(x: 15, y: y + 16, width: 20, height: 20)))
        card.addSubview(makeLabel(title, size: 13, weight: .medium, color: .labelColor,
                                  frame: CGRect(x: 45, y: y + 9, width: 170, height: 17)))
        card.addSubview(makeLabel(subtitle, size: 11, color: .tertiaryLabelColor,
                                  frame: CGRect(x: 45, y: y + 27, width: 210, height: 15)))
    }

    func windowDidBecomeKey(_ n: Notification) { refreshPermission(); refreshLogin() }
    func windowDidResignKey(_ n: Notification) { stopRecording() }
    func windowWillClose(_ n: Notification) { stopRecording() }
    @objc private func appActive() { if window.isVisible { refreshPermission(); refreshLogin() } }
    func windowShouldClose(_ s: NSWindow) -> Bool { stopRecording(); done(false); return false }
    @objc private func skip() { stopRecording(); done(false) }
    @objc private func performPrimary() { stopRecording(); if access() { done(true) } else { requested = true; requestAccess(); refreshPermission() } }

    func toggleRecording() {
        guard onRegisterShortcut != nil else { return }
        if recording { stopRecording() } else { startRecording() }
    }

    func startRecording() {
        guard onRegisterShortcut != nil else { return }
        stopRecording()
        recording = true
        shortcutBtn.update(shortcut: shortcutDisplay, recording: true, hint: t("请按快捷键 · ⌫", "Press keys · ⌫"))
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.recording, e.window == self.window else { return e }
            if e.keyCode == 53 { self.stopRecording() }
            else if e.keyCode == 51 || e.keyCode == 117 { self.clearShortcut() }
            else if let k = Shortcut(event: e) { self.receive(k) }
            else { self.shortcutBtn.update(shortcut: self.shortcutDisplay, recording: true, hint: t("需含 ⌘/⌥/⌃", "Add ⌘/⌥/⌃"), isError: true) }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard recording, let onRegisterShortcut else { return }
        guard onRegisterShortcut(key) else {
            shortcutBtn.update(shortcut: shortcutDisplay, recording: true, hint: t("已被占用", "Taken"), isError: true)
            return
        }
        shortcutDisplay = key.display
        stopRecording()
    }

    private func clearShortcut() {
        onClearShortcut?()
        shortcutDisplay = nil
        stopRecording()
    }

    func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        recording = false
        shortcutBtn.update(shortcut: shortcutDisplay, recording: false, hint: nil)
    }

    private func refreshPermission() {
        let granted = access()
        primary.title = granted ? t("开始第一次截图", "Try Glint") : t("授权录屏权限", "Grant Access")
        permPill.granted = granted
        permPill.requested = requested
        primary.needsDisplay = true
    }

    private func refreshLogin() {
        let st = SMAppService.mainApp.status
        loginSwitch.state = (st == .enabled || st == .requiresApproval) ? .on : .off
    }

    @objc private func toggleLogin() {
        do {
            if loginSwitch.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {}
        refreshLogin()
    }
}

private final class WelcomeRowIcon: NSView {
    let name: String
    override var isFlipped: Bool { true }
    init(name: String, frame: CGRect) { self.name = name; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        _ = DuotoneIcons.draw(name, in: bounds, primary: accent, secondaryAlpha: 0.18)
    }
}

private final class WelcomeCapabilityStrip: NSView {
    let items: [String]
    override var isFlipped: Bool { true }
    init(items: [String]) { self.items = items; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let gap: CGFloat = 6, padX: CGFloat = 9, pillH: CGFloat = 20
        let widths = items.map { ($0 as NSString).size(withAttributes: attrs).width + padX * 2 }
        let totalW = widths.reduce(0, +) + gap * CGFloat(max(0, items.count - 1))
        var x = ((bounds.width - totalW) / 2).rounded()

        let fill = dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.black.withAlphaComponent(0.04)
        let border = dark ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.07)
        for (item, w) in zip(items, widths) {
            let r = CGRect(x: x, y: ((bounds.height - pillH) / 2).rounded(), width: w, height: pillH)
            let p = rounded(r, pillH / 2)
            fill.setFill(); p.fill()
            border.setStroke(); p.lineWidth = 0.7; p.stroke()
            let ns = item as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(at: CGPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
            x += w + gap
        }
    }
}

private final class WelcomePermissionControl: HoverView {
    var granted = false { didSet { needsDisplay = true; window?.invalidateCursorRects(for: self) } }
    var requested = false { didSet { needsDisplay = true } }
    var onGrant: () -> Void = {}

    override func resetCursorRects() {
        if !granted { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseUp(with event: NSEvent) {
        guard !granted, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onGrant()
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        if granted {
            let txt = t("已就绪", "Ready") as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: glintGreen
            ]
            let sz = txt.size(withAttributes: attrs)
            let pillW = sz.width + 24, pillH: CGFloat = 24
            let r = CGRect(x: bounds.width - pillW, y: ((bounds.height - pillH) / 2).rounded(), width: pillW, height: pillH)
            let p = rounded(r, pillH / 2)
            glintGreen.withAlphaComponent(dark ? 0.16 : 0.10).setFill(); p.fill()
            glintGreen.withAlphaComponent(dark ? 0.30 : 0.22).setStroke(); p.lineWidth = 0.75; p.stroke()
            glintGreen.setFill()
            NSBezierPath(ovalIn: CGRect(x: r.minX + 8, y: r.midY - 3, width: 6, height: 6)).fill()
            txt.draw(at: CGPoint(x: r.minX + 18, y: r.midY - sz.height / 2), withAttributes: attrs)
        } else {
            let accent = dark ? frameBlue : glintBlue
            let txt = (requested ? t("重新打开", "Reopen") : t("去授权…", "Grant…")) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: accent
            ]
            let sz = txt.size(withAttributes: attrs)
            let pillW = max(66, sz.width + 20), pillH: CGFloat = 24
            let r = CGRect(x: bounds.width - pillW, y: ((bounds.height - pillH) / 2).rounded(), width: pillW, height: pillH)
            let p = rounded(r, 7)
            accent.withAlphaComponent(hover ? (dark ? 0.22 : 0.14) : (dark ? 0.14 : 0.08)).setFill(); p.fill()
            accent.withAlphaComponent(dark ? 0.42 : 0.30).setStroke(); p.lineWidth = 0.85; p.stroke()
            txt.draw(at: CGPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
        }
    }
}

private final class WelcomeShortcutButton: HoverView {
    private var shortcut: String?
    private let editable: Bool
    private var recording = false
    private var hint: String?
    private var isError = false
    var onClick: () -> Void = {}

    init(shortcut: String?, editable: Bool) {
        self.shortcut = shortcut
        self.editable = editable
        super.init(frame: .zero)
        toolTip = editable ? t("点击修改截图快捷键", "Click to change capture shortcut") : nil
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(shortcut: String?, recording: Bool, hint: String?, isError: Bool = false) {
        self.shortcut = shortcut
        self.recording = recording
        self.hint = hint
        self.isError = isError
        needsDisplay = true
    }

    override func resetCursorRects() {
        if editable { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseUp(with event: NSEvent) {
        guard editable, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue

        if recording {
            let pill = rounded(bounds.insetBy(dx: 0.5, dy: 2.5), 7)
            let strokeColor: NSColor = isError ? glintRed : accent
            strokeColor.withAlphaComponent(dark ? 0.16 : 0.09).setFill(); pill.fill()
            strokeColor.withAlphaComponent(0.85).setStroke(); pill.lineWidth = 1.25; pill.stroke()
            let txt = (hint ?? t("请按快捷键…", "Press keys…")) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: isError ? glintRed : accent
            ]
            let sz = txt.size(withAttributes: attrs)
            txt.draw(at: CGPoint(x: bounds.midX - sz.width / 2, y: ((bounds.height - sz.height) / 2).rounded()), withAttributes: attrs)
            return
        }

        // Right-aligned crisp keycaps (zero nested outer box on hover — keycaps themselves light up cleanly)
        if let shortcut, !shortcut.isEmpty {
            let keys = shortcut.map(String.init)
            let kAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: (editable && hover) ? accent : NSColor.labelColor
            ]
            let widths = keys.map { max(22, ($0 as NSString).size(withAttributes: kAttrs).width + 10) }
            let totalKeysW = widths.reduce(0, +) + CGFloat(max(0, keys.count - 1)) * 4
            let keyBg = (editable && hover)
                ? accent.withAlphaComponent(dark ? 0.16 : 0.085)
                : (dark ? NSColor.white.withAlphaComponent(0.085) : NSColor.black.withAlphaComponent(0.045))
            let keyBorder = (editable && hover)
                ? accent.withAlphaComponent(dark ? 0.65 : 0.50)
                : (dark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.095))
            var x = bounds.width - totalKeysW
            for (i, (k, cw)) in zip(keys, widths).enumerated() {
                if i > 0 { x += 4 }
                let ch: CGFloat = 23
                let cr = CGRect(x: x, y: ((bounds.height - ch) / 2).rounded(), width: cw, height: ch)
                let cp = rounded(cr, 6)
                keyBg.setFill(); cp.fill()
                keyBorder.setStroke(); cp.lineWidth = (editable && hover) ? 1.0 : 0.75; cp.stroke()
                let ns = k as NSString
                let sz = ns.size(withAttributes: kAttrs)
                ns.draw(at: CGPoint(x: cr.midX - sz.width / 2, y: cr.midY - sz.height / 2), withAttributes: kAttrs)
                x += cw
            }
        } else {
            let txt = (editable ? t("设置快捷键", "Set Hotkey") : t("未设置", "None")) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: (editable && hover) ? accent : NSColor.secondaryLabelColor
            ]
            let sz = txt.size(withAttributes: attrs)
            let pillW = sz.width + 18, pillH: CGFloat = 24
            let r = CGRect(x: bounds.width - pillW, y: ((bounds.height - pillH) / 2).rounded(), width: pillW, height: pillH)
            let p = rounded(r, 7)
            (hover ? GlintTheme.controlHover : GlintTheme.controlFill).setFill(); p.fill()
            GlintTheme.controlBorder.setStroke(); p.lineWidth = 0.8; p.stroke()
            txt.draw(at: CGPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
        }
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
            let center = CGPoint(x: bounds.midX, y: 66)
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 8, endCenter: center, endRadius: 210, options: [])
        }
        let stroke = (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? 0.08 : 0.07)
        let doodles: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            ("crop", 86, 40, 21, -14), ("arrow.up.right", 136, 28, 18, 10), ("pencil.tip", 34, 88, 20, 16),
            ("t.square", 68, 124, 18, -10), ("viewfinder", 386, 40, 21, 14), ("square", 436, 84, 19, -14),
            ("highlighter", 338, 30, 18, -8), ("macwindow", 408, 122, 18, 10),
            ("squareshape.split.3x3", 28, 354, 20, -14), ("pin", 74, 386, 18, 16),
            ("text.viewfinder", 398, 386, 18, -10), ("record.circle", 442, 356, 19, 12)
        ]
        for (name, x, y, sz, ang) in doodles {
            guard let ctx = NSGraphicsContext.current?.cgContext else { continue }
            ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.rotate(by: ang * .pi / 180)
            _ = DuotoneIcons.draw(name, in: CGRect(x: -sz / 2, y: -sz / 2, width: sz, height: sz), primary: stroke, secondaryAlpha: 0)
            ctx.restoreGState()
        }
    }
}

func openScreenPermissionSettings() {
    if !CGRequestScreenCaptureAccess(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
