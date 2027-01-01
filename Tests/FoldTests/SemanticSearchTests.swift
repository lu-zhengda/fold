import XCTest
@testable import Fold

final class SemanticSearchTests: XCTestCase {
    private func clip(_ text: String, source: String = "Notes", kind: ClipKind = .text) -> Clip {
        Clip(id: UUID(), digest: text, date: Date(), source: source, kind: kind, preview: text, detail: "", size: text.utf8.count)
    }

    func testOffByDefaultAndNoEncodedKeyAfterOptOut() throws {
        var prefs = ShelfPreferences()
        let encoder = PropertyListEncoder()
        let original = try encoder.encode(prefs)
        XCTAssertFalse(try PropertyListDecoder().decode(ShelfPreferences.self, from: original).semanticSearch)
        prefs.semanticSearch = true
        XCTAssertTrue(try PropertyListDecoder().decode(ShelfPreferences.self, from: encoder.encode(prefs)).semanticSearch)
        prefs.semanticSearch = false
        XCTAssertEqual(try encoder.encode(prefs), original)
        let fields = try XCTUnwrap(PropertyListSerialization.propertyList(from: original, format: nil) as? [String: Any])
        XCTAssertNil(fields["semanticSearch"])
    }

    func testUnavailableVectorsAndBoundedInput() {
        var index = SemanticIndex()
        let text = String(repeating: "a", count: 511)
        let item = clip(text + "🚆")
        XCTAssertEqual(SemanticIndex.input(item, ocr: true), text)
        XCTAssertNil(SemanticIndex.input(clip("   "), ocr: true))
        XCTAssertNil(ClipQuery("type:private notes").semanticText)
        XCTAssertNil(ClipQuery("type:code notes").semanticText)
        index.insert(item, ocr: true, vector: nil)
        XCTAssertTrue(index.reconcile([item], ocr: true).isEmpty)
        XCTAssertTrue(index.scores(for: [1, 0]).isEmpty)
        XCTAssertTrue(index.reconcile([], ocr: true).isEmpty)
        XCTAssertTrue(index.entries.isEmpty)
        index.topics = ["Travel": [1, 0], "Food": [1, 0]]
        XCTAssertEqual(index.label([1, 0]), "Food")
        XCTAssertNil(index.label([1]))
        XCTAssertNil(index.label([]))
    }

    func testFiltersAndRanking() {
        let board = UUID()
        let query = ClipQuery("type:text app:notes railway schedule")
        XCTAssertEqual(query.semanticText, "railway schedule")
        XCTAssertNil(ClipQuery("type:image app:notes").semanticText)
        var clips = [clip("train departures"), clip("bus", source: "Mail"), clip("image", kind: .image),
                     clip("railway schedule"), clip("railway schedule"), clip("rail timetable"), clip("off board")]
        for index in 0..<6 { clips[index].boards.insert(board) }
        clips[3].privateKind = .password
        let scores = Dictionary(uniqueKeysWithValues: clips.enumerated().map { ($1.id, Double($0)) })
        XCTAssertEqual(query.results(in: clips, board: board, scores: scores), [clips[4], clips[5], clips[0]])
        XCTAssertEqual(ClipQuery("type:private").results(in: clips, board: nil), [clips[3]])
        XCTAssertTrue(ClipQuery("type:private").results(in: clips, board: nil, scores: scores).isEmpty)
    }

    func testSamePayloadLosesVectorAndLabelOnProtectionOrOCRChange() {
        var index = SemanticIndex()
        index.topics = ["Travel": [1, 0]]
        var item = clip("Screenshot", kind: .image)
        item.recognizedText = "Train station"
        index.insert(item, ocr: true, vector: [1, 0])
        XCTAssertEqual(index.entries[item.id]?.topic, "Travel")
        XCTAssertTrue(index.reconcile([item], ocr: false).isEmpty)
        XCTAssertTrue(index.entries.isEmpty)
        index.insert(item, ocr: true, vector: [1, 0])
        item.recognizedText = "Bus station"
        XCTAssertEqual(index.reconcile([item], ocr: true), [0])
        XCTAssertTrue(index.entries.isEmpty)
        index.insert(item, ocr: true, vector: [1, 0])
        for category in PrivateKind.allCases {
            item.privateKind = category
            XCTAssertNil(SemanticIndex.input(item, ocr: true))
            XCTAssertTrue(index.reconcile([item], ocr: true).isEmpty)
            index.insert(item, ocr: true, vector: [1, 0])
            XCTAssertTrue(index.entries.isEmpty)
        }
    }

    @MainActor
    func testOptOutAndProtectionCancelPendingWork() async throws {
        let shelf = try SampleShelf()
        defer { shelf.finish() }
        let item = try shelf.copy("Train timetable for the weekend express")
        let store = shelf.store
        XCTAssertNil(store.indexingTask)
        store.preferences.semanticSearch = true
        store.query = "railway schedule"
        let build = store.indexingTask
        let search = store.queryTask
        store.protect(item)
        XCTAssertEqual(build?.isCancelled, true)
        store.preferences.semanticSearch = false
        XCTAssertEqual(search?.isCancelled, true)
        await build?.value
        await search?.value
        XCTAssertNil(store.topic(for: item))
        XCTAssertTrue(store.visible.isEmpty)
        store.query = "type:private"
        XCTAssertEqual(store.visible.map(\.id), [item.id])
        store.preferences.semanticSearch = true
        await store.indexingTask?.value
        XCTAssertTrue(store.visible.isEmpty)
        XCTAssertNil(store.topic(for: item))
        store.preferences.semanticSearch = false
        XCTAssertEqual(store.visible.map(\.id), [item.id])
    }
}
