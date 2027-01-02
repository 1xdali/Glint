import AppKit
@preconcurrency import AVFoundation
import AVKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum MovieFormat: Int { case mp4, gif; var type: UTType { self == .mp4 ? .mpeg4Movie : .gif }; var ext: String { self == .mp4 ? "mp4" : "gif" } }

struct MovieOptions {
    var format = MovieFormat.mp4, sound = false, microphone = false, camera = false, cursor = true
    static func load() -> MovieOptions {
        let d = UserDefaults.standard
        return MovieOptions(format: MovieFormat(rawValue: d.integer(forKey: "rec-format")) ?? .mp4, sound: d.bool(forKey: "rec-sound"),
                            microphone: d.bool(forKey: "rec-mic"), camera: d.bool(forKey: "rec-camera"),
                            cursor: d.object(forKey: "rec-cursor") == nil ? true : d.bool(forKey: "rec-cursor"))
    }
    func save() {
        let d = UserDefaults.standard
        d.set(format.rawValue, forKey: "rec-format"); d.set(sound, forKey: "rec-sound")
        d.set(microphone, forKey: "rec-mic"); d.set(camera, forKey: "rec-camera"); d.set(cursor, forKey: "rec-cursor")
    }
}

private final class RecordToggleIconButton: HoverButton {
    let iconName: String, labelText: String
    init(icon: String, title: String, on: Bool = false) {
        iconName = icon; labelText = title
        super.init(frame: .zero)
        isBordered = false; setButtonType(.toggle)
        state = on ? .on : .off
        setAccessibilityLabel(title)
        syncTooltip()
    }
    required init?(coder: NSCoder) { fatalError() }

    func syncTooltip() {
        let status = !isEnabled ? t("GIF 不支持音频", "Unavailable for GIF")
            : (state == .on ? t("已开启", "On") : t("已关闭", "Off"))
        toolTip = "\(labelText) · \(status)"
        setAccessibilityValue(state == .on ? "1" : "0")
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let active = state == .on && isEnabled
        let accent = dark ? frameBlue : glintBlue
        if active {
            accent.withAlphaComponent(dark ? 0.24 : 0.14).setFill()
            rounded(bounds, 8).fill()
        } else if hover && isEnabled {
            GlintTheme.controlHover.setFill()
            rounded(bounds, 8).fill()
        }
        let alpha: CGFloat = isEnabled ? 1 : 0.30
        let fg: NSColor = active ? accent : (hover && isEnabled ? .labelColor : .secondaryLabelColor)
        _ = DuotoneIcons.draw(iconName, in: CGRect(x: 6, y: 6, width: 18, height: 18),
                              primary: fg.withAlphaComponent(alpha), secondaryAlpha: active ? 0.26 : 0.16)
    }
}

private final class FormatSegmentPill: HoverView {
    var selected: MovieFormat
    var onSelect: (MovieFormat) -> Void = { _ in }
    init(selected: MovieFormat = .mp4) { self.selected = selected; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with e: NSEvent) {
        let pick: MovieFormat = convert(e.locationInWindow, from: nil).x < bounds.midX ? .mp4 : .gif
        guard pick != selected else { return }
        selected = pick; needsDisplay = true; onSelect(pick)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let shell = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2)
        (dark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.045)).setFill(); shell.fill()
        GlintTheme.cardBorder.setStroke(); shell.lineWidth = 0.85; shell.stroke()
        let segW = (bounds.width - 4) / 2, activeX: CGFloat = selected == .mp4 ? 2 : 2 + segW
        let thumb = rounded(CGRect(x: activeX, y: 2, width: segW, height: bounds.height - 4), (bounds.height - 4) / 2)
        (dark ? NSColor.white.withAlphaComponent(0.16) : .white).setFill(); thumb.fill()
        if !dark { NSColor.black.withAlphaComponent(0.08).setStroke(); thumb.lineWidth = 0.7; thumb.stroke() }
        for (i, label) in ["MP4", "GIF"].enumerated() {
            let active = (i == 0 && selected == .mp4) || (i == 1 && selected == .gif)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: active ? .semibold : .medium),
                                                        .foregroundColor: active ? NSColor.labelColor : NSColor.secondaryLabelColor]
            let txt = label as NSString, sz = txt.size(withAttributes: attrs)
            txt.draw(at: CGPoint(x: 2 + CGFloat(i) * segW + (segW - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        }
    }
}

