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
    case plainText
    case actions
    case openItem
    case enqueueStack
    case undo
    case insert(String)
}

struct ShelfKeypress {
    var keyCode: UInt16
    var characters: String?
    var charactersIgnoringModifiers: String?
    var modifiers: NSEvent.ModifierFlags
    var editing: Bool
    var queryIsEmpty: Bool
    var previewOpen: Bool
}

enum ShelfShortcuts {
    static func match(_ keypress: ShelfKeypress) -> ShelfShortcut? {
        let flags = keypress.modifiers.intersection(.deviceIndependentFlagsMask).subtracting(.function).subtracting(.numericPad)
        let command = flags.subtracting(.capsLock) == .command
        let key = keypress.charactersIgnoringModifiers?.lowercased()
        if command {
            switch key {
            case "q":
                return .quit
            case "n":
                return keypress.editing ? nil : .newPinboard
            case ",":
                return .settings
            case "d":
                return keypress.previewOpen ? nil : .favorite
            case "c":
                if keypress.editing || keypress.previewOpen { return nil }
                return .copy
            case "f":
                return .focusSearch
            case "k":
                return keypress.previewOpen ? nil : .actions
            case "o":
                return keypress.editing || keypress.previewOpen ? nil : .openItem
            case "s":
                return keypress.previewOpen ? nil : .enqueueStack
            case "z":
                return keypress.editing || keypress.previewOpen ? nil : .undo
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                if keypress.editing { return nil }
                if let key, let number = Int(key) { return .board(number) }
                return nil
            default:
                break
            }
        }
        if flags.subtracting(.capsLock) == .option, !keypress.previewOpen,
           [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(keypress.keyCode)) { return .plainText }
        guard flags.subtracting(.shift).subtracting(.capsLock).isEmpty else { return nil }
        if keypress.previewOpen {
            if keypress.keyCode == UInt16(kVK_Space) || keypress.keyCode == UInt16(kVK_Escape) { return .preview }
            return nil
        }
        switch Int(keypress.keyCode) {
        case kVK_Delete, kVK_ForwardDelete:
            guard !keypress.editing, flags.subtracting(.capsLock).isEmpty else { return nil }
            return .delete
        case kVK_Space where !keypress.editing:
            return .preview
        case kVK_Escape:
            if !keypress.queryIsEmpty { return .clearSearch }
            if keypress.editing { return .resignFocus }
            return .hide
        case kVK_UpArrow:
            return .move(-1)
        case kVK_LeftArrow where !keypress.editing:
            return .move(-1)
        case kVK_DownArrow:
            return .move(1)
        case kVK_RightArrow where !keypress.editing:
            return .move(1)
        case kVK_Return where !keypress.editing, kVK_ANSI_KeypadEnter where !keypress.editing:
            return .paste
        default:
            guard !keypress.editing, let characters = keypress.characters, !characters.isEmpty,
                  characters.unicodeScalars.allSatisfy({ scalar in
                      !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
                  }) else { return nil }
            return .insert(characters)
        }
    }

    static func repeats(_ shortcut: ShelfShortcut) -> Bool {
        switch shortcut {
        case .move, .insert, .clearSearch, .hide, .resignFocus:
            return true
        case .quit, .newPinboard, .settings, .favorite, .copy, .focusSearch, .board, .delete, .paste, .plainText, .preview, .actions, .openItem, .enqueueStack, .undo:
            return false
        }
    }
}
