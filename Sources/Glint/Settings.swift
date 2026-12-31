import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    private enum L { static let w: CGFloat = 520, h: CGFloat = 518, m: CGFloat = 20, inner = w - 2 * m }
    let window: NSWindow, content: NSView, preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var onClearShortcut: (ShortcutAction) -> Void = { _ in }
    var onShowGuide: () -> Void = {}
    var failed: Set<ShortcutAction> = []

    private let permissionCheck: () -> Bool
    private var permBtn = PermissionInlineLink(), langPill = LanguageSegmentPill()
    private var cards: [ShortcutAction: ShortcutBentoCard] = [:]
    private var dirPath = makeLabel("", size: 12, color: .secondaryLabelColor, align: .right)
    private var dirChoose = ActionPillButton(title: "", style: .secondary)
    private var resetDir = NSButton()
    private let filenamePreview = makeLabel("", size: 12, color: .secondaryLabelColor, align: .right)
    private var namingEditBtn = ActionPillButton(title: "", style: .secondary)
    private var namingPopover: NSPopover?
    private var copySaveSwitch = NSSwitch()
    private var accentBtns: [AccentJewelButton] = []
    private var loginSwitch = NSSwitch(), loginStatus = makeLabel("", size: 11, color: .secondaryLabelColor, align: .right)
    private var loginApproval = ActionPillButton(title: "", style: .secondary)
    private var monitor: Any?
    private(set) var recording: ShortcutAction?

    static var appVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.2.6" }
    static var appBuild: String { (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "7" }

    init(preferences: Preferences, permissionCheck: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.preferences = preferences; self.permissionCheck = permissionCheck
        let bounds = CGRect(x: 0, y: 0, width: L.w, height: L.h)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        content = CraftCanvasView(frame: bounds)
        super.init()
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.delegate = self; window.contentView = content
        hideStandardWindowButtons()
        rebuildUI()
        window.center()
    }

    func rebuildUI() {
        stopRecording()
        content.subviews.forEach { $0.removeFromSuperview() }
        cards.removeAll(); accentBtns.removeAll()
        window.title = t("Glint 设置", "Glint")

        let hy: CGFloat = 18
        let close = SettingsCloseButton(frame: CGRect(x: L.m, y: hy + 2, width: 26, height: 26))
        close.target = window
        close.action = #selector(NSWindow.close)
        close.keyEquivalent = "w"
        close.keyEquivalentModifierMask = .command
        close.toolTip = t("关闭设置 (⌘W)", "Close Settings (⌘W)")
        close.setAccessibilityLabel(t("关闭设置", "Close Settings"))
        content.addSubview(close)

        // Brand and language
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 64))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: close.frame.maxX + 8, y: hy, width: 30, height: 30)
        content.addSubview(iconView)
        let title = makeLabel("Glint", size: 15.5, weight: .semibold,
                              frame: CGRect(x: iconView.frame.maxX + 5, y: hy + 5, width: 48, height: 20))
        content.addSubview(title)

        langPill = LanguageSegmentPill(current: preferences.language)
        langPill.onSelect = { [weak self] lang in
            guard let self, self.preferences.language != lang else { return }
            self.preferences.language = lang; self.rebuildUI()
        }
        langPill.frame = CGRect(x: L.w - L.m - 58, y: hy + 3, width: 58, height: 24)
        content.addSubview(langPill)

        // 2. 2-Up Minimal Shortcut Cards (title + keycaps only — zero filler prose)
        let cardW = (L.inner - 10) / 2
        for (i, (act, icon)) in [(.capture, "crop"), (.display, "viewfinder")].enumerated() as EnumeratedSequence<[(ShortcutAction, String)]> {
            let c = ShortcutBentoCard(title: act.title, symbol: icon, shortcut: preferences.activeShortcut(act)?.display)
            c.frame = CGRect(x: L.m + CGFloat(i) * (cardW + 10), y: 62, width: cardW, height: 104)
            c.onRecord = { [weak self] in self?.startRecording(act) }
            c.onReset = { [weak self] in self?.resetShortcut(act) }
            c.onClear = { [weak self] in self?.clearShortcut(act) }
            content.addSubview(c); cards[act] = c
        }

        // 3. Preferences Card (4 crisp 44px rows: Location, Naming, Auto-Save, Accent)
        let sCard = CraftCardView(frame: CGRect(x: L.m, y: 178, width: L.inner, height: 176)); content.addSubview(sCard)
        // Row A: Save Location
        sCard.addSubview(DuotoneIconView(name: "folder", frame: CGRect(x: 15, y: 14, width: 17, height: 17)))
        sCard.addSubview(makeLabel(t("保存位置", "Location"), size: 13, weight: .medium, frame: CGRect(x: 40, y: 13, width: 72, height: 18)))
        dirPath = makeLabel("", size: 12, color: .secondaryLabelColor, align: .right)
        dirPath.lineBreakMode = .byTruncatingMiddle; sCard.addSubview(dirPath)
        dirChoose = ActionPillButton(title: t("选取…", "Choose…"), style: .secondary)
        dirChoose.target = self; dirChoose.action = #selector(chooseDir); dirChoose.fontSize = 11.5; dirChoose.cornerRadius = 6
        dirChoose.frame = CGRect(x: L.inner - 78, y: 10, width: 64, height: 24); dirChoose.setAccessibilityLabel(t("选择保存目录", "Choose folder")); sCard.addSubview(dirChoose)
        resetDir = NSButton(image: symbol("xmark.circle.fill", t("清除", "Clear"), size: 12) ?? NSImage(), target: self, action: #selector(clearDir))
        resetDir.isBordered = false; resetDir.contentTintColor = .tertiaryLabelColor; resetDir.frame = CGRect(x: L.inner - 100, y: 11, width: 20, height: 22)
        sCard.addSubview(resetDir)
        sCard.addSubview(HairlineView(frame: CGRect(x: 15, y: 44, width: L.inner - 30, height: 1)))

        // Row B: File Naming (Single-row preview + Edit popover, symmetric with Save Location)
        sCard.addSubview(DuotoneIconView(name: "doc.text", frame: CGRect(x: 15, y: 58, width: 17, height: 17)))
        sCard.addSubview(makeLabel(t("文件命名", "Naming"), size: 13, weight: .medium, frame: CGRect(x: 40, y: 57, width: 72, height: 18)))
        namingEditBtn = ActionPillButton(title: t("编辑…", "Edit…"), style: .secondary)
        namingEditBtn.target = self; namingEditBtn.action = #selector(openNamingPopover(_:))
        namingEditBtn.fontSize = 11.5; namingEditBtn.cornerRadius = 6
        namingEditBtn.frame = CGRect(x: L.inner - 78, y: 54, width: 64, height: 24)
        namingEditBtn.setAccessibilityLabel(t("编辑文件命名", "Edit filename format"))
        sCard.addSubview(namingEditBtn)
        filenamePreview.frame = CGRect(x: 112, y: 58, width: namingEditBtn.frame.minX - 10 - 112, height: 17)
        filenamePreview.lineBreakMode = .byTruncatingMiddle
        sCard.addSubview(filenamePreview)
        sCard.addSubview(HairlineView(frame: CGRect(x: 15, y: 88, width: L.inner - 30, height: 1)))

        // Row C: Auto-Save on Copy
        let csy: CGFloat = 88
        sCard.addSubview(DuotoneIconView(name: "arrow.down.to.line", frame: CGRect(x: 15, y: csy + 14, width: 17, height: 17)))
        sCard.addSubview(makeLabel(t("复制后自动保存", "Auto-Save on Copy"), size: 13, weight: .medium, frame: CGRect(x: 40, y: csy + 13, width: 180, height: 18)))
        copySaveSwitch = NSSwitch(); copySaveSwitch.controlSize = .small; copySaveSwitch.sizeToFit()
        copySaveSwitch.setFrameOrigin(CGPoint(x: L.inner - 15 - copySaveSwitch.frame.width, y: csy + (44 - copySaveSwitch.frame.height) / 2))
        copySaveSwitch.state = preferences.copyAndSave ? .on : .off
        copySaveSwitch.target = self; copySaveSwitch.action = #selector(toggleCopySave); sCard.addSubview(copySaveSwitch)
        sCard.addSubview(HairlineView(frame: CGRect(x: 15, y: 132, width: L.inner - 30, height: 1)))

        // Row D: Accent Color
        let ay: CGFloat = 132
        sCard.addSubview(DuotoneIconView(name: "paintpalette", tinted: true, frame: CGRect(x: 15, y: ay + 14, width: 17, height: 17)))
        sCard.addSubview(makeLabel(t("主题色", "Accent"), size: 13, weight: .medium, frame: CGRect(x: 40, y: ay + 13, width: 120, height: 18)))
        let accents = GlintAccent.allCases, sx = L.inner - 15 - CGFloat(accents.count) * 26 + 4
        for (i, a) in accents.enumerated() {
            let b = AccentJewelButton(accent: a); b.tag = i; b.target = self; b.action = #selector(pickAccent(_:))
            b.frame = CGRect(x: sx + CGFloat(i) * 26, y: ay + 11, width: 22, height: 22); sCard.addSubview(b); accentBtns.append(b)
        }

        // 4. System & About Card (3 crisp 44px rows: Permission, Launch at Login, About + Guide)
        let sysCard = CraftCardView(frame: CGRect(x: L.m, y: 366, width: L.inner, height: 132)); content.addSubview(sysCard)

        // Row A: Screen Permission
        sysCard.addSubview(DuotoneIconView(name: "record.circle", frame: CGRect(x: 15, y: 14, width: 17, height: 17)))
        sysCard.addSubview(makeLabel(t("录屏权限", "Screen Access"), size: 13, weight: .medium, frame: CGRect(x: 40, y: 13, width: 170, height: 18)))
        permBtn = PermissionInlineLink()
        permBtn.target = self; permBtn.action = #selector(openPerm)
        permBtn.frame = CGRect(x: L.inner - 137, y: 10, width: 122, height: 24)
        sysCard.addSubview(permBtn)
        sysCard.addSubview(HairlineView(frame: CGRect(x: 15, y: 44, width: L.inner - 30, height: 1)))

        // Row B: Launch at Login
        let ly: CGFloat = 44
        sysCard.addSubview(DuotoneIconView(name: "power", frame: CGRect(x: 15, y: ly + 14, width: 17, height: 17)))
        sysCard.addSubview(makeLabel(t("开机自启", "Launch at Login"), size: 13, weight: .medium, frame: CGRect(x: 40, y: ly + 13, width: 160, height: 18)))
        loginSwitch = NSSwitch(); loginSwitch.controlSize = .small; loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: L.inner - 15 - loginSwitch.frame.width, y: ly + (44 - loginSwitch.frame.height) / 2))
        loginSwitch.target = self; loginSwitch.action = #selector(toggleLogin); sysCard.addSubview(loginSwitch)
        loginApproval = ActionPillButton(title: t("允许…", "Allow…"), style: .secondary)
        loginApproval.target = self; loginApproval.action = #selector(openLogin); loginApproval.fontSize = 11.5; loginApproval.cornerRadius = 6
        loginApproval.frame = CGRect(x: loginSwitch.frame.minX - 72, y: ly + 10, width: 62, height: 24); sysCard.addSubview(loginApproval)
        loginStatus = makeLabel("", size: 11, color: .secondaryLabelColor, align: .right,
                                frame: CGRect(x: 200, y: ly + 14, width: loginApproval.frame.minX - 208, height: 16))
        loginStatus.lineBreakMode = .byTruncatingTail; sysCard.addSubview(loginStatus)
        sysCard.addSubview(HairlineView(frame: CGRect(x: 15, y: 88, width: L.inner - 30, height: 1)))

        // Row C: About Glint (Version + Guide button)
        let aby: CGFloat = 88
        sysCard.addSubview(DuotoneIconView(name: "info.circle", frame: CGRect(x: 15, y: aby + 14, width: 17, height: 17)))
        sysCard.addSubview(makeLabel(t("关于 Glint", "About Glint"), size: 13, weight: .medium, frame: CGRect(x: 40, y: aby + 13, width: 120, height: 18)))
        let guideBtn = ActionPillButton(title: t("引导", "Guide"), style: .secondary)
        guideBtn.target = self; guideBtn.action = #selector(openGuide); guideBtn.fontSize = 11.5; guideBtn.cornerRadius = 6
        guideBtn.frame = CGRect(x: L.inner - 78, y: aby + 10, width: 64, height: 24)
        guideBtn.setAccessibilityLabel(t("打开使用引导", "Open quick guide"))
        sysCard.addSubview(guideBtn)
        sysCard.addSubview(makeLabel("v\(Self.appVersion) (\(Self.appBuild))", size: 12, color: .secondaryLabelColor, align: .right, mono: true,
                                     frame: CGRect(x: 160, y: aby + 14, width: guideBtn.frame.minX - 10 - 160, height: 17)))

        refreshAccent(); refreshShortcuts(); permBtn.granted = permissionCheck(); refreshLogin(); updateFilenamePreview(); refreshDirectory()
    }

    func show() { permBtn.granted = permissionCheck(); refreshShortcuts(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) { stopRecording() }
    func windowDidResignKey(_ n: Notification) { stopRecording() }
    func windowDidBecomeKey(_ n: Notification) {
        refreshLogin(); permBtn.granted = permissionCheck()
        hideStandardWindowButtons()
    }

    private func hideStandardWindowButtons() {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = true
        }
    }
    @objc private func openPerm() { if !permissionCheck() { openScreenPermissionSettings() } }
    @objc private func openGuide() { onShowGuide() }

    private func refreshShortcuts() {
        for a in ShortcutAction.allCases {
            let cur = preferences.activeShortcut(a)
            let canReset = cur.map { !$0.matches(a.defaultKey) } ?? true
            cards[a]?.update(shortcut: cur?.display, recording: recording == a, canReset: canReset,
                             hint: failed.contains(a) ? t("已被占用", "In use") : nil)
        }
    }

    private func clearShortcut(_ a: ShortcutAction) {
        stopRecording(); preferences.clearShortcut(for: a); failed.remove(a); onClearShortcut(a); refreshShortcuts()
    }

    private func resetShortcut(_ a: ShortcutAction) {
        stopRecording()
        if register(a.defaultKey, a) { failed.remove(a); refreshShortcuts() }
        else { cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: false, canReset: true, hint: t("默认键被占用", "In use")) }
    }

    private func startRecording(_ a: ShortcutAction) {
        stopRecording(); recording = a
        cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: true, canReset: false,
                         hint: t("按键 · ⌫ 清除", "Type · ⌫ Clear"))
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.recording != nil, e.window == self.window else { return e }
            if e.keyCode == 53 { self.stopRecording() }
            else if e.keyCode == 51 || e.keyCode == 117 { self.clearShortcut(a) }
            else if let k = Shortcut(event: e) { self.receive(k) }
            else { self.cards[a]?.update(shortcut: self.preferences.activeShortcut(a)?.display, recording: true, canReset: false, hint: t("需含 ⌘/⌥/⌃", "Add ⌘/⌥/⌃")) }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let a = recording else { return }
        guard register(key, a) else {
            cards[a]?.update(shortcut: preferences.activeShortcut(a)?.display, recording: true, canReset: false, hint: t("已被占用", "Taken"))
            return
        }
        failed.remove(a); stopRecording()
    }

    private func stopRecording() { if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }; recording = nil; refreshShortcuts() }

    private func refreshAccent() {
        let cur = preferences.accent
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
        loginApproval.isHidden = !wait; loginStatus.isHidden = !wait
        loginStatus.stringValue = wait ? t("需系统允许", "Needs approval") : ""; loginStatus.toolTip = nil
    }
    @objc private func toggleLogin() {
        do { if loginSwitch.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; refreshLogin() }
        catch { refreshLogin(); loginStatus.isHidden = false; loginStatus.stringValue = t("无法更改", "Failed"); loginStatus.toolTip = error.localizedDescription }
    }
    @objc private func openLogin() { SMAppService.openSystemSettingsLoginItems() }

    @objc private func openNamingPopover(_ sender: NSButton) {
        if let existing = namingPopover, existing.isShown {
            existing.performClose(sender)
            return
        }
        let vc = NamingPopoverController(preferences: preferences) { [weak self] in
            self?.updateFilenamePreview()
        } onClose: { [weak self] in
            self?.namingPopover?.performClose(nil)
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = vc
        pop.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        namingPopover = pop
        vc.focusInput()
    }

    @objc private func toggleCopySave() { preferences.copyAndSave = copySaveSwitch.state == .on }

    func refreshDirectory() {
        let d = preferences.directory
        dirPath.stringValue = d.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? t("每次询问", "Ask")
        dirPath.toolTip = d?.path; dirPath.setAccessibilityValue(d?.path ?? t("每次询问", "Ask")); resetDir.isHidden = d == nil
        dirPath.frame = CGRect(x: 112, y: 14, width: max(40, (d == nil ? dirChoose.frame.minX - 10 : resetDir.frame.minX - 6) - 112), height: 17)
    }
    @objc private func chooseDir() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = t("选取", "Choose"); p.directoryURL = preferences.directory
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let self, let u = p.url else { return }; self.preferences.directory = u; self.refreshDirectory() }
    }
    @objc private func clearDir() { preferences.directory = nil; refreshDirectory() }
    func updateFilenamePreview() {
        let filename = PNGFiles.stem(rule: preferences.rule) + ".png"
        filenamePreview.stringValue = filename
        filenamePreview.toolTip = filename
        filenamePreview.setAccessibilityLabel(t("文件名预览", "Filename preview"))
        filenamePreview.setAccessibilityValue(filename)
    }
}

