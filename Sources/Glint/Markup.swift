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
    var hasWidth: Bool { self != .cover && self != .mosaic && self != .highlight }

    var defaultColor: NSColor {
        switch self {
        case .cover: return NSColor(srgbRed: 0.11, green: 0.12, blue: 0.16, alpha: 1)
        case .highlight: return NSColor(srgbRed: 1, green: 0.82, blue: 0.12, alpha: 1)
        default: return NSColor(srgbRed: 0.92, green: 0.23, blue: 0.32, alpha: 1)
        }
    }
}

struct Mark {
    let tool: MarkTool
    var points: [CGPoint]
    let color: NSColor
    let width: CGFloat
    var label = ""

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
        case .rectangle: context.stroke(rect)
        case .ellipse: context.strokeEllipse(in: rect)
        case .line, .arrow, .pen:
            context.move(to: start)
            for point in points.dropFirst() { context.addLine(to: point) }
            if tool == .arrow {
                let length = hypot(end.x - start.x, end.y - start.y)
                let angle = atan2(end.y - start.y, end.x - start.x)
                let head = min(length * 0.55, max(9, width * 4))
                for edge in [angle - .pi / 6, angle + .pi / 6] {
                    context.move(to: end)
                    context.addLine(to: CGPoint(x: end.x - cos(edge) * head, y: end.y - sin(edge) * head))
                }
            }
            if tool == .pen && points.allSatisfy({ $0 == start }) {
                context.fillEllipse(in: CGRect(x: start.x - width / 2, y: start.y - width / 2,
                                               width: width, height: width))
            }
            context.strokePath()
        case .cover: context.fill(rect)
        case .highlight:
            context.setAlpha(0.36)
            context.fill(rect)
        case .mosaic:
            guard rect.width > 0, rect.height > 0 else { return }
            let w = max(1, Int(rect.width / 14)), h = max(1, Int(rect.height / 14))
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
                let diameter = max(20, 17 + width * 3)
                context.fillEllipse(in: CGRect(x: start.x - diameter / 2, y: start.y - diameter / 2,
                                               width: diameter, height: diameter))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: diameter * 0.55, weight: .semibold),
                    .foregroundColor: NSColor.white
                ]
                let size = (label as NSString).size(withAttributes: attrs)
                (label as NSString).draw(at: CGPoint(x: start.x - size.width / 2, y: start.y - size.height / 2),
                                         withAttributes: attrs)
            } else {
                (label as NSString).draw(at: start, withAttributes: [
                    .font: NSFont.systemFont(ofSize: 10 + width * 3, weight: .semibold),
                    .foregroundColor: color,
                    .strokeColor: NSColor.black.withAlphaComponent(0.6),
                    .strokeWidth: -1.6
                ])
            }
        }
    }
}

func drawMarks(_ marks: [Mark], in context: CGContext, sources: [ScreenFrame]) {
    // Opaque redactions remain opaque even when later effects sample the source image.
    for mark in marks where mark.tool != .cover { mark.draw(in: context, sources: sources) }
    for mark in marks where mark.tool == .cover { mark.draw(in: context, sources: sources) }
}
