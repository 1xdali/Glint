import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []
    private var shortcutButtons: [ShortcutAction: NSButton] = [:]
    private var shortcutHints: [ShortcutAction: NSTextField] = [:]
    private let directoryPath = NSTextField(labelWithString: "")
    private var directoryButton = NSButton()
    private var resetDirectory = NSButton()
    private var ruleField = NSTextField()
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
    private let loginSwitch = NSSwitch()
    private let loginStatus = NSTextField(labelWithString: "")
    private let loginApproval = NSButton()
    private(set) var recording: ShortcutAction?

    init(preferences: Preferences) {
        self.preferences = preferences
        let bounds = CGRect(x: 0, y: 0, width: 474, height: 310)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = FlippedView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        section("快捷键", y: 16)
        for (index, action) in ShortcutAction.allCases.enumerated() {
            let y = CGFloat(39 + index * 35)
            addRow(title: action.title, y: y)
            let button = NSButton(title: preferences.shortcut(action).display, target: self, action: #selector(record(_:)))
            button.tag = Int(action.rawValue)
            button.bezelStyle = .rounded
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.frame = CGRect(x: 165, y: y - 2, width: 125, height: 28)
            button.setAccessibilityLabel(action.title)
            content.addSubview(button)
            shortcutButtons[action] = button
            let hint = label("", size: 11, weight: .regular)
            hint.textColor = .secondaryLabelColor
            hint.frame = CGRect(x: 297, y: y + 3, width: 157, height: 19)
            content.addSubview(hint)
            shortcutHints[action] = hint
        }

        section("文件保存", y: 120)
        let directoryY: CGFloat = 144
        addRow(title: "保存目录", y: directoryY)
        directoryPath.font = .systemFont(ofSize: 12)
        directoryPath.textColor = .secondaryLabelColor
        directoryPath.lineBreakMode = .byTruncatingMiddle
        directoryPath.frame = CGRect(x: 168, y: directoryY + 4, width: 174, height: 20)
        content.addSubview(directoryPath)
        directoryButton = NSButton(title: "选取…", target: self, action: #selector(chooseDirectory))
        directoryButton.frame = CGRect(x: 344, y: directoryY - 2, width: 79, height: 28)
        directoryButton.setAccessibilityLabel("选择保存目录")
        content.addSubview(directoryButton)
        resetDirectory = NSButton(image: symbol("xmark.circle", "恢复每次询问", size: 12) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.frame = CGRect(x: 427, y: directoryY, width: 24, height: 24)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        content.addSubview(resetDirectory)

        let namingY: CGFloat = 181
        addRow(title: "文件命名规则", y: namingY)
        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 168, y: namingY, width: 282, height: 22)
        ruleField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        ruleField.setAccessibilityLabel("文件命名规则")
        ruleField.delegate = self
        content.addSubview(ruleField)
        example = label("", size: 11, weight: .regular)
        example.textColor = .secondaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: 169, y: namingY + 25, width: 280, height: 18)
        content.addSubview(example)

        section("登录启动", y: 244)
        addRow(title: "登录时启动 Glint", y: 269)
        loginSwitch.frame = CGRect(x: 168, y: 269, width: 42, height: 25)
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        content.addSubview(loginSwitch)
        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.frame = CGRect(x: 218, y: 272, width: 136, height: 23)
        content.addSubview(loginStatus)
        loginApproval.title = "登录项设置…"
        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.frame = CGRect(x: 351, y: 266, width: 103, height: 30)
        content.addSubview(loginApproval)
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
        loginApproval.isHidden = state != .requiresApproval
        switch state {
        case .enabled: loginStatus.stringValue = "已启用"
        case .requiresApproval: loginStatus.stringValue = "等待在系统设置中允许"
        case .notFound: loginStatus.stringValue = "尚未注册"
        default: loginStatus.stringValue = ""
        }
    }

    @objc private func toggleLogin() {
        do {
            if loginSwitch.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch {
            refreshLogin()
            loginStatus.stringValue = error.localizedDescription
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
        shortcutButtons[action]?.title = "按下快捷键"
        shortcutHints[action]?.stringValue = "按 Esc 取消"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil, event.window == self.window else { return event }
            if event.keyCode == 53 { self.stopRecording() }
            else if let key = Shortcut(event: event) { self.receive(key) }
            else { self.shortcutHints[action]?.stringValue = "请加入 ⌘、⌥ 或 ⌃ 修饰键" }
            return nil
        }
    }

    func receive(_ key: Shortcut) {
        guard let action = recording else { return }
        guard register(key, action) else {
            shortcutHints[action]?.stringValue = "快捷键已被占用，请换一个组合"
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
            shortcutHints[recording]?.stringValue = failed.contains(recording) ? "快捷键已被占用，请更换" : ""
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

    private func section(_ title: String, y: CGFloat) {
        let heading = label(title, size: 12, weight: .semibold)
        heading.frame = CGRect(x: 23, y: y, width: 82, height: 18)
        heading.textColor = .secondaryLabelColor
        content.addSubview(heading)
        let divider = NSBox(frame: CGRect(x: 107, y: y + 8, width: 343, height: 1))
        divider.boxType = .separator
        content.addSubview(divider)
    }

    private func addRow(title: String, y: CGFloat) {
        let field = label(title, size: 13, weight: .regular)
        field.frame = CGRect(x: 23, y: y + 3, width: 138, height: 20)
        content.addSubview(field)
    }

    private func label(_ value: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }
}
