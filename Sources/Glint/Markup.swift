import AppKit

enum MarkTool: String, CaseIterable {
    case rectangle = "r", ellipse = "o", line = "l", arrow = "a", pen = "p"
    case text = "t", number = "n", mosaic = "m", cover = "b", highlight = "h"

    var title: String {
        switch self {
        case .rectangle: return t("矩形", "Rectangle"); case .ellipse: return t("椭圆", "Ellipse"); case .line: return t("直线", "Line")
        case .arrow: return t("箭头", "Arrow"); case .pen: return t("画笔", "Pen"); case .text: return t("文字", "Text")
        case .number: return t("序号标签", "Step"); case .mosaic: return t("马赛克", "Mosaic"); case .cover: return t("遮挡", "Redact"); case .highlight: return t("高亮", "Highlight")
        }
    }

    var icon: String {
        switch self {
        case .rectangle: return "square"; case .ellipse: return "circle"; case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"; case .pen: return "pencil.tip"; case .text: return "t.square"
        case .number: return "number.circle"; case .mosaic: return "squareshape.split.3x3"
        case .cover: return "rectangle.inset.filled"; case .highlight: return "highlighter"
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

    static func textFontSize(for w: CGFloat) -> CGFloat { w < 2.2 ? 14 : w > 4.5 ? 25 : 19 }
    static func highlightStrokeWidth(for w: CGFloat) -> CGFloat { w < 2.2 ? 14 : w > 4.5 ? 28 : 20 }
}

enum MarkHandle: Equatable { case start, end, nw, ne, sw, se }
enum TextStyle: Int, CaseIterable { case plain = 0, filled = 1, outlined = 2 }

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
            let r = (label as NSString).boundingRect(with: CGSize(width: 1200, height: 1200),
                                                     options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
            return CGRect(x: first.x - 4, y: first.y - 2, width: max(28, ceil(r.width) + 10), height: max(22, ceil(r.height) + 6))
        default:
            var x0 = first.x, x1 = first.x, y0 = first.y, y1 = first.y
            for p in points.dropFirst() { x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
            let pad = tool == .highlight ? MarkTool.highlightStrokeWidth(for: width) / 2 : max(6, width * 2)
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).insetBy(dx: -pad, dy: -pad)
        }
    }

    var handles: [(MarkHandle, CGPoint)] {
        guard let a = points.first, let b = points.last else { return [] }
        switch tool {
        case .line, .arrow: return [(.start, a), (.end, b)]
        case .rectangle, .ellipse, .mosaic, .cover:
            let r = spanning(a, b)
            return [(.nw, CGPoint(x: r.minX, y: r.minY)), (.ne, CGPoint(x: r.maxX, y: r.minY)),
                    (.sw, CGPoint(x: r.minX, y: r.maxY)), (.se, CGPoint(x: r.maxX, y: r.maxY))]
        default: return []
        }
    }

    func hitHandle(_ p: CGPoint) -> MarkHandle? {
        handles.first { hypot(p.x - $0.1.x, p.y - $0.1.y) <= 9 }?.0
    }

    func resized(handle: MarkHandle, to target: CGPoint, shift: Bool) -> Mark {
        guard let a = points.first, let b = points.last else { return self }
        var copy = self
        switch handle {
        case .start: copy.points = [shift ? snapAngle(from: b, to: target) : target, b]
        case .end: copy.points = [a, shift ? snapAngle(from: a, to: target) : target]
        case .nw, .ne, .sw, .se:
            let r = spanning(a, b)
            let anchor = CGPoint(x: (handle == .nw || handle == .sw) ? r.maxX : r.minX,
                                 y: (handle == .nw || handle == .ne) ? r.maxY : r.minY)
            copy.points = [anchor, shift ? snapSquare(from: anchor, to: target) : target]
        }
        return copy
    }

