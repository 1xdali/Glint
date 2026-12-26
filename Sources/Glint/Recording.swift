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
}

@MainActor
final class RecordSetup: NSViewController {
    private let format = NSSegmentedControl(labels: ["MP4", "GIF"], trackingMode: .selectOne, target: nil, action: nil)
    private let sound = NSButton(checkboxWithTitle: "系统声音", target: nil, action: nil)
    private let mic = NSButton(checkboxWithTitle: "麦克风", target: nil, action: nil)
    private let camera = NSButton(checkboxWithTitle: "摄像头", target: nil, action: nil)
    private let cursor = NSButton(checkboxWithTitle: "鼠标指针", target: nil, action: nil)
    private let onStart: (MovieOptions) -> Void

    init(onStart: @escaping (MovieOptions) -> Void) {
        self.onStart = onStart
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let size = CGSize(width: 281, height: 176)
        view = FlippedView(frame: CGRect(origin: .zero, size: size))
        preferredContentSize = size
        let title = NSTextField(labelWithString: "录制选区")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.frame = CGRect(x: 16, y: 15, width: 112, height: 25)
        view.addSubview(title)
        format.frame = CGRect(x: 136, y: 14, width: 128, height: 24)
        format.selectedSegment = 0
        format.target = self
        format.action = #selector(changeFormat)
        view.addSubview(format)
        for (index, button) in [sound, mic, camera, cursor].enumerated() {
            button.frame = CGRect(x: 17 + 126 * (index % 2), y: 52 + 32 * (index / 2), width: 121, height: 24)
            view.addSubview(button)
        }
        cursor.state = .on
        let start = NSButton(title: "开始录制", target: self, action: #selector(start))
        start.bezelColor = glintBlue
        start.frame = CGRect(x: 15, y: 124, width: 251, height: 33)
        view.addSubview(start)
    }

    @objc private func changeFormat() {
        sound.isEnabled = format.selectedSegment == 0
        mic.isEnabled = sound.isEnabled
    }

    @objc private func start() {
        let kind: MovieFormat = format.selectedSegment == 0 ? .mp4 : .gif
        onStart(MovieOptions(format: kind, sound: kind == .mp4 && sound.state == .on,
                             microphone: kind == .mp4 && mic.state == .on, camera: camera.state == .on,
                             cursor: cursor.state == .on))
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

final class RecordingBar: NSVisualEffectView {
    let timer = NSTextField(labelWithString: "00:00")
    let pause = NSButton()
    let stop = NSButton()

    init(size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        material = .popover
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.masksToBounds = true
        let grip = ShelfGrip(frame: CGRect(x: 5, y: 5, width: 27, height: 34))
        grip.movesWindow = true
        grip.toolTip = "拖动录制控制条"
        addSubview(grip)
        pause.title = "暂停"
        pause.frame = CGRect(x: 34, y: 7, width: 65, height: 30)
        addSubview(pause)
        timer.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        timer.alignment = .center
        timer.frame = CGRect(x: 103, y: 13, width: 61, height: 19)
        addSubview(timer)
        stop.title = "结束录制"
        stop.bezelColor = .systemRed
        stop.frame = CGRect(x: 174, y: 7, width: 99, height: 30)
        addSubview(stop)
    }
    required init?(coder: NSCoder) { fatalError() }
}

@available(macOS 15, *)
@MainActor
final class RegionRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private let stream: SCStream
    private let controls: NSPanel
    private let bar: RecordingBar
    private var timerLabel: NSTextField { bar.timer }
    private var pause: NSButton { bar.pause }
    private var stop: NSButton { bar.stop }
    private let folder: URL
    private var timer: Timer?
    private var segment: (SCRecordingOutput, URL)?
    private var files: [URL] = []
    private var elapsed: Double = 0
    private var ending = false
    private var active = false
    private var lastError: Error?
    private var finished = false
    private let completion: ([URL], URL, Error?) -> Void

    static func panel(at anchor: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: anchor, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .floating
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
         completion: @escaping ([URL], URL, Error?) -> Void) throws {
        guard let bar = controls.contentView as? RecordingBar else { throw CaptureError.output }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Glint-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        self.completion = completion
        let proxy = StreamDelegateProxy()
        stream = SCStream(filter: filter, configuration: config, delegate: proxy)
        self.controls = controls
        self.bar = bar
        super.init()
        proxy.recorder = self
        streamDelegate = proxy
        pause.target = self
        pause.action = #selector(toggle)
        pause.isEnabled = false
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
            pause.title = "暂停"
            do { try addSegment() }
            catch { lastError = error; finish() }
        }
    }

    @objc func finish() {
        guard !ending else { return }
        ending = true
        pause.isEnabled = false
        stop.isEnabled = false
        stop.title = "正在完成"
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
        if let (output, url) = segment, output.recordedDuration.seconds > 0,
           FileManager.default.fileExists(atPath: url.path) { files.append(url) }
        segment = nil
        completion(files, folder, lastError)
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
        else { pause.title = "继续"; pause.isEnabled = true; updateTime() }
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
    private let trimBar = TrimBar()
    private let timing = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let save = NSButton()
    private let copy = NSButton()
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
        let frame = CGRect(x: 0, y: 0, width: 620, height: 450)
        content = FlippedView(frame: frame)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Glint · 录制预览"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content
        playerView.frame = CGRect(x: 0, y: 0, width: 620, height: 328)
        playerView.player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        playerView.controlsStyle = .none
        content.addSubview(playerView)
        poster.frame = playerView.frame
        poster.imageScaling = .scaleProportionallyUpOrDown
        poster.isHidden = true
        content.addSubview(poster)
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

        let play = NSButton(image: symbol("play.fill", "播放选段") ?? NSImage(), target: self, action: #selector(playPause))
        play.frame = CGRect(x: 13, y: 343, width: 35, height: 28)
        play.toolTip = "播放或暂停选段"
        content.addSubview(play)
        trimBar.frame = CGRect(x: 62, y: 345, width: 537, height: 25)
        trimBar.duration = duration
        trimBar.end = duration
        trimBar.changed = { [weak self] point in
            guard let self else { return }
            self.poster.isHidden = true
            self.playerView.player?.pause()
            self.playerView.player?.seek(to: self.time(point), toleranceBefore: .zero, toleranceAfter: .zero)
            self.updateTiming()
        }
        content.addSubview(trimBar)
        timing.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timing.frame = CGRect(x: 19, y: 410, width: 213, height: 19)
        content.addSubview(timing)
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.frame = CGRect(x: 19, y: 384, width: 430, height: 20)
        status.stringValue = interrupted ? "录制中断，已保留可用片段。" : ""
        content.addSubview(status)
        save.title = "保存 \(format.ext.uppercased())"
        save.target = self
        save.action = #selector(saveFile)
        save.frame = CGRect(x: 401, y: 403, width: 91, height: 33)
        content.addSubview(save)
        copy.title = format == .mp4 ? "复制视频文件" : "复制 GIF"
        copy.target = self
        copy.action = #selector(copyFile)
        copy.bezelColor = glintBlue
        copy.frame = CGRect(x: 493, y: 403, width: 114, height: 33)
        content.addSubview(copy)
        updateTiming()
        window.center()
    }

    private func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
    private func updateTiming() { timing.stringValue = String(format: "%.2f – %.2f 秒", trimBar.start, trimBar.end) }

    @objc private func playPause() {
        poster.isHidden = true
        guard let player = playerView.player else { return }
        if player.rate != 0 { player.pause(); return }
        if let playbackBoundary { player.removeTimeObserver(playbackBoundary) }
        playbackBoundary = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time(trimBar.end))], queue: .main) {
            [weak player] in player?.pause()
        }
        player.seek(to: time(trimBar.start), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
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
                status.stringValue = toClipboard ? "已复制" : "已保存 \(output.lastPathComponent)"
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
        let track = CGRect(x: 4, y: 4, width: bounds.width - 8, height: bounds.height - 8)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        rounded(track, 5).fill()
        let left = position(start), right = position(end)
        let active = CGRect(x: left, y: track.minY, width: right - left, height: track.height)
        glintBlue.withAlphaComponent(0.22).setFill()
        rounded(active, 4).fill()
        glintBlue.setStroke()
        let outline = rounded(active, 4)
        outline.lineWidth = 1
        outline.stroke()
        for x in [left, right] {
            glintBlue.setFill()
            rounded(CGRect(x: x - 4, y: 1, width: 8, height: bounds.height - 2), 3).fill()
            NSColor.white.setStroke()
            let grip = NSBezierPath()
            grip.move(to: CGPoint(x: x, y: 8))
            grip.line(to: CGPoint(x: x, y: bounds.height - 8))
            grip.stroke()
        }
    }

    private func position(_ seconds: Double) -> CGFloat {
        6 + CGFloat(seconds / max(0.001, duration)) * (bounds.width - 12)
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

    private func seconds(at x: CGFloat) -> Double { Double((x - 6) / max(1, bounds.width - 12)) * duration }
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
