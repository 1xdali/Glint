import AppKit
import Carbon

enum ShortcutAction: UInt32, CaseIterable {
    case display = 1, capture
    var title: String { self == .display ? t("全屏截图", "Fullscreen") : t("截图工具", "Capture") }
    var defaultKey: Shortcut {
        Shortcut(code: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | shiftKey | (self == .display ? optionKey : 0)), label: "A")
    }
}

struct Shortcut: Codable, Equatable {
    let code: UInt32, modifiers: UInt32, label: String

    init(code: UInt32, modifiers: UInt32, label: String) { self.code = code; self.modifiers = modifiers; self.label = label }
    init?(event: NSEvent) {
        let f = event.modifierFlags
        guard f.contains(.command) || f.contains(.control) || f.contains(.option) else { return nil }
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }; if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }; if f.contains(.shift) { m |= UInt32(shiftKey) }
        let sp: [UInt16: String] = [36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 76: "⌤", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        let raw = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        let lbl = sp[event.keyCode] ?? raw.uppercased()
        guard !lbl.isEmpty, lbl.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .privateUse }) else { return nil }
        self.init(code: UInt32(event.keyCode), modifiers: m, label: lbl)
    }

    var display: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + label
    }
    func matches(_ other: Shortcut) -> Bool { code == other.code && modifiers == other.modifiers }
}

final class ShortcutRegistry {
    private var handler: EventHandlerRef?
    private var registered: [ShortcutAction: (Shortcut, EventHotKeyRef)] = [:]
    var onAction: (ShortcutAction) -> Void = { _ in }

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ref in
            guard let ref else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x474C4E54, let action = ShortcutAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<ShortcutRegistry>.fromOpaque(ref).takeUnretainedValue().onAction(action)
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        for (_, v) in registered { UnregisterEventHotKey(v.1) }
        if let handler { RemoveEventHandler(handler) }
    }

    func unregister(_ action: ShortcutAction) {
        if let old = registered.removeValue(forKey: action) { UnregisterEventHotKey(old.1) }
    }

    func register(_ shortcut: Shortcut, for action: ShortcutAction) -> Bool {
        if registered[action]?.0.matches(shortcut) == true { return true }
        guard handler != nil, !registered.values.contains(where: { $0.0.matches(shortcut) }) else { return false }
        let old = registered.removeValue(forKey: action)
        if let old { UnregisterEventHotKey(old.1) }
        if let ref = install(shortcut, for: action) { registered[action] = (shortcut, ref); return true }
        if let old, let ref = install(old.0, for: action) { registered[action] = (old.0, ref) }
        return false
    }

    private func install(_ s: Shortcut, for action: ShortcutAction) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(s.code, s.modifiers, EventHotKeyID(signature: 0x474C4E54, id: action.rawValue),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        return status == noErr ? ref : nil
    }
}

enum GlintLanguage: String, CaseIterable {
    case zh, en
    var shortLabel: String { self == .zh ? "中" : "EN" }
}

func t(_ zh: String, _ en: String) -> String {
    GlintTheme.currentLanguage == .en ? en : zh
}

enum GlintAccent: String, CaseIterable {
    case blue, indigo, emerald, amber, coral, graphite
    var title: String {
        switch self {
        case .blue: return t("海蓝", "Azure")
        case .indigo: return t("靛紫", "Indigo")
        case .emerald: return t("翠绿", "Emerald")
        case .amber: return t("琥珀", "Amber")
        case .coral: return t("珊瑚", "Coral")
        case .graphite: return t("石墨", "Graphite")
        }
    }
    var primary: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.145, green: 0.388, blue: 0.922, alpha: 1)
        case .indigo: return NSColor(srgbRed: 0.388, green: 0.400, blue: 0.945, alpha: 1)
        case .emerald: return NSColor(srgbRed: 0.059, green: 0.620, blue: 0.431, alpha: 1)
        case .amber: return NSColor(srgbRed: 0.851, green: 0.467, blue: 0.024, alpha: 1)
        case .coral: return NSColor(srgbRed: 0.882, green: 0.180, blue: 0.310, alpha: 1)
        case .graphite: return NSColor(srgbRed: 0.322, green: 0.337, blue: 0.376, alpha: 1)
        }
    }
    var bright: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.294, green: 0.639, blue: 1.0, alpha: 1)
        case .indigo: return NSColor(srgbRed: 0.545, green: 0.561, blue: 0.996, alpha: 1)
        case .emerald: return NSColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 1)
        case .amber: return NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1)
        case .coral: return NSColor(srgbRed: 0.984, green: 0.443, blue: 0.522, alpha: 1)
        case .graphite: return NSColor(srgbRed: 0.631, green: 0.651, blue: 0.702, alpha: 1)
        }
    }
}

extension Notification.Name {
    static let glintAccentChanged = Notification.Name("org.glint.accent-changed")
    static let glintLanguageChanged = Notification.Name("org.glint.language-changed")
}

final class Preferences {
    static let defaultRule = "Glint {date} {time}"
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    var language: GlintLanguage {
        get { defaults.string(forKey: "app-language").flatMap(GlintLanguage.init(rawValue:)) ?? .zh }
        set { defaults.set(newValue.rawValue, forKey: "app-language"); NotificationCenter.default.post(name: .glintLanguageChanged, object: newValue) }
    }

