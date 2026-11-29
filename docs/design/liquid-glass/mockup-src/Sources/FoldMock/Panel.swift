import SwiftUI

/// The Fold shelf: one glass panel. Header (boards, search, pause, settings), history list, preview card.
struct FoldPanel: View {
    var s: PanelState
    var size: CGSize = Metrics.panelSize

    private var selected: MClip? { s.clips.first { $0.id == s.selected } ?? s.clips.first }

    var body: some View {
        VStack(spacing: 0) {
                header.padding(.horizontal, 14).frame(height: 54)
                if let selected {
                    HStack(spacing: 12) {
                        list(selected: selected.id).frame(width: 330)
                        PreviewCard(clip: selected, query: s.query, canPaste: s.canPaste, drawFill: s.drawCardFill)
                            .probe("card")
                    }
                    .padding([.horizontal, .bottom], 12)
                } else {
                    EmptyShelf(searching: !s.query.isEmpty, board: s.board != "History", paused: s.paused)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        .frame(width: size.width, height: size.height)
        .panelGlass()
        // glassEffect draws a soft drop shadow outside its shape; bro's rule is no shadow outside
        // the rounded corners, so mask the panel to its own shape (clipShape alone does not remove
        // it). The real build also clears the window shadow, as toggle's PanelSurface does.
        .mask(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        .probe("panel")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Metrics.labelGap) {
            HStack(spacing: 2) {
                ForEach(Sample.boards, id: \.self) { board in
                    BoardChip(title: board, symbol: Sample.symbol(board), selected: board == s.board)
                }
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .accessibilityLabel("New Pinboard")
            }
            Spacer(minLength: 12)
            SearchField(query: s.query).probe("search")
            HeaderIcon(symbol: s.paused ? "play.fill" : "pause.fill", tint: s.paused ? .orange : nil)
                .accessibilityLabel(s.paused ? "Resume Capture" : "Pause Capture")
            HeaderIcon(symbol: "gearshape").accessibilityLabel("Settings")
        }
    }

    // MARK: List

    private func list(selected: Int) -> some View {
        VStack(spacing: 2) {
            ForEach(s.clips) { clip in
                ClipRow(clip: clip, selected: clip.id == selected,
                        hovered: s.drawHover && s.hovered == clip.id, pressed: s.pressed)
                    .probe("row:\(clip.id)")
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()  // ScrollView in the app; static stack for the render
    }
}

struct BoardChip: View {
    var title: String
    var symbol: String
    var selected: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: selected ? symbol + (symbol == "clock" ? "" : ".fill") : symbol)
                .font(.system(size: 12, weight: .medium))
            Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1).fixedSize()
                .probe("label:chip:\(title)")
        }
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .padding(.horizontal, 10).frame(height: 30)
        .background { if selected { Capsule().fill(Color.primary.opacity(0.10)) } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SearchField: View {
    var query: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            if query.isEmpty {
                Text("Search").font(.system(size: 13)).foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 1) {
                    Text(query).font(.system(size: 13))
                    Rectangle().fill(Color.accentColor).frame(width: 1.5, height: 15)   // caret
                }
            }
            Spacer(minLength: 4)
            if !query.isEmpty {
                Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.tertiary)
                    .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 10).frame(width: 220, height: 30)
        .background(Capsule().fill(Color.primary.opacity(query.isEmpty ? 0.06 : 0.09)))
    }
}

struct HeaderIcon: View {
    var symbol: String
    var tint: Color?
    var body: some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            .foregroundStyle(tint ?? Color.secondary)
            .frame(width: 30, height: 30)
    }
}

// MARK: Rows

