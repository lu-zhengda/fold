import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct ClipCard: View {
    let clip: Clip
    var topic: String?
    var query = ""
    var canPaste = false
    var drawsFill = true
    var destination: String?
    var privatePayload: Payload?
    var verifying = false
    var reveal: () -> Void = {}
    var copyRecognizedText: (() -> Void)?
    var openLink: (() -> Void)?
    var removeFromBoard: (() -> Void)?
    var inFavorites = false
    let load: () -> Payload?
    let paste: () -> Void
    let copy: () -> Void
    let favorite: () -> Void
    let delete: () -> Void
    @State private var text = ""
    @State private var image: NSImage?
    @State private var files: [URL] = []

    @Environment(\.colorScheme) private var scheme
    private var favoriteOn: Bool { clip.boards.contains(Board.favorites.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(16)
            HStack(spacing: Metrics.labelGap) {
                if AppIcon.image(for: clip.sourceBundleID) != nil {
                    SourceIcon(bundleID: clip.sourceBundleID)
                }
                VStack(alignment: .leading, spacing: 1) {
                    WordFitText(text: clip.listTitle, emphasized: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .reportFrame("card-title")
                    WordFitText(text: "\(clip.source) · \(topic ?? clip.detail) · \(clip.ageText)", size: 11)
                        .foregroundStyle(GlassInk.readable)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .reportFrame("card-meta")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let openLink {
                    CardIcon(symbol: "arrow.up.right.square", tint: nil, label: "Open Link", action: openLink)
                }
                if let copyRecognizedText {
                    CardIcon(symbol: "text.viewfinder", tint: nil, label: canPaste ? "Paste Text from Image" : "Copy Text from Image", action: copyRecognizedText)
                }
                CardIcon(symbol: favoriteOn ? "star.fill" : "star", tint: favoriteOn ? StatusInk.favorite(scheme) : nil, label: favoriteOn ? "Remove from Favorites" : "Add to Favorites", action: favorite)
                if let removeFromBoard, !inFavorites {
                    CardIcon(symbol: "pin.slash", tint: nil, label: "Remove from Board", action: removeFromBoard)
                } else if removeFromBoard == nil {
                    CardIcon(symbol: "trash", tint: nil, label: "Delete Everywhere", action: delete)
                }
                PasteButton(title: Clip.insertionTitle(canPaste: canPaste, destination: destination), action: canPaste ? paste : copy)
                    .layoutPriority(1)
                    .reportFrame("paste")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
        }
        .background { if drawsFill { FlatCard() } }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .reportFrame("card")
        .task(id: clip.storageID) { await loadBody() }
    }

    @ViewBuilder private var content: some View {
        if clip.isPrivate {
            PrivateClipView(clip: clip, payload: privatePayload, verifying: verifying, reveal: reveal)
        } else if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(clip.listTitle)
        } else if clip.kind == .color {
            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(clip.swatch).frame(height: 160)
                Text(clip.listTitle).font(.system(size: 22, weight: .semibold, design: .monospaced))
                if let color = clip.colorValue {
                    Text("\(color.rgbString) · \(color.hslString)")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(GlassInk.readable)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .reportFrame("color-formats")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if clip.kind == .link {
            VStack(spacing: 14) {
                Image(systemName: "globe")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(GlassInk.readable)
                    .frame(width: 64, height: 64)
                URLFitText(url: text.isEmpty ? clip.preview : text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !files.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(files.enumerated()), id: \.offset) { _, url in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable()
                                .frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(highlighted(url.lastPathComponent))
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                Text(url.deletingLastPathComponent().lastPathComponent)
                                    .font(.system(size: 11))
                                    .foregroundStyle(GlassInk.readable)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ScrollView {
                Text(highlighted(text.isEmpty ? clip.preview : text))
                    .font(clip.kind == .code ? .system(size: 12.5, design: .monospaced) : .system(size: 15))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }

    private func highlighted(_ raw: String) -> AttributedString {
        ClipQuery(query).highlighted(raw, onAccent: false)
    }

    private func loadBody() async {
        guard !clip.isPrivate, let payload = load(), let first = payload.items.first else { return }
        switch clip.kind {
        case .image:
            let data = first["public.png"] ?? first["public.jpeg"] ?? first["public.tiff"] ?? clip.thumbnail
            image = data.flatMap(NSImage.init(data:))
        case .files:
            files = payload.items.compactMap { $0["public.file-url"].flatMap { URL(dataRepresentation: $0, relativeTo: nil) } }
            guard files.count == 1, let url = files.first, !url.hasDirectoryPath,
                  let type = UTType(filenameExtension: url.pathExtension),
                  type.conforms(to: .image) || type.conforms(to: .pdf) else { return }
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 640, height: 400), scale: 2, representationTypes: .thumbnail)
            let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            if !Task.isCancelled { image = thumbnail?.nsImage }
        default:
            text = Clipboard.plainText(payload) ?? clip.preview
        }
    }
}

enum AppIcon {
    @MainActor private static let images = NSCache<NSString, NSImage>()

    @MainActor static func image(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let image = images.object(forKey: bundleID as NSString) { return image }
        let icon: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           Bundle(url: url)?.bundleIdentifier == bundleID {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.icon {
            icon = running
        } else { return nil }
        let image = rasterized(icon)
        images.setObject(image, forKey: bundleID as NSString)
        return image
    }

    @MainActor private static func rasterized(_ icon: NSImage) -> NSImage {
        let size = NSSize(width: 64, height: 64)
        var proposed = NSRect(origin: .zero, size: size)
        guard let cg = icon.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return icon }
        let flat = NSImage(cgImage: cg, size: size)
        flat.isTemplate = false
        return flat
    }
}

struct SourceIcon: View {
    var bundleID: String?
    var size: CGFloat = 22

    var body: some View {
        if let image = AppIcon.image(for: bundleID) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

struct CardIcon: View {
    var symbol: String
    var tint: Color?
    var label: String
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? GlassInk.color(scheme))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct PasteButton: View {
    var title: String
    var returnKey = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if returnKey { Image(systemName: "return").font(.system(size: 11, weight: .semibold)) }
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: 202)
            .frame(height: 28)
            .background(Capsule().fill(SolidAccent.fill))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(title)
    }
}

struct ClipThumb: View {
    var clip: Clip
    var onAccent: Bool
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { onAccent || scheme == .dark ? .white : .black.opacity(0.82) }

    var body: some View {
        artwork
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder private var artwork: some View {
        if clip.isPrivate {
            Image(systemName: "lock.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ink)
                .frame(width: 34, height: 34)
                .background((onAccent ? Color.white : Color.primary).opacity(onAccent ? 0.18 : 0.07))
        } else if clip.kind == .color {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(clip.swatch)
        } else if let thumbnail = clip.thumbnail, let image = NSImage(data: thumbnail) {
            Image(nsImage: image).resizable().scaledToFill()
        } else if clip.kind == .files {
            Image(nsImage: NSWorkspace.shared.icon(for: UTType.data)).resizable()
        } else {
            Image(systemName: clip.kind.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ink)
                .frame(width: 34, height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill((onAccent ? Color.white : Color.primary).opacity(onAccent ? 0.18 : 0.07))
                }
        }
    }
}

struct ClipRowView: View {
    var clip: Clip
    var selected: Bool
    var hovered: Bool
    var pressed: Bool
    var search = ClipQuery("")
    var repeated = false
    var stackIndex: Int? = nil
    @Environment(\.colorScheme) private var scheme

    private var ink: Color { selected ? Color.white : Color.primary }
    private var quiet: Color { selected ? Color.white : GlassInk.color(scheme) }

    var body: some View {
        HStack(spacing: 0) {
            ClipThumb(clip: clip, onAccent: selected)
            VStack(alignment: .leading, spacing: 2) {
                Text(search.highlighted(clip.listTitle, onAccent: selected))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink)
                    .reportFrame("title.\(clip.id.uuidString)")
                HStack(spacing: 4) {
                    SourceIcon(bundleID: clip.sourceBundleID, size: 13)
                    Text(search.highlighted(clip.rowDescription(for: search, repeated: repeated), onAccent: selected))
                        .font(.system(size: 11))
                        .foregroundStyle(quiet)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            Spacer(minLength: Metrics.labelGap)
            if let stackIndex {
                Text("\(stackIndex)")
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(selected ? SolidAccent.fill : Color.white)
                    .frame(minWidth: 16, minHeight: 16)
                    .padding(.horizontal, 3)
                    .background(Capsule().fill(selected ? Color.white : SolidAccent.fill))
                    .padding(.trailing, Metrics.labelGap)
            }
            if clip.boards.contains(Board.favorites.id) {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(quiet)
                    .padding(.trailing, Metrics.labelGap)
            } else if !clip.boards.isEmpty {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(quiet)
                    .padding(.trailing, Metrics.labelGap)
            }
            Text(ShelfLabel.display(clip.ageText))
                .font(.system(size: 11))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(quiet)
                .reportFrame("age.\(clip.id.uuidString)")
        }
        .padding(.horizontal, 8)
        .frame(height: Metrics.rowHeight)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(SolidAccent.fill)
            } else if hovered || pressed {
                HoverPlate(pressed: pressed)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clip.listTitle), \(clip.isPrivate ? "Private" : clip.kind.title), from \(clip.source), \(clip.ageText)")
        .accessibilityIdentifier("row.\(clip.id.uuidString)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
