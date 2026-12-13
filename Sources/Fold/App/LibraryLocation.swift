import AppKit
import CryptoKit

/// Where clipboard history is stored.
///
/// Production launches use Application Support. `--library-folder <directory>`
/// is a test-only override so a smoke check can read `History.plist` from a
/// temporary directory without touching the real library.
enum LibraryLocation {
    /// The launch checker can exercise a named pasteboard locally without replacing a person's clipboard.
    static var pasteboard: NSPasteboard {
        guard overrideFolder(arguments: CommandLine.arguments) != nil,
              let name = ProcessInfo.processInfo.environment["FOLD_SMOKE_BOARD"], name.hasPrefix("FoldSmoke-") else {
            return .general
        }
        return NSPasteboard(name: NSPasteboard.Name(name))
    }

    static func open(folder: URL, smoke: Bool) throws -> Library {
        if smoke, let raw = ProcessInfo.processInfo.environment["FOLD_SMOKE_KEY"] {
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
            guard folder.resolvingSymlinksInPath().path.hasPrefix(temporary + "/"),
                  try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty,
                  let bytes = Data(base64Encoded: raw), bytes.count == 32 else { throw HistoryError.damaged }
            return try Library(folder: folder, cipher: HistoryCipher(key: SymmetricKey(data: bytes)))
        }
        return try Library.open(folder: folder)
    }

    static func folder(arguments: [String], applicationSupport: URL) -> URL {
        overrideFolder(arguments: arguments) ?? applicationSupport.appendingPathComponent("Fold", isDirectory: true)
    }

    static func overrideFolder(arguments: [String]) -> URL? {
        guard let flag = arguments.firstIndex(of: "--library-folder") else { return nil }
        let valueIndex = arguments.index(after: flag)
        guard valueIndex < arguments.endIndex else { return nil }
        let value = arguments[valueIndex]
        guard !value.isEmpty, !value.hasPrefix("-") else { return nil }
        return URL(fileURLWithPath: value, isDirectory: true)
    }
}
