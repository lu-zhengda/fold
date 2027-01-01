import AppKit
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

    private func clip(_ payload: Payload) -> Clip {
        Clip(id: UUID(), digest: payload.digest, date: .now, source: "Synthetic editor",
             kind: .text, preview: sample, detail: "Fixture", size: payload.size)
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
        var damaged = seed.pairingCard
        damaged[0] ^= 1
        XCTAssertNil(PairingSeed(pairingCard: damaged))
        XCTAssertNil(PairingSeed(pairingCard: Data()))
        second.enable(pairing: try XCTUnwrap(PairingSeed(pairingCard: seed.pairingCard)))
        try second.pull(from: zone)
        XCTAssertEqual(second.visible, [id: sample])
    }

    func testAuthenticationFailureIsAtomic() throws {
        first.enable(pairing: seed)
        second.enable(pairing: seed)
        let value = payload(sample)
        try first.share(clip(value), payload: value, to: zone)
        var corrupted = try XCTUnwrap(zone.records.first)
        corrupted[50] ^= 1
        zone.append(corrupted)
        XCTAssertThrowsError(try second.pull(from: zone))
        XCTAssertTrue(second.visible.isEmpty)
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
