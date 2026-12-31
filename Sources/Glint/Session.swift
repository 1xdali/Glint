import AppKit

enum CaptureMode: String, CaseIterable {
    case region, window, display, scroll, record, ocr
    var title: String {
        switch self {
        case .region: return t("区域", "Area"); case .window: return t("窗口", "Window"); case .display: return t("全屏", "Screen")
        case .scroll: return t("滚动", "Scroll"); case .record: return t("录屏", "Record"); case .ocr: return t("识别文字", "OCR")
        }
    }
    var shortTitle: String {
        switch self {
        case .region: return t("区域", "Area"); case .window: return t("窗口", "Window"); case .display: return t("全屏", "Screen")
        case .scroll: return t("滚动", "Scroll"); case .record: return t("录屏", "Record"); case .ocr: return t("文字", "OCR")
        }
    }
    var symbol: String {
        switch self {
        case .region: return "viewfinder"; case .window: return "macwindow"; case .display: return "display"
        case .scroll: return "arrow.up.and.down.text.horizontal"; case .record: return "record.circle"; case .ocr: return "text.viewfinder"
        }
    }
    var hint: String {
        switch self {
        case .region: return t("拖动框选", "Drag to select")
        case .window: return t("选择窗口", "Click a window")
        case .display: return t("选择显示器", "Click a display")
        case .scroll: return t("框选滚动内容", "Select scrollable area")
        case .record: return t("点击选中窗口或全屏，或拖动框选录屏区域", "Click window/display or drag to record")
        case .ocr: return t("框选要识别的文字", "Select text to recognize")
        }
    }
}

struct WindowTarget { let id: CGWindowID; let rect: CGRect }

final class CaptureSession {
    enum Gesture {
        case select(CGPoint), move(CGPoint, CGRect), resize(CGPoint, CGRect, BoxHandle), draw
        case moveMark(Int, CGPoint, Mark, [Mark]), resizeMark(Int, MarkHandle, Mark, [Mark])
    }

    let screens: [ScreenFrame]
    let windows: [WindowTarget]
    let bounds: CGRect
    var selection: CGRect?
    var mode: CaptureMode = .region
    var orderedModes: [CaptureMode] { markupPrefs?.captureModeOrder ?? CaptureMode.allCases }
    var toolbarScreen: Int
    private(set) var hoverPoint: CGPoint
    private(set) var windowTarget: WindowTarget?
    private var pinnedWindow = false
    private(set) var gesture: Gesture?
    var hintOverride: String?
    var asset: ScreenFrame?
    var marks: [Mark] = []
    private var undoHistory: [[Mark]] = [], redoHistory: [[Mark]] = []
    var selectedMarkIndex: Int?
    var draft: Mark?
    var tool: MarkTool?
    var ink: [MarkTool: NSColor] = [:]
    var thickness: CGFloat = 3
    var textStyle: TextStyle = .plain
    var textPointSize: CGFloat = 12
    private let markupPrefs: Preferences?
    var shelfOrigin: CGPoint?
    var onChange: () -> Void = {}, onCommit: (Bool) -> Void = { _ in }, onCancel: () -> Void = {}
    var onText: (CGPoint, Int?) -> Void = { _, _ in }, onPin: () -> Void = {}, onRecognize: () -> Void = {}
    var onScroll: () -> Void = {}, onAcquire: () -> Void = {}, onRecord: (NSView) -> Void = { _ in }
    var onScrollRecovery: ((CGImage) -> Void)?

    var editing: Bool { validSelection != nil && (asset != nil || mode == .region) }
    var canUndo: Bool { !undoHistory.isEmpty || !marks.isEmpty }
    var canRedo: Bool { !redoHistory.isEmpty }
    var sources: [ScreenFrame] { asset.map { [$0] } ?? screens }
    var validSelection: CGRect? { selection.flatMap { $0.width >= 4 && $0.height >= 4 ? $0 : nil } }
    var optionsTool: MarkTool? { selectedMarkIndex.flatMap { marks.indices.contains($0) ? marks[$0].tool : nil } ?? tool }

    var outputRect: CGRect? {
        if asset != nil { return validSelection }
        switch mode {
        case .window: return windowTarget.map { $0.rect.intersection(bounds) }
        case .display: return screens[toolbarScreen].rect
        case .record: return validSelection ?? windowTarget.map { $0.rect.intersection(bounds) } ?? screens[toolbarScreen].rect
        default: return validSelection
        }
    }

    static let thicknessPresets: [CGFloat] = [1.5, 3.0, 6.0]
    static let textPointSizes: [CGFloat] = [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 72]

