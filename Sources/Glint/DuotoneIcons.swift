import AppKit

/// Razor-sharp, 1:1 pixel-aligned 20×20 Duotone icon system:
/// crisp 1.45pt strokes, clean airy negative space, and whisper-subtle translucent duotone fills (never muddy).
enum DuotoneIcons {
    static func draw(_ name: String, in rect: CGRect, primary: NSColor, secondaryAlpha: CGFloat = 0.14) -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: (rect.midX - side / 2).rounded(), y: (rect.midY - side / 2).rounded())
        let secondary = primary.withAlphaComponent(secondaryAlpha)

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: side / 20.0, y: side / 20.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.45)
        ctx.setStrokeColor(primary.cgColor)
        ctx.setFillColor(secondary.cgColor)

        switch name {
        case "square":
            let r = CGRect(x: 2.75, y: 3.75, width: 14.5, height: 12.5)
            let p = CGPath(roundedRect: r, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(p); ctx.fillPath()
            ctx.addPath(p); ctx.strokePath()

        case "circle":
            let r = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)

        case "line.diagonal":
            ctx.move(to: CGPoint(x: 3.5, y: 16.5))
            ctx.addLine(to: CGPoint(x: 16.5, y: 3.5))
            ctx.strokePath()

        case "arrow.up.right":
            // Clean Feishu-like open/duotone diagonal arrow
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 16.5, y: 3.5))
            head.addLine(to: CGPoint(x: 9.5, y: 4.0))
            head.addLine(to: CGPoint(x: 16.0, y: 10.5))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.move(to: CGPoint(x: 3.8, y: 16.2))
            ctx.addLine(to: CGPoint(x: 16.0, y: 4.0))
            ctx.move(to: CGPoint(x: 9.5, y: 4.0))
            ctx.addLine(to: CGPoint(x: 16.0, y: 4.0))
            ctx.addLine(to: CGPoint(x: 16.0, y: 10.5))
            ctx.strokePath()

        case "pencil.tip":
            // Sleek open-proportioned pen with crisp nib & subtle duotone barrel
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 3.5, y: 16.5))
            body.addLine(to: CGPoint(x: 4.8, y: 12.2))
            body.addLine(to: CGPoint(x: 13.4, y: 3.6))
            body.addLine(to: CGPoint(x: 16.4, y: 6.6))
            body.addLine(to: CGPoint(x: 7.8, y: 15.2))
            body.closeSubpath()
            ctx.addPath(body); ctx.fillPath()
            ctx.addPath(body); ctx.strokePath()
            ctx.move(to: CGPoint(x: 11.4, y: 5.6))
            ctx.addLine(to: CGPoint(x: 14.4, y: 8.6))
            ctx.strokePath()

        case "t.square":
            // Crisp, airy Feishu-grade serif T — ZERO muddy background box!
            ctx.setLineWidth(1.55)
            ctx.move(to: CGPoint(x: 4.2, y: 6.2))
            ctx.addLine(to: CGPoint(x: 4.2, y: 3.8))
            ctx.addLine(to: CGPoint(x: 15.8, y: 3.8))
            ctx.addLine(to: CGPoint(x: 15.8, y: 6.2))
            ctx.move(to: CGPoint(x: 10.0, y: 3.8))
            ctx.addLine(to: CGPoint(x: 10.0, y: 16.2))
            ctx.move(to: CGPoint(x: 7.2, y: 16.2))
            ctx.addLine(to: CGPoint(x: 12.8, y: 16.2))
            ctx.strokePath()

        case "number.circle":
            // Crisp duotone step circle with clean optical "1"
            let r = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)
            ctx.move(to: CGPoint(x: 8.5, y: 7.8))
            ctx.addLine(to: CGPoint(x: 10.3, y: 6.2))
            ctx.addLine(to: CGPoint(x: 10.3, y: 13.6))
            ctx.move(to: CGPoint(x: 8.4, y: 13.6))
            ctx.addLine(to: CGPoint(x: 12.2, y: 13.6))
            ctx.strokePath()

        case "squareshape.split.3x3":
            // Ultra-crisp, breathable Mosaic icon (Feishu clarity — zero muddy interior fill!)
            let outer = CGPath(roundedRect: CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5),
                               cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            ctx.addPath(outer); ctx.strokePath()
            // 4 crisp alternating duotone/solid mosaic tiles with generous spacing
            let tiles: [(CGFloat, CGFloat, CGFloat)] = [
                (5.2, 5.2, 0.85), (10.8, 5.2, 0.22),
                (5.2, 10.8, 0.22), (10.8, 10.8, 0.85)
            ]
            for (tx, ty, alpha) in tiles {
                ctx.setFillColor(primary.withAlphaComponent(alpha).cgColor)
                ctx.addPath(CGPath(roundedRect: CGRect(x: tx, y: ty, width: 4.0, height: 4.0),
                                   cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
                ctx.fillPath()
            }

        case "rectangle.inset.filled":
            let outer = CGPath(roundedRect: CGRect(x: 2.75, y: 3.75, width: 14.5, height: 12.5),
                               cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(outer); ctx.strokePath()
            ctx.setFillColor(primary.withAlphaComponent(0.72).cgColor)
            let inner = CGPath(roundedRect: CGRect(x: 5.5, y: 6.5, width: 9.0, height: 7.0),
                               cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.addPath(inner); ctx.fillPath()

        case "highlighter":
            // Clean broad highlighter chisel marker + soft bottom glow line
            ctx.setFillColor(primary.withAlphaComponent(0.24).cgColor)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 3.0, y: 15.0, width: 14.0, height: 2.4),
                               cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
            ctx.fillPath()
            let pen = CGMutablePath()
            pen.move(to: CGPoint(x: 5.8, y: 13.6))
            pen.addLine(to: CGPoint(x: 7.0, y: 9.8))
            pen.addLine(to: CGPoint(x: 13.0, y: 3.8))
            pen.addLine(to: CGPoint(x: 16.4, y: 7.2))
            pen.addLine(to: CGPoint(x: 10.4, y: 13.2))
            pen.closeSubpath()
            ctx.setFillColor(secondary.cgColor)
            ctx.addPath(pen); ctx.fillPath()
            ctx.addPath(pen); ctx.strokePath()

        case "pin":
            // Crisp 45° angled pushpin
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 11.8, y: 3.2))
            head.addLine(to: CGPoint(x: 16.8, y: 8.2))
            head.addLine(to: CGPoint(x: 14.6, y: 9.6))
            head.addLine(to: CGPoint(x: 12.2, y: 12.0))
            head.addLine(to: CGPoint(x: 12.8, y: 14.2))
            head.addLine(to: CGPoint(x: 5.8, y: 7.2))
            head.addLine(to: CGPoint(x: 8.0, y: 7.8))
            head.addLine(to: CGPoint(x: 10.4, y: 5.4))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 9.2, y: 10.8))
            ctx.addLine(to: CGPoint(x: 3.8, y: 16.2))
            ctx.strokePath()

        case "text.viewfinder":
            drawCorners(in: ctx, inset: 2.8, len: 3.6)
            ctx.move(to: CGPoint(x: 6.5, y: 8.0)); ctx.addLine(to: CGPoint(x: 13.5, y: 8.0))
            ctx.move(to: CGPoint(x: 6.5, y: 12.0)); ctx.addLine(to: CGPoint(x: 11.5, y: 12.0))
            ctx.strokePath()

        case "record.circle":
            let outer = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5)
            ctx.fillEllipse(in: outer)
            ctx.strokeEllipse(in: outer)
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 7.0, y: 7.0, width: 6.0, height: 6.0))

        case "arrow.uturn.backward":
            ctx.move(to: CGPoint(x: 7.2, y: 4.6))
            ctx.addLine(to: CGPoint(x: 3.8, y: 7.8))
            ctx.addLine(to: CGPoint(x: 7.2, y: 11.0))
            ctx.move(to: CGPoint(x: 4.2, y: 7.8))
            ctx.addLine(to: CGPoint(x: 12.4, y: 7.8))
            ctx.addArc(center: CGPoint(x: 12.4, y: 11.8), radius: 4.0,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            ctx.addLine(to: CGPoint(x: 7.4, y: 15.8))
            ctx.strokePath()

        case "arrow.uturn.forward":
            ctx.move(to: CGPoint(x: 12.8, y: 4.6))
            ctx.addLine(to: CGPoint(x: 16.2, y: 7.8))
            ctx.addLine(to: CGPoint(x: 12.8, y: 11.0))
            ctx.move(to: CGPoint(x: 15.8, y: 7.8))
            ctx.addLine(to: CGPoint(x: 7.6, y: 7.8))
            ctx.addArc(center: CGPoint(x: 7.6, y: 11.8), radius: 4.0,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            ctx.addLine(to: CGPoint(x: 12.6, y: 15.8))
            ctx.strokePath()

        case "arrow.down.to.line", "square.and.arrow.down":
            let tray = CGPath(roundedRect: CGRect(x: 3.2, y: 12.6, width: 13.6, height: 4.2),
                              cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
            ctx.addPath(tray); ctx.fillPath()
            ctx.move(to: CGPoint(x: 3.4, y: 13.2))
            ctx.addLine(to: CGPoint(x: 3.4, y: 15.4))
            ctx.addArc(tangent1End: CGPoint(x: 3.4, y: 16.8), tangent2End: CGPoint(x: 4.8, y: 16.8), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 15.2, y: 16.8))
            ctx.addArc(tangent1End: CGPoint(x: 16.6, y: 16.8), tangent2End: CGPoint(x: 16.6, y: 15.4), radius: 1.4)
            ctx.addLine(to: CGPoint(x: 16.6, y: 13.2))
            ctx.move(to: CGPoint(x: 10.0, y: 3.2))
            ctx.addLine(to: CGPoint(x: 10.0, y: 12.6))
            ctx.move(to: CGPoint(x: 6.6, y: 9.4))
            ctx.addLine(to: CGPoint(x: 10.0, y: 12.8))
            ctx.addLine(to: CGPoint(x: 13.4, y: 9.4))
            ctx.strokePath()

        case "viewfinder":
            let inner = CGPath(roundedRect: CGRect(x: 5.5, y: 5.5, width: 9.0, height: 9.0),
                               cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
            ctx.addPath(inner); ctx.fillPath()
            drawCorners(in: ctx, inset: 2.8, len: 4.0)
            ctx.strokePath()

        case "macwindow":
            let win = CGPath(roundedRect: CGRect(x: 2.5, y: 3.8, width: 15.0, height: 12.4),
                             cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(win); ctx.fillPath()
            ctx.addPath(win); ctx.strokePath()
            ctx.move(to: CGPoint(x: 2.6, y: 7.5)); ctx.addLine(to: CGPoint(x: 17.4, y: 7.5))
            ctx.strokePath()

        case "display":
            let screen = CGPath(roundedRect: CGRect(x: 2.4, y: 3.2, width: 15.2, height: 10.4),
                                cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(screen); ctx.fillPath()
            ctx.addPath(screen); ctx.strokePath()
            ctx.move(to: CGPoint(x: 6.8, y: 16.6)); ctx.addLine(to: CGPoint(x: 13.2, y: 16.6))
            ctx.move(to: CGPoint(x: 10.0, y: 13.6)); ctx.addLine(to: CGPoint(x: 10.0, y: 16.6))
            ctx.strokePath()

        case "arrow.up.and.down.text.horizontal":
            let doc = CGPath(roundedRect: CGRect(x: 8.8, y: 3.8, width: 8.4, height: 12.4),
                             cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
            ctx.addPath(doc); ctx.fillPath()
            ctx.move(to: CGPoint(x: 5.2, y: 3.8)); ctx.addLine(to: CGPoint(x: 5.2, y: 16.2))
            ctx.move(to: CGPoint(x: 3.2, y: 6.0)); ctx.addLine(to: CGPoint(x: 5.2, y: 3.8)); ctx.addLine(to: CGPoint(x: 7.2, y: 6.0))
            ctx.move(to: CGPoint(x: 3.2, y: 14.0)); ctx.addLine(to: CGPoint(x: 5.2, y: 16.2)); ctx.addLine(to: CGPoint(x: 7.2, y: 14.0))
            ctx.move(to: CGPoint(x: 10.6, y: 7.2)); ctx.addLine(to: CGPoint(x: 15.4, y: 7.2))
            ctx.move(to: CGPoint(x: 10.6, y: 10.0)); ctx.addLine(to: CGPoint(x: 15.4, y: 10.0))
            ctx.move(to: CGPoint(x: 10.6, y: 12.8)); ctx.addLine(to: CGPoint(x: 13.8, y: 12.8))
            ctx.strokePath()

        case "crop":
            let area = CGPath(roundedRect: CGRect(x: 5.8, y: 5.8, width: 8.4, height: 8.4),
                              cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.addPath(area); ctx.fillPath()
            ctx.move(to: CGPoint(x: 5.8, y: 2.8))
            ctx.addLine(to: CGPoint(x: 5.8, y: 14.2))
            ctx.addLine(to: CGPoint(x: 17.2, y: 14.2))
            ctx.move(to: CGPoint(x: 2.8, y: 5.8))
            ctx.addLine(to: CGPoint(x: 14.2, y: 5.8))
            ctx.addLine(to: CGPoint(x: 14.2, y: 17.2))
            ctx.strokePath()

        case "folder":
            let folder = CGMutablePath()
            folder.move(to: CGPoint(x: 2.6, y: 5.6))
            folder.addArc(tangent1End: CGPoint(x: 2.6, y: 4.2), tangent2End: CGPoint(x: 4.2, y: 4.2), radius: 1.5)
            folder.addLine(to: CGPoint(x: 7.8, y: 4.2))
            folder.addLine(to: CGPoint(x: 9.6, y: 6.2))
            folder.addLine(to: CGPoint(x: 15.8, y: 6.2))
            folder.addArc(tangent1End: CGPoint(x: 17.4, y: 6.2), tangent2End: CGPoint(x: 17.4, y: 7.8), radius: 1.5)
            folder.addLine(to: CGPoint(x: 17.4, y: 14.4))
            folder.addArc(tangent1End: CGPoint(x: 17.4, y: 16.0), tangent2End: CGPoint(x: 15.8, y: 16.0), radius: 1.5)
            folder.addLine(to: CGPoint(x: 4.2, y: 16.0))
            folder.addArc(tangent1End: CGPoint(x: 2.6, y: 16.0), tangent2End: CGPoint(x: 2.6, y: 14.4), radius: 1.5)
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

        case "paintpalette":
            let ring = CGRect(x: 2.75, y: 2.75, width: 14.5, height: 14.5)
            ctx.fillEllipse(in: ring)
            ctx.strokeEllipse(in: ring)
            ctx.setFillColor(primary.cgColor)
            for pt in [CGPoint(x: 7.2, y: 7.6), CGPoint(x: 12.6, y: 7.4), CGPoint(x: 7.6, y: 12.6)] {
                ctx.fillEllipse(in: CGRect(x: pt.x - 1.2, y: pt.y - 1.2, width: 2.4, height: 2.4))
            }
            ctx.fillEllipse(in: CGRect(x: 11.4, y: 11.4, width: 2.6, height: 2.6))

        case "trash":
            let bin = CGPath(roundedRect: CGRect(x: 5.2, y: 6.2, width: 9.6, height: 10.4),
                             cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
            ctx.addPath(bin); ctx.fillPath()
            ctx.addPath(bin); ctx.strokePath()
            ctx.move(to: CGPoint(x: 3.6, y: 6.2)); ctx.addLine(to: CGPoint(x: 16.4, y: 6.2))
            ctx.move(to: CGPoint(x: 7.8, y: 6.2)); ctx.addLine(to: CGPoint(x: 7.8, y: 4.0))
            ctx.addLine(to: CGPoint(x: 12.2, y: 4.0)); ctx.addLine(to: CGPoint(x: 12.2, y: 6.2))
            ctx.move(to: CGPoint(x: 8.4, y: 9.2)); ctx.addLine(to: CGPoint(x: 8.4, y: 13.4))
            ctx.move(to: CGPoint(x: 11.6, y: 9.2)); ctx.addLine(to: CGPoint(x: 11.6, y: 13.4))
            ctx.strokePath()

        case "xmark":
            ctx.setLineWidth(1.6)
            ctx.move(to: CGPoint(x: 5.5, y: 5.5)); ctx.addLine(to: CGPoint(x: 14.5, y: 14.5))
            ctx.move(to: CGPoint(x: 14.5, y: 5.5)); ctx.addLine(to: CGPoint(x: 5.5, y: 14.5))
            ctx.strokePath()

        case "checkmark":
            ctx.setLineWidth(2.0)
            ctx.move(to: CGPoint(x: 4.4, y: 10.4))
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

    private static func drawCorners(in ctx: CGContext, inset: CGFloat, len: CGFloat) {
        let a = inset, b = 20.0 - inset
        ctx.move(to: CGPoint(x: a, y: a + len)); ctx.addLine(to: CGPoint(x: a, y: a)); ctx.addLine(to: CGPoint(x: a + len, y: a))
        ctx.move(to: CGPoint(x: b - len, y: a)); ctx.addLine(to: CGPoint(x: b, y: a)); ctx.addLine(to: CGPoint(x: b, y: a + len))
        ctx.move(to: CGPoint(x: a, y: b - len)); ctx.addLine(to: CGPoint(x: a, y: b)); ctx.addLine(to: CGPoint(x: a + len, y: b))
        ctx.move(to: CGPoint(x: b - len, y: b)); ctx.addLine(to: CGPoint(x: b, y: b)); ctx.addLine(to: CGPoint(x: b, y: b - len))
    }
}
