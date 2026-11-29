import AppKit
import Carbon

enum ShelfShortcut: Equatable {
    case quit
    case newPinboard
    case settings
    case favorite
    case copy
    case focusSearch
    case board(Int)
    case clearSearch
    case resignFocus
    case hide
    case delete
    case preview
    case move(Int)
    case paste
    case insert(String)
}

enum ShelfShortcuts {
    static func match(
        keyCode: UInt16,
        characters: String?,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        editing: Bool,
        queryIsEmpty: Bool,
        previewOpen: Bool
    ) -> ShelfShortcut? {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask).subtracting(.function).subtracting(.numericPad)
        let command = flags.subtracting(.capsLock) == .command
        let key = charactersIgnoringModifiers?.lowercased()
        if command {
            switch key {
            case "q":
                return .quit
            case "n":
                return editing ? nil : .newPinboard
            case ",":
                return .settings
            case "d":
                return previewOpen ? nil : .favorite
            case "c":
                if editing || previewOpen { return nil }
                return .copy
            case "f":
                return .focusSearch
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                if editing { return nil }
                if let key, let number = Int(key) { return .board(number) }
                return nil
            default:
                break
            }
        }
        guard flags.subtracting(.shift).subtracting(.capsLock).isEmpty else { return nil }
        if previewOpen {
            if keyCode == UInt16(kVK_Space) || keyCode == UInt16(kVK_Escape) { return .preview }
            return nil
        }
        switch Int(keyCode) {
        case kVK_Delete, kVK_ForwardDelete:
            guard !editing, flags.subtracting(.capsLock).isEmpty else { return nil }
            return .delete
        case kVK_Space where !editing:
            return .preview
        case kVK_Escape:
            if !queryIsEmpty { return .clearSearch }
            if editing { return .resignFocus }
            return .hide
        case kVK_UpArrow:
            return .move(-1)
        case kVK_LeftArrow where !editing:
            return .move(-1)
        case kVK_DownArrow:
            return .move(1)
        case kVK_RightArrow where !editing:
            return .move(1)
        case kVK_Return where !editing, kVK_ANSI_KeypadEnter where !editing:
            return .paste
        default:
            guard !editing, let characters, !characters.isEmpty,
                  characters.unicodeScalars.allSatisfy({ scalar in
                      !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
                  }) else { return nil }
            return .insert(characters)
        }
    }

    static func repeats(_ shortcut: ShelfShortcut) -> Bool {
        switch shortcut {
        case .move, .paste, .insert, .clearSearch, .hide, .resignFocus, .preview:
            return true
        case .quit, .newPinboard, .settings, .favorite, .copy, .focusSearch, .board(_), .delete:
            return false
        }
    }
}