    init(screens: [ScreenFrame], windows: [WindowTarget] = [], pointer: CGPoint, markupPreferences: Preferences? = nil, now: Date = Date()) {
        self.screens = screens; self.windows = windows; self.markupPrefs = markupPreferences
        bounds = screens.reduce(.null) { $0.union($1.rect) }
        hoverPoint = pointer
        toolbarScreen = screens.firstIndex { $0.rect.contains(pointer) } ?? 0
        if let prefs = markupPreferences {
            mode = prefs.recentCaptureMode(now: now)
            thickness = prefs.markupThickness
            textStyle = prefs.markupTextStyle
            textPointSize = prefs.markupTextPointSize
            for t in MarkTool.allCases {
                if let c = prefs.markupColor(for: t) { ink[t] = c }
            }
            if mode != .region { hover(at: pointer) }
        }
    }

    private func snap(_ old: [Mark]) {
        undoHistory.append(old); if undoHistory.count > 60 { undoHistory.removeFirst() }; redoHistory.removeAll()
    }

    func use(_ t: MarkTool) { tool = tool == t ? nil : t; selectedMarkIndex = nil; onChange() }

    func setActiveColor(_ c: NSColor) {
        if let tool = optionsTool {
            ink[tool] = c
            markupPrefs?.setMarkupColor(c, for: tool)
        }
        if let i = selectedMarkIndex, marks.indices.contains(i) {
            snap(marks)
            marks[i].color = c
        }
        onChange()
    }

    func setActiveThickness(_ w: CGFloat) {
        thickness = w
        markupPrefs?.markupThickness = w
        if let i = selectedMarkIndex, marks.indices.contains(i) {
            snap(marks)
            marks[i].width = w
        }
        onChange()
    }

    func setActiveTextStyle(_ s: TextStyle) {
        textStyle = s
        markupPrefs?.markupTextStyle = s
        if let i = selectedMarkIndex, marks.indices.contains(i), marks[i].tool == .text {
            snap(marks)
            marks[i].textStyle = s
        }
        onChange()
    }

    func setActiveTextPointSize(_ size: CGFloat) {
        textPointSize = size
        markupPrefs?.markupTextPointSize = size
        if let i = selectedMarkIndex, marks.indices.contains(i), marks[i].tool == .text,
           marks[i].resolvedTextPointSize != size {
            snap(marks)
            marks[i].textPointSize = size
        }
        onChange()
    }

    @discardableResult func stepActiveSize(delta: Int) -> Bool {
        guard editing, let opt = optionsTool, opt.hasWidth else { return false }
        if opt == .text {
            let current = selectedMarkIndex.flatMap { marks.indices.contains($0) ? marks[$0].resolvedTextPointSize : nil } ?? textPointSize
            let sizes = Self.textPointSizes
            let idx = sizes.enumerated().min(by: { abs($0.element - current) < abs($1.element - current) })?.offset ?? 2
            let nextIdx = max(0, min(sizes.count - 1, idx + delta))
            guard sizes[nextIdx] != current else { return false }
            setActiveTextPointSize(sizes[nextIdx])
            return true
        } else {
            let current = selectedMarkIndex.flatMap { marks.indices.contains($0) ? marks[$0].width : nil } ?? thickness
            let presets = Self.thicknessPresets
            let idx = current < 2.2 ? 0 : current > 4.5 ? 2 : 1
            let nextIdx = max(0, min(presets.count - 1, idx + delta))
            guard nextIdx != idx else { return false }
            setActiveThickness(presets[nextIdx])
            return true
        }
    }

    func addText(_ value: String, at p: CGPoint, replacing idx: Int? = nil) {
        let txt = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx, marks.indices.contains(idx) {
            let prev = marks
            if txt.isEmpty { marks.remove(at: idx) }
            else { marks[idx] = Mark(tool: .text, points: [p, p], color: ink[.text] ?? marks[idx].color, width: thickness, label: txt, textStyle: textStyle, textPointSize: textPointSize) }
            selectedMarkIndex = nil; snap(prev); onChange(); return
        }
        guard !txt.isEmpty else { return }
        snap(marks)
        var m = makeMark(.text, at: p, label: txt); m.textStyle = textStyle; m.textPointSize = textPointSize
        marks.append(m); selectedMarkIndex = nil; onChange()
    }

    private func makeMark(_ t: MarkTool, at p: CGPoint, label: String = "") -> Mark {
        Mark(tool: t, points: [p, p], color: ink[t] ?? t.defaultColor, width: thickness, label: label)
    }

    func accept(_ frame: ScreenFrame) { asset = frame; selection = frame.rect; onChange() }

