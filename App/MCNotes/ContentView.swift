import SwiftUI

struct ContentView: View {
    @Environment(TakeStore.self) private var store
    @State private var showsHelp = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.takes, id: \.self) { take in
                    NavigationLink(take.deletingPathExtension().lastPathComponent, value: take)
                }
                .onDelete { offsets in offsets.map { store.takes[$0] }.forEach(store.delete) }
                .deleteDisabled(store.isRecording)
            }
            .disabled(store.isRecording)  // the Stop button is on this screen only
            .overlay {
                if store.takes.isEmpty {
                    ContentUnavailableView("No recordings yet", systemImage: "pianokeys", description: Text("Tap Record and play something."))
                }
            }
            .navigationTitle("MCNotes")
            .navigationDestination(for: URL.self) { TakeView(take: $0) }
            .toolbar {
                Button("Help", systemImage: "questionmark.circle") { showsHelp = true }
            }
            .sheet(isPresented: $showsHelp) { HelpView() }
            .safeAreaInset(edge: .bottom) { recordButton }
            .alert("Problem", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
    }

    private var recordButton: some View {
        Button {
            Task { await store.toggleRecording() }
        } label: {
            HStack {
                Image(systemName: store.isRecording ? "stop.fill" : "record.circle")
                if let start = store.recordingStart {
                    Text("Stop  \(Text(start, style: .timer))").monospacedDigit()
                } else {
                    Text("Record")
                }
            }
            .font(.title3.bold())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .padding()
        .background(.bar)
    }
}
