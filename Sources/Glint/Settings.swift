import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Layout {
        static let width: CGFloat = 524
        static let height: CGFloat = 492
        static let margin: CGFloat = 22
        static var innerWidth: CGFloat { width - margin * 2 }
    }

    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []

    private let permissionCheck: () -> Bool
    private let permissionButton = PermissionInlineLink()
    private var shortcutCards: [ShortcutAction: ShortcutBentoCard] = [:]
    private let directoryPath = NSTextField(labelWithString: "")
    private let directoryChoose = ActionPillButton(title: "选取…", style: .secondary)
    private var resetDirectory = NSButton()
    private var ruleField = NSTextField()
    private var dateChip = MiniTokenChip(title: "{date}", target: nil, action: nil)
    private var timeChip = MiniTokenChip(title: "{time}", target: nil, action: nil)
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
    private let accentSubtitle = NSTextField(labelWithString: "")
    private var accentButtons: [AccentJewelButton] = []
    private let loginSwitch = NSSwitch()
    private let loginStatus = NSTextField(labelWithString: "")
    private let loginApproval = ActionPillButton(title: "打开设置…", style: .secondary)
    private(set) var recording: ShortcutAction?

    static var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.2.0"
    }

    static var appBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "2"
    }

    init(preferences: Preferences, permissionCheck: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.preferences = preferences
        self.permissionCheck = permissionCheck
        let bounds = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        window = NSWindow(contentRect: bounds,
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        content = CraftCanvasView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // 1. Unified Brand Header (positioned cleanly below traffic lights)
        let headerY: CGFloat = 34
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 84))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: Layout.margin, y: headerY, width: 42, height: 42)
        content.addSubview(iconView)

        let titleFont = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
        let title = NSTextField(labelWithString: "Glint")
        title.font = titleFont
        let titleW = ceil(("Glint" as NSString).size(withAttributes: [.font: titleFont]).width) + 2
        title.frame = CGRect(x: 74, y: headerY + 2, width: titleW, height: 22)
        content.addSubview(title)

        let versionTag = VersionTag(text: "v\(Self.appVersion)")
        versionTag.frame.origin = CGPoint(x: title.frame.maxX + 8, y: headerY + 4)
        content.addSubview(versionTag)

        let subtitle = NSTextField(labelWithString: "轻量原生截图与标注工具")
        subtitle.font = .systemFont(ofSize: 11.5)
        subtitle.textColor = .secondaryLabelColor
        subtitle.frame = CGRect(x: 74, y: headerY + 24, width: 180, height: 15)
        content.addSubview(subtitle)

        permissionButton.target = self
        permissionButton.action = #selector(openPermission)
        permissionButton.frame = CGRect(x: Layout.width - Layout.margin - 156, y: headerY + 9, width: 156, height: 24)
        content.addSubview(permissionButton)

        // 2. 2-Up Tactile Bento Shortcut Cards
        let cardGap: CGFloat = 12
        let cardW = (Layout.innerWidth - cardGap) / 2
        let orderedActions: [(ShortcutAction, String, String)] = [
            (.capture, "crop", "框选、标注与录屏"),
            (.display, "viewfinder", "一键截取当前屏幕")
        ]
        for (i, (action, icon, desc)) in orderedActions.enumerated() {
            let x = Layout.margin + CGFloat(i) * (cardW + cardGap)
            let card = ShortcutBentoCard(title: action.title, subtitle: desc, symbol: icon,
                                         shortcut: preferences.shortcut(action).display)
            card.frame = CGRect(x: x, y: 92, width: cardW, height: 92)
            card.onRecord = { [weak self] in self?.startRecording(action) }
            card.onReset = { [weak self] in self?.resetShortcut(action) }
            content.addSubview(card)
            shortcutCards[action] = card
        }

        // 3. Unified Storage & Naming Card
        let storageCard = CraftCardView(frame: CGRect(x: Layout.margin, y: 196,
                                                      width: Layout.innerWidth, height: 126))
        content.addSubview(storageCard)

        // Row A: Save Location
        addMonochromeIcon("folder", at: CGPoint(x: 16, y: 17), in: storageCard)
        let dirTitle = NSTextField(labelWithString: "保存位置")
        dirTitle.font = .systemFont(ofSize: 13, weight: .medium)
        dirTitle.frame = CGRect(x: 42, y: 16, width: 68, height: 18)
        storageCard.addSubview(dirTitle)

        directoryPath.font = .systemFont(ofSize: 12)
        directoryPath.textColor = .secondaryLabelColor
        directoryPath.alignment = .right
        directoryPath.lineBreakMode = .byTruncatingMiddle
        directoryPath.frame = CGRect(x: 114, y: 17, width: 256, height: 17)
        storageCard.addSubview(directoryPath)

        directoryChoose.target = self
        directoryChoose.action = #selector(chooseDirectory)
        directoryChoose.fontSize = 12
        directoryChoose.cornerRadius = 7
        directoryChoose.frame = CGRect(x: Layout.innerWidth - 78, y: 12, width: 64, height: 26)
        directoryChoose.setAccessibilityLabel("选择保存目录")
        storageCard.addSubview(directoryChoose)

        resetDirectory = NSButton(image: symbol("xmark.circle.fill", "恢复每次询问", size: 13) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.contentTintColor = .tertiaryLabelColor
        resetDirectory.frame = CGRect(x: Layout.innerWidth - 102, y: 13, width: 22, height: 24)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        storageCard.addSubview(resetDirectory)

        // Inset Hairline
        storageCard.addSubview(HairlineView(frame: CGRect(x: 16, y: 50, width: Layout.innerWidth - 32, height: 1)))

        // Row B: File Naming (compact inline preview + right-aligned token chips!)
        addMonochromeIcon("doc.text", at: CGPoint(x: 16, y: 67), in: storageCard)
        let nameTitle = NSTextField(labelWithString: "文件命名")
        nameTitle.font = .systemFont(ofSize: 13, weight: .medium)
        nameTitle.frame = CGRect(x: 42, y: 66, width: 68, height: 18)
        storageCard.addSubview(nameTitle)

        let fieldShell = InputWellView(frame: CGRect(x: 120, y: 62, width: Layout.innerWidth - 134, height: 28))
        storageCard.addSubview(fieldShell)

        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 10, y: 5.5, width: fieldShell.bounds.width - 20, height: 17)
        ruleField.font = .systemFont(ofSize: 12.5)
        ruleField.isBordered = false
        ruleField.drawsBackground = false
        ruleField.focusRingType = .none
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        fieldShell.addSubview(ruleField)

        // Live preview on left + interactive token chips on right of the same clean row
        timeChip = MiniTokenChip(title: "{time}", target: self, action: #selector(insertTimeToken))
        timeChip.frame = CGRect(x: Layout.innerWidth - 62, y: 97, width: 48, height: 19)
        storageCard.addSubview(timeChip)

        dateChip = MiniTokenChip(title: "{date}", target: self, action: #selector(insertDateToken))
        dateChip.frame = CGRect(x: timeChip.frame.minX - 54, y: 97, width: 48, height: 19)
        storageCard.addSubview(dateChip)

        example = NSTextField(labelWithString: "")
        example.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        example.textColor = .secondaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: 122, y: 99, width: dateChip.frame.minX - 130, height: 15)
        storageCard.addSubview(example)

        // 4. Unified Appearance & Startup Card
        let systemCard = CraftCardView(frame: CGRect(x: Layout.margin, y: 334,
                                                     width: Layout.innerWidth, height: 112))
        content.addSubview(systemCard)

        // Row A: Theme Accent Color
        addMonochromeIcon("paintpalette", at: CGPoint(x: 16, y: 19), in: systemCard)
        let accentTitle = NSTextField(labelWithString: "主题色")
        accentTitle.font = .systemFont(ofSize: 13, weight: .medium)
        accentTitle.frame = CGRect(x: 42, y: 11, width: 100, height: 17)
        systemCard.addSubview(accentTitle)

        accentSubtitle.font = .systemFont(ofSize: 11)
        accentSubtitle.textColor = .secondaryLabelColor
        accentSubtitle.frame = CGRect(x: 42, y: 30, width: 220, height: 15)
        systemCard.addSubview(accentSubtitle)

        let swatchSize: CGFloat = 24
        let swatchGap: CGFloat = 4
        let accents = GlintAccent.allCases
        let totalSwatchW = CGFloat(accents.count) * swatchSize + CGFloat(accents.count - 1) * swatchGap
        let swatchStartX = Layout.innerWidth - 16 - totalSwatchW
        for (i, accent) in accents.enumerated() {
            let btn = AccentJewelButton(accent: accent)
            btn.tag = i
            btn.target = self
            btn.action = #selector(selectAccent(_:))
            btn.frame = CGRect(x: swatchStartX + CGFloat(i) * (swatchSize + swatchGap),
                               y: (56 - swatchSize) / 2, width: swatchSize, height: swatchSize)
            systemCard.addSubview(btn)
            accentButtons.append(btn)
        }

        // Inset Hairline
        systemCard.addSubview(HairlineView(frame: CGRect(x: 16, y: 56, width: Layout.innerWidth - 32, height: 1)))

        // Row B: Launch at Login
        let loginY: CGFloat = 56
        addMonochromeIcon("power", at: CGPoint(x: 16, y: loginY + 20), in: systemCard)
        let loginTitle = NSTextField(labelWithString: "登录时自动启动")
        loginTitle.font = .systemFont(ofSize: 13, weight: .medium)
        loginTitle.frame = CGRect(x: 42, y: loginY + 11, width: 140, height: 17)
        systemCard.addSubview(loginTitle)

        let loginSub = NSTextField(labelWithString: "静默驻留菜单栏，随时响应快捷键")
        loginSub.font = .systemFont(ofSize: 11)
        loginSub.textColor = .secondaryLabelColor
        loginSub.frame = CGRect(x: 42, y: loginY + 30, width: 220, height: 15)
        systemCard.addSubview(loginSub)

        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: Layout.innerWidth - 16 - loginSwitch.frame.width,
                                           y: loginY + (56 - loginSwitch.frame.height) / 2))
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        systemCard.addSubview(loginSwitch)

        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.fontSize = 11.5
        loginApproval.cornerRadius = 6
        loginApproval.frame = CGRect(x: loginSwitch.frame.minX - 88, y: loginY + 15, width: 78, height: 26)
        systemCard.addSubview(loginApproval)

        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.alignment = .right
        loginStatus.frame = CGRect(x: 240, y: loginY + 20, width: loginApproval.frame.minX - 248, height: 16)
        loginStatus.lineBreakMode = .byTruncatingTail
        systemCard.addSubview(loginStatus)

        // 5. Editorial Privacy & Version Footer
        if let shield = symbol("lock.shield", "", size: 11, weight: .medium) {
            let shieldView = NSImageView(image: shield)
            shieldView.contentTintColor = .secondaryLabelColor
            shieldView.frame = CGRect(x: Layout.margin + 2, y: 462, width: 13, height: 13)
            content.addSubview(shieldView)
        }
        let privacyNote = NSTextField(labelWithString: "100% 本地离线运行 · 无网络请求")
        privacyNote.font = .systemFont(ofSize: 11)
        privacyNote.textColor = .secondaryLabelColor
        privacyNote.frame = CGRect(x: Layout.margin + 19, y: 460, width: 240, height: 16)
        content.addSubview(privacyNote)

        let buildMeta = NSTextField(labelWithString: "Glint \(Self.appVersion) (Build \(Self.appBuild))")
        buildMeta.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        buildMeta.textColor = .secondaryLabelColor
        buildMeta.alignment = .right
        buildMeta.frame = CGRect(x: Layout.width - Layout.margin - 170, y: 460, width: 170, height: 16)
        content.addSubview(buildMeta)

        refreshAccent()
        refreshShortcuts()
        refreshPermission()
        refreshLogin()
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    private func addMonochromeIcon(_ name: String, at origin: CGPoint, in container: NSView) {
        let icon = DuotoneIconView(name: name, frame: CGRect(origin: origin, size: CGSize(width: 18, height: 18)))
        container.addSubview(icon)
    }

    func show() {
        refreshPermission()
        refreshShortcuts()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { stopRecording() }
    func windowDidResignKey(_ notification: Notification) { stopRecording() }
    func windowDidBecomeKey(_ notification: Notification) {
        refreshLogin()
        refreshPermission()
    }

    private func refreshPermission() {
        permissionButton.granted = permissionCheck()
    }

    @objc private func openPermission() {
        if !permissionCheck() { openScreenPermissionSettings() }
    }

    private func refreshShortcuts() {
        for action in ShortcutAction.allCases {
            let current = preferences.shortcut(action)
            shortcutCards[action]?.update(
                shortcut: current.display,
                recording: recording == action,
                canReset: !current.matches(action.defaultKey),
                hint: failed.contains(action) ? "快捷键已被占用" : nil
            )
        }
    }

    private func resetShortcut(_ action: ShortcutAction) {
        stopRecording()
        if register(action.defaultKey, action) {
            failed.remove(action)
            refreshShortcuts()
        } else {
            shortcutCards[action]?.update(shortcut: preferences.shortcut(action).display,
                                          recording: false, canReset: true, hint: "默认键被占用")
        }
    }

    private func startRecording(_ action: ShortcutAction) {
        stopRecording()
        recording = action
        shortcutCards[action]?.update(shortcut: preferences.shortcut(action).display,
                                      recording: true, canReset: false, hint: "按下新组合 · Esc 取消")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil, event.window == self.window else { return event }
            if event.keyCode == 53 { self.stopRecording() }
            else if let key = Shortcut(event: event) { self.receive(key) }
            else {
                self.shortcutCards[action]?.update(shortcut: self.preferences.shortcut(action).display,
                                                   recording: true, canReset: false, hint: "需含 ⌘ / ⌥ / ⌃")
            }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let action = recording else { return }
        guard register(key, action) else {
            shortcutCards[action]?.update(shortcut: preferences.shortcut(action).display,
                                          recording: true, canReset: false, hint: "已被占用，请换一个")
            return
        }
        failed.remove(action)
        stopRecording()
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        recording = nil
        refreshShortcuts()
    }

    private func refreshAccent() {
        let current = preferences.accent
        accentSubtitle.stringValue = "当前：\(current.title) · 选区与主按钮"
        for btn in accentButtons {
            btn.chosen = btn.accent == current
        }
        redrawTree(content)
    }

    @objc private func selectAccent(_ sender: NSButton) {
        let accents = GlintAccent.allCases
        guard accents.indices.contains(sender.tag) else { return }
        preferences.accent = accents[sender.tag]
        refreshAccent()
    }

    private func redrawTree(_ view: NSView) {
        view.needsDisplay = true
        for sub in view.subviews { redrawTree(sub) }
    }

    private func refreshLogin() {
        let state = SMAppService.mainApp.status
        loginSwitch.state = state == .enabled || state == .requiresApproval ? .on : .off
        let awaitingApproval = state == .requiresApproval
        loginApproval.isHidden = !awaitingApproval
        loginStatus.isHidden = !awaitingApproval
        loginStatus.stringValue = awaitingApproval ? "需在系统设置允许" : ""
        loginStatus.toolTip = nil
    }

    @objc private func toggleLogin() {
        do {
            if loginSwitch.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch {
            refreshLogin()
            loginStatus.isHidden = false
            loginStatus.stringValue = "无法更改"
            loginStatus.toolTip = error.localizedDescription
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }

    func controlTextDidChange(_ obj: Notification) { updateExample(persist: true) }
    func controlTextDidEndEditing(_ obj: Notification) { ruleField.stringValue = preferences.rule }

    @objc private func insertDateToken() { toggleToken("{date}") }
    @objc private func insertTimeToken() { toggleToken("{time}") }

    private func toggleToken(_ token: String) {
        let current = ruleField.stringValue
        if current.contains(token) {
            let cleaned = current.replacingOccurrences(of: token, with: "")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
            ruleField.stringValue = cleaned.isEmpty ? "Glint" : cleaned
        } else {
            ruleField.stringValue = current.isEmpty ? token : "\(current) \(token)"
        }
        updateExample(persist: true)
    }

    func refreshDirectory() {
        let directory = preferences.directory
        directoryPath.stringValue = directory.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "每次询问"
        directoryPath.toolTip = directory?.path
        directoryPath.setAccessibilityValue(directory?.path ?? "每次询问")
        resetDirectory.isHidden = directory == nil
        let rightLimit = directory == nil ? directoryChoose.frame.minX - 10 : resetDirectory.frame.minX - 6
        directoryPath.frame = CGRect(x: 114, y: 17, width: max(40, rightLimit - 114), height: 17)
    }

    @objc private func chooseDirectory() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = "选取"
        picker.directoryURL = preferences.directory
        picker.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = picker.url else { return }
            self.preferences.directory = url
            self.refreshDirectory()
        }
    }

    @objc private func clearDirectory() {
        preferences.directory = nil
        refreshDirectory()
    }

    private func updateExample(persist: Bool) {
        if persist { preferences.rule = ruleField.stringValue }
        example.stringValue = "→ " + PNGFiles.stem(rule: preferences.rule) + ".png"
        dateChip.active = ruleField.stringValue.contains("{date}")
        timeChip.active = ruleField.stringValue.contains("{time}")
        ruleField.toolTip = "点击右侧 {date} / {time} 标签快速开关日期时间"
    }
}

