import AppKit

var glintBlue: NSColor { GlintTheme.currentAccent.primary }
var frameBlue: NSColor { GlintTheme.currentAccent.bright }
let glintRed = NSColor(srgbRed: 0.910, green: 0.220, blue: 0.320, alpha: 1)
let glintGreen = dynamicColor(light: NSColor(srgbRed: 0.06, green: 0.58, blue: 0.35, alpha: 1),
                              dark: NSColor(srgbRed: 0.20, green: 0.82, blue: 0.54, alpha: 1))

func dynamicColor(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.72
    }
}

enum GlintTheme {
    static var currentAccent: GlintAccent {
        UserDefaults.standard.string(forKey: "accent-color").flatMap(GlintAccent.init(rawValue:)) ?? .blue
    }
    static var currentLanguage: GlintLanguage {
        UserDefaults.standard.string(forKey: "app-language").flatMap(GlintLanguage.init(rawValue:)) ?? .zh
    }
    // Linear / Raycast Craft Minimalist true-neutral palette (zero muddy blue cast)
    static let windowCanvas = dynamicColor(light: NSColor(srgbRed: 0.973, green: 0.975, blue: 0.980, alpha: 1),
                                           dark: NSColor(srgbRed: 0.055, green: 0.058, blue: 0.068, alpha: 1))
    static let cardFill = dynamicColor(light: .white, dark: NSColor(srgbRed: 0.090, green: 0.094, blue: 0.108, alpha: 1))
    static let cardBorder = dynamicColor(light: NSColor.black.withAlphaComponent(0.08), dark: NSColor.white.withAlphaComponent(0.085))
    static let hairline = dynamicColor(light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.07))
    static let controlFill = dynamicColor(light: NSColor.black.withAlphaComponent(0.045), dark: NSColor.white.withAlphaComponent(0.07))
    static let controlHover = dynamicColor(light: NSColor.black.withAlphaComponent(0.085), dark: NSColor.white.withAlphaComponent(0.12))
    static let controlBorder = dynamicColor(light: NSColor.black.withAlphaComponent(0.10), dark: NSColor.white.withAlphaComponent(0.12))
    static let hudSurface = dynamicColor(light: NSColor(srgbRed: 0.995, green: 0.996, blue: 0.998, alpha: 0.97),
                                         dark: NSColor(srgbRed: 0.086, green: 0.090, blue: 0.104, alpha: 0.95))
    static let hudBorder = dynamicColor(light: NSColor.black.withAlphaComponent(0.10), dark: NSColor.white.withAlphaComponent(0.13))
    static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
func glintGlyph(size: CGFloat, color: NSColor) -> NSImage { GlintIcon.selected.template(size: size, color: color) }
func symbol(_ name: String, _ label: String = "", size: CGFloat = 15, weight: NSFont.Weight = .medium) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: size, weight: weight))
}

func drawTinted(_ image: NSImage, in rect: CGRect, color: NSColor) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.clip(to: rect)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    color.setFill(); ctx.setBlendMode(.sourceIn); ctx.fill(rect)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

@MainActor
func makeLabel(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
               color: NSColor = .labelColor, align: NSTextAlignment = .left,
               mono: Bool = false, frame: CGRect = .zero) -> NSTextField {
    let f = NSTextField(labelWithString: text)
    f.font = mono ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    f.textColor = color
    f.alignment = align
    f.frame = frame
    return f
}

@MainActor
func makeFloatingPanel(rect: CGRect, level: NSWindow.Level = .floating, ignoresMouse: Bool = false,
                       shadow: Bool = true, movable: Bool = false) -> NSPanel {
    let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = level
    p.hidesOnDeactivate = false
    p.ignoresMouseEvents = ignoresMouse
    p.hasShadow = shadow
    p.isMovableByWindowBackground = movable
    p.isOpaque = false
    p.backgroundColor = .clear
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    return p
}

/// Shared hover-tracking base classes eliminating tracking-area boilerplate across all custom controls.
class HoverButton: NSButton {
    private(set) var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    func setHover(_ active: Bool) {
        guard hover != active else { return }
        hover = active
        needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }
}

class HoverView: NSView {
    private(set) var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    func setHover(_ active: Bool) {
        guard hover != active else { return }
        hover = active
        needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }
final class CanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { GlintTheme.windowCanvas.setFill(); bounds.fill() }
}
final class HairlineView: NSView {
    override func draw(_ dirtyRect: NSRect) { GlintTheme.hairline.setFill(); bounds.fill() }
}

