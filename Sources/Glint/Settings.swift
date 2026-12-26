import AppKit

@MainActor
final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    let window: NSWindow
    let content: NSView
    let preferences: Preferences
    var register: (Shortcut, ShortcutAction) -> Bool = { _, _ in false }
    var failed: Set<ShortcutAction> = []
    private var shortcutButtons: [ShortcutAction: NSButton] = [:]
    private var shortcutHints: [ShortcutAction: NSTextField] = [:]
    private var directoryButton = NSButton()
    private var resetDirectory = NSButton()
    private var ruleField = NSTextField()
    private var example = NSTextField(labelWithString: "")
    private var monitor: Any?
    private(set) var recording: ShortcutAction?

    init(preferences: Preferences) {
        self.preferences = preferences
        let bounds = CGRect(x: 0, y: 0, width: 490, height: 328)
        window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        content = FlippedView(frame: bounds)
        super.init()
        window.title = "Glint 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        let mark = NSImageView(image: glintGlyph(size: 27, color: glintBlue))
        mark.frame = CGRect(x: 24, y: 22, width: 27, height: 27)
        content.addSubview(mark)
        let heading = label("截图设置", size: 20, weight: .semibold)
        heading.frame = CGRect(x: 60, y: 23, width: 250, height: 27)
        content.addSubview(heading)

        for (index, action) in ShortcutAction.allCases.enumerated() {
            let y = CGFloat(66 + index * 61)
            addRow(title: action.title, y: y)
            let button = NSButton(title: preferences.shortcut(action).display, target: self, action: #selector(record(_:)))
            button.tag = Int(action.rawValue)
            button.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
            button.frame = CGRect(x: 193, y: y + 5, width: 139, height: 30)
            button.setAccessibilityLabel(action.title)
            content.addSubview(button)
            shortcutButtons[action] = button
            let hint = label("", size: 11, weight: .regular)
            hint.textColor = .secondaryLabelColor
            hint.frame = CGRect(x: 196, y: y + 35, width: 267, height: 17)
            content.addSubview(hint)
            shortcutHints[action] = hint
        }

        let directoryY: CGFloat = 188
        addRow(title: "保存目录", y: directoryY)
        directoryButton = NSButton(title: "", target: self, action: #selector(chooseDirectory))
        directoryButton.frame = CGRect(x: 193, y: directoryY + 7, width: 227, height: 30)
        directoryButton.lineBreakMode = .byTruncatingMiddle
        directoryButton.setAccessibilityLabel("选择保存目录")
        content.addSubview(directoryButton)
        resetDirectory = NSButton(image: symbol("xmark.circle", "恢复每次询问", size: 13) ?? NSImage(),
                                  target: self, action: #selector(clearDirectory))
        resetDirectory.isBordered = false
        resetDirectory.frame = CGRect(x: 429, y: directoryY + 9, width: 27, height: 26)
        resetDirectory.toolTip = "恢复每次询问"
        resetDirectory.setAccessibilityLabel("恢复每次询问")
        content.addSubview(resetDirectory)

        let namingY: CGFloat = 249
        addRow(title: "文件命名规则", y: namingY)
        ruleField = NSTextField(string: preferences.rule)
        ruleField.frame = CGRect(x: 196, y: namingY + 9, width: 258, height: 24)
        ruleField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        ruleField.setAccessibilityLabel("文件命名规则")
        ruleField.delegate = self
        content.addSubview(ruleField)
        example = label("", size: 11, weight: .regular)
        example.textColor = .secondaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.frame = CGRect(x: 196, y: namingY + 38, width: 258, height: 17)
        content.addSubview(example)
        updateExample(persist: false)
        refreshDirectory()
        window.center()
    }

    func show() {
        for action in ShortcutAction.allCases {
            if failed.contains(action) { shortcutHints[action]?.stringValue = "快捷键已被占用，请更换" }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { stopRecording() }
    func windowDidResignKey(_ notification: Notification) { stopRecording() }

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

    private func refreshDirectory() {
        let directory = preferences.directory
        directoryButton.title = directory?.lastPathComponent ?? "每次询问…"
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

    private func addRow(title: String, y: CGFloat) {
        let divider = NSBox(frame: CGRect(x: 24, y: y, width: 442, height: 1))
        divider.boxType = .separator
        content.addSubview(divider)
        let title = label(title, size: 13, weight: .medium)
        title.frame = CGRect(x: 24, y: y + 14, width: 152, height: 20)
        content.addSubview(title)
    }

    private func label(_ value: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }
}