/// Compact floating recording options sub-bar matching MarkupOptionsBar's exact HUD craft.
@MainActor
final class RecordOptionsBar: NSView {
    static let bodyHeight: CGFloat = 42, caretHeight: CGFloat = 6, totalHeight: CGFloat = 48, barWidth: CGFloat = 342
    private let format = FormatSegmentPill()
    private let div1 = HairlineView(), div2 = HairlineView()
    private let sound = RecordToggleIconButton(icon: "speaker.wave.2", title: t("系统声音", "System Audio"))
    private let mic = RecordToggleIconButton(icon: "mic", title: t("麦克风", "Microphone"))
    private let camera = RecordToggleIconButton(icon: "video", title: t("摄像头", "Camera"))
    private let cursor = RecordToggleIconButton(icon: "cursorarrow", title: t("鼠标指针", "Cursor"), on: true)
    private let startBtn = ActionPillButton(title: t("开始", "Start"), symbol: "record.circle.fill", style: .destructive)
    var onStart: (MovieOptions) -> Void = { _ in }
    var pointsUp = true { didSet { needsDisplay = true; layoutControls() } }
    var caretX: CGFloat = 171 { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    static func placement(anchorFrame: CGRect, barFrame: CGRect, selection: CGRect?, visible: CGRect) -> (frame: CGRect, pointsUp: Bool, caretX: CGFloat) {
        let w = barWidth, h = totalHeight
        let belowFits = barFrame.maxY + 4 + h <= visible.maxY - 6
        let aboveFits = barFrame.minY - 4 - h >= visible.minY + 6
        let below: Bool
        if let sel = selection, barFrame.minY >= sel.maxY - 2 {
            below = belowFits || !aboveFits
        } else if let sel = selection, barFrame.maxY <= sel.minY + 2 {
            below = !aboveFits && belowFits
        } else {
            below = belowFits
        }
        let minX = max(visible.minX + 12, barFrame.minX)
        let maxX = min(visible.maxX - w - 12, barFrame.maxX - w)
        let sx = maxX >= minX
            ? min(max(minX, anchorFrame.midX - w / 2), maxX)
            : max(visible.minX + 12, min(barFrame.maxX - w, visible.maxX - w - 12))
        let sy = below ? barFrame.maxY + 4 : barFrame.minY - h - 4
        return (CGRect(x: sx, y: sy, width: w, height: h), below, anchorFrame.midX - sx)
    }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.totalHeight))
        wantsLayer = true; layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 15; layer?.shadowOffset = CGSize(width: 0, height: -4)

        format.onSelect = { [weak self] _ in self?.changeFormat() }
        format.setAccessibilityLabel(t("录制格式", "Recording format"))
        addSubview(format)
        addSubview(div1)
        for btn in [sound, mic, camera, cursor] {
            btn.target = self; btn.action = #selector(toggle(_:))
            addSubview(btn)
        }
        addSubview(div2)
        startBtn.fontSize = 12; startBtn.cornerRadius = 8
        startBtn.target = self; startBtn.action = #selector(start)
        addSubview(startBtn)
        reloadSaved()
        layoutControls()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reloadSaved() {
        let saved = MovieOptions.load()
        format.selected = saved.format
        sound.state = saved.sound ? .on : .off
        mic.state = saved.microphone ? .on : .off
        camera.state = saved.camera ? .on : .off
        cursor.state = saved.cursor ? .on : .off
        changeFormat()
    }

    func triggerStart() { start() }

    private func layoutControls() {
        let top: CGFloat = pointsUp ? Self.caretHeight : 0
        layer?.shadowPath = CGPath(roundedRect: CGRect(x: 0, y: top, width: bounds.width, height: Self.bodyHeight), cornerWidth: 12, cornerHeight: 12, transform: nil)
        format.frame = CGRect(x: 10, y: top + 9, width: 82, height: 24)
        div1.frame = CGRect(x: 100, y: top + 12, width: 1, height: 18)
        for (i, btn) in [sound, mic, camera, cursor].enumerated() {
            btn.frame = CGRect(x: 108 + CGFloat(i) * 32, y: top + 6, width: 30, height: 30)
        }
        div2.frame = CGRect(x: 240, y: top + 12, width: 1, height: 18)
        startBtn.frame = CGRect(x: 250, y: top + 7, width: 82, height: 28)
    }

    override func draw(_ dirtyRect: NSRect) {
        let top: CGFloat = pointsUp ? Self.caretHeight : 0
        let r = CGRect(x: 0.5, y: top + 0.5, width: bounds.width - 1, height: Self.bodyHeight - 1)
        let cx = min(max(22, caretX), bounds.width - 22), cw: CGFloat = 7
        let body = rounded(r, 12)
        let caret = NSBezierPath()
        if pointsUp {
            caret.move(to: CGPoint(x: cx - cw, y: r.minY + 1)); caret.line(to: CGPoint(x: cx, y: 0.5)); caret.line(to: CGPoint(x: cx + cw, y: r.minY + 1))
        } else {
            caret.move(to: CGPoint(x: cx - cw, y: r.maxY - 1)); caret.line(to: CGPoint(x: cx, y: bounds.height - 0.5)); caret.line(to: CGPoint(x: cx + cw, y: r.maxY - 1))
        }
        GlintTheme.hudSurface.setFill(); body.fill(); caret.fill()
        GlintTheme.hudBorder.setStroke(); body.lineWidth = 1; body.stroke()
        caret.lineWidth = 1; caret.stroke()
        GlintTheme.hudSurface.setFill()
        CGRect(x: cx - cw + 1, y: pointsUp ? r.minY - 0.5 : r.maxY - 1.5, width: (cw - 1) * 2, height: 2).fill()
    }

    @objc private func toggle(_ s: NSButton) {
        (s as? RecordToggleIconButton)?.syncTooltip()
        s.needsDisplay = true
    }

    private func changeFormat() {
        let mp4 = format.selected == .mp4
        sound.isEnabled = mp4; mic.isEnabled = mp4
        for btn in [sound, mic, camera, cursor] { btn.syncTooltip(); btn.needsDisplay = true }
    }

    @objc private func start() {
        let k = format.selected
        let o = MovieOptions(format: k, sound: k == .mp4 && sound.state == .on, microphone: k == .mp4 && mic.state == .on,
                             camera: camera.state == .on, cursor: cursor.state == .on)
        o.save(); onStart(o)
    }
}

