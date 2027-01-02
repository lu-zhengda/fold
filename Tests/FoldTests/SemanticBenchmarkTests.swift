import Foundation
import XCTest
@testable import Fold

final class SemanticBenchmarkTests: XCTestCase {
    private struct Measurement {
        var recall = 0.0
        var reciprocal = 0.0
        var times: [Double] = []

        mutating func record(_ results: [Clip], relevant: Set<UUID>, milliseconds: Double) {
            times.append(milliseconds)
            recall += Double(results.prefix(5).filter { relevant.contains($0.id) }.count) / Double(relevant.count)
            if let rank = results.firstIndex(where: { relevant.contains($0.id) }) {
                reciprocal += 1 / Double(rank + 1)
            }
        }

        func report(_ name: String) {
            let count = Double(times.count)
            print("BENCH", name, "recall@5", recall / count, "MRR", reciprocal / count,
                  "ms p50/p95", times.sorted()[Int(ceil(count * 0.5)) - 1], times.sorted()[Int(ceil(count * 0.95)) - 1])
        }
    }

    private func rows(_ file: String) throws -> [String] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Benchmarks/" + file), encoding: .utf8)
            .split(whereSeparator: \.isNewline).map(String.init)
    }

    private func clip(_ text: String) -> Clip {
        Clip(id: UUID(), digest: text, date: Date(), source: "Notes", kind: .text, preview: text, detail: "Text", size: text.utf8.count)
    }

    private var milliseconds: Double { ProcessInfo.processInfo.systemUptime * 1_000 }

    private var peakMiB: Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_maxrss) / 1_048_576
    }

    func testOfflineSearch() async throws {
        guard ProcessInfo.processInfo.environment["FOLD_BENCHMARK"] == "1" else { return }
        var clips: [Clip] = []
        var cases: [(String, Set<UUID>)] = []
        for line in try rows("search.tsv") {
            let fields = line.components(separatedBy: "\t")
            XCTAssertEqual(fields.count, 3)
            let pair = fields.dropFirst().map(clip)
            cases.append((fields[0], Set(pair.map(\.id))))
            clips += pair
        }
        for subject in try rows("background.txt") {
            clips += ["Reminder about " + subject, "https://example.org/" + subject.replacingOccurrences(of: " ", with: "-"),
                      "Re: " + subject + " — send updated pricing", "Notes from Tuesday: " + subject].map(clip)
        }
        clips.reverse()
        XCTAssertEqual(clips.count, 260)
        XCTAssertEqual(cases.count, 50)
        var keyword = ClipSearchIndex()
        let start = milliseconds
        keyword.update(clips)
        print("BENCH keyword build ms", milliseconds - start)
        var baseline = Measurement()
        for (text, relevant) in cases {
            let before = milliseconds
            let hits = ClipQuery(text).results(in: clips, board: nil, index: keyword)
            baseline.record(hits, relevant: relevant, milliseconds: milliseconds - before)
        }
        baseline.report("keyword")
        let initial = peakMiB
        let build = milliseconds
        let encoder = SentenceEncoder()
        var semantic = SemanticIndex()
        semantic.topics = await encoder.topics()
        for index in semantic.reconcile(clips, ocr: true) {
            let item = clips[index]
            let text = try XCTUnwrap(SemanticIndex.input(item, ocr: true))
            let vector = await encoder.vector(text)
            semantic.insert(item, ocr: true, vector: try XCTUnwrap(vector))
        }
        print("BENCH semantic build ms", milliseconds - build, "entries", semantic.entries.count)
        let vectors = semantic.entries.values.compactMap(\.vector)
        let labeling = milliseconds
        var labels = 0
        for _ in 0..<100 {
            for vector in vectors where semantic.label(vector) != nil { labels += 1 }
        }
        print("BENCH label ms", (milliseconds - labeling) / Double(100 * vectors.count), "labeled", labels / 100)
        var hybrid = Measurement()
        for (text, relevant) in cases {
            let before = milliseconds
            let query = ClipQuery(text)
            let vector = await encoder.vector(try XCTUnwrap(query.semanticText))
            let scores = semantic.scores(for: try XCTUnwrap(vector))
            let hits = query.results(in: clips, board: nil, index: keyword, scores: scores)
            hybrid.record(hits, relevant: relevant, milliseconds: milliseconds - before)
        }
        hybrid.report("hybrid")
        print("BENCH peak RSS MiB", initial, peakMiB)
    }
}
