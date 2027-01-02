import AppKit
import CryptoKit
import XCTest
@testable import Fold

final class SyncExperimentTests: XCTestCase {
    private let seed = PairingSeed()
    private let zone = MemoryZone()
    private let first = SyncExperiment()
    private let second = SyncExperiment()
    private let sample = "Synthetic orchard inventory"

    private func payload(_ text: String) -> Payload {
        Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]])
    }

    private func clip(_ payload: Payload, kind: ClipKind = .text) -> Clip {
        Clip(id: UUID(), digest: payload.digest, date: .now, source: "Synthetic editor",
             kind: kind, preview: sample, detail: "Fixture", size: payload.size)
    }

    func testDisabledNeverTouchesTransportAndDropsSession() throws {
        let value = payload(sample)
        XCTAssertFalse(first.enabled)
        XCTAssertNil(try first.share(clip(value), payload: value, to: zone))
        try first.pull(from: zone)
        XCTAssertTrue(zone.records.isEmpty)
        first.enable(pairing: seed)
        let id = try XCTUnwrap(first.share(clip(value), payload: value, to: zone))
        first.disable()
        try first.delete(id, from: zone)
        try first.pull(from: zone)
        XCTAssertNil(try first.share(clip(value), payload: value, to: zone))
        XCTAssertEqual(zone.reads, 0)
        XCTAssertEqual(zone.records.count, 1)
        XCTAssertTrue(first.visible.isEmpty)
    }

    func testPrivateAndUnsupportedInputsNeverReachTransport() throws {
        first.enable(pairing: seed)
        let value = payload(sample)
        for kind in PrivateKind.allCases {
            var protected = clip(value)
            protected.protect(as: kind)
            XCTAssertNil(try first.share(protected, payload: value, to: zone))
        }
        for kind in ClipKind.allCases where kind != .text {
            XCTAssertNil(try first.share(clip(value, kind: kind), payload: value, to: zone))
        }
        var excluded = clip(value)
        excluded.sourceBundleID = "example.editor"
        first.excludedApps = ["example.editor"]
        XCTAssertNil(try first.share(excluded, payload: value, to: zone))
        XCTAssertNil(try first.share(clip(value), payload: value, to: zone))
        first.excludedApps = []
        var concealed = value
        concealed.concealed = true
        var mixed = value
        mixed.items[0][NSPasteboard.PasteboardType.html.rawValue] = Data(sample.utf8)
        var multiple = value
        multiple.items += value.items
        var bookmarked = value
        bookmarked.saveBookmark(Data(), at: 0)
        var invalid = value
        invalid.items[0][NSPasteboard.PasteboardType.string.rawValue] = Data([255])
        for rejected in [concealed, mixed, multiple, bookmarked, invalid, payload(""), payload("123456"),
                         payload("password=synthetic"), payload(String(repeating: "x", count: 4_097))] {
            XCTAssertNil(try first.share(clip(rejected), payload: rejected, to: zone))
        }
        XCTAssertNil(try first.share(clip(value), payload: payload("Other copy"), to: zone))
        XCTAssertTrue(zone.records.isEmpty)
        XCTAssertTrue(first.visible.isEmpty)
    }

    func testOpaqueFixedSizeRecordsAndPairing() throws {
        first.enable(pairing: seed)
        let value = payload(sample)
        let original = clip(value)
        let id = try XCTUnwrap(first.share(original, payload: value, to: zone))
        let other = try XCTUnwrap(first.share(original, payload: value, to: zone))
        try first.delete(other, from: zone)
        XCTAssertEqual(Set(zone.records.map(\.count)).count, 1)
        XCTAssertEqual(Set(zone.records.map { $0.prefix(12) }).count, 3)
        for record in zone.records {
            for field in [sample, original.source, original.digest, original.id.uuidString, id.uuidString] {
                XCTAssertNil(record.range(of: Data(field.utf8)))
            }
        }
        second.enable(pairing: PairingSeed())
        XCTAssertThrowsError(try second.pull(from: zone))
        XCTAssertTrue(second.visible.isEmpty)
        var version = Data(seed.pairingCard.prefix(33))
        version[0] = 2
        let zero = Data([1]) + Data(count: 32)
        for body in [version, zero] {
            XCTAssertNil(PairingSeed(pairingCard: body + SHA256.hash(data: body).prefix(4)))
        }
        var damaged = seed.pairingCard
        damaged[1] ^= 1
        XCTAssertNil(PairingSeed(pairingCard: damaged))
        damaged = seed.pairingCard
        damaged[36] ^= 1
        XCTAssertNil(PairingSeed(pairingCard: damaged))
        XCTAssertNil(PairingSeed(pairingCard: seed.pairingCard + Data([0])))
        XCTAssertNil(PairingSeed(pairingCard: Data()))
        second.enable(pairing: try XCTUnwrap(PairingSeed(pairingCard: seed.pairingCard)))
        try second.pull(from: zone)
        XCTAssertEqual(second.visible, [id: sample])
    }

    func testAuthenticationFailureIsAtomic() throws {
        first.enable(pairing: seed)
        second.enable(pairing: seed)
        let value = payload(sample)
        let id = try XCTUnwrap(first.share(clip(value), payload: value, to: zone))
        try second.pull(from: zone)
        try first.delete(id, from: zone)
        var corrupted = try XCTUnwrap(zone.records.first)
        corrupted[50] ^= 1
        zone.append(corrupted)
        XCTAssertThrowsError(try second.pull(from: zone))
        XCTAssertEqual(second.visible, [id: sample])
    }

    func testBoundaryAndRemoteWithdrawalAfterPairingAgain() throws {
        first.enable(pairing: seed)
        let text = String(repeating: "é", count: 2_048)
        let value = payload(text)
        let oversized = payload(text + "é")
        XCTAssertNil(try first.share(clip(oversized), payload: oversized, to: zone))
        let id = try XCTUnwrap(first.share(clip(value), payload: value, to: zone))
        second.enable(pairing: seed)
        try second.pull(from: zone)
        XCTAssertEqual(second.visible[id], text)
        second.enable(pairing: PairingSeed())
        XCTAssertTrue(second.visible.isEmpty)
        second.disable()
        second.enable(pairing: seed)
        try second.delete(id, from: zone)
        try second.delete(id, from: zone)
        XCTAssertEqual(zone.records.count, 2)
        try first.pull(from: zone)
        XCTAssertTrue(first.visible.isEmpty)
    }

    private func fixture(_ id: UUID, _ text: String, padding: UInt8 = 0, mutate: (inout Data) -> Void = { _ in }) throws -> Data {
        var frame = Data(id.uuidString.utf8)
        frame.append(contentsOf: [0, UInt8(text.utf8.count)])
        frame.append(contentsOf: text.utf8)
        frame.append(Data(repeating: padding, count: 4_096 - text.utf8.count))
        mutate(&frame)
        let box = try AES.GCM.seal(frame, using: seed.recordKey, authenticating: Data("Fold.sync.v1".utf8))
        return try XCTUnwrap(box.combined)
    }

    func testQuarantineDoesNotBlockOtherAddsOrLaterDeletes() throws {
        first.enable(pairing: seed)
        let conflict = UUID()
        let secret = UUID()
        let safe = UUID()
        zone.append(try fixture(conflict, "Pear"))
        zone.append(try fixture(conflict, "Peach"))
        zone.append(try fixture(secret, "123456"))
        zone.append(try fixture(safe, sample))
        try first.pull(from: zone)
        XCTAssertEqual(first.visible, [safe: sample])
        zone.append(try fixture(conflict, ""))
        zone.append(try fixture(secret, ""))
        second.enable(pairing: seed)
        try second.pull(from: zone)
        XCTAssertEqual(second.visible, [safe: sample])
        let replay = MemoryZone()
        replay.append(try fixture(conflict, "Pear"))
        try first.pull(from: replay)
        XCTAssertEqual(first.visible, [safe: sample])
        try first.delete(safe, from: zone)
        try second.pull(from: zone)
        XCTAssertTrue(second.visible.isEmpty)
    }

    func testMislabeledTextRejectedInBothDirections() throws {
        first.enable(pairing: seed)
        for text in ["https://example.org", "#ff00aa", "func orchard() {}"] {
            let value = payload(text)
            XCTAssertNil(try first.share(clip(value), payload: value, to: zone))
            zone.append(try fixture(UUID(), text))
        }
        try first.pull(from: zone)
        XCTAssertTrue(first.visible.isEmpty)
    }

    func testMalformedFramesRejectTheWholeBatch() throws {
        second.enable(pairing: seed)
        let safe = UUID()
        zone.append(try fixture(safe, sample))
        try second.pull(from: zone)
        let malformed = [
            try fixture(safe, "", padding: 1),
            try fixture(safe, "x") { $0[38] = 255 },
            try fixture(safe, "x") { $0[36] = 17 },
            try fixture(safe, "x") { $0[0] = 90 },
            Data()
        ]
        for record in malformed {
            let batch = MemoryZone()
            batch.append(try fixture(safe, ""))
            batch.append(record)
            XCTAssertThrowsError(try second.pull(from: batch))
            XCTAssertEqual(second.visible, [safe: sample])
        }
    }

    func testDeletionWinsAcrossReorderingReplayAndOfflineAdds() throws {
        first.enable(pairing: seed)
        second.enable(pairing: seed)
        let value = payload(sample)
        let old = try XCTUnwrap(first.share(clip(value), payload: value, to: zone))
        let fresh = try XCTUnwrap(second.share(clip(value), payload: value, to: zone))
        try first.delete(old, from: zone)
        let delayed = MemoryZone()
        for record in zone.records.reversed() { delayed.append(record) }
        try second.pull(from: delayed)
        delayed.append(try XCTUnwrap(zone.records.first))
        try second.pull(from: delayed)
        try first.pull(from: zone)
        XCTAssertEqual(second.visible, [fresh: sample])
        XCTAssertEqual(first.visible, second.visible)
    }
}
