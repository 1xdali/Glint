import AppKit

var glintBlue: NSColor { GlintTheme.currentAccent.primary }
var frameBlue: NSColor { GlintTheme.currentAccent.bright }
let glintRed = NSColor(srgbRed: 0.910, green: 0.220, blue: 0.320, alpha: 1)       // #E83852
let glintGreen = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.20, green: 0.82, blue: 0.54, alpha: 1)
        : NSColor(srgbRed: 0.06, green: 0.58, blue: 0.35, alpha: 1)
}

enum GlintTheme {
    static var currentAccent: GlintAccent {
        UserDefaults.standard.string(forKey: "accent-color").flatMap(GlintAccent.init(rawValue:)) ?? .blue
    }
    static let windowCanvas = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.095, green: 0.102, blue: 0.122, alpha: 1)
            : NSColor(srgbRed: 0.955, green: 0.960, blue: 0.972, alpha: 1)
    }

    static let cardFill = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.135, green: 0.145, blue: 0.172, alpha: 1)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    }

    static let cardBorder = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.09)
            : NSColor.black.withAlphaComponent(0.075)
    }

    static let hairline = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.07)
            : NSColor.black.withAlphaComponent(0.065)
    }

    static let controlFill = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.08)
            : NSColor.black.withAlphaComponent(0.05)
    }

    static let controlHover = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.14)
            : NSColor.black.withAlphaComponent(0.09)
    }

    static let controlBorder = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.13)
            : NSColor.black.withAlphaComponent(0.10)
    }

    static let hudSurface = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 0.94)
            : NSColor(srgbRed: 0.99, green: 0.992, blue: 1.0, alpha: 0.96)
    }

    static let hudBorder = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.14)
            : NSColor.black.withAlphaComponent(0.10)
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
}

func glintGlyph(size: CGFloat, color: NSColor) -> NSImage {
    GlintIcon.selected.template(size: size, color: color)
}

func symbol(_ name: String, _ label: String, size: CGFloat = 15,
            weight: NSFont.Weight = .medium) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: label)?
        .withSymbolConfiguration(.init(pointSize: size, weight: weight))
}

func drawTinted(_ image: NSImage, in rect: CGRect, color: NSColor) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    context.clip(to: rect)
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    color.setFill()
    context.setBlendMode(.sourceIn)
    context.fill(rect)
    context.endTransparencyLayer()
    context.restoreGState()
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class CanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        GlintTheme.windowCanvas.setFill()
        bounds.fill()
    }
}

final class CardView: NSView {
    var radius: CGFloat = 11
    override var isFlipped: Bool { true }

    init(frame: CGRect, radius: CGFloat = 11) {
        self.radius = radius
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), radius)
        GlintTheme.cardFill.setFill()
        shape.fill()
        GlintTheme.cardBorder.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

final class HairlineView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        GlintTheme.hairline.setFill()
        bounds.fill()
    }
}

final class IconBadge: NSView {
    private let iconName: String
    private let tint: NSColor
    override var isFlipped: Bool { true }

    init(symbol: String, tint: NSColor, frame: CGRect = CGRect(x: 0, y: 0, width: 24, height: 24)) {
        self.iconName = symbol
        self.tint = tint
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        tint.withAlphaComponent(dark ? 0.20 : 0.12).setFill()
        rounded(bounds, 6).fill()
        if let image = symbol(iconName, "", size: 12, weight: .semibold) {
            let rect = CGRect(x: (bounds.width - image.size.width) / 2,
                              y: (bounds.height - image.size.height) / 2,
                              width: image.size.width, height: image.size.height)
            let foreground = dark ? tint.blended(withFraction: 0.28, of: .white) ?? tint : tint
            drawTinted(image, in: rect, color: foreground)
        }
    }
}

