import SwiftUI

/// Rename and delete for a library entry: set the id to ask. Used by the library's swipe actions
/// and the score's menu.
struct EntryActions: ViewModifier {
    @Binding var renaming: UUID?
    @Binding var deleting: UUID?

    @Environment(Library.self) private var library
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: renaming) {
                if let renaming { title = library.entry(renaming)?.title ?? "" }
            }
            .alert("Rename", isPresented: isSet($renaming), presenting: renaming) { id in
                TextField("Title", text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty { library.rename(id, to: title) }
                }
            }
            .confirmationDialog(
                "Delete \u{201C}\(deleting.flatMap(library.entry)?.title ?? "")\u{201D}?",
                isPresented: isSet($deleting), titleVisibility: .visible, presenting: deleting
            ) { id in
                Button("Delete", role: .destructive) { library.delete(id) }
            } message: { _ in
                Text("The recording and its score are removed from this \(Device.name).")
            }
    }

    private func isSet(_ id: Binding<UUID?>) -> Binding<Bool> {
        Binding { id.wrappedValue != nil } set: { if !$0 { id.wrappedValue = nil } }
    }
}
