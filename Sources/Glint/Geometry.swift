import CoreGraphics
import Foundation

enum BoxHandle: CaseIterable {
    case nw, n, ne, e, se, s, sw, w

    func point(in r: CGRect) -> CGPoint {
        switch self {
        case .nw: return CGPoint(x: r.minX, y: r.minY)
        case .n: return CGPoint(x: r.midX, y: r.minY)
        case .ne: return CGPoint(x: r.maxX, y: r.minY)
        case .e: return CGPoint(x: r.maxX, y: r.midY)
        case .se: return CGPoint(x: r.maxX, y: r.maxY)
        case .s: return CGPoint(x: r.midX, y: r.maxY)
        case .sw: return CGPoint(x: r.minX, y: r.maxY)
        case .w: return CGPoint(x: r.minX, y: r.midY)
        }
    }

    func resize(_ rect: CGRect, by delta: CGPoint, within bounds: CGRect) -> CGRect {
        var x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX, y1 = rect.maxY
        let minimum: CGFloat = 4
        switch self {
        case .nw, .w, .sw: x0 = max(bounds.minX, min(x1 - minimum, x0 + delta.x))
        case .ne, .e, .se: x1 = min(bounds.maxX, max(x0 + minimum, x1 + delta.x))
        default: break
        }
        switch self {
        case .nw, .n, .ne: y0 = max(bounds.minY, min(y1 - minimum, y0 + delta.y))
        case .sw, .s, .se: y1 = min(bounds.maxY, max(y0 + minimum, y1 + delta.y))
        default: break
        }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func hit(_ point: CGPoint, in rect: CGRect) -> Self? {
        let distances: [(handle: BoxHandle, distance: CGFloat)] = allCases.map { handle in
            let anchor = handle.point(in: rect)
            let dx = point.x - anchor.x
            let dy = point.y - anchor.y
            return (handle, (dx * dx + dy * dy).squareRoot())
        }
        return distances.filter { $0.distance <= 9 }.min { $0.distance < $1.distance }?.handle
    }
}

func spanning(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
           width: abs(a.x - b.x), height: abs(a.y - b.y))
}

func clamp(_ p: CGPoint, to rect: CGRect) -> CGPoint {
    CGPoint(x: max(rect.minX, min(p.x, rect.maxX)), y: max(rect.minY, min(p.y, rect.maxY)))
}

func moved(_ rect: CGRect, by delta: CGPoint, within bounds: CGRect) -> CGRect {
    let origin = clamp(CGPoint(x: rect.minX + delta.x, y: rect.minY + delta.y),
                       to: CGRect(x: bounds.minX, y: bounds.minY,
                                  width: max(0, bounds.width - rect.width),
                                  height: max(0, bounds.height - rect.height)))
    return CGRect(origin: origin, size: rect.size)
}

func toolbarFrame(selection: CGRect, visible: CGRect, size: CGSize) -> CGRect {
    let safe = visible.insetBy(dx: 12, dy: 12)
    let x = max(safe.minX, min(selection.maxX - size.width, safe.maxX - size.width))
    let below = selection.maxY + 10
    let above = selection.minY - size.height - 10
    let y: CGFloat
    if below + size.height <= safe.maxY {
        y = max(safe.minY, below)
    } else if above >= safe.minY {
        y = min(above, safe.maxY - size.height)
    } else {
        y = max(safe.minY, safe.maxY - size.height)
    }
    return CGRect(origin: CGPoint(x: x, y: y), size: size)
}

struct DesktopTransform {
    let top: CGFloat

    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: top - p.y) }
    func rect(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
    }
}
