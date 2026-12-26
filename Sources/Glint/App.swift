import AppKit
import AVFoundation
import Carbon
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
final class GlintApp: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private let registry = ShortcutRegistry()
    private let menu = CaptureMenu()
    private var status: NSStatusItem?
    private var settings: SettingsController?
    private var conflicts: Set<ShortcutAction> = []
    private var captureWindows: [CaptureWindow] = []
    private var pointerMonitor: Any?
    private var localPointerMonitor: Any?
    private var pointerTimer: Timer?
    private var lastTrackedPoint: CGPoint = .zero
    private var session: CaptureSession?
    private var scrolling: ScrollingCapture?
    private var ocr: OCRWindow?
    private var pinned: [PinWindow] = []
    private var toast: ToastHUD?
    private var guide: Welcome?
    private var movies: [MovieReview] = []
    private var recording: AnyObject?
    private let recordOptions = NSPopover()
    private var busy = false
    private var previous: NSRunningApplication?
    private var wasSettingsVisible = false
    private var displayRevision = 0
    private var captureRequest: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.isFinishedLaunching
           }) {
            NSApp.terminate(nil)
            return
        }
        let appMenu = NSMenu()
        let root = NSMenuItem()
        let commands = NSMenu()
        let settingsItem = NSMenuItem(title: "设置", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        commands.addItem(settingsItem)
        commands.addItem(.separator())
        commands.addItem(withTitle: "退出 Glint", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        root.submenu = commands
        appMenu.addItem(root)
        NSApp.mainMenu = appMenu

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = glintGlyph(size: 18, color: .black)
        icon.isTemplate = true
        status?.button?.image = icon
        status?.button?.setAccessibilityLabel("Glint")
        status?.menu = menu.menu
        menu.onCapture = { [weak self] in self?.start(.capture) }
        menu.onSettings = { [weak self] in self?.showSettings() }
        menu.onQuit = { NSApp.terminate(nil) }

        for action in ShortcutAction.allCases where !registry.register(preferences.shortcut(action), for: action) {
            conflicts.insert(action)
        }
        registry.onAction = { [weak self] action in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.settings?.recording != nil {
                    self.settings?.receive(self.preferences.shortcut(action))
                } else {
                    self.start(action)
                }
            }
        }
        refreshMenu()
        DesktopCapture.prewarm()
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
        if !loginLaunch {
            if !conflicts.isEmpty { showSettings() }
            if !UserDefaults.standard.bool(forKey: "welcome-v2-complete") { showGuide() }
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        displayRevision += 1
        DesktopCapture.invalidateCache()
        if session != nil { dismissOverlay() }
        scrolling?.cancelCapture()
        if #available(macOS 15, *) { (recording as? RegionRecorder)?.finish() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func showSettings() {
        conflicts = Set(conflicts.filter { !registry.register(preferences.shortcut($0), for: $0) })
        refreshMenu()
        if settings == nil {
            let controller = SettingsController(preferences: preferences)
            controller.register = { [weak self] key, action in
                guard let self, self.registry.register(key, for: action) else { return false }
                self.preferences.setShortcut(key, for: action)
                self.conflicts.remove(action)
                self.refreshMenu()
                return true
            }
            settings = controller
        }
        settings?.failed = conflicts
        settings?.show()
    }

    private func refreshMenu() {
        menu.apply(preferences.shortcut(.capture), conflicted: conflicts.contains(.capture))
        status?.button?.toolTip = conflicts.isEmpty ? "Glint  \(preferences.shortcut(.capture).display)" : "Glint · 快捷键冲突"
    }

    private func start(_ action: ShortcutAction) {
        if recording != nil { return }
        if let scrolling { scrolling.cancelCapture(); return }
        if session != nil { dismissOverlay(); return }
        if captureRequest != nil {
            captureRequest = nil
            restoreSettings()
            return
        }
        guard !busy else { return }
        guard CGPreflightScreenCaptureAccess() else {
            busy = true
            showPermission()
            busy = false
            return
        }
        previous = NSWorkspace.shared.frontmostApplication
        wasSettingsVisible = settings?.window.isVisible == true
        settings?.window.orderOut(nil)
        ocr?.window.close()
        ocr = nil
        busy = true
        let request = UUID()
        captureRequest = request
        let revision = displayRevision
        Task {
            defer {
                if captureRequest == request { captureRequest = nil }
                busy = false
            }
            do {
                let (transform, displays) = DesktopCapture.layout()
                guard !displays.isEmpty else { throw CaptureError.noDisplay }
                let pointer = transform.point(NSEvent.mouseLocation)
                let content = try await DesktopCapture.fastContent()
                if action == .display {
                    let display = displays.first { $0.rect.contains(pointer) } ?? displays[0]
                    let screen = try await DesktopCapture.snapshots(content: content, displays: [display])
                    guard captureRequest == request, displayRevision == revision, let image = screen.first?.image
                    else { restoreSettings(); return }
                    restoreSettings()
                    try publish(image, save: false)
                } else {
                    let frames = try await DesktopCapture.snapshots(content: content, displays: displays)
                    guard captureRequest == request, displayRevision == revision else { restoreSettings(); return }
                    let capture = CaptureSession(screens: frames, windows: DesktopCapture.windowTargets(in: content),
                                                 pointer: pointer)
                    showOverlay(capture, displays: displays, transform: transform, content: content)
                }
            } catch {
                restoreSettings()
                if captureRequest == request { alert(title: "无法截图", description: error.localizedDescription) }
            }
        }
    }

    private func showOverlay(_ capture: CaptureSession, displays: [DisplayInfo], transform: DesktopTransform,
                             content: SCShareableContent) {
        session = capture
        capture.onCancel = { [weak self] in self?.dismissOverlay() }
        capture.onChange = { [weak self, weak capture] in
            if let capture { self?.refreshOverlays(capture) }
        }
        capture.onText = { [weak self, weak capture] point, editIndex in
            guard let self, let capture else { return }
            (self.captureWindows[capture.toolbarScreen].contentView as? OverlayView)?.enterText(at: point, editing: editIndex)
        }
        capture.onAcquire = { [weak self, weak capture] in
            guard let self, let capture else { return }
            self.commit(capture, save: false, displays: displays, transform: transform, content: content)
        }
        capture.onPin = { [weak self, weak capture] in
            guard let self, let capture, let image = self.render(capture) else { return }
            self.dismissOverlay()
            self.pin(image)
        }
        capture.onRecognize = { [weak self, weak capture] in
            guard let self, let capture, let image = self.render(capture), !self.busy else { return }
            self.busy = true
            Task {
                defer { self.busy = false }
                do {
                    let result = try await TextRecognition.read(image)
                    guard self.session === capture else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result, forType: .string)
                    capture.hintOverride = "已复制识别文字"
                } catch { capture.hintOverride = error.localizedDescription }
                capture.onChange()
            }
        }
        capture.onScroll = { [weak self, weak capture] in
            guard let self, let capture, let rect = capture.validSelection else { return }
            self.startScroll(rect, capture: capture, displays: displays, transform: transform, content: content)
        }
        if #available(macOS 15, *) {
            capture.onRecord = { [weak self, weak capture] anchor in
                guard let self, let capture else { return }
                self.configureRecording(anchor, capture: capture, displays: displays, transform: transform)
            }
        }
        capture.onCommit = { [weak self, weak capture] save in
            guard let self, let capture else { return }
            self.commit(capture, save: save, displays: displays, transform: transform, content: content)
        }
        for (index, display) in displays.enumerated() {
            let window = CaptureWindow(contentRect: display.appKitFrame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            window.session = capture
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.animationBehavior = .none
            window.setFrame(display.appKitFrame, display: false)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.acceptsMouseMovedEvents = true
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            let view = OverlayView(session: capture, screenIndex: index, safeRect: display.visible)
            window.contentView = view
            window.initialFirstResponder = view
            captureWindows.append(window)
        }
        refreshOverlays(capture)
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) {
            [weak capture] event in
            guard let capture else { return }
            let p = transform.point(NSEvent.mouseLocation)
            if capture.gesture != nil, event.type == .leftMouseDragged {
                capture.drag(to: p, shift: event.modifierFlags.contains(.shift))
            } else {
                capture.transferPointer(p)
            }
        }
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) {
            [weak capture] event in
            if let capture { capture.transferPointer(transform.point(NSEvent.mouseLocation)) }
            return event
        }
        // Lightweight cross-screen cursor tracker so moving to an inactive display immediately
        // transfers the overlay, window highlight, and toolbar without needing a click!
        lastTrackedPoint = transform.point(NSEvent.mouseLocation)
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.032, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let active = self.session, active.gesture == nil else { return }
                let p = transform.point(NSEvent.mouseLocation)
                guard p != self.lastTrackedPoint else { return }
                self.lastTrackedPoint = p
                active.transferPointer(p)
            }
        }
        NSCursor.crosshair.set()
    }

    private func refreshOverlays(_ capture: CaptureSession) {
        guard session === capture, captureWindows.indices.contains(capture.toolbarScreen) else { return }
        for (i, window) in captureWindows.enumerated() {
            guard let view = window.contentView as? OverlayView else { continue }
            let intersects = capture.outputRect.map { capture.editing && $0.intersects(capture.screens[i].rect) } ?? false
            if i == capture.toolbarScreen || intersects || (capture.gesture != nil && window.isVisible) {
                view.refresh()
                if !window.isVisible {
                    window.orderFrontRegardless()
                }
            } else if window.isVisible {
                window.orderOut(nil)
            }
        }
        let active = captureWindows[capture.toolbarScreen]
        if capture.gesture == nil && !active.isKeyWindow { active.makeKey() }
    }

    private func dismissOverlay(restore: Bool = true) {
        recordOptions.close()
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor); self.pointerMonitor = nil }
        if let localPointerMonitor { NSEvent.removeMonitor(localPointerMonitor); self.localPointerMonitor = nil }
        pointerTimer?.invalidate()
        pointerTimer = nil
        captureWindows.forEach { $0.orderOut(nil) }
        captureWindows.removeAll()
        session = nil
        NSCursor.arrow.set()
        if restore {
            restoreSettings()
            if !wasSettingsVisible, NSApp.isActive, let previous, previous != NSRunningApplication.current {
                previous.activate(options: [])
            }
        }
    }

    private func restoreSettings() {
        if wasSettingsVisible { settings?.window.orderFront(nil) }
    }

    private func commit(_ capture: CaptureSession, save: Bool, displays: [DisplayInfo], transform: DesktopTransform,
                        content: SCShareableContent) {
        guard !busy, let rect = capture.outputRect, !rect.isEmpty else { return }
        if !capture.editing && save && (capture.mode == .ocr || capture.mode == .scroll || capture.mode == .record) { return }
        if !capture.editing && capture.mode == .record {
            if #available(macOS 15, *),
               let view = captureWindows[capture.toolbarScreen].contentView as? OverlayView {
                configureRecording(view.shelf.confirmButton, capture: capture, displays: displays, transform: transform)
            } else {
                capture.hintOverride = "选区录屏需要 macOS 15"
                capture.onChange()
            }
            return
        }
        if !capture.editing && capture.mode == .scroll {
            startScroll(rect, capture: capture, displays: displays, transform: transform, content: content)
            return
        }
        if capture.asset == nil && capture.mode == .display {
            capture.accept(capture.screens[capture.toolbarScreen])
            return
        }
        if capture.asset == nil && capture.mode == .window, let target = capture.windowTarget {
            busy = true
            Task {
                defer { busy = false }
                do {
                    let image = try await DesktopCapture.window(target.id, in: content)
                    guard session === capture else { return }
                    capture.accept(ScreenFrame(rect: target.rect, image: image))
                } catch {
                    capture.hintOverride = error.localizedDescription
                    capture.onChange()
                }
            }
            return
        }
        let mode = capture.mode
        guard let output = render(capture) else { return }
        if save { captureWindows.forEach { $0.orderOut(nil) } }
        else { dismissOverlay(restore: mode != .ocr) }
        busy = true
        Task {
            defer { busy = false }
            do {
                if mode == .ocr {
                    let text = try await TextRecognition.read(output)
                    let result = OCRWindow(text: text)
                    restoreSettings()
                    ocr = result
                    NSApp.activate(ignoringOtherApps: true)
                    result.window.makeKeyAndOrderFront(nil)
                } else {
                    let written = try publish(output, save: save)
                    if save {
                        if written { dismissOverlay() }
                        else { refreshOverlays(capture) }
                    }
                }
            } catch {
                alert(title: mode == .ocr ? "文字识别" : "截图未完成", description: error.localizedDescription)
                if save { refreshOverlays(capture) }
                else { restoreSettings() }
            }
        }
    }

    private func render(_ capture: CaptureSession) -> CGImage? {
        guard let rect = capture.outputRect else { return nil }
        return CaptureRenderer.render(selection: rect, screens: capture.sources, marks: capture.marks)
    }

    private func startScroll(_ rect: CGRect, capture: CaptureSession, displays: [DisplayInfo],
                             transform: DesktopTransform, content: SCShareableContent) {
        guard rect.width >= 80, rect.height >= 80, let display = displays.first(where: { $0.rect.contains(rect) })
        else {
            session?.hintOverride = CaptureError.invalidScrollRegion.errorDescription
            session?.onChange()
            return
        }
        let size = CGSize(width: 472, height: 48)
        let placement = toolbarFrame(selection: rect, visible: display.visible, size: size)
        let regionInDisplay = CGRect(x: rect.minX - display.rect.minX, y: rect.minY - display.rect.minY,
                                     width: rect.width, height: rect.height)
        let controls = ScrollingCapture(frame: CGRect(origin: .zero, size: size),
                                        placement: transform.rect(placement), region: rect,
                                        visible: transform.rect(display.visible),
                                        displayFrame: display.appKitFrame,
                                        regionInDisplay: regionInDisplay) { [weak self] completion in
            guard let self else { return }
            self.scrolling = nil
            self.restoreSettings()
            switch completion {
            case let .edit(image):
                capture.onScrollRecovery?(image)
            case let .ready(image, save):
                do {
                    if try !self.publish(image, save: save) { capture.onScrollRecovery?(image) }
                } catch {
                    self.alert(title: "截图未完成", description: error.localizedDescription)
                    capture.onScrollRecovery?(image)
                }
            case let .failed(error):
                self.alert(title: "滚动截图未完成", description: error.localizedDescription)
            case .cancelled: break
            }
        }
        capture.onScrollRecovery = { [weak self, weak capture] image in
            guard let self, let capture else { return }
            let limit = display.visible.insetBy(dx: 30, dy: 68)
            let factor = min(1, limit.width / CGFloat(image.width), limit.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * factor, height: CGFloat(image.height) * factor)
            let origin = clamp(rect.origin, to: CGRect(x: limit.minX, y: limit.minY,
                width: max(0, limit.width - size.width), height: max(0, limit.height - size.height)))
            capture.accept(ScreenFrame(rect: CGRect(origin: origin, size: size), image: image))
            self.showOverlay(capture, displays: displays, transform: transform, content: content)
        }
        dismissOverlay(restore: false)
        if NSApp.isActive, let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
        scrolling = controls
        controls.start {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return try DesktopCapture.regionSource(rect, display: display, content: content)
        }
    }

    private func pin(_ image: CGImage) {
        let window = PinWindow(image: image, onCopy: { [weak self] img in
            _ = try? self?.publish(img, save: false)
        }, onSave: { [weak self] img in
            _ = try? self?.publish(img, save: true)
        })
        window.onDismiss = { [weak self, weak window] in
            self?.pinned.removeAll { $0 === window }
        }
        window.show()
        pinned.append(window)
    }

    private func showGuide() {
        let controller = Welcome(shortcut: preferences.shortcut(.capture).display) { [weak self] tryCapture in
            UserDefaults.standard.set(true, forKey: "welcome-v2-complete")
            self?.guide?.window.close()
            if tryCapture { self?.start(.capture) }
        }
        guide = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
    }

    @available(macOS 15, *)
    private func configureRecording(_ anchor: NSView, capture: CaptureSession, displays: [DisplayInfo],
                                    transform: DesktopTransform) {
        if recordOptions.isShown { recordOptions.close(); return }
        recordOptions.behavior = .transient
        recordOptions.contentViewController = RecordSetup { [weak self, weak capture] options in
            guard let self, let capture, !self.busy else { return }
            self.recordOptions.close()
            guard let rect = capture.outputRect, rect.width >= 80, rect.height >= 80,
                  let display = displays.first(where: { $0.rect.contains(rect) }) else {
                capture.hintOverride = "请在同一显示器选择至少 80 × 80 点区域"
                capture.onChange()
                return
            }
            self.startRecording(options, rect: rect, display: display, transform: transform)
        }
        recordOptions.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @available(macOS 15, *)
    private func startRecording(_ options: MovieOptions, rect: CGRect, display: DisplayInfo,
                                transform: DesktopTransform) {
        busy = true
        Task {
            defer { busy = false }
            var camera: CameraTile?
            var controls: NSPanel?
            var frameOverlay: RecordFrameOverlay?
            var cancelMonitor: Any?
            var localCancelMonitor: Any?
            defer {
                if let cancelMonitor { NSEvent.removeMonitor(cancelMonitor) }
                if let localCancelMonitor { NSEvent.removeMonitor(localCancelMonitor) }
            }
            do {
                if options.microphone, !(await AVCaptureDevice.requestAccess(for: .audio)) {
                    throw NSError(domain: "Glint", code: 1, userInfo: [NSLocalizedDescriptionKey: "麦克风权限未授权。"])
                }
                if options.camera, !(await AVCaptureDevice.requestAccess(for: .video)) {
                    throw NSError(domain: "Glint", code: 2, userInfo: [NSLocalizedDescriptionKey: "摄像头权限未授权。"])
                }
                guard session != nil else { return }
                dismissOverlay(restore: false)

                // 1. Show click-through recording border + 3-2-1 countdown (Esc cancels cleanly)
                let border = RecordFrameOverlay(frame: transform.rect(rect))
                border.show()
                frameOverlay = border
                var cancelled = false
                cancelMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
                    if event.keyCode == 53 { cancelled = true }
                }
                localCancelMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    if event.keyCode == 53 { cancelled = true; return nil }
                    return event
                }
                if NSApp.isActive, let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
                for count in [3, 2, 1] {
                    border.view.countdown = count
                    for _ in 0..<13 {
                        if cancelled { break }
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    if cancelled { break }
                }
                border.view.countdown = nil
                if cancelled {
                    border.close()
                    restoreSettings()
                    return
                }

                if options.camera {
                    let width = min(156, rect.width / 3), height = min(110, rect.height / 3)
                    let frame = CGRect(x: rect.maxX - width - 9, y: rect.maxY - height - 9, width: width, height: height)
                    camera = try CameraTile(frame: transform.rect(frame))
                }
                let placement = toolbarFrame(selection: rect, visible: display.visible, size: CGSize(width: 306, height: 42))
                let panel = RegionRecorder.panel(at: transform.rect(placement))
                panel.orderFrontRegardless()
                controls = panel
                let pid = ProcessInfo.processInfo.processIdentifier
                var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                for _ in 0..<5 where !content.applications.contains(where: { $0.processID == pid }) ||
                    (options.camera && !content.windows.contains(where: { Int($0.windowID) == camera?.window.windowNumber })) {
                    try await Task.sleep(for: .milliseconds(70))
                    content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                }
                let (_, config) = try DesktopCapture.regionSource(rect, display: display, content: content)
                guard let target = content.displays.first(where: { $0.displayID == display.id }) else {
                    throw CaptureError.noDisplay
                }
                let own = content.applications.filter { $0.processID == pid }
                guard !own.isEmpty else { throw CaptureError.output }
                let cameraWindows = content.windows.filter { camera?.window.windowNumber == Int($0.windowID) }
                if options.camera && cameraWindows.isEmpty { throw CaptureError.output }
                let filter = SCContentFilter(display: target, excludingApplications: own, exceptingWindows: cameraWindows)
                config.width = max(2, config.width & ~1)
                config.height = max(2, config.height & ~1)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                config.showsCursor = options.cursor
                config.capturesAudio = options.sound
                config.excludesCurrentProcessAudio = true
                config.captureMicrophone = options.microphone
                let recorder = try RegionRecorder(filter: filter, config: config, controls: panel, frameOverlay: border) {
                    [weak self, camera] files, folder, error, discarded in
                    camera?.close()
                    guard let self else { return }
                    self.recording = nil
                    self.restoreSettings()
                    if discarded {
                        self.showToast("已放弃录制")
                        return
                    }
                    Task {
                        do {
                            let asset = try await MovieExport.joined(files)
                            let duration = try await asset.load(.duration).seconds
                            let review = MovieReview(asset: asset, duration: duration, format: options.format, folder: folder,
                                                     preferences: self.preferences, interrupted: error != nil)
                            self.movies.removeAll { !$0.window.isVisible }
                            self.movies.append(review)
                            NSApp.activate(ignoringOtherApps: true)
                            review.window.makeKeyAndOrderFront(nil)
                        } catch {
                            if files.isEmpty { try? FileManager.default.removeItem(at: folder) }
                            let message = files.isEmpty ? error.localizedDescription :
                                "可用录制片段已保留在 \(folder.path)"
                            self.alert(title: "录制预览无法打开", description: message)
                        }
                    }
                }
                recording = recorder
                recorder.start()
            } catch {
                controls?.orderOut(nil)
                frameOverlay?.close()
                camera?.close()
                alert(title: "无法开始录制", description: error.localizedDescription)
                if let session { refreshOverlays(session) }
                else { restoreSettings() }
            }
        }
    }

    @discardableResult
    private func publish(_ image: CGImage, save: Bool) throws -> Bool {
        guard let data = CaptureRenderer.png(image) else { throw CaptureError.output }
        if save {
            let stem = PNGFiles.stem(rule: preferences.rule)
            if let directory = preferences.directory {
                _ = try PNGFiles.save(data, in: directory, stem: stem)
            } else {
                NSApp.activate(ignoringOtherApps: true)
                let dialog = NSSavePanel()
                dialog.allowedContentTypes = [.png]
                dialog.nameFieldStringValue = stem + ".png"
                dialog.canCreateDirectories = true
                if dialog.runModal() == .OK, let url = dialog.url {
                    _ = try PNGFiles.save(data, in: url.deletingLastPathComponent(), stem: url.deletingPathExtension().lastPathComponent)
                } else { return false }
            }
        } else {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setData(data, forType: .png) else { throw CaptureError.output }
        }
        showToast(save ? "已保存 PNG" : "已复制到剪贴板")
        return true
    }

    private func showToast(_ message: String) {
        toast?.dismiss()
        let hud = ToastHUD(message: message)
        hud.show()
        toast = hud
    }

    private func showPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let prompt = NSAlert()
        prompt.messageText = "允许 Glint 截图"
        prompt.informativeText = "在系统设置的「隐私与安全性 → 屏幕与系统音频录制」中允许 Glint。授权后如有提示，请重新打开应用。"
        prompt.addButton(withTitle: "打开系统设置")
        prompt.addButton(withTitle: "稍后")
        if prompt.runModal() == .alertFirstButtonReturn { openScreenPermissionSettings() }
    }

    private func alert(title: String, description: String) {
        NSApp.activate(ignoringOtherApps: true)
        let prompt = NSAlert()
        prompt.messageText = title
        prompt.informativeText = description
        prompt.addButton(withTitle: "好")
        prompt.runModal()
    }
}
