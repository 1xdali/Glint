import AppKit
import AVFoundation
import ImageIO
import Testing
@testable import Glint

private func bitmap(width: Int, height: Int, offset: Int = 0) -> CGImage {
    let surface = makeBitmap(width: width, height: height)!
    for y in 0..<height {
        for band in 0..<4 {
            let row = y + offset
            let base = (row * (137 + band * 2) + (row / (11 + band)) * 71) & 255
            surface.setFillColor(CGColor(srgbRed: CGFloat(base) / 255,
                                         green: CGFloat((base * 3) & 255) / 255,
                                         blue: CGFloat((base * 7) & 255) / 255, alpha: 1))
            surface.fill(CGRect(x: band * width / 4, y: height - y - 1, width: width / 4, height: 1))
        }
    }
    return surface.makeImage()!
}

@Test func mixedScaleCropAndToolbarAvoidance() throws {
    let screens = [
        ScreenFrame(rect: CGRect(x: -80, y: 0, width: 80, height: 100), image: bitmap(width: 80, height: 100)),
        ScreenFrame(rect: CGRect(x: 0, y: 0, width: 120, height: 100), image: bitmap(width: 240, height: 200))
    ]
    let output = try #require(CaptureRenderer.render(selection: CGRect(x: -10, y: 10, width: 30, height: 20),
                                                     screens: screens))
    #expect(output.width == 60)
    #expect(output.height == 40)
    #expect(CaptureRenderer.png(output)?.starts(with: [137, 80, 78, 71]) == true)

    let visible = CGRect(x: -400, y: -70, width: 700, height: 500)
    let selection = CGRect(x: -390, y: 300, width: 115, height: 118)
    let toolbar = toolbarFrame(selection: selection, visible: visible, size: CGSize(width: 325, height: 44))
    #expect(visible.contains(toolbar))
    #expect(toolbar.maxY < selection.minY)
    #expect(DesktopTransform(top: 900).rect(CGRect(x: -80, y: 920, width: 80, height: 100)).minY == -120)
}

@Test func regionSelectionMoveResizeAndCommit() {
    let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 400, height: 300))
    let session = CaptureSession(screens: [frame], pointer: CGPoint(x: 40, y: 50))
    var committed = false
    session.onCommit = { save in committed = !save }
    session.begin(at: CGPoint(x: 40, y: 50), clicks: 1)
    session.end(at: CGPoint(x: 150, y: 120))
    #expect(session.outputRect == CGRect(x: 40, y: 50, width: 110, height: 70))
    session.begin(at: CGPoint(x: 70, y: 75), clicks: 1)
    session.end(at: CGPoint(x: 90, y: 105))
    #expect(session.outputRect?.origin == CGPoint(x: 60, y: 80))
    session.begin(at: CGPoint(x: 170, y: 150), clicks: 1)
    session.end(at: CGPoint(x: 220, y: 170))
    #expect(session.outputRect?.size == CGSize(width: 160, height: 90))
    session.begin(at: CGPoint(x: 90, y: 110), clicks: 2)
    #expect(committed)
}

@Test @MainActor func selectionCornersShowResizeCursorsThroughDrag() {
    let bounds = CGRect(x: -400, y: -80, width: 400, height: 300)
    let frame = ScreenFrame(rect: bounds, image: bitmap(width: 400, height: 300))
    let session = CaptureSession(screens: [frame], pointer: .zero)
    let overlay = OverlayView(session: session, screenIndex: 0, safeRect: bounds)
    let selection = CGRect(x: -280, y: 0, width: 160, height: 120)
    let outside = CGPoint(x: 20, y: 20)

    for corner in [BoxHandle.nw, .ne, .sw, .se] {
        session.selection = selection
        overlay.refresh()
        let handle = corner.point(in: selection)
        let local = CGPoint(x: handle.x - bounds.minX, y: handle.y - bounds.minY)
        let cursor = overlay.cursor(at: local).image.tiffRepresentation
        #expect(cursor != NSCursor.crosshair.image.tiffRepresentation)
        #expect(overlay.cursor(at: CGPoint(x: local.x + 4, y: local.y + 4)).image.tiffRepresentation == cursor)
        if #available(macOS 15.0, *) {
            let positions: [BoxHandle: NSCursor.FrameResizePosition] = [
                .nw: .topLeft, .ne: .topRight, .sw: .bottomLeft, .se: .bottomRight
            ]
            let expected = NSCursor.frameResize(position: positions[corner]!, directions: .all)
            #expect(cursor == expected.image.tiffRepresentation)
        }

        session.begin(at: handle, clicks: 1)
        let target = CGPoint(x: handle.x + 15, y: handle.y + 15)
        session.drag(to: target)
        #expect(overlay.cursor(at: outside).image.tiffRepresentation == cursor)
        session.end(at: target)
        #expect(overlay.cursor(at: outside) == .crosshair)
    }
}

@Test @MainActor func selectionBordersResizeAwayFromTheirMidpointHandles() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frame = ScreenFrame(rect: bounds, image: bitmap(width: 400, height: 300))
    let session = CaptureSession(screens: [frame], pointer: .zero)
    let overlay = OverlayView(session: session, screenIndex: 0, safeRect: bounds)
    let selection = CGRect(x: 100, y: 60, width: 180, height: 140)
    let samples: [(BoxHandle, CGPoint, CGRect)] = [
        (.n, CGPoint(x: 132, y: 64), CGRect(x: 100, y: 78, width: 180, height: 122)),
        (.s, CGPoint(x: 244, y: 204), CGRect(x: 100, y: 60, width: 180, height: 158)),
        (.w, CGPoint(x: 96, y: 94), CGRect(x: 124, y: 60, width: 156, height: 140)),
        (.e, CGPoint(x: 276, y: 166), CGRect(x: 100, y: 60, width: 204, height: 140))
    ]

    for (handle, point, expected) in samples {
        session.selection = selection
        overlay.refresh()
        #expect(BoxHandle.hit(point, in: selection) == handle)
        let cursor = overlay.cursor(at: point).image.tiffRepresentation
        if #available(macOS 15.0, *) {
            let positions: [BoxHandle: NSCursor.FrameResizePosition] = [.n: .top, .s: .bottom, .w: .left, .e: .right]
            #expect(cursor == NSCursor.frameResize(position: positions[handle]!, directions: .all).image.tiffRepresentation)
        } else {
            let expectedCursor: NSCursor = handle == .n || handle == .s ? .resizeUpDown : .resizeLeftRight
            #expect(cursor == expectedCursor.image.tiffRepresentation)
        }
        session.begin(at: point, clicks: 1)
        session.end(at: CGPoint(x: point.x + 24, y: point.y + 18))
        #expect(session.validSelection == expected)
    }

    let narrow = CGRect(x: 100, y: 60, width: 12, height: 140)
    #expect(BoxHandle.hit(CGPoint(x: narrow.midX, y: narrow.midY), in: narrow) == nil)
}

