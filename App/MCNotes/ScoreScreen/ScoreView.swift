import MCNotesCore
import SwiftUI

/// What the score pushes onto the navigation stack.
enum ScoreRoute: Hashable {
    case editor, compare
}

/// The score of an entry (design section 04, and the detail of section 10): full-bleed paper, the
/// title, the systems, and the transport on glass. Two bars per system in compact width, four in regular.
struct ScoreView: View {
    let entryID: UUID

    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var route: ScoreRoute?
    /// The settings to listen to the recording again with, while that happens.
    @State private var relisten: TranscriptionSettings?
    @State private var showsShare = false
    @State private var showsSettings = false
    @State private var deleting: UUID?
    @FocusState private var titleFocused: Bool

    private var regular: Bool { sizeClass == .regular }

    var body: some View {
        if let relisten {
            TranscribingView(
                entryID: entryID, settings: relisten, onDone: { self.relisten = nil }, onCancel: { self.relisten = nil })
        } else if let entry = library.entry(entryID), let piece = entry.piece {
            ScorePage(entry: entry, piece: piece, regular: regular, titleFocused: $titleFocused)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    TransportPanel(piece: piece, regular: regular) { route = .compare }
                }
                .background(.paper)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(item: $route) { route in
                    switch route {
                    case .editor:
                        ScoreEditorView(entryID: entryID)
                    case .compare:
                        // WAVE 3: replace this line with CompareView(entryID: entryID), and enable the
                        // three Compare controls (two below, one in TransportPanel).
                        EmptyView()
                    }
                }
                .sheet(isPresented: $showsShare) { ShareView(entryID: entryID, regularWidth: regular) }
                .sheet(isPresented: $showsSettings) {
                    TranscriptionSettingsView(entryID: entryID, regularWidth: regular) { relisten = $0 }
                }
                .modifier(EntryActions(renaming: .constant(nil), deleting: $deleting))
                .onAppear {
                    engine.balance = 1
                    engine.rate = 1
                    engine.loop = nil
                    engine.load(piece: piece, recording: entry.recording)
                }
                // A new title is the same music: the playback goes on.
                .onChange(of: piece.untitled) { engine.load(piece: piece, recording: entry.recording) }
                .onDisappear { engine.stop() }
        }
    }

    /// Compact: Edit, Share and a menu. Regular: Compare, settings, Share and Edit, as in section 10;
    /// there the title is renamed in place and the sidebar deletes.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if regular {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Compare", systemImage: "waveform") { route = .compare }.tint(.ink).disabled(true)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Transcription settings", systemImage: "slider.horizontal.3") { showsSettings = true }.tint(.ink)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { shareButton }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    route = .editor
                } label: {
                    Label("Edit", systemImage: "pencil").labelStyle(.titleAndIcon).fontWeight(.semibold)
                }
                .tint(.fjord)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit", systemImage: "pencil") { route = .editor }.tint(.ink)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { shareButton }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Compare", systemImage: "waveform") { route = .compare }.disabled(true)
                    Button("Transcription settings", systemImage: "slider.horizontal.3") { showsSettings = true }
                    Button("Rename", systemImage: "character.cursor.ibeam") { titleFocused = true }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = entryID }
                }
                .tint(.ink)
            }
        }
    }

    private var shareButton: some View {
        Button("Share", systemImage: "square.and.arrow.up") { showsShare = true }.tint(.ink)
    }
}

/// The scrolling page: title and systems. The layout is made for the width and kept while the cursor moves.
private struct ScorePage: View {
    let entry: LibraryEntry
    let piece: Piece
    let regular: Bool
    var titleFocused: FocusState<Bool>.Binding

    @Environment(Library.self) private var library
    @State private var width: CGFloat = 0
    @State private var layout: ScoreLayout?
    @State private var title = ""

