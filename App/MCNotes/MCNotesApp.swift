import SwiftUI

@main
struct MCNotesApp: App {
    @State private var library = Library()
    /// The one engine of the app: it holds the piano samples.
    @State private var engine = PlaybackEngine()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(engine)
                .tint(.fjord)
                .preferredColorScheme(.light)
        }
    }
}

extension EnvironmentValues {
    /// Which columns of the root split view show. A screen that needs the whole width (the editor)
    /// sets `.detailOnly` while it is up.
    @Entry var splitColumns: Binding<NavigationSplitViewVisibility> = .constant(.automatic)
}

/// Welcome on the first run, then the library beside the score. In compact width the split view
/// collapses to a stack: library, then score.
struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(Onboarding.seenKey) private var seenWelcome = false
    @State private var selection: UUID?
    /// Regular width: the editor hides the library beside it.
    @State private var columns = NavigationSplitViewVisibility.automatic
    /// The failure of the piano sound has been shown once.
    @State private var engineFailureSeen = false

    var body: some View {
        Group {
            if seenWelcome {
                NavigationSplitView(columnVisibility: $columns) {
                    LibraryView(selection: $selection, isSidebar: sizeClass == .regular)
                        .navigationSplitViewColumnWidth(344)
                } detail: {
                    // A new stack for every entry: what was pushed for the last one goes away.
                    NavigationStack { detail }.id(selection)
                }
                .navigationSplitViewStyle(.balanced)
                .environment(\.splitColumns, $columns)
            } else {
                WelcomeView(onContinue: { seenWelcome = true }) { WelcomeArtwork() }
            }
        }
        .onChange(of: library.entries.map(\.id)) {
            if let selection, library.entry(selection) == nil { self.selection = nil }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding { problem != nil } set: { if !$0 { dismissProblem() } }
        ) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    /// A recording that is not written down yet is written down; otherwise its score.
    @ViewBuilder private var detail: some View {
        if let selection, let entry = library.entry(selection) {
            ZStack {
                if entry.piece == nil {
                    TranscribingView(entryID: selection, onDone: {}, onCancel: { self.selection = nil })
                        .transition(.opacity)
                } else {
                    ScoreView(entryID: selection).transition(.opacity)
                }
            }
            .animation(.default, value: entry.piece == nil)
        } else {
            Color.paper.ignoresSafeArea()
        }
    }

    private var problem: String? {
        library.errorMessage ?? (engineFailureSeen ? nil : engine.failure)
    }

    private func dismissProblem() {
        if library.errorMessage != nil {
            library.errorMessage = nil
        } else {
            engineFailureSeen = true
        }
    }
}