    func hitTest(_ p: CGPoint) -> Bool {
        guard let a = points.first, let b = points.last else { return false }
        let tol = max(9, width * 2.5)
        switch tool {
        case .number, .text, .cover, .mosaic: return boundingBox.insetBy(dx: -4, dy: -4).contains(p)
        case .rectangle:
            let r = spanning(a, b)
            return r.insetBy(dx: -tol, dy: -tol).contains(p) && !r.insetBy(dx: tol, dy: tol).contains(p)
        case .ellipse:
            let r = spanning(a, b); guard r.width > 2, r.height > 2 else { return false }
            return abs(hypot((p.x - r.midX) / (r.width / 2), (p.y - r.midY) / (r.height / 2)) - 1) <= tol / max(10, min(r.width, r.height) / 2)
        case .line, .arrow: return distToSeg(p, a, b) <= tol
        case .pen, .highlight:
            let rad = tool == .highlight ? MarkTool.highlightStrokeWidth(for: width) * 0.65 : tol
            guard points.count > 1 else { return hypot(p.x - a.x, p.y - a.y) <= rad }
            return (0..<(points.count - 1)).contains { distToSeg(p, points[$0], points[$0 + 1]) <= rad }
        }
    }

    func translated(by d: CGPoint) -> Mark {
        var c = self; c.points = points.map { CGPoint(x: $0.x + d.x, y: $0.y + d.y) }; return c
    }

    func draw(in ctx: CGContext, sources: [ScreenFrame]) {
        guard let a = points.first, let b = points.last else { return }
        let rect = spanning(a, b)
        ctx.saveGState(); defer { ctx.restoreGState() }
        ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.setLineJoin(.round)

        switch tool {
        case .rectangle:
            let r = min(4, min(rect.width, rect.height) * 0.15)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)); ctx.strokePath()
        case .ellipse: ctx.strokeEllipse(in: rect)
        case .line: ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
        case .arrow: drawArrow(from: a, to: b, width: width, color: color, in: ctx)
        case .pen: drawStroke(points, width: width, in: ctx)
        case .cover: ctx.fill(rect)
        case .highlight:
            ctx.setBlendMode(.multiply); ctx.setAlpha(0.55)
            drawStroke(points, width: MarkTool.highlightStrokeWidth(for: width), in: ctx)
        case .mosaic:
            drawFastMosaic(in: rect, block: width < 2.2 ? 9 : width > 4.5 ? 22 : 14, sources: sources, ctx: ctx)
        case .text, .number:
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            defer { NSGraphicsContext.restoreGraphicsState() }
            if tool == .number {
                let d = max(24, 20 + width * 2.8)
                let c = CGRect(x: a.x - d / 2, y: a.y - d / 2, width: d, height: d)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: NSColor.black.withAlphaComponent(0.32).cgColor)
                ctx.fillEllipse(in: c); ctx.restoreGState()
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor); ctx.setLineWidth(1.8)
                ctx.strokeEllipse(in: c.insetBy(dx: 0.9, dy: 0.9))
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: d * 0.52, weight: .bold), .foregroundColor: NSColor.white]
                let sz = (label as NSString).size(withAttributes: attrs)
                (label as NSString).draw(at: CGPoint(x: a.x - sz.width / 2, y: a.y - sz.height / 2), withAttributes: attrs)
            } else {
                let font = NSFont.systemFont(ofSize: MarkTool.textFontSize(for: width), weight: .semibold)
                let contrast: NSColor = color.isLight ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 1) : .white
                switch textStyle {
                case .plain:
                    let sh = NSShadow(); sh.shadowOffset = CGSize(width: 0, height: -1); sh.shadowBlurRadius = 2.5
                    sh.shadowColor = NSColor.black.withAlphaComponent(0.32)
                    (label as NSString).draw(at: a, withAttributes: [.font: font, .foregroundColor: color, .shadow: sh])
                case .filled:
                    let r = (label as NSString).boundingRect(with: CGSize(width: 1200, height: 1200),
                                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
                    color.setFill(); rounded(CGRect(x: a.x - 8, y: a.y - 4, width: ceil(r.width) + 16, height: ceil(r.height) + 8), 6).fill()
                    (label as NSString).draw(at: a, withAttributes: [.font: font, .foregroundColor: contrast])
                case .outlined:
                    (label as NSString).draw(at: a, withAttributes: [.font: font, .foregroundColor: color, .strokeColor: contrast, .strokeWidth: -3.2])
                }
            }
        }
    }
}