    func undo() {
        if let prev = undoHistory.popLast() { redoHistory.append(marks); marks = prev; selectedMarkIndex = nil; onChange() }
        else if !marks.isEmpty { redoHistory.append(marks); marks.removeLast(); selectedMarkIndex = nil; onChange() }
    }

    func redo() {
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(marks); marks = next; selectedMarkIndex = nil; onChange()
    }

    @discardableResult func deleteSelectedMark() -> Bool {
        guard let i = selectedMarkIndex, marks.indices.contains(i) else { return false }
        snap(marks); marks.remove(at: i); selectedMarkIndex = nil; onChange(); return true
    }

    @discardableResult func duplicateSelectedMark() -> Bool {
        guard editing, let i = selectedMarkIndex, marks.indices.contains(i) else { return false }
        snap(marks)
        let copy = marks[i].translated(by: CGPoint(x: 12, y: 12))
        marks.append(copy)
        selectedMarkIndex = marks.count - 1
        onChange()
        return true
    }

    @discardableResult func nudge(dx: CGFloat, dy: CGFloat, resize: Bool) -> Bool {
        if editing, !resize, let i = selectedMarkIndex, marks.indices.contains(i) {
            snap(marks)
            marks[i] = marks[i].translated(by: CGPoint(x: dx, y: dy))
            onChange()
            return true
        }
        guard let rect = validSelection, asset == nil else { return false }
        let next: CGRect
        if resize {
            let w = max(8, min(bounds.maxX - rect.minX, rect.width + dx))
            let h = max(8, min(bounds.maxY - rect.minY, rect.height + dy))
            next = CGRect(x: rect.minX, y: rect.minY, width: w, height: h)
        } else {
            next = moved(rect, by: CGPoint(x: dx, y: dy), within: bounds)
        }
        guard next != rect else { return false }
        selection = next
        onChange()
        return true
    }

    private var spaceMoveLast: CGPoint?

    func hover(at p: CGPoint) {
        hoverPoint = p; if asset != nil { return }
        var changed = false
        if (mode == .window && !pinnedWindow) || (mode == .record && validSelection == nil && gesture == nil) {
            let next = windows.first { $0.rect.contains(p) }
            if next?.id != windowTarget?.id { windowTarget = next; changed = true }
            if mode == .record, let idx = screens.firstIndex(where: { $0.rect.contains(p) }), idx != toolbarScreen {
                toolbarScreen = idx; changed = true
            }
        } else if mode == .display, let idx = screens.firstIndex(where: { $0.rect.contains(p) }), idx != toolbarScreen {
            toolbarScreen = idx; changed = true
        }
        if changed { onChange() }
    }

    func transferPointer(_ p: CGPoint) {
        guard !editing, gesture == nil, !(mode == .record && validSelection != nil) else { return }
        let idx = screens.firstIndex { $0.rect.contains(p) }
        let movedScreen = idx != nil && idx != toolbarScreen
        if let idx, movedScreen { toolbarScreen = idx }
        hover(at: p)
        if movedScreen { onChange() }
    }

    func begin(at p: CGPoint, clicks: Int) {
        hintOverride = nil
        if let idx = screens.firstIndex(where: { $0.rect.contains(p) }) { toolbarScreen = idx }
        hover(at: p)
        if asset == nil && mode == .window {
            windowTarget = windows.first { $0.rect.contains(p) }; pinnedWindow = windowTarget != nil; onChange()
            if outputRect != nil { onAcquire() }
            return
        }
        if asset == nil && mode == .display { onAcquire(); return }
        if let rect = validSelection {
            if let i = selectedMarkIndex, marks.indices.contains(i), let h = marks[i].hitHandle(p) {
                gesture = .resizeMark(i, h, marks[i], marks); onChange(); return
            }
            if clicks == 2, let i = marks.indices.reversed().first(where: { marks[$0].tool == .text && marks[$0].hitTest(p) }) {
                selectedMarkIndex = i; ink[.text] = marks[i].color
                textStyle = marks[i].textStyle; textPointSize = marks[i].resolvedTextPointSize
                onText(marks[i].points.first ?? p, i); return
            }
            if clicks == 2, tool == nil, rect.contains(p) { onCommit(false); return }
            if let h = BoxHandle.hit(p, in: rect) { selectedMarkIndex = nil; gesture = .resize(p, rect, h); return }
            if rect.contains(p) {
                if (tool == nil || !(tool?.isFreehand ?? false)),
                   let i = marks.indices.reversed().first(where: { marks[$0].hitTest(p) }) {
                    selectedMarkIndex = i; gesture = .moveMark(i, p, marks[i], marks); onChange(); return
                }
                if let tool {
                    selectedMarkIndex = nil
                    if tool == .text { onText(p, nil); return }
                    if tool == .number {
                        snap(marks)
                        let n = (marks.filter { $0.tool == .number }.compactMap { Int($0.label) }.max() ?? 0) + 1
                        marks.append(makeMark(.number, at: p, label: "\(n)")); selectedMarkIndex = marks.count - 1; onChange(); return
                    }
                    draft = makeMark(tool, at: p); gesture = .draw
                } else { selectedMarkIndex = nil; gesture = .move(p, rect); onChange() }
                return
            }
        }
        if asset != nil { return }
        marks.removeAll(); undoHistory.removeAll(); redoHistory.removeAll()
        selectedMarkIndex = nil; tool = nil; shelfOrigin = nil; selection = nil; gesture = .select(p); onChange()
    }