final class ActionPillButton: NSButton {
    enum Style { case primary, secondary, destructive, ghost }
    var style: Style { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 8 { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 13 { didSet { needsDisplay = true } }
    var symbolName: String? { didSet { needsDisplay = true } }
    var activeHighlight = false { didSet { needsDisplay = true } }
    private var hover = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(title: String, symbol: String? = nil, style: Style = .secondary,
         target: AnyObject? = nil, action: Selector? = nil) {
        self.style = style
        self.symbolName = symbol
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        setAccessibilityLabel(title)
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
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius)
        let fill: NSColor
        let border: NSColor?
        let foreground: NSColor

        switch style {
        case .primary:
            if !isEnabled {
                fill = GlintTheme.controlFill
                border = GlintTheme.controlBorder
                foreground = .tertiaryLabelColor
            } else {
                let base = dark ? (glintBlue.blended(withFraction: 0.14, of: .white) ?? glintBlue) : glintBlue
                fill = hover ? (base.blended(withFraction: 0.12, of: .black) ?? base) : base
                border = NSColor.white.withAlphaComponent(dark ? 0.18 : 0.12)
                foreground = .white
            }
        case .destructive:
            if !isEnabled {
                fill = GlintTheme.controlFill
                border = nil
                foreground = .tertiaryLabelColor
            } else {
                fill = hover ? (glintRed.blended(withFraction: 0.12, of: .black) ?? glintRed) : glintRed
                border = NSColor.white.withAlphaComponent(0.14)
                foreground = .white
            }
        case .secondary:
            if activeHighlight {
                let tint = dark ? frameBlue : glintBlue
                fill = tint.withAlphaComponent(dark ? 0.22 : 0.12)
                border = tint.withAlphaComponent(0.55)
                foreground = tint
            } else {
                fill = hover && isEnabled ? GlintTheme.controlHover : GlintTheme.controlFill
                border = GlintTheme.controlBorder
                foreground = isEnabled ? .labelColor : .tertiaryLabelColor
            }
        case .ghost:
            fill = hover && isEnabled ? GlintTheme.controlFill : .clear
            border = nil
            foreground = isEnabled ? .secondaryLabelColor : .tertiaryLabelColor
        }

        fill.setFill()
        shape.fill()
        if let border {
            border.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }

        let font = NSFont.systemFont(ofSize: fontSize, weight: style == .primary || style == .destructive ? .semibold : .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: foreground]
        let textSize = (title as NSString).size(withAttributes: attrs)
        let icon = symbolName.flatMap { symbol($0, title, size: fontSize - 1, weight: .semibold) }
        let iconSize = icon?.size ?? .zero
        let gap: CGFloat = (icon != nil && !title.isEmpty) ? 5 : 0
        let total = iconSize.width + gap + textSize.width
        let startX = (bounds.width - total) / 2

        if let icon {
            let rect = CGRect(x: startX, y: (bounds.height - iconSize.height) / 2,
                              width: iconSize.width, height: iconSize.height)
            drawTinted(icon, in: rect, color: foreground)
        }
        if !title.isEmpty {
            (title as NSString).draw(at: CGPoint(x: startX + iconSize.width + gap,
                                                 y: (bounds.height - textSize.height) / 2),
                                     withAttributes: attrs)
        }
    }
}

final class KeycapRow: NSView {
    let tokens: [String]
    private let keyHeight: CGFloat
    private let font: NSFont
    override var isFlipped: Bool { true }

    init(shortcut: String, height: CGFloat = 26, fontSize: CGFloat = 13) {
        self.tokens = Self.tokenize(shortcut)
        self.keyHeight = height
        self.font = .systemFont(ofSize: fontSize, weight: .medium)
        let widths = tokens.map { Self.width(for: $0, font: .systemFont(ofSize: fontSize, weight: .medium), minWidth: height) }
        let total = widths.reduce(0, +) + CGFloat(max(0, tokens.count - 1)) * 4
        super.init(frame: CGRect(x: 0, y: 0, width: total, height: height))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("快捷键 \(shortcut)")
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func tokenize(_ value: String) -> [String] {
        var result: [String] = []
        var buffer = ""
        let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]
        for ch in value {
            if modifiers.contains(ch) {
                if !buffer.isEmpty { result.append(buffer); buffer = "" }
                result.append(String(ch))
            } else {
                buffer.append(ch)
            }
        }
        if !buffer.isEmpty { result.append(buffer) }
        return result.isEmpty ? [value] : result
    }