@MainActor
final class NamingPopoverController: NSViewController, NSTextFieldDelegate {
    private let preferences: Preferences
    private let onChange: () -> Void
    private let onClose: () -> Void
    private var ruleField = NSTextField()
    private var dateChip = NamingTokenPill(token: "{date}", title: t("日期", "Date"))
    private var timeChip = NamingTokenPill(token: "{time}", title: t("时间", "Time"))
    private var previewLabel = makeLabel("", size: 11, color: .secondaryLabelColor)
    private var resetBtn = NSButton()

    init(preferences: Preferences, onChange: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.preferences = preferences
        self.onChange = onChange
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = FlippedView(frame: CGRect(x: 0, y: 0, width: 292, height: 142))
        view = root

        root.addSubview(makeLabel(t("文件命名", "Filename Format"), size: 12.5, weight: .semibold,
                                  frame: CGRect(x: 14, y: 12, width: 160, height: 17)))

        resetBtn = NSButton(title: t("恢复默认", "Reset"), target: self, action: #selector(resetRule))
        resetBtn.isBordered = false
        resetBtn.font = .systemFont(ofSize: 11, weight: .medium)
        resetBtn.contentTintColor = .secondaryLabelColor
        resetBtn.alignment = .right
        resetBtn.frame = CGRect(x: 204, y: 11, width: 74, height: 19)
        root.addSubview(resetBtn)

        let well = InputWellView(frame: CGRect(x: 14, y: 37, width: 264, height: 28))
        root.addSubview(well)

        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 8, y: 5, width: well.bounds.width - 16, height: 18)
        ruleField.font = .systemFont(ofSize: 12)
        ruleField.isBordered = false
        ruleField.drawsBackground = false
        ruleField.focusRingType = .none
        ruleField.delegate = self
        ruleField.setAccessibilityLabel(t("文件名", "Filename"))
        well.addSubview(ruleField)

        dateChip.frame = CGRect(x: 14, y: 74, width: 64, height: 22)
        dateChip.target = self; dateChip.action = #selector(toggleToken(_:))
        root.addSubview(dateChip)

        timeChip.frame = CGRect(x: dateChip.frame.maxX + 6, y: 74, width: 64, height: 22)
        timeChip.target = self; timeChip.action = #selector(toggleToken(_:))
        root.addSubview(timeChip)

        let doneBtn = ActionPillButton(title: t("完成", "Done"), style: .secondary)
        doneBtn.fontSize = 11; doneBtn.cornerRadius = 5
        doneBtn.target = self; doneBtn.action = #selector(closePopover)
        doneBtn.frame = CGRect(x: 226, y: 73, width: 52, height: 23)
        root.addSubview(doneBtn)

        root.addSubview(HairlineView(frame: CGRect(x: 14, y: 105, width: 264, height: 1)))

        previewLabel.frame = CGRect(x: 14, y: 114, width: 264, height: 16)
        previewLabel.lineBreakMode = .byTruncatingMiddle
        root.addSubview(previewLabel)

        syncUI()
    }