struct ClipRow: View {
    var clip: MClip
    var selected: Bool
    var hovered: Bool
    var pressed: Bool
    var body: some View {
        HStack(spacing: 10) {
            Thumb(clip: clip, onAccent: selected).frame(width: 28, height: 28)
            WordFitText(text: clip.title).font(.system(size: 13)).layoutPriority(1)
                .probe("label:title:\(clip.id)")
            Spacer(minLength: Metrics.labelGap)
            if clip.favorite {
                Image(systemName: "star.fill").font(.system(size: 9))
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            } else if !clip.boards.isEmpty {
                Image(systemName: "pin.fill").font(.system(size: 9))
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
            Text(clip.age).font(.system(size: 11)).monospacedDigit().lineLimit(1).fixedSize()
                .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                .probe("label:age:\(clip.id)")
        }
        .padding(.horizontal, 8).frame(height: 40)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(SolidAccent.fill)
            } else if hovered {
                HoverPlate(pressed: pressed).probe("hover")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clip.title), \(clip.kind.rawValue), from \(clip.source), \(clip.age)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct Thumb: View {
    var clip: MClip
    var onAccent: Bool
    var body: some View {
        switch clip.kind {
        case .image:
            PhotoArt().frame(width: 45, height: 28).frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        case .color:
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: clip.hex))
        case .files:
            FileIcon(type: clip.files.first?.type ?? "data").frame(width: 26, height: 26)
        default:
            Image(systemName: clip.kind.symbol).font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill((onAccent ? Color.white : Color.primary).opacity(onAccent ? 0.18 : 0.07)))
        }
    }
}

// MARK: Preview card

struct PreviewCard: View {
    var clip: MClip
    var query: String
    var canPaste: Bool
    var drawFill = true
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(16)
            HStack(spacing: Metrics.labelGap) {
                AppIcon(bundle: clip.bundle).frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    WordFitText(text: clip.title).font(.system(size: 13, weight: .semibold))
                        .probe("label:cardtitle")
                    WordFitText(text: "\(clip.source) · \(clip.detail) · \(clip.age)").font(.system(size: 11)).foregroundStyle(.secondary)
                        .probe("label:meta")
                }
                Spacer(minLength: 12)
                CardIcon(symbol: clip.favorite ? "star.fill" : "star", tint: clip.favorite ? .yellow : nil)
                    .accessibilityLabel(clip.favorite ? "Remove from Favorites" : "Add to Favorites")
                CardIcon(symbol: "trash").accessibilityLabel("Delete")
                PasteButton(title: canPaste ? "Paste" : "Copy").probe("paste")
            }
            .padding(.horizontal, 14).frame(height: 56)
        }
        .background { if drawFill { FlatCard() } }
    }

    @ViewBuilder private var content: some View {
        switch clip.kind {
        case .image:
            PhotoArt().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .code:
            // Code wraps only at spaces (hyphens are non-breaking), so no token is ever cut.
            Text(clip.body.noBreakHyphens).font(.system(size: 12.5, design: .monospaced)).lineSpacing(4)
        case .color:
            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: clip.hex)).frame(height: 180)
                Text(clip.title).font(.system(size: 22, weight: .semibold, design: .monospaced))
            }
        case .link:
            VStack(spacing: 14) {
                Image(systemName: "globe").font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
                    .frame(width: 64, height: 64)
                URLFitText(url: clip.body).font(.system(size: 14)).foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .files:
            VStack(alignment: .leading, spacing: 12) {
                ForEach(clip.files, id: \.name) { f in
                    HStack(spacing: 12) {
                        FileIcon(type: f.type).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(highlighted(f.name)).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
                            Text(f.value).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        case .text:
            Text(highlighted(clip.body)).font(.system(size: 15)).lineSpacing(4)
        }
    }

    /// Search matches get a flat accent tint behind the matched run.
    private func highlighted(_ text: String) -> AttributedString {
        var a = AttributedString(text.noBreakHyphens)
        guard !query.isEmpty else { return a }
        var search = a.startIndex..<a.endIndex
        while let r = a[search].range(of: query, options: .caseInsensitive) {
            a[r].backgroundColor = Color.accentColor.opacity(0.28)
            search = r.upperBound..<a.endIndex
        }
        return a
    }
}

struct CardIcon: View {
    var symbol: String
    var tint: Color?
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint ?? Color.secondary).frame(width: 28, height: 28)
    }
}

struct PasteButton: View {
    var title: String
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Image(systemName: "return").font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).frame(height: 28)
        .background(Capsule().fill(SolidAccent.fill))
        .accessibilityLabel(title)
    }
}

struct EmptyShelf: View {
    var searching: Bool
    var board: Bool
    var paused: Bool
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : board ? "pin" : paused ? "pause.circle" : "clipboard")
                .font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
            Text(searching ? "No Matches" : board ? "Empty" : paused ? "Paused" : "No Clips")
                .font(.system(size: 17, weight: .semibold))
                .probe("label:empty")
        }
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
