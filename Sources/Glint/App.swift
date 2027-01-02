import AppKit
import AVFoundation
import Carbon
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
final class GlintApp: NSObject, NSApplicationDelegate {
    private let preferences = Preferences(), registry = ShortcutRegistry(), menu = CaptureMenu()
    private var status: NSStatusItem?, settings: SettingsController?, conflicts: Set<ShortcutAction> = []
    private var captureWindows: [CaptureWindow] = [], pointerMonitor: Any?, localPointerMonitor: Any?, pointerTimer: Timer?
    private var lastTrackedPoint: CGPoint = .zero, session: CaptureSession?, scrolling: ScrollingCapture?, ocr: OCRWindow?
    private var pinned: [PinWindow] = [], toast: ToastHUD?, guide: Welcome?, movies: [MovieReview] = [], recording: AnyObject?
    private var busy = false, previous: NSRunningApplication?, wasSettingsVisible = false, displayRevision = 0, captureRequest: UUID?

    func applicationDidFinishLaunching(_ n: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.isFinishedLaunching }) {
            NSApp.terminate(nil); return
        }
        let appMenu = NSMenu(), root = NSMenuItem(), cmds = NSMenu()
        let setItem = NSMenuItem(title: "设置", action: #selector(showSettings), keyEquivalent: ","); setItem.target = self
        cmds.addItem(setItem); cmds.addItem(.separator())
        cmds.addItem(withTitle: "退出 Glint", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        root.submenu = cmds; appMenu.addItem(root); NSApp.mainMenu = appMenu

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = glintGlyph(size: 18, color: .black); icon.isTemplate = true
        status?.button?.image = icon; status?.button?.setAccessibilityLabel("Glint"); status?.menu = menu.menu
        menu.onCapture = { [weak self] in self?.start(.capture) }
        menu.onSettings = { [weak self] in self?.showSettings() }
        menu.onQuit = { NSApp.terminate(nil) }

        for a in ShortcutAction.allCases {
            if let key = preferences.activeShortcut(a), !registry.register(key, for: a) { conflicts.insert(a) }
        }
        registry.onAction = { [weak self] a in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.settings?.recording != nil, let key = self.preferences.activeShortcut(a) { self.settings?.receive(key) }
                else if self.guide?.recording == true, let key = self.preferences.activeShortcut(a) { self.guide?.receive(key) }
                else { self.start(a) }
            }
        }
        refreshMenu(); DesktopCapture.prewarm()
        NotificationCenter.default.addObserver(self, selector: #selector(languageChanged), name: .glintLanguageChanged, object: nil)
        let loginLaunch = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
        if !loginLaunch {
            if !conflicts.isEmpty { showSettings() }
            if !UserDefaults.standard.bool(forKey: "welcome-v2-complete") { showGuide() }
        }
    }

    func applicationDidChangeScreenParameters(_ n: Notification) {
        displayRevision += 1; DesktopCapture.invalidateCache()
        if session != nil { dismissOverlay() }
        scrolling?.cancelCapture()
        if #available(macOS 15, *) { (recording as? RegionRecorder)?.finish() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    @objc private func showSettings() {
        conflicts = Set(conflicts.filter {
            guard let key = preferences.activeShortcut($0) else { return false }
            return !registry.register(key, for: $0)
        }); refreshMenu()
        if settings == nil {
            let c = SettingsController(preferences: preferences)
            c.register = { [weak self] k, a in
                guard let self, self.registry.register(k, for: a) else { return false }
                self.preferences.setShortcut(k, for: a); self.conflicts.remove(a); self.refreshMenu(); return true
            }
            c.onClearShortcut = { [weak self] a in
                guard let self else { return }
                self.registry.unregister(a); self.conflicts.remove(a); self.refreshMenu()
            }
            c.onShowGuide = { [weak self] in self?.showGuide() }
            settings = c
        }
        settings?.failed = conflicts; settings?.show()
    }

    @objc private func languageChanged() { refreshMenu() }

    private func refreshMenu() {
        let capKey = preferences.activeShortcut(.capture)
        menu.apply(capKey, conflicted: conflicts.contains(.capture))
        status?.button?.toolTip = conflicts.isEmpty ? (capKey.map { "Glint  \($0.display)" } ?? "Glint") : t("Glint · 快捷键冲突", "Glint · Shortcut conflict")
    }

    private func start(_ action: ShortcutAction) {
        if recording != nil { return }
        if let scrolling { scrolling.cancelCapture(); return }
        if session != nil { dismissOverlay(); return }
        if captureRequest != nil { captureRequest = nil; restoreSettings(); return }
        guard !busy else { return }
        guard CGPreflightScreenCaptureAccess() else { busy = true; showPermission(); busy = false; return }
        previous = NSWorkspace.shared.frontmostApplication
        let settingsWindow = settings?.window
        wasSettingsVisible = settingsWindow?.isVisible == true
        let settingsID = wasSettingsVisible ? settingsWindow.flatMap { CGWindowID(exactly: $0.windowNumber) } : nil
        ocr?.window.close(); ocr = nil; busy = true
        let req = UUID(); captureRequest = req; let rev = displayRevision
        Task {
            defer { if captureRequest == req { captureRequest = nil }; busy = false }
            do {
                let (transform, displays) = DesktopCapture.layout(); guard !displays.isEmpty else { throw CaptureError.noDisplay }
                let pointer = transform.point(NSEvent.mouseLocation), content = try await DesktopCapture.fastContent(including: settingsID)
                if action == .display {
                    let disp = displays.first { $0.rect.contains(pointer) } ?? displays[0]
                    let shot = try await DesktopCapture.snapshots(content: content, displays: [disp], including: settingsID)
                    guard captureRequest == req, displayRevision == rev, let img = shot.first?.image else { restoreSettings(); return }
                    restoreSettings(); try await publishAsync(img, save: false)
                } else {
                    let frames = try await DesktopCapture.snapshots(content: content, displays: displays, including: settingsID)
                    guard captureRequest == req, displayRevision == rev else { restoreSettings(); return }
                    let cap = CaptureSession(screens: frames, windows: DesktopCapture.windowTargets(including: settingsID), pointer: pointer, markupPreferences: preferences)
                    showOverlay(cap, displays: displays, transform: transform, content: content)
                }
            } catch {
                restoreSettings()
                if captureRequest == req { alert(title: "无法截图", description: error.localizedDescription) }
            }
        }
    }

    private func showOverlay(_ capture: CaptureSession, displays: [DisplayInfo], transform: DesktopTransform, content: SCShareableContent) {
        session = capture
        capture.onCancel = { [weak self] in self?.dismissOverlay() }
        capture.onChange = { [weak self, weak capture] in if let capture { self?.refreshOverlays(capture) } }
        capture.onText = { [weak self, weak capture] p, i in
            guard let self, let capture else { return }
            (self.captureWindows[capture.toolbarScreen].contentView as? OverlayView)?.enterText(at: p, editing: i)
        }
        capture.onAcquire = { [weak self, weak capture] in if let self, let capture { self.commit(capture, save: false, displays: displays, transform: transform, content: content) } }
        capture.onPin = { [weak self, weak capture] in
            guard let self, let capture else { return }
            self.commitActiveText(in: capture)
            guard let img = self.render(capture) else { return }
            self.dismissOverlay(); self.pin(img)
        }
        capture.onRecognize = { [weak self, weak capture] in
            guard let self, let capture, !self.busy else { return }
            self.commitActiveText(in: capture)
            guard let img = self.render(capture) else { return }
            self.busy = true
            if self.captureWindows.indices.contains(capture.toolbarScreen) {
                (self.captureWindows[capture.toolbarScreen].contentView as? OverlayView)?.hideTooltip()
            }
            capture.hintOverride = t("正在识别文字…", "Recognizing text…")
            capture.onChange()
            Task {
                defer { self.busy = false }
                do {
                    let text = try await TextRecognition.read(img)
                    guard self.session === capture else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    self.dismissOverlay()
                    self.showToast(t("已复制识别文字", "Text copied"))
                } catch {
                    guard self.session === capture else { return }
                    capture.hintOverride = error.localizedDescription
                    capture.onChange()
                }
            }
        }
        capture.onScroll = { [weak self, weak capture] in
            if let self, let capture, let r = capture.validSelection { self.startScroll(r, capture: capture, displays: displays, transform: transform, content: content) }
        }
        if #available(macOS 15, *) {
            capture.onRecord = { [weak self, weak capture] anchor in
                if let self, let capture { self.configureRecording(anchor, capture: capture, displays: displays, transform: transform) }
            }
        }
        capture.onCommit = { [weak self, weak capture] save in
            if let self, let capture { self.commit(capture, save: save, displays: displays, transform: transform, content: content) }
        }
        for (i, d) in displays.enumerated() {
            let w = CaptureWindow(contentRect: d.appKitFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.session = capture; w.isReleasedWhenClosed = false; w.hidesOnDeactivate = false; w.animationBehavior = .none
            w.setFrame(d.appKitFrame, display: false); w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.acceptsMouseMovedEvents = true; w.isOpaque = true; w.backgroundColor = .black; w.hasShadow = false
            let v = OverlayView(session: capture, screenIndex: i, safeRect: d.visible); w.contentView = v; w.initialFirstResponder = v
            v.startDisplayLink()
            captureWindows.append(w)
        }
        refreshOverlays(capture)
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak capture] e in
            guard let capture else { return }; let p = transform.point(NSEvent.mouseLocation)
            if capture.gesture != nil, e.type == .leftMouseDragged { capture.drag(to: p, shift: e.modifierFlags.contains(.shift)) }
            else { capture.transferPointer(p) }
        }
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self, weak capture] e in
            guard let self, let capture else { return e }
            let p = transform.point(NSEvent.mouseLocation)
            if self.captureWindows.indices.contains(capture.toolbarScreen),
               let ov = self.captureWindows[capture.toolbarScreen].contentView as? OverlayView,
               ov.isOverToolbar(desktopPoint: p) { return e }
            capture.transferPointer(p); return e
        }
        lastTrackedPoint = transform.point(NSEvent.mouseLocation)
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.032, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let active = self.session, active.gesture == nil else { return }
                let p = transform.point(NSEvent.mouseLocation); guard p != self.lastTrackedPoint else { return }
                self.lastTrackedPoint = p
                if self.captureWindows.indices.contains(active.toolbarScreen),
                   let ov = self.captureWindows[active.toolbarScreen].contentView as? OverlayView,
                   ov.isOverToolbar(desktopPoint: p) { return }
                active.transferPointer(p)
            }
        }
        if captureWindows.indices.contains(capture.toolbarScreen),
           let v = captureWindows[capture.toolbarScreen].contentView as? OverlayView {
            v.syncInitialCursor()
        } else {
            NSCursor.crosshair.set()
        }
    }

    private func refreshOverlays(_ capture: CaptureSession) {
        guard session === capture, captureWindows.indices.contains(capture.toolbarScreen) else { return }
        for (i, w) in captureWindows.enumerated() {
            guard let v = w.contentView as? OverlayView else { continue }
            let hit = capture.outputRect.map { capture.editing && $0.intersects(capture.screens[i].rect) } ?? false
            if i == capture.toolbarScreen || hit || (capture.gesture != nil && w.isVisible) {
                v.refresh(); if !w.isVisible { w.orderFrontRegardless() }
            } else if w.isVisible { w.orderOut(nil) }
        }
        let active = captureWindows[capture.toolbarScreen]
        if capture.gesture == nil && !active.isKeyWindow { active.makeKey() }
    }

    private func dismissOverlay(restore: Bool = true) {
        if let mode = session?.mode { preferences.recordCaptureMode(mode) }
        captureWindows.compactMap { $0.contentView as? OverlayView }.forEach { $0.stopDisplayLink(); $0.hideRecordBar() }
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor); self.pointerMonitor = nil }
        if let localPointerMonitor { NSEvent.removeMonitor(localPointerMonitor); self.localPointerMonitor = nil }
        pointerTimer?.invalidate(); pointerTimer = nil
        captureWindows.forEach { $0.orderOut(nil) }; captureWindows.removeAll(); session = nil; NSCursor.arrow.set()
        if restore {
            restoreSettings()
            if !wasSettingsVisible, NSApp.isActive, let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
        }
    }
    private func restoreSettings() { if wasSettingsVisible, settings?.window.isVisible == true { settings?.window.orderFront(nil) } }

    private func commitActiveText(in capture: CaptureSession) {
        if captureWindows.indices.contains(capture.toolbarScreen) {
            (captureWindows[capture.toolbarScreen].contentView as? OverlayView)?.finishText(commit: true)
        }
    }

    private func commit(_ capture: CaptureSession, save: Bool, displays: [DisplayInfo], transform: DesktopTransform, content: SCShareableContent) {
        guard !busy else { return }
        commitActiveText(in: capture)
        guard let rect = capture.outputRect, !rect.isEmpty else { return }
        if !capture.editing && save && (capture.mode == .ocr || capture.mode == .scroll || capture.mode == .record) { return }
        if !capture.editing && capture.mode == .record {
            if #available(macOS 15, *), let v = captureWindows[capture.toolbarScreen].contentView as? OverlayView {
                configureRecording(v.shelf.confirmButton, capture: capture, displays: displays, transform: transform)
            } else { capture.hintOverride = "选区录屏需要 macOS 15"; capture.onChange() }
            return
        }
        if !capture.editing && capture.mode == .scroll { startScroll(rect, capture: capture, displays: displays, transform: transform, content: content); return }
        if capture.asset == nil && capture.mode == .display { capture.accept(capture.screens[capture.toolbarScreen]); return }
        if capture.asset == nil && capture.mode == .window, let target = capture.windowTarget {
            busy = true
            Task {
                defer { busy = false }
                do {
                    let img = try await DesktopCapture.window(target.id, in: content)
                    if session === capture { capture.accept(ScreenFrame(rect: target.rect, image: img)) }
                } catch { capture.hintOverride = error.localizedDescription; capture.onChange() }
            }
            return
        }
        let mode = capture.mode
        guard let output = render(capture) else { return }
        // Instant dismissal before off-main-thread PNG encoding / OCR!
        if save { captureWindows.forEach { $0.orderOut(nil) } } else { dismissOverlay(restore: mode != .ocr) }
        busy = true
        Task {
            defer { busy = false }
            do {
                if mode == .ocr {
                    let doc = try await TextRecognition.analyze(output)
                    let res = OCRWindow(image: output, document: doc)
                    res.onCopied = { [weak self] in self?.showToast(t("已复制识别文字", "Text copied")) }
                    restoreSettings(); ocr = res; NSApp.activate(ignoringOtherApps: true); res.window.makeKeyAndOrderFront(nil)
                } else {
                    let written = try await publishAsync(output, save: save)
                    if save { if written { dismissOverlay() } else { refreshOverlays(capture) } }
                }
            } catch {
                alert(title: mode == .ocr ? "文字识别" : "截图未完成", description: error.localizedDescription)
                if save { refreshOverlays(capture) } else { restoreSettings() }
            }
        }
    }

    private func render(_ c: CaptureSession) -> CGImage? { c.outputRect.flatMap { CaptureRenderer.render(selection: $0, screens: c.sources, marks: c.marks) } }

    private func startScroll(_ rect: CGRect, capture: CaptureSession, displays: [DisplayInfo], transform: DesktopTransform, content: SCShareableContent) {
        guard rect.width >= 80, rect.height >= 80, let display = displays.first(where: { $0.rect.contains(rect) }) else {
            session?.hintOverride = CaptureError.invalidScrollRegion.errorDescription; session?.onChange(); return
        }
        let size = CGSize(width: 472, height: 48)
        let placement = toolbarFrame(selection: rect, visible: display.visible, size: size)
        let controls = ScrollingCapture(frame: CGRect(origin: .zero, size: size), placement: transform.rect(placement),
                                        region: rect, visible: transform.rect(display.visible), displayFrame: display.appKitFrame,
                                        regionInDisplay: rect.offsetBy(dx: -display.rect.minX, dy: -display.rect.minY)) { [weak self] comp in
            guard let self else { return }; self.scrolling = nil; self.restoreSettings()
            switch comp {
            case let .edit(img): capture.onScrollRecovery?(img)
            case let .ready(img, save):
                Task {
                    do { if try !(await self.publishAsync(img, save: save)) { capture.onScrollRecovery?(img) } }
                    catch { self.alert(title: "截图未完成", description: error.localizedDescription); capture.onScrollRecovery?(img) }
                }
            case let .failed(err): self.alert(title: "滚动截图未完成", description: err.localizedDescription)
            case .cancelled: break
            }
        }
        capture.onScrollRecovery = { [weak self, weak capture] img in
            guard let self, let capture else { return }
            let lim = display.visible.insetBy(dx: 30, dy: 68), f = min(1, lim.width / CGFloat(img.width), lim.height / CGFloat(img.height))
            let sz = CGSize(width: CGFloat(img.width) * f, height: CGFloat(img.height) * f)
            let orig = clamp(rect.origin, to: CGRect(x: lim.minX, y: lim.minY, width: max(0, lim.width - sz.width), height: max(0, lim.height - sz.height)))
            capture.accept(ScreenFrame(rect: CGRect(origin: orig, size: sz), image: img))
            self.showOverlay(capture, displays: displays, transform: transform, content: content)
        }
        dismissOverlay(restore: false)
        if NSApp.isActive, let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
        scrolling = controls
        controls.start {
            let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return try DesktopCapture.regionSource(rect, display: display, content: c)
        }
    }

    private func pin(_ img: CGImage) {
        let w = PinWindow(image: img,
                          onCopy: { [weak self] i in Task { _ = try? await self?.publishAsync(i, save: false) } },
                          onSave: { [weak self] i in Task { _ = try? await self?.publishAsync(i, save: true) } },
                          onOCR: { [weak self] i in
                              Task { @MainActor [weak self] in
                                  guard let self else { return }
                                  do {
                                      let text = try await TextRecognition.read(i)
                                      NSPasteboard.general.clearContents()
                                      NSPasteboard.general.setString(text, forType: .string)
                                      self.showToast(t("已复制识别文字", "Text copied"))
                                  } catch {
                                      self.showToast(error.localizedDescription, isError: true)
                                  }
                              }
                          })
        w.onDismiss = { [weak self, weak w] in self?.pinned.removeAll { $0 === w } }; w.show(); pinned.append(w)
    }

    private func showGuide() {
        if let existing = guide, existing.window.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existing.window.makeKeyAndOrderFront(nil)
            return
        }
        let c = Welcome(
            shortcut: preferences.activeShortcut(.capture)?.display,
            onRegisterShortcut: { [weak self] key in
                guard let self, self.registry.register(key, for: .capture) else { return false }
                self.preferences.setShortcut(key, for: .capture)
                self.conflicts.remove(.capture)
                self.refreshMenu()
                self.settings?.refreshShortcuts()
                return true
            },
            onClearShortcut: { [weak self] in
                guard let self else { return }
                self.registry.unregister(.capture)
                self.preferences.clearShortcut(for: .capture)
                self.conflicts.remove(.capture)
                self.refreshMenu()
                self.settings?.refreshShortcuts()
            }
        ) { [weak self] tryCap in
            UserDefaults.standard.set(true, forKey: "welcome-v2-complete"); self?.guide?.window.close(); self?.guide = nil; if tryCap { self?.start(.capture) }
        }
        guide = c; NSApp.activate(ignoringOtherApps: true); c.window.makeKeyAndOrderFront(nil)
    }

    @available(macOS 15, *)
    private func configureRecording(_ anchor: NSView, capture: CaptureSession, displays: [DisplayInfo], transform: DesktopTransform) {
        guard let ov = anchor.window?.contentView as? OverlayView else { return }
        ov.showRecordBar(anchoredTo: anchor) { [weak self, weak capture] opts in
            guard let self, let capture, !self.busy else { return }
            guard let rect = capture.outputRect, rect.width >= 80, rect.height >= 80,
                  let display = displays.first(where: { $0.rect.contains(rect) }) else {
                capture.hintOverride = "请在同一显示器选择至少 80 × 80 点区域"; capture.onChange(); return
            }
            self.startRecording(opts, rect: rect, display: display, transform: transform)
        }
    }

    @available(macOS 15, *)
    private func startRecording(_ options: MovieOptions, rect: CGRect, display: DisplayInfo, transform: DesktopTransform) {
        busy = true
        Task {
            defer { busy = false }
            var camera: CameraTile?, controls: NSPanel?, frameOverlay: RecordFrameOverlay?, cMon: Any?, lcMon: Any?
            defer { if let cMon { NSEvent.removeMonitor(cMon) }; if let lcMon { NSEvent.removeMonitor(lcMon) } }
            do {
                if options.microphone, !(await AVCaptureDevice.requestAccess(for: .audio)) { throw NSError(domain: "Glint", code: 1, userInfo: [NSLocalizedDescriptionKey: "麦克风权限未授权。"]) }
                if options.camera, !(await AVCaptureDevice.requestAccess(for: .video)) { throw NSError(domain: "Glint", code: 2, userInfo: [NSLocalizedDescriptionKey: "摄像头权限未授权。"]) }
                guard session != nil else { return }
                dismissOverlay(restore: false)
                let border = RecordFrameOverlay(displayFrame: display.appKitFrame,
                                                cutout: rect.offsetBy(dx: -display.rect.minX, dy: -display.rect.minY))
                border.show(); frameOverlay = border
                var cancelled = false
                cMon = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { cancelled = true } }
                lcMon = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { cancelled = true; return nil }; return $0 }
                if NSApp.isActive, let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
                for n in [3, 2, 1] {
                    border.view.countdown = n
                    for _ in 0..<13 { if cancelled { break }; try await Task.sleep(for: .milliseconds(50)) }
                    if cancelled { break }
                }
                border.view.countdown = nil
                if cancelled { border.close(); restoreSettings(); return }

                if options.camera {
                    let w = min(156, rect.width / 3), h = min(110, rect.height / 3)
                    camera = try CameraTile(frame: transform.rect(CGRect(x: rect.maxX - w - 9, y: rect.maxY - h - 9, width: w, height: h)))
                }
                let panel = RegionRecorder.panel(at: transform.rect(toolbarFrame(selection: rect, visible: display.visible, size: CGSize(width: 306, height: 42))))
                panel.orderFrontRegardless(); controls = panel
                let pid = ProcessInfo.processInfo.processIdentifier
                var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                for _ in 0..<5 where !content.applications.contains(where: { $0.processID == pid }) || (options.camera && !content.windows.contains(where: { Int($0.windowID) == camera?.window.windowNumber })) {
                    try await Task.sleep(for: .milliseconds(70)); content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                }
                let (_, cfg) = try DesktopCapture.regionSource(rect, display: display, content: content)
                guard let target = content.displays.first(where: { $0.displayID == display.id }) else { throw CaptureError.noDisplay }
                let own = content.applications.filter { $0.processID == pid }; guard !own.isEmpty else { throw CaptureError.output }
                let camWins = content.windows.filter { camera?.window.windowNumber == Int($0.windowID) }
                if options.camera && camWins.isEmpty { throw CaptureError.output }
                let filter = SCContentFilter(display: target, excludingApplications: own, exceptingWindows: camWins)
                cfg.width = max(2, cfg.width & ~1); cfg.height = max(2, cfg.height & ~1)
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 30); cfg.showsCursor = options.cursor
                cfg.capturesAudio = options.sound; cfg.excludesCurrentProcessAudio = true; cfg.captureMicrophone = options.microphone
                let rec = try RegionRecorder(filter: filter, config: cfg, controls: panel, frameOverlay: border) { [weak self, camera] files, folder, err, discarded in
                    camera?.close(); guard let self else { return }; self.recording = nil; self.restoreSettings()
                    if discarded { self.showToast(t("已放弃录制", "Recording discarded")); return }
                    Task {
                        do {
                            let asset = try await MovieExport.joined(files), dur = try await asset.load(.duration).seconds
                            let rev = MovieReview(asset: asset, duration: dur, format: options.format, folder: folder, preferences: self.preferences, interrupted: err != nil)
                            self.movies.removeAll { !$0.window.isVisible }; self.movies.append(rev)
                            NSApp.activate(ignoringOtherApps: true); rev.window.makeKeyAndOrderFront(nil)
                        } catch {
                            if files.isEmpty { try? FileManager.default.removeItem(at: folder) }
                            self.alert(title: "录制预览无法打开", description: files.isEmpty ? error.localizedDescription : "可用录制片段已保留在 \(folder.path)")
                        }
                    }
                }
                recording = rec; rec.start()
            } catch {
                controls?.orderOut(nil); frameOverlay?.close(); camera?.close()
                alert(title: "无法开始录制", description: error.localizedDescription)
                if let session { refreshOverlays(session) } else { restoreSettings() }
            }
        }
    }

    @discardableResult
    private func publishAsync(_ image: CGImage, save: Bool) async throws -> Bool {
        // Offload PNG compression off the main thread so overlay dismissal feels instantaneous!
        let data: Data = try await Task.detached(priority: .userInitiated) {
            guard let png = CaptureRenderer.png(image) else { throw CaptureError.output }
            return png
        }.value
        if save {
            let stem = PNGFiles.stem(rule: preferences.rule)
            if let dir = preferences.directory { _ = try PNGFiles.save(data, in: dir, stem: stem) }
            else {
                NSApp.activate(ignoringOtherApps: true)
                let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = stem + ".png"; p.canCreateDirectories = true
                if p.runModal() == .OK, let u = p.url { _ = try PNGFiles.save(data, in: u.deletingLastPathComponent(), stem: u.deletingPathExtension().lastPathComponent) }
                else { return false }
            }
            showToast(t("已保存 PNG", "Saved PNG"))
        } else {
            NSPasteboard.general.clearContents(); guard NSPasteboard.general.setData(data, forType: .png) else { throw CaptureError.output }
            if preferences.copyAndSave,
               let dir = preferences.directory ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
                _ = try PNGFiles.save(data, in: dir, stem: PNGFiles.stem(rule: preferences.rule))
                showToast(t("已复制并保存 PNG", "Copied & Saved PNG"))
            } else {
                showToast(t("已复制到剪贴板", "Copied to Clipboard"))
            }
        }
        return true
    }

    private func showToast(_ msg: String, isError: Bool = false) {
        toast?.dismiss()
        let h = ToastHUD(message: msg, isError: isError)
        h.show()
        toast = h
    }
    private func showPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = "允许 Glint 截图"
        a.informativeText = "在系统设置的「隐私与安全性 → 屏幕与系统音频录制」中允许 Glint。授权后如有提示，请重新打开应用。"
        a.addButton(withTitle: "打开系统设置"); a.addButton(withTitle: "稍后")
        if a.runModal() == .alertFirstButtonReturn { openScreenPermissionSettings() }
    }
    private func alert(title: String, description: String) {
        NSApp.activate(ignoringOtherApps: true); let a = NSAlert(); a.messageText = title; a.informativeText = description; a.addButton(withTitle: "好"); a.runModal()
    }
}
