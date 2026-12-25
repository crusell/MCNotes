import MCNotesCore
import SwiftUI

/// The settings of one piece (design section 07). Present it with `.sheet`.
/// "Transcribe again" writes the score anew and saves the settings with it: at once from what was
/// heard last time, or, when the recording must be listened to again, through `onListenAgain`.
struct TranscriptionSettingsView: View {
    let entryID: UUID
    /// The presenter is in regular width, where the sheet is a form sheet. (Inside the sheet the width is compact.)
    var regularWidth = false
    /// The sheet is closing and nothing is saved yet: the caller shows `TranscribingView` for the entry
    /// with these settings, which saves them together with the new score.
    let onListenAgain: (TranscriptionSettings) -> Void

    @Environment(Library.self) private var library

    var body: some View {
        if let entry = library.entry(entryID) {
            SettingsSheet(entry: entry, regularWidth: regularWidth, onListenAgain: onListenAgain)
        }
    }
}

private struct SettingsSheet: View {
    let entry: LibraryEntry
    let regularWidth: Bool
    let onListenAgain: (TranscriptionSettings) -> Void

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    /// The choices on screen. They are saved by "Transcribe again", not before.
    @State private var settings: TranscriptionSettings
    @State private var cached: HeardNotes?
    /// A piano's keys were recorded with the take.
    @State private var hasKeys = false
    /// How many notes of the score differ from what the transcription wrote.
    @State private var edits = 0

    init(entry: LibraryEntry, regularWidth: Bool, onListenAgain: @escaping (TranscriptionSettings) -> Void) {
        self.entry = entry
        self.regularWidth = regularWidth
        self.onListenAgain = onListenAgain
        _settings = State(initialValue: entry.settings)
    }

    /// The cached notes fit what is chosen (the keys, or the sound with this noise filter), so nothing has to be listened to.
    private var heard: [Note]? {
        cached.flatMap { $0.fits(filter: hasKeys && settings.usesKeys ? nil : settings.filter) ? $0.notes : nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    VStack(spacing: 0) {
                        if hasKeys {
                            SettingsRow(title: "Notes from the piano keys", detail: "Off: listens to the recording instead") {
                                Toggle("Notes from the piano keys", isOn: $settings.usesKeys).labelsHidden()
                            }
                            RowSeparator()
                        }
                        if settings.beatTrack != nil {
                            SettingsRow(title: "Follow the beat", detail: "The bars follow how it was played") {
                                Toggle("Follow the beat", isOn: $settings.followsBeats).labelsHidden()
                            }
                            RowSeparator()
                        }
                        if let beats = settings.beatsToFollow {
                            // Half or double the tempo is the same beats, worth another note.
                            SettingsRow(
                                title: "One beat is",
                                detail: "Measured: \(Int(beats.track.quarterBPM(unitsPerBeat: beats.unitsPerBeat).rounded())) BPM"
                            ) {
                                menu(Self.beatValues[beats.unitsPerBeat] ?? "") {
                                    Picker("One beat is", selection: $settings.unitsPerBeat) {
                                        Text("Automatic").tag(Int?.none)
                                        ForEach(Self.beatValues.keys.sorted(), id: \.self) {
                                            Text(Self.beatValues[$0] ?? "").tag(Int?.some($0))
                                        }
                                    }
                                }
                            }
                        } else {
                            SettingsRow(title: "Tempo") { TempoStepper(bpm: $settings.bpm) }
                        }
                        RowSeparator()
                        SettingsRow(title: "Time") {
                            menu(settings.time.name) {
                                Picker("Time", selection: $settings.time) {
                                    ForEach(TimeSignature.choices, id: \.self) { Text($0.name) }
                                }
                            }
                        }
                        RowSeparator()
                        SettingsRow(title: "Key", detail: keyIsDetected ? "Detected" : nil) { key }
                        RowSeparator()
                        SettingsRow(title: "Shortest note") {
                            // The design also has 32nd; the grid of the core ends at the sixteenth.
                            SegmentedControl(
                                label: "Shortest note", selection: $settings.shortestNote,
                                segments: [
                                    .init(value: 2, title: "♪", name: String(localized: "Eighth")),
                                    .init(value: 1, title: String(localized: "16th"), name: String(localized: "Sixteenth")),
                                ]
                            )
                            .frame(width: 100)
                        }
                    }
                }
                Card {
                    VStack(spacing: 0) {
                        SettingsRow(title: "Hand split", detail: "Notes below go to the left hand", minHeight: 48) {
                            Text(settings.splitPitch == 60 ? String(localized: "Middle C") : SplitKeyboard.name(settings.splitPitch))
                                .textStyle(.body)
                                .foregroundStyle(.slate)
                        }
                        SplitKeyboard(split: $settings.splitPitch).frame(height: 92)
                    }
                    .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                }
                Card {
                    SettingsRow(title: "Noise filter", detail: "Removes hum, hiss and birdsong") {
                        Toggle("Noise filter", isOn: $settings.filter).labelsHidden()
                    }
                }
            }
            .padding(.horizontal, Spacing.cardMargin)
            .padding(.top, 10)
            .padding(.bottom, Spacing.s24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .tint(.fjord)
        .background(.snow)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(regularWidth ? Radius.sheetRegular : Radius.sheet)
        .presentationSizing(.form)
        .task {
            // Read and compared off the main actor: a long take has many notes.
            hasKeys = library.hasKeys(entry.id)
            let heard = await library.heardNotes(for: entry.id)
            cached = heard
            edits = await Task.detached { [entry] in Self.editCount(entry, heard: heard?.notes) }.value
            // A take from before the beats were measured: measured now, so that the choices are there.
            if settings.beatTrack == nil { settings.beatTrack = await BeatFinder.beats(in: entry.recording) }
        }
    }