enum MovieExport {
    static func joined(_ files: [URL]) async throws -> AVMutableComposition {
        let res = AVMutableComposition(); var off = CMTime.zero
        for f in files {
            let asset = AVURLAsset(url: f)
            guard let vt = try await asset.loadTracks(withMediaType: .video).first else { continue }
            let len = try await asset.load(.duration); guard len.seconds.isFinite, len.seconds > 0 else { continue }
            let range = CMTimeRange(start: .zero, duration: len)
            for type in [AVMediaType.video, .audio] {
                for (i, tr) in (type == .video ? [vt] : try await asset.loadTracks(withMediaType: type)).enumerated() {
                    let ex = res.tracks(withMediaType: type)
                    guard let dst = i < ex.count ? ex[i] : res.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CaptureError.output }
                    let av = CMTimeRangeGetIntersection(range, otherRange: try await tr.load(.timeRange))
                    if !av.isEmpty { try dst.insertTimeRange(av, of: tr, at: off + av.start) }
                }
            }
            off = off + len
        }
        guard off.seconds > 0 else { throw CaptureError.output }; return res
    }

    static func write(_ asset: AVAsset, from start: Double, to end: Double, as format: MovieFormat, at url: URL) async throws {
        guard start >= 0, end > start, end.isFinite else { throw CaptureError.output }
        let begin = CMTime(seconds: start, preferredTimescale: 600), dur = CMTime(seconds: end - start, preferredTimescale: 600)
        if format == .mp4 {
            guard let exp = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CaptureError.output }
            exp.timeRange = CMTimeRange(start: begin, duration: dur)
            if #available(macOS 15, *) { try await exp.export(to: url, as: .mp4) }
            else { exp.outputFileType = .mp4; exp.outputURL = url; await exp.export(); guard exp.status == .completed else { throw exp.error ?? CaptureError.output } }
        } else {
            let secs = end - start, count = max(1, min(450, Int(ceil(secs * 12)))), stepDelay = secs / Double(count)
            let gen = AVAssetImageGenerator(asset: asset); gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: 960, height: 960)
            let tol = CMTime(seconds: 0.04, preferredTimescale: 600); gen.requestedTimeToleranceBefore = tol; gen.requestedTimeToleranceAfter = tol

            // Lossless-quality GIF optimization (inspired by OhMyShot): coalesce consecutive still frames
            // by extending the previous frame's delay instead of writing duplicate frames.
            var frames: [(image: CGImage, delay: Double)] = []
            var prevThumb: [UInt8]?
            for i in 0..<count {
                let img = try await gen.image(at: CMTime(seconds: start + Double(i) * stepDelay, preferredTimescale: 600)).image
                let thumb = gifFrameFingerprint(img)
                if let prev = prevThumb, let cur = thumb, isVisuallyIdentical(prev, cur), !frames.isEmpty {
                    frames[frames.count - 1].delay += stepDelay
                } else {
                    frames.append((img, stepDelay))
                    prevThumb = thumb
                }
            }
            guard !frames.isEmpty,
                  let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
                throw CaptureError.output
            }
            CGImageDestinationSetProperties(dst, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for frame in frames {
                let d = max(0.03, frame.delay)
                let props = [kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: d,
                    kCGImagePropertyGIFUnclampedDelayTime: d
                ]] as CFDictionary
                CGImageDestinationAddImage(dst, frame.image, props)
            }
            guard CGImageDestinationFinalize(dst) else { throw CaptureError.output }
        }
    }

    private static func gifFrameFingerprint(_ image: CGImage) -> [UInt8]? {
        let side = 48
        guard let ctx = makeBitmap(width: side, height: side), let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var out = [UInt8](); out.reserveCapacity(side * side * 3)
        for y in 0..<side {
            let row = y * ctx.bytesPerRow
            for x in 0..<side {
                let o = row + x * 4
                out.append(ptr[o]); out.append(ptr[o + 1]); out.append(ptr[o + 2])
            }
        }
        return out
    }

    private static func isVisuallyIdentical(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        var total = 0
        for i in 0..<a.count {
            let d = abs(Int(a[i]) - Int(b[i]))
            if d > 3 { return false }
            total += d
        }
        return Double(total) / Double(a.count) <= 0.35
    }
}

