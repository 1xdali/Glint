import AppKit

@MainActor
final class PinWindow: NSObject {
    let panel: NSPanel
    private let image: CGImage, baseSize: CGSize
    private var zoom: CGFloat = 1
    private var opacity: CGFloat = 1
    private let onCopy: (CGImage) -> Void, onSave: (CGImage) -> Void, onOCR: (CGImage) -> Void
    private weak var contentViewRef: PinContentView?
    var onDismiss: () -> Void = {}

    init(image: CGImage, onCopy: @escaping (CGImage) -> Void, onSave: @escaping (CGImage) -> Void, onOCR: @escaping (CGImage) -> Void = { _ in }) {
        self.image = image; self.onCopy = onCopy; self.onSave = onSave; self.onOCR = onOCR
        let f = min(1, 640 / CGFloat(image.width), 520 / CGFloat(image.height))
        baseSize = CGSize(width: max(80, CGFloat(image.width) * f), height: max(60, CGFloat(image.height) * f))
        panel = PinPanel(contentRect: CGRect(origin: .zero, size: baseSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false; panel.level = .floating; panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinContentView(image: image, size: baseSize)
        contentViewRef = view
        view.onClose = { [weak self] in self?.close() }
        view.onCopy = { [weak self] in guard let self else { return }; self.onCopy(self.image) }
        view.onSave = { [weak self] in guard let self else { return }; self.onSave(self.image) }
        view.onOCR = { [weak self] in guard let self else { return }; self.onOCR(self.image) }
        view.onZoom = { [weak self] d in self?.applyZoom(d) }
        view.onOpacity = { [weak self] d in self?.applyOpacityDelta(d) }
        view.onSetOpacity = { [weak self] v in self?.setOpacity(v) }
        view.onReset = { [weak self] in self?.resetTransform() }
        panel.contentView = view
        if let p = panel as? PinPanel {
            p.onEscape = { [weak self] in self?.close() }
            p.onCopy = { [weak self] in guard let self else { return }; self.onCopy(self.image) }
            p.onSave = { [weak self] in guard let self else { return }; self.onSave(self.image) }
            p.onZoom = { [weak self] d in self?.applyZoom(d) }
            p.onOpacity = { [weak self] d in self?.applyOpacityDelta(d) }
            p.onReset = { [weak self] in self?.resetTransform() }
        }
        panel.center()
    }

    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil); onDismiss() }

    private func applyZoom(_ delta: CGFloat) {
        let next = min(3.0, max(0.30, zoom + delta * 0.05)); guard abs(next - zoom) > 0.005 else { return }
        zoom = next; let cur = panel.frame
        let sz = CGSize(width: (baseSize.width * zoom).rounded(), height: (baseSize.height * zoom).rounded())
        panel.setFrame(CGRect(origin: CGPoint(x: cur.midX - sz.width / 2, y: cur.midY - sz.height / 2), size: sz), display: true)
        contentViewRef?.showBadge("\(Int((zoom * 100).rounded()))%")
    }

    private func applyOpacityDelta(_ delta: CGFloat) {
        setOpacity(opacity + delta * 0.06)
    }

    private func setOpacity(_ value: CGFloat) {
        let next = min(1.0, max(0.25, value)); guard abs(next - opacity) > 0.005 else { return }
        opacity = next
        panel.alphaValue = opacity
        contentViewRef?.showBadge(t("透明度 \(Int((opacity * 100).rounded()))%", "Opacity \(Int((opacity * 100).rounded()))%"))
    }

    private func resetTransform() {
        let cur = panel.frame
        zoom = 1; opacity = 1
        panel.alphaValue = 1
        panel.setFrame(CGRect(origin: CGPoint(x: cur.midX - baseSize.width / 2, y: cur.midY - baseSize.height / 2), size: baseSize), display: true)
        contentViewRef?.showBadge("100%")
    }
}

private final class PinPanel: NSPanel {
    var onEscape: () -> Void = {}, onCopy: () -> Void = {}, onSave: () -> Void = {}, onReset: () -> Void = {}
    var onZoom: (CGFloat) -> Void = { _ in }, onOpacity: (CGFloat) -> Void = { _ in }
    override var canBecomeKey: Bool { true }
    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53 { onEscape(); return }
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if f.contains(.command) {
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "c": onCopy(); return
            case "s": onSave(); return
            case "0": onReset(); return
            case "=", "+": onZoom(2); return
            case "-": onZoom(-2); return
            case "[": onOpacity(-1.67); return
            case "]": onOpacity(1.67); return
            default: break
            }
        }
        super.keyDown(with: e)
    }
}

private final class PinContentView: HoverView {
    var onClose: () -> Void = {}, onCopy: () -> Void = {}, onSave: () -> Void = {}, onOCR: () -> Void = {}, onReset: () -> Void = {}
    var onZoom: (CGFloat) -> Void = { _ in }, onOpacity: (CGFloat) -> Void = { _ in }, onSetOpacity: (CGFloat) -> Void = { _ in }
    private let image: CGImage, controls = NSView()
    private let badge = NSTextField(labelWithString: "")
    private var badgeTask: Task<Void, Never>?