@Test @MainActor func textPointSizeIsIndependentOfStrokeWidthAndSurvivesStyleEdits() {
    let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 400, height: 300))
    let session = CaptureSession(screens: [frame], pointer: .zero)
    let point = CGPoint(x: 100, y: 100)
    session.selection = rect
    session.use(.text)
    session.setActiveThickness(6)
    session.addText("Sample", at: point)
    #expect(session.marks.first?.resolvedTextPointSize == 12)
    let originalBounds = session.marks.first?.boundingBox
    session.selectedMarkIndex = 0
    session.setActiveTextPointSize(32)
    session.setActiveColor(.blue)
    session.setActiveTextStyle(.outlined)
    #expect(session.marks.first?.resolvedTextPointSize == 32)
    #expect((session.marks.first?.boundingBox.width ?? 0) > (originalBounds?.width ?? 0))
    #expect(session.thickness == 6)
    var reopenedIndex: Int?
    session.onText = { _, index in reopenedIndex = index }
    session.begin(at: point, clicks: 2)
    #expect(reopenedIndex == 0)
    #expect(session.textPointSize == 32)
    #expect(session.textStyle == .outlined)
    session.undo()
    #expect(session.marks.first?.resolvedTextPointSize == 32)
}

@Test func windowAndDisplayModeSelectTheFrontWindowAndPointerDisplay() {
    let first = ScreenFrame(rect: CGRect(x: 0, y: 0, width: 160, height: 150),
                            image: bitmap(width: 160, height: 150))
    let second = ScreenFrame(rect: CGRect(x: -160, y: 0, width: 160, height: 150),
                             image: bitmap(width: 160, height: 150))
    let front = WindowTarget(id: 11, rect: CGRect(x: 40, y: 40, width: 90, height: 80))
    let back = WindowTarget(id: 12, rect: first.rect)
    let session = CaptureSession(screens: [first, second], windows: [front, back], pointer: CGPoint(x: 60, y: 60))
    session.activate(.window)
    #expect(session.windowTarget?.id == 11)
    session.hover(at: CGPoint(x: 20, y: 20))
    #expect(session.windowTarget?.id == 12)
    session.activate(.display)
    session.hover(at: CGPoint(x: -60, y: 30))
    #expect(session.outputRect == second.rect)
    // Record mode auto-detects hovered window, falls back to full display, locks on click, and supports drag
    session.activate(.record)
    session.hover(at: CGPoint(x: 60, y: 60))
    #expect(session.outputRect == front.rect)
    session.hover(at: CGPoint(x: -60, y: 30))
    #expect(session.outputRect == second.rect)
    session.begin(at: CGPoint(x: 60, y: 60), clicks: 1)
    session.end(at: CGPoint(x: 60, y: 60))
    #expect(session.validSelection == front.rect)
    session.activate(.ocr)
    #expect(session.outputRect == nil)
}

@Test func scrollBuildsLongImageWithoutDuplicateOverlap() throws {
    let stitcher = ScrollStitcher()
    let first = bitmap(width: 160, height: 144)
    #expect(stitcher.append(first) == .first)
    #expect(stitcher.append(first) == .unchanged)
    #expect(stitcher.append(bitmap(width: 160, height: 144, offset: 31)) == .added(31))
    #expect(stitcher.append(bitmap(width: 160, height: 144, offset: 86)) == .added(86))
    #expect(stitcher.append(bitmap(width: 160, height: 144, offset: 5000)) == .unaligned)
    let result = try #require(stitcher.image())
    #expect(result.height == 230)
    let actual = try #require(RowSignature(result))
    let expected = try #require(RowSignature(bitmap(width: 160, height: 230)))
    #expect(actual.values == expected.values)

    // Verify upward scrolling also stitches cleanly
    let upStitcher = ScrollStitcher()
    #expect(upStitcher.append(bitmap(width: 160, height: 144, offset: 60)) == .first)
    #expect(upStitcher.append(bitmap(width: 160, height: 144, offset: 20)) == .added(40))
    let upResult = try #require(upStitcher.image())
    #expect(upResult.height == 184)
    let thumb = try #require(upStitcher.image(maxHeight: 92))
    #expect(thumb.height == 92)
}

@Test func filenameTokensAndExistingFilesArePreserved() throws {
    let stem = PNGFiles.stem(rule: "艺术/{date} {time}.png", now: Date(timeIntervalSince1970: 0),
                             timeZone: TimeZone(secondsFromGMT: 0)!)
    #expect(stem == "艺术-1970-01-01 000000")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try PNGFiles.save(Data([1]), in: folder, stem: stem)
    let second = try PNGFiles.save(Data([2]), in: folder, stem: stem)
    #expect(second.lastPathComponent.hasSuffix(" (2).png"))
    #expect(try Data(contentsOf: first) == Data([1]))
    #expect(try Data(contentsOf: second) == Data([2]))
}

@Test @MainActor func namingRowShowsLivePreviewAndEditPopoverUpdatesRule() throws {
    let suite = "org.glint.naming-popover-tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults)
    let settings = SettingsController(preferences: prefs, permissionCheck: { true })

    func findLabels(in view: NSView) -> [NSTextField] {
        var out: [NSTextField] = []
        if let f = view as? NSTextField { out.append(f) }
        for sub in view.subviews { out.append(contentsOf: findLabels(in: sub)) }
        return out
    }
    let preview = try #require(findLabels(in: settings.content).first { $0.stringValue.hasSuffix(".png") })
    #expect(preview.stringValue.hasPrefix("Glint "))

    var changed = 0
    let popoverVC = NamingPopoverController(preferences: prefs, onChange: { changed += 1; settings.updateFilenamePreview() }, onClose: {})
    _ = popoverVC.view
    let dateBtn = try #require(popoverVC.view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "日期" || $0.title == "Date" })
    #expect(NSApp.sendAction(try #require(dateBtn.action), to: dateBtn.target, from: dateBtn))
    #expect(changed == 1)
    #expect(!prefs.rule.contains("{date}"))
    #expect(prefs.rule.contains("{time}"))
}

