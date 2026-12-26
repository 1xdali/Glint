import AppKit
import Carbon

@MainActor
final class CaptureMenu: NSObject {
    let menu = NSMenu()
    private let captureItem: NSMenuItem
    private(set) var shortcutText = ""
    var onCapture: () -> Void = {}
    var onSettings: () -> Void = {}
    var onQuit: () -> Void = {}

    override init() {
        captureItem = NSMenuItem(title: "截图", action: #selector(capture), keyEquivalent: "")
        super.init()
        menu.autoenablesItems = false
        configure(captureItem, icon: "viewfinder")
        menu.addItem(.separator())
        configure(NSMenuItem(title: "设置…", action: #selector(settings), keyEquivalent: ","), icon: "gearshape")
        configure(NSMenuItem(title: "退出 Glint", action: #selector(quit), keyEquivalent: "q"), icon: "power")
    }

    func apply(_ shortcut: Shortcut, conflicted: Bool) {
        captureItem.title = "截图"
        shortcutText = conflicted ? "" : shortcut.display
        captureItem.toolTip = conflicted ? "快捷键已被占用，可在设置中更换。" : nil
        captureItem.keyEquivalent = conflicted ? "" : equivalent(shortcut.label)
        var flags: NSEvent.ModifierFlags = []
        if shortcut.modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if shortcut.modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if shortcut.modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if shortcut.modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        captureItem.keyEquivalentModifierMask = flags
    }

    private func equivalent(_ label: String) -> String {
        let equivalents = ["↩": "\r", "⇥": "\t", "空格": " ", "⌫": "\u{8}", "⌤": "\u{3}",
                           "←": "\u{F702}", "→": "\u{F703}", "↓": "\u{F701}", "↑": "\u{F700}"]
        if let equivalent = equivalents[label] { return equivalent }
        if label.first == "F", let number = Int(label.dropFirst()), (1...12).contains(number),
           let scalar = UnicodeScalar(0xF703 + number) { return String(scalar) }
        return label.lowercased()
    }

    private func configure(_ item: NSMenuItem, icon: String) {
        item.target = self
        item.image = symbol(icon, item.title, size: 13)
        item.image?.isTemplate = true
        menu.addItem(item)
    }

    @objc private func capture() { onCapture() }
    @objc private func settings() { onSettings() }
    @objc private func quit() { onQuit() }
}

@MainActor
final class MenuPreview: NSView {
    private let commands: CaptureMenu
    init(commands: CaptureMenu) {
        self.commands = commands
        super.init(frame: CGRect(x: 0, y: 0, width: 202, height: 94))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7).fill()
        NSColor.separatorColor.setStroke()
        rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 7).stroke()
        let keys = [commands.shortcutText, "", "⌘,", "⌘Q"]
        var y: CGFloat = 7
        for (i, item) in commands.menu.items.enumerated() {
            if item.isSeparatorItem {
                NSColor.separatorColor.setFill()
                CGRect(x: 11, y: y + 4, width: bounds.width - 22, height: 1).fill()
                y += 10
                continue
            }
            if i == 0 {
                NSColor.selectedContentBackgroundColor.setFill()
                rounded(CGRect(x: 5, y: y, width: bounds.width - 10, height: 23), 5).fill()
            }
            let tint: NSColor = i == 0 ? .alternateSelectedControlTextColor : .labelColor
            let iconFrame = CGRect(x: 12, y: y + 4, width: 16, height: 16)
            if let image = item.image, let context = NSGraphicsContext.current?.cgContext {
                context.saveGState()
                context.clip(to: iconFrame)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                image.draw(in: iconFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                context.setBlendMode(.sourceIn)
                context.setFillColor(tint.cgColor)
                context.fill(iconFrame)
                context.endTransparencyLayer()
                context.restoreGState()
            }
            let font = NSFont.menuFont(ofSize: 13)
            let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: tint, .font: font]
            (item.title as NSString).draw(at: CGPoint(x: 36, y: y + 3), withAttributes: attrs)
            let key = keys[i] as NSString
            let keyAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: i == 0 ? tint : NSColor.secondaryLabelColor, .font: font]
            key.draw(at: CGPoint(x: bounds.width - 12 - key.size(withAttributes: keyAttrs).width, y: y + 3),
                     withAttributes: keyAttrs)
            y += 23
        }
    }
}
