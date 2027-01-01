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
    var semanticSearch = false
    var recognizeText = true
    var shelfShortcut = GlobalShortcut.shelf
    var previousShortcut: GlobalShortcut?
    /// Off until the person turns it on in Settings. A global shortcut takes the keys away from every other app.
    var stackShortcut: GlobalShortcut?
    var stackOrder = PasteStackOrder.fifo

    private static let key = "shelfPreferences.v1"

    private enum CodingKeys: String, CodingKey {
        case includePrivate
        case sessionSeconds
        case clipboardSeconds
        case retentionDays
        case excludedApps
        case compact
        case semanticSearch
        case recognizeText
        case shelfShortcut
        case previousShortcut
        case stackShortcut
        case stackShortcutEnabled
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
        semanticSearch = try container.decodeIfPresent(Bool.self, forKey: .semanticSearch) ?? false
        recognizeText = try container.decodeIfPresent(Bool.self, forKey: .recognizeText) ?? true
        shelfShortcut = try container.decodeIfPresent(GlobalShortcut.self, forKey: .shelfShortcut) ?? .shelf
        previousShortcut = try container.decodeIfPresent(GlobalShortcut.self, forKey: .previousShortcut)
        /// Fold 3.1.0 saved its default shortcut without being asked. Only a shortcut the person recorded there counts as a choice.
        let saved = try container.decodeIfPresent(GlobalShortcut.self, forKey: .stackShortcut)
        let enabled = try container.decodeIfPresent(Bool.self, forKey: .stackShortcutEnabled) ?? (saved != .stack)
        stackShortcut = enabled ? saved : nil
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
        if semanticSearch { try container.encode(true, forKey: .semanticSearch) }
        try container.encode(recognizeText, forKey: .recognizeText)
        try container.encode(shelfShortcut, forKey: .shelfShortcut)
        try container.encodeIfPresent(previousShortcut, forKey: .previousShortcut)
        try container.encodeIfPresent(stackShortcut, forKey: .stackShortcut)
        try container.encode(stackShortcut != nil, forKey: .stackShortcutEnabled)
        try container.encode(stackOrder, forKey: .stackOrder)
    }

    /// Turns the Paste Stack shortcut on with its default keys. Refuses when another Fold shortcut already uses them.
    mutating func useDefaultStackShortcut() -> Bool {
        guard !GlobalShortcut.stack.conflicts(with: shelfShortcut), !GlobalShortcut.stack.conflicts(with: previousShortcut) else { return false }
        stackShortcut = .stack
        return true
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
