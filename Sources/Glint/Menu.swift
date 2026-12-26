import AppKit

final class MenuRow: NSButton {
    private let icon: NSImageView
    private let label: NSTextField
    private let suffix: NSTextField
    private var isHovered = false
    private var tracking: NSTrackingArea?
    var primary = false { didSet { needsDisplay = true; refreshColors() } }
    var keyText: String {
        get { suffix.stringValue }
        set { suffix.stringValue = newValue }
    }

    init(title: String, symbol name: String, key: String, width: CGFloat) {
        icon = NSImageView(image: symbol(name, title, size: 14) ?? NSImage())
        label = NSTextField(labelWithString: title)
        suffix = NSTextField(labelWithString: key)
        super.init(frame: .zero)
        self.title = ""
        isBordered = false
        setAccessibilityLabel(title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        suffix.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        suffix.alignment = .right
        icon.frame = CGRect(x: 10, y: 8, width: 18, height: 18)
        label.frame = CGRect(x: 37, y: 7, width: 99, height: 19)
        suffix.frame = CGRect(x: 134, y: 7, width: width - 145, height: 17)
        addSubview(icon)
        addSubview(label)
        addSubview(suffix)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }

    private func refreshColors() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        icon.contentTintColor = primary ? (dark ? frameBlue : glintBlue) : .secondaryLabelColor
        suffix.textColor = .secondaryLabelColor
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color = primary ? (dark ? frameBlue : glintBlue) : NSColor.labelColor
        color.withAlphaComponent(primary ? (isHovered ? 0.18 : 0.10) : (isHovered ? 0.09 : 0)).setFill()
        rounded(bounds, 8).fill()
    }
}

@MainActor
final class MenuContent: NSViewController {
    static let size = CGSize(width: 237, height: 119)
    private let capture = MenuRow(title: "截图", symbol: "viewfinder", key: "", width: 221)
    var onCapture: () -> Void = {}
    var onSettings: () -> Void = {}
    var onQuit: () -> Void = {}

    override func loadView() {
        view = FlippedView(frame: CGRect(origin: .zero, size: Self.size))
        preferredContentSize = Self.size
        capture.primary = true
        add(capture, y: 8, action: #selector(start))
        let line = NSBox(frame: CGRect(x: 17, y: 48, width: 203, height: 1))
        line.boxType = .separator
        view.addSubview(line)
        add(MenuRow(title: "设置", symbol: "gearshape", key: "⌘,", width: 221),
            y: 52, action: #selector(settings))
        add(MenuRow(title: "退出 Glint", symbol: "power", key: "⌘Q", width: 221),
            y: 81, action: #selector(quit))
    }

    func apply(shortcut: String, conflicted: Bool) {
        capture.keyText = conflicted ? "快捷键冲突" : shortcut
        capture.toolTip = conflicted ? "请在设置中更换快捷键" : shortcut
    }

    private func add(_ row: MenuRow, y: CGFloat, action: Selector) {
        row.frame = CGRect(x: 8, y: y, width: 221, height: 33)
        row.target = self
        row.action = action
        view.addSubview(row)
    }

    @objc private func start() { onCapture() }
    @objc private func settings() { onSettings() }
    @objc private func quit() { onQuit() }
}
