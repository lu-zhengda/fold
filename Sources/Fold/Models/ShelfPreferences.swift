import AppKit
import Carbon

struct GlobalShortcut: Codable, Equatable {
    let code: UInt16
    let modifiers: UInt32
    let key: String

    static let shelf = GlobalShortcut(code: UInt16(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), key: "V")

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

    private static let key = "shelfPreferences.v1"

    static func load(from defaults: UserDefaults) -> ShelfPreferences {
        guard let data = defaults.data(forKey: key),
              let value = try? PropertyListDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults) {
        if let data = try? PropertyListEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
