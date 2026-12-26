import AppKit
@preconcurrency import AVFoundation
import AVKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum MovieFormat: Int {
    case mp4, gif
    var type: UTType { self == .mp4 ? .mpeg4Movie : .gif }
    var ext: String { self == .mp4 ? "mp4" : "gif" }
}

struct MovieOptions {
    var format = MovieFormat.mp4
    var sound = false
    var microphone = false
    var camera = false
    var cursor = true

    static func load() -> MovieOptions {
        let d = UserDefaults.standard
        return MovieOptions(
            format: MovieFormat(rawValue: d.integer(forKey: "rec-format")) ?? .mp4,
            sound: d.bool(forKey: "rec-sound"),
            microphone: d.bool(forKey: "rec-mic"),
            camera: d.bool(forKey: "rec-camera"),
            cursor: d.object(forKey: "rec-cursor") == nil ? true : d.bool(forKey: "rec-cursor")
        )
    }

    func save() {
        let d = UserDefaults.standard
        d.set(format.rawValue, forKey: "rec-format")
        d.set(sound, forKey: "rec-sound")
        d.set(microphone, forKey: "rec-mic")
        d.set(camera, forKey: "rec-camera")
        d.set(cursor, forKey: "rec-cursor")
    }
}

private final class OptionTile: NSButton {
    let iconName: String
    let labelText: String
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }

    init(icon: String, title: String, on: Bool = false) {
        self.iconName = icon
        self.labelText = title
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.toggle)
        state = on ? .on : .off
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let active = state == .on && isEnabled
        let accent = dark ? frameBlue : glintBlue
        let shape = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 10)

        let fill: NSColor
        let border: NSColor
        if active {
            fill = accent.withAlphaComponent(dark ? 0.20 : 0.11)
            border = accent.withAlphaComponent(dark ? 0.55 : 0.45)
        } else {
            fill = hover && isEnabled ? GlintTheme.controlHover : GlintTheme.cardFill
            border = GlintTheme.cardBorder
        }
        fill.setFill()
        shape.fill()
        border.setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let alpha: CGFloat = isEnabled ? 1.0 : 0.38
        let iconTint = (active ? accent : NSColor.secondaryLabelColor).withAlphaComponent(alpha)
        let textTint = (active ? NSColor.labelColor : NSColor.secondaryLabelColor).withAlphaComponent(alpha)

        if let img = symbol(iconName, labelText, size: 14, weight: active ? .semibold : .medium) {
            let iconRect = CGRect(x: 12, y: (bounds.height - img.size.height) / 2,
                                  width: img.size.width, height: img.size.height)
            drawTinted(img, in: iconRect, color: iconTint)
        }

        let font = NSFont.systemFont(ofSize: 12.5, weight: active ? .semibold : .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textTint]
        let size = (labelText as NSString).size(withAttributes: attrs)
        (labelText as NSString).draw(at: CGPoint(x: 36, y: (bounds.height - size.height) / 2), withAttributes: attrs)

        if active, let check = symbol("checkmark.circle.fill", "", size: 12, weight: .semibold) {
            let r = CGRect(x: bounds.width - 22, y: (bounds.height - check.size.height) / 2,
                           width: check.size.width, height: check.size.height)
            drawTinted(check, in: r, color: accent)
        }
    }
}

@MainActor
final class RecordSetup: NSViewController {
    private let format = NSSegmentedControl(labels: ["MP4", "GIF"], trackingMode: .selectOne, target: nil, action: nil)
    private let sound = OptionTile(icon: "speaker.wave.2", title: "系统声音")
    private let mic = OptionTile(icon: "mic", title: "麦克风")
    private let camera = OptionTile(icon: "video", title: "摄像头")
    private let cursor = OptionTile(icon: "cursorarrow", title: "鼠标指针", on: true)
    private let onStart: (MovieOptions) -> Void

