import AppKit

@MainActor
final class PinWindow: NSObject {
    let panel: NSPanel
    private let image: CGImage, baseSize: CGSize
    private var zoom: CGFloat = 1
    private let onCopy: (CGImage) -> Void, onSave: (CGImage) -> Void
    var onDismiss: () -> Void = {}

    init(image: CGImage, onCopy: @escaping (CGImage) -> Void, onSave: @escaping (CGImage) -> Void) {
        self.image = image; self.onCopy = onCopy; self.onSave = onSave
        let f = min(1, 640 / CGFloat(image.width), 520 / CGFloat(image.height))
        baseSize = CGSize(width: max(80, CGFloat(image.width) * f), height: max(60, CGFloat(image.height) * f))
        panel = PinPanel(contentRect: CGRect(origin: .zero, size: baseSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false; panel.level = .floating; panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinContentView(image: image, size: baseSize)
        view.onClose = { [weak self] in self?.close() }
        view.onCopy = { [weak self] in guard let self else { return }; self.onCopy(self.image) }
        view.onSave = { [weak self] in guard let self else { return }; self.onSave(self.image) }
        view.onZoom = { [weak self] d in self?.applyZoom(d) }
        panel.contentView = view
        (panel as? PinPanel)?.onEscape = { [weak self] in self?.close() }
        panel.center()
    }

    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil); onDismiss() }

    private func applyZoom(_ delta: CGFloat) {
        let next = min(2.5, max(0.35, zoom + delta * 0.04)); guard abs(next - zoom) > 0.005 else { return }
        zoom = next; let cur = panel.frame
        let sz = CGSize(width: (baseSize.width * zoom).rounded(), height: (baseSize.height * zoom).rounded())
        panel.setFrame(CGRect(origin: CGPoint(x: cur.midX - sz.width / 2, y: cur.midY - sz.height / 2), size: sz), display: true)
    }
}

private final class PinPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { onEscape(); return }; super.keyDown(with: e) }
}

private final class PinContentView: HoverView {
    var onClose: () -> Void = {}, onCopy: () -> Void = {}, onSave: () -> Void = {}, onZoom: (CGFloat) -> Void = { _ in }
    private let image: CGImage, controls = NSView()

    init(image: CGImage, size: CGSize) {
        self.image = image; super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true; layer?.cornerRadius = 10; layer?.masksToBounds = true
        layer?.borderWidth = 1; layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        controls.frame = CGRect(x: size.width - 66, y: 8, width: 58, height: 26); controls.autoresizingMask = [.minXMargin, .maxYMargin]
        controls.alphaValue = 0; controls.wantsLayer = true; controls.layer?.cornerRadius = 13
        controls.layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.82).cgColor
        addSubview(controls)
        for (sym, tip, x, act) in [("doc.on.doc", t("复制图片", "Copy image"), 5, #selector(triggerCopy)), ("xmark", t("关闭钉图 (Esc)", "Close pin (Esc)"), 31, #selector(triggerClose))] as [(String, String, CGFloat, Selector)] {
            let b = NSButton(image: symbol(sym, tip, size: 11, weight: .semibold) ?? NSImage(), target: self, action: act)
            b.isBordered = false; b.contentTintColor = .white; b.toolTip = tip; b.frame = CGRect(x: x, y: 2, width: 22, height: 22); controls.addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .high; drawTopDown(image, in: ctx, rect: bounds)
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); controls.animator().alphaValue = 1; NSCursor.openHand.set() }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); controls.animator().alphaValue = 0; NSCursor.arrow.set() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        if controls.alphaValue > 0.1 && controls.frame.contains(convert(e.locationInWindow, from: nil)) { super.mouseDown(with: e); return }
        if e.clickCount == 2 { onClose(); return }
        NSCursor.closedHand.push(); window?.performDrag(with: e); NSCursor.pop()
    }
    override func scrollWheel(with e: NSEvent) { if abs(e.scrollingDeltaY) > 0.1 { onZoom(e.scrollingDeltaY > 0 ? 1 : -1) } }
    override func menu(for e: NSEvent) -> NSMenu? {
        let m = NSMenu()
        for (t, a) in [(t("复制图片", "Copy Image"), #selector(triggerCopy)), (t("保存 PNG…", "Save PNG…"), #selector(triggerSave)), ("-", nil), (t("关闭钉图", "Close Pin"), #selector(triggerClose))] as [(String, Selector?)] {
            if let a { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; m.addItem(i) } else { m.addItem(.separator()) }
        }
        return m
    }
    @objc private func triggerCopy() { onCopy() }
    @objc private func triggerSave() { onSave() }
    @objc private func triggerClose() { onClose() }
}

@MainActor
final class ToastHUD {
    private let panel: NSPanel
    private var dismissTask: Task<Void, Never>?

    init(message: String) {
        let w = ceil((message as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width) + 46
        let vis = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        panel = makeFloatingPanel(rect: CGRect(x: vis.midX - w / 2, y: vis.minY + 64, width: w, height: 36), level: .statusBar, ignoresMouse: true)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = ToastPillView(message: message, size: CGSize(width: w, height: 36))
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
    override var isFlipped: Bool { true }
    init(message: String, size: CGSize) { self.message = message; super.init(frame: CGRect(origin: .zero, size: size)) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let s = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.90).setFill(); s.fill()
        NSColor.white.withAlphaComponent(0.16).setStroke(); s.lineWidth = 1; s.stroke()
        if let ck = symbol("checkmark.circle.fill", "", size: 14, weight: .semibold) {
            drawTinted(ck, in: CGRect(x: 13, y: (bounds.height - ck.size.height) / 2, width: ck.size.width, height: ck.size.height),
                       color: NSColor(srgbRed: 0.24, green: 0.84, blue: 0.52, alpha: 1))
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.96)]
        let sz = (message as NSString).size(withAttributes: attrs)
        (message as NSString).draw(at: CGPoint(x: 33, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}
