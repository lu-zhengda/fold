import AppKit
import CryptoKit
import Foundation
@testable import Fold

/// Only a generated, high-entropy pairing seed may enter this experiment.
struct PairingSeed {
    private let root: SymmetricKey

    init() {
        root = SymmetricKey(size: .bits256)
    }

    /// Binary QR payload for direct, trusted transfer. The checksum only catches transcription errors.
    var pairingCard: Data {
        let bytes = Data([1]) + root.withUnsafeBytes { Data($0) }
        return bytes + SHA256.hash(data: bytes).prefix(4)
    }

    init?(pairingCard: Data) {
        let bytes = pairingCard.prefix(33)
        guard pairingCard.count == 37, bytes.first == 1, bytes.dropFirst().contains(where: { $0 != 0 }),
              SHA256.hash(data: bytes).prefix(4).elementsEqual(pairingCard.suffix(4)) else {
            return nil
        }
        root = SymmetricKey(data: bytes.dropFirst())
    }

    var recordKey: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: root, info: Data("Fold.sync.records.v1".utf8), outputByteCount: 32)
    }
}

/// Simulates exchanging opaque records in a private zone, including delayed delivery.
final class MemoryZone {
    private(set) var records: [Data] = []
    private(set) var reads = 0

    func append(_ record: Data) { records.append(record) }

    func fetch() -> [Data] {
        reads += 1
        return records
    }
}

/// One immutable addition per random ID. Deletion permanently retires that ID.
final class SyncExperiment {
    private enum Failure: Error { case invalidRecord }
    private static let context = Data("Fold.sync.v1".utf8)
    private static let capacity = 4_096
    private var key: SymmetricKey?
    private var removed = Set<UUID>()
    private var quarantined = Set<UUID>()
    private(set) var visible: [UUID: String] = [:]

    var excludedApps = Set<String>()
    var enabled: Bool { key != nil }

    func enable(pairing seed: PairingSeed) {
        disable()
        key = seed.recordKey
    }

    func disable() {
        key = nil
        visible.removeAll()
        removed.removeAll()
        quarantined.removeAll()
    }

    @discardableResult
    func share(_ clip: Clip, payload: Payload, to zone: MemoryZone) throws -> UUID? {
        guard let key, !clip.isPrivate, clip.kind == .text,
              clip.sourceBundleID.map({ !excludedApps.contains($0) }) ?? excludedApps.isEmpty,
              payload.concealed != true, payload.fileBookmarks == nil,
              payload.items.count == 1, let item = payload.items.first, item.count == 1,
              let bytes = item[NSPasteboard.PasteboardType.string.rawValue],
              (1...Self.capacity).contains(bytes.count), let text = String(data: bytes, encoding: .utf8),
              Self.allowed(text), clip.digest == payload.digest else { return nil }
        let id = UUID()
        zone.append(try seal(id, bytes: bytes, key: key))
        visible[id] = text
        return id
    }

    func delete(_ id: UUID, from zone: MemoryZone) throws {
        guard let key, !removed.contains(id) else { return }
        zone.append(try seal(id, bytes: Data(), key: key))
        removed.insert(id)
        visible[id] = nil
    }

    private static func allowed(_ text: String) -> Bool {
        guard PrivateKind.classify(text) == nil else { return false }
        let payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]])
        return Clipboard.describe(payload, source: "", digest: "").kind == .text
    }

    /// Fixed-width plaintext hides text length and operation. Zero length means delete.
    private func seal(_ id: UUID, bytes: Data, key: SymmetricKey) throws -> Data {
        guard bytes.count <= Self.capacity else { throw Failure.invalidRecord }
        var frame = Data(id.uuidString.utf8)
        frame.append(contentsOf: [UInt8(bytes.count >> 8), UInt8(truncatingIfNeeded: bytes.count)])
        frame.append(bytes)
        frame.append(Data(count: Self.capacity - bytes.count))
        let box = try AES.GCM.seal(frame, using: key, authenticating: Self.context)
        guard let combined = box.combined else { throw Failure.invalidRecord }
        return combined
    }

    /// Stage a whole batch so failed authentication never partially changes the view.
    func pull(from zone: MemoryZone) throws {
        guard let key else { return }
        var next = visible
        var deleted = removed
        var blocked = quarantined
        for record in zone.fetch() {
            guard record.count == 12 + 36 + 2 + Self.capacity + 16 else { throw Failure.invalidRecord }
            let box = try AES.GCM.SealedBox(combined: record)
            let frame = try AES.GCM.open(box, using: key, authenticating: Self.context)
            guard let id = UUID(uuidString: String(decoding: frame.prefix(36), as: UTF8.self)) else {
                throw Failure.invalidRecord
            }
            let length = Int(frame[36]) * 256 + Int(frame[37])
            guard length <= Self.capacity, frame.dropFirst(38 + length).allSatisfy({ $0 == 0 }) else {
                throw Failure.invalidRecord
            }
            let bytes = frame.dropFirst(38).prefix(length)
            guard let text = String(data: bytes, encoding: .utf8) else { throw Failure.invalidRecord }
            if length == 0 {
                deleted.insert(id)
                next[id] = nil
            } else if !deleted.contains(id), !blocked.contains(id) {
                if Self.allowed(text), next[id].map({ $0.utf8.elementsEqual(bytes) }) ?? true {
                    next[id] = text
                } else {
                    /// Quarantine reclassified or conflicting additions locally, regardless of delivery order.
                    blocked.insert(id)
                    next[id] = nil
                }
            }
        }
        visible = next
        removed = deleted
        quarantined = blocked
    }
}
