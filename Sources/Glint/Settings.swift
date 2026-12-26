import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Layout {
        static let width: CGFloat = 520
        static let height: CGFloat = 446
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
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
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
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = CraftCanvasView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // 1. Minimalist Brand Header
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 80))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: Layout.margin, y: 18, width: 40, height: 40)
        content.addSubview(iconView)

        let title = NSTextField(labelWithString: "Glint")
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.frame = CGRect(x: 72, y: 19, width: 46, height: 21)
        content.addSubview(title)

        let versionTag = VersionTag(text: "v\(Self.appVersion)")
        versionTag.frame.origin = CGPoint(x: 118, y: 21)
        content.addSubview(versionTag)

        let subtitle = NSTextField(labelWithString: "原生截图与标注工具")
        subtitle.font = .systemFont(ofSize: 11.5)
        subtitle.textColor = .secondaryLabelColor
        subtitle.frame = CGRect(x: 72, y: 41, width: 160, height: 15)
        content.addSubview(subtitle)

        permissionButton.target = self
        permissionButton.action = #selector(openPermission)
        permissionButton.frame = CGRect(x: Layout.width - Layout.margin - 148, y: 26, width: 148, height: 24)
        content.addSubview(permissionButton)

        // 2. 2-Up Tactile Bento Shortcut Cards (Capture Tool on left, Fullscreen on right)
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
            card.frame = CGRect(x: x, y: 76, width: cardW, height: 92)
            card.onRecord = { [weak self] in self?.startRecording(action) }
            card.onReset = { [weak self] in self?.resetShortcut(action) }
            content.addSubview(card)
            shortcutCards[action] = card
        }

        // 3. Unified Storage & Naming Card
        let storageCard = CraftCardView(frame: CGRect(x: Layout.margin, y: 180,
                                                      width: Layout.innerWidth, height: 144))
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

        // Row B: File Naming
        addMonochromeIcon("doc.text", at: CGPoint(x: 16, y: 67), in: storageCard)
        let nameTitle = NSTextField(labelWithString: "文件命名")
        nameTitle.font = .systemFont(ofSize: 13, weight: .medium)
        nameTitle.frame = CGRect(x: 42, y: 66, width: 68, height: 18)
        storageCard.addSubview(nameTitle)

        let fieldShell = InputWellView(frame: CGRect(x: 120, y: 62, width: Layout.innerWidth - 134, height: 28))
        storageCard.addSubview(fieldShell)

        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 10, y: 5, width: fieldShell.bounds.width - 20, height: 18)
        ruleField.font = .systemFont(ofSize: 12.5)
        ruleField.isBordered = false
        ruleField.drawsBackground = false
        ruleField.focusRingType = .none
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        fieldShell.addSubview(ruleField)

        let dateChip = MiniTokenChip(title: "+ {date}", target: self, action: #selector(insertDateToken))
        dateChip.frame = CGRect(x: 120, y: 97, width: 58, height: 20)
        storageCard.addSubview(dateChip)

        let timeChip = MiniTokenChip(title: "+ {time}", target: self, action: #selector(insertTimeToken))
        timeChip.frame = CGRect(x: dateChip.frame.maxX + 6, y: 97, width: 58, height: 20)
        storageCard.addSubview(timeChip)

        example = NSTextField(labelWithString: "")
        example.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        example.textColor = .tertiaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: 121, y: 122, width: Layout.innerWidth - 136, height: 15)
        storageCard.addSubview(example)

        // 4. Compact Launch-at-Login Card
        let loginCard = CraftCardView(frame: CGRect(x: Layout.margin, y: 336,
                                                    width: Layout.innerWidth, height: 56))
        content.addSubview(loginCard)

        addMonochromeIcon("power", at: CGPoint(x: 16, y: 20), in: loginCard)
        let loginTitle = NSTextField(labelWithString: "登录时自动启动")
        loginTitle.font = .systemFont(ofSize: 13, weight: .medium)
        loginTitle.frame = CGRect(x: 42, y: 12, width: 140, height: 17)
        loginCard.addSubview(loginTitle)

        let loginSub = NSTextField(labelWithString: "静默驻留菜单栏，随时响应快捷键")
        loginSub.font = .systemFont(ofSize: 11)
        loginSub.textColor = .tertiaryLabelColor
        loginSub.frame = CGRect(x: 42, y: 31, width: 220, height: 15)
        loginCard.addSubview(loginSub)

        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: Layout.innerWidth - 16 - loginSwitch.frame.width,
                                           y: (56 - loginSwitch.frame.height) / 2))
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        loginCard.addSubview(loginSwitch)

        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.fontSize = 11.5
        loginApproval.cornerRadius = 6
        loginApproval.frame = CGRect(x: loginSwitch.frame.minX - 88, y: 15, width: 78, height: 26)
        loginCard.addSubview(loginApproval)

        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.alignment = .right
        loginStatus.frame = CGRect(x: 240, y: 20, width: loginApproval.frame.minX - 248, height: 16)
        loginStatus.lineBreakMode = .byTruncatingTail
        loginCard.addSubview(loginStatus)

        // 5. Editorial Privacy & Version Footer
        if let shield = symbol("lock.shield", "", size: 11, weight: .medium) {
            let shieldView = NSImageView(image: shield)
            shieldView.contentTintColor = .tertiaryLabelColor
            shieldView.frame = CGRect(x: Layout.margin + 2, y: 413, width: 13, height: 13)
            content.addSubview(shieldView)
        }
        let privacyNote = NSTextField(labelWithString: "100% 本地离线运行 · 无网络请求")
        privacyNote.font = .systemFont(ofSize: 11)
        privacyNote.textColor = .tertiaryLabelColor
        privacyNote.frame = CGRect(x: Layout.margin + 19, y: 411, width: 240, height: 16)
        content.addSubview(privacyNote)

        let buildMeta = NSTextField(labelWithString: "Glint \(Self.appVersion) (\(Self.appBuild))")
        buildMeta.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        buildMeta.textColor = .tertiaryLabelColor
        buildMeta.alignment = .right
        buildMeta.frame = CGRect(x: Layout.width - Layout.margin - 150, y: 411, width: 150, height: 16)
        content.addSubview(buildMeta)

        refreshShortcuts()
        refreshPermission()
        refreshLogin()
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    private func addMonochromeIcon(_ name: String, at origin: CGPoint, in container: NSView) {
        let icon = NSImageView(image: symbol(name, "", size: 13.5, weight: .medium) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        icon.frame = CGRect(origin: origin, size: CGSize(width: 17, height: 17))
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

    @objc private func insertDateToken() { appendToken("{date}") }
    @objc private func insertTimeToken() { appendToken("{time}") }

    private func appendToken(_ token: String) {
        let current = ruleField.stringValue
        guard !current.contains(token) else { return }
        ruleField.stringValue = current.isEmpty ? token : "\(current) \(token)"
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
        example.stringValue = PNGFiles.stem(rule: preferences.rule) + ".png"
        ruleField.toolTip = "支持 {date} 日期、{time} 时间"
    }
}

private final class CraftCanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.082, green: 0.088, blue: 0.105, alpha: 1)
              : NSColor(srgbRed: 0.968, green: 0.971, blue: 0.978, alpha: 1)).setFill()
        bounds.fill()
    }
}

