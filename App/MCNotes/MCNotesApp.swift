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

/// Which columns of the root split view show. Screens that need the whole width (the editor,
/// Compare) hide the library while they are up, with `hidesLibrary()`.
@MainActor
@Observable
final class SplitColumns {
    /// The library shows from the start: an iPad held upright would otherwise open on an empty page.
    var visibility = NavigationSplitViewVisibility.all
    /// How many screens hide the library now.
    @ObservationIgnored private var hiders = 0
    /// What showed before the first of them.
    @ObservationIgnored private var before: NavigationSplitViewVisibility?

    fileprivate func hide() {
        if before == nil { before = visibility }
        hiders += 1
        visibility = .detailOnly
    }

    /// The library returns when the last screen has gone, and not between two of them: on a push or
    /// a pop one screen disappears and the other appears, in either order.
    fileprivate func show() {
        hiders = max(0, hiders - 1)
        Task {
            guard hiders == 0, let before else { return }
            visibility = before
            self.before = nil
        }
    }
}

private struct HidesLibrary: ViewModifier {
    /// Nil in previews.
    @Environment(SplitColumns.self) private var columns: SplitColumns?
    @State private var hiding = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !hiding else { return }
                hiding = true
                columns?.hide()
            }
            .onDisappear {
                guard hiding else { return }
                hiding = false
                columns?.show()
            }
    }
}

extension View {
    /// Regular width: this screen takes the whole width while it is up.
    func hidesLibrary() -> some View { modifier(HidesLibrary()) }
}

/// Welcome on the first run, then the library beside the score. In compact width the split view
/// collapses to a stack: library, then score.
struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @AppStorage(Onboarding.seenKey) private var seenWelcome = false
    @State private var selection: UUID?
    /// Regular width: the editor and Compare hide the library beside them.
    @State private var columns = SplitColumns()
    /// The failure of the piano sound has been shown once.
    @State private var engineFailureSeen = false

    /// A phone on its side is wide on the large models, but it has no room for the layouts of the iPad:
    /// with little height everything is laid out as for compact width.
    private var sizeClass: UserInterfaceSizeClass? { height == .compact ? .compact : width }

    var body: some View {
        Group {
            if seenWelcome {
                NavigationSplitView(columnVisibility: $columns.visibility) {
                    LibraryView(selection: $selection, isSidebar: sizeClass == .regular)
                        .navigationSplitViewColumnWidth(344)
                } detail: {
                    // A new stack for every entry: what was pushed for the last one goes away.
                    NavigationStack { detail }.id(selection)
                }
                .navigationSplitViewStyle(.balanced)
                .environment(columns)
                .environment(\.horizontalSizeClass, sizeClass)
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
