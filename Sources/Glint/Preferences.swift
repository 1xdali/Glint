import AppKit
import Carbon

enum ShortcutAction: UInt32, CaseIterable {
    case display = 1
    case capture

    var title: String { self == .display ? "全屏截图" : "截图工具" }
    var defaultKey: Shortcut {
        Shortcut(code: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | shiftKey | (self == .display ? optionKey : 0)),
                 label: "A")
    }
}

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let label: String

    init(code: UInt32, modifiers: UInt32, label: String) {
        self.code = code
        self.modifiers = modifiers
        self.label = label
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else { return nil }
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let special: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 76: "⌤",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        let characters = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        let label = special[event.keyCode] ?? characters.uppercased()
        guard !label.isEmpty, label.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) &&
            $0.properties.generalCategory != .privateUse }) else { return nil }
        self.init(code: UInt32(event.keyCode), modifiers: modifiers, label: label)
    }

    var display: String {
        let bits = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return bits.filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + label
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
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == 0x474C4E54,
                  let action = ShortcutAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<ShortcutRegistry>.fromOpaque(ref).takeUnretainedValue().onAction(action)
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        for (_, value) in registered { UnregisterEventHotKey(value.1) }
        if let handler { RemoveEventHandler(handler) }
    }

    func register(_ shortcut: Shortcut, for action: ShortcutAction) -> Bool {
        if registered[action]?.0.matches(shortcut) == true { return true }
        guard handler != nil, !registered.values.contains(where: { $0.0.matches(shortcut) }) else { return false }
        let old = registered.removeValue(forKey: action)
        if let old { UnregisterEventHotKey(old.1) }
        if let reference = install(shortcut, for: action) {
            registered[action] = (shortcut, reference)
            return true
        }
        if let old, let reference = install(old.0, for: action) { registered[action] = (old.0, reference) }
        return false
    }

    private func install(_ shortcut: Shortcut, for action: ShortcutAction) -> EventHotKeyRef? {
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x474C4E54, id: action.rawValue)
        let status = RegisterEventHotKey(shortcut.code, shortcut.modifiers, id, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &reference)
        return status == noErr ? reference : nil
    }
}

enum GlintAccent: String, CaseIterable {
    case blue, indigo, emerald, amber, coral, graphite

    var title: String {
        switch self {
        case .blue: return "海蓝"
        case .indigo: return "靛紫"
        case .emerald: return "翠绿"
        case .amber: return "琥珀"
        case .coral: return "珊瑚"
        case .graphite: return "石墨"
        }
    }

    var primary: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.145, green: 0.388, blue: 0.922, alpha: 1)      // #2563EB
        case .indigo: return NSColor(srgbRed: 0.388, green: 0.400, blue: 0.945, alpha: 1)    // #6366F1
        case .emerald: return NSColor(srgbRed: 0.059, green: 0.620, blue: 0.431, alpha: 1)   // #0F9E6E
        case .amber: return NSColor(srgbRed: 0.851, green: 0.467, blue: 0.024, alpha: 1)     // #D97706
        case .coral: return NSColor(srgbRed: 0.882, green: 0.180, blue: 0.310, alpha: 1)     // #E12E4F
        case .graphite: return NSColor(srgbRed: 0.322, green: 0.337, blue: 0.376, alpha: 1)  // #525660
        }
    }

    var bright: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.294, green: 0.639, blue: 1.0, alpha: 1)        // #4BA3FF
        case .indigo: return NSColor(srgbRed: 0.545, green: 0.561, blue: 0.996, alpha: 1)    // #8B8FFE
        case .emerald: return NSColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 1)   // #34D399
        case .amber: return NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1)     // #FBBF24
        case .coral: return NSColor(srgbRed: 0.984, green: 0.443, blue: 0.522, alpha: 1)     // #FB7185
        case .graphite: return NSColor(srgbRed: 0.631, green: 0.651, blue: 0.702, alpha: 1)  // #A1A6B3
        }
    }
}

extension Notification.Name {
    static let glintAccentChanged = Notification.Name("org.glint.accent-changed")
}

final class Preferences {
    static let defaultRule = "Glint {date} {time}"
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    var accent: GlintAccent {
        get { defaults.string(forKey: "accent-color").flatMap(GlintAccent.init(rawValue:)) ?? .blue }
        set {
            defaults.set(newValue.rawValue, forKey: "accent-color")
            NotificationCenter.default.post(name: .glintAccentChanged, object: newValue)
        }
    }

    func shortcut(_ action: ShortcutAction) -> Shortcut {
        let key = "shortcut-\(action.rawValue)"
        guard let data = defaults.data(forKey: key), let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data)
        else { return action.defaultKey }
        return shortcut
    }

    func setShortcut(_ value: Shortcut, for action: ShortcutAction) {
        defaults.set(try? JSONEncoder().encode(value), forKey: "shortcut-\(action.rawValue)")
    }

    var directory: URL? {
        get { defaults.string(forKey: "save-directory").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { defaults.set(newValue?.path, forKey: "save-directory") }
    }

    var rule: String {
        get { defaults.string(forKey: "filename-rule") ?? Self.defaultRule }
        set {
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(value.isEmpty ? Self.defaultRule : value, forKey: "filename-rule")
        }
    }
}

enum PNGFiles {
    static func stem(rule: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let date = formatter.string(from: now)
        formatter.dateFormat = "HHmmss"
        let time = formatter.string(from: now)
        let name = rule.replacingOccurrences(of: "{date}", with: date).replacingOccurrences(of: "{time}", with: time)
        let invalid = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        let clean = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        if clean.isEmpty { return "Glint \(date) \(time)" }
        let stem = clean.lowercased().hasSuffix(".png") ? String(clean.dropLast(4)) : clean
        return String(stem.prefix(48))
    }

    static func save(_ data: Data, in directory: URL, stem: String, extension suffix: String = "png") throws -> URL {
        let temp = directory.appendingPathComponent(".glint-\(UUID().uuidString).tmp")
        try data.write(to: temp, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temp) }
        return try install(temp, in: directory, stem: stem, suffix: suffix)
    }

    static func save(file: URL, in directory: URL, stem: String, extension suffix: String) throws -> URL {
        let temp = directory.appendingPathComponent(".glint-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.copyItem(at: file, to: temp)
        return try install(temp, in: directory, stem: stem, suffix: suffix)
    }

    private static func install(_ temp: URL, in directory: URL, stem: String, suffix: String) throws -> URL {
        for index in 1...10_000 {
            let name = index == 1 ? "\(stem).\(suffix)" : "\(stem) (\(index)).\(suffix)"
            let destination = directory.appendingPathComponent(name)
            let result = temp.withUnsafeFileSystemRepresentation { from in
                destination.withUnsafeFileSystemRepresentation { to in renamex_np(from, to, UInt32(RENAME_EXCL)) }
            }
            if result == 0 { return destination }
            let code = errno
            guard code == EEXIST else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
