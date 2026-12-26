import AppKit

@MainActor
enum Preview {
    static func render(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let screen = CGRect(x: 0, y: 0, width: 1080, height: 650)
        let backdrop = sample(size: screen.size)
        let frame = ScreenFrame(rect: screen, image: backdrop)
        let win = WindowTarget(id: 1, rect: CGRect(x: 175, y: 84, width: 720, height: 470))
        let session = CaptureSession(screens: [frame], windows: [win], pointer: CGPoint(x: 520, y: 340))
        let overlay = OverlayView(session: session, screenIndex: 0, safeRect: screen.insetBy(dx: 0, dy: 18))
        let suite = "org.glint.synthetic-preview.\(UUID().uuidString)"
        let fixture = UserDefaults(suiteName: suite)!
        defer { fixture.removePersistentDomain(forName: suite) }
        let preferences = Preferences(fixture)
        let settings = SettingsController(preferences: preferences)
        let menu = MenuContent()
        let menuView = menu.view
        menu.apply(shortcut: "⇧⌘A", conflicted: false)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            session.activate(.region)
            session.selection = nil
            overlay.refresh()
            try save(overlay, appearance: appearance, to: directory.appendingPathComponent("entry-\(suffix).png"))
            session.selection = CGRect(x: 225, y: 177, width: 583, height: 326)
            overlay.refresh()
            try save(overlay, appearance: appearance, to: directory.appendingPathComponent("selection-\(suffix).png"))
            if appearance == .aqua {
                for mode in [CaptureMode.window, .display, .scroll, .ocr] {
                    session.activate(mode)
                    overlay.refresh()
                    try save(overlay, appearance: appearance, to: directory.appendingPathComponent("\(mode).png"))
                }
            }
            try save(settings.content, appearance: appearance,
                     to: directory.appendingPathComponent("settings-\(suffix).png"), background: true)
            try save(menuView, appearance: appearance,
                     to: directory.appendingPathComponent("menu-\(suffix).png"), background: true)
        }

        let result = OCRWindow(text: "秋日展览 · 展品资料\n\nNORTH STUDIO\nOctober 24 — December 02")
        try save(result.content, appearance: .aqua, to: directory.appendingPathComponent("ocr-result.png"), background: true)
    }

    static func icon(at url: URL) throws {
        let size: CGFloat = 1024
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { frame in
            let tile = frame.insetBy(dx: 92, dy: 92)
            let path = rounded(tile, 190)
            NSGradient(starting: NSColor(srgbRed: 0.21, green: 0.26, blue: 0.72, alpha: 1),
                       ending: NSColor(srgbRed: 0.27, green: 0.69, blue: 0.95, alpha: 1))?
                .draw(in: path, angle: 55)
            let edge = rounded(tile.insetBy(dx: 2, dy: 2), 188)
            NSColor.white.withAlphaComponent(0.25).setStroke()
            edge.lineWidth = 3
            edge.stroke()
            glintGlyph(size: 580, color: .white).draw(in: CGRect(x: 222, y: 222, width: 580, height: 580))
            return true
        }
        var frame = CGRect(x: 0, y: 0, width: size, height: size)
        guard let result = image.cgImage(forProposedRect: &frame, context: nil, hints: nil),
              let data = CaptureRenderer.png(result) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func save(_ view: NSView, appearance: NSAppearance.Name, to url: URL,
                             background: Bool = false) throws {
        let theme = NSAppearance(named: appearance)!
        view.appearance = theme
        let canvas: NSView
        if background {
            view.removeFromSuperview()
            let base = FlippedView(frame: view.bounds)
            base.appearance = theme
            base.wantsLayer = true
            theme.performAsCurrentDrawingAppearance { base.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
            base.addSubview(view)
            canvas = base
        } else {
            canvas = view
        }
        canvas.layoutSubtreeIfNeeded()
        guard let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else { throw CaptureError.output }
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func sample(size: CGSize) -> CGImage {
        let image = NSImage(size: size, flipped: true) { frame in
            let navy = NSColor(srgbRed: 0.10, green: 0.19, blue: 0.27, alpha: 1)
            let teal = NSColor(srgbRed: 0.32, green: 0.53, blue: 0.51, alpha: 1)
            NSGradient(starting: navy, ending: teal)?.draw(in: frame, angle: 28)
            let window = CGRect(x: 175, y: 84, width: 720, height: 470)
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
            rounded(window, 15).fill()
            let imageRect = CGRect(x: 235, y: 246, width: 206, height: 170)
            let palette = [NSColor(srgbRed: 0.31, green: 0.56, blue: 0.56, alpha: 1),
                           NSColor(srgbRed: 0.89, green: 0.60, blue: 0.43, alpha: 1),
                           NSColor(srgbRed: 0.37, green: 0.49, blue: 0.69, alpha: 1)]
            for (index, color) in palette.enumerated() {
                let rect = imageRect.offsetBy(dx: CGFloat(index) * 214, dy: 0)
                NSGraphicsContext.saveGraphicsState()
                rounded(rect, 9).addClip()
                color.setFill()
                rect.fill()
                for stripe in 0..<9 {
                    NSColor.white.withAlphaComponent(0.04 + CGFloat(stripe) * 0.025).setFill()
                    let x = rect.minX - 32 + CGFloat(stripe) * 25
                    let y = rect.minY + CGFloat((stripe * 41) % 90)
                    NSBezierPath(ovalIn: CGRect(x: x, y: y, width: 102, height: 140)).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            for (i, title) in ["Coastal Study", "Soft Terrain", "Blue Hours"].enumerated() {
                (title as NSString).draw(at: CGPoint(x: 235 + i * 214, y: 431), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: navy
                ])
            }
            ("NORTH STUDIO" as NSString).draw(at: CGPoint(x: 235, y: 137), withAttributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: teal
            ])
            ("秋日展览  /  Studies in Light" as NSString).draw(at: CGPoint(x: 235, y: 169), withAttributes: [
                .font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: navy
            ])
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
    }
}
