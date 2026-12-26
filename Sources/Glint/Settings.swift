import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Layout {
        static let width: CGFloat = 476
        static let height: CGFloat = 344
        static let wellInset: CGFloat = 24
        static var wellWidth: CGFloat { width - wellInset * 2 }
        static let labelRight: CGFloat = 144
        static let controlX: CGFloat = 160
        static let controlWidth: CGFloat = 236
    }

    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []
    private var shortcutButtons: [ShortcutAction: PillFieldButton] = [:]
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

    init(preferences: Preferences) {
        self.preferences = preferences
        let bounds = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = ShottrSettingsCanvas(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // Soft Shottr-style inset form well
        let well = InsetWellView(frame: CGRect(x: Layout.wellInset, y: 20,
                                               width: Layout.wellWidth, height: Layout.height - 40))
        content.addSubview(well)

        // Section 1: Shortcuts (right-aligned labels + pure-white full-pill controls)
        var y: CGFloat = 22
        for action in ShortcutAction.allCases {
            addLabel(action.title, y: y + 5, in: well)
            let button = PillFieldButton(title: preferences.shortcut(action).display)
            button.tag = Int(action.rawValue)
            button.target = self
            button.action = #selector(record(_:))
            button.frame = CGRect(x: Layout.controlX, y: y, width: 158, height: 28)
            button.setAccessibilityLabel("修改\(action.title)快捷键")
            well.addSubview(button)
            shortcutButtons[action] = button

            let hint = NSTextField(labelWithString: "")
            hint.font = .systemFont(ofSize: 11)
            hint.textColor = .secondaryLabelColor
            hint.lineBreakMode = .byTruncatingTail
            hint.frame = CGRect(x: button.frame.maxX + 10, y: y + 6,
                                width: Layout.wellWidth - button.frame.maxX - 20, height: 16)
            well.addSubview(hint)
            shortcutHints[action] = hint
            y += 40
        }

        // Hairline divider inside well
        y += 4
        well.addSubview(HairlineView(frame: CGRect(x: 22, y: y, width: Layout.wellWidth - 44, height: 1)))
        y += 18

        // Section 2: Save location & Filename
        addLabel("保存位置", y: y + 5, in: well)
        directoryButton.target = self
        directoryButton.action = #selector(chooseDirectory)
        directoryButton.alignmentMode = .leading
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
        ruleField.frame = CGRect(x: 11, y: 5, width: Layout.controlWidth - 22, height: 18)
        ruleField.font = .systemFont(ofSize: 12.5)
        ruleField.isBordered = false
        ruleField.drawsBackground = false
        ruleField.focusRingType = .none
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        fieldPill.addSubview(ruleField)

        example = NSTextField(labelWithString: "")
        example.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        example.textColor = .tertiaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: Layout.controlX + 10, y: y + 32, width: Layout.controlWidth - 10, height: 15)
        well.addSubview(example)
        y += 60

        // Hairline divider inside well
        well.addSubview(HairlineView(frame: CGRect(x: 22, y: y, width: Layout.wellWidth - 44, height: 1)))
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

        let loginCaption = NSTextField(labelWithString: "开机时自动运行 Glint")
        loginCaption.font = .systemFont(ofSize: 12.5)
        loginCaption.textColor = .secondaryLabelColor
        loginCaption.frame = CGRect(x: loginSwitch.frame.maxX + 10, y: y + 3, width: 160, height: 18)
        well.addSubview(loginCaption)

        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.frame = CGRect(x: Layout.wellWidth - 98, y: y - 2, width: 78, height: 26)
        well.addSubview(loginApproval)

        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.frame = CGRect(x: Layout.controlX, y: y + 25, width: Layout.controlWidth, height: 16)
        loginStatus.lineBreakMode = .byTruncatingTail
        well.addSubview(loginStatus)

        refreshLogin()
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    func show() {
        for action in ShortcutAction.allCases {
            shortcutHints[action]?.stringValue = failed.contains(action) ? "已被占用" : ""
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { stopRecording() }
    func windowDidResignKey(_ notification: Notification) { stopRecording() }
    func windowDidBecomeKey(_ notification: Notification) { refreshLogin() }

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
        example.stringValue = PNGFiles.stem(rule: preferences.rule) + ".png"
        ruleField.toolTip = "日期 {date}，时间 {time}"
    }

    private func addLabel(_ title: String, y: CGFloat, in container: NSView) {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: 13, weight: .regular)
        field.textColor = .labelColor
        field.alignment = .right
        field.frame = CGRect(x: 14, y: y, width: Layout.labelRight - 14, height: 18)
        container.addSubview(field)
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
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.alignment = alignmentMode == .center ? .center : .left
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        let textRect = CGRect(x: 12, y: (bounds.height - 16) / 2,
                              width: max(10, bounds.width - 12 - trailingInset), height: 16)
        (title as NSString).draw(in: textRect, withAttributes: attrs)
    }
}
