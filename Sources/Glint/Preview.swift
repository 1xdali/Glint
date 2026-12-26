import AppKit
import AVFoundation

@MainActor
enum Preview {
    static func render(to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let screen = CGRect(x: 0, y: 0, width: 1080, height: 650)
        let backdrop = sample(size: screen.size)
        let frame = ScreenFrame(rect: screen, image: backdrop)
        let win = WindowTarget(id: 1, rect: CGRect(x: 175, y: 84, width: 720, height: 470))
        let session = CaptureSession(screens: [frame], windows: [win], pointer: CGPoint(x: 520, y: 340))
        let overlay = OverlayView(session: session, screenIndex: 0, safeRect: screen.insetBy(dx: 0, dy: 18))
        let suite = "org.glint.synthetic-preview.\(UUID().uuidString)"
        let fixture = UserDefaults(suiteName: suite)!
        defer { fixture.removePersistentDomain(forName: suite) }
        let preferences = Preferences(fixture)
        let settings = SettingsController(preferences: preferences, permissionCheck: { true })
        let welcome = Welcome(shortcut: "⇧⌘A", access: { false }) { _ in }
        let authorizedWelcome = Welcome(shortcut: "⇧⌘A", access: { true }) { _ in }
        let record = RecordSetup { _ in }
        let menu = CaptureMenu()
        menu.apply(preferences.shortcut(.capture), conflicted: false)
        let menuView = MenuPreview(commands: menu)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            session.activate(.region)
            session.selection = nil
            overlay.refresh()
            try save(overlay, appearance: appearance, to: directory.appendingPathComponent("entry-\(suffix).png"))
            session.selection = CGRect(x: 205, y: 112, width: 665, height: 382)
            session.tool = .arrow
            session.ink[.arrow] = NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1)
            session.marks = [
                Mark(tool: .rectangle, points: [CGPoint(x: 227, y: 236), CGPoint(x: 449, y: 423)],
                     color: MarkTool.rectangle.defaultColor, width: 3),
                Mark(tool: .arrow, points: [CGPoint(x: 665, y: 472), CGPoint(x: 570, y: 405)],
                     color: NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1), width: 3),
                Mark(tool: .number, points: [CGPoint(x: 638, y: 466)], color: glintBlue, width: 3, label: "1")
            ]
            overlay.refresh()
            try save(overlay, appearance: appearance, to: directory.appendingPathComponent("selection-\(suffix).png"))
            session.tool = nil
            if appearance == .aqua {
                for mode in [CaptureMode.window, .display, .scroll, .record, .ocr] {
                    session.activate(mode)
                    overlay.refresh()
                    try save(overlay, appearance: appearance, to: directory.appendingPathComponent("\(mode).png"))
                }
            }
            try save(settings.content, appearance: appearance,
                     to: directory.appendingPathComponent("settings-\(suffix).png"), background: true)
            try save(menuView, appearance: appearance,
                     to: directory.appendingPathComponent("menu-\(suffix).png"), background: true)
            try save(welcome.content, appearance: appearance,
                     to: directory.appendingPathComponent("welcome-\(suffix).png"), background: true)
            try save(authorizedWelcome.content, appearance: appearance,
                     to: directory.appendingPathComponent("welcome-authorized-\(suffix).png"), background: true)
            try save(record.view, appearance: appearance,
                     to: directory.appendingPathComponent("record-setup-\(suffix).png"), background: true)
        }
        preferences.directory = URL(fileURLWithPath: "/Users/Glint/Projects/Autumn Exhibition/Source Assets/Screenshot Exports", isDirectory: true)
        settings.refreshDirectory()
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            try save(settings.content, appearance: appearance,
                     to: directory.appendingPathComponent("settings-long-path-\(suffix).png"), background: true)
        }

        let result = OCRWindow(text: "秋日展览 · 展品资料\n\nNORTH STUDIO\nOctober 24 — December 02")
        try save(result.content, appearance: .aqua, to: directory.appendingPathComponent("ocr-result.png"), background: true)
        try save(result.content, appearance: .darkAqua, to: directory.appendingPathComponent("ocr-result-dark.png"), background: true)
        let file = directory.appendingPathComponent("synthetic-recording.mp4")
        try? FileManager.default.removeItem(at: file)
        try await syntheticMovie(file)
        let asset = AVURLAsset(url: file)
        let generator = AVAssetImageGenerator(asset: asset)
        let poster = try await generator.image(at: .zero).image
        let review = MovieReview(asset: asset, duration: try await asset.load(.duration).seconds,
                                 format: .mp4, folder: directory, preferences: preferences, initialFrame: poster)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            try save(review.content, appearance: appearance,
                     to: directory.appendingPathComponent("record-review-\(suffix).png"), background: true)
        }
        try icon(at: directory.appendingPathComponent("icon.png"))
        try iconComparison(to: directory)
        try menuBarIconPreview(to: directory.appendingPathComponent("menubar-icon.png"))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            let bar = RecordingBar(size: CGSize(width: 306, height: 42))
            bar.timer.stringValue = "00:12"
            try save(bar, appearance: appearance, to: directory.appendingPathComponent("record-live-\(suffix).png"),
                     background: false)
            session.activate(.scroll)
            let selection = CGRect(x: 175, y: 84, width: 638, height: 429)
            session.selection = selection
            overlay.refresh()
            overlay.shelf.isHidden = true
            let barRect = CGRect(x: 341, y: 526, width: 472, height: 48)
            let scroll = ScrollingCapture(frame: CGRect(origin: .zero, size: barRect.size), placement: barRect,
                                          region: selection, visible: screen) { _ in }
            if let views = scroll.previewViews(image: backdrop) {
                views.controls.frame = barRect
                views.thumbnail.frame = CGRect(x: 826, y: 86, width: 172, height: 224)
                overlay.addSubview(views.controls)
                overlay.addSubview(views.thumbnail)
                try save(overlay, appearance: appearance,
                         to: directory.appendingPathComponent("scroll-live-\(suffix).png"))
                views.controls.removeFromSuperview()
                views.thumbnail.removeFromSuperview()
            }
        }
    }

    static func syntheticMovie(_ file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let width = 320, height = 192
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw CaptureError.output }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CaptureError.output }
        writer.startSession(atSourceTime: .zero)
        let scene = sample(size: CGSize(width: 1080, height: 650))
        for index in 0..<36 {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? CaptureError.output }
                try await Task.sleep(for: .milliseconds(3))
            }
            var pixel: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess, let pixel else {
                throw CaptureError.output
            }
            CVPixelBufferLockBaseAddress(pixel, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue) {
                context.draw(scene, in: CGRect(x: 0, y: 0, width: width, height: height))
                context.setFillColor(glintBlue.cgColor)
                context.fillEllipse(in: CGRect(x: 33 + index * 6, y: 20, width: 13, height: 13))
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(index), timescale: 12)) else {
                throw writer.error ?? CaptureError.output
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CaptureError.output }
    }

    static func icon(at url: URL) throws {
        let size: CGFloat = 1024
        let image = GlintIcon.selected.image(size: size)
        var frame = CGRect(x: 0, y: 0, width: size, height: size)
        guard let result = image.cgImage(forProposedRect: &frame, context: nil, hints: nil),
              let data = CaptureRenderer.png(result) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func iconComparison(to directory: URL) throws {
        let size = CGSize(width: 1114, height: 738)
        let light = NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1)
        let dark = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.13, alpha: 1)
        let board = NSImage(size: size, flipped: true) { frame in
            light.setFill()
            frame.fill()
            dark.setFill()
            CGRect(x: 557, y: 0, width: 557, height: 738).fill()
            for (column, background) in [light, dark].enumerated() {
                let x = CGFloat(column * 557 + 24)
                let textColor: NSColor = background == light ? .black : .white
                let title: [NSAttributedString.Key: Any] = [.foregroundColor: textColor, .font: NSFont.systemFont(ofSize: 16, weight: .semibold)]
                let body: [NSAttributedString.Key: Any] = [.foregroundColor: textColor, .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)]
                ((column == 0 ? "浅色背景" : "深色背景") as NSString).draw(at: CGPoint(x: x, y: 19), withAttributes: title)
                for (row, candidate) in GlintIcon.allCases.enumerated() {
                    let y = CGFloat(50 + row * 226)
                    (candidate.name as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: title)
                    let master = candidate.image(size: 512)
                    master.draw(in: CGRect(x: x, y: y + 24, width: 186, height: 186))
                    ("512 px 母版" as NSString).draw(at: CGPoint(x: x + 34, y: y + 193), withAttributes: body)
                    for (side, offset) in [(128, 205), (32, 348), (16, 437)] {
                        let thumb = candidate.image(size: CGFloat(side))
                        let left = x + CGFloat(offset)
                        thumb.draw(in: CGRect(x: left, y: y + 121 - CGFloat(side) / 2,
                                              width: CGFloat(side), height: CGFloat(side)))
                        ("\(side) px" as NSString).draw(at: CGPoint(x: left, y: y + 193), withAttributes: body)
                    }
                }
            }
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        guard let image = board.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let data = CaptureRenderer.png(image) else { throw CaptureError.output }
        try data.write(to: directory.appendingPathComponent("icon-comparison.png"))
        for side in [16, 32, 128, 512] {
            let size = CGSize(width: side, height: side)
            let icon = GlintIcon.selected.image(size: CGFloat(side))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            icon.draw(in: CGRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("icon-\(side).png"))
        }
    }

    private static func menuBarIconPreview(to url: URL) throws {
        let size = CGSize(width: 360, height: 84)
        let image = NSImage(size: size, flipped: true) { _ in
            // Dark macOS menu bar strip on left
            NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1).setFill()
            CGRect(x: 0, y: 0, width: 180, height: 84).fill()
            // Light macOS menu bar strip on right
            NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1).setFill()
            CGRect(x: 180, y: 0, width: 180, height: 84).fill()

            let whiteGlyph = glintGlyph(size: 36, color: .white)
            whiteGlyph.isTemplate = false
            whiteGlyph.draw(in: CGRect(x: 42, y: 24, width: 36, height: 36))
            let whiteSmall = glintGlyph(size: 18, color: .white)
            whiteSmall.isTemplate = false
            whiteSmall.draw(in: CGRect(x: 112, y: 33, width: 18, height: 18))

            let blackGlyph = glintGlyph(size: 36, color: .black)
            blackGlyph.isTemplate = false
            blackGlyph.draw(in: CGRect(x: 222, y: 24, width: 36, height: 36))
            let blackSmall = glintGlyph(size: 18, color: .black)
            blackSmall.isTemplate = false
            blackSmall.draw(in: CGRect(x: 292, y: 33, width: 18, height: 18))
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let data = CaptureRenderer.png(cg) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func save(_ view: NSView, appearance: NSAppearance.Name, to url: URL,
                             background: Bool = false) throws {
        let theme = NSAppearance(named: appearance)!
        view.appearance = theme
        let canvas: NSView
        if background {
            view.removeFromSuperview()
            let base = FlippedView(frame: view.bounds)
            base.appearance = theme
            base.wantsLayer = true
            theme.performAsCurrentDrawingAppearance { base.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
            base.addSubview(view)
            canvas = base
        } else {
            canvas = view
        }
        canvas.layoutSubtreeIfNeeded()
        guard let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else { throw CaptureError.output }
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func sample(size: CGSize) -> CGImage {
        let image = NSImage(size: size, flipped: true) { frame in
            let navy = NSColor(srgbRed: 0.10, green: 0.19, blue: 0.27, alpha: 1)
            let teal = NSColor(srgbRed: 0.32, green: 0.53, blue: 0.51, alpha: 1)
            NSGradient(starting: navy, ending: teal)?.draw(in: frame, angle: 28)
            let window = CGRect(x: 175, y: 84, width: 720, height: 470)
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
            rounded(window, 15).fill()
            let imageRect = CGRect(x: 235, y: 246, width: 206, height: 170)
            let palette = [NSColor(srgbRed: 0.31, green: 0.56, blue: 0.56, alpha: 1),
                           NSColor(srgbRed: 0.89, green: 0.60, blue: 0.43, alpha: 1),
                           NSColor(srgbRed: 0.37, green: 0.49, blue: 0.69, alpha: 1)]
            for (index, color) in palette.enumerated() {
                let rect = imageRect.offsetBy(dx: CGFloat(index) * 214, dy: 0)
                NSGraphicsContext.saveGraphicsState()
                rounded(rect, 9).addClip()
                color.setFill()
                rect.fill()
                for stripe in 0..<9 {
                    NSColor.white.withAlphaComponent(0.04 + CGFloat(stripe) * 0.025).setFill()
                    let x = rect.minX - 32 + CGFloat(stripe) * 25
                    let y = rect.minY + CGFloat((stripe * 41) % 90)
                    NSBezierPath(ovalIn: CGRect(x: x, y: y, width: 102, height: 140)).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            for (i, title) in ["Coastal Study", "Soft Terrain", "Blue Hours"].enumerated() {
                (title as NSString).draw(at: CGPoint(x: 235 + i * 214, y: 431), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: navy
                ])
            }
            ("NORTH STUDIO" as NSString).draw(at: CGPoint(x: 235, y: 137), withAttributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: teal
            ])
            ("秋日展览  /  Studies in Light" as NSString).draw(at: CGPoint(x: 235, y: 169), withAttributes: [
                .font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: navy
            ])
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
    }
}