    func focusInput() {
        view.window?.makeFirstResponder(ruleField)
        ruleField.currentEditor()?.moveToEndOfLine(nil)
    }

    func controlTextDidChange(_ obj: Notification) {
        preferences.rule = ruleField.stringValue
        syncUI()
        onChange()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) || commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closePopover()
            return true
        }
        return false
    }

    @objc private func toggleToken(_ sender: NamingTokenPill) {
        let tok = sender.token
        let cur = ruleField.stringValue
        let next = cur.contains(tok)
            ? (cur.replacingOccurrences(of: tok, with: "").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces).nilIfEmpty ?? "Glint")
            : (cur.isEmpty ? tok : "\(cur) \(tok)")
        ruleField.stringValue = next
        preferences.rule = next
        syncUI()
        onChange()
    }

    @objc private func resetRule() {
        preferences.rule = Preferences.defaultRule
        ruleField.stringValue = preferences.rule
        syncUI()
        onChange()
    }

    @objc private func closePopover() {
        preferences.rule = ruleField.stringValue
        onChange()
        onClose()
    }

    private func syncUI() {
        let cur = preferences.rule
        dateChip.active = cur.contains(dateChip.token)
        timeChip.active = cur.contains(timeChip.token)
        resetBtn.isHidden = cur == Preferences.defaultRule
        let filename = PNGFiles.stem(rule: cur) + ".png"
        previewLabel.stringValue = filename
        previewLabel.toolTip = filename
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

private final class SettingsCloseButton: HoverButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let accent = GlintTheme.isDark(effectiveAppearance) ? frameBlue : glintBlue
        let shape = rounded(bounds.insetBy(dx: 1.5, dy: 1.5), 6)
        GlintTheme.cardFill.setFill()
        shape.fill()
        if hover || isHighlighted {
            accent.withAlphaComponent(isHighlighted ? 0.16 : 0.08).setFill()
            shape.fill()
        }
        GlintTheme.cardBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let primary: NSColor = hover || isHighlighted ? accent : .secondaryLabelColor
        _ = DuotoneIcons.draw("xmark", in: bounds.insetBy(dx: 5, dy: 5), primary: primary)
    }
}

