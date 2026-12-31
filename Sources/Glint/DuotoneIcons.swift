import AppKit

/// Razor-sharp, 1:1 pixel-aligned 20×20 Duotone icon system.
enum DuotoneIcons {
    static func draw(_ name: String, in rect: CGRect, primary: NSColor, secondaryAlpha: CGFloat = 0.14) -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let side = min(rect.width, rect.height)
        ctx.saveGState()
        ctx.translateBy(x: (rect.midX - side / 2).rounded(), y: (rect.midY - side / 2).rounded())
        ctx.scaleBy(x: side / 20, y: side / 20)
        ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setLineWidth(1.45)
        ctx.setStrokeColor(primary.cgColor); ctx.setFillColor(primary.withAlphaComponent(secondaryAlpha).cgColor)

        func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, fill: Bool = true, stroke: Bool = true) {
            let p = CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
            if fill { ctx.addPath(p); ctx.fillPath() }
            if stroke { ctx.addPath(p); ctx.strokePath() }
        }
        func seg(_ pts: [(CGFloat, CGFloat)]) {
            for i in stride(from: 0, to: pts.count - 1, by: 2) {
                ctx.move(to: CGPoint(x: pts[i].0, y: pts[i].1))
                ctx.addLine(to: CGPoint(x: pts[i + 1].0, y: pts[i + 1].1))
            }
            ctx.strokePath()
        }
        func poly(_ pts: [(CGFloat, CGFloat)], close: Bool = true, fill: Bool = true, stroke: Bool = true) {
            let p = CGMutablePath()
            for (i, pt) in pts.enumerated() {
                if i == 0 { p.move(to: CGPoint(x: pt.0, y: pt.1)) } else { p.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
            }
            if close { p.closeSubpath() }
            if fill { ctx.addPath(p); ctx.fillPath() }
            if stroke { ctx.addPath(p); ctx.strokePath() }
        }
        func corners(_ a: CGFloat, _ l: CGFloat) {
            let b = 20 - a
            for pts in [[(a, a + l), (a, a), (a + l, a)], [(b - l, a), (b, a), (b, a + l)],
                        [(a, b - l), (a, b), (a + l, b)], [(b - l, b), (b, b), (b, b - l)]] {
                poly(pts, close: false, fill: false, stroke: true)
            }
        }

        switch name {
        case "square": rr(2.75, 3.75, 14.5, 12.5, 2.2)
        case "circle":
            let r = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5); ctx.fillEllipse(in: r); ctx.strokeEllipse(in: r)
        case "line.diagonal": seg([(3.5, 16.5), (16.5, 3.5)])
        case "arrow.up.right":
            poly([(16.5, 3.5), (9.5, 4.0), (16.0, 10.5)], stroke: false)
            seg([(3.8, 16.2), (16.0, 4.0)])
            poly([(9.5, 4.0), (16.0, 4.0), (16.0, 10.5)], close: false, fill: false)
        case "pencil.tip":
            poly([(3.5, 16.5), (4.8, 12.2), (13.4, 3.6), (16.4, 6.6), (7.8, 15.2)])
            seg([(11.4, 5.6), (14.4, 8.6)])
        case "t.square":
            ctx.setLineWidth(1.55)
            poly([(4.2, 6.2), (4.2, 3.8), (15.8, 3.8), (15.8, 6.2)], close: false, fill: false)
            seg([(10.0, 3.8), (10.0, 16.2), (7.2, 16.2), (12.8, 16.2)])
        case "number.circle":
            let r = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5); ctx.fillEllipse(in: r); ctx.strokeEllipse(in: r)
            poly([(8.5, 7.8), (10.3, 6.2), (10.3, 13.6)], close: false, fill: false)
            seg([(8.4, 13.6), (12.2, 13.6)])
        case "squareshape.split.3x3":
            rr(2.75, 2.75, 14.5, 14.5, 2.5, fill: false)
            let baseA = primary.alphaComponent
            for (tx, ty, a) in [(5.2, 5.2, 0.85), (10.8, 5.2, 0.22), (5.2, 10.8, 0.22), (10.8, 10.8, 0.85)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.setFillColor(primary.withAlphaComponent(a * baseA).cgColor); rr(tx, ty, 4.0, 4.0, 0.9, stroke: false)
            }
        case "rectangle.inset.filled":
            rr(2.75, 3.75, 14.5, 12.5, 2.4, fill: false)
            ctx.setFillColor(primary.withAlphaComponent(0.72).cgColor); rr(5.5, 6.5, 9.0, 7.0, 1.2, stroke: false)
        case "highlighter":
            ctx.setFillColor(primary.withAlphaComponent(0.24).cgColor); rr(3.0, 15.0, 14.0, 2.4, 1.2, stroke: false)
            ctx.setFillColor(primary.withAlphaComponent(secondaryAlpha).cgColor)
            poly([(5.8, 13.6), (7.0, 9.8), (13.0, 3.8), (16.4, 7.2), (10.4, 13.2)])
        case "pin":
            poly([(11.8, 3.2), (16.8, 8.2), (14.6, 9.6), (12.2, 12.0), (12.8, 14.2), (5.8, 7.2), (8.0, 7.8), (10.4, 5.4)])
            seg([(9.2, 10.8), (3.8, 16.2)])
        case "text.viewfinder":
            corners(2.8, 3.6); seg([(6.5, 8.0), (13.5, 8.0), (6.5, 12.0), (11.5, 12.0)])
        case "record.circle":
            let r = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5); ctx.fillEllipse(in: r); ctx.strokeEllipse(in: r)
            ctx.setFillColor(primary.cgColor); ctx.fillEllipse(in: CGRect(x: 7, y: 7, width: 6, height: 6))
        case "arrow.uturn.backward":
            poly([(7.2, 4.6), (3.8, 7.8), (7.2, 11.0)], close: false, fill: false)
            ctx.move(to: CGPoint(x: 4.2, y: 7.8)); ctx.addLine(to: CGPoint(x: 12.4, y: 7.8))
            ctx.addArc(center: CGPoint(x: 12.4, y: 11.8), radius: 4, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            ctx.addLine(to: CGPoint(x: 7.4, y: 15.8)); ctx.strokePath()
        case "arrow.uturn.forward":
            poly([(12.8, 4.6), (16.2, 7.8), (12.8, 11.0)], close: false, fill: false)
            ctx.move(to: CGPoint(x: 15.8, y: 7.8)); ctx.addLine(to: CGPoint(x: 7.6, y: 7.8))
            ctx.addArc(center: CGPoint(x: 7.6, y: 11.8), radius: 4, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            ctx.addLine(to: CGPoint(x: 12.6, y: 15.8)); ctx.strokePath()
        case "arrow.down.to.line", "square.and.arrow.down":
            rr(3.2, 12.6, 13.6, 4.2, 1.8, stroke: false)
            ctx.move(to: CGPoint(x: 3.4, y: 13.2)); ctx.addLine(to: CGPoint(x: 3.4, y: 15.4))
            ctx.addArc(tangent1End: CGPoint(x: 3.4, y: 16.8), tangent2End: CGPoint(x: 4.8, y: 16.8), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 15.2, y: 16.8))
            ctx.addArc(tangent1End: CGPoint(x: 16.6, y: 16.8), tangent2End: CGPoint(x: 16.6, y: 15.4), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 16.6, y: 13.2)); ctx.strokePath()
            seg([(10.0, 3.2), (10.0, 12.6)])
            poly([(6.6, 9.4), (10.0, 12.8), (13.4, 9.4)], close: false, fill: false)
        case "viewfinder": rr(5.5, 5.5, 9, 9, 1.8, stroke: false); corners(2.8, 4.0)
        case "macwindow": rr(2.5, 3.8, 15.0, 12.4, 2.4); seg([(2.6, 7.5), (17.4, 7.5)])
        case "display": rr(2.4, 3.2, 15.2, 10.4, 2.2); seg([(6.8, 16.6), (13.2, 16.6), (10.0, 13.6), (10.0, 16.6)])
        case "arrow.up.and.down.text.horizontal":
            rr(8.8, 3.8, 8.4, 12.4, 2.0, stroke: false)
            seg([(5.2, 3.8), (5.2, 16.2), (10.6, 7.2), (15.4, 7.2), (10.6, 10.0), (15.4, 10.0), (10.6, 12.8), (13.8, 12.8)])
            poly([(3.2, 6.0), (5.2, 3.8), (7.2, 6.0)], close: false, fill: false)
            poly([(3.2, 14.0), (5.2, 16.2), (7.2, 14.0)], close: false, fill: false)
        case "crop":
            rr(5.8, 5.8, 8.4, 8.4, 1.2, stroke: false)
            poly([(5.8, 2.8), (5.8, 14.2), (17.2, 14.2)], close: false, fill: false)
            poly([(2.8, 5.8), (14.2, 5.8), (14.2, 17.2)], close: false, fill: false)
        case "folder":
            poly([(2.6, 4.6), (7.8, 4.6), (9.6, 6.4), (17.4, 6.4), (17.4, 15.8), (2.6, 15.8)])
        case "doc.text":
            rr(4.2, 2.8, 11.6, 14.4, 2.2); seg([(7.2, 7.6), (12.8, 7.6), (7.2, 10.6), (12.8, 10.6), (7.2, 13.4), (10.4, 13.4)])
        case "arrow.left.arrow.right":
            rr(2.8, 4.4, 14.4, 11.2, 2.4, stroke: false)
            seg([(4.0, 7.4), (16.0, 7.4), (4.0, 12.6), (16.0, 12.6)])
            poly([(13.2, 4.8), (16.0, 7.4), (13.2, 10.0)], close: false, fill: false)
            poly([(6.8, 10.0), (4.0, 12.6), (6.8, 15.2)], close: false, fill: false)
        case "power":
            ctx.fillEllipse(in: CGRect(x: 3.4, y: 3.8, width: 13.2, height: 13.2))
            ctx.addArc(center: CGPoint(x: 10, y: 10.6), radius: 6.2, startAngle: -.pi * 0.28, endAngle: .pi * 1.28, clockwise: false)
            ctx.move(to: CGPoint(x: 10, y: 3.2)); ctx.addLine(to: CGPoint(x: 10, y: 9.4)); ctx.strokePath()
        case "paintpalette":
            // Sleek Duotone Pantone / macOS color swatch fan (3 crisp fanned swatch cards + pivot)
            let back = CGMutablePath()
            back.move(to: CGPoint(x: 9.2, y: 15.6)); back.addLine(to: CGPoint(x: 15.2, y: 9.6))
            back.addLine(to: CGPoint(x: 17.4, y: 11.8)); back.addLine(to: CGPoint(x: 11.4, y: 17.0)); back.closeSubpath()
            ctx.addPath(back); ctx.fillPath(); ctx.addPath(back); ctx.strokePath()
            let mid = CGMutablePath()
            mid.move(to: CGPoint(x: 8.6, y: 14.8)); mid.addLine(to: CGPoint(x: 11.8, y: 4.8))
            mid.addLine(to: CGPoint(x: 15.6, y: 6.2)); mid.addLine(to: CGPoint(x: 11.6, y: 15.8)); mid.closeSubpath()
            ctx.addPath(mid); ctx.fillPath(); ctx.addPath(mid); ctx.strokePath()
            rr(3.4, 3.4, 6.4, 13.6, 1.8)
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 5.5, y: 13.2, width: 2.2, height: 2.2))
        case "trash":
            rr(5.2, 6.2, 9.6, 10.4, 1.8)
            seg([(3.6, 6.2), (16.4, 6.2), (8.4, 9.2), (8.4, 13.4), (11.6, 9.2), (11.6, 13.4)])
            poly([(7.8, 6.2), (7.8, 4.0), (12.2, 4.0), (12.2, 6.2)], close: false, fill: false)
        case "xmark": ctx.setLineWidth(1.6); seg([(5.5, 5.5), (14.5, 14.5), (14.5, 5.5), (5.5, 14.5)])
        case "checkmark": ctx.setLineWidth(2.0); poly([(4.4, 10.4), (8.4, 14.4), (15.6, 6.2)], close: false, fill: false)
        case "info.circle":
            ctx.fillEllipse(in: CGRect(x: 2.8, y: 2.8, width: 14.4, height: 14.4))
            ctx.strokeEllipse(in: CGRect(x: 2.8, y: 2.8, width: 14.4, height: 14.4))
            seg([(10.0, 9.4), (10.0, 14.0)])
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 9.0, y: 5.5, width: 2.0, height: 2.0))
        case "speaker.wave.2":
            poly([(3.0, 7.6), (6.4, 7.6), (10.6, 4.2), (10.6, 15.8), (6.4, 12.4), (3.0, 12.4)])
            ctx.addArc(center: CGPoint(x: 10.8, y: 10.0), radius: 3.1, startAngle: -0.72, endAngle: 0.72, clockwise: false); ctx.strokePath()
            ctx.addArc(center: CGPoint(x: 10.8, y: 10.0), radius: 5.7, startAngle: -0.78, endAngle: 0.78, clockwise: false); ctx.strokePath()
        case "mic":
            rr(7.2, 2.8, 5.6, 9.0, 2.8)
            ctx.addArc(center: CGPoint(x: 10.0, y: 9.4), radius: 4.8, startAngle: 0.08, endAngle: .pi - 0.08, clockwise: false); ctx.strokePath()
            seg([(10.0, 14.2), (10.0, 17.2), (7.2, 17.2), (12.8, 17.2)])
        case "video":
            rr(2.4, 5.2, 10.6, 9.6, 2.4)
            poly([(13.0, 8.2), (17.6, 5.8), (17.6, 14.2), (13.0, 11.8)])
        case "cursorarrow":
            poly([(5.4, 2.8), (15.4, 10.9), (10.6, 11.5), (12.6, 16.2), (10.5, 17.2), (8.5, 12.5), (5.4, 15.1)])
        default: ctx.restoreGState(); return false
        }
        ctx.restoreGState()
        return true
    }
}
