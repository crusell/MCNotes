import MCNotesCore
import SwiftUI

/// The recordings, each as its opening bars, grouped by date (design section 01).
/// It is the sidebar of the root split view: choosing an entry sets `selection`.
/// Record opens the recording screen and then selects the new take, which is written down.
struct LibraryView: View {
    @Binding var selection: UUID?
    /// Regular width: the library is the sidebar beside the score, with tighter rows.
    var isSidebar = false

    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @State private var width: CGFloat = 0
    @State private var isRecording = false
    @State private var isSearching = false
    @State private var query = ""
    @State private var showsHelp = false
    @State private var renaming: UUID?
    @State private var deleting: UUID?
    @FocusState private var searchFocused: Bool

    /// Margin around the cards.
    private var margin: CGFloat { isSidebar ? 12 : Spacing.cardMargin }

    var body: some View {
        Group {
            if library.entries.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(.snow)
        .safeAreaInset(edge: .bottom, spacing: 0) { recordBar }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The sidebar has no bar of its own: Search and Help are in its title row.
            if !isSidebar {
                if !library.entries.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Search", systemImage: "magnifyingglass", action: toggleSearch).tint(.ink)
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Help", systemImage: "questionmark.circle") { showsHelp = true }
                    }
                    .tint(.ink)
                }
            }
        }
        .sheet(isPresented: $showsHelp) { HelpView(regularWidth: isSidebar) }
        .fullScreenCover(isPresented: $isRecording) {
            RecordingView(
                onFinish: { id in
                    isRecording = false
                    selection = id
                },
                onCancel: { isRecording = false })
        }
        .modifier(EntryActions(renaming: $renaming, deleting: $deleting))
    }

    // MARK: List

    private var list: some View {
        let groups = Self.groups(
            library.entries.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) })
        // A List for its selection and swipe actions; the rows are drawn as the cards of the design.
        return List(selection: $selection) {
            header.plainRow(
                EdgeInsets(
                    top: 4, leading: Spacing.textMargin, bottom: isSidebar ? 14 : 18,
                    trailing: isSidebar ? Spacing.cardMargin : Spacing.textMargin))
            if isSearching {
                searchField.plainRow(EdgeInsets(top: 0, leading: margin, bottom: Spacing.s16, trailing: margin))
            }
            if groups.isEmpty {
                Text("No piece has that title.")
                    .textStyle(.callout)
                    .foregroundStyle(.slate)
                    .plainRow(EdgeInsets(top: 0, leading: Spacing.textMargin, bottom: 0, trailing: Spacing.textMargin))
            }
            ForEach(groups) { group in
                Eyebrow(verbatim: group.title)
                    .accessibilityAddTraits(.isHeader)
                    .plainRow(
                        EdgeInsets(
                            // 16 pt from the card above in the sidebar (its rows end with 6 pt), 18 pt otherwise.
                            top: group.id == groups.first?.id ? 0 : isSidebar ? 10 : Spacing.s8, leading: Spacing.textMargin,
                            bottom: Spacing.s8, trailing: Spacing.textMargin))
                ForEach(group.entries) { entry in
                    IncipitCard(
                        entry: entry, width: width - 2 * margin, isSidebar: isSidebar,
                        isSelected: isSidebar && selection == entry.id
                    )
                    .plainRow(EdgeInsets(top: 0, leading: margin, bottom: isSidebar ? 6 : 10, trailing: margin))
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash") { deleting = entry.id }.tint(.lingon)
                        Button("Rename", systemImage: "pencil") { renaming = entry.id }.tint(.fjord)
                    }
                    .swipeActions(edge: .leading) {
                        if entry.piece == nil {
                            Button("Transcribe", systemImage: "music.note") { selection = entry.id }.tint(.fjord)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
    }

    private var header: some View {
        HStack(spacing: Spacing.s8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Recordings")
                    .textStyle(isSidebar ? .scoreTitle : .display)
                    // 30/40 in the sidebar: the Display line height on the Score title size.
                    .padding(.vertical, isSidebar ? 2 : 0)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                if !isSidebar, !library.entries.isEmpty {
                    Text(summary).textStyle(.footnote).monospacedDigit().foregroundStyle(.stone)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isSidebar {
                // The 40 pt glass buttons of the sidebar mockup, 44 pt to touch. Help is not in the
                // mockup: it is here because the sidebar has no menu.
                GlassEffectContainer(spacing: Spacing.s8) {
                    HStack(spacing: Spacing.s8) {
                        GlassButton(systemImage: "questionmark", label: "Help", diameter: 40) { showsHelp = true }
                            .padding(-2)
                        if !library.entries.isEmpty {
                            GlassButton(systemImage: "magnifyingglass", label: "Search", diameter: 40, action: toggleSearch)
                                .padding(-2)
                        }
                    }
                }
            }
        }
    }

    private func toggleSearch() {
        isSearching.toggle()
        searchFocused = isSearching
        if !isSearching { query = "" }
    }

    /// "5 pieces · 11 minutes of piano"
    private var summary: String {
        let count = library.entries.count
        let minutes = Int((library.entries.reduce(0) { $0 + $1.duration } / 60).rounded())
        let pieces = String(localized: "\(count) pieces")
        let length = minutes < 1 ? String(localized: "under a minute") : String(localized: "\(minutes) minutes")
        return String(localized: "\(pieces) · \(length) of piano")
    }

    private var searchField: some View {
        HStack(spacing: Spacing.s8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.stone)
            TextField("Search titles", text: $query)
                .textStyle(.body)
                .foregroundStyle(.ink)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, Spacing.s12)
        .frame(minHeight: Size.touchTarget)
        .background(.fog, in: .capsule)
    }

    // MARK: Empty state

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 0) {
                header.padding(.top, 4).padding(.horizontal, Spacing.textMargin)
                VStack(spacing: 0) {
                    if width > 2 * 40 {
                        // The mockup's empty grand staff, at a staff space of 6.4.
                        ScoreSystemView(
                            layout: ScoreLayout(
                                piece: Piece(title: ""), width: width - 2 * 40, barsPerSystem: 2,
                                style: ScoreStyle(staffSpace: 6.4), barRange: 0..<2),
                            system: 0
                        )
                        .opacity(0.55)
                        .accessibilityHidden(true)
                    }
                    Text("Nothing written yet")
                        .textStyle(.title)
                        .foregroundStyle(.ink)
                        .padding(.top, 36)
                    Text("Put your \(Device.name) on the piano, press record and play. MCNotes writes it down.")
                        .textStyle(.body)
                        .foregroundStyle(.slate)
                        .padding(.top, Spacing.s8)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
                .padding(.top, isSidebar ? Spacing.s48 : 118)
                .padding(.bottom, Spacing.s24)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Record

    private var recordBar: some View {
        VStack(spacing: Spacing.s16) {
            if library.entries.isEmpty { Eyebrow("Record your first piece") }
            RecordButton(isRecording: false) {
                // The score may be playing beside the library.
                engine.stop()
                isRecording = true
            }
            // 72 pt ring and 54 pt disc in the sidebar.
            .scaleEffect(isSidebar ? 72 / Size.recordRing : 1)
            .frame(width: isSidebar ? 72 : Size.recordRing, height: isSidebar ? 72 : Size.recordRing)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.s8)
        .padding(.bottom, isSidebar ? Spacing.s8 : 0)
        // The list fades out under the button.
        .background(alignment: .bottom) {
            LinearGradient(
                stops: [.init(color: .snow.opacity(0), location: 0), .init(color: .snow, location: 0.62)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: isSidebar ? 150 : 190)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }

    // MARK: Date groups

    struct DateGroup: Identifiable {
        let title: String
        var entries: [LibraryEntry]
        var id: String { title }
    }

    /// The entries, which are newest first, under the heading of when they were recorded.
    static func groups(_ entries: [LibraryEntry], now: Date = Date(), calendar: Calendar = .current) -> [DateGroup] {
        let today = calendar.startOfDay(for: now)
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let (todayTitle, weekTitle, monthTitle) = (
            String(localized: "Today"), String(localized: "Earlier this week"), String(localized: "Earlier this month"))
        var groups: [DateGroup] = []
        for entry in entries {
            let title: String
            if entry.created >= today {
                title = todayTitle
            } else if entry.created >= weekAgo {
                title = weekTitle
            } else if calendar.isDate(entry.created, equalTo: now, toGranularity: .month) {
                title = monthTitle
            } else {
                title = entry.created.formatted(.dateTime.month(.wide).year())
            }
            if groups.last?.title == title {
                groups[groups.count - 1].entries.append(entry)
            } else {
                groups.append(DateGroup(title: title, entries: [entry]))
            }
        }
        return groups
    }
}

private extension View {
    /// A list row without the list's own look: no separator, no background, these insets.
    func plainRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

#if DEBUG
#Preview("Library") {
    @Previewable @State var selection: UUID?
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-library-\(UUID().uuidString)"))
    let written = library.newRecordingURL(), take = library.newRecordingURL()
    library.add(recording: written.id, duration: 27)
    library.save(.preview, for: written.id)
    library.add(recording: take.id, duration: 48)
    return NavigationStack { LibraryView(selection: $selection) }
        .environment(library)
        .environment(PlaybackEngine())
}

#Preview("Library, empty") {
    @Previewable @State var selection: UUID?
    NavigationStack { LibraryView(selection: $selection) }
        .environment(Library(folder: .temporaryDirectory.appending(path: "preview-empty-\(UUID().uuidString)")))
        .environment(PlaybackEngine())
}
#endif
