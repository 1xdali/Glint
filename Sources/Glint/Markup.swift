import AppKit

enum MarkTool: String, CaseIterable {
    case rectangle = "r", ellipse = "o", line = "l", arrow = "a", pen = "p"
    case text = "t", number = "n", mosaic = "m", cover = "b", highlight = "h"

    var title: String {
        switch self {
        case .rectangle: return "矩形"
        case .ellipse: return "椭圆"
        case .line: return "直线"
        case .arrow: return "箭头"
        case .pen: return "画笔"
        case .text: return "文字"
        case .number: return "序号标签"
        case .mosaic: return "马赛克"
        case .cover: return "遮挡"
        case .highlight: return "高亮"
        }
    }

    var icon: String {
        switch self {
        case .rectangle: return "square"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .text: return "t.square"
        case .number: return "number.circle"
        case .mosaic: return "squareshape.split.3x3"
        case .cover: return "rectangle.inset.filled"
        case .highlight: return "highlighter"
        }
    }

    var hasColor: Bool { self != .mosaic }
    var hasWidth: Bool { self != .cover && self != .highlight }

    var defaultColor: NSColor {
        switch self {
        case .cover: return NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1)
        case .highlight: return NSColor(srgbRed: 1, green: 0.84, blue: 0.16, alpha: 1)
        default: return NSColor(srgbRed: 0.96, green: 0.29, blue: 0.27, alpha: 1)
        }
    }

    static func textFontSize(for width: CGFloat) -> CGFloat {
        width < 2.2 ? 14 : width > 4.5 ? 25 : 19
    }
}

struct Mark {
    let tool: MarkTool
    var points: [CGPoint]
    let color: NSColor
    let width: CGFloat
    var label = ""

    var boundingBox: CGRect {
        guard let first = points.first else { return .zero }
        switch tool {
        case .number:
            let d = max(24, 20 + width * 2.8)
            return CGRect(x: first.x - d / 2, y: first.y - d / 2, width: d, height: d)
        case .text:
            let font = NSFont.systemFont(ofSize: MarkTool.textFontSize(for: width), weight: .semibold)
            let size = (label as NSString).size(withAttributes: [.font: font])
            return CGRect(x: first.x - 4, y: first.y - 2, width: max(24, size.width + 8), height: max(20, size.height + 4))
        default:
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points.dropFirst() {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let pad = max(6, width * 2)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -pad, dy: -pad)
        }
    }

    func hitTest(_ point: CGPoint) -> Bool {
        guard let start = points.first, let end = points.last else { return false }
        let tol = max(8, width * 2.5)
        switch tool {
        case .number, .text, .cover, .highlight, .mosaic:
            return boundingBox.insetBy(dx: -4, dy: -4).contains(point)
        case .rectangle:
            let r = spanning(start, end)
            return r.insetBy(dx: -tol, dy: -tol).contains(point) && !r.insetBy(dx: tol, dy: tol).contains(point)
        case .ellipse:
            let r = spanning(start, end)
            guard r.width > 2, r.height > 2 else { return false }
            let dx = (point.x - r.midX) / (r.width / 2)
            let dy = (point.y - r.midY) / (r.height / 2)
            let dist = hypot(dx, dy)
            return abs(dist - 1) <= tol / max(10, min(r.width, r.height) / 2)
        case .line, .arrow:
            return distanceToSegment(point, start, end) <= tol
        case .pen:
            guard points.count > 1 else { return hypot(point.x - start.x, point.y - start.y) <= tol }
            for i in 0..<(points.count - 1) {
                if distanceToSegment(point, points[i], points[i + 1]) <= tol { return true }
            }
            return false
        }
    }

