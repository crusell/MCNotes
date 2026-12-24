import MCNotesCore
import SwiftUI

/// Compare (design sections 06 and 10): the recording above, the transcription below, one cursor.
/// The recording and the score play together; the slider balances them and the segmented control is
/// its three presets. Two bars across in compact width, four in regular.
struct CompareView: View {
    let entryID: UUID

    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var height
    @State private var heard = HeardAudio()
    /// The piece and what was heard, sorted into bars. Made again only when one of them changes.
    @State private var content: CompareContent?
    @State private var balance = 0.5
    @State private var rate = 1.0
    /// The bars that repeat.
    @State private var loop: Range<Int>?
    @State private var firstBar: Int? = 0
    @State private var editing = false
    @State private var bottomInset: CGFloat = 0

    private var regular: Bool { sizeClass == .regular }
    /// A phone on its side: the presets go up in the bar and the rest stands closer, so the bars keep their height.
    private var short: Bool { height == .compact }

    var body: some View {
        if let entry = library.entry(entryID), let piece = entry.piece {
            VStack(spacing: 0) {
                if !regular && !short {
                    presets.padding(.horizontal, Spacing.cardMargin).padding(.bottom, 18)
                }
                Card {
                    CompareLanes(
                        content: content ?? CompareContent(piece: piece, heard: heard), bars: bars(piece), regular: regular,
                        firstBar: $firstBar
                    ) { add($0, to: entry) }
                }
                .padding(.horizontal, regular ? Spacing.regularChromeMargin : Spacing.cardMargin)
                if !regular {
                    BalanceSlider(value: $balance).padding(.horizontal, Spacing.textMargin).padding(.top, short ? 6 : 22)
                }
                CompareTransport(
                    piece: piece, regular: regular, balance: $balance, rate: $rate, loop: $loop, visible: visible(piece)
                )
                .padding(.horizontal, regular ? 40 : Spacing.textMargin)
                .padding(.top, regular ? 54 : short ? 4 : 44)
                // 36 pt from the edge of the screen in compact width, 44 pt in regular.
                .padding(.bottom, short ? 4 : max((regular ? 44 : 36) - bottomInset, Spacing.s12))
            }
            .padding(.top, regular ? Spacing.s20 : short ? 4 : 18)
            .background(Color.snow.ignoresSafeArea())
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(isPresented: $editing) { ScoreEditorView(entryID: entryID) }
            .onChange(of: balance) { engine.balance = balance }
            .onChange(of: rate) { engine.rate = rate }
            .onChange(of: loop) { engine.loop = loopUnits(piece) }
            .onAppear {
                // Also on the way back from the editor, which plays the score alone, as written.
                engine.balance = balance
                engine.rate = rate
                engine.loop = loopUnits(piece)
                engine.load(piece: piece, recording: entry.recording, offset: heard.offset)
                sort()
            }
            // A note was added here, or the editor saved: it saves as it goes away, which may be
            // after this screen has appeared again.
            .onChange(of: piece.untitled) {
                sort()
                reload()
            }
            .onDisappear { engine.stop() }
            .hidesLibrary()
            .task(id: entryID) { await listen(to: entry) }
        }
    }

    /// Regular width: the presets in the middle of the bar, and Edit with its name, as in section 10.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if regular {
            ToolbarItem(placement: .principal) { presets.frame(width: 340) }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = true
                } label: {
                    Label("Edit", systemImage: "pencil").labelStyle(.titleAndIcon).fontWeight(.semibold)
                }
                .tint(.fjord)
            }
        } else {
            if short { ToolbarItem(placement: .principal) { presets.frame(width: 340) } }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit", systemImage: "pencil") { editing = true }.tint(.ink)
            }
        }
    }

    /// Recording, Both, Score: the ends and the middle of the balance.
    private var presets: some View {
        SegmentedControl(
            label: "Listen to",
            selection: Binding { balance < 0.02 ? 0 : balance > 0.98 ? 1 : 0.5 } set: { balance = $0 },
            segments: [
                .init(value: 0, title: String(localized: "Recording")), .init(value: 0.5, title: String(localized: "Both")),
                .init(value: 1, title: String(localized: "Score")),
            ])
    }

    /// The piece, or the recording when it is longer.
    private func bars(_ piece: Piece) -> Int {
        max(piece.barCount, Int((engine.lengthUnits / Double(piece.unitsPerBar)).rounded(.up)))
    }

    private func visible(_ piece: Piece) -> Range<Int> {
        let first = firstBar ?? 0
        return first..<min(first + LaneFrame.across(regular: regular), max(bars(piece), first + 1))
    }

    private func loopUnits(_ piece: Piece) -> Range<Int>? {
        loop.map { $0.lowerBound * piece.unitsPerBar..<$0.upperBound * piece.unitsPerBar }
    }

    /// Reads what the model heard, where the piece starts in the recording, and the shape of the recording.
    private func listen(to entry: LibraryEntry) async {
        // The first note heard is written on beat 1 of bar 1.
        let offset = await library.heardNotes(for: entryID)?.notes.map(\.start).min() ?? 0
        guard !Task.isCancelled else { return }
        if offset != heard.offset {
            heard.offset = offset
            reload()
        }
        if let activations = await library.activations(for: entryID) {
            let regions = await Task.detached(priority: .userInitiated) {
                HeardRegion.find(in: activations, offset: offset)
            }.value
            guard !Task.isCancelled else { return }
            heard.regions = regions
            sort()
        }
        // On the clock of the file, as the cursor and the sound are.
        let shape = await RecordingLevels.load(entry.recording, perSecond: 50)
        guard !Task.isCancelled else { return }
        heard.levels = shape.levels
        heard.levelsPerSecond = shape.perSecond
        sort()
    }

    /// Sorts the piece and what was heard into bars again.
    private func sort() {
        guard let piece = library.entry(entryID)?.piece else { return }
        content = CompareContent(piece: piece, heard: heard)
    }

    /// Gives the engine the piece as it is now, lined up with the recording. The playback goes on.
    private func reload() {
        guard let entry = library.entry(entryID), let piece = entry.piece else { return }
        let wasPlaying = engine.isPlaying
        engine.load(piece: piece, recording: entry.recording, offset: heard.offset)
        if wasPlaying { engine.play() }
    }

    /// Writes a note that was heard into the piece and saves it: `onChange` of the piece does the rest.
    private func add(_ candidate: Candidate, to entry: LibraryEntry) {
        guard var piece = entry.piece else { return }
        piece.add(
            pitch: candidate.pitch, start: candidate.start, duration: candidate.duration,
            hand: candidate.pitch >= entry.settings.splitPitch ? .right : .left)
        library.save(piece, for: entryID)
    }
}

#if DEBUG
/// No cached activations and no audio file: the roll without underlay, and an empty waveform lane.
#Preview("Compare") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-compare-\(UUID().uuidString)"))
    let take = library.newRecordingURL()
    library.add(recording: take.id, duration: 27)
    library.save(.preview, for: take.id)
    return NavigationStack { CompareView(entryID: take.id) }
        .environment(library)
        .environment(PlaybackEngine())
}
#endif