final class CardView: NSView {
    var radius: CGFloat
    override var isFlipped: Bool { true }
    init(frame: CGRect, radius: CGFloat = 11) { self.radius = radius; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), radius)
        GlintTheme.cardFill.setFill(); s.fill()
        GlintTheme.cardBorder.setStroke(); s.lineWidth = 1; s.stroke()
    }
}

/// Shared frosted-glass HUD shell used by ToolShelf, MarkupShelf, ScrollHud, RecordingBar.
class GlassShell: NSView {
    private let material: NSVisualEffectView?
    private let materialAlpha: CGFloat
    override var isFlipped: Bool { true }

    init(frame: CGRect, radius: CGFloat = 15, materialAlpha: CGFloat = 0.32, withinWindow: Bool = false) {
        self.materialAlpha = materialAlpha
        // Within full-screen 4K overlay windows, hudSurface is already 95–97% opaque;
        // skipping withinWindow NSVisualEffectView eliminates WindowServer 4K backdrop re-blur stalls on every hover.
        self.material = withinWindow ? nil : NSVisualEffectView()
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        if let material {
            material.frame = bounds
            material.autoresizingMask = [.width, .height]
            material.material = .popover
            material.state = .active
            addSubview(material)
        }
        updateSurface()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateSurface() }
    func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            layer?.borderColor = GlintTheme.hudBorder.cgColor
            material?.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : materialAlpha
        }
    }
}

final class IconBadge: NSView {
    private let iconName: String
    private let tint: NSColor
    override var isFlipped: Bool { true }
    init(symbol: String, tint: NSColor, frame: CGRect = CGRect(x: 0, y: 0, width: 24, height: 24)) {
        iconName = symbol; self.tint = tint; super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        tint.withAlphaComponent(dark ? 0.20 : 0.12).setFill(); rounded(bounds, 6).fill()
        if let img = symbol(iconName, "", size: 12, weight: .semibold) {
            drawTinted(img, in: CGRect(x: (bounds.width - img.size.width) / 2, y: (bounds.height - img.size.height) / 2,
                                       width: img.size.width, height: img.size.height),
                       color: dark ? (tint.blended(withFraction: 0.28, of: .white) ?? tint) : tint)
        }
    }
}

final class ActionPillButton: HoverButton {
    enum Style { case primary, secondary, destructive, ghost }
    var style: Style { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 8 { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 13 { didSet { needsDisplay = true } }
    var symbolName: String? { didSet { needsDisplay = true } }
    var activeHighlight = false { didSet { needsDisplay = true } }

    init(title: String, symbol: String? = nil, style: Style = .secondary, target: AnyObject? = nil, action: Selector? = nil) {
        self.style = style; self.symbolName = symbol
        super.init(frame: .zero)
        self.title = title; self.target = target; self.action = action; isBordered = false; setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius)
        let (fill, border, fg): (NSColor, NSColor?, NSColor)
        switch style {
        case .primary:
            if !isEnabled { (fill, border, fg) = (GlintTheme.controlFill, GlintTheme.controlBorder, .tertiaryLabelColor) }
            else {
                let base = dark ? (glintBlue.blended(withFraction: 0.14, of: .white) ?? glintBlue) : glintBlue
                (fill, border, fg) = (hover ? (base.blended(withFraction: 0.12, of: .black) ?? base) : base,
                                      NSColor.white.withAlphaComponent(dark ? 0.18 : 0.12), .white)
            }
        case .destructive:
            if !isEnabled { (fill, border, fg) = (GlintTheme.controlFill, nil, .tertiaryLabelColor) }
            else {
                (fill, border, fg) = (hover ? (glintRed.blended(withFraction: 0.12, of: .black) ?? glintRed) : glintRed,
                                      NSColor.white.withAlphaComponent(0.14), .white)
            }
        case .secondary:
            if activeHighlight {
                let t = dark ? frameBlue : glintBlue
                (fill, border, fg) = (t.withAlphaComponent(dark ? 0.22 : 0.12), t.withAlphaComponent(0.55), t)
            } else {
                (fill, border, fg) = (hover && isEnabled ? GlintTheme.controlHover : GlintTheme.controlFill,
                                      GlintTheme.controlBorder, isEnabled ? .labelColor : .tertiaryLabelColor)
            }
        case .ghost:
            (fill, border, fg) = (hover && isEnabled ? GlintTheme.controlFill : .clear, nil,
                                  isEnabled ? .secondaryLabelColor : .tertiaryLabelColor)
        }
        fill.setFill(); shape.fill()
        if let border { border.setStroke(); shape.lineWidth = 1; shape.stroke() }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: style == .primary || style == .destructive ? .semibold : .medium),
            .foregroundColor: fg
        ]
        let ts = (title as NSString).size(withAttributes: attrs)
        let icon = symbolName.flatMap { symbol($0, title, size: fontSize - 1, weight: .semibold) }
        let iw = icon?.size.width ?? 0, gap: CGFloat = (icon != nil && !title.isEmpty) ? 5 : 0
        let sx = (bounds.width - (iw + gap + ts.width)) / 2
        if let icon {
            drawTinted(icon, in: CGRect(x: sx, y: (bounds.height - icon.size.height) / 2, width: iw, height: icon.size.height), color: fg)
        }
        if !title.isEmpty { (title as NSString).draw(at: CGPoint(x: sx + iw + gap, y: (bounds.height - ts.height) / 2), withAttributes: attrs) }
    }
}

