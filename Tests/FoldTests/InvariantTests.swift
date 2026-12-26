import AppKit
import XCTest
@testable import Fold

/// Bounded exhaustive checks. No sleeps, system pasteboard, or keychain.
final class InvariantTests: XCTestCase {
    func testRetentionPreservesPinsAndTheNewestPrefixInDisplayOrder() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let sizes = [2, 4, 1, 3]
        let ages = [2, 0, 1, 1]
        for mask in 0..<16 {
            let clips = sizes.indices.map { index in
                Clip(id: UUID(), digest: String(index), date: now.addingTimeInterval(-Double(ages[index])),
                     source: "Editor", kind: .text, preview: String(index), detail: "", size: sizes[index],
                     boards: mask & (1 << index) == 0 ? [] : [Board.favorites.id])
            }
            let ranked = [1, 2, 3, 0].filter { clips[$0].boards.isEmpty }
            for cap in [nil, 1, 2, 3, 4] as [Int?] {
                for budget in 0...10 {
                    let allowed = ranked.prefix(cap ?? ranked.count).indices.prefix { rank in
                        ranked[...rank].reduce(0) { $0 + sizes[$1] } <= budget
                    }
                    let kept = Set(allowed.map { ranked[$0] })
                    let expected = clips.indices.filter { !clips[$0].boards.isEmpty || kept.contains($0) }.map { clips[$0] }
                    var history = History(clips: clips)
                    for _ in 0..<2 {
                        Library.trim(&history, maxUnpinned: cap, asOf: now, byteBudget: budget)
                        XCTAssertEqual(history.clips, expected, "pins \(mask), cap \(String(describing: cap)), bytes \(budget)")
                    }
                }
            }
        }
    }

    func testQueueMatchesVisibleOrderAcrossEveryFourStepSequence() throws {
        let a = UUID()
        let b = UUID()

        func check(_ stack: PasteStack, _ queue: [PasteStackEntry], remaining: Int) throws {
            XCTAssertEqual(stack.orderedEntries, queue)
            XCTAssertEqual(stack.nextEntry, queue.first)
            for id in [a, b] {
                let position = queue.firstIndex { $0.clipID == id }.map { $0 + 1 }
                XCTAssertEqual(stack.nextPosition(of: id), position)
            }
            guard remaining > 0 else { return }
            for id in [a, b] {
                var added = stack
                let entry = try XCTUnwrap(added.enqueue(id))
                let expected = stack.order == .fifo ? queue + [entry] : [entry] + queue
                try check(added, expected, remaining: remaining - 1)
            }
            var reversed = stack
            reversed.toggleOrder()
            try check(reversed, Array(queue.reversed()), remaining: remaining - 1)
            var pruned = stack
            let surviving = queue.filter { $0.clipID == b }
            XCTAssertEqual(pruned.prune(validClipIDs: [b]), queue.count - surviving.count)
            try check(pruned, surviving, remaining: remaining - 1)
            if let first = queue.first {
                var consumed = stack
                XCTAssertEqual(consumed.consume(entryID: first.id), first)
                XCTAssertFalse(consumed.isRecording)
                try check(consumed, Array(queue.dropFirst()), remaining: remaining - 1)
                var moved = stack
                moved.move(entryID: first.id, by: 1)
                var expected = queue
                if expected.count > 1 { expected.swapAt(0, 1) }
                try check(moved, expected, remaining: remaining - 1)
            }
        }

        for order in PasteStackOrder.allCases {
            try check(PasteStack(isRecording: true, order: order), [], remaining: 4)
        }
    }

    func testFuzzyMatchingAgreesWithAllLegalThreeLetterPaths() {
        for needle in ["abc", "aba", "aaa"] {
            for left in 0...5 {
                for right in 0...5 {
                    for prefix in ["", "a---", "ab--", "a\0", "aa---"] {
                        let target = Array(needle)
                        let value = prefix + "a" + String(repeating: "-", count: left)
                            + String(target[1]) + String(repeating: "-", count: right) + String(target[2])
                        let letters = Array(value)
                        let expected = letters.indices.contains { start in
                            guard letters[start] == target[0] else { return false }
                            return letters.indices.contains { middle in
                                guard (1...4).contains(middle - start), letters[middle] == target[1] else { return false }
                                return letters.indices.contains { end in
                                    (1...4).contains(end - middle) && letters[end] == target[2] && !letters[start...end].contains("\0")
                                }
                            }
                        }
                        XCTAssertEqual(ClipQuery.nearbyRange(needle, in: value) != nil, expected, "\(needle) in \(value)")
                    }
                }
            }
        }
    }
}