private final class CraftCardView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 12)
        GlintTheme.cardFill.setFill()
        shape.fill()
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
        (dark ? NSColor(srgbRed: 0.095, green: 0.102, blue: 0.125, alpha: 1)
              : NSColor(srgbRed: 0.968, green: 0.972, blue: 0.980, alpha: 1)).setFill()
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
        resetButton.image = Glint.symbol("arrow.counterclockwise", "恢复默认", size: 11, weight: .medium)
        resetButton.isBordered = false
        resetButton.contentTintColor = .tertiaryLabelColor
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
        let row = KeycapRow(shortcut: shortcutValue, height: 24, fontSize: 12)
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
            border = hover ? (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.13))
                           : GlintTheme.cardBorder
        }
        fill.setFill()
        shape.fill()
        border.setStroke()
        shape.lineWidth = isRecording ? 1.5 : 1
        shape.stroke()

        // Monochrome icon + Title
        if let img = symbol(iconName, titleText, size: 13, weight: .medium) {
            let r = CGRect(x: 14, y: 15, width: img.size.width, height: img.size.height)
            drawTinted(img, in: r, color: isRecording ? accent : .secondaryLabelColor)
        }
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        (titleText as NSString).draw(at: CGPoint(x: 36, y: 14), withAttributes: titleAttrs)

        let sub = hintText ?? subtitleText
        let subColor: NSColor = hintText != nil ? (isRecording ? accent : glintRed) : .tertiaryLabelColor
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
                .foregroundColor: NSColor.tertiaryLabelColor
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

private final class MiniTokenChip: NSButton {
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
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5)
        (hover ? GlintTheme.controlHover : GlintTheme.controlFill).setFill()
        shape.fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                             y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }
}