private final class CraftCanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.082, green: 0.088, blue: 0.105, alpha: 1)
              : NSColor(srgbRed: 0.958, green: 0.962, blue: 0.972, alpha: 1)).setFill()
        bounds.fill()
    }
}

private final class CraftCardView: NSView {
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12)
        if !dark {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 4
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.045)
            shadow.set()
            GlintTheme.cardFill.setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            GlintTheme.cardFill.setFill()
            shape.fill()
        }
        GlintTheme.cardBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

private final class InputWellView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        (dark ? NSColor(srgbRed: 0.092, green: 0.100, blue: 0.122, alpha: 1)
              : NSColor(srgbRed: 0.965, green: 0.969, blue: 0.978, alpha: 1)).setFill()
        shape.fill()
        GlintTheme.controlBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

private final class ShortcutBentoCard: NSView {
    let titleText: String
    let subtitleText: String
    let iconName: String
    var onRecord: () -> Void = {}
    var onReset: () -> Void = {}

    private var shortcutValue: String
    private var isRecording = false
    private var hintText: String?
    private var hover = false
    private var tracking: NSTrackingArea?
    private var keycapsView: KeycapRow?
    private let resetButton = NSButton()
    override var isFlipped: Bool { true }

    init(title: String, subtitle: String, symbol: String, shortcut: String) {
        self.titleText = title
        self.subtitleText = subtitle
        self.iconName = symbol
        self.shortcutValue = shortcut
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        resetButton.image = Glint.symbol("arrow.counterclockwise", "恢复默认", size: 11, weight: .medium)
        resetButton.isBordered = false
        resetButton.contentTintColor = .secondaryLabelColor
        resetButton.target = self
        resetButton.action = #selector(triggerReset)
        resetButton.toolTip = "恢复默认快捷键"
        resetButton.isHidden = true
        addSubview(resetButton)
        rebuildKeycaps()
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(shortcut: String, recording: Bool, canReset: Bool, hint: String?) {
        shortcutValue = shortcut
        isRecording = recording
        hintText = hint
        resetButton.isHidden = !canReset || recording
        rebuildKeycaps()
        needsDisplay = true
    }

    private func rebuildKeycaps() {
        keycapsView?.removeFromSuperview()
        guard !isRecording else { keycapsView = nil; return }
        let row = KeycapRow(shortcut: shortcutValue, height: 25, fontSize: 12)
        row.frame.origin = CGPoint(x: 14, y: 54)
        addSubview(row)
        keycapsView = row
    }

    override func layout() {
        super.layout()
        resetButton.frame = CGRect(x: bounds.width - 30, y: 10, width: 20, height: 20)
    }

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

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if !resetButton.isHidden && resetButton.frame.contains(p) { return }
        onRecord()
    }

