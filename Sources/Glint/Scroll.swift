import AppKit
import ScreenCaptureKit

struct RowSignature {
    let values: [UInt8]
    let height: Int
    let channels: Int

    init?(_ image: CGImage) {
        let columns = min(32, image.width)
        guard let context = makeBitmap(width: columns, height: image.height), let data = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: image.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        height = image.height
        channels = columns * 3
        var values = [UInt8]()
        values.reserveCapacity(height * channels)
        for y in 0..<height {
            for x in 0..<columns {
                let offset = y * context.bytesPerRow + x * 4
                values.append(bytes[offset])
                values.append(bytes[offset + 1])
                values.append(bytes[offset + 2])
            }
        }
        self.values = values
    }

    enum Match: Equatable { case unchanged, advance(Int), unaligned }

    func match(_ next: RowSignature) -> Match {
        guard height == next.height, channels == next.channels, height >= 50 else { return .unaligned }
        let lastShift = height * 3 / 4
        let stationary = score(next, shift: 0)
        if stationary <= 0.8 { return .unchanged }
        let scores = (1...lastShift).map { score(next, shift: $0) }
        guard let index = scores.indices.min(by: { scores[$0] < scores[$1] }) else { return .unaligned }
        let best = scores[index]
        let alternative = scores.indices.filter { abs($0 - index) > 4 }.map { scores[$0] }.min() ?? .infinity
        guard best < 9, best < stationary * 0.64,
              alternative - best > max(0.65, best * 0.13) else { return .unaligned }
        return .advance(index + 1)
    }

    private func score(_ next: RowSignature, shift: Int) -> Double {
        let overlap = height - shift
        let inset = overlap / 10
        let stride = max(1, (overlap - 2 * inset) / 24)
        var difference = 0
        var count = 0
        for row in Swift.stride(from: inset, to: overlap - inset, by: stride) {
            let a = (row + shift) * channels
            let b = row * channels
            for c in 0..<channels {
                difference += abs(Int(values[a + c]) - Int(next.values[b + c]))
            }
            count += channels
        }
        return Double(difference) / Double(count)
    }
}

final class ScrollStitcher {
    enum Progress: Equatable { case first, unchanged, added(Int), unaligned, limit }
    private var last: CGImage?
    private var signature: RowSignature?
    private var strips: [CGImage] = []
    private(set) var addedHeight = 0

    func append(_ image: CGImage) -> Progress {
        guard let next = RowSignature(image) else { return .unaligned }
        guard let previous = last, let signature else {
            last = image
            signature = next
            return .first
        }
        guard previous.width == image.width else { return .unaligned }
        switch signature.match(next) {
        case .unchanged: return .unchanged
        case .unaligned: return .unaligned
        case let .advance(shift):
            let height = addedHeight + shift + image.height
            guard height <= 32768, height * image.width <= 120_000_000 else { return .limit }
            guard let strip = previous.cropping(to: CGRect(x: 0, y: 0, width: previous.width, height: shift))
            else { return .unaligned }
            // Detach the strip so each step does not retain the entire display-sized source frame.
            guard let context = makeBitmap(width: strip.width, height: strip.height) else { return .limit }
            context.draw(strip, in: CGRect(x: 0, y: 0, width: strip.width, height: strip.height))
            guard let detached = context.makeImage() else { return .limit }
            strips.append(detached)
            addedHeight += shift
            self.signature = next
            last = image
            return .added(addedHeight)
        }
    }

    func image() -> CGImage? {
        guard let last else { return nil }
        if strips.isEmpty { return last }
        let height = addedHeight + last.height
        guard let context = makeBitmap(width: last.width, height: height) else { return nil }
        var y = height
        for strip in strips + [last] {
            y -= strip.height
            context.draw(strip, in: CGRect(x: 0, y: y, width: strip.width, height: strip.height))
        }
        return context.makeImage()
    }
}

private actor ScrollAssembly {
    private let stitcher = ScrollStitcher()

    func append(_ image: CGImage) -> ScrollStitcher.Progress { stitcher.append(image) }
    func image() -> CGImage? { stitcher.image() }
}

@MainActor
final class ScrollingCapture: NSObject {
    enum Completion { case ready(CGImage, Bool), cancelled, failed(Error) }
    private let panel: NSPanel
    private let status = NSTextField(labelWithString: "正在准备…")
    private let copy = NSButton(title: "复制", target: nil, action: nil)
    private let save = NSButton(title: "保存", target: nil, action: nil)
    private let assembly = ScrollAssembly()
    private var sampleTask: Task<Void, Never>?
    private var finishing = false
    private var ended = false
    private var unaligned = false
    private var lastAlignedMessage = "向下滚动，停一下再继续"
    private var onFinish: (Completion) -> Void

    init(frame: CGRect, placement: CGRect, onFinish: @escaping (Completion) -> Void) {
        self.onFinish = onFinish
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        super.init()
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrame(placement, display: false)
        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        panel.contentView = background
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelCapture))
        copy.target = self
        copy.action = #selector(copyCapture)
        save.target = self
        save.action = #selector(saveCapture)
        copy.isEnabled = false
        save.isEnabled = false
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        let icon = NSImageView(image: symbol("arrow.up.and.down.text.horizontal", "滚动截屏") ?? NSImage())
        icon.contentTintColor = .labelColor
        let row = NSStackView(views: [icon, status, cancel, save, copy])
        row.spacing = 7
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -9),
            row.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 17),
            cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 47),
            save.widthAnchor.constraint(greaterThanOrEqualToConstant: 47),
            copy.widthAnchor.constraint(greaterThanOrEqualToConstant: 47)
        ])
    }

    func start(source: @escaping () async throws -> (SCContentFilter, SCStreamConfiguration)) {
        panel.orderFrontRegardless()
        sampleTask = Task { [weak self] in
            do {
                let (filter, configuration) = try await source()
                while !Task.isCancelled {
                    guard let self, !self.ended else { return }
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    guard !self.ended, !Task.isCancelled else { return }
                    let result = await self.assembly.append(image)
                    guard !self.ended, !Task.isCancelled else { return }
                    switch result {
                    case .first:
                        copy.isEnabled = true
                        save.isEnabled = true
                        status.stringValue = lastAlignedMessage
                    case let .added(height):
                        unaligned = false
                        lastAlignedMessage = "已拼接 +\(height) px"
                        status.stringValue = lastAlignedMessage
                    case .unchanged:
                        unaligned = false
                        status.stringValue = lastAlignedMessage
                    case .unaligned:
                        unaligned = true
                        status.stringValue = "请回滚少许，再慢慢向下"
                    case .limit:
                        unaligned = false
                        status.stringValue = "已到长度上限"
                        return
                    }
                    try await Task.sleep(for: .milliseconds(170))
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, !self.ended, !Task.isCancelled else { return }
                self.close(.failed(error))
            }
        }
    }

    @objc func cancelCapture() { close(.cancelled) }
    @objc private func copyCapture() { export(save: false) }
    @objc private func saveCapture() { export(save: true) }

    private func export(save: Bool) {
        guard !finishing else { return }
        guard !unaligned else {
            status.stringValue = "请回到已拼接的位置"
            return
        }
        finishing = true
        sampleTask?.cancel()
        copy.isEnabled = false
        self.save.isEnabled = false
        Task {
            if let image = await assembly.image() { close(.ready(image, save)) }
            else { close(.failed(CaptureError.output)) }
        }
    }

    private func close(_ completion: Completion) {
        guard !ended else { return }
        ended = true
        sampleTask?.cancel()
        panel.orderOut(nil)
        onFinish(completion)
    }
}
