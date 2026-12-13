import CryptoKit
import Foundation
@testable import Fold

/// Disposable libraries in the test process use the same encryption format and never access the login keychain.
extension Library {
    static let testCipher = HistoryCipher(key: SymmetricKey(size: .bits256))

    convenience init(folder: URL) throws {
        try self.init(folder: folder, cipher: Self.testCipher)
    }
}