    private static func width(for token: String, font: NSFont, minWidth: CGFloat) -> CGFloat {
        let measured = (token as NSString).size(withAttributes: [.font: font]).width
        return max(minWidth, ceil(measured) + 12)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        var x: CGFloat = 0
        for token in tokens {
            let w = Self.width(for: token, font: font, minWidth: keyHeight)
            let rect = CGRect(x: x, y: 0, width: w, height: keyHeight)
            // Subtle 3D bottom keycap lip
            let lipRect = CGRect(x: x + 0.5, y: 1.5, width: w - 1, height: keyHeight - 1)
            (dark ? NSColor.black.withAlphaComponent(0.45) : NSColor.black.withAlphaComponent(0.10)).setFill()
            rounded(lipRect, 6).fill()

            let topRect = CGRect(x: x + 0.5, y: 0.5, width: w - 1, height: keyHeight - 2)
            let shape = rounded(topRect, 5.5)
            (dark ? NSColor(srgbRed: 0.21, green: 0.23, blue: 0.28, alpha: 1)
                  : NSColor(srgbRed: 0.965, green: 0.968, blue: 0.978, alpha: 1)).setFill()
            shape.fill()

            (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.12)).setStroke()
            shape.lineWidth = 0.85
            shape.stroke()

            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let size = (token as NSString).size(withAttributes: attrs)
            (token as NSString).draw(at: CGPoint(x: rect.minX + (w - size.width) / 2,
                                                 y: topRect.minY + (topRect.height - size.height) / 2),
                                     withAttributes: attrs)
            x += w + 4
        }
    }
}

final class ToolbarButton: NSButton {
    let iconName: String
    var chosen = false { didSet { needsDisplay = true } }
    var primary = false
    var accent: NSColor?
    private var hover = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(icon: String, label: String, hint: String, primary: Bool = false) {
        self.iconName = icon
        super.init(frame: .zero)
        self.primary = primary
        title = primary ? label : ""
        image = symbol(icon, label, size: primary ? 12 : 14.5, weight: primary ? .semibold : .medium)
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
        let dark = GlintTheme.isDark(effectiveAppearance)
        let selectedColor = dark ? frameBlue : glintBlue
        let background: NSColor
        if primary && !isEnabled {
            background = NSColor.labelColor.withAlphaComponent(0.06)
        } else if primary {
            let base = dark ? (glintBlue.blended(withFraction: 0.14, of: .white) ?? glintBlue) : glintBlue
            background = hover ? (base.blended(withFraction: 0.14, of: .black) ?? base) : base
        } else if chosen {
            background = selectedColor.withAlphaComponent(hover ? 0.24 : (dark ? 0.22 : 0.14))
        } else {
            background = NSColor.labelColor.withAlphaComponent(hover && isEnabled ? (dark ? 0.11 : 0.075) : 0)
        }
        background.setFill()
        rounded(bounds, 8).fill()

        let tint: NSColor = primary && isEnabled ? .white : chosen ? selectedColor :
            (isEnabled ? accent ?? .labelColor : .tertiaryLabelColor)
        let iconSide: CGFloat = primary ? 13 : 20
        let labelFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: tint]
        let textSize = (title as NSString).size(withAttributes: attrs)
        let total = iconSide + (primary ? textSize.width + 4 : 0)
        let left = (bounds.width - total) / 2
        let iconRect = CGRect(x: left, y: (bounds.height - iconSide) / 2, width: iconSide, height: iconSide)
        if !DuotoneIcons.draw(iconName, in: iconRect, primary: tint, secondaryAlpha: chosen ? 0.20 : 0.13),
           let image {
            let fallback = CGRect(x: left, y: (bounds.height - image.size.height) / 2,
                                  width: image.size.width, height: image.size.height)
            drawTinted(image, in: fallback, color: tint)
        }
        if primary {
            (title as NSString).draw(at: CGPoint(x: left + iconSide + 4,
                                                 y: (bounds.height - textSize.height) / 2), withAttributes: attrs)
        }
    }
}