    private var header: some View {
        HStack {
            Text("Transcription").textStyle(.title).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            SheetCloseButton { dismiss() }
        }
        .padding(EdgeInsets(top: 14, leading: 20, bottom: 6, trailing: 16))
        .background(.snow)
    }

    private var footer: some View {
        VStack(spacing: Spacing.s12) {
            Text(consequence).textStyle(.footnote).foregroundStyle(.stone).multilineTextAlignment(.center)
            PrimaryButton(entry.piece == nil ? "Transcribe" : "Transcribe again", action: transcribe)
        }
        .padding(.horizontal, Spacing.cardMargin)
        .padding(.top, Spacing.s8)
        .padding(.bottom, Spacing.s8)
        .background(.snow)
    }

    /// What a measured beat can be worth, in sixteenths.
    private static let beatValues = [
        2: String(localized: "Eighth"), 4: String(localized: "Quarter"),
        6: String(localized: "Dotted quarter"), 8: String(localized: "Half"),
    ]

    private var key: some View {
        menu(keyName) {
            Picker("Key", selection: $settings.fifths) {
                Text("Automatic").tag(Int?.none)
                ForEach(KeyName.choices, id: \.self) { Text(KeyName.major($0)).tag(Int?.some($0)) }
            }
        }
    }

    /// A choice that opens a menu: what is chosen, and the arrows that say there is more.
    private func menu(_ chosen: String, @ViewBuilder choices: () -> some View) -> some View {
        Menu {
            choices()
        } label: {
            HStack(spacing: Spacing.s4) {
                Text(chosen)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .medium))
            }
            .textStyle(.body)
            .foregroundStyle(.slate)
            .frame(minHeight: 36)
            // Takes touches over 44 pt without growing the row.
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .padding(.vertical, -4)
    }

    /// Automatic is chosen, as it was for the score that exists: its key is the detected one.
    private var keyIsDetected: Bool {
        settings.fifths == nil && entry.settings.fifths == nil && entry.piece != nil
    }

    private var keyName: String {
        if let fifths = settings.fifths { return KeyName.major(fifths) }
        if keyIsDetected, let piece = entry.piece { return KeyName.major(piece.fifths) }
        return String(localized: "Automatic")
    }

    /// What "Transcribe again" does to the score. (The design keeps the edits whose notes still match;
    /// until the editor can say which those are, they are lost and the text says so.)
    private var consequence: String {
        guard entry.piece != nil else { return "" }
        return edits == 0
            ? String(localized: "Replaces the score.") : String(localized: "Replaces the score. Your \(edits) edits will be lost.")
    }

    private func transcribe() {
        // Beats that are still being measured: the run measures them, and writes from the notes that are kept.
        if let heard, settings.beatTrack != nil || !BeatFinder.isAvailable {
            library.save(Transcriber.piece(from: heard, settings: settings, title: entry.title), settings: settings, for: entry.id)
            dismiss()
        } else {
            dismiss()
            onListenAgain(settings)
        }
    }

    /// How many notes of the score differ from what the last transcription wrote: taken away, added
    /// (one of each at the same time counts once, as a note that was moved), or changed in place.
    private nonisolated static func editCount(_ entry: LibraryEntry, heard: [Note]?) -> Int {
        guard let piece = entry.piece, let heard else { return 0 }
        func content(_ piece: Piece) -> [[Int]: [Int]] {
            Dictionary(
                piece.notes.map { ([$0.start, $0.pitch], [$0.duration, $0.hand == .right ? 0 : 1, $0.spelling ?? 2]) },
                uniquingKeysWith: { first, _ in first })
        }
        let score = content(piece)
        let written = content(Transcriber.piece(from: heard, settings: entry.settings, title: entry.title))
        let removed = written.keys.filter { score[$0] == nil }.count
        let added = score.keys.filter { written[$0] == nil }.count
        let changed = score.filter { note in written[note.key].map { $0 != note.value } ?? false }.count
        return max(removed, added) + changed
    }
}

#Preview("Transcription settings") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-settings-\(UUID().uuidString)"))
    let take = library.newRecordingURL()
    library.add(recording: take.id, duration: 48, settings: TranscriptionSettings(bpm: 72))
    library.save(Piece(title: "First Snow", bpm: 72, fifths: 1), for: take.id)
    return Color.paper
        .sheet(isPresented: .constant(true)) {
            TranscriptionSettingsView(entryID: take.id) { _ in }
        }
        .environment(library)
}
