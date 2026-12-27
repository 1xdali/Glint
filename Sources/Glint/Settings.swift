import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum L { static let w: CGFloat = 524, h: CGFloat = 548, m: CGFloat = 22, inner: CGFloat = 480 }
    let window: NSWindow, content: NSView, preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var onClearShortcut: (ShortcutAction) -> Void = { _ in }
    var onShowGuide: () -> Void = {}
    var failed: Set<ShortcutAction> = []

    private let permissionCheck: () -> Bool
    private let permBtn = PermissionInlineLink()
    private var cards: [ShortcutAction: ShortcutBentoCard] = [:]
    private let dirPath = makeLabel("", size: 12, color: .secondaryLabelColor, align: .right)
    private let dirChoose = ActionPillButton(title: "选取…", style: .secondary)
    private var resetDir = NSButton(), ruleField = NSTextField()
    private var dateChip = MiniTokenChip(title: "{date}"), timeChip = MiniTokenChip(title: "{time}")
    private var example = makeLabel("", size: 10.5, color: .secondaryLabelColor, mono: true)
    private let copySaveSwitch = NSSwitch()
    private let copySaveSub = makeLabel("", size: 11, color: .secondaryLabelColor)
    private let accentSub = makeLabel("", size: 11, color: .secondaryLabelColor)
    private var accentBtns: [AccentJewelButton] = []
    private let loginSwitch = NSSwitch(), loginStatus = makeLabel("", size: 11, color: .secondaryLabelColor, align: .right)
    private let loginApproval = ActionPillButton(title: "打开设置…", style: .secondary)
    private var monitor: Any?
    private(set) var recording: ShortcutAction?

    static var appVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.2.0" }
    static var appBuild: String { (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "2" }

    init(preferences: Preferences, permissionCheck: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.preferences = preferences; self.permissionCheck = permissionCheck
        let bounds = CGRect(x: 0, y: 0, width: L.w, height: L.h)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        content = CraftCanvasView(frame: bounds)
        super.init()
        window.title = "Glint 设置"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.delegate = self; window.contentView = content

        // 1. Brand Header
        let hy: CGFloat = 34
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 84))
        iconView.imageScaling = .scaleProportionallyUpOrDown; iconView.frame = CGRect(x: L.m, y: hy, width: 42, height: 42)
        content.addSubview(iconView)
        let title = makeLabel("Glint", size: 16.5, weight: .semibold, frame: CGRect(x: 74, y: hy + 2, width: 42, height: 22))
        content.addSubview(title)
        let ver = VersionTag(text: "v\(Self.appVersion)"); ver.frame.origin = CGPoint(x: title.frame.maxX + 6, y: hy + 4); content.addSubview(ver)
        content.addSubview(makeLabel("轻量原生截图与标注工具", size: 11.5, color: .secondaryLabelColor, frame: CGRect(x: 74, y: hy + 24, width: 180, height: 15)))
        permBtn.target = self; permBtn.action = #selector(openPerm); permBtn.frame = CGRect(x: L.w - L.m - 156, y: hy + 9, width: 156, height: 24)
        content.addSubview(permBtn)

        // 2. 2-Up Bento Shortcut Cards
        let cardW = (L.inner - 12) / 2
        for (i, (act, icon, desc)) in [(.capture, "crop", "框选、标注与录屏"), (.display, "viewfinder", "一键截取当前屏幕")].enumerated() as EnumeratedSequence<[(ShortcutAction, String, String)]> {
            let c = ShortcutBentoCard(title: act.title, subtitle: desc, symbol: icon, shortcut: preferences.activeShortcut(act)?.display)
            c.frame = CGRect(x: L.m + CGFloat(i) * (cardW + 12), y: 92, width: cardW, height: 92)
            c.onRecord = { [weak self] in self?.startRecording(act) }
            c.onReset = { [weak self] in self?.resetShortcut(act) }
            c.onClear = { [weak self] in self?.clearShortcut(act) }
            content.addSubview(c); cards[act] = c
        }

        // 3. Storage & Naming Card
        let sCard = CraftCardView(frame: CGRect(x: L.m, y: 196, width: L.inner, height: 182)); content.addSubview(sCard)
        sCard.addSubview(DuotoneIconView(name: "folder", frame: CGRect(x: 16, y: 17, width: 18, height: 18)))
        sCard.addSubview(makeLabel("保存位置", size: 13, weight: .medium, frame: CGRect(x: 42, y: 16, width: 68, height: 18)))
        dirPath.lineBreakMode = .byTruncatingMiddle; sCard.addSubview(dirPath)
        dirChoose.target = self; dirChoose.action = #selector(chooseDir); dirChoose.fontSize = 12; dirChoose.cornerRadius = 7
        dirChoose.frame = CGRect(x: L.inner - 78, y: 12, width: 64, height: 26); dirChoose.setAccessibilityLabel("选择保存目录"); sCard.addSubview(dirChoose)
        resetDir = NSButton(image: symbol("xmark.circle.fill", "恢复每次询问", size: 13) ?? NSImage(), target: self, action: #selector(clearDir))
        resetDir.isBordered = false; resetDir.contentTintColor = .tertiaryLabelColor; resetDir.frame = CGRect(x: L.inner - 102, y: 13, width: 22, height: 24)
        resetDir.toolTip = "恢复每次询问"; resetDir.setAccessibilityLabel("恢复每次询问"); sCard.addSubview(resetDir)
        sCard.addSubview(HairlineView(frame: CGRect(x: 16, y: 50, width: L.inner - 32, height: 1)))

        sCard.addSubview(DuotoneIconView(name: "doc.text", frame: CGRect(x: 16, y: 67, width: 18, height: 18)))
        sCard.addSubview(makeLabel("文件命名", size: 13, weight: .medium, frame: CGRect(x: 42, y: 66, width: 68, height: 18)))
        let well = InputWellView(frame: CGRect(x: 120, y: 62, width: L.inner - 134, height: 28)); sCard.addSubview(well)
        ruleField = NSTextField(string: preferences.rule); ruleField.frame = CGRect(x: 10, y: 5.5, width: well.bounds.width - 20, height: 17)
        ruleField.font = .systemFont(ofSize: 12.5); ruleField.isBordered = false; ruleField.drawsBackground = false; ruleField.focusRingType = .none
        ruleField.setAccessibilityLabel("文件名"); ruleField.delegate = self; well.addSubview(ruleField)

        timeChip.target = self; timeChip.action = #selector(insTime); timeChip.frame = CGRect(x: L.inner - 62, y: 97, width: 48, height: 19); sCard.addSubview(timeChip)
        dateChip.target = self; dateChip.action = #selector(insDate); dateChip.frame = CGRect(x: timeChip.frame.minX - 54, y: 97, width: 48, height: 19); sCard.addSubview(dateChip)
        example.lineBreakMode = .byTruncatingMiddle; example.frame = CGRect(x: 122, y: 99, width: dateChip.frame.minX - 130, height: 15); sCard.addSubview(example)

        // Row C: Copy & Save toggle
        sCard.addSubview(HairlineView(frame: CGRect(x: 16, y: 126, width: L.inner - 32, height: 1)))
        let csy: CGFloat = 126
        sCard.addSubview(DuotoneIconView(name: "arrow.down.to.line", frame: CGRect(x: 16, y: csy + 19, width: 18, height: 18)))
        sCard.addSubview(makeLabel("复制时同时保存", size: 13, weight: .medium, frame: CGRect(x: 42, y: csy + 11, width: 140, height: 17)))
        copySaveSub.frame = CGRect(x: 42, y: csy + 30, width: 340, height: 15); sCard.addSubview(copySaveSub)
        copySaveSwitch.controlSize = .small; copySaveSwitch.sizeToFit()
        copySaveSwitch.setFrameOrigin(CGPoint(x: L.inner - 16 - copySaveSwitch.frame.width, y: csy + (56 - copySaveSwitch.frame.height) / 2))
        copySaveSwitch.state = preferences.copyAndSave ? .on : .off
        copySaveSwitch.target = self; copySaveSwitch.action = #selector(toggleCopySave)
        copySaveSwitch.setAccessibilityLabel("复制时同时保存 PNG")
        sCard.addSubview(copySaveSwitch)

        // 4. Appearance & Launch Card
        let sysCard = CraftCardView(frame: CGRect(x: L.m, y: 390, width: L.inner, height: 112)); content.addSubview(sysCard)
        sysCard.addSubview(DuotoneIconView(name: "paintpalette", tinted: true, frame: CGRect(x: 16, y: 19, width: 18, height: 18)))
        sysCard.addSubview(makeLabel("主题色", size: 13, weight: .medium, frame: CGRect(x: 42, y: 11, width: 100, height: 17)))
        accentSub.frame = CGRect(x: 42, y: 30, width: 220, height: 15); sysCard.addSubview(accentSub)
        let accents = GlintAccent.allCases, sx = L.inner - 16 - CGFloat(accents.count) * 28 + 4
        for (i, a) in accents.enumerated() {
            let b = AccentJewelButton(accent: a); b.tag = i; b.target = self; b.action = #selector(pickAccent(_:))
            b.frame = CGRect(x: sx + CGFloat(i) * 28, y: 16, width: 24, height: 24); sysCard.addSubview(b); accentBtns.append(b)
        }
        sysCard.addSubview(HairlineView(frame: CGRect(x: 16, y: 56, width: L.inner - 32, height: 1)))

        let ly: CGFloat = 56
        sysCard.addSubview(DuotoneIconView(name: "power", frame: CGRect(x: 16, y: ly + 20, width: 18, height: 18)))
        sysCard.addSubview(makeLabel("登录时自动启动", size: 13, weight: .medium, frame: CGRect(x: 42, y: ly + 11, width: 140, height: 17)))
        sysCard.addSubview(makeLabel("静默驻留菜单栏，随时响应快捷键", size: 11, color: .secondaryLabelColor, frame: CGRect(x: 42, y: ly + 30, width: 220, height: 15)))
        loginSwitch.controlSize = .small; loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: L.inner - 16 - loginSwitch.frame.width, y: ly + (56 - loginSwitch.frame.height) / 2))
        loginSwitch.target = self; loginSwitch.action = #selector(toggleLogin); loginSwitch.setAccessibilityLabel("登录时启动 Glint"); sysCard.addSubview(loginSwitch)
        loginApproval.target = self; loginApproval.action = #selector(openLogin); loginApproval.fontSize = 11.5; loginApproval.cornerRadius = 6
        loginApproval.frame = CGRect(x: loginSwitch.frame.minX - 88, y: ly + 15, width: 78, height: 26); sysCard.addSubview(loginApproval)
        loginStatus.frame = CGRect(x: 240, y: ly + 20, width: loginApproval.frame.minX - 248, height: 16); loginStatus.lineBreakMode = .byTruncatingTail; sysCard.addSubview(loginStatus)

        // 5. Laser-aligned Footer (Privacy · Guide Link · Version)
        if let sh = symbol("lock.shield", "", size: 11, weight: .medium) {
            let v = NSImageView(image: sh); v.contentTintColor = .secondaryLabelColor; v.frame = CGRect(x: L.m + 2, y: 517.5, width: 13, height: 13); content.addSubview(v)
        }
        content.addSubview(makeLabel("100% 本地离线", size: 11, color: .secondaryLabelColor, frame: CGRect(x: L.m + 18, y: 516, width: 82, height: 16)))
        content.addSubview(makeLabel("·", size: 11, weight: .semibold, color: .tertiaryLabelColor, align: .center, frame: CGRect(x: L.m + 98, y: 516, width: 12, height: 16)))

        let guideLink = FooterLinkButton(title: "新手引导", target: self, action: #selector(openGuide))
        guideLink.frame = CGRect(x: L.m + 110, y: 513, width: 68, height: 22)
        content.addSubview(guideLink)

        content.addSubview(makeLabel("Glint \(Self.appVersion) (Build \(Self.appBuild))", size: 11, color: .secondaryLabelColor, align: .right, mono: true, frame: CGRect(x: L.w - L.m - 170, y: 516, width: 170, height: 16)))

        refreshAccent(); refreshShortcuts(); permBtn.granted = permissionCheck(); refreshLogin(); updateExample(persist: false); refreshDirectory(); window.center()
    }

    func show() { permBtn.granted = permissionCheck(); refreshShortcuts(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) { stopRecording() }
    func windowDidResignKey(_ n: Notification) { stopRecording() }
    func windowDidBecomeKey(_ n: Notification) { refreshLogin(); permBtn.granted = permissionCheck() }
    @objc private func openPerm() { if !permissionCheck() { openScreenPermissionSettings() } }
    @objc private func openGuide() { onShowGuide() }

    private func refreshShortcuts() {
        for a in ShortcutAction.allCases {
            let cur = preferences.activeShortcut(a)
            let canReset = cur.map { !$0.matches(a.defaultKey) } ?? true
            cards[a]?.update(shortcut: cur?.display, recording: recording == a, canReset: canReset,
                             hint: failed.contains(a) ? "快捷键已被占用" : nil)
        }
    }

    private func clearShortcut(_ a: ShortcutAction) {
        stopRecording()
        preferences.clearShortcut(for: a)
        failed.remove(a)
        onClearShortcut(a)
        refreshShortcuts()
    }

    private func resetShortcut(_ a: ShortcutAction) {
        stopRecording()
        if register(a.defaultKey, a) { failed.remove(a); refreshShortcuts() }
        else { cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: false, canReset: true, hint: "默认键被占用") }
    }

    private func startRecording(_ a: ShortcutAction) {
        stopRecording(); recording = a
        cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: true, canReset: false, hint: "按下组合 · ⌫ 清除 · Esc 取消")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.recording != nil, e.window == self.window else { return e }
            if e.keyCode == 53 { self.stopRecording() }
            else if e.keyCode == 51 || e.keyCode == 117 { self.clearShortcut(a) }
            else if let k = Shortcut(event: e) { self.receive(k) }
            else { self.cards[a]?.update(shortcut: self.preferences.activeShortcut(a)?.display, recording: true, canReset: false, hint: "需含 ⌘ / ⌥ / ⌃") }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let a = recording else { return }
        guard register(key, a) else { cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: true, canReset: false, hint: "已被占用，请换一个"); return }
        failed.remove(a); stopRecording()
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        recording = nil; refreshShortcuts()
    }

    private func refreshAccent() {
        let cur = preferences.accent
        accentSub.stringValue = "当前：\(cur.title) · 选区与主按钮"
        for b in accentBtns { b.chosen = b.accent == cur }
        redrawTree(content)
    }
    @objc private func pickAccent(_ s: NSButton) {
        guard GlintAccent.allCases.indices.contains(s.tag) else { return }
        preferences.accent = GlintAccent.allCases[s.tag]; refreshAccent()
    }
    private func redrawTree(_ v: NSView) { v.needsDisplay = true; for sub in v.subviews { redrawTree(sub) } }

    private func refreshLogin() {
        let st = SMAppService.mainApp.status
        loginSwitch.state = st == .enabled || st == .requiresApproval ? .on : .off
        let wait = st == .requiresApproval
        loginApproval.isHidden = !wait; loginStatus.isHidden = !wait; loginStatus.stringValue = wait ? "需在系统设置允许" : ""; loginStatus.toolTip = nil
    }
    @objc private func toggleLogin() {
        do { if loginSwitch.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; refreshLogin() }
        catch { refreshLogin(); loginStatus.isHidden = false; loginStatus.stringValue = "无法更改"; loginStatus.toolTip = error.localizedDescription }
    }
    @objc private func openLogin() { SMAppService.openSystemSettingsLoginItems() }

    func controlTextDidChange(_ o: Notification) { updateExample(persist: true) }
    func controlTextDidEndEditing(_ o: Notification) { ruleField.stringValue = preferences.rule }
    @objc private func insDate() { toggleToken("{date}") }
    @objc private func insTime() { toggleToken("{time}") }
    private func toggleToken(_ tok: String) {
        let cur = ruleField.stringValue
        ruleField.stringValue = cur.contains(tok)
            ? (cur.replacingOccurrences(of: tok, with: "").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces).nilIfEmpty ?? "Glint")
            : (cur.isEmpty ? tok : "\(cur) \(tok)")
        updateExample(persist: true)
    }

    @objc private func toggleCopySave() {
        preferences.copyAndSave = copySaveSwitch.state == .on
    }

    func refreshDirectory() {
        let d = preferences.directory
        dirPath.stringValue = d.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "每次询问"
        dirPath.toolTip = d?.path; dirPath.setAccessibilityValue(d?.path ?? "每次询问"); resetDir.isHidden = d == nil
        dirPath.frame = CGRect(x: 114, y: 17, width: max(40, (d == nil ? dirChoose.frame.minX - 10 : resetDir.frame.minX - 6) - 114), height: 17)
        copySaveSub.stringValue = d == nil ? "复制截图时同步保存 PNG 到桌面" : "复制截图时同步保存 PNG 到上述保存位置"
    }
    @objc private func chooseDir() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "选取"; p.directoryURL = preferences.directory
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let self, let u = p.url else { return }; self.preferences.directory = u; self.refreshDirectory() }
    }
    @objc private func clearDir() { preferences.directory = nil; refreshDirectory() }
    private func updateExample(persist: Bool) {
        if persist { preferences.rule = ruleField.stringValue }
        example.stringValue = "→ " + PNGFiles.stem(rule: preferences.rule) + ".png"
        dateChip.active = ruleField.stringValue.contains("{date}"); timeChip.active = ruleField.stringValue.contains("{time}")
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

private final class CraftCanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.082, green: 0.088, blue: 0.105, alpha: 1) : NSColor(srgbRed: 0.958, green: 0.962, blue: 0.972, alpha: 1)).setFill()
        bounds.fill()
        // Subtle ambient accent halo behind the brand icon (echoing Welcome's studio craft)
        if let ctx = NSGraphicsContext.current?.cgContext,
           let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [(dark ? frameBlue : glintBlue).withAlphaComponent(dark ? 0.10 : 0.055).cgColor,
                                          (dark ? frameBlue : glintBlue).withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 1]) {
            let center = CGPoint(x: 43, y: 55)
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 4, endCenter: center, endRadius: 150, options: [])
        }
    }
}

