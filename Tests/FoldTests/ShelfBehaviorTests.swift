import AppKit
import Carbon
import XCTest
@testable import Fold

final class ShelfBehaviorTests: XCTestCase {
    @MainActor
    func testCommandDigitsSelectBoardsAndCommandNCreates() {
        XCTAssertEqual(shortcut("1", flags: .command), .board(1))
        XCTAssertEqual(shortcut("9", flags: .command), .board(9))
        XCTAssertEqual(shortcut("n", flags: .command), .newPinboard)
        XCTAssertEqual(shortcut("n", flags: .command, state: .editing), nil)
        XCTAssertEqual(shortcut("1", flags: .command, state: .editing), nil)
        XCTAssertEqual(shortcut("1", flags: .command, state: .preview), .board(1))
        XCTAssertEqual(shortcut("n", flags: .command, state: .preview), .newPinboard)
        XCTAssertEqual(shortcut(",", flags: .command), .settings)
        XCTAssertEqual(shortcut("d", flags: .command), .favorite)
        XCTAssertEqual(shortcut("d", flags: .command, state: .preview), nil)
        XCTAssertEqual(shortcut("c", flags: .command), .copy)
        XCTAssertEqual(shortcut("c", flags: .command, state: .editing), nil)
        XCTAssertEqual(shortcut("f", flags: .command), .focusSearch)
    }

    @MainActor
    func testClipActionsAndPlainTextWorkFromSearchButPreserveTextUndo() {
        XCTAssertEqual(shortcut("k", flags: .command), .actions)
        XCTAssertEqual(shortcut("k", flags: .command, state: .editing), .actions)
        XCTAssertEqual(shortcut("z", flags: .command), .undo)
        XCTAssertNil(shortcut("z", flags: .command, state: .editing))
        XCTAssertEqual(shortcut("\r", code: kVK_Return, flags: .option), .plainText)
        XCTAssertEqual(shortcut("\r", code: kVK_ANSI_KeypadEnter, flags: .option, state: .editing), .plainText)
        XCTAssertNil(shortcut("\r", code: kVK_Return, flags: .option, state: .preview))
        XCTAssertNil(shortcut("\r", code: kVK_Return, flags: [.option, .command]))
        XCTAssertFalse(ShelfShortcuts.repeats(.plainText))
        XCTAssertFalse(ShelfShortcuts.repeats(.actions))
        XCTAssertFalse(ShelfShortcuts.repeats(.undo))
        XCTAssertEqual(Clip.insertionTitle(canPaste: true, destination: "Notes"), "Paste into Notes")
        XCTAssertEqual(Clip.insertionTitle(canPaste: false, destination: "Notes"), "Copy")
    }

