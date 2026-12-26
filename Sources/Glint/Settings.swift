import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Layout {
        static let width: CGFloat = 504
        static let height: CGFloat = 436
        static let wellInset: CGFloat = 22
        static var wellWidth: CGFloat { width - wellInset * 2 }
        static let labelRight: CGFloat = 132
        static let controlX: CGFloat = 148
        static let controlWidth: CGFloat = 278
    }

    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []
    private let permissionBadge = PermissionStatusPill()
    private var shortcutButtons: [ShortcutAction: PillFieldButton] = [:]
    private var shortcutResets: [ShortcutAction: NSButton] = [:]
    private var shortcutHints: [ShortcutAction: NSTextField] = [:]
    private let directoryButton = PillFieldButton(title: "每次询问")
    private var resetDirectory = NSButton()
    private var ruleField = NSTextField()
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
    private let loginSwitch = NSSwitch()
    private let loginStatus = NSTextField(labelWithString: "")
    private let loginApproval = PillFieldButton(title: "打开设置…")
    private(set) var recording: ShortcutAction?

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String) ?? "0.2.0"
    }

    static var appBuild: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleVersion"] as? String) ?? "2"
    }

    init(preferences: Preferences, permissionCheck: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.preferences = preferences
        self.permissionCheck = permissionCheck
        let bounds = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = ShottrSettingsCanvas(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // Top Identity Header: App Icon + Glint + Version Pill + Live Permission Pill
        let iconView = NSImageView(image: GlintIcon.selected.image(size: 88))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = CGRect(x: Layout.wellInset, y: 16, width: 44, height: 44)
        content.addSubview(iconView)

        let title = NSTextField(labelWithString: "Glint")
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.frame = CGRect(x: 74, y: 18, width: 46, height: 22)
        content.addSubview(title)

        let versionPill = VersionBadge(text: "v\(Self.appVersion)")
        versionPill.frame.origin = CGPoint(x: 120, y: 20)
        content.addSubview(versionPill)

        let tagline = NSTextField(labelWithString: "轻量原生 macOS 截图与标注工具")
        tagline.font = .systemFont(ofSize: 11.5)
        tagline.textColor = .secondaryLabelColor
        tagline.frame = CGRect(x: 74, y: 41, width: 220, height: 16)
        content.addSubview(tagline)

        permissionBadge.target = self
        permissionBadge.action = #selector(openPermission)
        permissionBadge.frame = CGRect(x: Layout.width - Layout.wellInset - 146, y: 25, width: 146, height: 26)
        content.addSubview(permissionBadge)

        // Soft Shottr-style inset form well
        let well = InsetWellView(frame: CGRect(x: Layout.wellInset, y: 74,
                                               width: Layout.wellWidth, height: 320))
        content.addSubview(well)

        // Section 1: Shortcuts
        var y: CGFloat = 20
        for action in ShortcutAction.allCases {
            addLabel(action.title, y: y + 5, in: well)
            let button = PillFieldButton(title: preferences.shortcut(action).display)
            button.tag = Int(action.rawValue)
            button.target = self
            button.action = #selector(record(_:))
            button.frame = CGRect(x: Layout.controlX, y: y, width: 162, height: 28)
            button.setAccessibilityLabel("修改\(action.title)快捷键")
            well.addSubview(button)
            shortcutButtons[action] = button

            let reset = NSButton(image: symbol("arrow.counterclockwise", "恢复默认快捷键", size: 11.5) ?? NSImage(),
                                 target: self, action: #selector(resetShortcut(_:)))
            reset.tag = Int(action.rawValue)
            reset.isBordered = false
            reset.contentTintColor = .tertiaryLabelColor
            reset.toolTip = "恢复默认 (\(action.defaultKey.display))"
            reset.frame = CGRect(x: button.frame.maxX + 6, y: y + 2, width: 24, height: 24)
            well.addSubview(reset)
            shortcutResets[action] = reset

            let hint = NSTextField(labelWithString: "")
            hint.font = .systemFont(ofSize: 11)
            hint.textColor = .secondaryLabelColor
            hint.lineBreakMode = .byTruncatingTail
            hint.frame = CGRect(x: reset.frame.maxX + 4, y: y + 6,
                                width: Layout.wellWidth - reset.frame.maxX - 18, height: 16)
            well.addSubview(hint)
            shortcutHints[action] = hint
            y += 40
        }

        // Hairline divider
        y += 4
        well.addSubview(HairlineView(frame: CGRect(x: 20, y: y, width: Layout.wellWidth - 40, height: 1)))
        y += 18

        // Section 2: Save location & Filename
        addLabel("保存位置", y: y + 5, in: well)
        directoryButton.target = self
        directoryButton.action = #selector(chooseDirectory)
        directoryButton.alignmentMode = .leading
        directoryButton.leadingSymbol = "folder"
        directoryButton.frame = CGRect(x: Layout.controlX, y: y, width: Layout.controlWidth, height: 28)
        directoryButton.setAccessibilityLabel("选择保存目录")
        well.addSubview(directoryButton)

        resetDirectory = NSButton(image: symbol("xmark.circle.fill", "恢复每次询问", size: 13) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.contentTintColor = .tertiaryLabelColor
        resetDirectory.frame = CGRect(x: directoryButton.frame.maxX - 24, y: y + 2, width: 22, height: 24)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        well.addSubview(resetDirectory)
        y += 42

        addLabel("文件名", y: y + 4, in: well)
        let fieldPill = PillInputContainer(frame: CGRect(x: Layout.controlX, y: y,
                                                         width: Layout.controlWidth, height: 28))
        well.addSubview(fieldPill)

        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 12, y: 5, width: Layout.controlWidth - 24, height: 18)
        ruleField.font = .systemFont(ofSize: 12.5)
        ruleField.isBordered = false
        ruleField.drawsBackground = false
        ruleField.focusRingType = .none
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        fieldPill.addSubview(ruleField)

        // Quick-insert token chips + live monospace preview
        let dateChip = TokenChip(title: "+ {date}", target: self, action: #selector(insertDateToken))
        dateChip.frame = CGRect(x: Layout.controlX, y: y + 34, width: 58, height: 20)
        well.addSubview(dateChip)

        let timeChip = TokenChip(title: "+ {time}", target: self, action: #selector(insertTimeToken))
        timeChip.frame = CGRect(x: dateChip.frame.maxX + 6, y: y + 34, width: 58, height: 20)
        well.addSubview(timeChip)

        example = NSTextField(labelWithString: "")
        example.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        example.textColor = .tertiaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: Layout.controlX + 2, y: y + 59, width: Layout.controlWidth - 2, height: 15)
        well.addSubview(example)
        y += 88

        // Hairline divider
        well.addSubview(HairlineView(frame: CGRect(x: 20, y: y, width: Layout.wellWidth - 40, height: 1)))
        y += 18

        // Section 3: Launch at Login
        addLabel("登录启动", y: y + 3, in: well)
        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: Layout.controlX, y: y + 2))
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        well.addSubview(loginSwitch)

        let loginCaption = NSTextField(labelWithString: "开机时自动在菜单栏运行")
        loginCaption.font = .systemFont(ofSize: 12.5)
        loginCaption.textColor = .secondaryLabelColor
        loginCaption.frame = CGRect(x: loginSwitch.frame.maxX + 10, y: y + 3, width: 180, height: 18)
        well.addSubview(loginCaption)

        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.frame = CGRect(x: Layout.wellWidth - 96, y: y - 2, width: 78, height: 26)
        well.addSubview(loginApproval)

        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.frame = CGRect(x: Layout.controlX, y: y + 25, width: Layout.controlWidth, height: 16)
        loginStatus.lineBreakMode = .byTruncatingTail
        well.addSubview(loginStatus)

        // Quiet Footer Strip
        let privacyNote = NSTextField(labelWithString: "纯本地运行 · 不联网、不上传任何截图")
        privacyNote.font = .systemFont(ofSize: 11)
        privacyNote.textColor = .tertiaryLabelColor
        privacyNote.frame = CGRect(x: Layout.wellInset + 4, y: 406, width: 260, height: 16)
        content.addSubview(privacyNote)

        let buildMeta = NSTextField(labelWithString: "版本 \(Self.appVersion) (Build \(Self.appBuild))")
        buildMeta.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        buildMeta.textColor = .tertiaryLabelColor
        buildMeta.alignment = .right
        buildMeta.frame = CGRect(x: Layout.width - Layout.wellInset - 184, y: 406, width: 180, height: 16)
        content.addSubview(buildMeta)

        refreshShortcuts()
        refreshPermission()
        refreshLogin()
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    private let permissionCheck: () -> Bool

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
        permissionBadge.granted = permissionCheck()
    }

    @objc private func openPermission() {
        if !permissionCheck() { openScreenPermissionSettings() }
    }

    private func refreshShortcuts() {
        for action in ShortcutAction.allCases {
            let current = preferences.shortcut(action)
            shortcutButtons[action]?.title = current.display
            shortcutResets[action]?.isHidden = current.matches(action.defaultKey)
            shortcutHints[action]?.stringValue = failed.contains(action) ? "已被占用" : ""
        }
    }

    @objc private func resetShortcut(_ sender: NSButton) {
        guard let action = ShortcutAction(rawValue: UInt32(sender.tag)) else { return }
        stopRecording()
        if register(action.defaultKey, action) {
            failed.remove(action)
            refreshShortcuts()
        } else {
            shortcutHints[action]?.stringValue = "默认键被占用"
        }
    }

    private func refreshLogin() {
        let state = SMAppService.mainApp.status
        loginSwitch.state = state == .enabled || state == .requiresApproval ? .on : .off
        let awaitingApproval = state == .requiresApproval
        loginApproval.isHidden = !awaitingApproval
        loginStatus.isHidden = !awaitingApproval
        loginStatus.stringValue = awaitingApproval ? "请在系统设置 → 登录项中允许" : ""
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
            loginStatus.stringValue = "无法更改登录启动"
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
        let joined = current.isEmpty ? token : "\(current) \(token)"
        ruleField.stringValue = joined
        updateExample(persist: true)
    }

    @objc private func record(_ sender: NSButton) {
        guard let action = ShortcutAction(rawValue: UInt32(sender.tag)) else { return }
        stopRecording()
        recording = action
        shortcutButtons[action]?.title = "按下快捷键…"
        shortcutButtons[action]?.active = true
        shortcutHints[action]?.stringValue = "Esc 取消"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil, event.window == self.window else { return event }
            if event.keyCode == 53 { self.stopRecording() }
            else if let key = Shortcut(event: event) { self.receive(key) }
            else { self.shortcutHints[action]?.stringValue = "需含 ⌘/⌥/⌃" }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let action = recording else { return }
        guard register(key, action) else {
            shortcutHints[action]?.stringValue = "已被占用"
            return
        }
        failed.remove(action)
        stopRecording()
        refreshShortcuts()
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let recording {
            shortcutButtons[recording]?.title = preferences.shortcut(recording).display
            shortcutButtons[recording]?.active = false
            shortcutHints[recording]?.stringValue = failed.contains(recording) ? "已被占用" : ""
        }
        recording = nil
    }

    func refreshDirectory() {
        let directory = preferences.directory
        let text = directory.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "每次询问"
        directoryButton.title = text
        directoryButton.trailingInset = directory == nil ? 12 : 28
        directoryButton.muted = directory == nil
        directoryButton.toolTip = directory?.path
        directoryButton.setAccessibilityValue(directory?.path ?? "每次询问")
        resetDirectory.isHidden = directory == nil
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
        example.stringValue = "预览：" + PNGFiles.stem(rule: preferences.rule) + ".png"
        ruleField.toolTip = "支持 {date} 日期、{time} 时间"
    }

    private func addLabel(_ title: String, y: CGFloat, in container: NSView) {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: 13, weight: .regular)
        field.textColor = .labelColor
        field.alignment = .right
        field.frame = CGRect(x: 12, y: y, width: Layout.labelRight - 12, height: 18)
        container.addSubview(field)
    }
}