private final class CraftCardView: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12)
        if !dark {
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow(); sh.shadowOffset = CGSize(width: 0, height: -1); sh.shadowBlurRadius = 4; sh.shadowColor = NSColor.black.withAlphaComponent(0.045); sh.set()
            GlintTheme.cardFill.setFill(); s.fill(); NSGraphicsContext.restoreGraphicsState()
        } else { GlintTheme.cardFill.setFill(); s.fill() }
        GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
        // Subtle 1px top specular highlight in Dark Mode (macOS Sequoia sculpted glass feel)
        if dark {
            NSColor.white.withAlphaComponent(0.06).setFill()
            CGRect(x: 12, y: 1, width: bounds.width - 24, height: 0.8).fill()
        }
    }
}

private final class InputWellView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        (dark ? NSColor(srgbRed: 0.092, green: 0.100, blue: 0.122, alpha: 1) : NSColor(srgbRed: 0.965, green: 0.969, blue: 0.978, alpha: 1)).setFill(); s.fill()
        GlintTheme.controlBorder.setStroke(); s.lineWidth = 1; s.stroke()
    }
}

private final class ShortcutBentoCard: HoverView {
    let titleText: String, subtitleText: String, iconName: String
    var onRecord: () -> Void = {}, onReset: () -> Void = {}, onClear: () -> Void = {}
    private var shortcutValue: String?, isRecording = false, hintText: String?, keycaps: KeycapRow?
    private let resetBtn = NSButton(), clearBtn = NSButton()

