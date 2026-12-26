import AppKit

enum CaptureMode: CaseIterable {
    case region, window, display, scroll, ocr

    var title: String {
        switch self {
        case .region: return "区域"
        case .window: return "窗口"
        case .display: return "全屏"
        case .scroll: return "滚动"
        case .ocr: return "识别文字"
        }
    }

    var symbol: String {
        switch self {
        case .region: return "viewfinder"
        case .window: return "macwindow"
        case .display: return "display"
        case .scroll: return "arrow.up.and.down.text.horizontal"
        case .ocr: return "text.viewfinder"
        }
    }

    var hint: String {
        switch self {
        case .region: return "拖动框选"
        case .window: return "选择窗口"
        case .display: return "选择显示器"
        case .scroll: return "框选滚动内容"
        case .ocr: return "框选要识别的文字"
        }
    }
}

struct WindowTarget {
    let id: CGWindowID
    let rect: CGRect
}

final class CaptureSession {
    enum Gesture {
        case select(CGPoint)
        case move(CGPoint, CGRect)
        case resize(CGPoint, CGRect, BoxHandle)
    }

    let screens: [ScreenFrame]
    let windows: [WindowTarget]
    let bounds: CGRect
    var selection: CGRect?
    var mode: CaptureMode = .region
    var toolbarScreen: Int
    private(set) var hoverPoint: CGPoint
    private(set) var windowTarget: WindowTarget?
    private var pinnedWindow = false
    private(set) var gesture: Gesture?
    var onChange: () -> Void = {}
    var onCommit: (Bool) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var hintOverride: String?

    init(screens: [ScreenFrame], windows: [WindowTarget] = [], pointer: CGPoint) {
        self.screens = screens
        self.windows = windows
        bounds = screens.reduce(CGRect.null) { $0.union($1.rect) }
        hoverPoint = pointer
        toolbarScreen = screens.firstIndex { $0.rect.contains(pointer) } ?? 0
    }

    var validSelection: CGRect? { selection.flatMap { $0.width >= 4 && $0.height >= 4 ? $0 : nil } }

    var outputRect: CGRect? {
        switch mode {
        case .window: return windowTarget.map { $0.rect.intersection(bounds) }
        case .display: return screens[toolbarScreen].rect
        default: return validSelection
        }
    }

    func hover(at point: CGPoint) {
        hoverPoint = point
        if mode == .window && !pinnedWindow {
            windowTarget = windows.first { $0.rect.contains(point) }
        } else if mode == .display, let index = screens.firstIndex(where: { $0.rect.contains(point) }) {
            toolbarScreen = index
        }
        if outputRect == nil || mode == .display || mode == .window { onChange() }
    }

    func begin(at point: CGPoint, clicks: Int) {
        hintOverride = nil
        if let index = screens.firstIndex(where: { $0.rect.contains(point) }) { toolbarScreen = index }
        hover(at: point)
        if mode == .window {
            windowTarget = windows.first { $0.rect.contains(point) }
            pinnedWindow = windowTarget != nil
            onChange()
            if clicks == 2, outputRect != nil { onCommit(false) }
            return
        }
        if mode == .display {
            if clicks == 2, outputRect != nil { onCommit(false) }
            return
        }
        if let rect = validSelection {
            if clicks == 2, rect.contains(point) {
                onCommit(false)
                return
            }
            if let handle = BoxHandle.hit(point, in: rect) {
                gesture = .resize(point, rect, handle)
                return
            }
            if rect.contains(point) {
                gesture = .move(point, rect)
                return
            }
        }
        selection = nil
        gesture = .select(point)
        onChange()
    }

    func drag(to point: CGPoint) {
        let point = clamp(point, to: bounds)
        switch gesture {
        case let .select(start):
            selection = spanning(start, point)
        case let .move(start, original):
            selection = moved(original, by: delta(from: start, to: point), within: bounds)
        case let .resize(start, original, handle):
            selection = handle.resize(original, by: delta(from: start, to: point), within: bounds)
        case nil:
            return
        }
        if let index = screens.firstIndex(where: { $0.rect.contains(point) }) { toolbarScreen = index }
        onChange()
    }

    func end(at point: CGPoint) {
        guard gesture != nil else { return }
        drag(to: point)
        selection = validSelection
        gesture = nil
        onChange()
    }

    func activate(_ mode: CaptureMode) {
        hintOverride = nil
        self.mode = mode
        windowTarget = nil
        pinnedWindow = false
        hover(at: hoverPoint)
        onChange()
    }

    private func delta(from a: CGPoint, to b: CGPoint) -> CGPoint {
        CGPoint(x: b.x - a.x, y: b.y - a.y)
    }
}
