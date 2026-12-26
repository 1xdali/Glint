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
        case draw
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
    var asset: ScreenFrame?
    var marks: [Mark] = []
    var draft: Mark?
    var tool: MarkTool?
    var ink: [MarkTool: NSColor] = [:]
    var thickness: CGFloat = 3
    var shelfOrigin: CGPoint?
    var onText: (CGPoint) -> Void = { _ in }
    var onPin: () -> Void = {}
    var onRecognize: () -> Void = {}
    var onAcquire: () -> Void = {}
    var onRecord: (NSView) -> Void = { _ in }
    var onScrollRecovery: ((CGImage) -> Void)?

    var editing: Bool {
        validSelection != nil && (asset != nil || mode == .region)
    }

    var sources: [ScreenFrame] { asset.map { [$0] } ?? screens }

    func use(_ tool: MarkTool) {
        self.tool = self.tool == tool ? nil : tool
        onChange()
    }

    func addText(_ value: String, at point: CGPoint) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        marks.append(makeMark(.text, at: point, label: text))
        onChange()
    }

    private func makeMark(_ tool: MarkTool, at point: CGPoint, label: String = "") -> Mark {
        Mark(tool: tool, points: [point, point], color: ink[tool] ?? tool.defaultColor,
             width: thickness, label: label)
    }

    func accept(_ frame: ScreenFrame) {
        asset = frame
        selection = frame.rect
        onChange()
    }

    func undo() {
        if !marks.isEmpty { marks.removeLast(); onChange() }
    }

    init(screens: [ScreenFrame], windows: [WindowTarget] = [], pointer: CGPoint) {
        self.screens = screens
        self.windows = windows
        bounds = screens.reduce(CGRect.null) { $0.union($1.rect) }
        hoverPoint = pointer
        toolbarScreen = screens.firstIndex { $0.rect.contains(pointer) } ?? 0
    }

    var validSelection: CGRect? { selection.flatMap { $0.width >= 4 && $0.height >= 4 ? $0 : nil } }

    var outputRect: CGRect? {
        if asset != nil { return validSelection }
        switch mode {
        case .window: return windowTarget.map { $0.rect.intersection(bounds) }
        case .display: return screens[toolbarScreen].rect
        default: return validSelection
        }
    }

    func hover(at point: CGPoint) {
        hoverPoint = point
        if asset != nil { return }
        if mode == .window && !pinnedWindow {
            windowTarget = windows.first { $0.rect.contains(point) }
        } else if mode == .display, let index = screens.firstIndex(where: { $0.rect.contains(point) }) {
            toolbarScreen = index
        }
        if outputRect == nil || mode == .display || mode == .window { onChange() }
    }

    func transferPointer(_ point: CGPoint) {
        guard !editing, gesture == nil, let index = screens.firstIndex(where: { $0.rect.contains(point) }),
              index != toolbarScreen else { return }
        toolbarScreen = index
        hover(at: point)
        onChange()
    }

    func begin(at point: CGPoint, clicks: Int) {
        hintOverride = nil
        if let index = screens.firstIndex(where: { $0.rect.contains(point) }) { toolbarScreen = index }
        hover(at: point)
        if asset == nil && mode == .window {
            windowTarget = windows.first { $0.rect.contains(point) }
            pinnedWindow = windowTarget != nil
            onChange()
            if outputRect != nil { onAcquire() }
            return
        }
        if asset == nil && mode == .display {
            onAcquire()
            return
        }
        if let rect = validSelection {
            if clicks == 2, tool == nil, rect.contains(point) {
                onCommit(false)
                return
            }
            if let handle = BoxHandle.hit(point, in: rect) {
                gesture = .resize(point, rect, handle)
                return
            }
            if rect.contains(point) {
                if let tool {
                    if tool == .text { onText(point); return }
                    if tool == .number {
                        marks.append(makeMark(.number, at: point,
                                              label: String(marks.filter { $0.tool == .number }.count + 1)))
                        onChange()
                        return
                    }
                    draft = makeMark(tool, at: point)
                    gesture = .draw
                } else {
                    gesture = .move(point, rect)
                }
                return
            }
        }
        if asset != nil { return }
        marks.removeAll()
        tool = nil
        shelfOrigin = nil
        selection = nil
        gesture = .select(point)
        onChange()
    }

    func drag(to point: CGPoint) {
        let bounds = asset?.rect ?? bounds
        let point = clamp(point, to: bounds)
        switch gesture {
        case let .select(start):
            selection = spanning(start, point)
        case let .move(start, original):
            selection = moved(original, by: delta(from: start, to: point), within: bounds)
        case let .resize(start, original, handle):
            selection = handle.resize(original, by: delta(from: start, to: point), within: bounds)
        case .draw:
            guard let selection, var draft else { return }
            let end = clamp(point, to: selection)
            if draft.tool == .pen { draft.points.append(end) }
            else { draft.points[1] = end }
            self.draft = draft
        case nil:
            return
        }
        if let index = screens.firstIndex(where: { $0.rect.contains(point) }) { toolbarScreen = index }
        onChange()
    }

    func end(at point: CGPoint) {
        guard gesture != nil else { return }
        drag(to: point)
        if let draft {
            if draft.tool == .pen || draft.points.first != draft.points.last { marks.append(draft) }
            self.draft = nil
        }
        selection = validSelection
        gesture = nil
        onChange()
    }

    func activate(_ mode: CaptureMode) {
        hintOverride = nil
        marks.removeAll()
        draft = nil
        tool = nil
        asset = nil
        shelfOrigin = nil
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
