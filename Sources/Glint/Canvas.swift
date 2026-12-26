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
    static func render(selection: CGRect, screens: [ScreenFrame]) -> CGImage? {
        let sources = screens.filter { $0.rect.intersects(selection) }
        guard let scale = sources.map(\.scale).max(), scale > 0 else { return nil }
        if sources.count == 1, let source = sources.first, source.rect == selection { return source.image }
        let pixels = CGRect(x: selection.minX * scale, y: selection.minY * scale,
                            width: selection.width * scale, height: selection.height * scale).integral
        guard let context = makeBitmap(width: Int(pixels.width), height: Int(pixels.height)) else { return nil }
        context.translateBy(x: -pixels.minX, y: pixels.maxY)
        context.scaleBy(x: scale, y: -scale)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(selection.insetBy(dx: -1, dy: -1))
        for source in sources { drawTopDown(source.image, in: context, rect: source.rect) }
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
