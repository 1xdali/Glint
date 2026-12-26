import AppKit

let glintBlue = NSColor(srgbRed: 0.16, green: 0.34, blue: 0.80, alpha: 1)
let frameBlue = NSColor(srgbRed: 0.36, green: 0.67, blue: 1, alpha: 1)

func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
}

func glintGlyph(size: CGFloat, color: NSColor) -> NSImage {
    GlintIcon.selected.template(size: size, color: color)
}

func symbol(_ name: String, _ label: String, size: CGFloat = 15) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: label)?
        .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
}

final class ToolbarButton: NSButton {
    var chosen = false { didSet { needsDisplay = true } }
    var primary = false
    var accent: NSColor?
    private var hover = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(icon: String, label: String, hint: String, primary: Bool = false) {
        super.init(frame: .zero)
        self.primary = primary
        title = primary ? label : ""
        image = symbol(icon, label, size: primary ? 12 : 15)
        isBordered = false
        imagePosition = primary ? .imageLeading : .imageOnly
        toolTip = hint
        setAccessibilityLabel(label)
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
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let selectedColor = dark ? frameBlue : glintBlue
        let background: NSColor
        if primary && !isEnabled {
            background = NSColor.labelColor.withAlphaComponent(0.06)
        } else if primary {
            background = hover ? glintBlue.blended(withFraction: 0.2, of: .black)! : glintBlue
        } else if chosen {
            background = selectedColor.withAlphaComponent(hover ? 0.24 : 0.15)
        } else {
            background = NSColor.labelColor.withAlphaComponent(hover && isEnabled ? 0.09 : 0)
        }
        background.setFill()
        rounded(bounds, 8).fill()

        let tint: NSColor = primary && isEnabled ? .white : chosen ? selectedColor :
            (isEnabled ? accent ?? .labelColor : .tertiaryLabelColor)
        let imageSize = image?.size ?? .zero
        let labelFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: tint]
        let textSize = (title as NSString).size(withAttributes: attrs)
        let total = imageSize.width + (primary ? textSize.width + 5 : 0)
        let left = (bounds.width - total) / 2
        if let image {
            let rect = CGRect(x: left, y: (bounds.height - imageSize.height) / 2,
                              width: imageSize.width, height: imageSize.height)
            NSGraphicsContext.saveGraphicsState()
            if let context = NSGraphicsContext.current?.cgContext {
                context.clip(to: rect)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                tint.setFill()
                context.setBlendMode(.sourceIn)
                context.fill(rect)
                context.endTransparencyLayer()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        if primary {
            (title as NSString).draw(at: CGPoint(x: left + imageSize.width + 5,
                                                y: (bounds.height - textSize.height) / 2), withAttributes: attrs)
        }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ToolShelf: NSView {
    static func size(for mode: CaptureMode) -> CGSize {
        CGSize(width: mode == .ocr || mode == .scroll ? 294 : 325, height: 44)
    }
    private weak var session: CaptureSession?
    private let material = NSVisualEffectView()
    private let shell = NSView()
    private var modeButtons: [ToolbarButton] = []
    private let saveButton = ToolbarButton(icon: "square.and.arrow.down", label: "保存 PNG", hint: "保存 PNG  ⌘S")
    private let cancelButton = ToolbarButton(icon: "xmark", label: "取消", hint: "取消  Esc")
    private let confirmButton = ToolbarButton(icon: "checkmark", label: "复制", hint: "复制并退出  ↩ / ⌘C", primary: true)

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: Self.size(for: session.mode)))
        wantsLayer = true
        layer?.masksToBounds = false
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.36
        layer?.shadowRadius = 11
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 13
        shell.layer?.masksToBounds = true
        shell.layer?.borderWidth = 1
        addSubview(shell)
        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        shell.addSubview(material)

        var x: CGFloat = 7
        for (index, mode) in CaptureMode.allCases.enumerated() {
            let button = ToolbarButton(icon: mode.symbol, label: mode.title, hint: mode.title)
            button.tag = index
            place(button, x: x, action: #selector(selectMode(_:)))
            x += 34
            modeButtons.append(button)
        }
        let separator = NSBox(frame: CGRect(x: x + 2, y: 14, width: 1, height: 16))
        separator.boxType = .custom
        separator.borderWidth = 0
        separator.fillColor = NSColor.separatorColor
        shell.addSubview(separator)
        x += 9
        place(saveButton, x: x, action: #selector(save))
        x += 31
        place(cancelButton, x: x, action: #selector(cancel))
        x += 31
        place(confirmButton, x: x, width: 70, action: #selector(confirm))
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurface()
    }

    func refresh() {
        guard let session else { return }
        for (mode, button) in zip(CaptureMode.allCases, modeButtons) {
            button.chosen = mode == session.mode
            button.setAccessibilityValue(button.chosen ? "已选中" : "")
        }
        let hasSave = session.mode != .ocr && session.mode != .scroll
        saveButton.isHidden = !hasSave
        saveButton.isEnabled = session.outputRect != nil
        saveButton.needsDisplay = true
        cancelButton.frame.origin.x = hasSave ? 217 : 186
        confirmButton.frame.origin.x = hasSave ? 248 : 217
        confirmButton.isEnabled = session.outputRect != nil
        confirmButton.title = session.mode == .ocr ? "识别" : session.mode == .scroll ? "开始" : "复制"
        confirmButton.toolTip = confirmButton.title + "  ↩"
        confirmButton.setAccessibilityLabel(confirmButton.title)
        confirmButton.needsDisplay = true
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 13, cornerHeight: 13, transform: nil)
        updateSurface()
    }

    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let color = dark ? NSColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1) :
                NSColor(srgbRed: 0.98, green: 0.985, blue: 1, alpha: 1)
            shell.layer?.backgroundColor = color.cgColor
            shell.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.23
        }
    }

    private func place(_ button: ToolbarButton, x: CGFloat, width: CGFloat = 31, action: Selector) {
        button.frame = CGRect(x: x, y: 7, width: width, height: 30)
        button.target = self
        button.action = action
        shell.addSubview(button)
    }

    @objc private func selectMode(_ sender: NSButton) { session?.activate(CaptureMode.allCases[sender.tag]) }
    @objc private func save() { session?.onCommit(true) }
    @objc private func cancel() { session?.onCancel() }
    @objc private func confirm() { session?.onCommit(false) }
    required init?(coder: NSCoder) { fatalError() }
}
