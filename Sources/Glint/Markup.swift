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
    var hasWidth: Bool { self != .cover }
    var isFreehand: Bool { self == .pen || self == .highlight }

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

    static func highlightStrokeWidth(for width: CGFloat) -> CGFloat {
        width < 2.2 ? 14 : width > 4.5 ? 28 : 20
    }
}

enum MarkHandle: Equatable {
    case start, end
    case nw, ne, sw, se
}

enum TextStyle: Int, CaseIterable {
    case plain = 0
    case filled = 1
    case outlined = 2
}

struct Mark {
    let tool: MarkTool
    var points: [CGPoint]
    let color: NSColor
    let width: CGFloat
    var label = ""
    var textStyle: TextStyle = .plain

    var boundingBox: CGRect {
        guard let first = points.first else { return .zero }
        switch tool {
        case .number:
            let d = max(24, 20 + width * 2.8)
            return CGRect(x: first.x - d / 2, y: first.y - d / 2, width: d, height: d)
        case .text:
            let font = NSFont.systemFont(ofSize: MarkTool.textFontSize(for: width), weight: .semibold)
            let rect = (label as NSString).boundingRect(
                with: CGSize(width: 1200, height: 1200),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            )
            return CGRect(x: first.x - 4, y: first.y - 2,
                          width: max(28, ceil(rect.width) + 10),
                          height: max(22, ceil(rect.height) + 6))
        default:
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points.dropFirst() {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let pad: CGFloat = tool == .highlight ? MarkTool.highlightStrokeWidth(for: width) / 2 : max(6, width * 2)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -pad, dy: -pad)
        }
    }

    /// Interactive resize/reshape handles for the selected annotation.
    var handles: [(MarkHandle, CGPoint)] {
        guard let first = points.first, let last = points.last else { return [] }
        switch tool {
        case .line, .arrow:
            return [(.start, first), (.end, last)]
        case .rectangle, .ellipse, .mosaic, .cover:
            let r = spanning(first, last)
            return [
                (.nw, CGPoint(x: r.minX, y: r.minY)),
                (.ne, CGPoint(x: r.maxX, y: r.minY)),
                (.sw, CGPoint(x: r.minX, y: r.maxY)),
                (.se, CGPoint(x: r.maxX, y: r.maxY))
            ]
        case .pen, .highlight, .text, .number:
            return []
        }
    }

    func hitHandle(_ point: CGPoint) -> MarkHandle? {
        for (handle, pos) in handles where hypot(point.x - pos.x, point.y - pos.y) <= 9 {
            return handle
        }
        return nil
    }

    func resized(handle: MarkHandle, to target: CGPoint, shift: Bool) -> Mark {
        guard let first = points.first, let last = points.last else { return self }
        var copy = self
        switch handle {
        case .start:
            let p = shift ? snapAngle(from: last, to: target) : target
            copy.points = [p, last]
        case .end:
            let p = shift ? snapAngle(from: first, to: target) : target
            copy.points = [first, p]
        case .nw, .ne, .sw, .se:
            let r = spanning(first, last)
            let anchor: CGPoint
            switch handle {
            case .nw: anchor = CGPoint(x: r.maxX, y: r.maxY)
            case .ne: anchor = CGPoint(x: r.minX, y: r.maxY)
            case .sw: anchor = CGPoint(x: r.maxX, y: r.minY)
            case .se: anchor = CGPoint(x: r.minX, y: r.minY)
            default: anchor = first
            }
            let moving = shift ? snapSquare(from: anchor, to: target) : target
            copy.points = [anchor, moving]
        }
        return copy
    }

