import AppKit

enum GlintIcon: CaseIterable {
    case facet, aperture, brackets

    static let selected = GlintIcon.facet

    var name: String {
        switch self {
        case .facet: return "切光"
        case .aperture: return "弧面"
        case .brackets: return "取景角"
        }
    }

    func image(size: CGFloat) -> NSImage {
        NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            let context = NSGraphicsContext.current?.cgContext
            context?.saveGState()
            context?.scaleBy(x: frame.width / 1024, y: frame.height / 1024)
            let tile = CGRect(x: 91, y: 91, width: 842, height: 842)
            let plate = rounded(tile, 192)
            let colors: [NSColor]
            switch self {
            case .facet: colors = [rgb(0x101b36), rgb(0x192e54), rgb(0x30486e)]
            case .aperture: colors = [rgb(0x102c32), rgb(0x165453), rgb(0x2b726a)]
            case .brackets: colors = [rgb(0x221b31), rgb(0x3f3159), rgb(0x595373)]
            }
            NSGradient(colors: colors)?.draw(in: plate, angle: 71)
            let edge = rounded(tile.insetBy(dx: 2.5, dy: 2.5), 189.5)
            NSColor.white.withAlphaComponent(0.19).setStroke()
            edge.lineWidth = 5
            edge.stroke()

            context?.saveGState()
            plate.addClip()
            NSGradient(starting: colors[2].withAlphaComponent(0.45), ending: colors[2].withAlphaComponent(0))?
                .draw(in: plate, relativeCenterPosition: CGPoint(x: 0.37, y: -0.30))
            context?.restoreGState()

            let shape = self.silhouette()
            context?.saveGState()
            context?.setShadow(offset: CGSize(width: 10, height: -33), blur: 37, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            colors[0].setFill()
            shape.fill()
            context?.restoreGState()

            switch self {
            case .facet: drawFacet(shape, in: context)
            case .aperture:
                NSGradient(colors: [rgb(0x188e88), rgb(0x73dfc9), rgb(0xe2fff2)])?.draw(in: shape, angle: 55)
                rgb(0xc2fff0).withAlphaComponent(0.75).setStroke()
                shape.lineWidth = 7
                shape.stroke()
            case .brackets:
                NSGradient(colors: [rgb(0x767ac4), rgb(0xc4b3fa), rgb(0xf3eeff)])?.draw(in: shape, angle: 72)
                NSColor.white.withAlphaComponent(0.43).setStroke()
                shape.lineWidth = 7
                shape.stroke()
            }
            context?.restoreGState()
            return true
        }
    }

    func template(size: CGFloat, color: NSColor) -> NSImage {
        NSImage(size: CGSize(width: size, height: size), flipped: false) { frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.scaleBy(x: frame.width / 666, y: frame.height / 666)
            context.translateBy(x: -179, y: -179)
            color.setFill()
            self.silhouette().fill()
            context.restoreGState()
            return true
        }
    }

    private func silhouette() -> NSBezierPath {
        switch self {
        case .facet:
            return polygon([(229, 451), (484, 746), (773, 746), (795, 719), (550, 434),
                            (455, 434), (516, 506), (421, 506), (364, 436),
                            (548, 436), (475, 347), (259, 347), (229, 378)])
        case .aperture:
            let lens = NSBezierPath()
            lens.move(to: CGPoint(x: 246, y: 348))
            lens.curve(to: CGPoint(x: 755, y: 716), controlPoint1: CGPoint(x: 293, y: 707),
                       controlPoint2: CGPoint(x: 463, y: 772))
            lens.curve(to: CGPoint(x: 431, y: 298), controlPoint1: CGPoint(x: 769, y: 477),
                       controlPoint2: CGPoint(x: 595, y: 344))
            lens.curve(to: CGPoint(x: 380, y: 500), controlPoint1: CGPoint(x: 342, y: 384),
                       controlPoint2: CGPoint(x: 348, y: 460))
            lens.curve(to: CGPoint(x: 246, y: 348), controlPoint1: CGPoint(x: 327, y: 473),
                       controlPoint2: CGPoint(x: 280, y: 401))
            lens.close()
            return lens
        case .brackets:
            let first = polygon([(230, 545), (230, 716), (283, 772), (604, 772), (511, 670), (343, 670), (343, 545)])
            first.append(polygon([(796, 480), (796, 308), (744, 252), (422, 252), (516, 354), (684, 354), (684, 480)]))
            return first
        }
    }

    private func drawFacet(_ shape: NSBezierPath, in context: CGContext?) {
        NSGradient(colors: [rgb(0x2054a5), rgb(0x54b3e8), rgb(0xc2f6ff)])?.draw(in: shape, angle: 60)
        context?.saveGState()
        shape.addClip()
        let side = polygon([(228, 418), (262, 363), (500, 363), (569, 434), (491, 434), (733, 718),
                            (799, 730), (799, 698), (533, 328), (223, 328)])
        NSGradient(starting: rgb(0x184485), ending: rgb(0x3e90e1))?.draw(in: side, angle: 76)
        let face = polygon([(228, 471), (484, 746), (772, 746), (707, 664), (525, 664), (361, 478)])
        NSGradient(starting: rgb(0x4c99d2).withAlphaComponent(0.08),
                   ending: rgb(0xcff9ff).withAlphaComponent(0.79))?.draw(in: face, angle: 54)
        context?.restoreGState()
        let rim = NSBezierPath()
        rim.move(to: CGPoint(x: 238, y: 450))
        rim.line(to: CGPoint(x: 486, y: 741))
        rim.line(to: CGPoint(x: 761, y: 741))
        rgb(0xe0faff).withAlphaComponent(0.91).setStroke()
        rim.lineWidth = 8
        rim.lineJoinStyle = .round
        rim.lineCapStyle = .round
        rim.stroke()
    }
}

private func polygon(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
    let path = NSBezierPath()
    guard let first = points.first else { return path }
    path.move(to: CGPoint(x: first.0, y: first.1))
    for (x, y) in points.dropFirst() { path.line(to: CGPoint(x: x, y: y)) }
    path.close()
    return path
}

private func rgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