final class KeycapRow: NSView {
    let tokens: [String]
    private let keyHeight: CGFloat
    private let font: NSFont
    override var isFlipped: Bool { true }

    init(shortcut: String, height: CGFloat = 26, fontSize: CGFloat = 13) {
        var toks: [String] = [], buf = ""
        for ch in shortcut {
            if "⌃⌥⇧⌘".contains(ch) { if !buf.isEmpty { toks.append(buf); buf = "" }; toks.append(String(ch)) }
            else { buf.append(ch) }
        }
        if !buf.isEmpty { toks.append(buf) }
        tokens = toks.isEmpty ? [shortcut] : toks
        let f = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        keyHeight = height
        font = f
        let total = tokens.reduce(0) { $0 + Self.w($1, f, height) } + CGFloat(max(0, tokens.count - 1)) * 4
        super.init(frame: CGRect(x: 0, y: 0, width: total, height: height))
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("快捷键 \(shortcut)")
    }
    required init?(coder: NSCoder) { fatalError() }
    private static func w(_ t: String, _ f: NSFont, _ minW: CGFloat) -> CGFloat {
        max(minW, ceil((t as NSString).size(withAttributes: [.font: f]).width) + 12)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        var x: CGFloat = 0
        for tok in tokens {
            let width = Self.w(tok, font, keyHeight)
            (dark ? NSColor.black.withAlphaComponent(0.45) : NSColor.black.withAlphaComponent(0.10)).setFill()
            rounded(CGRect(x: x + 0.5, y: 1.5, width: width - 1, height: keyHeight - 1), 6).fill()
            let top = CGRect(x: x + 0.5, y: 0.5, width: width - 1, height: keyHeight - 2), s = rounded(top, 5.5)
            (dark ? NSColor(srgbRed: 0.155, green: 0.162, blue: 0.185, alpha: 1) : NSColor(srgbRed: 0.975, green: 0.977, blue: 0.982, alpha: 1)).setFill()
            s.fill()
            (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.12)).setStroke()
            s.lineWidth = 0.85; s.stroke()
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let sz = (tok as NSString).size(withAttributes: attrs)
            (tok as NSString).draw(at: CGPoint(x: x + (width - sz.width) / 2, y: top.minY + (top.height - sz.height) / 2), withAttributes: attrs)
            x += width + 4
        }
    }
}

final class ToolbarButton: HoverButton {
    let iconName: String
    var chosen = false { didSet { if oldValue != chosen { needsDisplay = true } } }
    var primary: Bool
    var accent: NSColor?

    init(icon: String, label: String, hint: String, primary: Bool = false) {
        iconName = icon; self.primary = primary
        super.init(frame: .zero)
        title = primary ? label : ""
        image = symbol(icon, label, size: primary ? 12 : 14.5, weight: primary ? .semibold : .medium)
        isBordered = false; imagePosition = primary ? .imageLeading : .imageOnly
        toolTip = hint; setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), sel = dark ? frameBlue : glintBlue
        let bg: NSColor
        if primary && !isEnabled { bg = NSColor.labelColor.withAlphaComponent(0.06) }
        else if primary {
            let base = dark ? (glintBlue.blended(withFraction: 0.14, of: .white) ?? glintBlue) : glintBlue
            bg = hover ? (base.blended(withFraction: 0.14, of: .black) ?? base) : base
        } else if chosen { bg = sel.withAlphaComponent(hover ? 0.24 : (dark ? 0.22 : 0.14)) }
        else { bg = NSColor.labelColor.withAlphaComponent(hover && isEnabled ? (dark ? 0.11 : 0.075) : 0) }
        bg.setFill(); rounded(bounds, 8).fill()