@Test @MainActor func recordSetupPopoverAvoidsCoveringSelection() {
    let vis = CGRect(x: 0, y: 0, width: 1440, height: 900)
    // Shelf below selection -> sub-bar opens below shelf (pointsUp = true), never covering selection
    let selAbove = CGRect(x: 300, y: 100, width: 400, height: 300)
    let shelfBelow = CGRect(x: 360, y: 410, width: 320, height: 46)
    let below = RecordOptionsBar.placement(
        anchorFrame: CGRect(x: 600, y: 417, width: 72, height: 32),
        barFrame: shelfBelow, selection: selAbove, visible: vis
    )
    #expect(below.pointsUp)
    #expect(below.frame.minY >= shelfBelow.maxY)
    #expect(!below.frame.intersects(selAbove))

    // Shelf above selection -> sub-bar opens above shelf (pointsUp = false), never covering selection
    let selBelow = CGRect(x: 300, y: 500, width: 400, height: 300)
    let shelfAbove = CGRect(x: 360, y: 444, width: 320, height: 46)
    let above = RecordOptionsBar.placement(
        anchorFrame: CGRect(x: 600, y: 451, width: 72, height: 32),
        barFrame: shelfAbove, selection: selBelow, visible: vis
    )
    #expect(!above.pointsUp)
    #expect(above.frame.maxY <= shelfAbove.minY)
    #expect(!above.frame.intersects(selBelow))
}

@Test @MainActor func captureWindowSwitchesModesWithNumberKeysAndSpace() throws {
    let rect = CGRect(x: 0, y: 0, width: 300, height: 200)
    let session = CaptureSession(screens: [ScreenFrame(rect: rect, image: bitmap(width: 300, height: 200))],
                                 windows: [], pointer: CGPoint(x: 150, y: 100))
    let win = CaptureWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    win.session = session

    func press(_ chars: String, code: UInt16) throws {
        let ev = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: win.windowNumber, context: nil, characters: chars,
                                               charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code))
        win.sendEvent(ev)
    }

    try press("5", code: 23)
    #expect(session.mode == .record)
    try press("6", code: 22)
    #expect(session.mode == .ocr)
    try press("1", code: 18)
    #expect(session.mode == .region)
    try press(" ", code: 49)
    #expect(session.mode == .window)
    try press(" ", code: 49)
    #expect(session.mode == .region)
}

@Test func settingsStoreBothHotkeysDirectoryAndRule() {
    let suite = "org.glint.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = Preferences(defaults)
    let capture = Shortcut(code: 13, modifiers: 768, label: "W")
    #expect(settings.shortcut(.capture).display == "⇧⌘A")
    #expect(settings.shortcut(.display).display == "⌥⇧⌘A")
    settings.setShortcut(capture, for: .capture)
    settings.setShortcut(Shortcut(code: 23, modifiers: 256, label: "5"), for: .display)
    settings.directory = URL(fileURLWithPath: "/tmp/glint-tests", isDirectory: true)
    settings.rule = "  Snap {date} "
    settings.accent = .emerald
    settings.copyAndSave = true
    settings.language = .en
    let reloaded = Preferences(defaults)
    #expect(reloaded.shortcut(.capture) == capture)
    #expect(reloaded.shortcut(.display).display == "⌘5")
    #expect(reloaded.directory?.lastPathComponent == "glint-tests")
    #expect(reloaded.rule == "Snap {date}")
    #expect(reloaded.accent == .emerald)
    #expect(reloaded.copyAndSave == true)
    #expect(reloaded.language == .en)
    reloaded.clearShortcut(for: .capture)
    #expect(Preferences(defaults).activeShortcut(.capture) == nil)
    reloaded.setShortcut(capture, for: .capture)
    #expect(Preferences(defaults).activeShortcut(.capture) == capture)
}

@Test @MainActor func visionReadsChineseAndEnglishFromGeneratedPixels() async throws {
    let image = NSImage(size: NSSize(width: 920, height: 250), flipped: true) { rect in
        NSColor.white.setFill()
        rect.fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 58), .foregroundColor: NSColor.black
        ]
        ("今天明天 你好世界" as NSString).draw(at: CGPoint(x: 40, y: 34), withAttributes: attributes)
        ("Capture streets and skies" as NSString).draw(at: CGPoint(x: 40, y: 132), withAttributes: attributes)
        return true
    }
    var rect = CGRect(x: 0, y: 0, width: 920, height: 250)
    let cg = try #require(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
    let text = try await TextRecognition.read(cg)
    #expect(text.contains("你好世界"))
    #expect(text.lowercased().contains("capture streets and skies"))
}

@Test @MainActor func everyMarkupToolChangesExportPixels() throws {
    let bounds = CGRect(x: 0, y: 0, width: 160, height: 144)
    let image = bitmap(width: 320, height: 288)
    let source = ScreenFrame(rect: bounds, image: image)
    let base = try #require(RowSignature(image))
    for tool in MarkTool.allCases {
        let mark = Mark(tool: tool, points: [CGPoint(x: 15, y: 31), CGPoint(x: 136, y: 101)],
                        color: tool.defaultColor, width: 6, label: tool == .number ? "1" : "Glint")
        let result = try #require(CaptureRenderer.render(selection: bounds, screens: [source], marks: [mark]))
        #expect(result.width == 320)
        #expect(result.height == 288)
        #expect(RowSignature(result)?.values != base.values, "Missing export pixels for \(tool.title)")
    }
}