    init(title: String, subtitle: String, symbol: String, shortcut: String?) {
        titleText = title; subtitleText = subtitle; iconName = symbol; shortcutValue = shortcut
        super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = false
        resetBtn.image = Glint.symbol("arrow.counterclockwise", "恢复默认", size: 11, weight: .medium)
        resetBtn.isBordered = false; resetBtn.contentTintColor = .secondaryLabelColor; resetBtn.target = self; resetBtn.action = #selector(triggerReset)
        resetBtn.toolTip = "恢复默认快捷键"; resetBtn.isHidden = true; addSubview(resetBtn)
        clearBtn.image = Glint.symbol("xmark.circle.fill", "清除快捷键", size: 12, weight: .medium)
        clearBtn.isBordered = false; clearBtn.contentTintColor = .tertiaryLabelColor; clearBtn.target = self; clearBtn.action = #selector(triggerClear)
        clearBtn.toolTip = "不设置快捷键"; clearBtn.isHidden = true; addSubview(clearBtn)
        rebuildKeycaps()
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(shortcut: String?, recording: Bool, canReset: Bool, hint: String?) {
        shortcutValue = shortcut; isRecording = recording; hintText = hint
        resetBtn.isHidden = !canReset || recording
        clearBtn.isHidden = shortcut == nil || recording || !hover
        rebuildKeycaps(); needsDisplay = true
    }
    private func rebuildKeycaps() {
        keycaps?.removeFromSuperview()
        guard !isRecording, let shortcutValue else { keycaps = nil; return }
        let r = KeycapRow(shortcut: shortcutValue, height: 25, fontSize: 12); r.frame.origin = CGPoint(x: 14, y: 54); addSubview(r); keycaps = r
    }
    override func layout() {
        super.layout()
        resetBtn.frame = CGRect(x: bounds.width - 28, y: 10, width: 18, height: 18)
        clearBtn.frame = CGRect(x: resetBtn.isHidden ? bounds.width - 28 : bounds.width - 48, y: 10, width: 18, height: 18)
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); clearBtn.isHidden = shortcutValue == nil || isRecording; layout() }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); clearBtn.isHidden = true }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if (!resetBtn.isHidden && resetBtn.frame.contains(p)) || (!clearBtn.isHidden && clearBtn.frame.contains(p)) { return }
        onRecord()
    }
    @objc private func triggerReset() { onReset() }
    @objc private func triggerClear() { onClear() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12), accent = dark ? frameBlue : glintBlue
        let fill: NSColor = isRecording ? (dark ? NSColor(srgbRed: 0.14, green: 0.17, blue: 0.24, alpha: 1) : .white)
            : (hover ? (dark ? NSColor(srgbRed: 0.155, green: 0.168, blue: 0.20, alpha: 1) : .white) : GlintTheme.cardFill)
        let border: NSColor = isRecording ? accent.withAlphaComponent(0.85)
            : (hover ? (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.14)) : GlintTheme.cardBorder)
        if !dark {
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow(); sh.shadowOffset = CGSize(width: 0, height: -1); sh.shadowBlurRadius = hover ? 8 : 4; sh.shadowColor = NSColor.black.withAlphaComponent(hover ? 0.08 : 0.045); sh.set()
            fill.setFill(); s.fill(); NSGraphicsContext.restoreGraphicsState()
        } else { fill.setFill(); s.fill() }
        border.setStroke(); s.lineWidth = isRecording ? 1.5 : 1; s.stroke()
        if dark { NSColor.white.withAlphaComponent(0.06).setFill(); CGRect(x: 12, y: 1, width: bounds.width - 24, height: 0.8).fill() }

        _ = DuotoneIcons.draw(iconName, in: CGRect(x: 14, y: 13.5, width: 18, height: 18),
                              primary: isRecording ? accent : .labelColor, secondaryAlpha: isRecording ? 0.28 : 0.18)
        (titleText as NSString).draw(at: CGPoint(x: 36, y: 13.5), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor])
        ((hintText ?? subtitleText) as NSString).draw(at: CGPoint(x: 14, y: 34), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: hintText != nil ? (isRecording ? accent : glintRed) : .secondaryLabelColor])
        if isRecording {
            ("按下快捷键…" as NSString).draw(at: CGPoint(x: 14, y: 58), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: accent])
        } else if shortcutValue == nil {
            let pill = rounded(CGRect(x: 14, y: 54, width: 54, height: 24), 6)
            GlintTheme.controlFill.setFill(); pill.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor]
            let sz = ("未设置" as NSString).size(withAttributes: attrs)
            ("未设置" as NSString).draw(at: CGPoint(x: 14 + (54 - sz.width) / 2, y: 54 + (24 - sz.height) / 2), withAttributes: attrs)
        }
        if !isRecording && hover {
            let txt = shortcutValue == nil ? "点击设置" : "点击修改"
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor]
            (txt as NSString).draw(at: CGPoint(x: bounds.width - 14 - (txt as NSString).size(withAttributes: attrs).width, y: 60), withAttributes: attrs)
        }
    }
}

