import AppKit
import Carbon

@MainActor
final class CaptureMenu: NSObject {
    let menu = NSMenu()
    private let captureItem = NSMenuItem(title: t("截图", "Capture"), action: #selector(capture), keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: t("设置…", "Settings…"), action: #selector(settings), keyEquivalent: ",")
    private let quitItem = NSMenuItem(title: t("退出 Glint", "Quit Glint"), action: #selector(quit), keyEquivalent: "q")
    private(set) var shortcutText = ""
    var onCapture: () -> Void = {}, onSettings: () -> Void = {}, onQuit: () -> Void = {}

    override init() {
        super.init()
        menu.autoenablesItems = false
        add(captureItem, "viewfinder"); menu.addItem(.separator())
        add(settingsItem, "gearshape")
        add(quitItem, "power")
    }

    func apply(_ s: Shortcut?, conflicted: Bool) {
        captureItem.title = t("截图", "Capture")
        settingsItem.title = t("设置…", "Settings…")
        quitItem.title = t("退出 Glint", "Quit Glint")
        guard let s, !conflicted else {
            shortcutText = ""
            captureItem.toolTip = conflicted ? t("快捷键已被占用，可在设置中更换。", "Shortcut in use. Change it in Settings.") : nil
            captureItem.keyEquivalent = ""
            captureItem.keyEquivalentModifierMask = []
            return
        }
        shortcutText = s.display
        captureItem.toolTip = nil
        captureItem.keyEquivalent = eq(s.label)
        var f: NSEvent.ModifierFlags = []
        if s.modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }; if s.modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if s.modifiers & UInt32(optionKey) != 0 { f.insert(.option) }; if s.modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        captureItem.keyEquivalentModifierMask = f
    }

    private func eq(_ l: String) -> String {
        let map = ["↩": "\r", "⇥": "\t", "空格": " ", "⌫": "\u{8}", "⌤": "\u{3}", "←": "\u{F702}", "→": "\u{F703}", "↓": "\u{F701}", "↑": "\u{F700}"]
        if let v = map[l] { return v }
        if l.first == "F", let n = Int(l.dropFirst()), (1...12).contains(n), let u = UnicodeScalar(0xF703 + n) { return String(u) }
        return l.lowercased()
    }

    private func add(_ item: NSMenuItem, _ icon: String) {
        item.target = self; item.image = symbol(icon, item.title, size: 13); item.image?.isTemplate = true; menu.addItem(item)
    }
    @objc private func capture() { onCapture() }
    @objc private func settings() { onSettings() }
    @objc private func quit() { onQuit() }
}

@MainActor
final class MenuPreview: NSView {
    private let commands: CaptureMenu
    init(commands: CaptureMenu) { self.commands = commands; super.init(frame: CGRect(x: 0, y: 0, width: 202, height: 94)) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let b = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7)
        NSColor.windowBackgroundColor.setFill(); b.fill(); NSColor.separatorColor.setStroke(); b.stroke()
        let keys = [commands.shortcutText, "", "⌘,", "⌘Q"]; var y: CGFloat = 7
        for (i, item) in commands.menu.items.enumerated() {
            if item.isSeparatorItem { NSColor.separatorColor.setFill(); CGRect(x: 11, y: y + 4, width: bounds.width - 22, height: 1).fill(); y += 10; continue }
            if i == 0 { NSColor.selectedContentBackgroundColor.setFill(); rounded(CGRect(x: 5, y: y, width: bounds.width - 10, height: 23), 5).fill() }
            let tint: NSColor = i == 0 ? .alternateSelectedControlTextColor : .labelColor
            if let img = item.image { drawTinted(img, in: CGRect(x: 12, y: y + 4, width: 16, height: 16), color: tint) }
            let font = NSFont.menuFont(ofSize: 13)
            (item.title as NSString).draw(at: CGPoint(x: 36, y: y + 3), withAttributes: [.foregroundColor: tint, .font: font])
            let kAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: i == 0 ? tint : NSColor.secondaryLabelColor, .font: font]
            (keys[i] as NSString).draw(at: CGPoint(x: bounds.width - 12 - (keys[i] as NSString).size(withAttributes: kAttrs).width, y: y + 3), withAttributes: kAttrs)
            y += 23
        }
    }
}