    @objc private func triggerReset() { onReset() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12)
        let accent = dark ? frameBlue : glintBlue

        let fill: NSColor
        let border: NSColor
        if isRecording {
            fill = dark ? NSColor(srgbRed: 0.14, green: 0.17, blue: 0.24, alpha: 1) : NSColor.white
            border = accent.withAlphaComponent(0.85)
        } else {
            fill = hover ? (dark ? NSColor(srgbRed: 0.155, green: 0.168, blue: 0.20, alpha: 1) : NSColor.white)
                         : GlintTheme.cardFill
            border = hover ? (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.14))
                           : GlintTheme.cardBorder
        }
        if !dark {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowBlurRadius = hover ? 8 : 4
            shadow.shadowColor = NSColor.black.withAlphaComponent(hover ? 0.08 : 0.045)
            shadow.set()
            fill.setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            fill.setFill()
            shape.fill()
        }
        border.setStroke()
        shape.lineWidth = isRecording ? 1.5 : 1
        shape.stroke()

        // Duotone icon + crisp title
        let iconRect = CGRect(x: 14, y: 13.5, width: 18, height: 18)
        if !DuotoneIcons.draw(iconName, in: iconRect, primary: isRecording ? accent : .labelColor, secondaryAlpha: 0.22),
           let img = symbol(iconName, titleText, size: 13, weight: .medium) {
            let r = CGRect(x: 14, y: 15, width: img.size.width, height: img.size.height)
            drawTinted(img, in: r, color: isRecording ? accent : .secondaryLabelColor)
        }
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        (titleText as NSString).draw(at: CGPoint(x: 36, y: 13.5), withAttributes: titleAttrs)

        let sub = hintText ?? subtitleText
        let subColor: NSColor = hintText != nil ? (isRecording ? accent : glintRed) : .secondaryLabelColor
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: subColor
        ]
        (sub as NSString).draw(at: CGPoint(x: 14, y: 34), withAttributes: subAttrs)

        if isRecording {
            let promptAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: accent
            ]
            ("按下快捷键…" as NSString).draw(at: CGPoint(x: 14, y: 58), withAttributes: promptAttrs)
        } else if hover {
            let editAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let label = "点击修改" as NSString
            let size = label.size(withAttributes: editAttrs)
            label.draw(at: CGPoint(x: bounds.width - 14 - size.width, y: 60), withAttributes: editAttrs)
        }
    }
}

