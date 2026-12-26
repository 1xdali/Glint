import AppKit

enum GlintIcon: CaseIterable {
    case monitor
    static let selected = GlintIcon.monitor
    var name: String { "Glint 视窗" }

    private static let cachedStudio: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"), let img = NSImage(contentsOf: url) { return img }
        return NSImage(contentsOfFile: FileManager.default.currentDirectoryPath + "/Resources/AppIcon.png")
    }()

    func image(size: CGFloat) -> NSImage {
        NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            if let studio = Self.cachedStudio {
                NSGraphicsContext.current?.imageInterpolation = .high
                studio.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
                return true
            }
            NSColor(srgbRed: 0.145, green: 0.388, blue: 0.922, alpha: 1).setFill()
            rounded(frame.insetBy(dx: frame.width * 0.09, dy: frame.height * 0.09), frame.width * 0.2).fill()
            self.template(size: size * 0.56, color: .white).draw(in: frame.insetBy(dx: frame.width * 0.22, dy: frame.height * 0.22))
            return true
        }
    }

    /// Crisp G-monitor template glyph for the macOS menu bar.
    func template(size: CGFloat, color: NSColor) -> NSImage {
        let img = NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.scaleBy(x: frame.width / 100, y: frame.height / 100)
            let l: CGFloat = 14.5, r: CGFloat = 85.5, b: CGFloat = 29, t: CGFloat = 84.5, rad: CGFloat = 14.5
            let g = NSBezierPath()
            g.move(to: CGPoint(x: r, y: t - rad - 2.5))
            g.appendArc(withCenter: CGPoint(x: r - rad, y: t - rad), radius: rad, startAngle: 0, endAngle: 90)
            g.appendArc(withCenter: CGPoint(x: l + rad, y: t - rad), radius: rad, startAngle: 90, endAngle: 180)
            g.appendArc(withCenter: CGPoint(x: l + rad, y: b + rad), radius: rad, startAngle: 180, endAngle: 270)
            g.appendArc(withCenter: CGPoint(x: r - rad, y: b + rad), radius: rad, startAngle: 270, endAngle: 360)
            g.line(to: CGPoint(x: r, y: 54.5)); g.line(to: CGPoint(x: 50.5, y: 54.5))
            let stand = NSBezierPath()
            stand.move(to: CGPoint(x: 36.5, y: 12.5)); stand.line(to: CGPoint(x: 63.5, y: 12.5))
            color.setStroke()
            for p in [g, stand] { p.lineWidth = 10.6; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke() }
            ctx.restoreGState()
            return true
        }
        img.isTemplate = true
        return img
    }
}
