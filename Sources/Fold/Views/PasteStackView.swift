import AppKit
import SwiftUI

enum PasteStackChrome {
    static let width: CGFloat = 332
    static let headerHeight: CGFloat = 42
    static let emptyBodyHeight: CGFloat = 48
    static let rowHeight: CGFloat = 34
    static let rowSpacing: CGFloat = 2
    static let footerHeight: CGFloat = 44
    static let maxListHeight: CGFloat = 224
    static let noticeHeight: CGFloat = 28

    static func panelHeight(entryCount: Int, notice: Bool = false) -> CGFloat {
        guard entryCount > 0 else {
            return headerHeight + emptyBodyHeight + 12
        }
        let headerHeight = headerHeight + (notice ? noticeHeight : 0)
        let rows = CGFloat(entryCount) * rowHeight + CGFloat(max(entryCount - 1, 0)) * rowSpacing + 8
        let list = min(maxListHeight, rows)
        return headerHeight + list + footerHeight + 4
    }
}

struct PasteStackView: View {
    @ObservedObject var store: ShelfStore
    var canPaste: () -> Bool = { false }
    var pasteEntry: (PasteStackEntry, Bool) -> Void = { _, _ in }
    var pasteNext: (Bool) -> Void = { _ in }
    var interactive = true
    var solid = false
    var frameStore: FrameStore? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var hoveredID: UUID?