    init(onStart: @escaping (MovieOptions) -> Void) {
        self.onStart = onStart
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let size = CGSize(width: 298, height: 214)
        view = CanvasView(frame: CGRect(origin: .zero, size: size))
        preferredContentSize = size

        let title = NSTextField(labelWithString: "录制选区")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.frame = CGRect(x: 16, y: 16, width: 112, height: 22)
        view.addSubview(title)

        let saved = MovieOptions.load()
        format.frame = CGRect(x: 174, y: 14, width: 108, height: 24)
        format.selectedSegment = saved.format.rawValue
        format.target = self
        format.action = #selector(changeFormat)
        view.addSubview(format)

        sound.state = saved.sound ? .on : .off
        mic.state = saved.microphone ? .on : .off
        camera.state = saved.camera ? .on : .off
        cursor.state = saved.cursor ? .on : .off
        changeFormat()

        let tiles = [sound, mic, camera, cursor]
        for (index, tile) in tiles.enumerated() {
            let col = index % 2
            let row = index / 2
            tile.frame = CGRect(x: 16 + CGFloat(col) * 137, y: 52 + CGFloat(row) * 52, width: 129, height: 44)
            tile.target = self
            tile.action = #selector(toggleTile(_:))
            view.addSubview(tile)
        }

        let start = ActionPillButton(title: "开始录制", symbol: "record.circle.fill", style: .destructive,
                                     target: self, action: #selector(start))
        start.cornerRadius = 9
        start.fontSize = 13
        start.frame = CGRect(x: 16, y: 162, width: 266, height: 36)
        view.addSubview(start)
    }

    @objc private func toggleTile(_ sender: NSButton) { sender.needsDisplay = true }

    @objc private func changeFormat() {
        let mp4 = format.selectedSegment == 0
        sound.isEnabled = mp4
        mic.isEnabled = mp4
        sound.needsDisplay = true
        mic.needsDisplay = true
    }

    @objc private func start() {
        let kind: MovieFormat = format.selectedSegment == 0 ? .mp4 : .gif
        let options = MovieOptions(format: kind, sound: kind == .mp4 && sound.state == .on,
                                   microphone: kind == .mp4 && mic.state == .on, camera: camera.state == .on,
                                   cursor: cursor.state == .on)
        options.save()
        onStart(options)
    }
}

enum MovieExport {
    static func joined(_ files: [URL]) async throws -> AVMutableComposition {
        let result = AVMutableComposition()
        var offset = CMTime.zero
        for file in files {
            let asset = AVURLAsset(url: file)
            let video = try await asset.loadTracks(withMediaType: .video)
            guard let videoTrack = video.first else { continue }
            let length = try await asset.load(.duration)
            guard length.seconds.isFinite, length.seconds > 0 else { continue }
            let range = CMTimeRange(start: .zero, duration: length)
            for type in [AVMediaType.video, .audio] {
                let tracks = type == .video ? [videoTrack] : try await asset.loadTracks(withMediaType: type)
                for (i, track) in tracks.enumerated() {
                    let existing = result.tracks(withMediaType: type)
                    guard let destination = i < existing.count ? existing[i] :
                            result.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                    else { throw CaptureError.output }
                    let available = CMTimeRangeGetIntersection(range, otherRange: try await track.load(.timeRange))
                    if !available.isEmpty {
                        try destination.insertTimeRange(available, of: track, at: offset + available.start)
                    }
                }
            }
            offset = offset + length
        }
        guard offset.seconds > 0 else { throw CaptureError.output }
        return result
    }

    static func write(_ asset: AVAsset, from start: Double, to end: Double, as format: MovieFormat, at url: URL) async throws {
        guard start >= 0, end > start, end.isFinite else { throw CaptureError.output }
        let begin = CMTime(seconds: start, preferredTimescale: 600)
        let duration = CMTime(seconds: end - start, preferredTimescale: 600)
        switch format {
        case .mp4:
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
                throw CaptureError.output
            }
            export.timeRange = CMTimeRange(start: begin, duration: duration)
            if #available(macOS 15, *) { try await export.export(to: url, as: .mp4) }
            else {
                export.outputFileType = .mp4
                export.outputURL = url
                await export.export()
                guard export.status == .completed else { throw export.error ?? CaptureError.output }
            }
        case .gif:
            let seconds = end - start
            let count = max(1, min(450, Int(ceil(seconds * 12))))
            let delay = seconds / Double(count)
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, count, nil)
            else { throw CaptureError.output }
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 960)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
            let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: max(0.03, delay)]] as CFDictionary
            for i in 0..<count {
                let time = CMTime(seconds: start + Double(i) * delay, preferredTimescale: 600)
                let generated = try await generator.image(at: time)
                CGImageDestinationAddImage(destination, generated.image, properties)
            }
            guard CGImageDestinationFinalize(destination) else { throw CaptureError.output }
        }
    }
}