private final class CraftCanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { GlintTheme.windowCanvas.setFill(); bounds.fill() }
}

private final class CraftCardView: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 10)
        GlintTheme.cardFill.setFill(); s.fill()
        GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
        if dark { NSColor.white.withAlphaComponent(0.055).setFill(); CGRect(x: 10, y: 1, width: bounds.width - 20, height: 0.8).fill() }
    }
}

private final class InputWellView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 6)
        (dark ? NSColor(srgbRed: 0.068, green: 0.072, blue: 0.084, alpha: 1) : NSColor(srgbRed: 0.968, green: 0.971, blue: 0.978, alpha: 1)).setFill(); s.fill()
        GlintTheme.controlBorder.setStroke(); s.lineWidth = 1; s.stroke()
    }
}

private final class LanguageSegmentPill: HoverView {
    var current: GlintLanguage
    var onSelect: (GlintLanguage) -> Void = { _ in }
    init(current: GlintLanguage = .zh) { self.current = current; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with e: NSEvent) {
        let pick: GlintLanguage = convert(e.locationInWindow, from: nil).x < bounds.midX ? .zh : .en
        current = pick; needsDisplay = true; onSelect(pick)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shell = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        (dark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.04)).setFill(); shell.fill()
        GlintTheme.cardBorder.setStroke(); shell.lineWidth = 0.85; shell.stroke()
        let segW = (bounds.width - 4) / 2, activeX: CGFloat = current == .zh ? 2 : 2 + segW
        let thumb = rounded(CGRect(x: activeX, y: 2, width: segW, height: bounds.height - 4), (bounds.height - 4) / 2)
        (dark ? NSColor.white.withAlphaComponent(0.14) : .white).setFill(); thumb.fill()
        if !dark { NSColor.black.withAlphaComponent(0.08).setStroke(); thumb.lineWidth = 0.7; thumb.stroke() }
        for (i, lang) in GlintLanguage.allCases.enumerated() {
            let active = lang == current
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: active ? .semibold : .medium),
                                                        .foregroundColor: active ? NSColor.labelColor : NSColor.secondaryLabelColor]
            let txt = lang.shortLabel as NSString, sz = txt.size(withAttributes: attrs)
            txt.draw(at: CGPoint(x: 2 + CGFloat(i) * segW + (segW - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        }
    }
}