private final class VersionTag: NSView {
    let text: String
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
    override var isFlipped: Bool { true }

    init(text: String) {
        self.text = text
        let w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12
        super.init(frame: CGRect(x: 0, y: 0, width: w, height: 18))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5)
        GlintTheme.cardFill.setFill()
        shape.fill()
        GlintTheme.cardBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                            y: (bounds.height - size.height) / 2),
                                withAttributes: attrs)
    }
}

private final class PermissionInlineLink: NSButton {
    var granted = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        isBordered = false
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
        let dotColor = granted ? glintGreen : NSColor(srgbRed: 0.92, green: 0.56, blue: 0.12, alpha: 1)
        let label = granted ? "屏幕录制已授权" : "开启屏幕录制 →"
        let textColor: NSColor = granted ? .secondaryLabelColor
            : (hover ? glintBlue : NSColor(srgbRed: 0.85, green: 0.48, blue: 0.08, alpha: 1))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: textColor
        ]
        let size = (label as NSString).size(withAttributes: attrs)
        let totalW = 6 + 6 + size.width
        let startX = bounds.width - totalW
        dotColor.setFill()
        NSBezierPath(ovalIn: CGRect(x: startX, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill()
        (label as NSString).draw(at: CGPoint(x: startX + 12, y: (bounds.height - size.height) / 2), withAttributes: attrs)
    }
}