private final class RecordIndicatorDot: NSView {
    var paused = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let c = paused ? NSColor.systemOrange : glintRed
        c.withAlphaComponent(0.26).setFill(); NSBezierPath(ovalIn: bounds).fill()
        c.setFill(); NSBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3)).fill()
    }
}

/// Full-display click-through dimmed mask + theme-colored recording border + 3-2-1 countdown (excluded from SCContentFilter).
final class RecordFrameView: NSView {
    let cutout: CGRect
    var paused = false { didSet { needsDisplay = true } }
    var countdown: Int? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(frame: CGRect, cutout: CGRect) { self.cutout = cutout; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // Dim everything outside the recording region so focus stays cleanly on the recorded area
        let scrim = NSBezierPath(rect: bounds)
        scrim.append(NSBezierPath(rect: cutout))
        scrim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill()
        scrim.fill()

        // Theme-colored border sitting just outside the cutout
        let border = NSBezierPath(roundedRect: cutout.insetBy(dx: -1.5, dy: -1.5), xRadius: 3, yRadius: 3)
        frameBlue.withAlphaComponent(paused ? 0.72 : 0.95).setStroke()
        border.lineWidth = 2
        if paused { let d: [CGFloat] = [6, 4]; border.setLineDash(d, count: 2, phase: 0) }
        border.stroke()

        if let countdown {
            let b = CGRect(x: cutout.midX - 38, y: cutout.midY - 38, width: 76, height: 76)
            NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.86).setFill(); NSBezierPath(ovalIn: b).fill()
            frameBlue.withAlphaComponent(0.55).setStroke(); let ring = NSBezierPath(ovalIn: b.insetBy(dx: 1, dy: 1)); ring.lineWidth = 1.4; ring.stroke()
            let na: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .bold), .foregroundColor: NSColor.white]
            let ns = "\(countdown)" as NSString, nsz = ns.size(withAttributes: na)
            ns.draw(at: CGPoint(x: b.midX - nsz.width / 2, y: b.midY - nsz.height / 2), withAttributes: na)
            let ha: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.92)]
            let escTxt = t("Esc 取消", "Esc to cancel") as NSString
            let hs = escTxt.size(withAttributes: ha), pr = CGRect(x: cutout.midX - (hs.width + 18) / 2, y: b.maxY + 10, width: hs.width + 18, height: 22)
            NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.82).setFill(); rounded(pr, 11).fill()
            escTxt.draw(at: CGPoint(x: pr.midX - hs.width / 2, y: pr.midY - hs.height / 2), withAttributes: ha)
        }
    }
}

@MainActor
final class RecordFrameOverlay {
    let panel: NSPanel, view: RecordFrameView
    init(displayFrame: CGRect, cutout: CGRect) {
        panel = makeFloatingPanel(rect: displayFrame, ignoresMouse: true, shadow: false)
        view = RecordFrameView(frame: CGRect(origin: .zero, size: displayFrame.size), cutout: cutout)
        panel.contentView = view
    }
    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }
}

final class RecordingBar: GlassShell {
    let timer = makeLabel("00:00", size: 13.5, weight: .semibold, mono: true)
    let pause = ActionPillButton(title: t("暂停", "Pause"), symbol: "pause.fill", style: .secondary)
    let discard = ToolbarButton(icon: "trash", label: t("放弃", "Discard"), hint: t("放弃录制", "Discard recording"))
    let stop = ActionPillButton(title: t("停止", "Stop"), symbol: "stop.fill", style: .destructive)
    private let indicator = RecordIndicatorDot()

