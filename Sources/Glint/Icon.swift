import AppKit

enum GlintIcon: CaseIterable {
    case monitor, prism, viewfinder

    static let selected = GlintIcon.monitor

    var name: String {
        switch self {
        case .monitor: return "Glint 视窗"
        case .prism: return "光学棱镜"
        case .viewfinder: return "取景框"
        }
    }

    func image(size: CGFloat) -> NSImage {
        if self == .monitor, let studio = Self.studioMasterImage() {
            return NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
                NSGraphicsContext.current?.imageInterpolation = .high
                studio.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
                return true
            }
        }
        return NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.scaleBy(x: frame.width / 1024, y: frame.height / 1024)

            let tile = CGRect(x: 91, y: 91, width: 842, height: 842)
            let plate = rounded(tile, 192)

            // Subtle outer drop shadow for preview clarity
            let colors: [NSColor]
            switch self {
            case .monitor:
                colors = [rgb(0x0A1328), rgb(0x132752), rgb(0x1D448A)]
            case .prism:
                colors = [rgb(0x0D1B2A), rgb(0x163854), rgb(0x1F5E78)]
            case .viewfinder:
                colors = [rgb(0x141326), rgb(0x272452), rgb(0x3C3B7E)]
            }

            // Base gradient plate
            NSGradient(colors: colors)?.draw(in: plate, angle: 62)

            // Atmospheric optical blooms clipped to plate
            context.saveGState()
            plate.addClip()
            NSGradient(starting: rgb(0x4DA3FF).withAlphaComponent(0.42),
                       ending: rgb(0x4DA3FF).withAlphaComponent(0))?
                .draw(in: plate, relativeCenterPosition: CGPoint(x: 0.42, y: 0.48))
            NSGradient(starting: rgb(0x6CE5FF).withAlphaComponent(0.24),
                       ending: rgb(0x6CE5FF).withAlphaComponent(0))?
                .draw(in: plate, relativeCenterPosition: CGPoint(x: -0.35, y: -0.45))

            // Subtle top glass sheen
            let sheen = NSBezierPath(ovalIn: CGRect(x: 110, y: 690, width: 804, height: 340))
            NSGradient(starting: NSColor.white.withAlphaComponent(0.14),
                       ending: NSColor.white.withAlphaComponent(0))?
                .draw(in: sheen, angle: -90)
            context.restoreGState()

            // Crisp macOS specular rim
            let edge = rounded(tile.insetBy(dx: 3, dy: 3), 189)
            NSGradient(starting: NSColor.white.withAlphaComponent(0.32),
                       ending: NSColor.white.withAlphaComponent(0.08))?
                .draw(in: edge.stroked(width: 6), angle: -90)

            switch self {
            case .monitor:
                drawMonitorHero(in: context)
            case .prism:
                drawPrismHero(in: context)
            case .viewfinder:
                drawViewfinderHero(in: context)
            }