        let tint: NSColor = primary && isEnabled ? .white : chosen ? sel : (isEnabled ? accent ?? .labelColor : .tertiaryLabelColor)
        let side: CGFloat = primary ? 13 : 20
        let attrs: [NSAttributedString.Key: Any]? = primary ? [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: tint] : nil
        let ts = attrs.map { (title as NSString).size(withAttributes: $0) } ?? .zero
        let left = (bounds.width - (side + (primary ? ts.width + 4 : 0))) / 2
        if !DuotoneIcons.draw(iconName, in: CGRect(x: left, y: (bounds.height - side) / 2, width: side, height: side),
                              primary: tint, secondaryAlpha: chosen ? 0.20 : 0.13), let image {
            drawTinted(image, in: CGRect(x: left, y: (bounds.height - image.size.height) / 2,
                                         width: image.size.width, height: image.size.height), color: tint)
        }
        if primary, let attrs { (title as NSString).draw(at: CGPoint(x: left + side + 4, y: (bounds.height - ts.height) / 2), withAttributes: attrs) }
    }
}

final class ToolShelf: NSView {
    static func showsActions(for session: CaptureSession) -> Bool {
        session.validSelection != nil && (session.mode == .ocr || session.mode == .scroll || session.mode == .record)
    }
    static func size(for session: CaptureSession) -> CGSize {
        let modesW = CGFloat(CaptureMode.allCases.count) * 34
        return CGSize(width: 8 + modesW + (showsActions(for: session) ? 124 : 6), height: 46)
    }
    private weak var session: CaptureSession?
    private let shell: GlassShell
    private let modes: [CaptureMode]
    private var modeButtons: [ToolbarButton] = []
    private let separator = HairlineView()
    private let cancelButton = ToolbarButton(icon: "xmark", label: t("取消", "Cancel"), hint: t("取消  Esc", "Cancel  Esc"))
    private var lastShadowBounds: CGRect = .zero
    let confirmButton = ToolbarButton(icon: "checkmark", label: t("开始", "Start"), hint: t("确认  ↩", "Confirm  ↩"), primary: true)

    init(session: CaptureSession) {
        self.session = session
        self.modes = session.orderedModes
        let size = Self.size(for: session)
        shell = GlassShell(frame: CGRect(origin: .zero, size: size), radius: 14, materialAlpha: 0.30, withinWindow: true)
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true; layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 16; layer?.shadowOffset = CGSize(width: 0, height: -5)
        shell.autoresizingMask = [.width, .height]; addSubview(shell)

        var x: CGFloat = 8
        for (i, mode) in modes.enumerated() {
            let b = ToolbarButton(icon: mode.symbol, label: mode.title, hint: "\(mode.title)  \(i + 1)"); b.tag = i
            place(b, x: x, action: #selector(selectMode(_:))); x += 34; modeButtons.append(b)
        }
        separator.frame = CGRect(x: x + 3, y: 13, width: 1, height: 20); shell.addSubview(separator)
        x += 11
        place(cancelButton, x: x, action: #selector(cancel))
        place(confirmButton, x: x + 33, width: 72, action: #selector(confirm))
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        guard let session else { return }
        for (m, b) in zip(modes, modeButtons) {
            b.chosen = m == session.mode; b.setAccessibilityValue(b.chosen ? "已选中" : "")
        }
        let show = Self.showsActions(for: session)
        separator.isHidden = !show
        cancelButton.isHidden = !show
        confirmButton.isHidden = !show
        if show {
            let nextEnabled = session.outputRect != nil
            let nextTitle = session.mode == .ocr ? t("识别", "OCR") : session.mode == .scroll ? t("开始", "Start") : t("录制", "Record")
            if confirmButton.isEnabled != nextEnabled || confirmButton.title != nextTitle {
                confirmButton.isEnabled = nextEnabled
                confirmButton.title = nextTitle
                confirmButton.toolTip = nextTitle + "  ↩"
                confirmButton.setAccessibilityLabel(nextTitle)
                confirmButton.needsDisplay = true
            }
        }
        if bounds != lastShadowBounds {
            lastShadowBounds = bounds
            layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 14, cornerHeight: 14, transform: nil)
        }
    }

    private func place(_ b: ToolbarButton, x: CGFloat, width: CGFloat = 31, action: Selector) {
        b.frame = CGRect(x: x, y: 7, width: width, height: 32); b.target = self; b.action = action; shell.addSubview(b)
    }
    @objc private func selectMode(_ s: NSButton) {
        guard modes.indices.contains(s.tag) else { return }
        session?.activate(modes[s.tag])
    }
    @objc private func cancel() { session?.onCancel() }
    @objc private func confirm() { session?.mode == .record ? session?.onRecord(confirmButton) : session?.onCommit(false) }
}