private final class VersionBadge: NSView {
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
        GlintTheme.controlFill.setFill()
        rounded(bounds, 5).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                            y: (bounds.height - size.height) / 2),
                                withAttributes: attrs)
    }
}

private final class PermissionStatusPill: NSButton {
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
        let dark = GlintTheme.isDark(effectiveAppearance)
        let color = granted ? glintGreen : NSColor(srgbRed: 0.90, green: 0.56, blue: 0.12, alpha: 1)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        color.withAlphaComponent(hover && !granted ? (dark ? 0.24 : 0.16) : (dark ? 0.15 : 0.10)).setFill()
        shape.fill()
        color.withAlphaComponent(dark ? 0.35 : 0.24).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        // Status dot
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: 10, y: (bounds.height - 6.5) / 2, width: 6.5, height: 6.5)).fill()

        let label = granted ? "屏幕录制已授权" : "屏幕录制未授权 · 去开启"
        let fg = dark ? color.blended(withFraction: 0.25, of: .white) ?? color : color.blended(withFraction: 0.22, of: .black) ?? color
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: fg
        ]
        let size = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: CGPoint(x: 21, y: (bounds.height - size.height) / 2), withAttributes: attrs)
    }
}

private final class TokenChip: NSButton {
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
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 5)
        (hover ? GlintTheme.controlHover : (dark ? NSColor.white.withAlphaComponent(0.06) : NSColor.white)).setFill()
        shape.fill()
        GlintTheme.controlBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()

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

