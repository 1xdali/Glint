import AppKit

enum CaptureMode: CaseIterable {
    case region, window, display, scroll, record, ocr

    var title: String {
        switch self {
        case .region: return "区域"
        case .window: return "窗口"
        case .display: return "全屏"
        case .scroll: return "滚动"
        case .record: return "录屏"
        case .ocr: return "识别文字"
        }
    }

    var symbol: String {
        switch self {
        case .region: return "viewfinder"
        case .window: return "macwindow"
        case .display: return "display"
        case .scroll: return "arrow.up.and.down.text.horizontal"
        case .record: return "record.circle"
        case .ocr: return "text.viewfinder"
        }
    }

    var hint: String {
        switch self {
        case .region: return "拖动框选"
        case .window: return "选择窗口"
        case .display: return "选择显示器"
        case .scroll: return "框选滚动内容"
        case .record: return "点击选中窗口或全屏，或拖动框选录屏区域"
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
        case moveMark(Int, CGPoint, Mark, [Mark])
        case resizeMark(Int, MarkHandle, Mark, [Mark])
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
    private var undoHistory: [[Mark]] = []
    private var redoHistory: [[Mark]] = []
    var selectedMarkIndex: Int?
    var draft: Mark?
    var tool: MarkTool?
    var ink: [MarkTool: NSColor] = [:]
    var thickness: CGFloat = 3
    var textStyle: TextStyle = .plain
    var shelfOrigin: CGPoint?
    var onText: (CGPoint, Int?) -> Void = { _, _ in }
    var onPin: () -> Void = {}
    var onRecognize: () -> Void = {}
    var onScroll: () -> Void = {}
    var onAcquire: () -> Void = {}
    var onRecord: (NSView) -> Void = { _ in }
    var onScrollRecovery: ((CGImage) -> Void)?

    var editing: Bool {
        validSelection != nil && (asset != nil || mode == .region)
    }

    var canUndo: Bool { !undoHistory.isEmpty || !marks.isEmpty }
    var canRedo: Bool { !redoHistory.isEmpty }
    var sources: [ScreenFrame] { asset.map { [$0] } ?? screens }

    /// Tool currently driving the docked options bar (either active drawing tool or selected mark's tool).
    var optionsTool: MarkTool? {
        if let tool { return tool }
        if let idx = selectedMarkIndex, marks.indices.contains(idx) { return marks[idx].tool }
        return nil
    }

    private func recordSnapshot(_ snapshot: [Mark]) {
        undoHistory.append(snapshot)
        if undoHistory.count > 60 { undoHistory.removeFirst() }
        redoHistory.removeAll()
    }

    func use(_ tool: MarkTool) {
        self.tool = self.tool == tool ? nil : tool
        selectedMarkIndex = nil
        onChange()
    }

    func setActiveColor(_ color: NSColor) {
        if let tool { ink[tool] = color }
        if let idx = selectedMarkIndex, marks.indices.contains(idx) {
            recordSnapshot(marks)
            let old = marks[idx]
            marks[idx] = Mark(tool: old.tool, points: old.points, color: color, width: old.width,
                              label: old.label, textStyle: old.textStyle)
            ink[old.tool] = color
        }
        onChange()
    }

    func setActiveThickness(_ width: CGFloat) {
        thickness = width
        if let idx = selectedMarkIndex, marks.indices.contains(idx) {
            recordSnapshot(marks)
            let old = marks[idx]
            marks[idx] = Mark(tool: old.tool, points: old.points, color: old.color, width: width,
                              label: old.label, textStyle: old.textStyle)
        }
        onChange()
    }

    func setActiveTextStyle(_ style: TextStyle) {
        textStyle = style
        if let idx = selectedMarkIndex, marks.indices.contains(idx), marks[idx].tool == .text {
            recordSnapshot(marks)
            let old = marks[idx]
            marks[idx] = Mark(tool: old.tool, points: old.points, color: old.color, width: old.width,
                              label: old.label, textStyle: style)
        }
        onChange()
    }

    func addText(_ value: String, at point: CGPoint, replacing index: Int? = nil) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index, marks.indices.contains(index) {
            let previous = marks
            if text.isEmpty {
                marks.remove(at: index)
            } else {
                let old = marks[index]
                marks[index] = Mark(tool: .text, points: [point, point],
                                    color: ink[.text] ?? old.color, width: thickness,
                                    label: text, textStyle: textStyle)
            }
            selectedMarkIndex = nil
            recordSnapshot(previous)
            onChange()
            return
        }
        guard !text.isEmpty else { return }
        recordSnapshot(marks)
        var mark = makeMark(.text, at: point, label: text)
        mark.textStyle = textStyle
        marks.append(mark)
        selectedMarkIndex = nil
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
        if let previous = undoHistory.popLast() {
            redoHistory.append(marks)
            marks = previous
            selectedMarkIndex = nil
            onChange()
        } else if !marks.isEmpty {
            redoHistory.append(marks)
            marks.removeLast()
            selectedMarkIndex = nil
            onChange()
        }
    }

    func redo() {
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(marks)
        marks = next
        selectedMarkIndex = nil
        onChange()
    }

    @discardableResult
    func deleteSelectedMark() -> Bool {
        guard let index = selectedMarkIndex, marks.indices.contains(index) else { return false }
        recordSnapshot(marks)
        marks.remove(at: index)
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
        case .record: return validSelection ?? windowTarget.map { $0.rect.intersection(bounds) } ?? screens[toolbarScreen].rect
        default: return validSelection
        }
    }

