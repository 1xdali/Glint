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
        case moveMark(Int, CGPoint, Mark)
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
    private(set) var redoStack: [Mark] = []
    var selectedMarkIndex: Int?
    var draft: Mark?
    var tool: MarkTool?
    var ink: [MarkTool: NSColor] = [:]
    var thickness: CGFloat = 3
    var shelfOrigin: CGPoint?
    var onText: (CGPoint, Int?) -> Void = { _, _ in }
    var onPin: () -> Void = {}
    var onRecognize: () -> Void = {}
    var onAcquire: () -> Void = {}
    var onRecord: (NSView) -> Void = { _ in }
    var onScrollRecovery: ((CGImage) -> Void)?

    var editing: Bool {
        validSelection != nil && (asset != nil || mode == .region)
    }

    var canRedo: Bool { !redoStack.isEmpty }
    var sources: [ScreenFrame] { asset.map { [$0] } ?? screens }

    /// Tool currently driving the docked options bar (either active drawing tool or selected mark's tool).
    var optionsTool: MarkTool? {
        if let tool { return tool }
        if let idx = selectedMarkIndex, marks.indices.contains(idx) { return marks[idx].tool }
        return nil
    }

    func use(_ tool: MarkTool) {
        self.tool = self.tool == tool ? nil : tool
        selectedMarkIndex = nil
        onChange()
    }

    func setActiveColor(_ color: NSColor) {
        if let tool { ink[tool] = color }
        if let idx = selectedMarkIndex, marks.indices.contains(idx) {
            let old = marks[idx]
            marks[idx] = Mark(tool: old.tool, points: old.points, color: color, width: old.width, label: old.label)
            ink[old.tool] = color
        }
        onChange()
    }

    func setActiveThickness(_ width: CGFloat) {
        thickness = width
        if let idx = selectedMarkIndex, marks.indices.contains(idx) {
            let old = marks[idx]
            marks[idx] = Mark(tool: old.tool, points: old.points, color: old.color, width: width, label: old.label)
        }
        onChange()
    }

    func addText(_ value: String, at point: CGPoint, replacing index: Int? = nil) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index, marks.indices.contains(index) {
            if text.isEmpty {
                let removed = marks.remove(at: index)
                redoStack.append(removed)
                selectedMarkIndex = nil
            } else {
                let old = marks[index]
                marks[index] = Mark(tool: .text, points: [point, point],
                                    color: ink[.text] ?? old.color, width: thickness, label: text)
                selectedMarkIndex = index
            }
            onChange()
            return
        }
        guard !text.isEmpty else { return }
        marks.append(makeMark(.text, at: point, label: text))
        redoStack.removeAll()
        selectedMarkIndex = marks.count - 1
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
        guard let last = marks.popLast() else { return }
        redoStack.append(last)
        selectedMarkIndex = nil
        onChange()
    }

    func redo() {
        guard let restored = redoStack.popLast() else { return }
        marks.append(restored)
        selectedMarkIndex = nil
        onChange()
    }

    @discardableResult
    func deleteSelectedMark() -> Bool {
        guard let index = selectedMarkIndex, marks.indices.contains(index) else { return false }
        let removed = marks.remove(at: index)
        redoStack.append(removed)
        selectedMarkIndex = nil
        onChange()
        return true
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
        var changed = false
        if mode == .window && !pinnedWindow {
            let next = windows.first { $0.rect.contains(point) }
            if next?.id != windowTarget?.id {
                windowTarget = next
                changed = true
            }
        } else if mode == .display, let index = screens.firstIndex(where: { $0.rect.contains(point) }),
                  index != toolbarScreen {
            toolbarScreen = index
            changed = true
        }
        if changed { onChange() }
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
            // Double-click on an existing text mark re-edits it inline
            if clicks == 2,
               let hitIndex = marks.indices.reversed().first(where: { marks[$0].tool == .text && marks[$0].hitTest(point) }) {
                selectedMarkIndex = hitIndex
                let mark = marks[hitIndex]
                ink[.text] = mark.color
                thickness = mark.width
                onText(mark.points.first ?? point, hitIndex)
                return
            }
            if clicks == 2, tool == nil, rect.contains(point) {
                onCommit(false)
                return
            }
            if let handle = BoxHandle.hit(point, in: rect) {
                selectedMarkIndex = nil
                gesture = .resize(point, rect, handle)
                return
            }
            if rect.contains(point) {
                if let tool {
                    // Clicking an existing text mark while in Text tool selects/drags it instead of stacking
                    if tool == .text,
                       let hitIndex = marks.indices.reversed().first(where: { marks[$0].tool == .text && marks[$0].hitTest(point) }) {
                        selectedMarkIndex = hitIndex
                        gesture = .moveMark(hitIndex, point, marks[hitIndex])
                        onChange()
                        return
                    }
                    selectedMarkIndex = nil
                    if tool == .text { onText(point, nil); return }
                    if tool == .number {
                        marks.append(makeMark(.number, at: point,
                                              label: String(marks.filter { $0.tool == .number }.count + 1)))
                        redoStack.removeAll()
                        selectedMarkIndex = marks.count - 1
                        onChange()
                        return
                    }
                    draft = makeMark(tool, at: point)
                    gesture = .draw
                } else if let hitIndex = marks.indices.reversed().first(where: { marks[$0].hitTest(point) }) {
                    selectedMarkIndex = hitIndex
                    gesture = .moveMark(hitIndex, point, marks[hitIndex])
                    onChange()
                } else {
                    selectedMarkIndex = nil
                    gesture = .move(point, rect)
                    onChange()
                }
                return
            }
        }
        if asset != nil { return }
        marks.removeAll()
        redoStack.removeAll()
        selectedMarkIndex = nil
        tool = nil
        shelfOrigin = nil
        selection = nil
        gesture = .select(point)
        onChange()
    }

    func drag(to point: CGPoint, shift: Bool = false) {
        let bounds = asset?.rect ?? bounds
        let point = clamp(point, to: bounds)
        hoverPoint = point
        switch gesture {
        case let .select(start):
            let constrained = shift ? constrainSquare(from: start, to: point) : point
            selection = spanning(start, clamp(constrained, to: bounds))
        case let .move(start, original):
            selection = moved(original, by: delta(from: start, to: point), within: bounds)
        case let .resize(start, original, handle):
            selection = handle.resize(original, by: delta(from: start, to: point), within: bounds)
        case let .moveMark(index, start, original):
            guard marks.indices.contains(index) else { return }
            marks[index] = original.translated(by: delta(from: start, to: point))
        case .draw:
            guard let selection, var draft else { return }
            let raw = clamp(point, to: selection)
            if draft.tool == .pen {
                if let last = draft.points.last, hypot(raw.x - last.x, raw.y - last.y) >= 1.5 {
                    draft.points.append(raw)
                }
            } else if let origin = draft.points.first {
                let target: CGPoint
                if shift {
                    switch draft.tool {
                    case .rectangle, .ellipse: target = clamp(constrainSquare(from: origin, to: raw), to: selection)
                    case .line, .arrow: target = clamp(constrainAngle(from: origin, to: raw), to: selection)
                    default: target = raw
                    }
                } else {
                    target = raw
                }
                draft.points[1] = target
            }
            self.draft = draft
        case nil:
            return
        }
        if let index = screens.firstIndex(where: { $0.rect.contains(point) }) { toolbarScreen = index }
        onChange()
    }

    func end(at point: CGPoint, shift: Bool = false) {
        guard gesture != nil else { return }
        drag(to: point, shift: shift)
        if let draft {
            if draft.tool == .pen || draft.points.first != draft.points.last {
                marks.append(draft)
                redoStack.removeAll()
                selectedMarkIndex = marks.count - 1
            }
            self.draft = nil
        }
        selection = validSelection
        gesture = nil
        onChange()
    }

    func activate(_ mode: CaptureMode) {
        hintOverride = nil
        marks.removeAll()
        redoStack.removeAll()
        selectedMarkIndex = nil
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

    private func constrainSquare(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }

    private func constrainAngle(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        let dist = hypot(dx, dy)
        let snapped = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        return CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
    }

    private func delta(from a: CGPoint, to b: CGPoint) -> CGPoint {
        CGPoint(x: b.x - a.x, y: b.y - a.y)
    }
}