private final class ShortcutBentoCard: HoverView {
    let titleText: String, iconName: String
    var onRecord: () -> Void = {}, onReset: () -> Void = {}, onClear: () -> Void = {}
    private var shortcutValue: String?, isRecording = false, hintText: String?, keycaps: KeycapRow?
    private let resetBtn = NSButton(), clearBtn = NSButton()

    init(title: String, symbol: String, shortcut: String?) {
        titleText = title; iconName = symbol; shortcutValue = shortcut
        super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = false
        resetBtn.image = Glint.symbol("arrow.counterclockwise", t("恢复默认", "Reset"), size: 11, weight: .medium)
        resetBtn.isBordered = false; resetBtn.contentTintColor = .secondaryLabelColor; resetBtn.target = self; resetBtn.action = #selector(triggerReset)
        resetBtn.toolTip = t("恢复默认", "Reset default"); resetBtn.isHidden = true; addSubview(resetBtn)
        clearBtn.image = Glint.symbol("xmark.circle.fill", t("清除", "Clear"), size: 12, weight: .medium)
        clearBtn.isBordered = false; clearBtn.contentTintColor = .tertiaryLabelColor; clearBtn.target = self; clearBtn.action = #selector(triggerClear)
        clearBtn.toolTip = t("不设置快捷键", "Clear shortcut"); clearBtn.isHidden = true; addSubview(clearBtn)
        rebuildKeycaps()
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(shortcut: String?, recording: Bool, canReset: Bool, hint: String?) {
        shortcutValue = shortcut; isRecording = recording; hintText = hint
        resetBtn.isHidden = !canReset || recording; clearBtn.isHidden = shortcut == nil || recording || !hover
        rebuildKeycaps(); needsDisplay = true
    }
    private func rebuildKeycaps() {
        keycaps?.removeFromSuperview()
        guard !isRecording, let shortcutValue else { keycaps = nil; return }
        let r = KeycapRow(shortcut: shortcutValue, height: 34, fontSize: 15)
        r.frame.origin = CGPoint(x: 16, y: 50)
        addSubview(r); keycaps = r
    }
    override func layout() {
        super.layout()
        resetBtn.frame = CGRect(x: bounds.width - 26, y: 15, width: 18, height: 18)
        clearBtn.frame = CGRect(x: resetBtn.isHidden ? bounds.width - 26 : bounds.width - 46, y: 15, width: 18, height: 18)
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
        let dark = GlintTheme.isDark(effectiveAppearance), s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 10), accent = dark ? frameBlue : glintBlue
        let fill: NSColor = isRecording ? (dark ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1) : .white)
            : (hover ? (dark ? NSColor(srgbRed: 0.115, green: 0.120, blue: 0.138, alpha: 1) : .white) : GlintTheme.cardFill)
        let washAlpha: CGFloat = hover || isRecording ? (dark ? 0.15 : 0.085) : (dark ? 0.10 : 0.045)
        let border = accent.withAlphaComponent(isRecording ? 0.85 : hover ? 0.50 : 0.32)
        fill.setFill(); s.fill()
        accent.withAlphaComponent(washAlpha).setFill(); s.fill()
        border.setStroke(); s.lineWidth = isRecording ? 1.5 : 1; s.stroke()
        if dark { NSColor.white.withAlphaComponent(0.055).setFill(); CGRect(x: 10, y: 1, width: bounds.width - 20, height: 0.8).fill() }