    func hitTest(_ point: CGPoint) -> Bool {
        guard let start = points.first, let end = points.last else { return false }
        let tol = max(9, width * 2.5)
        switch tool {
        case .number, .text, .cover, .mosaic:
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
        case .pen, .highlight:
            let hitRadius = tool == .highlight ? MarkTool.highlightStrokeWidth(for: width) * 0.65 : tol
            guard points.count > 1 else { return hypot(point.x - start.x, point.y - start.y) <= hitRadius }
            for i in 0..<(points.count - 1) {
                if distanceToSegment(point, points[i], points[i + 1]) <= hitRadius { return true }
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
            drawSmoothStroke(points: points, width: width, in: context)
        case .cover:
            context.fill(rect)
        case .highlight:
            // Freehand marker stroke with multiply blend (keeps underlying black text razor-sharp)
            context.setBlendMode(.multiply)
            context.setAlpha(0.55)
            drawSmoothStroke(points: points, width: MarkTool.highlightStrokeWidth(for: width), in: context)
        case .mosaic:
            drawFastMosaic(in: rect, block: width < 2.2 ? 9 : width > 4.5 ? 22 : 14, sources: sources, context: context)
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
                let font = NSFont.systemFont(ofSize: MarkTool.textFontSize(for: width), weight: .semibold)
                let rect = (label as NSString).boundingRect(
                    with: CGSize(width: 1200, height: 1200),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: font]
                )
                switch textStyle {
                case .plain:
                    let shadow = NSShadow()
                    shadow.shadowOffset = CGSize(width: 0, height: -1)
                    shadow.shadowBlurRadius = 2.5
                    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
                    (label as NSString).draw(at: start, withAttributes: [
                        .font: font, .foregroundColor: color, .shadow: shadow
                    ])
                case .filled:
                    let pill = CGRect(x: start.x - 8, y: start.y - 4,
                                      width: ceil(rect.width) + 16, height: ceil(rect.height) + 8)
                    color.setFill()
                    rounded(pill, 6).fill()
                    let rgb = color.usingColorSpace(.sRGB)
                    let lum = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 0.5
                    let fg: NSColor = lum > 0.72 ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 1) : .white
                    (label as NSString).draw(at: start, withAttributes: [.font: font, .foregroundColor: fg])
                case .outlined:
                    let rgb = color.usingColorSpace(.sRGB)
                    let lum = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 0.5
                    let strokeColor: NSColor = lum > 0.72 ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 0.95) : .white
                    (label as NSString).draw(at: start, withAttributes: [
                        .font: font,
                        .foregroundColor: color,
                        .strokeColor: strokeColor,
                        .strokeWidth: -3.2
                    ])
                }
            }
        }
    }
}

private func drawSmoothStroke(points: [CGPoint], width: CGFloat, in context: CGContext) {
    guard let start = points.first, let end = points.last else { return }
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    if points.allSatisfy({ $0 == start }) {
        context.fillEllipse(in: CGRect(x: start.x - width / 2, y: start.y - width / 2, width: width, height: width))
    } else if points.count < 3 {
        context.move(to: start)
        for p in points.dropFirst() { context.addLine(to: p) }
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
}

/// Crops ONLY the mosaic region from intersecting sources (50x faster than blitting entire 5K screens).
private func drawFastMosaic(in rect: CGRect, block: CGFloat, sources: [ScreenFrame], context: CGContext) {
    guard rect.width > 0, rect.height > 0 else { return }
    let w = max(1, Int(rect.width / block)), h = max(1, Int(rect.height / block))
    guard let sample = makeBitmap(width: w, height: h) else { return }
    sample.interpolationQuality = .low
    for source in sources where source.rect.intersects(rect) {
        let overlap = rect.intersection(source.rect)
        guard !overlap.isEmpty else { continue }
        let s = source.scale
        let srcCrop = CGRect(
            x: max(0, floor((overlap.minX - source.rect.minX) * s)),
            y: max(0, floor((overlap.minY - source.rect.minY) * s)),
            width: max(1, ceil(overlap.width * s)),
            height: max(1, ceil(overlap.height * s))
        )
        guard let cropped = source.image.cropping(to: srcCrop) else { continue }
        let dst = CGRect(
            x: (overlap.minX - rect.minX) / rect.width * CGFloat(w),
            y: CGFloat(h) - ((overlap.maxY - rect.minY) / rect.height * CGFloat(h)),
            width: overlap.width / rect.width * CGFloat(w),
            height: overlap.height / rect.height * CGFloat(h)
        )
        sample.draw(cropped, in: dst)
    }
    guard let image = sample.makeImage() else { return }
    context.interpolationQuality = .none
    drawTopDown(image, in: context, rect: rect)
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

func snapSquare(from start: CGPoint, to end: CGPoint) -> CGPoint {
    let dx = end.x - start.x, dy = end.y - start.y
    let side = max(abs(dx), abs(dy))
    return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
}

func snapAngle(from start: CGPoint, to end: CGPoint) -> CGPoint {
    let dx = end.x - start.x, dy = end.y - start.y
    let dist = hypot(dx, dy)
    let snapped = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
    return CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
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