@Test func regionDraftStaysClippedAndUndoRemovesTheFinishedMark() throws {
    let rect = CGRect(x: 0, y: 0, width: 160, height: 144)
    let session = CaptureSession(screens: [ScreenFrame(rect: rect, image: bitmap(width: 160, height: 144))],
                                 pointer: CGPoint(x: 20, y: 30))
    session.begin(at: CGPoint(x: 10, y: 10), clicks: 1)
    session.end(at: CGPoint(x: 140, y: 124))
    #expect(session.editing)
    session.use(.arrow)
    session.begin(at: CGPoint(x: 44, y: 42), clicks: 1)
    session.end(at: CGPoint(x: 150, y: 135))
    #expect(session.marks.first?.points.last == CGPoint(x: 140, y: 124))
    session.undo()
    #expect(session.marks.isEmpty)
    #expect(session.validSelection != nil)
}

@Test @MainActor func generatedVideoJoinsTrimsAndExportsMP4AndGIF() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let input = folder.appendingPathComponent("synthetic.mp4")
    try await Preview.syntheticMovie(input)
    let joined = try await MovieExport.joined([input, input])
    let duration = try await joined.load(.duration).seconds
    #expect(abs(duration - 6) < 0.2)
    let mp4 = folder.appendingPathComponent("trim.mp4")
    try await MovieExport.write(joined, from: 0.5, to: 1.5, as: .mp4, at: mp4)
    let trimmed = try await AVURLAsset(url: mp4).load(.duration).seconds
    #expect(abs(trimmed - 1.0) < 0.15)
    let gif = folder.appendingPathComponent("trim.gif")
    try await MovieExport.write(joined, from: 0.5, to: 1.5, as: .gif, at: gif)
    let frames = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
    let gifCount = CGImageSourceGetCount(frames)
    #expect((1...12).contains(gifCount))
    var totalDelay = 0.0
    for i in 0..<gifCount {
        let props = CGImageSourceCopyPropertiesAtIndex(frames, i, nil) as? [CFString: Any]
        let gifDict = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        totalDelay += (gifDict?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gifDict?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0
    }
    #expect(abs(totalDelay - 1.0) < 0.08)
}

@Test @MainActor func nativeMenuUsesTheRegisteredShortcutAndSystemItems() {
    let menu = CaptureMenu()
    menu.apply(ShortcutAction.capture.defaultKey, conflicted: false)
    #expect(menu.menu.items.count == 4)
    #expect(menu.menu.items[0].keyEquivalent == "a")
    #expect(menu.menu.items[0].keyEquivalentModifierMask == [.command, .shift])
    #expect(menu.menu.items[1].isSeparatorItem)
    #expect(menu.menu.items[2].keyEquivalent == ",")
    #expect(menu.menu.items[3].keyEquivalent == "q")
    menu.apply(ShortcutAction.capture.defaultKey, conflicted: true)
    #expect(menu.menu.items[0].isEnabled)
    #expect(menu.menu.items[0].keyEquivalent.isEmpty)
}

@Test func opaqueCoverageSurvivesALaterMosaic() throws {
    let rect = CGRect(x: 0, y: 0, width: 160, height: 144)
    let source = ScreenFrame(rect: rect, image: bitmap(width: 160, height: 144))
    let points = [CGPoint(x: 25, y: 20), CGPoint(x: 110, y: 105)]
    let cover = Mark(tool: .cover, points: points, color: .black, width: 3)
    let mosaic = Mark(tool: .mosaic, points: points, color: .white, width: 3)
    let covered = try #require(CaptureRenderer.render(selection: rect, screens: [source], marks: [cover]))
    let coveredAgain = try #require(CaptureRenderer.render(selection: rect, screens: [source], marks: [cover, mosaic]))
    #expect(CaptureRenderer.png(covered) == CaptureRenderer.png(coveredAgain))
}

@Test func inaccessibleDestinationLeavesSourceAndReportsFailure() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appendingPathComponent("clip.mp4")
    try Data([7, 8, 9]).write(to: source)
    #expect(throws: (any Error).self) {
        try PNGFiles.save(file: source, in: folder.appendingPathComponent("absent"), stem: "Glint", extension: "mp4")
    }
    #expect(try Data(contentsOf: source) == Data([7, 8, 9]))
}

@Test func pointerCanTransferScreensBeforeSelectionButDoesNotStealAnEditedRegion() {
    let image = bitmap(width: 160, height: 144)
    let screens = [
        ScreenFrame(rect: CGRect(x: 0, y: 0, width: 160, height: 144), image: image),
        ScreenFrame(rect: CGRect(x: -160, y: -96, width: 160, height: 144), image: image)
    ]
    let session = CaptureSession(screens: screens, pointer: CGPoint(x: 40, y: 30))
    #expect(session.toolbarScreen == 0)
    session.transferPointer(CGPoint(x: -50, y: 30))
    #expect(session.toolbarScreen == 1)
    session.activate(.window)
    session.transferPointer(CGPoint(x: 40, y: 30))
    #expect(session.toolbarScreen == 0)
    session.activate(.region)
    session.begin(at: CGPoint(x: -60, y: 0), clicks: 1)
    session.end(at: CGPoint(x: 60, y: 40))
    #expect(session.outputRect == CGRect(x: -60, y: 0, width: 120, height: 40))
    #expect(session.toolbarScreen == 0)
    session.transferPointer(CGPoint(x: -40, y: 36))
    #expect(session.toolbarScreen == 0)
}

@Test @MainActor func settingsCloseButtonIsReachableThroughWindowChrome() throws {
    let suite = "org.glint.close-button-tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = SettingsController(preferences: Preferences(defaults), permissionCheck: { true })
    let button = try #require(settings.content.subviews.compactMap { $0 as? NSButton }
        .first { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == .command })
    let frameView = try #require(settings.content.superview)
    frameView.layoutSubtreeIfNeeded()
    let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: frameView.superview)
    #expect(frameView.hitTest(center) === button)
    #expect(NSApp.sendAction(try #require(button.action), to: button.target, from: button))
}

@Test @MainActor func welcomeRoutesThePrimaryActionThroughPermissionAndRefreshesOnReturn() throws {
    var allowed = false
    var requests = 0
    var results: [Bool] = []
    let guide = Welcome(shortcut: "⇧⌘A", access: { allowed }, requestAccess: { requests += 1 }) {
        results.append($0)
    }
    let primary = try #require(guide.content.subviews.compactMap { $0 as? NSButton }
        .first { $0.identifier?.rawValue == "welcome-primary" })
    #expect(primary.title == "授权录屏权限")
    #expect(primary.keyEquivalent == "\r")
    primary.performClick(nil)
    #expect(requests == 1)
    #expect(results.isEmpty)

    allowed = true
    guide.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    #expect(primary.title == "开始第一次截图")
    primary.performClick(nil)
    #expect(results == [true])

    allowed = false
    primary.performClick(nil)
    #expect(requests == 2)
    #expect(results == [true])
}