            context.restoreGState()
            return true
        }
    }

    /// Exact crisp G-monitor template glyph for the macOS menu bar (renders white on dark, black on light).
    func template(size: CGFloat, color: NSColor) -> NSImage {
        let image = NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.scaleBy(x: frame.width / 100, y: frame.height / 100)
            let (gPath, standPath) = Self.menuBarPaths()
            color.setStroke()
            gPath.lineWidth = 10.6
            gPath.lineCapStyle = .round
            gPath.lineJoinStyle = .round
            gPath.stroke()

            standPath.lineWidth = 10.6
            standPath.lineCapStyle = .round
            standPath.stroke()
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func studioMasterImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/AppIcon.png")
        if let image = NSImage(contentsOf: local) { return image }
        return nil
    }

    /// Vector geometry matching the user's G-monitor menu bar mark in a 100×100 coordinate space (AppKit bottom-up).
    private static func menuBarPaths() -> (NSBezierPath, NSBezierPath) {
        let left: CGFloat = 14.5
        let right: CGFloat = 85.5
        let bottom: CGFloat = 29.0
        let top: CGFloat = 84.5
        let r: CGFloat = 14.5
        let midY: CGFloat = 54.5
        let barStartX: CGFloat = 50.5

        let g = NSBezierPath()
        // Start just below the top-right curve (the open G gap)
        g.move(to: CGPoint(x: right, y: top - r - 2.5))
        // Top-right corner
        g.appendArc(withCenter: CGPoint(x: right - r, y: top - r), radius: r, startAngle: 0, endAngle: 90)
        // Top edge to top-left corner
        g.appendArc(withCenter: CGPoint(x: left + r, y: top - r), radius: r, startAngle: 90, endAngle: 180)
        // Left edge to bottom-left corner
        g.appendArc(withCenter: CGPoint(x: left + r, y: bottom + r), radius: r, startAngle: 180, endAngle: 270)
        // Bottom edge to bottom-right corner
        g.appendArc(withCenter: CGPoint(x: right - r, y: bottom + r), radius: r, startAngle: 270, endAngle: 360)
        // Right edge up to crossbar, then inward
        g.line(to: CGPoint(x: right, y: midY))
        g.line(to: CGPoint(x: barStartX, y: midY))

        let stand = NSBezierPath()
        stand.move(to: CGPoint(x: 36.5, y: 12.5))
        stand.line(to: CGPoint(x: 63.5, y: 12.5))
        return (g, stand)
    }

    private func drawMonitorHero(in context: CGContext) {
        // Scale the 100×100 G-monitor geometry into the 1024×1024 icon plate
        let transform = NSAffineTransform()
        transform.translateX(by: 172, yBy: 184)
        transform.scale(by: 6.80)

        let (gBase, standBase) = Self.menuBarPaths()
        gBase.transform(using: transform as AffineTransform)
        standBase.transform(using: transform as AffineTransform)

        let strokeWidth: CGFloat = 70
        let gStroked = gBase.stroked(width: strokeWidth)
        let standStroked = standBase.stroked(width: strokeWidth)

        // Ambient soft dark backdrop shadow behind the G emblem
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -24), blur: 42,
                          color: NSColor.black.withAlphaComponent(0.50).cgColor)
        rgb(0x091530).setFill()
        gStroked.fill()
        standStroked.fill()
        context.restoreGState()

        // Luminous silky pearlescent white-to-ice-blue gradient on the G frame
        NSGradient(colors: [rgb(0xC2E0FF), rgb(0xEAF4FF), rgb(0xFFFFFF)])?
            .draw(in: gStroked, angle: 82)

        // Vibrant sky-cyan monitor stand pill underneath
        NSGradient(colors: [rgb(0x3B9EFF), rgb(0x7CC8FF), rgb(0xC8F0FF)])?
            .draw(in: standStroked, angle: 78)

        // Signature "Glint" four-point optical catchlight poised cleanly at the top-right shoulder
        let sparkleCenter = CGPoint(x: 778, y: 754)
        let sparkle = fourPointStar(center: sparkleCenter, outer: 48, inner: 13)
        context.saveGState()
        context.setShadow(offset: .zero, blur: 22, color: rgb(0x7CE6FF).withAlphaComponent(0.95).cgColor)
        NSGradient(colors: [rgb(0x9BE8FF), rgb(0xFFFFFF)])?.draw(in: sparkle, angle: 45)
        context.restoreGState()
    }

    private func drawPrismHero(in context: CGContext) {
        let frameRect = CGRect(x: 274, y: 294, width: 476, height: 436)
        let outer = rounded(frameRect, 92)
        let inner = rounded(frameRect.insetBy(dx: 72, dy: 72), 46)
        outer.append(inner.reversed)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -20), blur: 36, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        rgb(0x0B2030).setFill()
        outer.fill()
        context.restoreGState()
        NSGradient(colors: [rgb(0x74DFD5), rgb(0xD8FFF9), rgb(0xFFFFFF)])?.draw(in: outer, angle: 65)
        let star = fourPointStar(center: CGPoint(x: 512, y: 512), outer: 112, inner: 30)
        NSGradient(colors: [rgb(0x4FD6FF), rgb(0xFFFFFF)])?.draw(in: star, angle: 45)
    }

    private func drawViewfinderHero(in context: CGContext) {
        let len: CGFloat = 138
        let inset: CGFloat = 278
        let corners: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: inset, y: 1024 - inset - len), CGPoint(x: inset, y: 1024 - inset), CGPoint(x: inset + len, y: 1024 - inset)),
            (CGPoint(x: 1024 - inset - len, y: 1024 - inset), CGPoint(x: 1024 - inset, y: 1024 - inset), CGPoint(x: 1024 - inset, y: 1024 - inset - len)),
            (CGPoint(x: inset, y: inset + len), CGPoint(x: inset, y: inset), CGPoint(x: inset + len, y: inset)),
            (CGPoint(x: 1024 - inset - len, y: inset), CGPoint(x: 1024 - inset, y: inset), CGPoint(x: 1024 - inset, y: inset + len))
        ]
        let path = NSBezierPath()
        for (a, b, c) in corners {
            path.move(to: a)
            path.line(to: b)
            path.line(to: c)
        }
        let stroked = path.stroked(width: 64)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        rgb(0x121024).setFill()
        stroked.fill()
        context.restoreGState()
        NSGradient(colors: [rgb(0xA4B4FF), rgb(0xE8EEFF), rgb(0xFFFFFF)])?.draw(in: stroked, angle: 72)
        let dot = NSBezierPath(ovalIn: CGRect(x: 456, y: 456, width: 112, height: 112))
        NSGradient(colors: [rgb(0x52A8FF), rgb(0xC2F0FF)])?.draw(in: dot, angle: 60)
    }
}

private extension NSBezierPath {
    func stroked(width: CGFloat) -> NSBezierPath {
        let cgPath = cgPathCopy()
        let outlined = cgPath.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
        return NSBezierPath(cgPath: outlined)
    }

    func cgPathCopy() -> CGPath {
        let path = CGMutablePath()
        var points = [CGPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}

private func fourPointStar(center: CGPoint, outer: CGFloat, inner: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    let offsets: [(CGFloat, CGFloat)] = [
        (0, outer), (inner, inner), (outer, 0), (inner, -inner),
        (0, -outer), (-inner, -inner), (-outer, 0), (-inner, inner)
    ]
    for (i, (dx, dy)) in offsets.enumerated() {
        let p = CGPoint(x: center.x + dx, y: center.y + dy)
        if i == 0 { path.move(to: p) } else { path.line(to: p) }
    }
    path.close()
    return path
}

private func rgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
