import AppKit
import AVFoundation

@MainActor
enum Preview {
    static func render(to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let screen = CGRect(x: 0, y: 0, width: 1080, height: 650), backdrop = sample(size: screen.size)
        let session = CaptureSession(screens: [ScreenFrame(rect: screen, image: backdrop)],
                                     windows: [WindowTarget(id: 1, rect: CGRect(x: 175, y: 84, width: 720, height: 470))],
                                     pointer: CGPoint(x: 520, y: 340))
        let overlay = OverlayView(session: session, screenIndex: 0, safeRect: screen.insetBy(dx: 0, dy: 18))
        let suite = "org.glint.synthetic-preview.\(UUID().uuidString)", fixture = UserDefaults(suiteName: suite)!
        defer { fixture.removePersistentDomain(forName: suite) }
        let preferences = Preferences(fixture), settings = SettingsController(preferences: preferences, permissionCheck: { true })
        let welcome = Welcome(shortcut: "⇧⌘A", access: { false }) { _ in }, authWelcome = Welcome(shortcut: "⇧⌘A", access: { true }) { _ in }
        let menu = CaptureMenu(); menu.apply(preferences.shortcut(.capture), conflicted: false)
        let menuView = MenuPreview(commands: menu)

        for app in [NSAppearance.Name.aqua, .darkAqua] {
            let sfx = app == .aqua ? "light" : "dark"
            session.activate(.region); session.selection = nil; overlay.refresh()
            try save(overlay, app, directory.appendingPathComponent("entry-\(sfx).png"))
            session.selection = CGRect(x: 205, y: 112, width: 665, height: 382); session.tool = .arrow
            session.ink[.arrow] = NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1)
            session.marks = [
                Mark(tool: .rectangle, points: [CGPoint(x: 227, y: 236), CGPoint(x: 449, y: 423)], color: MarkTool.rectangle.defaultColor, width: 3),
                Mark(tool: .arrow, points: [CGPoint(x: 665, y: 472), CGPoint(x: 570, y: 405)], color: NSColor(srgbRed: 0.20, green: 0.44, blue: 1.00, alpha: 1), width: 3),
                Mark(tool: .number, points: [CGPoint(x: 638, y: 466)], color: glintBlue, width: 3, label: "1")
            ]
            overlay.refresh(); try save(overlay, app, directory.appendingPathComponent("selection-\(sfx).png"))
            session.selectedMarkIndex = 1
            overlay.refresh(); try save(overlay, app, directory.appendingPathComponent("selected-mark-\(sfx).png"))
            session.selectedMarkIndex = nil
            session.tool = .text
            overlay.refresh(); try save(overlay, app, directory.appendingPathComponent("text-tools-\(sfx).png"))
            session.tool = nil
            if app == .aqua {
                for m in [CaptureMode.window, .display, .scroll, .record, .ocr] {
                    session.activate(m); overlay.refresh(); try save(overlay, app, directory.appendingPathComponent("\(m).png"))
                }
            }
            try saveSettings(settings, app, directory.appendingPathComponent("settings-\(sfx).png"))
            try save(menuView, app, directory.appendingPathComponent("menu-\(sfx).png"), bg: true)
            try save(welcome.content, app, directory.appendingPathComponent("welcome-\(sfx).png"), bg: true)
            try save(authWelcome.content, app, directory.appendingPathComponent("welcome-authorized-\(sfx).png"), bg: true)
        }

        let ocrWin = OCRWindow(text: "秋日展览 · 展品资料\n\nNORTH STUDIO\nOctober 24 — December 02")
        try save(ocrWin.content, .aqua, directory.appendingPathComponent("ocr-result.png"), bg: true)
        let file = directory.appendingPathComponent("synthetic-recording.mp4"); try? FileManager.default.removeItem(at: file)
        try await syntheticMovie(file)
        let asset = AVURLAsset(url: file), poster = try await AVAssetImageGenerator(asset: asset).image(at: .zero).image
        let review = MovieReview(asset: asset, duration: try await asset.load(.duration).seconds, format: .mp4, folder: directory, preferences: preferences, initialFrame: poster)
        try save(review.content, .darkAqua, directory.appendingPathComponent("record-review-dark.png"), bg: true)
        try icon(at: directory.appendingPathComponent("icon.png"))

        // Render English Craft Minimalist Settings & Welcome previews
        let prevLang = UserDefaults.standard.string(forKey: "app-language")
        UserDefaults.standard.set(GlintLanguage.en.rawValue, forKey: "app-language")
        defer { UserDefaults.standard.set(prevLang, forKey: "app-language") }
        let enPrefs = Preferences(fixture); enPrefs.language = .en
        let enSettings = SettingsController(preferences: enPrefs, permissionCheck: { true })
        let enWelcome = Welcome(shortcut: "⇧⌘A", access: { true }) { _ in }
        for app in [NSAppearance.Name.aqua, .darkAqua] {
            let sfx = app == .aqua ? "light" : "dark"
            try saveSettings(enSettings, app, directory.appendingPathComponent("settings-en-\(sfx).png"))
            try save(enWelcome.content, app, directory.appendingPathComponent("welcome-en-\(sfx).png"), bg: true)
        }
        UserDefaults.standard.set(prevLang, forKey: "app-language")

