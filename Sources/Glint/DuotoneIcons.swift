import AppKit

/// Refined Phosphor-style Duotone icon system built on a 24×24 optical grid:
/// generous optical fill (~16–18px out of 24px), crisp 1.75pt strokes, and clean intentional duotone layers.
enum DuotoneIcons {
    static func draw(_ name: String, in rect: CGRect, primary: NSColor, secondaryAlpha: CGFloat = 0.20) -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        let secondary = primary.withAlphaComponent(secondaryAlpha)

        ctx.saveGState()
        // Standard 24×24 top-down Phosphor optical grid
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: side / 24.0, y: side / 24.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.75)
        ctx.setStrokeColor(primary.cgColor)
        ctx.setFillColor(secondary.cgColor)

        switch name {
        case "square":
            let r = CGRect(x: 3.5, y: 4.5, width: 17.0, height: 15.0)
            let p = CGPath(roundedRect: r, cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.addPath(p); ctx.fillPath()
            ctx.addPath(p); ctx.strokePath()

        case "circle":
            let r = CGRect(x: 3.5, y: 3.5, width: 17.0, height: 17.0)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)

        case "line.diagonal":
            // Crisp diagonal segment with clean duotone circular endpoints
            let p1 = CGPoint(x: 5.5, y: 18.5)
            let p2 = CGPoint(x: 18.5, y: 5.5)
            ctx.move(to: CGPoint(x: 7.3, y: 16.7))
            ctx.addLine(to: CGPoint(x: 16.7, y: 7.3))
            ctx.strokePath()
            for pt in [p1, p2] {
                let dot = CGRect(x: pt.x - 2.3, y: pt.y - 2.3, width: 4.6, height: 4.6)
                ctx.fillEllipse(in: dot)
                ctx.strokeEllipse(in: dot)
            }

        case "arrow.up.right":
            // Confident duotone filled arrowhead + clean diagonal shaft
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 19.2, y: 4.8))
            head.addLine(to: CGPoint(x: 10.6, y: 5.6))
            head.addLine(to: CGPoint(x: 18.4, y: 13.4))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 4.8, y: 19.2))
            ctx.addLine(to: CGPoint(x: 14.5, y: 9.5))
            ctx.strokePath()

        case "pencil.tip":
            // Sleek elongated Phosphor pencil spanning full 24×24 diagonal
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 4.2, y: 19.8))
            body.addLine(to: CGPoint(x: 5.5, y: 14.5))
            body.addLine(to: CGPoint(x: 15.6, y: 4.4))
            body.addArc(tangent1End: CGPoint(x: 17.4, y: 2.6), tangent2End: CGPoint(x: 19.6, y: 4.8), radius: 1.8)
            body.addLine(to: CGPoint(x: 19.6, y: 4.8))
            body.addArc(tangent1End: CGPoint(x: 21.4, y: 6.6), tangent2End: CGPoint(x: 19.6, y: 8.4), radius: 1.8)
            body.addLine(to: CGPoint(x: 9.5, y: 18.5))
            body.closeSubpath()
            ctx.addPath(body); ctx.fillPath()
            ctx.addPath(body); ctx.strokePath()
            ctx.move(to: CGPoint(x: 13.4, y: 6.6))
            ctx.addLine(to: CGPoint(x: 17.4, y: 10.6))
            ctx.strokePath()

        case "t.square":
            // Subtle duotone rounded square backdrop + generous crisp serif T
            let bg = CGPath(roundedRect: CGRect(x: 3.5, y: 3.5, width: 17.0, height: 17.0),
                            cornerWidth: 4.0, cornerHeight: 4.0, transform: nil)
            ctx.addPath(bg); ctx.fillPath()
            ctx.setLineWidth(1.85)
            ctx.move(to: CGPoint(x: 6.2, y: 8.2))
            ctx.addLine(to: CGPoint(x: 6.2, y: 5.8))
            ctx.addLine(to: CGPoint(x: 17.8, y: 5.8))
            ctx.addLine(to: CGPoint(x: 17.8, y: 8.2))
            ctx.move(to: CGPoint(x: 12.0, y: 5.8))
            ctx.addLine(to: CGPoint(x: 12.0, y: 18.4))
            ctx.move(to: CGPoint(x: 9.2, y: 18.4))
            ctx.addLine(to: CGPoint(x: 14.8, y: 18.4))
            ctx.strokePath()

        case "number.circle":
            // Generous duotone step badge with crisp centered numeral 1
            let r = CGRect(x: 3.2, y: 3.2, width: 17.6, height: 17.6)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)
            ctx.setLineWidth(1.85)
            ctx.move(to: CGPoint(x: 10.2, y: 9.5))
            ctx.addLine(to: CGPoint(x: 12.4, y: 7.6))
            ctx.addLine(to: CGPoint(x: 12.4, y: 16.4))
            ctx.move(to: CGPoint(x: 10.2, y: 16.4))
            ctx.addLine(to: CGPoint(x: 14.6, y: 16.4))
            ctx.strokePath()

        case "squareshape.split.3x3":
            // Clean 3×3 pixel mosaic with crisp alternating solid/duotone tiles
            let outer = CGPath(roundedRect: CGRect(x: 3.5, y: 3.5, width: 17.0, height: 17.0),
                               cornerWidth: 3.2, cornerHeight: 3.2, transform: nil)
            ctx.addPath(outer); ctx.fillPath()
            let cell: CGFloat = 5.0
            ctx.setFillColor(primary.withAlphaComponent(0.82).cgColor)
            for row in 0..<3 {
                for col in 0..<3 where (row + col).isMultiple(of: 2) {
                    let cx = 4.5 + CGFloat(col) * cell
                    let cy = 4.5 + CGFloat(row) * cell
                    ctx.addPath(CGPath(roundedRect: CGRect(x: cx, y: cy, width: 4.2, height: 4.2),
                                       cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
                    ctx.fillPath()
                }
            }
            ctx.addPath(outer); ctx.strokePath()

        case "rectangle.inset.filled":
            // Clean opaque redaction block icon
            let outer = CGPath(roundedRect: CGRect(x: 3.2, y: 4.5, width: 17.6, height: 15.0),
                               cornerWidth: 3.2, cornerHeight: 3.2, transform: nil)
            ctx.addPath(outer); ctx.fillPath()
            ctx.addPath(outer); ctx.strokePath()
            ctx.setFillColor(primary.withAlphaComponent(0.82).cgColor)
            let inner = CGPath(roundedRect: CGRect(x: 6.6, y: 7.9, width: 10.8, height: 8.2),
                               cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
            ctx.addPath(inner); ctx.fillPath()

        case "highlighter":
            // Distinct broad chisel-tip highlighter marker + luminous swipe bar below
            let swipe = CGPath(roundedRect: CGRect(x: 3.5, y: 17.2, width: 17.0, height: 3.4),
                               cornerWidth: 1.7, cornerHeight: 1.7, transform: nil)
            ctx.setFillColor(primary.withAlphaComponent(0.30).cgColor)
            ctx.addPath(swipe); ctx.fillPath()
            let marker = CGMutablePath()
            marker.move(to: CGPoint(x: 7.2, y: 15.2))
            marker.addLine(to: CGPoint(x: 8.4, y: 11.4))
            marker.addLine(to: CGPoint(x: 15.2, y: 4.6))
            marker.addLine(to: CGPoint(x: 19.6, y: 9.0))
            marker.addLine(to: CGPoint(x: 12.8, y: 15.8))
            marker.addLine(to: CGPoint(x: 9.4, y: 16.4))
            marker.closeSubpath()
            ctx.setFillColor(secondary.cgColor)
            ctx.addPath(marker); ctx.fillPath()
            ctx.addPath(marker); ctx.strokePath()
            ctx.move(to: CGPoint(x: 8.4, y: 11.4))
            ctx.addLine(to: CGPoint(x: 12.8, y: 15.8))
            ctx.strokePath()

        case "pin":
            // Sleek 45° angled Phosphor PushPin
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 14.2, y: 4.0))
            body.addLine(to: CGPoint(x: 20.0, y: 9.8))
            body.addLine(to: CGPoint(x: 17.6, y: 11.4))
            body.addLine(to: CGPoint(x: 14.6, y: 14.4))
            body.addLine(to: CGPoint(x: 15.4, y: 16.8))
            body.addLine(to: CGPoint(x: 7.2, y: 8.6))
            body.addLine(to: CGPoint(x: 9.6, y: 9.4))
            body.addLine(to: CGPoint(x: 12.6, y: 6.4))
            body.closeSubpath()
            ctx.addPath(body); ctx.fillPath()
            ctx.addPath(body); ctx.strokePath()
            ctx.move(to: CGPoint(x: 11.0, y: 13.0))
            ctx.addLine(to: CGPoint(x: 4.6, y: 19.4))
            ctx.strokePath()

        case "text.viewfinder":
            let inner = CGPath(roundedRect: CGRect(x: 6.2, y: 6.2, width: 11.6, height: 11.6),
                               cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(inner); ctx.fillPath()
            drawCorners(in: ctx, inset: 3.5, len: 4.4)
            ctx.move(to: CGPoint(x: 8.2, y: 10.0)); ctx.addLine(to: CGPoint(x: 15.8, y: 10.0))
            ctx.move(to: CGPoint(x: 8.2, y: 14.0)); ctx.addLine(to: CGPoint(x: 13.6, y: 14.0))
            ctx.strokePath()

        case "record.circle":
            let outer = CGRect(x: 3.2, y: 3.2, width: 17.6, height: 17.6)
            ctx.fillEllipse(in: outer)
            ctx.strokeEllipse(in: outer)
            ctx.setFillColor(primary.cgColor)
            ctx.fillEllipse(in: CGRect(x: 8.2, y: 8.2, width: 7.6, height: 7.6))

        case "arrow.uturn.backward":
            // Clean Phosphor curved undo arrow with duotone filled triangular arrowhead (no awkward bean blob!)
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 4.2, y: 9.0))
            head.addLine(to: CGPoint(x: 9.0, y: 5.0))
            head.addLine(to: CGPoint(x: 9.0, y: 13.0))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 9.0, y: 9.0))
            ctx.addLine(to: CGPoint(x: 14.8, y: 9.0))
            ctx.addArc(center: CGPoint(x: 14.8, y: 13.6), radius: 4.6,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            ctx.addLine(to: CGPoint(x: 8.4, y: 18.2))
            ctx.strokePath()

        case "arrow.uturn.forward":
            let head = CGMutablePath()
            head.move(to: CGPoint(x: 19.8, y: 9.0))
            head.addLine(to: CGPoint(x: 15.0, y: 5.0))
            head.addLine(to: CGPoint(x: 15.0, y: 13.0))
            head.closeSubpath()
            ctx.addPath(head); ctx.fillPath()
            ctx.addPath(head); ctx.strokePath()
            ctx.move(to: CGPoint(x: 15.0, y: 9.0))
            ctx.addLine(to: CGPoint(x: 9.2, y: 9.0))
            ctx.addArc(center: CGPoint(x: 9.2, y: 13.6), radius: 4.6,
                       startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            ctx.addLine(to: CGPoint(x: 15.6, y: 18.2))
            ctx.strokePath()

        case "arrow.down.to.line", "square.and.arrow.down":
            let tray = CGPath(roundedRect: CGRect(x: 3.6, y: 14.6, width: 16.8, height: 5.4),
                              cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(tray); ctx.fillPath()
            ctx.move(to: CGPoint(x: 3.8, y: 15.4))
            ctx.addLine(to: CGPoint(x: 3.8, y: 18.2))
            ctx.addArc(tangent1End: CGPoint(x: 3.8, y: 20.0), tangent2End: CGPoint(x: 5.6, y: 20.0), radius: 1.8)
            ctx.addLine(to: CGPoint(x: 18.4, y: 20.0))
            ctx.addArc(tangent1End: CGPoint(x: 20.2, y: 20.0), tangent2End: CGPoint(x: 20.2, y: 18.2), radius: 1.8)
            ctx.addLine(to: CGPoint(x: 20.2, y: 15.4))
            ctx.move(to: CGPoint(x: 12.0, y: 3.8))
            ctx.addLine(to: CGPoint(x: 12.0, y: 14.8))
            ctx.move(to: CGPoint(x: 8.0, y: 11.2))
            ctx.addLine(to: CGPoint(x: 12.0, y: 15.2))
            ctx.addLine(to: CGPoint(x: 16.0, y: 11.2))
            ctx.strokePath()

        case "viewfinder":
            let inner = CGPath(roundedRect: CGRect(x: 6.4, y: 6.4, width: 11.2, height: 11.2),
                               cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(inner); ctx.fillPath()
            drawCorners(in: ctx, inset: 3.4, len: 4.8)
            ctx.strokePath()

        case "macwindow":
            let win = CGPath(roundedRect: CGRect(x: 3.0, y: 4.4, width: 18.0, height: 15.2),
                             cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.addPath(win); ctx.fillPath()
            ctx.addPath(win); ctx.strokePath()
            ctx.move(to: CGPoint(x: 3.2, y: 9.0)); ctx.addLine(to: CGPoint(x: 20.8, y: 9.0))
            ctx.strokePath()

        case "display":
            let screen = CGPath(roundedRect: CGRect(x: 2.8, y: 3.8, width: 18.4, height: 12.6),
                                cornerWidth: 2.8, cornerHeight: 2.8, transform: nil)
            ctx.addPath(screen); ctx.fillPath()
            ctx.addPath(screen); ctx.strokePath()
            ctx.move(to: CGPoint(x: 8.2, y: 20.0)); ctx.addLine(to: CGPoint(x: 15.8, y: 20.0))
            ctx.move(to: CGPoint(x: 12.0, y: 16.4)); ctx.addLine(to: CGPoint(x: 12.0, y: 20.0))
            ctx.strokePath()

        case "arrow.up.and.down.text.horizontal":
            let doc = CGPath(roundedRect: CGRect(x: 10.2, y: 4.6, width: 10.2, height: 14.8),
                             cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(doc); ctx.fillPath()
            ctx.move(to: CGPoint(x: 6.2, y: 4.6)); ctx.addLine(to: CGPoint(x: 6.2, y: 19.4))
            ctx.move(to: CGPoint(x: 3.8, y: 7.2)); ctx.addLine(to: CGPoint(x: 6.2, y: 4.6)); ctx.addLine(to: CGPoint(x: 8.6, y: 7.2))
            ctx.move(to: CGPoint(x: 3.8, y: 16.8)); ctx.addLine(to: CGPoint(x: 6.2, y: 19.4)); ctx.addLine(to: CGPoint(x: 8.6, y: 16.8))
            ctx.move(to: CGPoint(x: 12.4, y: 8.6)); ctx.addLine(to: CGPoint(x: 18.4, y: 8.6))
            ctx.move(to: CGPoint(x: 12.4, y: 12.0)); ctx.addLine(to: CGPoint(x: 18.4, y: 12.0))
            ctx.move(to: CGPoint(x: 12.4, y: 15.4)); ctx.addLine(to: CGPoint(x: 16.4, y: 15.4))
            ctx.strokePath()

        case "crop":
            let area = CGPath(roundedRect: CGRect(x: 7.0, y: 7.0, width: 10.0, height: 10.0),
                              cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
            ctx.addPath(area); ctx.fillPath()
            ctx.move(to: CGPoint(x: 7.0, y: 3.4))
            ctx.addLine(to: CGPoint(x: 7.0, y: 17.0))
            ctx.addLine(to: CGPoint(x: 20.6, y: 17.0))
            ctx.move(to: CGPoint(x: 3.4, y: 7.0))
            ctx.addLine(to: CGPoint(x: 17.0, y: 7.0))
            ctx.addLine(to: CGPoint(x: 17.0, y: 20.6))
            ctx.strokePath()

        case "folder":
            let folder = CGMutablePath()
            folder.move(to: CGPoint(x: 3.0, y: 6.8))
            folder.addArc(tangent1End: CGPoint(x: 3.0, y: 5.0), tangent2End: CGPoint(x: 4.8, y: 5.0), radius: 1.8)
            folder.addLine(to: CGPoint(x: 9.2, y: 5.0))
            folder.addLine(to: CGPoint(x: 11.4, y: 7.4))
            folder.addLine(to: CGPoint(x: 19.2, y: 7.4))
            folder.addArc(tangent1End: CGPoint(x: 21.0, y: 7.4), tangent2End: CGPoint(x: 21.0, y: 9.2), radius: 1.8)
            folder.addLine(to: CGPoint(x: 21.0, y: 17.4))
            folder.addArc(tangent1End: CGPoint(x: 21.0, y: 19.2), tangent2End: CGPoint(x: 19.2, y: 19.2), radius: 1.8)
            folder.addLine(to: CGPoint(x: 4.8, y: 19.2))
            folder.addArc(tangent1End: CGPoint(x: 3.0, y: 19.2), tangent2End: CGPoint(x: 3.0, y: 17.4), radius: 1.8)
            folder.closeSubpath()
            ctx.addPath(folder); ctx.fillPath()
            ctx.addPath(folder); ctx.strokePath()

        case "doc.text":
            let doc = CGPath(roundedRect: CGRect(x: 5.0, y: 3.2, width: 14.0, height: 17.6),
                             cornerWidth: 2.6, cornerHeight: 2.6, transform: nil)
            ctx.addPath(doc); ctx.fillPath()
            ctx.addPath(doc); ctx.strokePath()
            ctx.move(to: CGPoint(x: 8.6, y: 9.0)); ctx.addLine(to: CGPoint(x: 15.4, y: 9.0))
            ctx.move(to: CGPoint(x: 8.6, y: 12.6)); ctx.addLine(to: CGPoint(x: 15.4, y: 12.6))
            ctx.move(to: CGPoint(x: 8.6, y: 16.0)); ctx.addLine(to: CGPoint(x: 12.6, y: 16.0))
            ctx.strokePath()

        case "power":
            ctx.fillEllipse(in: CGRect(x: 4.0, y: 4.4, width: 16.0, height: 16.0))
            ctx.addArc(center: CGPoint(x: 12.0, y: 12.8), radius: 7.4,
                       startAngle: -.pi * 0.28, endAngle: .pi * 1.28, clockwise: false)
            ctx.move(to: CGPoint(x: 12.0, y: 3.6))
            ctx.addLine(to: CGPoint(x: 12.0, y: 11.2))
            ctx.strokePath()

        case "trash":
            let bin = CGPath(roundedRect: CGRect(x: 6.2, y: 7.2, width: 11.6, height: 12.8),
                             cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(bin); ctx.fillPath()
            ctx.addPath(bin); ctx.strokePath()
            ctx.move(to: CGPoint(x: 4.2, y: 7.2)); ctx.addLine(to: CGPoint(x: 19.8, y: 7.2))
            ctx.move(to: CGPoint(x: 9.2, y: 7.2)); ctx.addLine(to: CGPoint(x: 9.2, y: 4.8))
            ctx.addLine(to: CGPoint(x: 14.8, y: 4.8)); ctx.addLine(to: CGPoint(x: 14.8, y: 7.2))
            ctx.move(to: CGPoint(x: 10.0, y: 11.0)); ctx.addLine(to: CGPoint(x: 10.0, y: 16.2))
            ctx.move(to: CGPoint(x: 14.0, y: 11.0)); ctx.addLine(to: CGPoint(x: 14.0, y: 16.2))
            ctx.strokePath()

        case "xmark":
            ctx.setLineWidth(1.9)
            ctx.move(to: CGPoint(x: 6.5, y: 6.5)); ctx.addLine(to: CGPoint(x: 17.5, y: 17.5))
            ctx.move(to: CGPoint(x: 17.5, y: 6.5)); ctx.addLine(to: CGPoint(x: 6.5, y: 17.5))
            ctx.strokePath()

        case "checkmark":
            ctx.setLineWidth(2.3)
            ctx.move(to: CGPoint(x: 5.2, y: 12.6))
            ctx.addLine(to: CGPoint(x: 10.0, y: 17.4))
            ctx.addLine(to: CGPoint(x: 18.8, y: 7.4))
            ctx.strokePath()

        default:
            ctx.restoreGState()
            return false
        }

        ctx.restoreGState()
        return true
    }

    private static func drawCorners(in ctx: CGContext, inset: CGFloat, len: CGFloat) {
        let a = inset, b = 24.0 - inset
        ctx.move(to: CGPoint(x: a, y: a + len)); ctx.addLine(to: CGPoint(x: a, y: a)); ctx.addLine(to: CGPoint(x: a + len, y: a))
        ctx.move(to: CGPoint(x: b - len, y: a)); ctx.addLine(to: CGPoint(x: b, y: a)); ctx.addLine(to: CGPoint(x: b, y: a + len))
        ctx.move(to: CGPoint(x: a, y: b - len)); ctx.addLine(to: CGPoint(x: a, y: b)); ctx.addLine(to: CGPoint(x: a + len, y: b))
        ctx.move(to: CGPoint(x: b - len, y: b)); ctx.addLine(to: CGPoint(x: b, y: b)); ctx.addLine(to: CGPoint(x: b, y: b - len))
    }
}
