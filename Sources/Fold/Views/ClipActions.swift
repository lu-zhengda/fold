import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A drag can only pin a clip inside this running instance. No content leaves the shelf.
struct ClipReference: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.fold.clipboard.reference"))
            .visibility(.ownProcess)
    }
}

struct ClipAction {
    var title: String
    var symbol: String
    var key = ""
    var modifiers: NSEvent.ModifierFlags = .command
    var group = false
    var destructive = false
    var children: [ClipAction] = []
    var run: () -> Void = {}
}

enum ClipActionBuilder {
    static func transformActions(
        for clip: Clip,
        canInsert: Bool,
        transform: @escaping (ClipTransform) -> Void,
        openItem: @escaping () -> Void
    ) -> [ClipAction] {
        let verb = canInsert ? "Paste" : "Copy"
        var items: [ClipAction] = []
        if clip.isPrivate {
            if clip.privateKind == .verificationCode {
                items.append(ClipAction(
                    title: "\(verb) Code Only",
                    symbol: ClipTransform.verificationCode.symbol,
                    key: "\r",
                    modifiers: .option
                ) { transform(.verificationCode) })
            } else if clip.supportsPlainText {
                items.append(ClipAction(
                    title: "\(verb) as Plain Text",
                    symbol: ClipTransform.plainText.symbol,
                    key: "\r",
                    modifiers: .option
                ) { transform(.plainText) })
            }
            return items
        }

        switch clip.kind {
        case .image:
            if clip.hasRecognizedText {
                items.append(ClipAction(
                    title: "\(verb) Text from Image",
                    symbol: ClipTransform.recognizedText.symbol,
                    key: "\r",
                    modifiers: .option
                ) { transform(.recognizedText) })
            }
        case .files:
            let plural = clip.preview.contains("\n")
            items.append(ClipAction(
                title: plural ? "\(verb) File Paths" : "\(verb) File Path",
                symbol: ClipTransform.filePath.symbol,
                key: "\r",
                modifiers: .option
            ) { transform(.filePath) })
            items.append(ClipAction(
                title: "Reveal in Finder",
                symbol: "folder",
                key: "o"
            ) { openItem() })
        case .link:
            items.append(ClipAction(
                title: "\(verb) as Plain Text",
                symbol: ClipTransform.plainText.symbol,
                key: "\r",
                modifiers: .option
            ) { transform(.plainText) })
            items.append(ClipAction(
                title: "Open Link",
                symbol: "safari",
                key: "o"
            ) { openItem() })
            if ClipTransform.canCleanLink(clip.preview) {
                items.append(ClipAction(
                    title: "\(verb) Clean Link",
                    symbol: ClipTransform.cleanLink.symbol
                ) { transform(.cleanLink) })
            }
            items.append(ClipAction(
                title: "\(verb) as Markdown Link",
                symbol: ClipTransform.markdownLink.symbol
            ) { transform(.markdownLink) })
        case .color:
            items.append(ClipAction(
                title: "\(verb) as Plain Text",
                symbol: ClipTransform.plainText.symbol,
                key: "\r",
                modifiers: .option
            ) { transform(.plainText) })
            if let color = clip.colorValue {
                let formats: [(ClipTransform, String)] = [
                    (.colorRGB, "RGB (\(color.rgbString))"),
                    (.colorHSL, "HSL (\(color.hslString))"),
                    (.colorSwiftUI, "SwiftUI")
                ]
                items.append(ClipAction(
                    title: "\(verb) Color As",
                    symbol: "paintpalette",
                    children: formats.map { kind, label in
                        ClipAction(title: label, symbol: kind.symbol) { transform(kind) }
                    }
                ))
            }
        case .text, .code:
            items.append(ClipAction(
                title: "\(verb) as Plain Text",
                symbol: ClipTransform.plainText.symbol,
                key: "\r",
                modifiers: .option
            ) { transform(.plainText) })
            let transforms = ClipTransform.availableTextTransforms(for: clip)
            if !transforms.isEmpty {
                items.append(ClipAction(
                    title: "Transform",
                    symbol: "wand.and.stars",
                    children: transforms.map { kind in
                        ClipAction(title: kind.title, symbol: kind.symbol) { transform(kind) }
                    }
                ))
            }
        }
        return items
    }
}

/// Use the same commands for the keyboard menu and a row's contextual menu.
struct ClipContextActions: View {
    let actions: [ClipAction]

    var body: some View {
        ForEach(actions.indices, id: \.self) { index in
            let action = actions[index]
            if action.group { Divider() }
            if action.children.isEmpty {
                Button(role: action.destructive ? .destructive : nil, action: action.run) {
                    Label(action.title, systemImage: action.symbol)
                }
            } else {
                Menu {
                    ForEach(action.children.indices, id: \.self) { child in
                        let item = action.children[child]
                        Button(action: item.run) { Label(item.title, systemImage: item.symbol) }
                    }
                } label: {
                    Label(action.title, systemImage: action.symbol)
                }
            }
        }
    }
}

struct ActionMenuAnchor: NSViewRepresentable {
    @Binding var presented: Bool
    var actions: [ClipAction]

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        guard presented, !view.scheduled else { return }
        view.scheduled = true
        DispatchQueue.main.async {
            defer { view.scheduled = false; presented = false }
            guard presented, view.window?.isVisible == true, !actions.isEmpty else { return }
            let menu = view.makeMenu(actions)
            menu.popUp(positioning: nil, at: .zero, in: view)
        }
    }

    final class Anchor: NSView {
        var scheduled = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func makeMenu(_ actions: [ClipAction]) -> NSMenu {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for action in actions {
                if action.group { menu.addItem(.separator()) }
                let item = menu.addItem(withTitle: action.title, action: #selector(choose(_:)), keyEquivalent: action.key)
                item.keyEquivalentModifierMask = action.modifiers
                item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
                item.target = self
                item.representedObject = action
                if !action.children.isEmpty { item.submenu = makeMenu(action.children) }
            }
            return menu
        }

        @objc private func choose(_ item: NSMenuItem) {
            guard let action = item.representedObject as? ClipAction else { return }
            DispatchQueue.main.async { action.run() }
        }
    }
}