        for app in [NSAppearance.Name.aqua, .darkAqua] {
            let sfx = app == .aqua ? "light" : "dark"
            session.activate(.record); session.selection = CGRect(x: 175, y: 84, width: 638, height: 390)
            overlay.refresh(); overlay.showRecordBar(anchoredTo: overlay.shelf.confirmButton) { _ in }
            try save(overlay, app, directory.appendingPathComponent("record-setup-\(sfx).png"))
            overlay.hideRecordBar()
            let bar = RecordingBar(size: CGSize(width: 306, height: 42)); bar.timer.stringValue = "00:12"
            try save(bar, app, directory.appendingPathComponent("record-live-\(sfx).png"))
            session.activate(.scroll); let sel = CGRect(x: 175, y: 84, width: 638, height: 429)
            session.selection = sel; overlay.refresh(); overlay.shelf.isHidden = true
            let br = CGRect(x: 341, y: 526, width: 472, height: 48)
            let sc = ScrollingCapture(frame: CGRect(origin: .zero, size: br.size), placement: br, region: sel, visible: screen) { _ in }
            if let v = sc.previewViews(image: backdrop) {
                v.controls.frame = br; v.thumbnail.frame = CGRect(x: 826, y: 86, width: 172, height: 224)
                overlay.addSubview(v.controls); overlay.addSubview(v.thumbnail)
                try save(overlay, app, directory.appendingPathComponent("scroll-live-\(sfx).png"))
                v.controls.removeFromSuperview(); v.thumbnail.removeFromSuperview()
            }
        }
    }

    static func syntheticMovie(_ file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4), w = 320, h = 192
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferCGImageCompatibilityKey as String: true, kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw CaptureError.output }; writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CaptureError.output }; writer.startSession(atSourceTime: .zero)
        let scene = sample(size: CGSize(width: 1080, height: 650))
        for i in 0..<36 {
            while !input.isReadyForMoreMediaData { guard writer.status == .writing else { throw writer.error ?? CaptureError.output }; try await Task.sleep(for: .milliseconds(3)) }
            var px: CVPixelBuffer?; guard let pool = ad.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &px) == kCVReturnSuccess, let px else { throw CaptureError.output }
            CVPixelBufferLockBaseAddress(px, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(px), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(px),
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue) {
                ctx.draw(scene, in: CGRect(x: 0, y: 0, width: w, height: h)); ctx.setFillColor(glintBlue.cgColor); ctx.fillEllipse(in: CGRect(x: 33 + i * 6, y: 20, width: 13, height: 13))
            }
            CVPixelBufferUnlockBaseAddress(px, [])
            guard ad.append(px, withPresentationTime: CMTime(value: Int64(i), timescale: 12)) else { throw writer.error ?? CaptureError.output }
        }
        input.markAsFinished(); await writer.finishWriting(); guard writer.status == .completed else { throw writer.error ?? CaptureError.output }
    }

    static func icon(at url: URL) throws {
        var r = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        guard let img = GlintIcon.selected.image(size: 1024).cgImage(forProposedRect: &r, context: nil, hints: nil),
              let data = CaptureRenderer.png(img) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func saveSettings(_ settings: SettingsController, _ app: NSAppearance.Name, _ url: URL) throws {
        settings.window.appearance = NSAppearance(named: app)
        try save(settings.content.superview ?? settings.content, app, url)
    }

    private static func save(_ view: NSView, _ app: NSAppearance.Name, _ url: URL, bg: Bool = false) throws {
        let theme = NSAppearance(named: app)!; view.appearance = theme
        let canvas: NSView
        if bg {
            view.removeFromSuperview(); let base = FlippedView(frame: view.bounds); base.appearance = theme; base.wantsLayer = true
            theme.performAsCurrentDrawingAppearance { base.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
            base.addSubview(view); canvas = base
        } else { canvas = view }
        canvas.layoutSubtreeIfNeeded()
        guard let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else { throw CaptureError.output }
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CaptureError.output }
        try data.write(to: url)
    }

    private static func sample(size: CGSize) -> CGImage {
        let img = NSImage(size: size, flipped: true) { frame in
            let navy = NSColor(srgbRed: 0.10, green: 0.19, blue: 0.27, alpha: 1), teal = NSColor(srgbRed: 0.32, green: 0.53, blue: 0.51, alpha: 1)
            NSGradient(starting: navy, ending: teal)?.draw(in: frame, angle: 28)
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill(); rounded(CGRect(x: 175, y: 84, width: 720, height: 470), 15).fill()
            let pal = [NSColor(srgbRed: 0.31, green: 0.56, blue: 0.56, alpha: 1), NSColor(srgbRed: 0.89, green: 0.60, blue: 0.43, alpha: 1), NSColor(srgbRed: 0.37, green: 0.49, blue: 0.69, alpha: 1)]
            for (i, c) in pal.enumerated() {
                let r = CGRect(x: 235 + CGFloat(i) * 214, y: 246, width: 206, height: 170)
                NSGraphicsContext.saveGraphicsState(); rounded(r, 9).addClip(); c.setFill(); r.fill()
                for s in 0..<9 { NSColor.white.withAlphaComponent(0.04 + CGFloat(s) * 0.025).setFill(); NSBezierPath(ovalIn: CGRect(x: r.minX - 32 + CGFloat(s) * 25, y: r.minY + CGFloat((s * 41) % 90), width: 102, height: 140)).fill() }
                NSGraphicsContext.restoreGraphicsState()
            }
            for (i, t) in ["Coastal Study", "Soft Terrain", "Blue Hours"].enumerated() {
                (t as NSString).draw(at: CGPoint(x: 235 + i * 214, y: 431), withAttributes: [.font: NSFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: navy])
            }
            ("NORTH STUDIO" as NSString).draw(at: CGPoint(x: 235, y: 137), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: teal])
            ("秋日展览  /  Studies in Light" as NSString).draw(at: CGPoint(x: 235, y: 169), withAttributes: [.font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: navy])
            return true
        }
        var r = CGRect(origin: .zero, size: size); return img.cgImage(forProposedRect: &r, context: nil, hints: nil)!
    }
}
