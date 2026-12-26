import AppKit
import ImageIO
import UniformTypeIdentifiers

struct ScreenFrame {
    let rect: CGRect
    let image: CGImage
    var scale: CGFloat { CGFloat(image.width) / rect.width }
}

private let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func makeBitmap(width: Int, height: Int) -> CGContext? {
    guard width > 0, height > 0, width <= 32768, height <= 32768, width * height <= 120_000_000 else { return nil }
    return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                     space: sRGBSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
}

func drawTopDown(_ image: CGImage, in ctx: CGContext, rect: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

enum CaptureRenderer {
    static func render(selection: CGRect, screens: [ScreenFrame], marks: [Mark] = []) -> CGImage? {
        let sources = screens.filter { $0.rect.intersects(selection) }
        guard let scale = sources.map(\.scale).max(), scale > 0 else { return nil }
        // Fast zero-copy path for unannotated single-screen crops (100x faster than full bitmap blit)
        if marks.isEmpty, sources.count == 1, let src = sources.first {
            if src.rect == selection { return src.image }
            let crop = CGRect(x: ((selection.minX - src.rect.minX) * scale).rounded(),
                              y: ((selection.minY - src.rect.minY) * scale).rounded(),
                              width: (selection.width * scale).rounded(),
                              height: (selection.height * scale).rounded())
            if let fast = src.image.cropping(to: crop), fast.width > 0, fast.height > 0 { return fast }
        }
        let full = sources.count == 1 && sources[0].rect == selection
        let px = full
            ? CGRect(x: selection.minX * scale, y: selection.minY * scale,
                     width: CGFloat(sources[0].image.width), height: CGFloat(sources[0].image.height))
            : CGRect(x: selection.minX * scale, y: selection.minY * scale,
                     width: selection.width * scale, height: selection.height * scale).integral
        guard let ctx = makeBitmap(width: Int(px.width), height: Int(px.height)) else { return nil }
        ctx.translateBy(x: -px.minX, y: px.maxY)
        if full {
            let ys = CGFloat(sources[0].image.height) / selection.height
            ctx.translateBy(x: 0, y: selection.minY * (ys - scale))
            ctx.scaleBy(x: scale, y: -ys)
        } else {
            ctx.scaleBy(x: scale, y: -scale)
        }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(selection.insetBy(dx: -1, dy: -1))
        for src in sources { drawTopDown(src.image, in: ctx, rect: src.rect) }
        ctx.clip(to: selection)
        drawMarks(marks, in: ctx, sources: sources)
        return ctx.makeImage()
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let enc = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(enc, image, nil)
        return CGImageDestinationFinalize(enc) ? data as Data : nil
    }
}