private final class RecordIndicatorDot: NSView {
    var paused = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let color = paused ? NSColor.systemOrange : glintRed
        color.withAlphaComponent(0.26).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        color.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3)).fill()
    }
}

/// Click-through recording boundary indicator + sleek 3-2-1 countdown badge (excluded from SCContentFilter).
final class RecordFrameView: NSView {
    var paused = false { didSet { needsDisplay = true } }
    var countdown: Int? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let borderRect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let color = paused ? NSColor.systemOrange : glintRed
        let path = NSBezierPath(roundedRect: borderRect, xRadius: 3, yRadius: 3)
        color.withAlphaComponent(0.92).setStroke()
        path.lineWidth = 2.0
        if paused {
            let dashes: [CGFloat] = [6, 4]
            path.setLineDash(dashes, count: 2, phase: 0)
        }
        path.stroke()

        if let countdown {
            let side: CGFloat = 76
            let badgeRect = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.86).setFill()
            NSBezierPath(ovalIn: badgeRect).fill()
            NSColor.white.withAlphaComponent(0.16).setStroke()
            let ring = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 1.2
            ring.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let num = "\(countdown)" as NSString
            let size = num.size(withAttributes: attrs)
            num.draw(at: CGPoint(x: badgeRect.midX - size.width / 2, y: badgeRect.midY - size.height / 2),
                     withAttributes: attrs)

            let hint = "Esc 取消" as NSString
            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.92)
            ]
            let hs = hint.size(withAttributes: hintAttrs)
            let pill = CGRect(x: bounds.midX - (hs.width + 18) / 2, y: badgeRect.maxY + 10,
                              width: hs.width + 18, height: 22)
            NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.82).setFill()
            rounded(pill, 11).fill()
            hint.draw(at: CGPoint(x: pill.midX - hs.width / 2, y: pill.midY - hs.height / 2), withAttributes: hintAttrs)
        }
    }
}

@MainActor
final class RecordFrameOverlay {
    let panel: NSPanel
    let view: RecordFrameView

    init(frame: CGRect) {
        let outer = frame.insetBy(dx: -3, dy: -3)
        panel = NSPanel(contentRect: outer, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        view = RecordFrameView(frame: CGRect(origin: .zero, size: outer.size))
        panel.contentView = view
    }

    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }
}

final class RecordingBar: NSView {
    let timer = NSTextField(labelWithString: "00:00")
    let pause = ActionPillButton(title: "暂停", symbol: "pause.fill", style: .secondary)
    let discard = ToolbarButton(icon: "trash", label: "放弃", hint: "放弃录制")
    let stop = ActionPillButton(title: "停止", symbol: "stop.fill", style: .destructive)
    private let indicator = RecordIndicatorDot()
    private let material = NSVisualEffectView()

    override var isFlipped: Bool { true }

    init(size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.cornerRadius = size.height / 2
        layer?.masksToBounds = true
        layer?.borderWidth = 1

        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        material.material = .popover
        material.state = .active
        addSubview(material)

        let grip = ShelfGrip(frame: CGRect(x: 8, y: 5, width: 16, height: size.height - 10))
        grip.movesWindow = true
        grip.toolTip = "拖动录制控制条"
        addSubview(grip)

        indicator.frame = CGRect(x: 28, y: (size.height - 14) / 2, width: 14, height: 14)
        addSubview(indicator)

        timer.font = .monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        timer.alignment = .left
        timer.frame = CGRect(x: 47, y: (size.height - 18) / 2, width: 52, height: 18)
        addSubview(timer)

        addSubview(HairlineView(frame: CGRect(x: 102, y: 12, width: 1, height: size.height - 24)))

        pause.cornerRadius = 14
        pause.fontSize = 12
        pause.frame = CGRect(x: 112, y: (size.height - 28) / 2, width: 70, height: 28)
        addSubview(pause)

        discard.accent = .secondaryLabelColor
        discard.frame = CGRect(x: 186, y: (size.height - 28) / 2, width: 28, height: 28)
        addSubview(discard)

        stop.cornerRadius = 14
        stop.fontSize = 12
        stop.frame = CGRect(x: size.width - 84, y: (size.height - 28) / 2, width: 76, height: 28)
        addSubview(stop)
        updateSurface()
    }