    func drag(to rawPoint: CGPoint, shift: Bool = false, space: Bool = false) {
        let lim = asset?.rect ?? bounds, p = clamp(rawPoint, to: lim)
        hoverPoint = p
        switch gesture {
        case let .select(s):
            if space, let cur = selection {
                let prev = spaceMoveLast ?? p
                let d = CGPoint(x: p.x - prev.x, y: p.y - prev.y)
                let shifted = moved(cur, by: d, within: lim)
                let actual = CGPoint(x: shifted.minX - cur.minX, y: shifted.minY - cur.minY)
                selection = shifted
                gesture = .select(CGPoint(x: s.x + actual.x, y: s.y + actual.y))
                spaceMoveLast = p
            } else {
                spaceMoveLast = nil
                selection = spanning(s, shift ? clamp(snapSquare(from: s, to: p), to: lim) : p)
            }
        case let .move(s, o): selection = moved(o, by: CGPoint(x: p.x - s.x, y: p.y - s.y), within: lim)
        case let .resize(s, o, h): selection = h.resize(o, by: CGPoint(x: p.x - s.x, y: p.y - s.y), within: lim)
        case let .moveMark(i, s, o, _): if marks.indices.contains(i) { marks[i] = o.translated(by: CGPoint(x: p.x - s.x, y: p.y - s.y)) }
        case let .resizeMark(i, h, o, _): if let sel = selection, marks.indices.contains(i) { marks[i] = o.resized(handle: h, to: clamp(p, to: sel), shift: shift) }
        case .draw:
            guard let sel = selection, var d = draft else { return }
            let cp = clamp(p, to: sel)
            if d.tool.isFreehand {
                if shift, let o = d.points.first { d.points = [o, clamp(snapAngle(from: o, to: cp), to: sel)] }
                else if let last = d.points.last, hypot(cp.x - last.x, cp.y - last.y) >= 1.5 { d.points.append(cp) }
            } else if let o = d.points.first {
                let t = !shift ? cp : (d.tool == .line || d.tool == .arrow ? clamp(snapAngle(from: o, to: cp), to: sel) : clamp(snapSquare(from: o, to: cp), to: sel))
                d.points[1] = t
            }
            draft = d
        case nil: return
        }
        if let idx = screens.firstIndex(where: { $0.rect.contains(p) }) { toolbarScreen = idx }
        onChange()
    }

    func end(at p: CGPoint, shift: Bool = false) {
        spaceMoveLast = nil
        guard let active = gesture else { return }
        drag(to: p, shift: shift)
        switch active {
        case let .moveMark(i, _, o, before) where marks.indices.contains(i) && marks[i].points != o.points: snap(before)
        case let .resizeMark(i, _, o, before) where marks.indices.contains(i) && marks[i].points != o.points: snap(before)
        case .draw:
            if let d = draft {
                if d.tool.isFreehand || d.points.first != d.points.last { snap(marks); marks.append(d); selectedMarkIndex = marks.count - 1 }
                draft = nil
            }
        default: break
        }
        if mode == .record, case .select = active, validSelection == nil {
            selection = windowTarget.map { $0.rect.intersection(bounds) } ?? screens[toolbarScreen].rect
        } else { selection = validSelection }
        gesture = nil; onChange()
    }

    func activate(_ m: CaptureMode) {
        hintOverride = nil; marks.removeAll(); undoHistory.removeAll(); redoHistory.removeAll()
        selectedMarkIndex = nil; draft = nil; tool = nil; asset = nil; shelfOrigin = nil
        mode = m; selection = nil; windowTarget = nil; pinnedWindow = false
        markupPrefs?.recordCaptureMode(m)
        hover(at: hoverPoint); onChange()
    }
}