@Test func redoShiftConstrainMarkMoveDeleteAndHexSample() throws {
    let rect = CGRect(x: 0, y: 0, width: 200, height: 160)
    let session = CaptureSession(screens: [ScreenFrame(rect: rect, image: bitmap(width: 200, height: 160))],
                                 pointer: CGPoint(x: 20, y: 20))
    session.begin(at: CGPoint(x: 10, y: 10), clicks: 1)
    session.end(at: CGPoint(x: 190, y: 150))
    session.use(.rectangle)
    session.begin(at: CGPoint(x: 30, y: 30), clicks: 1)
    session.end(at: CGPoint(x: 90, y: 60), shift: true)
    let rectMark = try #require(session.marks.first)
    let box = spanning(rectMark.points[0], rectMark.points[1])
    #expect(abs(box.width - box.height) < 0.01)

    // Undo & Redo
    session.undo()
    #expect(session.marks.isEmpty)
    #expect(session.canRedo)
    session.redo()
    #expect(session.marks.count == 1)

    // Select, restyle, move, and delete existing mark
    session.use(.rectangle) // deselect tool
    session.begin(at: CGPoint(x: 30, y: 45), clicks: 1)
    #expect(session.selectedMarkIndex == 0)
    session.setActiveColor(.systemGreen)
    session.setActiveThickness(6.0)
    #expect(session.marks[0].color == .systemGreen)
    #expect(session.marks[0].width == 6.0)
    session.end(at: CGPoint(x: 45, y: 55))
    #expect(session.marks[0].points[0] == CGPoint(x: 45, y: 40))
    #expect(session.deleteSelectedMark())
    #expect(session.marks.isEmpty)

    // Resize arrow via its end handle and verify snapshot undo/redo
    session.use(.arrow)
    session.begin(at: CGPoint(x: 40, y: 40), clicks: 1)
    session.end(at: CGPoint(x: 100, y: 80))
    #expect(session.selectedMarkIndex == 0)
    // Grab the arrow's end handle at (100, 80) and move it to (140, 80)
    session.begin(at: CGPoint(x: 100, y: 80), clicks: 1)
    session.end(at: CGPoint(x: 140, y: 80))
    #expect(session.marks[0].points[1] == CGPoint(x: 140, y: 80))
    // Undo restores the pre-resize endpoint (100, 80) without deleting the arrow!
    session.undo()
    #expect(session.marks.count == 1)
    #expect(session.marks[0].points[1] == CGPoint(x: 100, y: 80))
    session.redo()
    #expect(session.marks[0].points[1] == CGPoint(x: 140, y: 80))
}

@Test @MainActor func crosshairGuidesVisibilityAcrossModesAndSelection() {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
    let frame = ScreenFrame(rect: bounds, image: bitmap(width: 600, height: 400))
    let pointer = CGPoint(x: 120, y: 90)
    let session = CaptureSession(screens: [frame], pointer: pointer)
    let overlay = OverlayView(session: session, screenIndex: 0, safeRect: bounds)

    // Shown immediately in region mode before selection
    #expect(overlay.isShowingCrosshairGuides)
    #expect(overlay.shouldShowCrosshairGuides(at: pointer))

    // Hidden when hovering the floating tool shelf
    let shelfCenter = CGPoint(x: overlay.shelf.frame.midX, y: overlay.shelf.frame.midY)
    #expect(!overlay.shouldShowCrosshairGuides(at: shelfCenter))

    // Hidden in window / display modes, shown in scroll / record / ocr modes
    session.activate(.window); overlay.refresh()
    #expect(!overlay.isShowingCrosshairGuides)
    session.activate(.display); overlay.refresh()
    #expect(!overlay.isShowingCrosshairGuides)
    for mode in [CaptureMode.scroll, .record, .ocr, .region] {
        session.activate(mode); overlay.refresh()
        #expect(overlay.isShowingCrosshairGuides)
    }

    // Stays visible while dragging a selection, hides once selection is finalized
    session.begin(at: pointer, clicks: 1)
    session.drag(to: CGPoint(x: 260, y: 200))
    overlay.refresh()
    #expect(overlay.isShowingCrosshairGuides)
    session.end(at: CGPoint(x: 260, y: 200))
    overlay.refresh()
    #expect(!overlay.isShowingCrosshairGuides)
}