    func setPaused(_ paused: Bool) {
        indicator.paused = paused
        pause.title = paused ? "继续" : "暂停"
        pause.symbolName = paused ? "play.fill" : "pause.fill"
        pause.needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurface()
    }

    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = GlintTheme.hudSurface.cgColor
            layer?.borderColor = GlintTheme.hudBorder.cgColor
            material.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : 0.30
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

@available(macOS 15, *)
@MainActor
final class RegionRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private let stream: SCStream
    private let controls: NSPanel
    private let bar: RecordingBar
    private let frameOverlay: RecordFrameOverlay?
    private var timerLabel: NSTextField { bar.timer }
    private var pause: ActionPillButton { bar.pause }
    private var discard: ToolbarButton { bar.discard }
    private var stop: ActionPillButton { bar.stop }
    private let folder: URL
    private var timer: Timer?
    private var segment: (SCRecordingOutput, URL)?
    private var files: [URL] = []
    private var elapsed: Double = 0
    private var ending = false
    private var discarded = false
    private var active = false
    private var lastError: Error?
    private var finished = false
    private let completion: ([URL], URL, Error?, Bool) -> Void

    static func panel(at anchor: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: anchor, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        let bar = RecordingBar(size: anchor.size)
        bar.pause.isEnabled = false
        bar.stop.isEnabled = false
        panel.contentView = bar
        return panel
    }

    init(filter: SCContentFilter, config: SCStreamConfiguration, controls: NSPanel,
         frameOverlay: RecordFrameOverlay? = nil,
         completion: @escaping ([URL], URL, Error?, Bool) -> Void) throws {
        guard let bar = controls.contentView as? RecordingBar else { throw CaptureError.output }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Glint-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        self.completion = completion
        let proxy = StreamDelegateProxy()
        stream = SCStream(filter: filter, configuration: config, delegate: proxy)
        self.controls = controls
        self.bar = bar
        self.frameOverlay = frameOverlay
        super.init()
        proxy.recorder = self
        streamDelegate = proxy
        pause.target = self
        pause.action = #selector(toggle)
        pause.isEnabled = false
        discard.target = self
        discard.action = #selector(discardRecording)
        stop.target = self
        stop.action = #selector(finish)
        stop.isEnabled = true
    }

    private var streamDelegate: StreamDelegateProxy?

    func start() {
        controls.orderFrontRegardless()
        Task {
            do {
                try addSegment()
                try await stream.startCapture()
                if ending { try? await stream.stopCapture() }
            } catch {
                lastError = error
                segment = nil
                await finishStream()
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.24, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateTime() }
        }
    }

    private func addSegment() throws {
        let config = SCRecordingOutputConfiguration()
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        config.outputURL = url
        config.outputFileType = .mp4
        config.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: config, delegate: self)
        segment = (output, url)
        do { try stream.addRecordingOutput(output) }
        catch { segment = nil; throw error }
    }

    @objc private func toggle() {
        guard !ending else { return }
        pause.isEnabled = false
        if let (output, _) = segment {
            do { try stream.removeRecordingOutput(output) }
            catch { lastError = error; finish() }
        } else {
            bar.setPaused(false)
            frameOverlay?.view.paused = false
            do { try addSegment() }
            catch { lastError = error; finish() }
        }
    }

    @objc private func discardRecording() {
        guard !ending else { return }
        discarded = true
        finish()
    }

    @objc func finish() {
        guard !ending else { return }
        ending = true
        pause.isEnabled = false
        discard.isEnabled = false
        stop.isEnabled = false
        stop.title = discarded ? "已取消" : "完成中"
        stop.needsDisplay = true
        if let (output, _) = segment, active {
            do { try stream.removeRecordingOutput(output); return }
            catch { lastError = error }
        }
        Task { await finishStream() }
    }

    private func updateTime() {
        let current = segment?.0.recordedDuration.seconds ?? 0
        let total = Int(elapsed + (current.isFinite ? max(0, current) : 0))
        timerLabel.stringValue = String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func finishStream() async {
        guard !finished else { return }
        finished = true
        try? await stream.stopCapture()
        timer?.invalidate()
        controls.orderOut(nil)
        frameOverlay?.close()
        if let (output, url) = segment, output.recordedDuration.seconds > 0,
           FileManager.default.fileExists(atPath: url.path) { files.append(url) }
        segment = nil
        if discarded {
            try? FileManager.default.removeItem(at: folder)
            completion([], folder, nil, true)
        } else {
            completion(files, folder, lastError, false)
        }
    }

    private func segmentEnded(_ output: SCRecordingOutput, error: Error?) {
        guard !finished, let (current, url) = segment, current === output else { return }
        let duration = output.recordedDuration.seconds
        active = false
        segment = nil
        if error == nil, FileManager.default.fileExists(atPath: url.path) {
            elapsed += duration.isFinite ? max(0, duration) : 0
            files.append(url)
        }
        if let error { lastError = error; ending = true }
        if ending { Task { await finishStream() } }
        else { bar.setPaused(true); frameOverlay?.view.paused = true; pause.isEnabled = true; updateTime() }
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            guard segment?.0 === recordingOutput else { return }
            active = true
            pause.isEnabled = !ending
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in segmentEnded(recordingOutput, error: nil) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in segmentEnded(recordingOutput, error: error) }
    }

    fileprivate func interrupted(_ error: Error) {
        guard !finished else { return }
        lastError = error
        ending = true
        Task { await finishStream() }
    }
}

