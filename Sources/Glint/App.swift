import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
final class GlintApp: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private let registry = ShortcutRegistry()
    private let menu = MenuContent()
    private let popover = NSPopover()
    private var status: NSStatusItem?
    private var settings: SettingsController?
    private var conflicts: Set<ShortcutAction> = []
    private var captureWindows: [CaptureWindow] = []
    private var session: CaptureSession?
    private var scrolling: ScrollingCapture?
    private var ocr: OCRWindow?
    private var busy = false
    private var previous: NSRunningApplication?
    private var wasSettingsVisible = false
    private var displayRevision = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        status?.button?.target = self
        status?.button?.action = #selector(toggleMenu)
        status?.button?.setAccessibilityLabel("Glint")
        popover.behavior = .transient
        popover.contentViewController = menu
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
        if !conflicts.isEmpty { showSettings() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        displayRevision += 1
        if session != nil { dismissOverlay() }
        scrolling?.cancelCapture()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func toggleMenu() {
        guard let button = status?.button else { return }
        if popover.isShown { popover.close() }
        else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }

    @objc private func showSettings() {
        popover.close()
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
        menu.apply(shortcut: preferences.shortcut(.capture).display, conflicted: conflicts.contains(.capture))
        status?.button?.toolTip = conflicts.isEmpty ? "Glint  \(preferences.shortcut(.capture).display)" : "Glint · 快捷键冲突"
    }

    private func start(_ action: ShortcutAction) {
        popover.close()
        if let scrolling { scrolling.cancelCapture(); return }
        if session != nil { dismissOverlay(); return }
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
        let revision = displayRevision
        Task {
            defer { busy = false }
            do {
                let (transform, displays) = DesktopCapture.layout()
                guard !displays.isEmpty else { throw CaptureError.noDisplay }
                let pointer = transform.point(NSEvent.mouseLocation)
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                if action == .display {
                    let display = displays.first { $0.rect.contains(pointer) } ?? displays[0]
                    let screen = try await DesktopCapture.snapshots(content: content, displays: [display])
                    guard displayRevision == revision, let image = screen.first?.image else { restoreSettings(); return }
                    restoreSettings()
                    try publish(image, save: false)
                } else {
                    let frames = try await DesktopCapture.snapshots(content: content, displays: displays)
                    guard displayRevision == revision else { restoreSettings(); return }
                    let capture = CaptureSession(screens: frames, windows: DesktopCapture.windowTargets(in: content),
                                                 pointer: pointer)
                    showOverlay(capture, displays: displays, transform: transform, content: content)
                }
            } catch {
                restoreSettings()
                alert(title: "无法截图", description: error.localizedDescription)
            }
        }
    }

    private func showOverlay(_ capture: CaptureSession, displays: [DisplayInfo], transform: DesktopTransform,
                             content: SCShareableContent) {
        session = capture
        capture.onCancel = { [weak self] in self?.dismissOverlay() }
        capture.onChange = { [weak self] in
            self?.captureWindows.forEach { ($0.contentView as? OverlayView)?.refresh() }
        }
        capture.onCommit = { [weak self, weak capture] save in
            guard let self, let capture else { return }
            self.commit(capture, save: save, displays: displays, transform: transform, content: content)
        }
        for (index, display) in displays.enumerated() {
            let window = CaptureWindow(contentRect: display.appKitFrame, styleMask: [.borderless],
                                       backing: .buffered, defer: false)
            window.session = capture
            window.isReleasedWhenClosed = false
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
            window.orderFrontRegardless()
            captureWindows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
        captureWindows[capture.toolbarScreen].makeKeyAndOrderFront(nil)
        NSCursor.crosshair.set()
    }

    private func dismissOverlay(restore: Bool = true) {
        captureWindows.forEach { $0.orderOut(nil) }
        captureWindows.removeAll()
        session = nil
        NSCursor.arrow.set()
        if restore {
            restoreSettings()
            if !wasSettingsVisible, let previous, previous != NSRunningApplication.current {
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
        if save && (capture.mode == .ocr || capture.mode == .scroll) { return }
        if capture.mode == .scroll {
            startScroll(rect, displays: displays, transform: transform)
            return
        }
        let mode = capture.mode
        let id = capture.windowTarget?.id
        dismissOverlay(restore: mode != .ocr && !save)
        busy = true
        Task {
            defer { busy = false }
            do {
                let output: CGImage
                if mode == .window, let id {
                    output = try await DesktopCapture.window(id, in: content)
                } else {
                    guard let image = CaptureRenderer.render(selection: rect, screens: capture.screens)
                    else { throw CaptureError.output }
                    output = image
                }
                if mode == .ocr {
                    let text = try await TextRecognition.read(output)
                    let result = OCRWindow(text: text)
                    restoreSettings()
                    ocr = result
                    NSApp.activate(ignoringOtherApps: true)
                    result.window.makeKeyAndOrderFront(nil)
                } else {
                    restoreSettings()
                    try publish(output, save: save)
                }
            } catch {
                restoreSettings()
                alert(title: mode == .ocr ? "文字识别" : "截图未完成", description: error.localizedDescription)
            }
        }
    }

    private func startScroll(_ rect: CGRect, displays: [DisplayInfo], transform: DesktopTransform) {
        guard rect.width >= 80, rect.height >= 80, let display = displays.first(where: { $0.rect.contains(rect) })
        else {
            session?.hintOverride = CaptureError.invalidScrollRegion.errorDescription
            session?.onChange()
            return
        }
        let size = CGSize(width: 379, height: 46)
        let placement = toolbarFrame(selection: rect, visible: display.visible, size: size)
        let controls = ScrollingCapture(frame: CGRect(origin: .zero, size: size),
                                        placement: transform.rect(placement)) { [weak self] completion in
            guard let self else { return }
            self.scrolling = nil
            self.restoreSettings()
            switch completion {
            case let .ready(image, save):
                do { try self.publish(image, save: save) }
                catch { self.alert(title: "截图未完成", description: error.localizedDescription) }
            case let .failed(error):
                self.alert(title: "滚动截图未完成", description: error.localizedDescription)
            case .cancelled: break
            }
        }
        dismissOverlay(restore: false)
        if let previous, previous != NSRunningApplication.current { previous.activate(options: []) }
        scrolling = controls
        controls.start {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return try DesktopCapture.regionSource(rect, display: display, content: content)
        }
    }

    private func publish(_ image: CGImage, save: Bool) throws {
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
                }
            }
        } else {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setData(data, forType: .png) else { throw CaptureError.output }
        }
    }

    private func showPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let prompt = NSAlert()
        prompt.messageText = "允许 Glint 截图"
        prompt.informativeText = "在系统设置的「隐私与安全性 → 屏幕与系统音频录制」中允许 Glint。授权后如有提示，请重新打开应用。"
        prompt.addButton(withTitle: "打开系统设置")
        prompt.addButton(withTitle: "稍后")
        if prompt.runModal() == .alertFirstButtonReturn {
            if !CGRequestScreenCaptureAccess(),
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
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