private final class VersionTag: NSView {
    let text: String; private let font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium); override var isFlipped: Bool { true }
    init(text: String) { self.text = text; super.init(frame: CGRect(x: 0, y: 0, width: ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12, height: 18)) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5); GlintTheme.cardFill.setFill(); s.fill(); GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor], sz = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class PermissionInlineLink: HoverButton {
    var granted = false { didSet { needsDisplay = true } }
    init() { super.init(frame: .zero); isBordered = false }; required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let label = granted ? "屏幕录制已授权" : "开启屏幕录制 →"
        let dotColor = granted ? glintGreen : NSColor(srgbRed: 0.92, green: 0.56, blue: 0.12, alpha: 1)
        let textColor: NSColor = granted ? .secondaryLabelColor : (hover ? glintBlue : NSColor(srgbRed: 0.85, green: 0.48, blue: 0.08, alpha: 1))
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: textColor]
        let sz = (label as NSString).size(withAttributes: attrs)
        let pillW = sz.width + 26, pillRect = CGRect(x: bounds.width - pillW, y: 1, width: pillW, height: bounds.height - 2)
        let pill = rounded(pillRect.insetBy(dx: 0.5, dy: 0.5), (bounds.height - 2) / 2)
        (granted ? (dark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.035))
                 : dotColor.withAlphaComponent(dark ? 0.16 : 0.10)).setFill()
        pill.fill()
        (granted ? GlintTheme.cardBorder : dotColor.withAlphaComponent(0.32)).setStroke(); pill.lineWidth = 0.85; pill.stroke()
        dotColor.setFill()
        NSBezierPath(ovalIn: CGRect(x: pillRect.minX + 9, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill()
        (label as NSString).draw(at: CGPoint(x: pillRect.minX + 20, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class FooterLinkButton: HoverButton {
    init(title: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero); self.title = title; self.target = target; self.action = action; isBordered = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let accent = GlintTheme.isDark(effectiveAppearance) ? frameBlue : glintBlue
        if hover { accent.withAlphaComponent(0.10).setFill(); rounded(bounds, 5).fill() }
        let fg: NSColor = hover ? accent : .secondaryLabelColor
        if let sp = symbol("sparkles", "", size: 10.5, weight: .medium) {
            drawTinted(sp, in: CGRect(x: 5, y: (bounds.height - sp.size.height) / 2, width: sp.size.width, height: sp.size.height), color: fg)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: hover ? .medium : .regular), .foregroundColor: fg]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: 19, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class AccentJewelButton: HoverButton {
    let accent: GlintAccent; var chosen = false { didSet { needsDisplay = true } }
    init(accent: GlintAccent) { self.accent = accent; super.init(frame: .zero); isBordered = false; toolTip = accent.title; setAccessibilityLabel("主题色 \(accent.title)") }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let c = GlintTheme.isDark(effectiveAppearance) ? accent.bright : accent.primary
        if chosen || hover {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2))
            (chosen ? c.withAlphaComponent(0.85) : NSColor.labelColor.withAlphaComponent(0.22)).setStroke(); ring.lineWidth = chosen ? 1.6 : 1.2; ring.stroke()
        }
        let d = bounds.insetBy(dx: 3.8, dy: 3.8)
        NSGraphicsContext.saveGraphicsState()
        if chosen {
            let sh = NSShadow(); sh.shadowOffset = CGSize(width: 0, height: -1); sh.shadowBlurRadius = 4; sh.shadowColor = c.withAlphaComponent(0.45); sh.set()
        }
        c.setFill(); NSBezierPath(ovalIn: d).fill()
        NSGraphicsContext.restoreGraphicsState()
        if chosen {
            let ck = NSBezierPath(); ck.move(to: CGPoint(x: d.minX + 4.1, y: d.midY + 0.2)); ck.line(to: CGPoint(x: d.minX + 6.8, y: d.maxY - 4.4)); ck.line(to: CGPoint(x: d.maxX - 3.8, y: d.minY + 4.6))
            NSColor.white.setStroke(); ck.lineWidth = 1.7; ck.lineCapStyle = .round; ck.lineJoinStyle = .round; ck.stroke()
        }
    }
}

private final class DuotoneIconView: NSView {
    let name: String, tinted: Bool; override var isFlipped: Bool { true }
    init(name: String, tinted: Bool = false, frame: CGRect) { self.name = name; self.tinted = tinted; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor = tinted ? (GlintTheme.isDark(effectiveAppearance) ? frameBlue : glintBlue) : .secondaryLabelColor
        _ = DuotoneIcons.draw(name, in: bounds, primary: color, secondaryAlpha: tinted ? 0.26 : 0.22)
    }
}

private final class MiniTokenChip: HoverButton {
    var active = false { didSet { needsDisplay = true } }
    init(title: String) { super.init(frame: .zero); self.title = title; isBordered = false }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), accent = dark ? frameBlue : glintBlue, s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5)
        if active { accent.withAlphaComponent(dark ? 0.20 : 0.11).setFill(); s.fill(); accent.withAlphaComponent(dark ? 0.40 : 0.28).setStroke(); s.lineWidth = 0.85; s.stroke() }
        else { (hover ? GlintTheme.controlHover : GlintTheme.controlFill).setFill(); s.fill() }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium), .foregroundColor: active ? accent : NSColor.secondaryLabelColor]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}