final class ToolShelf: NSView {
    static func size(for mode: CaptureMode) -> CGSize {
        let hasSave = mode != .ocr && mode != .scroll && mode != .record
        let modesWidth = CGFloat(CaptureMode.allCases.count) * 34
        let rightWidth: CGFloat = hasSave ? (11 + 33 + 33 + 72 + 8) : (11 + 33 + 72 + 8)
        return CGSize(width: 8 + modesWidth + rightWidth, height: 46)
    }
    private weak var session: CaptureSession?
    private let material = NSVisualEffectView()
    private let shell = NSView()
    private var modeButtons: [ToolbarButton] = []
    private var actionsOriginX: CGFloat = 0
    private let saveButton = ToolbarButton(icon: "square.and.arrow.down", label: "保存 PNG", hint: "保存 PNG  ⌘S")
    private let cancelButton = ToolbarButton(icon: "xmark", label: "取消", hint: "取消  Esc")
    let confirmButton = ToolbarButton(icon: "checkmark", label: "复制", hint: "复制并退出  ↩ / ⌘C", primary: true)

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: Self.size(for: session.mode)))
        wantsLayer = true
        layer?.masksToBounds = false
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 16
        layer?.shadowOffset = CGSize(width: 0, height: -5)

        shell.frame = bounds
        shell.autoresizingMask = [.width, .height]
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 14
        shell.layer?.masksToBounds = true
        shell.layer?.borderWidth = 1
        addSubview(shell)

        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        shell.addSubview(material)

        var x: CGFloat = 8
        for (index, mode) in CaptureMode.allCases.enumerated() {
            let button = ToolbarButton(icon: mode.symbol, label: mode.title, hint: mode.title)
            button.tag = index
            place(button, x: x, action: #selector(selectMode(_:)))
            x += 34
            modeButtons.append(button)
        }
        let separator = HairlineView(frame: CGRect(x: x + 3, y: 13, width: 1, height: 20))
        shell.addSubview(separator)
        x += 11
        actionsOriginX = x
        place(saveButton, x: x, action: #selector(save))
        x += 33
        place(cancelButton, x: x, action: #selector(cancel))
        x += 33
        place(confirmButton, x: x, width: 72, action: #selector(confirm))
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
        let hasSave = session.mode != .ocr && session.mode != .scroll && session.mode != .record
        saveButton.isHidden = !hasSave
        saveButton.isEnabled = session.outputRect != nil
        saveButton.needsDisplay = true
        cancelButton.frame.origin.x = hasSave ? actionsOriginX + 33 : actionsOriginX
        confirmButton.frame.origin.x = cancelButton.frame.origin.x + 33
        confirmButton.isEnabled = session.outputRect != nil
        switch session.mode {
        case .ocr: confirmButton.title = "识别"
        case .scroll: confirmButton.title = "开始"
        case .record: confirmButton.title = "录制"
        default: confirmButton.title = "复制"
        }
        confirmButton.toolTip = confirmButton.title + "  ↩"
        confirmButton.setAccessibilityLabel(confirmButton.title)
        confirmButton.needsDisplay = true
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 14, cornerHeight: 14, transform: nil)
        updateSurface()
    }

    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            shell.layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            shell.layer?.borderColor = GlintTheme.hudBorder.cgColor
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.30
        }
    }

    private func place(_ button: ToolbarButton, x: CGFloat, width: CGFloat = 31, action: Selector) {
        button.frame = CGRect(x: x, y: 7, width: width, height: 32)
        button.target = self
        button.action = action
        shell.addSubview(button)
    }

    @objc private func selectMode(_ sender: NSButton) { session?.activate(CaptureMode.allCases[sender.tag]) }
    @objc private func save() { session?.onCommit(true) }
    @objc private func cancel() { session?.onCancel() }
    @objc private func confirm() {
        if session?.mode == .record {
            session?.onRecord(confirmButton)
        } else {
            session?.onCommit(false)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}
