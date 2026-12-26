import AppKit
import ServiceManagement

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private enum Form {
        static let left: CGFloat = 25
        static let controls: CGFloat = 165
        static let right: CGFloat = 435
        static let buttonWidth: CGFloat = 110
        static var buttonX: CGFloat { right - buttonWidth }
    }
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
        let bounds = CGRect(x: 0, y: 0, width: 460, height: 286)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = FlippedView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        section("快捷键", y: 21)
        for (index, action) in ShortcutAction.allCases.enumerated() {
            let y = CGFloat(42 + index * 34)
            addRow(title: action.title, y: y)
            let button = NSButton(title: preferences.shortcut(action).display, target: self, action: #selector(record(_:)))
            button.tag = Int(action.rawValue)
            button.bezelStyle = .rounded
            button.font = .systemFont(ofSize: 12)
            button.frame = CGRect(x: Form.buttonX, y: y - 2, width: Form.buttonWidth, height: 28)
            button.setAccessibilityLabel("修改\(action.title)快捷键")
            content.addSubview(button)
            shortcutButtons[action] = button
            let hint = label("", size: 11)
            hint.textColor = .secondaryLabelColor
            hint.lineBreakMode = .byTruncatingTail
            hint.frame = CGRect(x: Form.controls, y: y + 4, width: Form.buttonX - Form.controls - 10, height: 19)
            content.addSubview(hint)
            shortcutHints[action] = hint
        }

        section("文件保存", y: 125)
        let directoryY: CGFloat = 146
        addRow(title: "保存位置", y: directoryY)
        directoryPath.font = .systemFont(ofSize: 12)
        directoryPath.textColor = .secondaryLabelColor
        directoryPath.lineBreakMode = .byTruncatingMiddle
        directoryPath.frame = CGRect(x: Form.controls, y: directoryY + 4,
                                     width: Form.buttonX - Form.controls - 10, height: 20)
        content.addSubview(directoryPath)
        directoryButton = NSButton(title: "选取…", target: self, action: #selector(chooseDirectory))
        directoryButton.frame = CGRect(x: Form.buttonX, y: directoryY - 2, width: Form.buttonWidth, height: 28)
        directoryButton.setAccessibilityLabel("选择保存目录")
        content.addSubview(directoryButton)
        resetDirectory = NSButton(image: symbol("xmark.circle", "恢复每次询问", size: 12) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.frame = CGRect(x: Form.right - 23, y: directoryY, width: 23, height: 24)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        content.addSubview(resetDirectory)

        let namingY: CGFloat = 181
        addRow(title: "文件名", y: namingY)
        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: Form.controls, y: namingY, width: Form.right - Form.controls, height: 22)
        ruleField.font = .systemFont(ofSize: 12)
        ruleField.setAccessibilityLabel("文件名")
        ruleField.delegate = self
        content.addSubview(ruleField)
        example = label("", size: 11)
        example.textColor = .secondaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: Form.controls, y: namingY + 25, width: Form.right - Form.controls, height: 18)
        content.addSubview(example)

        let loginY: CGFloat = 243
        addRow(title: "登录时启动 Glint", y: loginY)
        loginSwitch.sizeToFit()
        loginSwitch.setFrameOrigin(CGPoint(x: Form.right - loginSwitch.frame.width, y: loginY))
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        loginSwitch.setAccessibilityLabel("登录时启动 Glint")
        content.addSubview(loginSwitch)
        let approvalX = loginSwitch.frame.minX - 95
        loginStatus.font = .systemFont(ofSize: 11)
        loginStatus.textColor = .secondaryLabelColor
        loginStatus.frame = CGRect(x: Form.controls, y: loginY + 5, width: approvalX - Form.controls - 8, height: 20)
        loginStatus.lineBreakMode = .byTruncatingTail
        content.addSubview(loginStatus)
        loginApproval.title = "打开设置…"
        loginApproval.target = self
        loginApproval.action = #selector(openLoginSettings)
        loginApproval.frame = CGRect(x: approvalX, y: loginY - 2, width: 86, height: 28)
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
        let awaitingApproval = state == .requiresApproval
        loginApproval.isHidden = !awaitingApproval
        loginStatus.isHidden = !awaitingApproval
        loginStatus.stringValue = awaitingApproval ? "请在系统设置中允许" : ""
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
        directoryButton.frame.size.width = Form.buttonWidth - (directory == nil ? 0 : 27)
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
        let heading = label(title, size: 12)
        heading.frame = CGRect(x: Form.left, y: y, width: 110, height: 18)
        heading.textColor = .secondaryLabelColor
        content.addSubview(heading)
    }

    private func addRow(title: String, y: CGFloat) {
        let field = label(title, size: 13)
        field.frame = CGRect(x: Form.left, y: y + 3, width: Form.controls - Form.left - 10, height: 20)
        content.addSubview(field)
    }

    private func label(_ value: String, size: CGFloat) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size)
        return field
    }
}