@available(macOS 15, *)
private final class StreamDelegateProxy: NSObject, SCStreamDelegate {
    weak var recorder: RegionRecorder?
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in recorder?.interrupted(error) }
    }
}

@MainActor
final class CameraTile {
    let window: NSPanel
    private let session = AVCaptureSession()
    private let worker = DispatchQueue(label: "org.glint.camera")

    init(frame: CGRect) throws {
        guard let device = AVCaptureDevice.default(for: .video) else { throw CaptureError.output }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CaptureError.output }
        session.addInput(input)
        window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        layer.cornerRadius = 11
        layer.masksToBounds = true
        view.layer?.addSublayer(layer)
        window.contentView = view
        window.orderFrontRegardless()
        worker.async { [session] in session.startRunning() }
    }

    func close() {
        window.orderOut(nil)
        worker.async { [session] in session.stopRunning() }
    }
}

@MainActor
final class MovieReview: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: NSView
    private let playerView = AVPlayerView()
    private let poster = NSImageView()
    private let asset: AVAsset
    private let duration: Double
    private let format: MovieFormat
    private let folder: URL
    private let prefs: Preferences
    private let playButton = ActionPillButton(title: "", symbol: "play.fill", style: .secondary)
    private let trimBar = TrimBar()
    private let timing = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let save = ActionPillButton(title: "", symbol: "arrow.down.to.line", style: .secondary)
    private let copy = ActionPillButton(title: "", symbol: "doc.on.doc", style: .primary)
    private var exporting = false
    private var playbackBoundary: Any?
    private var clipboardFile: URL?

    init(asset: AVAsset, duration: Double, format: MovieFormat, folder: URL, preferences: Preferences,
         interrupted: Bool = false, initialFrame: CGImage? = nil) {
        self.asset = asset
        self.duration = duration
        self.format = format
        self.folder = folder
        prefs = preferences
        let frame = CGRect(x: 0, y: 0, width: 644, height: 472)
        content = CanvasView(frame: frame)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Glint · 录制预览"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content

        // Framed studio video stage
        let stage = NSView(frame: CGRect(x: 18, y: 16, width: 608, height: 332))
        stage.wantsLayer = true
        stage.layer?.cornerRadius = 12
        stage.layer?.masksToBounds = true
        stage.layer?.backgroundColor = NSColor(srgbRed: 0.06, green: 0.075, blue: 0.10, alpha: 1).cgColor
        stage.layer?.borderWidth = 1
        stage.layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        content.addSubview(stage)

        playerView.frame = stage.bounds
        playerView.player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        playerView.controlsStyle = .none
        stage.addSubview(playerView)
        poster.frame = stage.bounds
        poster.imageScaling = .scaleProportionallyUpOrDown
        poster.isHidden = true
        stage.addSubview(poster)

        if let initialFrame {
            showPoster(initialFrame)
        } else {
            Task {
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 1240, height: 656)
                if let frame = try? await generator.image(at: .zero), playerView.player?.rate == 0,
                   trimBar.start == 0, trimBar.end == duration { showPoster(frame.image) }
            }
        }

        // Timeline scrubber card
        let scrubberCard = CardView(frame: CGRect(x: 18, y: 360, width: 608, height: 48), radius: 11)
        content.addSubview(scrubberCard)

        playButton.target = self
        playButton.action = #selector(playPause)
        playButton.cornerRadius = 15
        playButton.frame = CGRect(x: 10, y: 9, width: 30, height: 30)
        playButton.toolTip = "播放或暂停选段"
        scrubberCard.addSubview(playButton)

        trimBar.frame = CGRect(x: 50, y: 10, width: 546, height: 28)
        trimBar.duration = duration
        trimBar.end = duration
        trimBar.changed = { [weak self] point in
            guard let self else { return }
            self.poster.isHidden = true
            self.playerView.player?.pause()
            self.playButton.symbolName = "play.fill"
            self.playerView.player?.seek(to: self.time(point), toleranceBefore: .zero, toleranceAfter: .zero)
            self.updateTiming()
        }
        scrubberCard.addSubview(trimBar)

        // Bottom footer bar
        timing.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timing.textColor = .labelColor
        timing.frame = CGRect(x: 20, y: 428, width: 170, height: 18)
        content.addSubview(timing)

        status.font = .systemFont(ofSize: 11.5)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.frame = CGRect(x: 192, y: 428, width: 200, height: 18)
        status.stringValue = interrupted ? "录制中断，已保留可用片段。" : ""
        content.addSubview(status)

        save.title = "保存 \(format.ext.uppercased())"
        save.target = self
        save.action = #selector(saveFile)
        save.cornerRadius = 8
        save.fontSize = 12.5
        save.frame = CGRect(x: 398, y: 420, width: 102, height: 32)
        content.addSubview(save)

        copy.title = format == .mp4 ? "复制视频" : "复制 GIF"
        copy.target = self
        copy.action = #selector(copyFile)
        copy.cornerRadius = 8
        copy.fontSize = 12.5
        copy.frame = CGRect(x: 508, y: 420, width: 118, height: 32)
        content.addSubview(copy)

        updateTiming()
        window.center()
    }

    private func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
    private func updateTiming() {
        let span = max(0, trimBar.end - trimBar.start)
        timing.stringValue = String(format: "%.2f – %.2f 秒  (%.1fs)", trimBar.start, trimBar.end, span)
    }

    @objc private func playPause() {
        poster.isHidden = true
        guard let player = playerView.player else { return }
        if player.rate != 0 {
            player.pause()
            playButton.symbolName = "play.fill"
            return
        }
        if let playbackBoundary { player.removeTimeObserver(playbackBoundary) }
        playbackBoundary = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time(trimBar.end))], queue: .main) {
            [weak self, weak player] in
            player?.pause()
            Task { @MainActor in self?.playButton.symbolName = "play.fill" }
        }
        player.seek(to: time(trimBar.start), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        playButton.symbolName = "pause.fill"
    }

    private func showPoster(_ frame: CGImage) {
        poster.image = NSImage(cgImage: frame, size: CGSize(width: frame.width, height: frame.height))
        poster.isHidden = false
    }

    @objc private func saveFile() { export(toClipboard: false) }
    @objc private func copyFile() { export(toClipboard: true) }

    private func export(toClipboard: Bool) {
        guard !exporting else { return }
        let stem = PNGFiles.stem(rule: prefs.rule)
        let directory: URL
        var name = stem
        if toClipboard {
            directory = folder
            name += " " + String(UUID().uuidString.prefix(6))
        } else if let configured = prefs.directory {
            directory = configured
        } else {
            let picker = NSSavePanel()
            picker.allowedContentTypes = [format.type]
            picker.nameFieldStringValue = stem + "." + format.ext
            guard picker.runModal() == .OK, let url = picker.url else { return }
            directory = url.deletingLastPathComponent()
            name = url.deletingPathExtension().lastPathComponent
        }
        exporting = true
        save.isEnabled = false
        copy.isEnabled = false
        status.stringValue = "正在导出…"
        let temporary = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(format.ext)
        let start = trimBar.start, finish = trimBar.end
        Task {
            defer {
                try? FileManager.default.removeItem(at: temporary)
                exporting = false
                save.isEnabled = true
                copy.isEnabled = true
            }
            do {
                try await MovieExport.write(asset, from: start, to: finish, as: format, at: temporary)
                let output = try PNGFiles.save(file: temporary, in: directory, stem: name, extension: format.ext)
                if toClipboard {
                    let board = NSPasteboard.general
                    board.clearContents()
                    if format == .gif, let data = try? Data(contentsOf: output) {
                        guard board.setData(data, forType: .init(UTType.gif.identifier)) else { throw CaptureError.output }
                        try? FileManager.default.removeItem(at: output)
                    } else {
                        guard board.writeObjects([output as NSURL]) else { throw CaptureError.output }
                        clipboardFile = output
                    }
                }
                status.stringValue = toClipboard ? "已复制到剪贴板" : "已保存 \(output.lastPathComponent)"
            } catch {
                status.stringValue = error.localizedDescription
                status.toolTip = error.localizedDescription
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !exporting }
    func windowWillClose(_ notification: Notification) {
        playerView.player?.pause()
        if let playbackBoundary { playerView.player?.removeTimeObserver(playbackBoundary) }
        playbackBoundary = nil
        playerView.player = nil
        if let clipboardFile, let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for entry in entries where entry != clipboardFile { try? FileManager.default.removeItem(at: entry) }
        } else {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

final class TrimBar: NSView {
    var duration: Double = 1
    var start: Double = 0
    var end: Double = 1
    var changed: (Double) -> Void = { _ in }
    private var editsStart = true
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = GlintTheme.isDark(effectiveAppearance)
        let accent = dark ? frameBlue : glintBlue
        let track = CGRect(x: 6, y: 4, width: bounds.width - 12, height: bounds.height - 8)
        GlintTheme.controlFill.setFill()
        rounded(track, 6).fill()

        // Subtle filmstrip tick marks
        NSColor.labelColor.withAlphaComponent(dark ? 0.12 : 0.08).setFill()
        let step: CGFloat = 14
        var tx = track.minX + 10
        while tx < track.maxX - 10 {
            CGRect(x: tx, y: track.minY + 5, width: 1, height: track.height - 10).fill()
            tx += step
        }

        let left = position(start), right = position(end)
        let active = CGRect(x: left, y: track.minY, width: max(12, right - left), height: track.height)
        accent.withAlphaComponent(dark ? 0.22 : 0.15).setFill()
        rounded(active, 5).fill()

        // Top and bottom active accent rails
        accent.setFill()
        CGRect(x: left, y: track.minY, width: active.width, height: 2).fill()
        CGRect(x: left, y: track.maxY - 2, width: active.width, height: 2).fill()

        // Tactile rounded grabber handles
        for x in [left, right] {
            let handleRect = CGRect(x: x - 6, y: 1, width: 12, height: bounds.height - 2)
            accent.setFill()
            rounded(handleRect, 4).fill()
            NSColor.white.withAlphaComponent(0.92).setFill()
            rounded(CGRect(x: x - 1, y: 8, width: 2, height: bounds.height - 16), 1).fill()
        }
    }

    private func position(_ seconds: Double) -> CGFloat {
        8 + CGFloat(seconds / max(0.001, duration)) * (bounds.width - 16)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let x = convert(event.locationInWindow, from: nil).x
        editsStart = abs(x - position(start)) < abs(x - position(end))
        change(seconds(at: x))
    }

    override func mouseDragged(with event: NSEvent) { change(seconds(at: convert(event.locationInWindow, from: nil).x)) }

    override func keyDown(with event: NSEvent) {
        guard [123, 124].contains(event.keyCode) else { super.keyDown(with: event); return }
        editsStart = !event.modifierFlags.contains(.shift)
        change((editsStart ? start : end) + (event.keyCode == 123 ? -0.1 : 0.1))
    }

    private func seconds(at x: CGFloat) -> Double { Double((x - 8) / max(1, bounds.width - 16)) * duration }
    private func change(_ value: Double) {
        let minimum = min(0.1, duration)
        if editsStart { start = min(max(0, value), end - minimum) }
        else { end = max(min(value, duration), start + minimum) }
        let target = editsStart ? start : end
        setAccessibilityValue(String(format: "%.2f 至 %.2f 秒", start, end))
        changed(target)
        needsDisplay = true
    }
}