    init(size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size), radius: size.height / 2, materialAlpha: 0.30)
        let grip = ShelfGrip(frame: CGRect(x: 8, y: 5, width: 16, height: size.height - 10)); grip.movesWindow = true; grip.toolTip = "拖动录制控制条"; addSubview(grip)
        indicator.frame = CGRect(x: 28, y: (size.height - 14) / 2, width: 14, height: 14); addSubview(indicator)
        timer.frame = CGRect(x: 47, y: (size.height - 18) / 2, width: 52, height: 18); addSubview(timer)
        addSubview(HairlineView(frame: CGRect(x: 102, y: 12, width: 1, height: size.height - 24)))
        pause.cornerRadius = 14; pause.fontSize = 12; pause.frame = CGRect(x: 112, y: (size.height - 28) / 2, width: 70, height: 28); addSubview(pause)
        discard.accent = .secondaryLabelColor; discard.frame = CGRect(x: 186, y: (size.height - 28) / 2, width: 28, height: 28); addSubview(discard)
        stop.cornerRadius = 14; stop.fontSize = 12; stop.frame = CGRect(x: size.width - 84, y: (size.height - 28) / 2, width: 76, height: 28); addSubview(stop)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setPaused(_ p: Bool) { indicator.paused = p; pause.title = p ? t("继续", "Resume") : t("暂停", "Pause"); pause.symbolName = p ? "play.fill" : "pause.fill"; pause.needsDisplay = true }
}

@available(macOS 15, *)
@MainActor
final class RegionRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private let stream: SCStream, controls: NSPanel, bar: RecordingBar, frameOverlay: RecordFrameOverlay?, folder: URL
    private var timer: Timer?, segment: (SCRecordingOutput, URL)?, files: [URL] = [], elapsed: Double = 0
    private var ending = false, discarded = false, active = false, finished = false, lastError: Error?, proxy: StreamDelegateProxy?
    private let completion: ([URL], URL, Error?, Bool) -> Void

    static func panel(at anchor: CGRect) -> NSPanel {
        let p = makeFloatingPanel(rect: anchor, level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1), movable: true)
        let b = RecordingBar(size: anchor.size); b.pause.isEnabled = false; b.stop.isEnabled = false; p.contentView = b; return p
    }

    init(filter: SCContentFilter, config: SCStreamConfiguration, controls: NSPanel, frameOverlay: RecordFrameOverlay? = nil,
         completion: @escaping ([URL], URL, Error?, Bool) -> Void) throws {
        guard let bar = controls.contentView as? RecordingBar else { throw CaptureError.output }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Glint-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        self.completion = completion; self.controls = controls; self.bar = bar; self.frameOverlay = frameOverlay
        let pr = StreamDelegateProxy(); stream = SCStream(filter: filter, configuration: config, delegate: pr)
        super.init(); pr.recorder = self; proxy = pr
        bar.pause.target = self; bar.pause.action = #selector(toggle); bar.pause.isEnabled = false
        bar.discard.target = self; bar.discard.action = #selector(discardRec)
        bar.stop.target = self; bar.stop.action = #selector(finish); bar.stop.isEnabled = true
    }

    func start() {
        controls.orderFrontRegardless()
        Task {
            do { try addSegment(); try await stream.startCapture(); if ending { try? await stream.stopCapture() } }
            catch { lastError = error; segment = nil; await finishStream() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.24, repeats: true) { [weak self] _ in Task { @MainActor in self?.updateTime() } }
    }

    private func addSegment() throws {
        let cfg = SCRecordingOutputConfiguration(), url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        cfg.outputURL = url; cfg.outputFileType = .mp4; cfg.videoCodecType = .h264
        let out = SCRecordingOutput(configuration: cfg, delegate: self); segment = (out, url)
        do { try stream.addRecordingOutput(out) } catch { segment = nil; throw error }
    }

    @objc private func toggle() {
        guard !ending else { return }; bar.pause.isEnabled = false
        if let (out, _) = segment { do { try stream.removeRecordingOutput(out) } catch { lastError = error; finish() } }
        else { bar.setPaused(false); frameOverlay?.view.paused = false; do { try addSegment() } catch { lastError = error; finish() } }
    }
    @objc private func discardRec() { guard !ending else { return }; discarded = true; finish() }
    @objc func finish() {
        guard !ending else { return }; ending = true
        bar.pause.isEnabled = false; bar.discard.isEnabled = false; bar.stop.isEnabled = false
        bar.stop.title = discarded ? "已取消" : "完成中"; bar.stop.needsDisplay = true
        if let (out, _) = segment, active { do { try stream.removeRecordingOutput(out); return } catch { lastError = error } }
        Task { await finishStream() }
    }

    private func updateTime() {
        let c = segment?.0.recordedDuration.seconds ?? 0, t = Int(elapsed + (c.isFinite ? max(0, c) : 0))
        bar.timer.stringValue = String(format: "%02d:%02d", t / 60, t % 60)
    }

    private func finishStream() async {
        guard !finished else { return }; finished = true
        try? await stream.stopCapture(); timer?.invalidate(); controls.orderOut(nil); frameOverlay?.close()
        if let (o, u) = segment, o.recordedDuration.seconds > 0, FileManager.default.fileExists(atPath: u.path) { files.append(u) }
        segment = nil
        if discarded { try? FileManager.default.removeItem(at: folder); completion([], folder, nil, true) }
        else { completion(files, folder, lastError, false) }
    }

    private func segmentEnded(_ out: SCRecordingOutput, error: Error?) {
        guard !finished, let (cur, url) = segment, cur === out else { return }
        let d = out.recordedDuration.seconds; active = false; segment = nil
        if error == nil, FileManager.default.fileExists(atPath: url.path) { elapsed += d.isFinite ? max(0, d) : 0; files.append(url) }
        if let error { lastError = error; ending = true }
        if ending { Task { await finishStream() } }
        else { bar.setPaused(true); frameOverlay?.view.paused = true; bar.pause.isEnabled = true; updateTime() }
    }

    nonisolated func recordingOutputDidStartRecording(_ o: SCRecordingOutput) { Task { @MainActor in if segment?.0 === o { active = true; bar.pause.isEnabled = !ending } } }
    nonisolated func recordingOutputDidFinishRecording(_ o: SCRecordingOutput) { Task { @MainActor in segmentEnded(o, error: nil) } }
    nonisolated func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: Error) { Task { @MainActor in segmentEnded(o, error: e) } }
    fileprivate func interrupted(_ e: Error) { if !finished { lastError = e; ending = true; Task { await finishStream() } } }
}

