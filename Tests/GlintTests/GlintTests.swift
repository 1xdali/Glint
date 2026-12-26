import AppKit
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
    let reloaded = Preferences(defaults)
    #expect(reloaded.shortcut(.capture) == capture)
    #expect(reloaded.shortcut(.display).display == "⌘5")
    #expect(reloaded.directory?.lastPathComponent == "glint-tests")
    #expect(reloaded.rule == "Snap {date}")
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
