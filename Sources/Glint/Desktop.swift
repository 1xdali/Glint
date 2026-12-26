import AppKit
import ScreenCaptureKit

struct DisplayInfo {
    let id: CGDirectDisplayID
    let appKitFrame: CGRect
    let rect: CGRect
    let visible: CGRect
    let scale: CGFloat
}

enum CaptureError: LocalizedError {
    case noDisplay, unavailableWindow, output, emptyText, invalidScrollRegion

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "无法获取显示器画面。"
        case .unavailableWindow: return "窗口已关闭、缩小或不可截取。"
        case .output: return "无法生成截图。"
        case .emptyText: return "选区中未识别到文字。"
        case .invalidScrollRegion: return "请在同一显示器上框选至少 80 × 80 点的滚动内容。"
        }
    }
}

@MainActor
enum DesktopCapture {
    private static var cachedContent: SCShareableContent?
    private static var cacheDate: Date = .distantPast

    static func invalidateCache() {
        cachedContent = nil
        cacheDate = .distantPast
    }

    static func prewarm() {
        guard CGPreflightScreenCaptureAccess() else { return }
        Task {
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
                cachedContent = content
                cacheDate = Date()
            }
        }
    }

    /// Returns cached SCShareableContent immediately to avoid 150-400ms IPC stall on the shortcut hot path,
    /// and refreshes asynchronously in the background. Invalidated automatically on screen config changes.
    static func fastContent() async throws -> SCShareableContent {
        if let cachedContent {
            if Date().timeIntervalSince(cacheDate) > 5 { prewarm() }
            return cachedContent
        }
        let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        cachedContent = fresh
        cacheDate = Date()
        return fresh
    }

    static func layout() -> (DesktopTransform, [DisplayInfo]) {
        let screens = NSScreen.screens
        let transform = DesktopTransform(top: screens.first?.frame.maxY ?? 0)
        let displays: [DisplayInfo] = screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return DisplayInfo(id: id.uint32Value, appKitFrame: screen.frame, rect: transform.rect(screen.frame),
                               visible: transform.rect(screen.visibleFrame), scale: screen.backingScaleFactor)
        }
        return (transform, displays)
    }

    static func snapshots(content: SCShareableContent, displays: [DisplayInfo]) async throws -> [ScreenFrame] {
        try await withThrowingTaskGroup(of: (Int, ScreenFrame).self) { group in
            for (index, info) in displays.enumerated() {
                guard let display = content.displays.first(where: { $0.displayID == info.id }) else {
                    throw CaptureError.noDisplay
                }
                let filter = displayFilter(display, in: content)
                let config = configuration(for: info.rect.size, scale: info.scale)
                group.addTask {
                    let frame = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (index, ScreenFrame(rect: info.rect, image: frame))
                }
            }
            var results: [(Int, ScreenFrame)] = []
            for try await frame in group { results.append(frame) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func windowTargets(in content: SCShareableContent? = nil) -> [WindowTarget] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ordered = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return ordered.compactMap { entry in
            guard let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != ownPID,
                  let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha > 0.01,
                  let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 30, rect.height >= 30 else { return nil }
            return WindowTarget(id: id, rect: rect)
        }
    }

    static func window(_ id: CGWindowID, in content: SCShareableContent) async throws -> CGImage {
        let target: SCWindow?
        if let cached = content.windows.first(where: { $0.windowID == id }) {
            target = cached
        } else {
            let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            cachedContent = fresh
            cacheDate = Date()
            target = fresh.windows.first(where: { $0.windowID == id })
        }
        guard let window = target else { throw CaptureError.unavailableWindow }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = configuration(for: filter.contentRect.size, scale: max(1, scale))
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    static func regionSource(_ rect: CGRect, display info: DisplayInfo,
                             content: SCShareableContent) throws -> (SCContentFilter, SCStreamConfiguration) {
        guard let display = content.displays.first(where: { $0.displayID == info.id }) else {
            throw CaptureError.noDisplay
        }
        let config = configuration(for: rect.size, scale: info.scale)
        config.sourceRect = rect.offsetBy(dx: -info.rect.minX, dy: -info.rect.minY)
        return (displayFilter(display, in: content), config)
    }

    private static func displayFilter(_ display: SCDisplay, in content: SCShareableContent) -> SCContentFilter {
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    }

    private static func configuration(for size: CGSize, scale: CGFloat) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        return config
    }
}