    init(image: CGImage, size: CGSize) {
        self.image = image; super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true; layer?.cornerRadius = 10; layer?.masksToBounds = true
        layer?.borderWidth = 1; layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        controls.frame = CGRect(x: size.width - 92, y: 8, width: 84, height: 26); controls.autoresizingMask = [.minXMargin, .maxYMargin]
        controls.alphaValue = 0; controls.wantsLayer = true; controls.layer?.cornerRadius = 13
        controls.layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.84).cgColor
        addSubview(controls)
        for (sym, tip, x, act) in [
            ("text.viewfinder", t("识别文字 (OCR)", "Recognize text (OCR)"), 5, #selector(triggerOCR)),
            ("doc.on.doc", t("复制图片 (⌘C)", "Copy image (⌘C)"), 31, #selector(triggerCopy)),
            ("xmark", t("关闭钉图 (Esc)", "Close pin (Esc)"), 57, #selector(triggerClose))
        ] as [(String, String, CGFloat, Selector)] {
            let b = NSButton(image: symbol(sym, tip, size: 11, weight: .semibold) ?? NSImage(), target: self, action: act)
            b.isBordered = false; b.contentTintColor = .white; b.toolTip = tip; b.frame = CGRect(x: x, y: 2, width: 22, height: 22); controls.addSubview(b)
        }

        badge.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 11
        badge.layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.84).cgColor
        badge.alphaValue = 0
        addSubview(badge)
    }
    required init?(coder: NSCoder) { fatalError() }

    func showBadge(_ text: String) {
        badge.stringValue = text
        let w = min(max(44, bounds.width - 12), ceil((text as NSString).size(withAttributes: [.font: badge.font!]).width) + 20)
        badge.frame = CGRect(x: (bounds.width - w) / 2, y: bounds.height - 32, width: w, height: 22)
        badge.alphaValue = 1
        badgeTask?.cancel()
        badgeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; self.badge.animator().alphaValue = 0 }, completionHandler: nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .high; drawTopDown(image, in: ctx, rect: bounds)
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); controls.animator().alphaValue = 1; NSCursor.openHand.set() }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); controls.animator().alphaValue = 0; NSCursor.arrow.set() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        window?.makeKey()
        if controls.alphaValue > 0.1 && controls.frame.contains(convert(e.locationInWindow, from: nil)) { super.mouseDown(with: e); return }
        if e.clickCount == 2 { onClose(); return }
        NSCursor.closedHand.push(); window?.performDrag(with: e); NSCursor.pop()
    }
    override func scrollWheel(with e: NSEvent) {
        guard abs(e.scrollingDeltaY) > 0.1 else { return }
        let dir: CGFloat = e.scrollingDeltaY > 0 ? 1 : -1
        if e.modifierFlags.contains(.option) { onOpacity(dir) }
        else { onZoom(dir) }
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        let m = NSMenu()
        for (title, act) in [
            (t("复制图片", "Copy Image"), #selector(triggerCopy)),
            (t("保存 PNG…", "Save PNG…"), #selector(triggerSave)),
            (t("识别文字 (OCR)", "Recognize Text (OCR)"), #selector(triggerOCR)),
            ("-", nil),
            (t("复位大小与透明度 (⌘0)", "Reset Size & Opacity (⌘0)"), #selector(triggerReset)),
            (t("透明度 100%", "Opacity 100%"), #selector(opacity100)),
            (t("透明度 75%", "Opacity 75%"), #selector(opacity75)),
            (t("透明度 50%", "Opacity 50%"), #selector(opacity50)),
            ("-", nil),
            (t("关闭钉图", "Close Pin"), #selector(triggerClose))
        ] as [(String, Selector?)] {
            if let act { let i = NSMenuItem(title: title, action: act, keyEquivalent: ""); i.target = self; m.addItem(i) }
            else { m.addItem(.separator()) }
        }
        return m
    }
    @objc private func triggerCopy() { onCopy() }
    @objc private func triggerSave() { onSave() }
    @objc private func triggerOCR() { onOCR() }
    @objc private func triggerReset() { onReset() }
    @objc private func opacity100() { onSetOpacity(1.0) }
    @objc private func opacity75() { onSetOpacity(0.75) }
    @objc private func opacity50() { onSetOpacity(0.50) }
    @objc private func triggerClose() { onClose() }
}

@MainActor
final class ToastHUD {
    private let panel: NSPanel
    private var dismissTask: Task<Void, Never>?

    init(message: String, isError: Bool = false) {
        let w = ceil((message as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width) + 46
        let vis = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        panel = makeFloatingPanel(rect: CGRect(x: vis.midX - w / 2, y: vis.minY + 64, width: w, height: 36), level: .statusBar, ignoresMouse: true)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = ToastPillView(message: message, isError: isError, size: CGSize(width: w, height: 36))
    }

    func show() {
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; panel.animator().alphaValue = 1 }
        dismissTask = Task { [weak self] in try? await Task.sleep(for: .milliseconds(1150)); if !Task.isCancelled { self?.dismiss() } }
    }
    func dismiss() {
        dismissTask?.cancel(); dismissTask = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.22; panel.animator().alphaValue = 0 },
                                             completionHandler: { [panel] in Task { @MainActor in panel.orderOut(nil) } })
    }
}

private final class ToastPillView: NSView {
    let message: String
    let isError: Bool
    override var isFlipped: Bool { true }
    init(message: String, isError: Bool, size: CGSize) {
        self.message = message; self.isError = isError
        super.init(frame: CGRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.90).setFill(); s.fill()
        NSColor.white.withAlphaComponent(0.16).setStroke(); s.lineWidth = 1; s.stroke()
        let iconName = isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
        let iconColor = isError ? NSColor(srgbRed: 0.96, green: 0.38, blue: 0.40, alpha: 1)
                                : NSColor(srgbRed: 0.24, green: 0.84, blue: 0.52, alpha: 1)
        if let ck = symbol(iconName, "", size: 14, weight: .semibold) {
            drawTinted(ck, in: CGRect(x: 13, y: (bounds.height - ck.size.height) / 2, width: ck.size.width, height: ck.size.height),
                       color: iconColor)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.96)]
        let sz = (message as NSString).size(withAttributes: attrs)
        (message as NSString).draw(at: CGPoint(x: 33, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}