    /// Regular width: four bars to a system with 60 pt around the score, or two bars with 52 pt where
    /// the column is narrow (beside the library in portrait).
    private var fourBars: Bool { width - 2 * Spacing.regularScoreMargin.upperBound >= 560 }
    private var margin: CGFloat {
        guard regular else { return 14 }
        return fourBars ? Spacing.regularScoreMargin.upperBound : Spacing.regularScoreMargin.lowerBound
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    heading
                    if let layout { ScoreSystems(layout: layout, piece: piece, proxy: proxy) }
                }
                .padding(.horizontal, margin)
                .padding(.bottom, Spacing.s24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: width, initial: true) { makeLayout() }
        .onChange(of: regular) { makeLayout() }
        .onChange(of: piece.untitled) { makeLayout() }
        .onChange(of: entry.title, initial: true) { title = entry.title }
        .onChange(of: titleFocused.wrappedValue) { _, focused in
            if !focused { rename() }
        }
    }

    /// The title, editable in place, and a line under it: the notation's facts in compact width,
    /// the date of the recording in regular width.
    private var heading: some View {
        VStack(spacing: regular ? Spacing.s8 : 6) {
            TextField("Title", text: $title)
                .scoreTitle(regular: regular)
                .foregroundStyle(.ink)
                .multilineTextAlignment(.center)
                .focused(titleFocused)
                .submitLabel(.done)
                .onSubmit { titleFocused.wrappedValue = false }
                .accessibilityAddTraits(.isHeader)
            Eyebrow(
                regular
                    ? "Recorded \(entry.created.formatted(.dateTime.day().month(.wide).year()))"
                    : "\(KeyName.major(piece.fifths)) · \(piece.time.name) · \(piece.barCount == 1 ? "1 bar" : "\(piece.barCount) bars")"
            )
            .monospacedDigit()
        }
        .padding(.top, regular ? 22 : 18)
        .padding(.bottom, regular ? 26 : Spacing.s12)
    }

    private func rename() {
        let new = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.isEmpty {
            title = entry.title
        } else if new != entry.title {
            library.rename(entry.id, to: new)
        }
    }

    private func makeLayout() {
        let available = width - 2 * margin
        guard available > 0 else { return }
        layout = ScoreLayout(
            piece: piece, width: available, barsPerSystem: regular && fourBars ? 4 : 2,
            style: ScoreStyle(
                staffSpace: regular ? StaffSpace.readingRegular : StaffSpace.readingCompact,
                showBarNumbers: true, showTempo: true))
    }
}

/// The systems with the playback cursor. Only this view follows the playback clock.
private struct ScoreSystems: View {
    let layout: ScoreLayout
    let piece: Piece
    let proxy: ScrollViewProxy

    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let position = engine.positionUnits
        // No cursor on a score that has not been played.
        let cursor = engine.isPlaying || position > 0 ? piece.time.cursorUnit(position, reduceMotion: reduceMotion) : nil
        let sounding = engine.isPlaying ? piece.notes.sounding(at: position) : []
        LazyVStack(spacing: 0) {
            ForEach(layout.systems.indices, id: \.self) { index in
                ScoreSystemView(layout: layout, system: index, cursorUnit: cursor, sounding: sounding).id(index)
            }
        }
        .onChange(of: cursor.flatMap { layout.position(ofUnit: $0)?.system }) { _, system in
            guard let system else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(system, anchor: .center) }
        }
    }
}

/// The piece title: Score title (30/36) in compact width, 38/44 in regular width as on the iPad mockup.
private struct ScoreTitle: ViewModifier {
    let regular: Bool
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 38

    func body(content: Content) -> some View {
        if regular {
            content.font(.system(size: size, weight: .semibold, design: .serif)).tracking(-0.015 * size)
        } else {
            content.textStyle(.scoreTitle)
        }
    }
}

private extension View {
    func scoreTitle(regular: Bool) -> some View { modifier(ScoreTitle(regular: regular)) }
}

extension Piece {
    /// The music without its title: what the layout and the playback depend on.
    var untitled: Piece {
        var piece = self
        piece.title = ""
        return piece
    }
}

#if DEBUG
#Preview("Score") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-score-\(UUID().uuidString)"))
    let take = library.newRecordingURL()
    library.add(recording: take.id, duration: 27)
    library.save(.preview, for: take.id)
    return NavigationStack { ScoreView(entryID: take.id) }
        .environment(library)
        .environment(PlaybackEngine())
}
#endif
