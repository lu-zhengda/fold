import SwiftUI

struct AddClipsView: View {
    @ObservedObject var store: ShelfStore
    let board: Board
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var query = ""

    var body: some View {
        let choices = store.clips(matching: nil, query: query).filter { !$0.boards.contains(board.id) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add to \(board.name)").lineLimit(1).font(.headline)
            TextField("Search History", text: $query)
            if choices.isEmpty {
                Text(query.isEmpty ? "All saved clips are already pinned here." : "No matching clips to add.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(choices) { clip in
                            Toggle(isOn: membership(clip.id)) {
                                HStack(spacing: 10) {
                                    ClipThumb(clip: clip, onAccent: false)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(clip.listTitle).font(.body.weight(.medium))
                                        Text(clip.rowDescription(for: ClipQuery(query), repeated: store.repeatedTitles.contains(clip.listTitle)))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                    Spacer()
                                }
                            }
                            .toggleStyle(.checkbox)
                            .frame(height: 38)
                        }
                    }.padding(.horizontal, 4)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(selected.isEmpty ? "Add Clips" : "Add \(selected.count)") {
                    store.add(selected, to: board)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 420, height: 342)
    }

    private func membership(_ id: UUID) -> Binding<Bool> {
        Binding(get: { selected.contains(id) }, set: { value in
            if value { selected.insert(id) } else { selected.remove(id) }
        })
    }
}