private final class AccentJewelButton: NSButton {
    let accent: GlintAccent
    var chosen = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(accent: GlintAccent) {
        self.accent = accent
        super.init(frame: .zero)
        isBordered = false
        toolTip = accent.title
        setAccessibilityLabel("主题色 \(accent.title)")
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
        let swatchColor = dark ? accent.bright : accent.primary
        if chosen {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2))
            swatchColor.withAlphaComponent(0.85).setStroke()
            ring.lineWidth = 1.6
            ring.stroke()
        } else if hover {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2))
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            ring.lineWidth = 1.2
            ring.stroke()
        }
        let dot = bounds.insetBy(dx: 3.8, dy: 3.8)
        swatchColor.setFill()
        NSBezierPath(ovalIn: dot).fill()
        if chosen {
            let check = NSBezierPath()
            check.move(to: CGPoint(x: dot.minX + 4.1, y: dot.midY + 0.2))
            check.line(to: CGPoint(x: dot.minX + 6.8, y: dot.maxY - 4.4))
            check.line(to: CGPoint(x: dot.maxX - 3.8, y: dot.minY + 4.6))
            NSColor.white.setStroke()
            check.lineWidth = 1.7
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        }
    }
}

private final class DuotoneIconView: NSView {
    let name: String
    override var isFlipped: Bool { true }
    init(name: String, frame: CGRect) {
        self.name = name
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        _ = DuotoneIcons.draw(name, in: bounds, primary: .secondaryLabelColor, secondaryAlpha: 0.22)
    }
}

private final class MiniTokenChip: NSButton {
    var active = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(title: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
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
        let accent = dark ? frameBlue : glintBlue
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5)
        if active {
            accent.withAlphaComponent(dark ? 0.20 : 0.11).setFill()
            shape.fill()
            accent.withAlphaComponent(dark ? 0.40 : 0.28).setStroke()
            shape.lineWidth = 0.85
            shape.stroke()
        } else {
            (hover ? GlintTheme.controlHover : GlintTheme.controlFill).setFill()
            shape.fill()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: active ? accent : NSColor.secondaryLabelColor
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                             y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }
}
