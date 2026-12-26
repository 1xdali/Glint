import AppKit
import ImageIO
import UniformTypeIdentifiers

struct ScreenFrame {
    let rect: CGRect
    let image: CGImage
    var scale: CGFloat { CGFloat(image.width) / rect.width }
}

func makeBitmap(width: Int, height: Int) -> CGContext? {
    guard width > 0, height > 0, width <= 32768, height <= 32768, width * height <= 120_000_000 else {
        return nil
    }
    return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
}

func drawTopDown(_ image: CGImage, in context: CGContext, rect: CGRect) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

enum CaptureRenderer {
    static func render(selection: CGRect, screens: [ScreenFrame], marks: [Mark] = []) -> CGImage? {
        let sources = screens.filter { $0.rect.intersects(selection) }
        guard let scale = sources.map(\.scale).max(), scale > 0 else { return nil }
        if marks.isEmpty, sources.count == 1, let source = sources.first, source.rect == selection { return source.image }
        let fullSource = sources.count == 1 && sources[0].rect == selection
        let pixels = fullSource ?
            CGRect(x: selection.minX * scale, y: selection.minY * scale,
                   width: CGFloat(sources[0].image.width), height: CGFloat(sources[0].image.height)) :
            CGRect(x: selection.minX * scale, y: selection.minY * scale,
                   width: selection.width * scale, height: selection.height * scale).integral
        guard let context = makeBitmap(width: Int(pixels.width), height: Int(pixels.height)) else { return nil }
        context.translateBy(x: -pixels.minX, y: pixels.maxY)
        if fullSource {
            let yScale = CGFloat(sources[0].image.height) / selection.height
            context.translateBy(x: 0, y: selection.minY * (yScale - scale))
            context.scaleBy(x: scale, y: -yScale)
        } else {
            context.scaleBy(x: scale, y: -scale)
        }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(selection.insetBy(dx: -1, dy: -1))
        for source in sources { drawTopDown(source.image, in: context, rect: source.rect) }
        context.clip(to: selection)
        drawMarks(marks, in: context, sources: sources)
        return context.makeImage()
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(encoder, image, nil)
        return CGImageDestinationFinalize(encoder) ? data as Data : nil
    }
}
