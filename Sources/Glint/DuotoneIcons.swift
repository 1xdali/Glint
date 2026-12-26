import AppKit

/// Unified Phosphor/Apple-inspired Duotone icon system:
/// every glyph pairs a soft translucent secondary fill (~20-24% alpha) with a crisp 1.5pt primary stroke.
enum DuotoneIcons {
    static func draw(_ name: String, in rect: CGRect, primary: NSColor, secondaryAlpha: CGFloat = 0.22) -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        let secondary = primary.withAlphaComponent(secondaryAlpha)

        ctx.saveGState()
        // Normalize to a 20×20 top-down coordinate grid
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: side / 20.0, y: side / 20.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.55)
        ctx.setStrokeColor(primary.cgColor)
        ctx.setFillColor(secondary.cgColor)

        switch name {
        case "square":
            let r = CGRect(x: 3.2, y: 3.2, width: 13.6, height: 13.6)
            let p = CGPath(roundedRect: r, cornerWidth: 2.6, cornerHeight: 2.6, transform: nil)
            ctx.addPath(p); ctx.fillPath()
            ctx.addPath(p); ctx.strokePath()

        case "circle":
            let r = CGRect(x: 3.0, y: 3.0, width: 14.0, height: 14.0)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)

        case "line.diagonal":
            ctx.fillEllipse(in: CGRect(x: 2.3, y: 13.7, width: 4.0, height: 4.0))
            ctx.fillEllipse(in: CGRect(x: 13.7, y: 2.3, width: 4.0, height: 4.0))
            ctx.move(to: CGPoint(x: 4.3, y: 15.7))
            ctx.addLine(to: CGPoint(x: 15.7, y: 4.3))
            ctx.strokePath()
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 3.1, y: 14.5, width: 2.4, height: 2.4))
            ctx.fillEllipse(in: CGRect(x: 14.5, y: 3.1, width: 2.4, height: 2.4))

        case "arrow.up.right":
            // Duotone filled arrowhead + crisp shaft
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 15.8, y: 4.2))
            head.addLine(to: CGPoint(x: 8.6, y: 4.6))
            head.addLine(to: CGPoint(x: 15.4, y: 11.4))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 4.2, y: 15.8))
            ctx.addLine(to: CGPoint(x: 12.0, y: 8.0))
            ctx.strokePath()

        case "pencil.tip":
            // Duotone angled pencil body + crisp nib
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 4.0, y: 16.0))
            body.addLine(to: CGPoint(x: 5.4, y: 11.4))
            body.addLine(to: CGPoint(x: 12.8, y: 4.0))
            body.addLine(to: CGPoint(x: 16.0, y: 7.2))
            body.addLine(to: CGPoint(x: 8.6, y: 14.6))
            body.closeSubpath()
            ctx.addPath(body); ctx.fillPath()
            ctx.addPath(body); ctx.strokePath()
            ctx.move(to: CGPoint(x: 10.6, y: 6.2))
            ctx.addLine(to: CGPoint(x: 13.8, y: 9.4))
            ctx.strokePath()

        case "t.square":
            // Duotone text frame accent + crisp serif T
            let bg = CGPath(roundedRect: CGRect(x: 3.0, y: 3.0, width: 14.0, height: 14.0),
                            cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.addPath(bg); ctx.fillPath()
            ctx.move(to: CGPoint(x: 5.4, y: 7.2))
            ctx.addLine(to: CGPoint(x: 5.4, y: 5.4))
            ctx.addLine(to: CGPoint(x: 14.6, y: 5.4))
            ctx.addLine(to: CGPoint(x: 14.6, y: 7.2))
            ctx.move(to: CGPoint(x: 10.0, y: 5.4))
            ctx.addLine(to: CGPoint(x: 10.0, y: 15.0))
            ctx.move(to: CGPoint(x: 7.8, y: 15.0))
            ctx.addLine(to: CGPoint(x: 12.2, y: 15.0))
            ctx.strokePath()

        case "number.circle":
            let r = CGRect(x: 2.8, y: 2.8, width: 14.4, height: 14.4)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)
            // Crisp "1" inside the duotone circle
            ctx.move(to: CGPoint(x: 8.4, y: 8.0))
            ctx.addLine(to: CGPoint(x: 10.3, y: 6.4))
            ctx.addLine(to: CGPoint(x: 10.3, y: 13.6))
            ctx.move(to: CGPoint(x: 8.4, y: 13.6))
            ctx.addLine(to: CGPoint(x: 12.0, y: 13.6))
            ctx.strokePath()

        case "squareshape.split.3x3":
            // Crisp 3×3 duotone mosaic checkerboard
            let frame = CGPath(roundedRect: CGRect(x: 3.0, y: 3.0, width: 14.0, height: 14.0),
                               cornerWidth: 2.8, cornerHeight: 2.8, transform: nil)
            ctx.addPath(frame); ctx.fillPath()
            let cell: CGFloat = 4.2
            ctx.setFillColor(primary.withAlphaComponent(0.78).cgColor)
            for row in 0..<3 {
                for col in 0..<3 where (row + col).isMultiple(of: 2) {
                    let cx = 3.7 + CGFloat(col) * cell
                    let cy = 3.7 + CGFloat(row) * cell
                    ctx.addPath(CGPath(roundedRect: CGRect(x: cx, y: cy, width: 3.5, height: 3.5),
                                       cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
                    ctx.fillPath()
                }
            }
            ctx.addPath(frame); ctx.strokePath()

        case "rectangle.inset.filled":
            let outer = CGPath(roundedRect: CGRect(x: 2.8, y: 4.0, width: 14.4, height: 12.0),
                               cornerWidth: 2.6, cornerHeight: 2.6, transform: nil)
            ctx.addPath(outer); ctx.fillPath()
            ctx.addPath(outer); ctx.strokePath()
            ctx.setFillColor(primary.withAlphaComponent(0.75).cgColor)
            let inner = CGPath(roundedRect: CGRect(x: 5.6, y: 6.8, width: 8.8, height: 6.4),
                               cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.addPath(inner); ctx.fillPath()

        case "highlighter":
            // Soft duotone highlight swipe underneath + crisp angled marker
            let swipe = CGPath(roundedRect: CGRect(x: 3.2, y: 13.6, width: 13.6, height: 3.2),
                               cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
            ctx.setFillColor(primary.withAlphaComponent(0.28).cgColor)
            ctx.addPath(swipe); ctx.fillPath()
            let pen = CGMutablePath()
            pen.move(to: CGPoint(x: 5.5, y: 13.4))
            pen.addLine(to: CGPoint(x: 7.4, y: 9.8))
            pen.addLine(to: CGPoint(x: 13.0, y: 4.2))
            pen.addLine(to: CGPoint(x: 16.0, y: 7.2))
            pen.addLine(to: CGPoint(x: 10.4, y: 12.8))
            pen.closeSubpath()
            ctx.setFillColor(secondary.cgColor)
            ctx.addPath(pen); ctx.fillPath()
            ctx.addPath(pen); ctx.strokePath()

        case "pin":
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 7.0, y: 3.4))
            head.addLine(to: CGPoint(x: 13.0, y: 3.4))
            head.addLine(to: CGPoint(x: 12.0, y: 8.0))
            head.addLine(to: CGPoint(x: 14.5, y: 11.2))
            head.addLine(to: CGPoint(x: 5.5, y: 11.2))
            head.addLine(to: CGPoint(x: 8.0, y: 8.0))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 10.0, y: 11.2))
            ctx.addLine(to: CGPoint(x: 10.0, y: 16.8))
            ctx.strokePath()

        case "text.viewfinder":
            let inner = CGPath(roundedRect: CGRect(x: 5.2, y: 5.2, width: 9.6, height: 9.6),
                               cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
            ctx.addPath(inner); ctx.fillPath()
            drawCorners(in: ctx, inset: 3.0, len: 3.6)
            ctx.move(to: CGPoint(x: 7.0, y: 8.4)); ctx.addLine(to: CGPoint(x: 13.0, y: 8.4))
            ctx.move(to: CGPoint(x: 7.0, y: 11.6)); ctx.addLine(to: CGPoint(x: 11.2, y: 11.6))
            ctx.strokePath()

        case "record.circle":
            let outer = CGRect(x: 2.8, y: 2.8, width: 14.4, height: 14.4)
            ctx.fillEllipse(in: outer)
            ctx.strokeEllipse(in: outer)
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 6.8, y: 6.8, width: 6.4, height: 6.4))

        case "arrow.uturn.backward":
            let pill = CGPath(roundedRect: CGRect(x: 4.5, y: 7.0, width: 11.5, height: 8.2),
                              cornerWidth: 4.1, cornerHeight: 4.1, transform: nil)
            ctx.addPath(pill); ctx.fillPath()
            ctx.move(to: CGPoint(x: 7.2, y: 4.4))
            ctx.addLine(to: CGPoint(x: 4.0, y: 7.4))
            ctx.addLine(to: CGPoint(x: 7.2, y: 10.4))
            ctx.move(to: CGPoint(x: 4.6, y: 7.4))
            ctx.addLine(to: CGPoint(x: 12.2, y: 7.4))
            ctx.addArc(center: CGPoint(x: 12.2, y: 11.2), radius: 3.8,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            ctx.addLine(to: CGPoint(x: 7.5, y: 15.0))
            ctx.strokePath()

        case "arrow.uturn.forward":
            let pill = CGPath(roundedRect: CGRect(x: 4.0, y: 7.0, width: 11.5, height: 8.2),
                              cornerWidth: 4.1, cornerHeight: 4.1, transform: nil)
            ctx.addPath(pill); ctx.fillPath()
            ctx.move(to: CGPoint(x: 12.8, y: 4.4))
            ctx.addLine(to: CGPoint(x: 16.0, y: 7.4))
            ctx.addLine(to: CGPoint(x: 12.8, y: 10.4))
            ctx.move(to: CGPoint(x: 15.4, y: 7.4))
            ctx.addLine(to: CGPoint(x: 7.8, y: 7.4))
            ctx.addArc(center: CGPoint(x: 7.8, y: 11.2), radius: 3.8,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            ctx.addLine(to: CGPoint(x: 12.5, y: 15.0))
            ctx.strokePath()

        case "arrow.down.to.line", "square.and.arrow.down":
            let tray = CGPath(roundedRect: CGRect(x: 3.2, y: 12.2, width: 13.6, height: 4.6),
                              cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
            ctx.addPath(tray); ctx.fillPath()
            ctx.move(to: CGPoint(x: 3.5, y: 13.4))
            ctx.addLine(to: CGPoint(x: 3.5, y: 15.4))
            ctx.addArc(tangent1End: CGPoint(x: 3.5, y: 16.6), tangent2End: CGPoint(x: 5.0, y: 16.6), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 15.0, y: 16.6))
            ctx.addArc(tangent1End: CGPoint(x: 16.5, y: 16.6), tangent2End: CGPoint(x: 16.5, y: 15.4), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 16.5, y: 13.4))
            ctx.move(to: CGPoint(x: 10.0, y: 3.4))
            ctx.addLine(to: CGPoint(x: 10.0, y: 12.4))
            ctx.move(to: CGPoint(x: 6.8, y: 9.4))
            ctx.addLine(to: CGPoint(x: 10.0, y: 12.8))
            ctx.addLine(to: CGPoint(x: 13.2, y: 9.4))
            ctx.strokePath()

        case "viewfinder":
            let inner = CGPath(roundedRect: CGRect(x: 5.4, y: 5.4, width: 9.2, height: 9.2),
                               cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
            ctx.addPath(inner); ctx.fillPath()
            drawCorners(in: ctx, inset: 3.0, len: 4.0)
            ctx.strokePath()

        case "macwindow":
            let win = CGPath(roundedRect: CGRect(x: 2.6, y: 3.8, width: 14.8, height: 12.4),
                             cornerWidth: 2.6, cornerHeight: 2.6, transform: nil)
            ctx.addPath(win); ctx.fillPath()
            ctx.addPath(win); ctx.strokePath()
            ctx.move(to: CGPoint(x: 2.8, y: 7.6)); ctx.addLine(to: CGPoint(x: 17.2, y: 7.6))
            ctx.strokePath()

        case "display":
            let screen = CGPath(roundedRect: CGRect(x: 2.4, y: 3.2, width: 15.2, height: 10.4),
                                cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(screen); ctx.fillPath()
            ctx.addPath(screen); ctx.strokePath()
            ctx.move(to: CGPoint(x: 6.8, y: 16.6)); ctx.addLine(to: CGPoint(x: 13.2, y: 16.6))
            ctx.move(to: CGPoint(x: 10.0, y: 13.6)); ctx.addLine(to: CGPoint(x: 10.0, y: 16.6))
            ctx.strokePath()

        case "arrow.up.and.down.text.horizontal":
            let doc = CGPath(roundedRect: CGRect(x: 8.6, y: 4.0, width: 8.2, height: 12.0),
                             cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
            ctx.addPath(doc); ctx.fillPath()
            ctx.move(to: CGPoint(x: 5.4, y: 4.0)); ctx.addLine(to: CGPoint(x: 5.4, y: 16.0))
            ctx.move(to: CGPoint(x: 3.4, y: 6.2)); ctx.addLine(to: CGPoint(x: 5.4, y: 4.0)); ctx.addLine(to: CGPoint(x: 7.4, y: 6.2))
            ctx.move(to: CGPoint(x: 3.4, y: 13.8)); ctx.addLine(to: CGPoint(x: 5.4, y: 16.0)); ctx.addLine(to: CGPoint(x: 7.4, y: 13.8))
            ctx.move(to: CGPoint(x: 10.4, y: 7.2)); ctx.addLine(to: CGPoint(x: 15.4, y: 7.2))
            ctx.move(to: CGPoint(x: 10.4, y: 10.0)); ctx.addLine(to: CGPoint(x: 15.4, y: 10.0))
            ctx.move(to: CGPoint(x: 10.4, y: 12.8)); ctx.addLine(to: CGPoint(x: 13.8, y: 12.8))
            ctx.strokePath()

        case "crop":
            let area = CGPath(roundedRect: CGRect(x: 6.0, y: 6.0, width: 8.0, height: 8.0),
                              cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.addPath(area); ctx.fillPath()
            ctx.move(to: CGPoint(x: 6.0, y: 3.0))
            ctx.addLine(to: CGPoint(x: 6.0, y: 14.0))
            ctx.addLine(to: CGPoint(x: 17.0, y: 14.0))
            ctx.move(to: CGPoint(x: 3.0, y: 6.0))
            ctx.addLine(to: CGPoint(x: 14.0, y: 6.0))
            ctx.addLine(to: CGPoint(x: 14.0, y: 17.0))
            ctx.strokePath()

        case "folder":
            let folder = CGMutablePath()
            folder.move(to: CGPoint(x: 2.6, y: 5.6))
            folder.addArc(tangent1End: CGPoint(x: 2.6, y: 4.2), tangent2End: CGPoint(x: 4.2, y: 4.2), radius: 1.6)
            folder.addLine(to: CGPoint(x: 7.8, y: 4.2))
            folder.addLine(to: CGPoint(x: 9.6, y: 6.2))
            folder.addLine(to: CGPoint(x: 15.8, y: 6.2))
            folder.addArc(tangent1End: CGPoint(x: 17.4, y: 6.2), tangent2End: CGPoint(x: 17.4, y: 7.8), radius: 1.6)
            folder.addLine(to: CGPoint(x: 17.4, y: 14.4))
            folder.addArc(tangent1End: CGPoint(x: 17.4, y: 16.0), tangent2End: CGPoint(x: 15.8, y: 16.0), radius: 1.6)
            folder.addLine(to: CGPoint(x: 4.2, y: 16.0))
            folder.addArc(tangent1End: CGPoint(x: 2.6, y: 16.0), tangent2End: CGPoint(x: 2.6, y: 14.4), radius: 1.6)
            folder.closeSubpath()
            ctx.addPath(folder); ctx.fillPath()
            ctx.addPath(folder); ctx.strokePath()

        case "doc.text":
            let doc = CGPath(roundedRect: CGRect(x: 4.2, y: 2.8, width: 11.6, height: 14.4),
                             cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(doc); ctx.fillPath()
            ctx.addPath(doc); ctx.strokePath()
            ctx.move(to: CGPoint(x: 7.2, y: 7.6)); ctx.addLine(to: CGPoint(x: 12.8, y: 7.6))
            ctx.move(to: CGPoint(x: 7.2, y: 10.6)); ctx.addLine(to: CGPoint(x: 12.8, y: 10.6))
            ctx.move(to: CGPoint(x: 7.2, y: 13.4)); ctx.addLine(to: CGPoint(x: 10.4, y: 13.4))
            ctx.strokePath()

        case "power":
            ctx.fillEllipse(in: CGRect(x: 3.4, y: 3.8, width: 13.2, height: 13.2))
            ctx.addArc(center: CGPoint(x: 10.0, y: 10.6), radius: 6.2,
                       startAngle: -.pi * 0.28, endAngle: .pi * 1.28, clockwise: false)
            ctx.move(to: CGPoint(x: 10.0, y: 3.2))
            ctx.addLine(to: CGPoint(x: 10.0, y: 9.4))
            ctx.strokePath()

        case "trash":
            let bin = CGPath(roundedRect: CGRect(x: 5.2, y: 6.0, width: 9.6, height: 10.6),
                             cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
            ctx.addPath(bin); ctx.fillPath()
            ctx.addPath(bin); ctx.strokePath()
            ctx.move(to: CGPoint(x: 3.6, y: 6.0)); ctx.addLine(to: CGPoint(x: 16.4, y: 6.0))
            ctx.move(to: CGPoint(x: 7.8, y: 6.0)); ctx.addLine(to: CGPoint(x: 7.8, y: 4.0))
            ctx.addLine(to: CGPoint(x: 12.2, y: 4.0)); ctx.addLine(to: CGPoint(x: 12.2, y: 6.0))
            ctx.move(to: CGPoint(x: 8.4, y: 9.2)); ctx.addLine(to: CGPoint(x: 8.4, y: 13.4))
            ctx.move(to: CGPoint(x: 11.6, y: 9.2)); ctx.addLine(to: CGPoint(x: 11.6, y: 13.4))
            ctx.strokePath()

        case "xmark":
            ctx.move(to: CGPoint(x: 5.5, y: 5.5)); ctx.addLine(to: CGPoint(x: 14.5, y: 14.5))
            ctx.move(to: CGPoint(x: 14.5, y: 5.5)); ctx.addLine(to: CGPoint(x: 5.5, y: 14.5))
            ctx.strokePath()

        case "checkmark":
            ctx.setLineWidth(2.0)
            ctx.move(to: CGPoint(x: 4.5, y: 10.4))
            ctx.addLine(to: CGPoint(x: 8.4, y: 14.4))
            ctx.addLine(to: CGPoint(x: 15.6, y: 6.2))
            ctx.strokePath()

        default:
            ctx.restoreGState()
            return false
        }

        ctx.restoreGState()
        return true
    }

    static func image(_ name: String, size: CGFloat, primary: NSColor) -> NSImage? {
        var drawn = false
        let img = NSImage(size: CGSize(width: size, height: size), flipped: true) { frame in
            drawn = draw(name, in: frame, primary: primary)
            return drawn
        }
        return drawn ? img : nil
    }

    private static func drawCorners(in ctx: CGContext, inset: CGFloat, len: CGFloat) {
        let a = inset, b = 20.0 - inset
        ctx.move(to: CGPoint(x: a, y: a + len)); ctx.addLine(to: CGPoint(x: a, y: a)); ctx.addLine(to: CGPoint(x: a + len, y: a))
        ctx.move(to: CGPoint(x: b - len, y: a)); ctx.addLine(to: CGPoint(x: b, y: a)); ctx.addLine(to: CGPoint(x: b, y: a + len))
        ctx.move(to: CGPoint(x: a, y: b - len)); ctx.addLine(to: CGPoint(x: a, y: b)); ctx.addLine(to: CGPoint(x: a + len, y: b))
        ctx.move(to: CGPoint(x: b - len, y: b)); ctx.addLine(to: CGPoint(x: b, y: b)); ctx.addLine(to: CGPoint(x: b, y: b - len))
    }
}