    var accent: GlintAccent {
        get { defaults.string(forKey: "accent-color").flatMap(GlintAccent.init(rawValue:)) ?? .blue }
        set { defaults.set(newValue.rawValue, forKey: "accent-color"); NotificationCenter.default.post(name: .glintAccentChanged, object: newValue) }
    }
    func shortcut(_ action: ShortcutAction) -> Shortcut {
        defaults.data(forKey: "shortcut-\(action.rawValue)").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? action.defaultKey
    }
    func activeShortcut(_ action: ShortcutAction) -> Shortcut? {
        defaults.bool(forKey: "shortcut-cleared-\(action.rawValue)") ? nil : shortcut(action)
    }
    func setShortcut(_ v: Shortcut, for action: ShortcutAction) {
        defaults.set(false, forKey: "shortcut-cleared-\(action.rawValue)")
        defaults.set(try? JSONEncoder().encode(v), forKey: "shortcut-\(action.rawValue)")
    }
    func clearShortcut(for action: ShortcutAction) {
        defaults.set(true, forKey: "shortcut-cleared-\(action.rawValue)")
    }
    var directory: URL? {
        get { defaults.string(forKey: "save-directory").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { defaults.set(newValue?.path, forKey: "save-directory") }
    }
    var rule: String {
        get { defaults.string(forKey: "filename-rule") ?? Self.defaultRule }
        set { let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines); defaults.set(v.isEmpty ? Self.defaultRule : v, forKey: "filename-rule") }
    }
    var copyAndSave: Bool {
        get { defaults.bool(forKey: "copy-and-save") }
        set { defaults.set(newValue, forKey: "copy-and-save") }
    }

    var markupThickness: CGFloat {
        get {
            let v = defaults.double(forKey: "markup-thickness")
            return v > 0 ? CGFloat(v) : 3
        }
        set { defaults.set(Double(newValue), forKey: "markup-thickness") }
    }

    var markupTextStyle: TextStyle {
        get { TextStyle(rawValue: defaults.integer(forKey: "markup-text-style")) ?? .plain }
        set { defaults.set(newValue.rawValue, forKey: "markup-text-style") }
    }

    var markupTextPointSize: CGFloat {
        get {
            let v = defaults.double(forKey: "markup-text-size")
            return v >= 10 ? CGFloat(v) : 14
        }
        set { defaults.set(Double(newValue), forKey: "markup-text-size") }
    }

    func markupColor(for tool: MarkTool) -> NSColor? {
        guard let arr = defaults.array(forKey: "markup-color-\(tool.rawValue)") as? [Double], arr.count == 4 else { return nil }
        return NSColor(srgbRed: arr[0], green: arr[1], blue: arr[2], alpha: arr[3])
    }

    static let recentModeTimeout: TimeInterval = 3 * 60

    func recentCaptureMode(now: Date = Date()) -> CaptureMode {
        guard let raw = defaults.string(forKey: "recent-capture-mode"),
              let mode = CaptureMode(rawValue: raw) else { return .region }
        let ts = defaults.double(forKey: "recent-capture-mode-at")
        guard ts > 0, now.timeIntervalSince1970 - ts <= Self.recentModeTimeout else { return .region }
        return mode
    }

    func recordCaptureMode(_ mode: CaptureMode, at now: Date = Date()) {
        defaults.set(mode.rawValue, forKey: "recent-capture-mode")
        defaults.set(now.timeIntervalSince1970, forKey: "recent-capture-mode-at")
    }

    var captureModeOrder: [CaptureMode] {
        get {
            guard let raw = defaults.stringArray(forKey: "capture-mode-order") else { return CaptureMode.allCases }
            return Self.normalizeModeOrder(raw.compactMap(CaptureMode.init(rawValue:)))
        }
        set {
            let normalized = Self.normalizeModeOrder(newValue)
            defaults.set(normalized.map(\.rawValue), forKey: "capture-mode-order")
        }
    }

    private static func normalizeModeOrder(_ input: [CaptureMode]) -> [CaptureMode] {
        var seen: Set<CaptureMode> = []
        var result: [CaptureMode] = []
        for m in input where seen.insert(m).inserted { result.append(m) }
        for m in CaptureMode.allCases where seen.insert(m).inserted { result.append(m) }
        return result
    }

    func setMarkupColor(_ color: NSColor, for tool: MarkTool) {
        guard let c = color.usingColorSpace(.sRGB) else { return }
        defaults.set([Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent)],
                     forKey: "markup-color-\(tool.rawValue)")
    }
}

enum PNGFiles {
    static func stem(rule: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"; let date = f.string(from: now)
        f.dateFormat = "HHmmss"; let time = f.string(from: now)
        let name = rule.replacingOccurrences(of: "{date}", with: date).replacingOccurrences(of: "{time}", with: time)
        let clean = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        if clean.isEmpty { return "Glint \(date) \(time)" }
        return String((clean.lowercased().hasSuffix(".png") ? String(clean.dropLast(4)) : clean).prefix(48))
    }

    static func save(_ data: Data, in dir: URL, stem: String, extension ext: String = "png") throws -> URL {
        let tmp = dir.appendingPathComponent(".glint-\(UUID().uuidString).tmp")
        try data.write(to: tmp, options: .withoutOverwriting); defer { try? FileManager.default.removeItem(at: tmp) }
        return try install(tmp, in: dir, stem: stem, ext: ext)
    }

    static func save(file: URL, in dir: URL, stem: String, extension ext: String) throws -> URL {
        let tmp = dir.appendingPathComponent(".glint-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.copyItem(at: file, to: tmp)
        return try install(tmp, in: dir, stem: stem, ext: ext)
    }

    private static func install(_ tmp: URL, in dir: URL, stem: String, ext: String) throws -> URL {
        for i in 1...10_000 {
            let dst = dir.appendingPathComponent(i == 1 ? "\(stem).\(ext)" : "\(stem) (\(i)).\(ext)")
            if tmp.withUnsafeFileSystemRepresentation({ a in dst.withUnsafeFileSystemRepresentation { b in renamex_np(a, b, UInt32(RENAME_EXCL)) } }) == 0 { return dst }
            if errno != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