        _ = DuotoneIcons.draw(iconName, in: CGRect(x: 16, y: 16, width: 19, height: 19), primary: accent)
        (titleText as NSString).draw(at: CGPoint(x: 40, y: 16), withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.labelColor])
        if isRecording {
            ((hintText ?? t("按下组合键…", "Press keys…")) as NSString).draw(at: CGPoint(x: 16, y: 58),
                withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: accent])
        } else if let hintText {
            (hintText as NSString).draw(at: CGPoint(x: bounds.width - 14 - (hintText as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10.5)]).width, y: 35),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: glintRed])
        } else if shortcutValue == nil {
            let lbl = t("未设置", "None") as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor]
            let sz = lbl.size(withAttributes: attrs)
            GlintTheme.controlFill.setFill(); rounded(CGRect(x: 16, y: 50, width: sz.width + 16, height: 34), 6).fill()
            lbl.draw(at: CGPoint(x: 24, y: 50 + (34 - sz.height) / 2), withAttributes: attrs)
        }
    }
}

private final class PermissionInlineLink: HoverButton {
    var granted = false {
        didSet {
            setAccessibilityLabel(granted ? t("屏幕录制已授权", "Screen recording authorized") : t("开启屏幕录制权限", "Grant screen recording access"))
            needsDisplay = true
        }
    }
    init() { super.init(frame: .zero); isBordered = false }; required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let label = granted ? t("已授权", "Granted") : t("去授权 →", "Grant →")
        let dotColor = granted ? glintGreen : NSColor(srgbRed: 0.92, green: 0.56, blue: 0.12, alpha: 1)
        let textColor: NSColor = granted ? .secondaryLabelColor : (hover ? glintBlue : NSColor(srgbRed: 0.85, green: 0.48, blue: 0.08, alpha: 1))
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: textColor]
        let sz = (label as NSString).size(withAttributes: attrs)
        let pillW = sz.width + 26, pillRect = CGRect(x: bounds.width - pillW, y: 1, width: pillW, height: bounds.height - 2)
        let pill = rounded(pillRect.insetBy(dx: 0.5, dy: 0.5), (bounds.height - 2) / 2)
        (granted ? (dark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.035))
                 : dotColor.withAlphaComponent(dark ? 0.16 : 0.10)).setFill(); pill.fill()
        (granted ? GlintTheme.cardBorder : dotColor.withAlphaComponent(0.32)).setStroke(); pill.lineWidth = 0.85; pill.stroke()
        dotColor.setFill(); NSBezierPath(ovalIn: CGRect(x: pillRect.minX + 9, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill()
        (label as NSString).draw(at: CGPoint(x: pillRect.minX + 20, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

private final class AccentJewelButton: HoverButton {
    let accent: GlintAccent; var chosen = false { didSet { needsDisplay = true } }
    init(accent: GlintAccent) { self.accent = accent; super.init(frame: .zero); isBordered = false; toolTip = accent.title; setAccessibilityLabel(accent.title) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let c = GlintTheme.isDark(effectiveAppearance) ? accent.bright : accent.primary
        if chosen || hover {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2))
            (chosen ? c.withAlphaComponent(0.85) : NSColor.labelColor.withAlphaComponent(0.22)).setStroke(); ring.lineWidth = chosen ? 1.5 : 1.1; ring.stroke()
        }
        let d = bounds.insetBy(dx: 3.6, dy: 3.6); c.setFill(); NSBezierPath(ovalIn: d).fill()
        if chosen {
            let ck = NSBezierPath(); ck.move(to: CGPoint(x: d.minX + 3.8, y: d.midY + 0.2)); ck.line(to: CGPoint(x: d.minX + 6.2, y: d.maxY - 4.0)); ck.line(to: CGPoint(x: d.maxX - 3.5, y: d.minY + 4.2))
            NSColor.white.setStroke(); ck.lineWidth = 1.6; ck.lineCapStyle = .round; ck.lineJoinStyle = .round; ck.stroke()
        }
    }
}

private final class DuotoneIconView: NSView {
    let name: String, tinted: Bool; override var isFlipped: Bool { true }
    init(name: String, tinted: Bool = false, frame: CGRect) { self.name = name; self.tinted = tinted; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor = tinted ? (GlintTheme.isDark(effectiveAppearance) ? frameBlue : glintBlue) : .secondaryLabelColor
        _ = DuotoneIcons.draw(name, in: bounds, primary: color, secondaryAlpha: tinted ? 0.24 : 0.18)
    }
}

private final class NamingTokenPill: HoverButton {
    let token: String
    var active = false { didSet { needsDisplay = true } }
    init(token: String, title: String) {
        self.token = token
        super.init(frame: .zero)
        self.title = title
        isBordered = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 6)
        if active {
            accent.withAlphaComponent(dark ? 0.18 : 0.10).setFill(); s.fill()
            accent.withAlphaComponent(dark ? 0.42 : 0.30).setStroke(); s.lineWidth = 0.9; s.stroke()
        } else {
            (hover ? GlintTheme.controlHover : GlintTheme.controlFill).setFill(); s.fill()
            GlintTheme.controlBorder.setStroke(); s.lineWidth = 0.8; s.stroke()
        }
        let fg: NSColor = active ? accent : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: fg]
        let sz = (title as NSString).size(withAttributes: attrs)
        if active, let ck = symbol("checkmark", "", size: 9, weight: .semibold) {
            let totalW = ck.size.width + 4 + sz.width
            let startX = (bounds.width - totalW) / 2
            drawTinted(ck, in: CGRect(x: startX, y: (bounds.height - ck.size.height) / 2, width: ck.size.width, height: ck.size.height), color: fg)
            (title as NSString).draw(at: CGPoint(x: startX + ck.size.width + 4, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        } else {
            (title as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        }
    }
}