@Test @MainActor func stressDual4KSelectionDragAndToolbarHover() {
    // Simulate dual 4K displays: 1920x1080@2x (3840x2160) + vertical 1080x1920@2x (2160x3840)
    let mainRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let sideRect = CGRect(x: 1920, y: 0, width: 1080, height: 1920)
    let mainImg = bitmap(width: 3840, height: 2160)
    let sideImg = bitmap(width: 2160, height: 3840)
    let frames = [ScreenFrame(rect: mainRect, image: mainImg), ScreenFrame(rect: sideRect, image: sideImg)]
    let windows: [WindowTarget] = (0..<80).map { (i: Int) -> WindowTarget in
        let wx = CGFloat((i * 97) % 1600)
        let wy = CGFloat((i * 61) % 800)
        return WindowTarget(id: CGWindowID(100 + i), rect: CGRect(x: wx, y: wy, width: 320, height: 240))
    }
    let session = CaptureSession(screens: frames, windows: windows, pointer: CGPoint(x: 500, y: 500))
    let overlay0 = OverlayView(session: session, screenIndex: 0, safeRect: mainRect)
    let overlay1 = OverlayView(session: session, screenIndex: 1, safeRect: sideRect)
    session.onChange = { overlay0.refresh(); overlay1.refresh() }

    // 1. Rapid pointer sweep across ToolShelf + gaps + screen (2,000 events)
    let shelfFrame = overlay0.shelf.frame
    var hoverSamples: [Double] = []
    hoverSamples.reserveCapacity(2000)
    for i in 0..<2000 {
        let t0 = CFAbsoluteTimeGetCurrent()
        let x = shelfFrame.minX - 20 + CGFloat(i % Int(shelfFrame.width + 40))
        let y = (i % 5 == 0) ? 200 : shelfFrame.midY
        overlay0.handlePointerMove(at: CGPoint(x: x, y: y))
        hoverSamples.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
    }

    // 2. Continuous 144Hz-style selection drag across dual 4K (1,000 frames)
    var dragSamples: [Double] = []
    dragSamples.reserveCapacity(1000)
    session.begin(at: CGPoint(x: 100, y: 100), clicks: 1)
    for i in 1...1000 {
        let t0 = CFAbsoluteTimeGetCurrent()
        let x = 100 + CGFloat(i) * 2.4
        let y = 100 + CGFloat(i % 900)
        session.drag(to: CGPoint(x: x, y: y))
        dragSamples.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
    }
    session.end(at: CGPoint(x: 1800, y: 980))

    // 3. Window-mode rapid hover across 80 windows (500 frames)
    session.activate(.window)
    var windowHoverSamples: [Double] = []
    windowHoverSamples.reserveCapacity(500)
    for i in 0..<500 {
        let t0 = CFAbsoluteTimeGetCurrent()
        overlay0.handlePointerMove(at: CGPoint(x: CGFloat((i * 37) % 1900), y: CGFloat((i * 29) % 900)))
        windowHoverSamples.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
    }

    func stats(_ xs: [Double]) -> (avg: Double, p95: Double, max: Double) {
        let s = xs.sorted()
        let avg = s.reduce(0, +) / Double(s.count)
        let p95 = s[min(s.count - 1, Int(Double(s.count) * 0.95))]
        return (avg, p95, s.last ?? 0)
    }
    let h = stats(hoverSamples), d = stats(dragSamples), w = stats(windowHoverSamples)
    print(String(format: "[STRESS] 4K Hover(2000): avg=%.3fms p95=%.3fms max=%.3fms", h.avg, h.p95, h.max))
    print(String(format: "[STRESS] Dual-4K Drag(1000): avg=%.3fms p95=%.3fms max=%.3fms", d.avg, d.p95, d.max))
    print(String(format: "[STRESS] WindowHover(500): avg=%.3fms p95=%.3fms max=%.3fms", w.avg, w.p95, w.max))

    // 144Hz frame budget is 6.94ms; p95 should stay well under 2ms
    #expect(h.p95 < 2.0)
    #expect(d.p95 < 2.0)
    #expect(w.p95 < 2.0)
}

@Test func stressHeavyMarkup4KExportAndScrollStitching() throws {
    // 1. Heavy markup storm: 120 marks (freehand, mosaic, arrow, rect, text, number, highlight) + 4K render & PNG encode
    let rect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 3840, height: 2160))
    var marks: [Mark] = []
    for i in 0..<120 {
        let x = CGFloat((i * 113) % 1600 + 40), y = CGFloat((i * 71) % 850 + 40)
        switch i % 6 {
        case 0:
            let pts = (0..<60).map { j in CGPoint(x: x + CGFloat(j * 3), y: y + sin(CGFloat(j) * 0.2) * 20) }
            marks.append(Mark(tool: .pen, points: pts, color: .systemRed, width: 3))
        case 1:
            marks.append(Mark(tool: .mosaic, points: [CGPoint(x: x, y: y), CGPoint(x: x + 120, y: y + 60)], color: .black, width: 3))
        case 2:
            marks.append(Mark(tool: .arrow, points: [CGPoint(x: x, y: y), CGPoint(x: x + 140, y: y + 80)], color: .systemBlue, width: 4))
        case 3:
            marks.append(Mark(tool: .rectangle, points: [CGPoint(x: x, y: y), CGPoint(x: x + 160, y: y + 90)], color: .systemOrange, width: 3))
        case 4:
            marks.append(Mark(tool: .number, points: [CGPoint(x: x, y: y)], color: .systemBlue, width: 3, label: "\(i)"))
        default:
            marks.append(Mark(tool: .text, points: [CGPoint(x: x, y: y)], color: .white, width: 3, label: "Glint #\(i)", textStyle: .filled, textPointSize: 16))
        }
    }
    let tRender = CFAbsoluteTimeGetCurrent()
    let rendered = try #require(CaptureRenderer.render(selection: rect, screens: [frame], marks: marks))
    let renderMs = (CFAbsoluteTimeGetCurrent() - tRender) * 1000
    let tPng = CFAbsoluteTimeGetCurrent()
    let png = try #require(CaptureRenderer.png(rendered))
    let pngMs = (CFAbsoluteTimeGetCurrent() - tPng) * 1000
    #expect(rendered.width == 3840 && rendered.height == 2160)
    #expect(!png.isEmpty)

    // 2. Scroll stitcher stress: 40 sequential Retina-width frames
    let stitcher = ScrollStitcher()
    var stitchMs: [Double] = []
    for step in 0..<40 {
        let img = bitmap(width: 1200, height: 600, offset: step * 180)
        let t0 = CFAbsoluteTimeGetCurrent()
        let res = stitcher.append(img)
        stitchMs.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        if step == 0 { #expect(res == .first) }
        else { #expect(res == .added(step * 180)) }
    }
    let stitched = try #require(stitcher.image())
    let avgStitch = stitchMs.reduce(0, +) / Double(stitchMs.count)
    print(String(format: "[STRESS] 4K Render(120 marks)=%.1fms, PNG(%.1fMB)=%.1fms, ScrollStitch(40 frames)=%.2fms/frame (%dx%d)",
                 renderMs, Double(png.count) / 1_048_576, pngMs, avgStitch, stitched.width, stitched.height))
    #expect(stitched.height == 600 + 39 * 180)
    #expect(avgStitch < 15.0)
    let thumb = try #require(stitcher.image(maxHeight: 420))
    #expect(thumb.height == 420)

    // Verify zero dark seam lines on uniform-white regions across 15 fractional-height strips
    let seamStitcher = ScrollStitcher()
    for step in 0..<15 {
        let surface = makeBitmap(width: 400, height: 300)!
        surface.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        surface.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        // Add a small patterned strip on the left so RowSignature aligns cleanly, leaving the right half pure white
        for row in 0..<300 {
            let v = CGFloat(((row + step * 73) * 53) & 255) / 255
            surface.setFillColor(CGColor(srgbRed: v, green: v * 0.5, blue: 1 - v, alpha: 1))
            surface.fill(CGRect(x: 40, y: 299 - row, width: 80, height: 1))
        }
        _ = seamStitcher.append(surface.makeImage()!)
    }
    let seamThumb = try #require(seamStitcher.image(maxHeight: 420))
    let probe = makeBitmap(width: seamThumb.width, height: seamThumb.height)!
    probe.draw(seamThumb, in: CGRect(x: 0, y: 0, width: seamThumb.width, height: seamThumb.height))
    let bytes = probe.data!.assumingMemoryBound(to: UInt8.self)
    let sampleX = seamThumb.width - 4
    for y in 0..<seamThumb.height {
        let o = y * probe.bytesPerRow + sampleX * 4
        #expect(bytes[o] == 255 && bytes[o + 1] == 255 && bytes[o + 2] == 255)
    }

    // Verify mostly-white chat page aligns text cleanly without slicing, and reversing direction never duplicates
    let chatDocH = 900
    let chatDoc = makeBitmap(width: 360, height: chatDocH)!
    chatDoc.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    chatDoc.fill(CGRect(x: 0, y: 0, width: 360, height: chatDocH))
    // Sparse dark "text lines" on white background (80% white, unique widths/positions)
    for idx in 0..<18 {
        let y = chatDocH - 30 - idx * 48
        chatDoc.setFillColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1))
        chatDoc.fill(CGRect(x: 36 + (idx % 3) * 24, y: y, width: 120 + (idx * 37) % 140, height: 10))
    }
    let fullChat = chatDoc.makeImage()!
    let chatStitcher = ScrollStitcher()
    let f0 = fullChat.cropping(to: CGRect(x: 0, y: 0, width: 360, height: 320))!
    let f1 = fullChat.cropping(to: CGRect(x: 0, y: 120, width: 360, height: 320))!
    let f2 = fullChat.cropping(to: CGRect(x: 0, y: 260, width: 360, height: 320))!
    #expect(chatStitcher.append(f0) == .first)
    #expect(chatStitcher.append(f1) == .added(120))
    #expect(chatStitcher.append(f2) == .added(260))
    // Reversing back up to f1 must NOT insert duplicate strips in reverse order
    #expect(chatStitcher.append(f1) == .unchanged)
    let f3 = fullChat.cropping(to: CGRect(x: 0, y: 380, width: 360, height: 320))!
    #expect(chatStitcher.append(f3) == .added(380))
    let chatOut = try #require(chatStitcher.image())
    #expect(chatOut.height == 700)

    // Verify sticky-header detection: fixed 40px dark header at top is kept once and never duplicated mid-page
    let stickyStitcher = ScrollStitcher()
    for step in 0..<4 {
        let baseImg = bitmap(width: 320, height: 300, offset: step * 80)
        let surface = makeBitmap(width: 320, height: 300)!
        surface.draw(baseImg, in: CGRect(x: 0, y: 0, width: 320, height: 300))
        // Fixed 40px dark header at top (CG y = 260..300 -> top-down rows 0..<40)
        surface.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1))
        surface.fill(CGRect(x: 0, y: 260, width: 320, height: 40))
        let res = stickyStitcher.append(surface.makeImage()!)
        if step == 0 { #expect(res == .first) } else { #expect(res == .added(step * 80)) }
    }
    let stickyOut = try #require(stickyStitcher.image())
    #expect(stickyOut.height == 300 + 3 * 80)
}