@available(macOS 15, *)
private final class StreamDelegateProxy: NSObject, SCStreamDelegate {
    weak var recorder: RegionRecorder?
    func stream(_ s: SCStream, didStopWithError e: Error) { Task { @MainActor in recorder?.interrupted(e) } }
}

@MainActor
final class CameraTile {
    let window: NSPanel
    private let session = AVCaptureSession(), worker = DispatchQueue(label: "org.glint.camera")
    init(frame: CGRect) throws {
        guard let dev = AVCaptureDevice.default(for: .video) else { throw CaptureError.output }
        let input = try AVCaptureDeviceInput(device: dev); guard session.canAddInput(input) else { throw CaptureError.output }
        session.addInput(input)
        window = makeFloatingPanel(rect: frame, ignoresMouse: true)
        let v = NSView(frame: CGRect(origin: .zero, size: frame.size)); v.wantsLayer = true
        let l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill; l.frame = v.bounds; l.cornerRadius = 11; l.masksToBounds = true
        v.layer?.addSublayer(l); window.contentView = v; window.orderFrontRegardless()
        worker.async { [session] in session.startRunning() }
    }
    func close() { window.orderOut(nil); worker.async { [session] in session.stopRunning() } }
}

private final class MovieReviewWindow: NSWindow {
    var onSpace: () -> Void = {}, onCopy: () -> Void = {}, onSave: () -> Void = {}, onEscape: () -> Void = {}
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 { onEscape(); return }
            if event.keyCode == 49 && f.isEmpty { onSpace(); return }
            if f.contains(.command) {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "c": onCopy(); return
                case "s": onSave(); return
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class MovieReview: NSObject, NSWindowDelegate {
    let window: NSWindow, content: NSView
    private let playerView = AVPlayerView(), poster = NSImageView(), asset: AVAsset, duration: Double, format: MovieFormat, folder: URL, prefs: Preferences
    private let playBtn = ActionPillButton(title: "", symbol: "play.fill", style: .secondary), trimBar = TrimBar()
    private let timing = makeLabel("", size: 12, weight: .medium, mono: true), status = makeLabel("", size: 11.5, color: .secondaryLabelColor)
    private let save = ActionPillButton(title: "", symbol: "arrow.down.to.line", style: .secondary)
    private let copy = ActionPillButton(title: "", symbol: "doc.on.doc", style: .primary)
    private var exporting = false, boundary: Any?, clipboardFile: URL?

    init(asset: AVAsset, duration: Double, format: MovieFormat, folder: URL, preferences: Preferences, interrupted: Bool = false, initialFrame: CGImage? = nil) {
        self.asset = asset; self.duration = duration; self.format = format; self.folder = folder; prefs = preferences
        let f = CGRect(x: 0, y: 0, width: 644, height: 472); content = CanvasView(frame: f)
        let rw = MovieReviewWindow(contentRect: f, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window = rw; super.init()
        rw.onSpace = { [weak self] in self?.playPause() }
        rw.onCopy = { [weak self] in self?.copyFile() }
        rw.onSave = { [weak self] in self?.saveFile() }
        rw.onEscape = { [weak self] in guard let self, !self.exporting else { return }; self.window.close() }
        window.title = t("Glint · 录制预览", "Glint · Recording Preview"); window.isReleasedWhenClosed = false; window.delegate = self; window.contentView = content

        let stage = NSView(frame: CGRect(x: 18, y: 16, width: 608, height: 332)); stage.wantsLayer = true; stage.layer?.cornerRadius = 12; stage.layer?.masksToBounds = true
        stage.layer?.backgroundColor = NSColor(srgbRed: 0.06, green: 0.075, blue: 0.10, alpha: 1).cgColor; stage.layer?.borderWidth = 1; stage.layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        content.addSubview(stage)
        playerView.frame = stage.bounds; playerView.player = AVPlayer(playerItem: AVPlayerItem(asset: asset)); playerView.controlsStyle = .none; stage.addSubview(playerView)
        poster.frame = stage.bounds; poster.imageScaling = .scaleProportionallyUpOrDown; poster.isHidden = true; stage.addSubview(poster)
        if let initialFrame { showPoster(initialFrame) }
        else {
            Task {
                let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1240, height: 656)
                if let img = try? await g.image(at: .zero), playerView.player?.rate == 0, trimBar.start == 0, trimBar.end == duration { showPoster(img.image) }
            }
        }

        let card = CardView(frame: CGRect(x: 18, y: 360, width: 608, height: 48), radius: 11); content.addSubview(card)
        playBtn.target = self; playBtn.action = #selector(playPause); playBtn.cornerRadius = 15; playBtn.frame = CGRect(x: 10, y: 9, width: 30, height: 30); card.addSubview(playBtn)
        trimBar.frame = CGRect(x: 50, y: 10, width: 546, height: 28); trimBar.duration = duration; trimBar.end = duration
        trimBar.changed = { [weak self] pt in
            guard let self else { return }; self.poster.isHidden = true; self.playerView.player?.pause(); self.playBtn.symbolName = "play.fill"
            self.playerView.player?.seek(to: self.time(pt), toleranceBefore: .zero, toleranceAfter: .zero); self.updateTiming()
        }
        card.addSubview(trimBar)

        timing.frame = CGRect(x: 20, y: 428, width: 170, height: 18); content.addSubview(timing)
        status.frame = CGRect(x: 192, y: 428, width: 200, height: 18); status.lineBreakMode = .byTruncatingTail
        status.stringValue = interrupted ? t("录制中断，已保留可用片段。", "Interrupted · Kept valid clips.") : ""; content.addSubview(status)
        save.title = t("保存 \(format.ext.uppercased())", "Save \(format.ext.uppercased())"); save.target = self; save.action = #selector(saveFile); save.fontSize = 12.5; save.frame = CGRect(x: 398, y: 420, width: 102, height: 32); content.addSubview(save)
        copy.title = format == .mp4 ? t("复制视频", "Copy Video") : t("复制 GIF", "Copy GIF"); copy.target = self; copy.action = #selector(copyFile); copy.fontSize = 12.5; copy.frame = CGRect(x: 508, y: 420, width: 118, height: 32); content.addSubview(copy)
        updateTiming(); window.center()
    }

    private func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }
    private func updateTiming() { timing.stringValue = String(format: "%.2f – %.2f 秒  (%.1fs)", trimBar.start, trimBar.end, max(0, trimBar.end - trimBar.start)) }
    private func showPoster(_ img: CGImage) { poster.image = NSImage(cgImage: img, size: CGSize(width: img.width, height: img.height)); poster.isHidden = false }

    @objc private func playPause() {
        poster.isHidden = true; guard let p = playerView.player else { return }
        if p.rate != 0 { p.pause(); playBtn.symbolName = "play.fill"; return }
        if let boundary { p.removeTimeObserver(boundary) }
        boundary = p.addBoundaryTimeObserver(forTimes: [NSValue(time: time(trimBar.end))], queue: .main) { [weak self, weak p] in p?.pause(); Task { @MainActor in self?.playBtn.symbolName = "play.fill" } }
        p.seek(to: time(trimBar.start), toleranceBefore: .zero, toleranceAfter: .zero); p.play(); playBtn.symbolName = "pause.fill"
    }

    @objc private func saveFile() { export(toClipboard: false) }
    @objc private func copyFile() { export(toClipboard: true) }

    private func export(toClipboard: Bool) {
        guard !exporting else { return }
        let stem = PNGFiles.stem(rule: prefs.rule), dir: URL; var name = stem
        if toClipboard { dir = folder; name += " " + String(UUID().uuidString.prefix(6)) }
        else if let d = prefs.directory { dir = d }
        else {
            let p = NSSavePanel(); p.allowedContentTypes = [format.type]; p.nameFieldStringValue = stem + "." + format.ext
            guard p.runModal() == .OK, let u = p.url else { return }; dir = u.deletingLastPathComponent(); name = u.deletingPathExtension().lastPathComponent
        }
        exporting = true; save.isEnabled = false; copy.isEnabled = false; status.stringValue = t("正在导出…", "Exporting…")
        let tmp = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(format.ext), s = trimBar.start, e = trimBar.end
        Task {
            defer { try? FileManager.default.removeItem(at: tmp); exporting = false; save.isEnabled = true; copy.isEnabled = true }
            do {
                try await MovieExport.write(asset, from: s, to: e, as: format, at: tmp)
                let out = try PNGFiles.save(file: tmp, in: dir, stem: name, extension: format.ext)
                if toClipboard {
                    let b = NSPasteboard.general; b.clearContents()
                    if format == .gif, let data = try? Data(contentsOf: out) { guard b.setData(data, forType: .init(UTType.gif.identifier)) else { throw CaptureError.output }; try? FileManager.default.removeItem(at: out) }
                    else { guard b.writeObjects([out as NSURL]) else { throw CaptureError.output }; clipboardFile = out }
                }
                status.stringValue = toClipboard ? t("已复制到剪贴板", "Copied to clipboard") : t("已保存 \(out.lastPathComponent)", "Saved \(out.lastPathComponent)")
            } catch { status.stringValue = error.localizedDescription; status.toolTip = error.localizedDescription }
        }
    }

    func windowShouldClose(_ s: NSWindow) -> Bool { !exporting }
    func windowWillClose(_ n: Notification) {
        playerView.player?.pause(); if let boundary { playerView.player?.removeTimeObserver(boundary); self.boundary = nil }; playerView.player = nil
        if let cf = clipboardFile, let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for u in all where u != cf { try? FileManager.default.removeItem(at: u) }
        } else { try? FileManager.default.removeItem(at: folder) }
    }
}