    func translated(by delta: CGPoint) -> Mark {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) }
        return copy
    }

    func draw(in context: CGContext, sources: [ScreenFrame]) {
        guard let start = points.first, let end = points.last else { return }
        let rect = spanning(start, end)
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch tool {
        case .rectangle:
            let r = min(4, min(rect.width, rect.height) * 0.15)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
            context.strokePath()
        case .ellipse:
            context.strokeEllipse(in: rect)
        case .line:
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        case .arrow:
            drawTaperedArrow(from: start, to: end, width: width, color: color, in: context)
        case .pen:
            if points.allSatisfy({ $0 == start }) {
                context.fillEllipse(in: CGRect(x: start.x - width / 2, y: start.y - width / 2,
                                               width: width, height: width))
            } else if points.count < 3 {
                context.move(to: start)
                for point in points.dropFirst() { context.addLine(to: point) }
                context.strokePath()
            } else {
                context.move(to: start)
                for i in 1..<(points.count - 1) {
                    let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2,
                                      y: (points[i].y + points[i + 1].y) / 2)
                    context.addQuadCurve(to: mid, control: points[i])
                }
                context.addLine(to: end)
                context.strokePath()
            }
        case .cover:
            context.fill(rect)
        case .highlight:
            // Multiply blend preserves crisp black text underneath like a real highlighter marker
            context.setBlendMode(.multiply)
            context.setAlpha(0.52)
            let r = min(5, min(rect.width, rect.height) * 0.25)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
            context.fillPath()
        case .mosaic:
            guard rect.width > 0, rect.height > 0 else { return }
            let block: CGFloat = width < 2.2 ? 9 : width > 4.5 ? 22 : 14
            let w = max(1, Int(rect.width / block)), h = max(1, Int(rect.height / block))
            guard let sample = makeBitmap(width: w, height: h) else { return }
            sample.translateBy(x: 0, y: CGFloat(h))
            sample.scaleBy(x: CGFloat(w) / rect.width, y: -CGFloat(h) / rect.height)
            sample.translateBy(x: -rect.minX, y: -rect.minY)
            sample.interpolationQuality = .medium
            for source in sources where source.rect.intersects(rect) {
                drawTopDown(source.image, in: sample, rect: source.rect)
            }
            guard let image = sample.makeImage() else { return }
            context.interpolationQuality = .none
            drawTopDown(image, in: context, rect: rect)
        case .text, .number:
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            defer { NSGraphicsContext.restoreGraphicsState() }
            if tool == .number {
                let diameter = max(24, 20 + width * 2.8)
                let circle = CGRect(x: start.x - diameter / 2, y: start.y - diameter / 2,
                                    width: diameter, height: diameter)
                context.saveGState()
                context.setShadow(offset: CGSize(width: 0, height: 2), blur: 5,
                                  color: NSColor.black.withAlphaComponent(0.32).cgColor)
                context.fillEllipse(in: circle)
                context.restoreGState()
                context.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
                context.setLineWidth(1.8)
                context.strokeEllipse(in: circle.insetBy(dx: 0.9, dy: 0.9))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: diameter * 0.52, weight: .bold),
                    .foregroundColor: NSColor.white
                ]
                let size = (label as NSString).size(withAttributes: attrs)
                (label as NSString).draw(at: CGPoint(x: start.x - size.width / 2, y: start.y - size.height / 2),
                                         withAttributes: attrs)
            } else {
                let shadow = NSShadow()
                shadow.shadowOffset = CGSize(width: 0, height: -1)
                shadow.shadowBlurRadius = 3
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
                (label as NSString).draw(at: start, withAttributes: [
                    .font: NSFont.systemFont(ofSize: MarkTool.textFontSize(for: width), weight: .semibold),
                    .foregroundColor: color,
                    .shadow: shadow
                ])
            }
        }
    }
}

private func drawTaperedArrow(from start: CGPoint, to end: CGPoint, width: CGFloat,
                              color: NSColor, in context: CGContext) {
    let dx = end.x - start.x, dy = end.y - start.y
    let length = hypot(dx, dy)
    guard length > 1 else { return }
    let angle = atan2(dy, dx)
    let ux = cos(angle), uy = sin(angle)
    let px = -uy, py = ux

    let headLength = min(length * 0.55, max(13, width * 4.4))
    let headHalfW = headLength * 0.44
    let neckHalfW = max(1.1, width * 0.52)
    let tailHalfW = max(0.7, width * 0.24)
    let notchBack = headLength * 0.78

    let neck = CGPoint(x: end.x - ux * notchBack, y: end.y - uy * notchBack)
    let leftWing = CGPoint(x: end.x - ux * headLength + px * headHalfW,
                           y: end.y - uy * headLength + py * headHalfW)
    let rightWing = CGPoint(x: end.x - ux * headLength - px * headHalfW,
                            y: end.y - uy * headLength - py * headHalfW)

    let path = CGMutablePath()
    path.move(to: CGPoint(x: start.x + px * tailHalfW, y: start.y + py * tailHalfW))
    path.addLine(to: CGPoint(x: neck.x + px * neckHalfW, y: neck.y + py * neckHalfW))
    path.addLine(to: leftWing)
    path.addLine(to: end)
    path.addLine(to: rightWing)
    path.addLine(to: CGPoint(x: neck.x - px * neckHalfW, y: neck.y - py * neckHalfW))
    path.addLine(to: CGPoint(x: start.x - px * tailHalfW, y: start.y - py * tailHalfW))
    path.closeSubpath()

    context.setFillColor(color.cgColor)
    context.addPath(path)
    context.fillPath()
}

private func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let lenSq = dx * dx + dy * dy
    if lenSq < 0.0001 { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

func drawMarks(_ marks: [Mark], in context: CGContext, sources: [ScreenFrame]) {
    // Opaque redactions remain opaque even when later effects sample the source image.
    for mark in marks where mark.tool != .cover { mark.draw(in: context, sources: sources) }
    for mark in marks where mark.tool == .cover { mark.draw(in: context, sources: sources) }
}
