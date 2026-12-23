import AppKit
import Carbon

struct GlobalShortcut: Codable, Equatable {
    let code: UInt16
    let modifiers: UInt32
    let key: String

    static let shelf = GlobalShortcut(code: UInt16(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), key: "V")
    static let stack = GlobalShortcut(code: UInt16(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey | shiftKey), key: "V")

    init(code: UInt16, modifiers: UInt32, key: String) {
        self.code = code
        self.modifiers = modifiers
        self.key = key
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.control) || flags.contains(.option) || flags.contains([.command, .shift]),
              let character = event.charactersIgnoringModifiers?.uppercased(),
              character.count == 1, character.first?.isLetter == true || character.first?.isNumber == true else { return nil }
        var mask: Int = 0
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.shift) { mask |= shiftKey }
        if flags.contains(.command) { mask |= cmdKey }
        self.init(code: event.keyCode, modifiers: UInt32(mask), key: character)
    }

    var label: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.compactMap { flag, symbol in modifiers & UInt32(flag) == 0 ? nil : symbol }.joined() + key
    }

    func conflicts(with other: Self?) -> Bool {
        code == other?.code && modifiers == other?.modifiers
    }
}

struct ShelfPreferences: Codable, Equatable {
    var includePrivate = true
    var sessionSeconds = 60
    var clipboardSeconds = 60
    var retentionDays = 0
    var excludedApps: [String: String] = [:]
    var compact = false
    var recognizeText = true
    var shelfShortcut = GlobalShortcut.shelf
    var previousShortcut: GlobalShortcut?
    var stackShortcut: GlobalShortcut? = GlobalShortcut.stack
    var stackOrder = PasteStackOrder.fifo

    private static let key = "shelfPreferences.v1"

    private enum CodingKeys: String, CodingKey {
        case includePrivate
        case sessionSeconds
        case clipboardSeconds
        case retentionDays
        case excludedApps
        case compact
        case recognizeText
        case shelfShortcut
        case previousShortcut
        case stackShortcut
        case stackShortcutDisabled
        case stackOrder
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        includePrivate = try container.decodeIfPresent(Bool.self, forKey: .includePrivate) ?? true
        sessionSeconds = try container.decodeIfPresent(Int.self, forKey: .sessionSeconds) ?? 60
        clipboardSeconds = try container.decodeIfPresent(Int.self, forKey: .clipboardSeconds) ?? 60
        retentionDays = try container.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 0
        excludedApps = try container.decodeIfPresent([String: String].self, forKey: .excludedApps) ?? [:]
        compact = try container.decodeIfPresent(Bool.self, forKey: .compact) ?? false
        recognizeText = try container.decodeIfPresent(Bool.self, forKey: .recognizeText) ?? true
        shelfShortcut = try container.decodeIfPresent(GlobalShortcut.self, forKey: .shelfShortcut) ?? .shelf
        previousShortcut = try container.decodeIfPresent(GlobalShortcut.self, forKey: .previousShortcut)
        let stackDisabled = try container.decodeIfPresent(Bool.self, forKey: .stackShortcutDisabled) ?? false
        if let decoded = try container.decodeIfPresent(GlobalShortcut.self, forKey: .stackShortcut) {
            stackShortcut = decoded
        } else if stackDisabled {
            stackShortcut = nil
        } else if shelfShortcut == .stack || previousShortcut == .stack {
            stackShortcut = nil
        } else {
            stackShortcut = .stack
        }
        stackOrder = try container.decodeIfPresent(PasteStackOrder.self, forKey: .stackOrder) ?? .fifo
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(includePrivate, forKey: .includePrivate)
        try container.encode(sessionSeconds, forKey: .sessionSeconds)
        try container.encode(clipboardSeconds, forKey: .clipboardSeconds)
        try container.encode(retentionDays, forKey: .retentionDays)
        try container.encode(excludedApps, forKey: .excludedApps)
        try container.encode(compact, forKey: .compact)
        try container.encode(recognizeText, forKey: .recognizeText)
        try container.encode(shelfShortcut, forKey: .shelfShortcut)
        try container.encodeIfPresent(previousShortcut, forKey: .previousShortcut)
        try container.encodeIfPresent(stackShortcut, forKey: .stackShortcut)
        try container.encode(stackShortcut == nil, forKey: .stackShortcutDisabled)
        try container.encode(stackOrder, forKey: .stackOrder)
    }

    static func load(from defaults: UserDefaults) -> ShelfPreferences {
        guard let data = defaults.data(forKey: key),
              let value = try? PropertyListDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults) {
        if let data = try? PropertyListEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