    @MainActor
    func testGlobalShortcutsValidateModifiersAndPersistBothBindings() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        func event(_ flags: NSEvent.ModifierFlags, character: String = "v") throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                          timestamp: 0, windowNumber: 0, context: nil, characters: character,
                                          charactersIgnoringModifiers: character, isARepeat: false, keyCode: UInt16(kVK_ANSI_V)))
        }
        XCTAssertNil(GlobalShortcut(event: try event([])))
        XCTAssertNil(GlobalShortcut(event: try event(.command)))
        XCTAssertNil(GlobalShortcut(event: try event(.shift)))
        XCTAssertNil(GlobalShortcut(event: try event([.option, .shift], character: "\r")))
        let standard = try XCTUnwrap(GlobalShortcut(event: event([.control, .option])))
        let alternate = try XCTUnwrap(GlobalShortcut(event: event([.shift, .command])))
        XCTAssertEqual(standard.label, "⌃⌥V")
        XCTAssertEqual(alternate.label, "⇧⌘V")
        XCTAssertTrue(standard.conflicts(with: .shelf))
        XCTAssertFalse(alternate.conflicts(with: standard))
        XCTAssertNil(fixture.store.preferences.previousShortcut)
        fixture.store.preferences.shelfShortcut = alternate
        fixture.store.preferences.previousShortcut = standard
        let saved = ShelfPreferences.load(from: fixture.defaults)
        XCTAssertEqual(saved.shelfShortcut, alternate)
        XCTAssertEqual(saved.previousShortcut, .shelf)
    }

    @MainActor
    func testCommandQAndEscapeAndEditingGuards() {
        XCTAssertEqual(shortcut("q", flags: .command), .quit)
        XCTAssertEqual(shortcut("q", flags: .command, state: [.editing, .preview]), .quit)
        XCTAssertEqual(shortcut("\u{1b}", code: kVK_Escape), .hide)
        XCTAssertEqual(shortcut("\u{1b}", code: kVK_Escape, state: .searching), .clearSearch)
        XCTAssertEqual(shortcut("\u{1b}", code: kVK_Escape, state: .editing), .resignFocus)
        XCTAssertEqual(shortcut(" ", code: kVK_Space), .preview)
        XCTAssertEqual(shortcut(" ", code: kVK_Space, state: .preview), .preview)
        XCTAssertEqual(shortcut("\u{7f}", code: kVK_Delete), .delete)
        XCTAssertEqual(shortcut("\u{7f}", code: kVK_Delete, state: .editing), nil)
        XCTAssertEqual(shortcut("a"), .insert("a"))
        XCTAssertEqual(shortcut("a", state: .editing), nil)
        XCTAssertEqual(shortcut("A", flags: .shift), .insert("A"))
    }

    @MainActor
    func testShortcutsDoNotRepeatBoardOrDelete() {
        XCTAssertFalse(ShelfShortcuts.repeats(.board(1)))
        XCTAssertFalse(ShelfShortcuts.repeats(.newPinboard))
        XCTAssertFalse(ShelfShortcuts.repeats(.quit))
        XCTAssertFalse(ShelfShortcuts.repeats(.delete))
        XCTAssertTrue(ShelfShortcuts.repeats(.move(1)))
        XCTAssertTrue(ShelfShortcuts.repeats(.insert("a")))
        XCTAssertTrue(ShelfShortcuts.repeats(.hide))
    }

    @MainActor
    func testSelectBoardFollowsChipOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        XCTAssertTrue(store.createBoard(named: "Work"))
        XCTAssertTrue(store.createBoard(named: "Snippets"))
        XCTAssertFalse(store.createBoard(named: "work"))
        XCTAssertFalse(store.createBoard(named: "  "))
        store.selectBoard(number: 1)
        XCTAssertNil(store.boardID)
        store.selectBoard(number: 2)
        XCTAssertEqual(store.boardID, Board.favorites.id)
        store.selectBoard(number: 3)
        XCTAssertEqual(store.history.boards.map(\.name), ["Favorites", "Work", "Snippets"])
        XCTAssertEqual(store.boardID, store.history.boards.dropFirst().first?.id)
        store.selectBoard(number: 4)
        XCTAssertEqual(store.boardID, store.history.boards.last?.id)
        let before = store.boardID
        store.selectBoard(number: 9)
        XCTAssertEqual(store.boardID, before)
        store.removeBoard(Board.favorites.id)
        XCTAssertTrue(store.history.boards.contains(where: { $0.id == Board.favorites.id }))
        let work = try XCTUnwrap(store.history.boards.first(where: { $0.name == "Work" }))
        store.boardID = work.id
        store.removeBoard(work.id)
        XCTAssertNil(store.boardID)
        XCTAssertFalse(store.history.boards.contains(where: { $0.id == work.id }))
        let token = store.createBoardRequest
        store.requestNewBoard()
        XCTAssertEqual(store.createBoardRequest, token + 1)
    }

    @MainActor
    func testCreatingAPinboardKeepsTheShelfOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        let dismissal = PanelDismissal()
        var now = Date()
        dismissal.clock = { now }
        let far = CGPoint(x: 8, y: 8)
        dismissal.setBoardPopover(true)
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []))
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .outsideClick, click: far, windows: []))
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .otherApp, click: nil, windows: []))
        dismissal.setBoardPopover(false)
        XCTAssertFalse(dismissal.boardPopover)
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []), "closing the new-board popover must leave the shelf up")
        now = now.addingTimeInterval(1)
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []))
        dismissal.setBoardPopover(true)
        XCTAssertTrue(store.createBoard(named: "Routes"))
        dismissal.setBoardPopover(false)
        let created = try XCTUnwrap(store.history.boards.last)
        XCTAssertEqual(created.name, "Routes")
        XCTAssertEqual(store.boardID, created.id)
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []))
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .outsideClick, click: far, windows: []))
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .otherApp, click: nil, windows: []))
        now = now.addingTimeInterval(1)
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []))
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .outsideClick, click: far, windows: []))
        let popover = AppWindowFrame(visible: true, frame: CGRect(x: 400, y: 400, width: 260, height: 140))
        let inside = CGPoint(x: 480, y: 460)
        XCTAssertTrue(dismissal.shouldKeepPanel(reason: .outsideClick, click: inside, windows: [popover]))
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .outsideClick, click: far, windows: [popover]))
        let hidden = AppWindowFrame(visible: false, frame: CGRect(x: 0, y: 0, width: 800, height: 800))
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .outsideClick, click: CGPoint(x: 20, y: 20), windows: [hidden]))
        let app = try sourceText(named: "App/FoldApp.swift")
        XCTAssertTrue(app.contains("shouldKeepPanel(reason: .resign"))
        XCTAssertTrue(app.contains("shouldKeepPanel(reason: .outsideClick"))
        let history = try sourceText(named: "Views/HistorySplitView.swift")
        XCTAssertTrue(history.contains("panelDismissal?.setBoardPopover(open)"))
        XCTAssertTrue(history.contains("store.createBoard(named: newName)"))
        dismissal.reset()
        XCTAssertFalse(dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []))
    }

    @MainActor
    func testCommandNWorksAgainAfterCreate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        let focus = store.searchFocusRequest
        XCTAssertTrue(store.createBoard(named: "Routes"))
        let created = try XCTUnwrap(store.history.boards.last)
        XCTAssertEqual(created.name, "Routes")
        XCTAssertEqual(store.boardID, created.id)
        XCTAssertEqual(store.searchFocusRequest, focus)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 22))
        field.setAccessibilityLabel("Search")
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
        root.addSubview(field)
        panel.contentView = root
        ShelfKeyboard.restoreAfterBoardCreation(in: panel)
        XCTAssertTrue(field.refusesFirstResponder)
        XCTAssertFalse(panel.firstResponder === field)
        XCTAssertEqual(shortcut("n", flags: .command, state: []), .newPinboard)
        XCTAssertNil(shortcut("n", flags: .command, state: .editing))
        XCTAssertNil(shortcut("1", flags: .command, state: .editing))
        panel.close()
        let history = try sourceText(named: "Views/HistorySplitView.swift")
        XCTAssertTrue(history.contains("ShelfKeyboard.restoreAfterBoardCreation"))
        let searchSource = try sourceText(named: "Views/ShelfSearchField.swift")
        XCTAssertTrue(searchSource.contains("refusesFirstResponder = true"))
    }

    @MainActor
    func testClearUnpinnedDropsOnlyUnpinnedClips() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        let pinned = sampleClip(preview: "Pinned note", boards: [Board.favorites.id])
        let loose = sampleClip(preview: "Loose note")
        store.change { history in
            history.clips = [loose, pinned]
        }
        XCTAssertEqual(store.history.clips.count, 2)
        store.clearUnpinned()
        XCTAssertEqual(store.history.clips.map(\.id), [pinned.id])
        store.clearUnpinned()
        XCTAssertEqual(store.history.clips.map(\.id), [pinned.id])
    }

    func testClearUsesSameScopedConfirmationInShelfAndSettings() throws {
        let views = try sourceText(in: "Views")
        XCTAssertEqual(views.components(separatedBy: ".confirmHistoryRemoval(scope:").count - 1, 2)
        XCTAssertFalse(views.contains("store.clearUnpinned()"))
        XCTAssertTrue(views.contains("store.canClearFromShelf"))
        XCTAssertTrue(views.contains("ClearLabeledButton"))
        let settings = try sourceText(named: "Views/FoldSettings.swift")
        XCTAssertFalse(views.replacingOccurrences(of: settings, with: "").contains("scaleEffect"))
        XCTAssertFalse(settings.contains("scaleEffect"))
        XCTAssertTrue(settings.contains("History limit"))
        XCTAssertFalse(settings.contains("HistorySplitView("))
        XCTAssertTrue(settings.contains("Open Board"))
        XCTAssertTrue(settings.contains("AddClipsView("))
    }

    func testLabelsDoNotBreakAtHyphensOrMidWord() {
        let font = ShelfLabel.uiFont(size: 13, emphasized: false)
        let shown = ShelfLabel.display("well-known value stays")
        XCTAssertFalse(shown.contains("-"))
        XCTAssertTrue(shown.contains(ShelfLabel.nonBreakingHyphen))
        let token = ShelfLabel.display("well-known")
        let width = ShelfLabel.measure(token, font: font) + 2
        let lines = ShelfLabel.laidOutLines(shown, font: font, width: width, lineLimit: 4)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertTrue(ShelfLabel.wrapsOnlyAtSpaces(shown, font: font, width: width, lineLimit: 4))
        for line in lines {
            XCTAssertFalse(line.contains("-"))
            XCTAssertFalse(line.hasSuffix(ShelfLabel.nonBreakingHyphen))
            XCTAssertFalse(line.contains(" \u{2011}"))
        }
        let ellipsis = ShelfLabel.measure("Alpha…", font: font)
        let longer = ShelfLabel.measure("Alpha Beta…", font: font)
        XCTAssertLessThan(ellipsis, longer)
        XCTAssertEqual(ShelfLabel.fitting("Alpha Beta Gamma", width: ellipsis + 1, font: font), "Alpha…")
        XCTAssertEqual(ShelfLabel.fitting("Alpha Beta Gamma", width: 10_000, font: font), "Alpha Beta Gamma")
        let url = ShelfLabel.fittingURL("https://example.com/docs/guide", width: 10_000, font: font)
        XCTAssertEqual(url, ShelfLabel.display("https://example.com/docs/guide"))
        let narrow = ShelfLabel.fittingURL("https://example.com/docs/guide", width: ShelfLabel.measure("example.com", font: font) + 1, font: font)
        XCTAssertFalse(narrow.hasSuffix("/"))
        XCTAssertTrue(narrow == ShelfLabel.display("example.com") || narrow.contains("…"))
    }

    func testLabelGapIsAtLeastSixPoints() {
        XCTAssertGreaterThanOrEqual(Metrics.labelGap, 6)
        XCTAssertGreaterThanOrEqual(Metrics.chipSpacing, 6)
        let font = ShelfLabel.uiFont(size: 13, emphasized: false)
        for title in ["History", "Favorites", "well-known"] {
            let shown = ShelfLabel.display(title)
            XCTAssertEqual(ShelfLabel.laidOutLines(shown, font: font, width: 10_000, lineLimit: 2), [shown])
        }
    }

    func testShelfDropsHistoryMenuAndHelpOnLabeledControls() throws {
        let views = try sourceText(in: "Views")
        XCTAssertFalse(views.contains(".help("))
        XCTAssertFalse(views.contains("still be available in History"))
        XCTAssertFalse(views.contains("ellipsis.circle"))
        XCTAssertFalse(views.contains("•••"))
        XCTAssertFalse(views.contains("Menu(\"History\""))
        let panel = try sourceText(named: "Views/HistorySplitView.swift")
        XCTAssertEqual(panel.components(separatedBy: "@State private var hoveredID").count - 1, 1)
        XCTAssertEqual(panel.components(separatedBy: "@State private var pressedID").count - 1, 1)
        XCTAssertTrue(panel.contains("var solid = false"))
        XCTAssertTrue(panel.contains(".panelGlass(solid: solid)"))
        XCTAssertTrue(panel.contains("PanelIdentityMarker()"))
        XCTAssertTrue(panel.contains("ScrollView(.horizontal)"))
        let row = try sourceText(named: "Views/ClipPreview.swift")
        let rowStart = try XCTUnwrap(row.range(of: "struct ClipRowView"))
        let rowBody = row[rowStart.lowerBound...]
        XCTAssertFalse(rowBody.contains("@State"))
        XCTAssertTrue(rowBody.contains("HoverPlate(pressed: pressed)"))
        XCTAssertTrue(rowBody.contains("SolidAccent.fill"))
        let plate = try sourceText(named: "Views/GlassStyle.swift")
        let plateStart = try XCTUnwrap(plate.range(of: "struct HoverPlate"))
        let plateEnd = try XCTUnwrap(plate.range(of: "struct FlatCard"))
        let plateBody = plate[plateStart.lowerBound..<plateEnd.lowerBound]
        for banned in ["glassEffect", "Material", "stroke", "border", "shadow", "NSVisualEffect"] {
            XCTAssertFalse(plateBody.localizedCaseInsensitiveContains(banned), banned)
        }
        let cardStart = plateEnd
        let cardEnd = try XCTUnwrap(plate.range(of: "enum SolidAccent"))
        let cardBody = plate[cardStart.lowerBound..<cardEnd.lowerBound]
        XCTAssertFalse(cardBody.contains("glassEffect"))
        XCTAssertFalse(cardBody.contains("stroke"))
        XCTAssertFalse(cardBody.contains(".shadow"))
    }

    private func shortcut(
        _ key: String,
        code: Int = 0,
        flags: NSEvent.ModifierFlags = [],
        state: KeyState = []
    ) -> ShelfShortcut? {
        ShelfShortcuts.match(ShelfKeypress(
            keyCode: UInt16(code),
            characters: key,
            charactersIgnoringModifiers: key,
            modifiers: flags,
            editing: state.contains(.editing),
            queryIsEmpty: !state.contains(.searching),
            previewOpen: state.contains(.preview)
        ))
    }

    private func sourceText(named relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Fold")
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    private func sourceText(in directory: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Fold")
            .appendingPathComponent(directory)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }
}

private struct KeyState: OptionSet {
    var rawValue: Int
    static let editing = KeyState(rawValue: 1)
    static let searching = KeyState(rawValue: 2)
    static let preview = KeyState(rawValue: 4)
}

func sampleClip(preview: String, boards: Set<UUID> = []) -> Clip {
    let id = UUID()
    return Clip(
        id: id,
        digest: id.uuidString,
        matchingDigest: nil,
        payloadID: nil,
        date: Date(timeIntervalSince1970: 1_700_000_000),
        source: "Notes",
        sourceBundleID: nil,
        kind: .text,
        preview: preview,
        detail: "Text",
        thumbnail: nil,
        size: 4,
        boards: boards,
        customName: nil
    )
}
