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

    func resize(_ rect: CGRect, by d: CGPoint, within b: CGRect) -> CGRect {
        var x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX, y1 = rect.maxY
        switch self {
        case .nw, .w, .sw: x0 = max(b.minX, min(x1 - 4, x0 + d.x))
        case .ne, .e, .se: x1 = min(b.maxX, max(x0 + 4, x1 + d.x))
        default: break
        }
        switch self {
        case .nw, .n, .ne: y0 = max(b.minY, min(y1 - 4, y0 + d.y))
        case .sw, .s, .se: y1 = min(b.maxY, max(y0 + 4, y1 + d.y))
        default: break
        }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func hit(_ p: CGPoint, in r: CGRect) -> Self? {
        let tolerance: CGFloat = 9
        let corners: [Self] = [.nw, .ne, .se, .sw]
        let corner = corners.map { handle in
            let point = handle.point(in: r)
            return (handle, hypot(p.x - point.x, p.y - point.y))
        }.min { $0.1 < $1.1 }
        if let (handle, distance) = corner, distance <= tolerance { return handle }

        // Keep the center available for moving even when the selection is narrow.
        let inner = r.insetBy(dx: min(tolerance, r.width / 3), dy: min(tolerance, r.height / 3))
        if inner.contains(p) { return nil }

        var edges: [(Self, CGFloat)] = []
        if (r.minX...r.maxX).contains(p.x) {
            edges.append((.n, abs(p.y - r.minY)))
            edges.append((.s, abs(p.y - r.maxY)))
        }
        if (r.minY...r.maxY).contains(p.y) {
            edges.append((.w, abs(p.x - r.minX)))
            edges.append((.e, abs(p.x - r.maxX)))
        }
        guard let (handle, distance) = edges.min(by: { $0.1 < $1.1 }), distance <= tolerance else { return nil }
        return handle
    }
}

func spanning(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}

func clamp(_ p: CGPoint, to r: CGRect) -> CGPoint {
    CGPoint(x: max(r.minX, min(p.x, r.maxX)), y: max(r.minY, min(p.y, r.maxY)))
}

func moved(_ r: CGRect, by d: CGPoint, within b: CGRect) -> CGRect {
    CGRect(origin: clamp(CGPoint(x: r.minX + d.x, y: r.minY + d.y),
                         to: CGRect(x: b.minX, y: b.minY, width: max(0, b.width - r.width), height: max(0, b.height - r.height))),
           size: r.size)
}

func toolbarFrame(selection: CGRect, visible: CGRect, size: CGSize) -> CGRect {
    let safe = visible.insetBy(dx: 12, dy: 12)
    let x = max(safe.minX, min(selection.maxX - size.width, safe.maxX - size.width))
    let below = selection.maxY + 10, above = selection.minY - size.height - 10
    let y = below + size.height <= safe.maxY ? max(safe.minY, below)
        : above >= safe.minY ? min(above, safe.maxY - size.height) : max(safe.minY, safe.maxY - size.height)
    return CGRect(origin: CGPoint(x: x, y: y), size: size)
}

struct DesktopTransform {
    let top: CGFloat
    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: top - p.y) }
    func rect(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
}