private final class ShottrSettingsCanvas: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        (dark ? NSColor(srgbRed: 0.10, green: 0.11, blue: 0.135, alpha: 1) : NSColor.white).setFill()
        bounds.fill()
    }
}

private final class InsetWellView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let fill = dark ? NSColor(srgbRed: 0.14, green: 0.155, blue: 0.185, alpha: 1)
            : NSColor(srgbRed: 0.962, green: 0.966, blue: 0.975, alpha: 1)
        fill.setFill()
        rounded(bounds, 12).fill()
    }
}

private final class PillInputContainer: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        (dark ? NSColor(srgbRed: 0.18, green: 0.20, blue: 0.24, alpha: 1) : NSColor.white).setFill()
        shape.fill()
        (dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

private final class PillFieldButton: NSButton {
    enum AlignmentMode { case center, leading }
    var alignmentMode: AlignmentMode = .center { didSet { needsDisplay = true } }
    var leadingSymbol: String? { didSet { needsDisplay = true } }
    var active = false { didSet { needsDisplay = true } }
    var muted = false { didSet { needsDisplay = true } }
    var trailingInset: CGFloat = 12 { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(title: String) {
        super.init(frame: .zero)
        self.title = title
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
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        let fill: NSColor
        let border: NSColor
        if active {
            let accent = dark ? frameBlue : glintBlue
            fill = dark ? NSColor(srgbRed: 0.18, green: 0.21, blue: 0.27, alpha: 1) : NSColor.white
            border = accent.withAlphaComponent(0.75)
        } else {
            fill = dark
                ? NSColor(srgbRed: hover ? 0.22 : 0.18, green: hover ? 0.24 : 0.20, blue: hover ? 0.29 : 0.24, alpha: 1)
                : (hover ? NSColor(srgbRed: 0.985, green: 0.988, blue: 0.995, alpha: 1) : NSColor.white)
            border = dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)
        }
        fill.setFill()
        shape.fill()
        border.setStroke()
        shape.lineWidth = active ? 1.5 : 1
        shape.stroke()

        let color: NSColor = active ? (dark ? frameBlue : glintBlue)
            : (muted ? .secondaryLabelColor : .labelColor)
        var textX: CGFloat = 12
        if let leadingSymbol, let img = symbol(leadingSymbol, "", size: 12, weight: .medium) {
            let r = CGRect(x: 11, y: (bounds.height - img.size.height) / 2, width: img.size.width, height: img.size.height)
            drawTinted(img, in: r, color: .secondaryLabelColor)
            textX = r.maxX + 6
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.alignment = alignmentMode == .center ? .center : .left
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        let textRect = CGRect(x: textX, y: (bounds.height - 16) / 2,
                              width: max(10, bounds.width - textX - trailingInset), height: 16)
        (title as NSString).draw(in: textRect, withAttributes: attrs)
    }
}