@Test func shottrNudgeDuplicateSpaceDragAndOCRHelpers() {
    let rect = CGRect(x: 0, y: 0, width: 500, height: 400)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 500, height: 400))
    let session = CaptureSession(screens: [frame], pointer: CGPoint(x: 40, y: 40))

    // Space-drag repositions active selection mid-drag
    session.begin(at: CGPoint(x: 40, y: 40), clicks: 1)
    session.drag(to: CGPoint(x: 140, y: 120))
    #expect(session.selection == CGRect(x: 40, y: 40, width: 100, height: 80))
    session.drag(to: CGPoint(x: 140, y: 120), space: true)
    session.drag(to: CGPoint(x: 170, y: 140), space: true)
    #expect(session.selection == CGRect(x: 70, y: 60, width: 100, height: 80))
    session.end(at: CGPoint(x: 170, y: 140))

    // Arrow nudge moves & Option-arrow resizes selection
    #expect(session.nudge(dx: 10, dy: -5, resize: false))
    #expect(session.validSelection == CGRect(x: 80, y: 55, width: 100, height: 80))
    #expect(session.nudge(dx: 12, dy: 8, resize: true))
    #expect(session.validSelection == CGRect(x: 80, y: 55, width: 112, height: 88))

    // Duplicate & nudge selected mark
    session.use(.rectangle)
    session.begin(at: CGPoint(x: 90, y: 65), clicks: 1)
    session.end(at: CGPoint(x: 130, y: 95))
    #expect(session.duplicateSelectedMark())
    #expect(session.marks.count == 2)
    #expect(session.selectedMarkIndex == 1)
    #expect(session.marks[1].points[0] == CGPoint(x: 102, y: 77))
    #expect(session.nudge(dx: 5, dy: -2, resize: false))
    #expect(session.marks[1].points[0] == CGPoint(x: 107, y: 75))

    // Smart OCR line joining (CJK seamless, English space, paragraphs preserved) & URL detection
    let joined = TextRecognition.joinLines("第一行中文\n第二行中文\n\nHello\nworld\nhttps://github.com/1xdali/Glint")
    #expect(joined == "第一行中文第二行中文\n\nHello world https://github.com/1xdali/Glint")
    #expect(TextRecognition.firstURL(in: joined)?.absoluteString == "https://github.com/1xdali/Glint")
}