private func drawStroke(_ pts: [CGPoint], width: CGFloat, in ctx: CGContext) {
    guard let a = pts.first, let b = pts.last else { return }
    ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    if pts.allSatisfy({ $0 == a }) { ctx.fillEllipse(in: CGRect(x: a.x - width / 2, y: a.y - width / 2, width: width, height: width)); return }
    ctx.move(to: a)
    if pts.count < 3 { for p in pts.dropFirst() { ctx.addLine(to: p) } }
    else {
        for i in 1..<(pts.count - 1) {
            ctx.addQuadCurve(to: CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2), control: pts[i])
        }
        ctx.addLine(to: b)
    }
    ctx.strokePath()
}

private func drawFastMosaic(in rect: CGRect, block: CGFloat, sources: [ScreenFrame], ctx: CGContext) {
    guard rect.width > 0, rect.height > 0 else { return }
    let w = max(1, Int(rect.width / block)), h = max(1, Int(rect.height / block))
    guard let sample = makeBitmap(width: w, height: h) else { return }
    sample.interpolationQuality = .low
    for src in sources where src.rect.intersects(rect) {
        let ov = rect.intersection(src.rect); guard !ov.isEmpty else { continue }
        let s = src.scale
        let crop = CGRect(x: max(0, floor((ov.minX - src.rect.minX) * s)), y: max(0, floor((ov.minY - src.rect.minY) * s)),
                          width: max(1, ceil(ov.width * s)), height: max(1, ceil(ov.height * s)))
        guard let img = src.image.cropping(to: crop) else { continue }
        sample.draw(img, in: CGRect(x: (ov.minX - rect.minX) / rect.width * CGFloat(w),
                                    y: CGFloat(h) - (ov.maxY - rect.minY) / rect.height * CGFloat(h),
                                    width: ov.width / rect.width * CGFloat(w), height: ov.height / rect.height * CGFloat(h)))
    }
    guard let img = sample.makeImage() else { return }
    ctx.interpolationQuality = .none
    drawTopDown(img, in: ctx, rect: rect)
}

private func drawArrow(from a: CGPoint, to b: CGPoint, width: CGFloat, color: NSColor, in ctx: CGContext) {
    let dx = b.x - a.x, dy = b.y - a.y, len = hypot(dx, dy); guard len > 1 else { return }
    let ux = dx / len, uy = dy / len, px = -uy, py = ux
    let hl = min(len * 0.55, max(13, width * 4.4)), hh = hl * 0.44, nh = max(1.1, width * 0.52), th = max(0.7, width * 0.24)
    let nk = CGPoint(x: b.x - ux * hl * 0.78, y: b.y - uy * hl * 0.78)
    let p = CGMutablePath()
    p.move(to: CGPoint(x: a.x + px * th, y: a.y + py * th))
    p.addLine(to: CGPoint(x: nk.x + px * nh, y: nk.y + py * nh))
    p.addLine(to: CGPoint(x: b.x - ux * hl + px * hh, y: b.y - uy * hl + py * hh))
    p.addLine(to: b)
    p.addLine(to: CGPoint(x: b.x - ux * hl - px * hh, y: b.y - uy * hl - py * hh))
    p.addLine(to: CGPoint(x: nk.x - px * nh, y: nk.y - py * nh))
    p.addLine(to: CGPoint(x: a.x - px * th, y: a.y - py * th))
    p.closeSubpath()
    ctx.setFillColor(color.cgColor); ctx.addPath(p); ctx.fillPath()
}

func snapSquare(from a: CGPoint, to b: CGPoint) -> CGPoint {
    let dx = b.x - a.x, dy = b.y - a.y, s = max(abs(dx), abs(dy))
    return CGPoint(x: a.x + (dx < 0 ? -s : s), y: a.y + (dy < 0 ? -s : s))
}

func snapAngle(from a: CGPoint, to b: CGPoint) -> CGPoint {
    let dx = b.x - a.x, dy = b.y - a.y, d = hypot(dx, dy), ang = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
    return CGPoint(x: a.x + cos(ang) * d, y: a.y + sin(ang) * d)
}

private func distToSeg(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
    if l2 < 0.0001 { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

func drawMarks(_ marks: [Mark], in ctx: CGContext, sources: [ScreenFrame]) {
    for m in marks where m.tool != .cover { m.draw(in: ctx, sources: sources) }
    for m in marks where m.tool == .cover { m.draw(in: ctx, sources: sources) }
}