    func hover(at point: CGPoint) {
        hoverPoint = point
        if asset != nil { return }
        var changed = false
        if (mode == .window && !pinnedWindow) || (mode == .record && validSelection == nil && gesture == nil) {
            let next = windows.first { $0.rect.contains(point) }
            if next?.id != windowTarget?.id {
                windowTarget = next
                changed = true
            }
            if mode == .record, let index = screens.firstIndex(where: { $0.rect.contains(point) }),
               index != toolbarScreen {
                toolbarScreen = index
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
        guard !editing, gesture == nil else { return }
        if mode == .record && validSelection != nil { return }
        let index = screens.firstIndex { $0.rect.contains(point) }
        let screenChanged = index != nil && index != toolbarScreen
        if let index, screenChanged { toolbarScreen = index }
        hover(at: point)
        if screenChanged { onChange() }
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
            // 1. Check resize/reshape handles of the currently selected mark FIRST
            if let idx = selectedMarkIndex, marks.indices.contains(idx),
               let handle = marks[idx].hitHandle(point) {
                gesture = .resizeMark(idx, handle, marks[idx], marks)
                onChange()
                return
            }

            // 2. Double-click on an existing text mark re-edits it inline
            if clicks == 2,
               let hitIndex = marks.indices.reversed().first(where: { marks[$0].tool == .text && marks[$0].hitTest(point) }) {
                selectedMarkIndex = hitIndex
                let mark = marks[hitIndex]
                ink[.text] = mark.color
                thickness = mark.width
                onText(mark.points.first ?? point, hitIndex)
                return
            }

            // 3. Double-click on empty selection commits copy when no drawing tool is active
            if clicks == 2, tool == nil, rect.contains(point) {
                onCommit(false)
                return
            }

            // 4. Selection box resize handles
            if let handle = BoxHandle.hit(point, in: rect) {
                selectedMarkIndex = nil
                gesture = .resize(point, rect, handle)
                return
            }

            if rect.contains(point) {
                // 5. Clicking directly on an existing mark selects & drags it (even while a non-freehand tool is active!)
                let allowDirectPick = tool == nil || !(tool?.isFreehand ?? false)
                if allowDirectPick,
                   let hitIndex = marks.indices.reversed().first(where: { marks[$0].hitTest(point) }) {
                    selectedMarkIndex = hitIndex
                    gesture = .moveMark(hitIndex, point, marks[hitIndex], marks)
                    onChange()
                    return
                }

                // 6. Otherwise draw with the active tool, or drag the selection frame
                if let tool {
                    selectedMarkIndex = nil
                    if tool == .text { onText(point, nil); return }
                    if tool == .number {
                        recordSnapshot(marks)
                        let nextNum = (marks.filter { $0.tool == .number }.compactMap { Int($0.label) }.max() ?? 0) + 1
                        marks.append(makeMark(.number, at: point, label: String(nextNum)))
                        selectedMarkIndex = marks.count - 1
                        onChange()
                        return
                    }
                    draft = makeMark(tool, at: point)
                    gesture = .draw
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
        undoHistory.removeAll()
        redoHistory.removeAll()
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
            let constrained = shift ? snapSquare(from: start, to: point) : point
            selection = spanning(start, clamp(constrained, to: bounds))
        case let .move(start, original):
            selection = moved(original, by: delta(from: start, to: point), within: bounds)
        case let .resize(start, original, handle):
            selection = handle.resize(original, by: delta(from: start, to: point), within: bounds)
        case let .moveMark(index, start, original, _):
            guard marks.indices.contains(index) else { return }
            marks[index] = original.translated(by: delta(from: start, to: point))
        case let .resizeMark(index, handle, original, _):
            guard let selection, marks.indices.contains(index) else { return }
            marks[index] = original.resized(handle: handle, to: clamp(point, to: selection), shift: shift)
        case .draw:
            guard let selection, var draft else { return }
            let raw = clamp(point, to: selection)
            if draft.tool.isFreehand {
                if shift, let origin = draft.points.first {
                    let snapped = clamp(snapAngle(from: origin, to: raw), to: selection)
                    draft.points = [origin, snapped]
                } else if let last = draft.points.last, hypot(raw.x - last.x, raw.y - last.y) >= 1.5 {
                    draft.points.append(raw)
                }
            } else if let origin = draft.points.first {
                let target: CGPoint
                if shift {
                    switch draft.tool {
                    case .rectangle, .ellipse, .mosaic, .cover:
                        target = clamp(snapSquare(from: origin, to: raw), to: selection)
                    case .line, .arrow:
                        target = clamp(snapAngle(from: origin, to: raw), to: selection)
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
        guard let activeGesture = gesture else { return }
        drag(to: point, shift: shift)
        switch activeGesture {
        case let .moveMark(index, _, original, before):
            if marks.indices.contains(index), marks[index].points != original.points {
                recordSnapshot(before)
            }
        case let .resizeMark(index, _, original, before):
            if marks.indices.contains(index), marks[index].points != original.points {
                recordSnapshot(before)
            }
        case .draw:
            if let draft {
                if draft.tool.isFreehand || draft.points.first != draft.points.last {
                    recordSnapshot(marks)
                    marks.append(draft)
                    selectedMarkIndex = marks.count - 1
                }
                self.draft = nil
            }
        default: break
        }
        // In Record mode, a simple click (< 4pt drag) locks the auto-detected window or full screen!
        if mode == .record, case .select = activeGesture, validSelection == nil {
            selection = windowTarget.map { $0.rect.intersection(bounds) } ?? screens[toolbarScreen].rect
        } else {
            selection = validSelection
        }
        gesture = nil
        onChange()
    }

    func activate(_ mode: CaptureMode) {
        hintOverride = nil
        marks.removeAll()
        undoHistory.removeAll()
        redoHistory.removeAll()
        selectedMarkIndex = nil
        draft = nil
        tool = nil
        asset = nil
        shelfOrigin = nil
        self.mode = mode
        selection = nil
        windowTarget = nil
        pinnedWindow = false
        hover(at: hoverPoint)
        onChange()
    }

    private func delta(from a: CGPoint, to b: CGPoint) -> CGPoint {
        CGPoint(x: b.x - a.x, y: b.y - a.y)
    }
}