final class TrimBar: NSView {
    var duration: Double = 1, start: Double = 0, end: Double = 1, changed: (Double) -> Void = { _ in }
    private var editsStart = true
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance), accent = dark ? frameBlue : glintBlue
        let track = CGRect(x: 6, y: 4, width: bounds.width - 12, height: bounds.height - 8)
        GlintTheme.controlFill.setFill(); rounded(track, 6).fill()
        NSColor.labelColor.withAlphaComponent(dark ? 0.12 : 0.08).setFill()
        for tx in stride(from: track.minX + 10, to: track.maxX - 10, by: 14) { CGRect(x: tx, y: track.minY + 5, width: 1, height: track.height - 10).fill() }
        let l = pos(start), r = pos(end), act = CGRect(x: l, y: track.minY, width: max(12, r - l), height: track.height)
        accent.withAlphaComponent(dark ? 0.22 : 0.15).setFill(); rounded(act, 5).fill()
        accent.setFill(); CGRect(x: l, y: track.minY, width: act.width, height: 2).fill(); CGRect(x: l, y: track.maxY - 2, width: act.width, height: 2).fill()
        for x in [l, r] {
            accent.setFill(); rounded(CGRect(x: x - 6, y: 1, width: 12, height: bounds.height - 2), 4).fill()
            NSColor.white.withAlphaComponent(0.92).setFill(); rounded(CGRect(x: x - 1, y: 8, width: 2, height: bounds.height - 16), 1).fill()
        }
    }
    override func mouseDown(with e: NSEvent) { let x = convert(e.locationInWindow, from: nil).x; editsStart = abs(x - pos(start)) <= abs(x - pos(end)); update(x) }
    override func mouseDragged(with e: NSEvent) { update(convert(e.locationInWindow, from: nil).x) }
    private func pos(_ s: Double) -> CGFloat { 6 + CGFloat(min(1, max(0, s / max(0.01, duration)))) * (bounds.width - 12) }
    private func update(_ x: CGFloat) {
        let v = Double(min(1, max(0, (x - 6) / max(1, bounds.width - 12)))) * duration, minSpan = min(0.2, duration)
        if editsStart { start = min(v, max(0, end - minSpan)); changed(start) }
        else { end = max(v, min(duration, start + minSpan)); changed(end) }
        needsDisplay = true
    }
}
