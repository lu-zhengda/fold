import AppKit
import SwiftUI

/// Only an explicit, authenticated reveal supplies a payload to this view.
struct PrivateClipView: View {
    let clip: Clip
    let payload: Payload?
    let verifying: Bool
    let reveal: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let payload {
                revealedBody(payload)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Button("Hide", systemImage: "eye.slash", action: reveal)
                    .accessibilityLabel("Hide private clip now")
            } else {
                Image(systemName: "lock.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(GlassInk.readable)
                    .frame(width: 58, height: 58)
                    .background(Color.primary.opacity(0.06), in: Circle())
                VStack(spacing: 5) {
                    Text(clip.privateKind?.title ?? "Private clip")
                        .font(.system(size: 18, weight: .semibold))
                    Text("Use this clip without showing its contents.")
                        .foregroundStyle(GlassInk.readable)
                        .multilineTextAlignment(.center)
                }
                Button(verifying ? "Verifying…" : "Reveal for 15 seconds", systemImage: "eye", action: reveal)
                    .disabled(verifying)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(payload == nil ? "private.locked" : "private.revealed")
    }

    @ViewBuilder private func revealedBody(_ payload: Payload) -> some View {
        if let data = payload.imageData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
                .accessibilityLabel("Private image")
        } else if clip.kind == .files {
            let names = payload.items.compactMap { item in
                item[NSPasteboard.PasteboardType.fileURL.rawValue].flatMap {
                    URL(dataRepresentation: $0, relativeTo: nil)?.lastPathComponent
                }
            }
            privateText(names.joined(separator: "\n"))
        } else if let text = Clipboard.plainText(payload) {
            privateText(text)
        } else {
            Text("No preview for this format. You can still copy this clip.")
        }
    }

    private func privateText(_ text: String) -> some View {
        ScrollView {
            Text(verbatim: text)
                .font(.system(size: 15, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.disabled)
                .privacySensitive()
        }
    }
}