    private var items: [ShelfStore.ResolvedStackEntry] { store.stackEntries }
    private var canInsert: Bool { interactive && canPaste() }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: PasteStackChrome.headerHeight)
                .padding(.horizontal, 12)
            if let notice = store.stackNotice, !items.isEmpty {
                message(notice, symbol: "exclamationmark.circle", ink: StatusInk.attention(scheme))
                    .frame(height: PasteStackChrome.noticeHeight)
                    .padding(.horizontal, 12)
            }
            if items.isEmpty {
                emptyBody
                    .padding([.horizontal, .bottom], 10)
            } else {
                queueList
                    .padding(.horizontal, 10)
                footer
                    .frame(height: PasteStackChrome.footerHeight)
                    .padding(.horizontal, 12)
            }
        }
        .frame(width: PasteStackChrome.width)
        .coordinateSpace(name: "stack-canvas")
        .onPreferenceChange(FramePreference.self) { frameStore?.merge($0) }
        .onChange(of: items.map(\.id)) { _, _ in hoveredID = nil }
        .panelGlass(solid: solid)
        .mask(RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous))
        .background { if interactive { PanelCorners() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fold-paste-stack")
    }

    private var header: some View {
        HStack(spacing: Metrics.labelGap) {
            Image(systemName: "square.stack.3d.down.right.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(store.pasteStack.isRecording ? StatusInk.attention(scheme) : SolidAccent.fill)
                .accessibilityHidden(true)
            Text("Paste Stack")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .reportFrame("stack.title", space: "stack-canvas")
            if !items.isEmpty {
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(GlassInk.readable)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .reportFrame("stack.count", space: "stack-canvas")
            }
            Spacer(minLength: 4)
            Button {
                guard interactive else { return }
                store.toggleStackRecording()
            } label: {
                Image(systemName: store.pasteStack.isRecording ? "record.circle.fill" : "record.circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(store.pasteStack.isRecording ? StatusInk.clear(scheme) : GlassInk.color(scheme))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.pasteStack.isRecording ? "Stop Recording" : "Record Copies")
            .reportFrame("stack.record", space: "stack-canvas")

            Button {
                guard interactive else { return }
                store.toggleStackOrder()
            } label: {
                Text(store.pasteStack.order.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(GlassInk.readable)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .reportFrame("stack.order", space: "stack-canvas")

            Button {
                guard interactive else { return }
                store.clearStack()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GlassInk.color(scheme))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Paste Stack")
            .reportFrame("stack.close", space: "stack-canvas")
        }
    }

    private func message(_ text: String, symbol: String, ink: some ShapeStyle) -> some View {
        HStack(spacing: Metrics.labelGap) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ink)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(GlassInk.readable)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var emptyBody: some View {
        Group {
            if let notice = store.stackNotice {
                message(notice, symbol: "exclamationmark.circle", ink: StatusInk.attention(scheme))
            } else {
                message("Copy to queue", symbol: "doc.on.clipboard", ink: GlassInk.readable)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: PasteStackChrome.emptyBodyHeight)
        .background { FlatCard(radius: 12) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .reportFrame("stack.empty", space: "stack-canvas")
    }

    private var queueList: some View {
        let rowsHeight = CGFloat(items.count) * PasteStackChrome.rowHeight
            + CGFloat(max(items.count - 1, 0)) * PasteStackChrome.rowSpacing + 8
        return ScrollView {
            LazyVStack(spacing: PasteStackChrome.rowSpacing) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    PasteStackRow(
                        item: item,
                        position: index + 1,
                        isNext: index == 0,
                        isFirst: index == 0,
                        isLast: index == items.count - 1,
                        hovered: hoveredID == item.id,
                        canPaste: canInsert,
                        onPaste: { plainText in
                            guard interactive else { return }
                            pasteEntry(item.entry, plainText)
                        },
                        onMove: { delta in
                            guard interactive else { return }
                            store.moveStackEntry(entryID: item.id, by: delta)
                        },
                        onRemove: {
                            guard interactive else { return }
                            store.removeFromStack(entryID: item.id)
                        }
                    )
                    .onContinuousHover { phase in
                        guard interactive else { return }
                        switch phase {
                        case .active:
                            hoveredID = item.id
                        case .ended:
                            if hoveredID == item.id { hoveredID = nil }
                        }
                    }
                }
            }
            .padding(4)
        }
        .scrollIndicators(.automatic)
        .frame(height: min(PasteStackChrome.maxListHeight, rowsHeight))
        .background { FlatCard(radius: 12) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .reportFrame("stack.list", space: "stack-canvas")
    }

    private var footer: some View {
        HStack(spacing: Metrics.labelGap) {
            if let shortcut = store.preferences.stackShortcut?.label {
                Text(shortcut)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GlassInk.readable)
                    .lineLimit(1)
                    .reportFrame("stack.shortcut", space: "stack-canvas")
            }
            Spacer(minLength: 4)
            PasteButton(title: canInsert ? "Paste Next" : "Copy Next", returnKey: false) {
                guard interactive else { return }
                pasteNext(false)
            }
            .reportFrame("stack.paste", space: "stack-canvas")
        }
    }
}

private struct PasteStackRow: View {
    let item: ShelfStore.ResolvedStackEntry
    let position: Int
    let isNext: Bool
    let isFirst: Bool
    let isLast: Bool
    let hovered: Bool
    let canPaste: Bool
    let onPaste: (Bool) -> Void
    let onMove: (Int) -> Void
    let onRemove: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 7) {
            Text("\(position)")
                .font(.system(size: 11, weight: isNext ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isNext ? Color.white : GlassInk.color(scheme))
                .frame(width: 20, height: 20)
                .background {
                    Circle().fill(isNext ? SolidAccent.fill : Color.primary.opacity(0.08))
                }
            miniIcon
            Text(item.clip.listTitle)
                .font(.system(size: 12.5, weight: isNext ? .semibold : .regular))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hovered {
                HStack(spacing: 2) {
                    if !isFirst {
                        rowAction(symbol: "chevron.up", label: "Move Up") { onMove(-1) }
                    }
                    if !isLast {
                        rowAction(symbol: "chevron.down", label: "Move Down") { onMove(1) }
                    }
                    rowAction(symbol: "xmark", label: "Remove from Paste Stack", action: onRemove)
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: PasteStackChrome.rowHeight)
        .background {
            if hovered {
                HoverPlate(pressed: false, radius: 8)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onPaste(false) }
        .contextMenu {
            Button(canPaste ? "Paste" : "Copy") { onPaste(false) }
            if item.clip.supportsPlainText {
                Button(canPaste ? "Paste as Plain Text" : "Copy as Plain Text") { onPaste(true) }
            }
            Divider()
            if !isFirst {
                Button("Move Up") { onMove(-1) }
            }
            if !isLast {
                Button("Move Down") { onMove(1) }
            }
            Button("Remove", role: .destructive, action: onRemove)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(position). \(item.clip.listTitle)\(item.clip.isPrivate ? ", Private" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onPaste(false) }
        .accessibilityAction(named: "Remove") { onRemove() }
    }

    @ViewBuilder private var miniIcon: some View {
        if item.clip.isPrivate {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GlassInk.readable)
                .frame(width: 16, height: 16)
        } else if item.clip.kind == .color {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(item.clip.swatch)
                .frame(width: 15, height: 15)
        } else if let data = item.clip.thumbnail, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            Image(systemName: item.clip.kind.symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GlassInk.readable)
                .frame(width: 16, height: 16)
        }
    }

    private func rowAction(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(GlassInk.color(scheme))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