@Test func markupPreferencesPersistAndBracketSteppingWorks() {
    let suite = "org.glint.test.markup.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults)

    let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 400, height: 300))

    let s1 = CaptureSession(screens: [frame], pointer: .zero, markupPreferences: prefs)
    s1.selection = rect
    s1.use(.arrow)
    s1.setActiveColor(.systemGreen)
    #expect(s1.stepActiveSize(delta: 1))
    #expect(s1.thickness == 6.0)
    s1.use(.text)
    s1.setActiveTextStyle(.filled)
    #expect(s1.stepActiveSize(delta: 1))
    #expect(s1.textPointSize == 16)

    // New session restores persisted thickness, text style, point size, and per-tool color
    let s2 = CaptureSession(screens: [frame], pointer: .zero, markupPreferences: prefs)
    #expect(s2.thickness == 6.0)
    #expect(s2.textStyle == .filled)
    #expect(s2.textPointSize == 16)
    let savedArrow = s2.ink[.arrow]?.usingColorSpace(.sRGB)
    let expectedGreen = NSColor.systemGreen.usingColorSpace(.sRGB)
    #expect(savedArrow != nil && expectedGreen != nil)
    #expect(abs((savedArrow?.greenComponent ?? 0) - (expectedGreen?.greenComponent ?? 1)) < 0.02)
}

@Test func recentCaptureModePersistsWithinWindowAndResetsAfterExpiry() {
    let suite = "org.glint.test.recentmode.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults)

    let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frame = ScreenFrame(rect: rect, image: bitmap(width: 400, height: 300))
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    // Default is .region
    #expect(prefs.recentCaptureMode(now: t0) == .region)

    // Selecting .scroll persists within 5 minutes
    prefs.recordCaptureMode(.scroll, at: t0)
    let withinWindow = CaptureSession(screens: [frame], pointer: .zero, markupPreferences: prefs,
                                      now: t0.addingTimeInterval(Preferences.recentModeTimeout - 10))
    #expect(withinWindow.mode == .scroll)

    // Past the timeout window, automatically resets back to .region
    let expired = CaptureSession(screens: [frame], pointer: .zero, markupPreferences: prefs,
                                 now: t0.addingTimeInterval(Preferences.recentModeTimeout + 1))
    #expect(expired.mode == .region)
}

@Test @MainActor func ocrWindowOrderedClickStitchingAndDeselect() {
    let img = bitmap(width: 400, height: 300)
    let blocks = [
        OCRBlock(box: CGRect(x: 0.05, y: 0.10, width: 0.6, height: 0.15), text: "第一段合并后的单行内容", rawText: "第一段\n合并后的单行内容"),
        OCRBlock(box: CGRect(x: 0.05, y: 0.40, width: 0.5, height: 0.12), text: "Second paragraph single line", rawText: "Second paragraph\nsingle line"),
        OCRBlock(box: CGRect(x: 0.05, y: 0.70, width: 0.4, height: 0.10), text: "第三段结论", rawText: "第三段结论")
    ]
    let doc = OCRDocument(blocks: blocks,
                          fullText: blocks.map(\.rawText).joined(separator: "\n"),
                          joinedText: blocks.map(\.text).joined(separator: "\n"))
    let win = OCRWindow(image: img, document: doc)

    // Click in custom order: 2 -> 0 -> 1
    win.toggleBlockSelection(at: 2)
    win.toggleBlockSelection(at: 0)
    win.toggleBlockSelection(at: 1)
    let expected = "第三段结论\n第一段合并后的单行内容\nSecond paragraph single line"
    #expect(win.currentText == expected)
    #expect(win.previewTextView.string == expected)
    #expect(!win.previewScrollView.frame.isNull)
    #expect(win.previewScrollView.frame.width > 100)
    #expect(win.previewScrollView.frame.height > 80)

    // Clicking block 0 again deselects it and keeps remaining order
    win.toggleBlockSelection(at: 0)
    #expect(win.currentText == "第三段结论\nSecond paragraph single line")
    #expect(win.previewTextView.string == "第三段结论\nSecond paragraph single line")

    // Manual edit in preview is preserved when copying and when appending another clicked block
    #expect(win.previewTextView.isEditable)
    win.previewTextView.string = "第三段结论(已删符号)\nSecond paragraph single line"
    win.textDidChange(Notification(name: NSText.didChangeNotification, object: win.previewTextView))
    #expect(win.currentText == "第三段结论(已删符号)\nSecond paragraph single line")
    win.toggleBlockSelection(at: 0)
    #expect(win.currentText == "第三段结论(已删符号)\nSecond paragraph single line\n第一段合并后的单行内容")
}

@Test @MainActor func captureModeOrderPersistsAndAppliesToShelfAndNumberKeys() {
    let suite = "glint.mode.order.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults)

    // Default matches CaptureMode.allCases
    #expect(prefs.captureModeOrder == CaptureMode.allCases)

    // Custom order persists and normalizes missing/duplicate entries
    let custom: [CaptureMode] = [.ocr, .scroll, .region, .window, .display, .record]
    prefs.captureModeOrder = custom
    #expect(prefs.captureModeOrder == custom)

    prefs.captureModeOrder = [.scroll, .scroll, .ocr]
    #expect(prefs.captureModeOrder.prefix(2) == [.scroll, .ocr])
    #expect(prefs.captureModeOrder.count == CaptureMode.allCases.count)

    // CaptureSession & CaptureWindow number keys follow custom order
    prefs.captureModeOrder = custom
    let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
    let session = CaptureSession(screens: [ScreenFrame(rect: rect, image: bitmap(width: 400, height: 300))],
                                 pointer: .zero, markupPreferences: prefs)
    #expect(session.orderedModes == custom)
    let w = CaptureWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
    w.session = session
    let ev1 = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                               context: nil, characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18)!
    w.sendEvent(ev1)
    #expect(session.mode == .ocr)
    let ev2 = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                               context: nil, characters: "2", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19)!
    w.sendEvent(ev2)
    #expect(session.mode == .scroll)
}

@Test @MainActor func welcomeSupportsRecordingNewCaptureShortcut() {
    var registered: Shortcut?
    let w = Welcome(
        shortcut: "⌥⇧A",
        access: { true },
        requestAccess: {},
        onRegisterShortcut: { key in registered = key; return true },
        onClearShortcut: { registered = nil },
        done: { _ in }
    )
    w.startRecording()
    #expect(w.recording)
    let newKey = ShortcutAction.display.defaultKey
    w.receive(newKey)
    #expect(!w.recording)
    #expect(registered == newKey)
    #expect(w.shortcutDisplay == newKey.display)
}
