import AppKit

/// Frameless, borderless floating pinned screenshot card (CleanShot X / Feishu style):
/// drag anywhere to move, scroll wheel to zoom (35%–250%), hover for crisp close/copy buttons,
/// double-click or Esc to dismiss, right-click for Copy / Save / Close.
@MainActor
final class PinWindow: NSObject {
    let panel: NSPanel
    private let image: CGImage
    private let baseSize: CGSize
    private var zoom: CGFloat = 1.0
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void

    var onDismiss: () -> Void = {}

    init(image: CGImage, onCopy: @escaping (CGImage) -> Void, onSave: @escaping (CGImage) -> Void) {
        self.image = image
        self.onCopy = onCopy
        self.onSave = onSave
        let factor = min(1, 640 / CGFloat(image.width), 520 / CGFloat(image.height))
        baseSize = CGSize(width: max(80, CGFloat(image.width) * factor),
                          height: max(60, CGFloat(image.height) * factor))
        panel = PinPanel(contentRect: CGRect(origin: .zero, size: baseSize),
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinContentView(image: image, size: baseSize)
        view.onClose = { [weak self] in self?.close() }
        view.onCopy = { [weak self] in guard let self else { return }; self.onCopy(self.image) }
        view.onSave = { [weak self] in guard let self else { return }; self.onSave(self.image) }
        view.onZoom = { [weak self] delta in self?.applyZoom(delta) }
        panel.contentView = view
        (panel as? PinPanel)?.onEscape = { [weak self] in self?.close() }
        panel.center()
    }

    func show() { panel.orderFrontRegardless() }
    func close() {
        panel.orderOut(nil)
        onDismiss()
    }

    private func applyZoom(_ delta: CGFloat) {
        let next = min(2.5, max(0.35, zoom + delta * 0.04))
        guard abs(next - zoom) > 0.005 else { return }
        zoom = next
        let current = panel.frame
        let newSize = CGSize(width: (baseSize.width * zoom).rounded(),
                             height: (baseSize.height * zoom).rounded())
        let origin = CGPoint(x: current.midX - newSize.width / 2,
                             y: current.midY - newSize.height / 2)
        panel.setFrame(CGRect(origin: origin, size: newSize), display: true)
    }
}

private final class PinPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape(); return }
        super.keyDown(with: event)
    }
}

private final class PinContentView: NSView {
    var onClose: () -> Void = {}
    var onCopy: () -> Void = {}
    var onSave: () -> Void = {}
    var onZoom: (CGFloat) -> Void = { _ in }

    private let image: CGImage
    private let controls = NSView()
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(image: CGImage, size: CGSize) {
        self.image = image
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor

        controls.frame = CGRect(x: size.width - 66, y: 8, width: 58, height: 26)
        controls.autoresizingMask = [.minXMargin, .maxYMargin]
        controls.alphaValue = 0
        controls.wantsLayer = true
        controls.layer?.cornerRadius = 13
        controls.layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.82).cgColor
        addSubview(controls)

        let copyBtn = makeChip(symbol: "doc.on.doc", hint: "复制图片", x: 5, action: #selector(triggerCopy))
        let closeBtn = makeChip(symbol: "xmark", hint: "关闭钉图 (Esc)", x: 31, action: #selector(triggerClose))
        controls.addSubview(copyBtn)
        controls.addSubview(closeBtn)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .high
        drawTopDown(image, in: ctx, rect: bounds)
    }

    private func makeChip(symbol name: String, hint: String, x: CGFloat, action: Selector) -> NSButton {
        let btn = NSButton(image: symbol(name, hint, size: 11, weight: .semibold) ?? NSImage(),
                           target: self, action: action)
        btn.isBordered = false
        btn.contentTintColor = .white
        btn.toolTip = hint
        btn.frame = CGRect(x: x, y: 2, width: 22, height: 22)
        return btn
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        controls.animator().alphaValue = 1
        NSCursor.openHand.set()
    }
    override func mouseExited(with event: NSEvent) {
        controls.animator().alphaValue = 0
        NSCursor.arrow.set()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if controls.alphaValue > 0.1 && controls.frame.contains(loc) {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 { onClose(); return }
        NSCursor.closedHand.push()
        window?.performDrag(with: event)
        NSCursor.pop()
    }

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > 0.1 { onZoom(event.scrollingDeltaY > 0 ? 1 : -1) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let copyItem = NSMenuItem(title: "复制图片", action: #selector(triggerCopy), keyEquivalent: "")
        copyItem.target = self
        let saveItem = NSMenuItem(title: "保存 PNG…", action: #selector(triggerSave), keyEquivalent: "")
        saveItem.target = self
        let closeItem = NSMenuItem(title: "关闭钉图", action: #selector(triggerClose), keyEquivalent: "")
        closeItem.target = self
        menu.addItem(copyItem)
        menu.addItem(saveItem)
        menu.addItem(.separator())
        menu.addItem(closeItem)
        return menu
    }

    @objc private func triggerCopy() { onCopy() }
    @objc private func triggerSave() { onSave() }
    @objc private func triggerClose() { onClose() }
}

/// Weightless non-blocking floating HUD toast confirming Copy / Save.
@MainActor
final class ToastHUD {
    private let panel: NSPanel
    private var dismissTask: Task<Void, Never>?

    init(message: String) {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let textW = ceil((message as NSString).size(withAttributes: [.font: font]).width)
        let size = CGSize(width: textW + 46, height: 36)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.minY + 64,
                           width: size.width, height: size.height)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = ToastPillView(message: message, size: size)
    }

    func show() {
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 1
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1150))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            Task { @MainActor in panel.orderOut(nil) }
        })
    }
}

private final class ToastPillView: NSView {
    let message: String
    override var isFlipped: Bool { true }

    init(message: String, size: CGSize) {
        self.message = message
        super.init(frame: CGRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.90).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.16).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        if let check = symbol("checkmark.circle.fill", "", size: 14, weight: .semibold) {
            let r = CGRect(x: 13, y: (bounds.height - check.size.height) / 2,
                           width: check.size.width, height: check.size.height)
            drawTinted(check, in: r, color: NSColor(srgbRed: 0.24, green: 0.84, blue: 0.52, alpha: 1))
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.96)
        ]
        let size = (message as NSString).size(withAttributes: attrs)
        (message as NSString).draw(at: CGPoint(x: 33, y: (bounds.height - size.height) / 2), withAttributes: attrs)
    }
}
