import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Layout {
        static let width: CGFloat = 476
        static let height: CGFloat = 356
        static let margin: CGFloat = 20
        static var cardWidth: CGFloat { width - margin * 2 }
        static let iconX: CGFloat = 14
        static let titleX: CGFloat = 48
        static let controlX: CGFloat = 148
        static var cardRight: CGFloat { cardWidth - 14 }
        static let buttonWidth: CGFloat = 104
    }

    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []
    private var shortcutButtons: [ShortcutAction: ActionPillButton] = [:]
    private var shortcutHints: [ShortcutAction: NSTextField] = [:]
    private let directoryPath = NSTextField(labelWithString: "")
    private var directoryButton = ActionPillButton(title: "选取…", style: .secondary)
    private var resetDirectory = NSButton()
    private var ruleField = NSTextField()
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
    private let loginSwitch = NSSwitch()
    private let loginStatus = NSTextField(labelWithString: "")
    private let loginApproval = ActionPillButton(title: "打开设置…", style: .secondary)
    private(set) var recording: ShortcutAction?

    init(preferences: Preferences) {
        self.preferences = preferences
        let bounds = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = CanvasView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // Section 1: 快捷键
        addSectionHeader("快捷键", y: 16)
        let shortcutCard = CardView(frame: CGRect(x: Layout.margin, y: 38, width: Layout.cardWidth, height: 92))
        content.addSubview(shortcutCard)

        let shortcutIcons: [(String, NSColor)] = [
            ("viewfinder", glintBlue),
            ("crop", NSColor(srgbRed: 0.36, green: 0.35, blue: 0.88, alpha: 1))
        ]
        for (index, action) in ShortcutAction.allCases.enumerated() {
            let rowY = CGFloat(index * 46)
            if index > 0 {
                shortcutCard.addSubview(HairlineView(frame: CGRect(x: Layout.titleX, y: rowY,
                                                                   width: Layout.cardWidth - Layout.titleX - 14, height: 1)))
            }
            let (iconName, tint) = shortcutIcons[index % shortcutIcons.count]
            shortcutCard.addSubview(IconBadge(symbol: iconName, tint: tint,
                                              frame: CGRect(x: Layout.iconX, y: rowY + 11, width: 24, height: 24)))
            let rowTitle = makeLabel(action.title, size: 13, weight: .regular)
            rowTitle.frame = CGRect(x: Layout.titleX, y: rowY + 13, width: 92, height: 20)
            shortcutCard.addSubview(rowTitle)

            let button = ActionPillButton(title: preferences.shortcut(action).display, style: .secondary,
                                          target: self, action: #selector(record(_:)))
            button.tag = Int(action.rawValue)
            button.fontSize = 12
            button.cornerRadius = 7
            button.frame = CGRect(x: Layout.cardRight - Layout.buttonWidth, y: rowY + 9,
                                  width: Layout.buttonWidth, height: 28)
            button.setAccessibilityLabel("修改\(action.title)快捷键")
            shortcutCard.addSubview(button)
            shortcutButtons[action] = button

            let hint = makeLabel("", size: 11)
            hint.textColor = .secondaryLabelColor
            hint.alignment = .right
            hint.lineBreakMode = .byTruncatingTail
            hint.frame = CGRect(x: Layout.controlX, y: rowY + 15,
                                width: button.frame.minX - Layout.controlX - 10, height: 16)
            shortcutCard.addSubview(hint)
            shortcutHints[action] = hint
        }

        // Section 2: 文件保存
        addSectionHeader("文件保存", y: 146)
        let saveCard = CardView(frame: CGRect(x: Layout.margin, y: 168, width: Layout.cardWidth, height: 112))
        content.addSubview(saveCard)

        // Row 1: 保存位置
        saveCard.addSubview(IconBadge(symbol: "folder", tint: NSColor(srgbRed: 0.08, green: 0.58, blue: 0.62, alpha: 1),
                                      frame: CGRect(x: Layout.iconX, y: 11, width: 24, height: 24)))
        let dirLabel = makeLabel("保存位置", size: 13)
        dirLabel.frame = CGRect(x: Layout.titleX, y: 13, width: 88, height: 20)
        saveCard.addSubview(dirLabel)

        directoryPath.font = .systemFont(ofSize: 12)
        directoryPath.textColor = .secondaryLabelColor
        directoryPath.lineBreakMode = .byTruncatingMiddle
        directoryPath.frame = CGRect(x: Layout.controlX, y: 15,
                                     width: Layout.cardRight - Layout.buttonWidth - Layout.controlX - 10, height: 18)
        saveCard.addSubview(directoryPath)

        directoryButton = ActionPillButton(title: "选取…", style: .secondary,
                                           target: self, action: #selector(chooseDirectory))
        directoryButton.fontSize = 12
        directoryButton.cornerRadius = 7
        directoryButton.frame = CGRect(x: Layout.cardRight - Layout.buttonWidth, y: 9,
                                       width: Layout.buttonWidth, height: 28)
        directoryButton.setAccessibilityLabel("选择保存目录")
        saveCard.addSubview(directoryButton)

        resetDirectory = NSButton(image: symbol("xmark.circle.fill", "恢复每次询问", size: 13) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.contentTintColor = .tertiaryLabelColor
        resetDirectory.frame = CGRect(x: Layout.cardRight - 22, y: 11, width: 22, height: 24)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        saveCard.addSubview(resetDirectory)

        // Hairline between save rows
        saveCard.addSubview(HairlineView(frame: CGRect(x: Layout.titleX, y: 46,
                                                       width: Layout.cardWidth - Layout.titleX - 14, height: 1)))

        // Row 2: 文件名
        saveCard.addSubview(IconBadge(symbol: "doc.text", tint: NSColor(srgbRed: 0.90, green: 0.50, blue: 0.14, alpha: 1),
                                      frame: CGRect(x: Layout.iconX, y: 58, width: 24, height: 24)))
        let nameLabel = makeLabel("文件名", size: 13)
        nameLabel.frame = CGRect(x: Layout.titleX, y: 60, width: 88, height: 20)
        saveCard.addSubview(nameLabel)

        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: Layout.controlX, y: 57, width: Layout.cardRight - Layout.controlX, height: 24)
        ruleField.font = .systemFont(ofSize: 12)
        ruleField.bezelStyle = .roundedBezel
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        saveCard.addSubview(ruleField)

        example = makeLabel("", size: 11)
        example.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        example.textColor = .tertiaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: Layout.controlX + 2, y: 86, width: Layout.cardRight - Layout.controlX - 2, height: 16)
        saveCard.addSubview(example)

        // Section 3: 登录启动 (standalone compact card, no redundant heading)
        let loginCard = CardView(frame: CGRect(x: Layout.margin, y: 294, width: Layout.cardWidth, height: 46))
        content.addSubview(loginCard)

        loginCard.addSubview(IconBadge(symbol: "power", tint: glintGreen,
                                       frame: CGRect(x: Layout.iconX, y: 11, width: 24, height: 24)))
        let loginLabel = makeLabel("登录时启动 Glint", size: 13)
        loginLabel.frame = CGRect(x: Layout.titleX, y: 13, width: 130, height: 20)
        loginCard.addSubview(loginLabel)

        loginSwitch.sizeToFit()
        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: Layout.cardRight - loginSwitch.frame.width,
                                           y: (46 - loginSwitch.frame.height) / 2))
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        loginCard.addSubview(loginSwitch)

        let approvalX = loginSwitch.frame.minX - 92
        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.fontSize = 11.5
        loginApproval.cornerRadius = 6
        loginApproval.frame = CGRect(x: approvalX, y: 10, width: 82, height: 26)
        loginCard.addSubview(loginApproval)

        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.alignment = .right
        loginStatus.lineBreakMode = .byTruncatingTail
        loginStatus.frame = CGRect(x: Layout.controlX, y: 15, width: approvalX - Layout.controlX - 8, height: 16)
        loginCard.addSubview(loginStatus)

        refreshLogin()
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    func show() {
        for action in ShortcutAction.allCases {
            shortcutHints[action]?.stringValue = failed.contains(action) ? "快捷键已被占用" : ""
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
        loginStatus.stringValue = awaitingApproval ? "需在系统设置中允许" : ""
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
        shortcutButtons[action]?.activeHighlight = true
        shortcutHints[action]?.stringValue = "Esc 取消"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil, event.window == self.window else { return event }
            if event.keyCode == 53 { self.stopRecording() }
            else if let key = Shortcut(event: event) { self.receive(key) }
            else { self.shortcutHints[action]?.stringValue = "请加入 ⌘、⌥ 或 ⌃" }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let action = recording else { return }
        guard register(key, action) else {
            shortcutHints[action]?.stringValue = "已被占用，请更换"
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
            shortcutButtons[recording]?.activeHighlight = false
            shortcutHints[recording]?.stringValue = failed.contains(recording) ? "快捷键已被占用" : ""
        }
        recording = nil
    }

    func refreshDirectory() {
        let directory = preferences.directory
        directoryPath.stringValue = directory.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "每次询问"
        directoryPath.toolTip = directory?.path
        directoryPath.setAccessibilityValue(directory?.path ?? "每次询问")
        directoryButton.toolTip = directory?.path
        resetDirectory.isHidden = directory == nil
        let buttonWidth = directory == nil ? Layout.buttonWidth : Layout.buttonWidth - 26
        directoryButton.frame = CGRect(x: Layout.cardRight - (directory == nil ? buttonWidth : buttonWidth + 26),
                                       y: 9, width: buttonWidth, height: 28)
        directoryPath.frame.size.width = directoryButton.frame.minX - Layout.controlX - 10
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

    private func addSectionHeader(_ title: String, y: CGFloat) {
        let heading = makeLabel(title, size: 11.5, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        heading.frame = CGRect(x: Layout.margin + 6, y: y, width: 140, height: 16)
        content.addSubview(heading)
    }

    private func makeLabel(_ value: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }
}
