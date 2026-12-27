import AppKit
import ScreenCaptureKit

struct DisplayInfo { let id: CGDirectDisplayID; let appKitFrame, rect, visible: CGRect; let scale: CGFloat }

enum CaptureError: LocalizedError {
    case noDisplay, unavailableWindow, output, emptyText, invalidScrollRegion
    var errorDescription: String? {
        switch self {
        case .noDisplay: return t("无法获取显示器画面。", "Could not access display.")
        case .unavailableWindow: return t("窗口已关闭、缩小或不可截取。", "Window is closed or unavailable.")
        case .output: return t("无法生成截图。", "Could not generate image.")
        case .emptyText: return t("选区中未识别到文字。", "No text detected in selection.")
        case .invalidScrollRegion: return t("请在同一显示器上框选至少 80 × 80 点的滚动内容。", "Select at least 80 × 80 pt on one display.")
        }
    }
}

@MainActor
enum DesktopCapture {
    private static var cachedContent: SCShareableContent?
    private static var cacheDate: Date = .distantPast

    static func invalidateCache() { cachedContent = nil; cacheDate = .distantPast }

    static func prewarm() {
        guard CGPreflightScreenCaptureAccess() else { return }
        Task {
            if let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
                cachedContent = c; cacheDate = Date()
            }
        }
    }

    static func fastContent(including windowID: CGWindowID? = nil) async throws -> SCShareableContent {
        if let cachedContent, windowID.map({ id in cachedContent.windows.contains { $0.windowID == id } }) ?? true {
            if Date().timeIntervalSince(cacheDate) > 5 { prewarm() }
            return cachedContent
        }
        let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        cachedContent = fresh; cacheDate = Date(); return fresh
    }

    static func layout() -> (DesktopTransform, [DisplayInfo]) {
        let screens = NSScreen.screens, transform = DesktopTransform(top: screens.first?.frame.maxY ?? 0)
        return (transform, screens.compactMap { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return DisplayInfo(id: id.uint32Value, appKitFrame: s.frame, rect: transform.rect(s.frame),
                               visible: transform.rect(s.visibleFrame), scale: s.backingScaleFactor)
        })
    }

    static func snapshots(content: SCShareableContent, displays: [DisplayInfo], including windowID: CGWindowID? = nil) async throws -> [ScreenFrame] {
        try await withThrowingTaskGroup(of: (Int, ScreenFrame).self) { group in
            for (i, info) in displays.enumerated() {
                guard let display = content.displays.first(where: { $0.displayID == info.id }) else { throw CaptureError.noDisplay }
                let filter = displayFilter(display, in: content, including: windowID), cfg = configuration(for: info.rect.size, scale: info.scale)
                group.addTask { (i, ScreenFrame(rect: info.rect, image: try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg))) }
            }
            var out: [(Int, ScreenFrame)] = []
            for try await item in group { out.append(item) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func windowTargets(including windowID: CGWindowID? = nil) -> [WindowTarget] {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { e in
            guard let id = (e[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  (e[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  id == windowID || (e[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != own,
                  ((e[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0.01,
                  let b = e[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.width >= 30, r.height >= 30 else { return nil }
            return WindowTarget(id: id, rect: r)
        }
    }

    static func window(_ id: CGWindowID, in content: SCShareableContent) async throws -> CGImage {
        let target: SCWindow?
        if let cached = content.windows.first(where: { $0.windowID == id }) { target = cached }
        else {
            let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            cachedContent = fresh; cacheDate = Date(); target = fresh.windows.first(where: { $0.windowID == id })
        }
        guard let win = target else { throw CaptureError.unavailableWindow }
        let filter = SCContentFilter(desktopIndependentWindow: win)
        let cfg = configuration(for: filter.contentRect.size, scale: max(1, CGFloat(filter.pointPixelScale)))
        cfg.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    static func regionSource(_ rect: CGRect, display info: DisplayInfo, content: SCShareableContent) throws -> (SCContentFilter, SCStreamConfiguration) {
        guard let display = content.displays.first(where: { $0.displayID == info.id }) else { throw CaptureError.noDisplay }
        let cfg = configuration(for: rect.size, scale: info.scale)
        cfg.sourceRect = rect.offsetBy(dx: -info.rect.minX, dy: -info.rect.minY)
        return (displayFilter(display, in: content), cfg)
    }

    private static func displayFilter(_ display: SCDisplay, in content: SCShareableContent, including windowID: CGWindowID? = nil) -> SCContentFilter {
        let own = ProcessInfo.processInfo.processIdentifier
        let exceptions = content.windows.filter { $0.windowID == windowID && $0.owningApplication?.processID == own }
        return SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == own },
                               exceptingWindows: exceptions)
    }

    private static func configuration(for size: CGSize, scale: CGFloat) -> SCStreamConfiguration {
        let cfg = SCStreamConfiguration()
        cfg.width = max(1, Int((size.width * scale).rounded())); cfg.height = max(1, Int((size.height * scale).rounded()))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA; cfg.showsCursor = false; cfg.colorSpaceName = CGColorSpace.sRGB
        return cfg
    }
}
