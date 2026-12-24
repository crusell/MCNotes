import MCNotesCore
import SwiftUI

/// Writes a recording down and shows it happening (design section 03): the waveform fills as the
/// recording is listened to, then the bars appear. Push it onto the stack for the entry.
/// The work stops when the view goes away.
///
/// What was heard is cached in the library; when the cache fits the noise filter setting,
/// the listening is skipped and only the writing is shown.
///
/// Nothing is saved before the last bar has appeared: until then Cancel leaves the entry, its score
/// and its settings as they were.
struct TranscribingView: View {
    let entryID: UUID
    /// The settings to write the score with; they are saved together with it. Nil = the entry's own.
    var settings: TranscriptionSettings?
    /// The piece is saved in the library: the caller shows the score.
    let onDone: () -> Void
    let onCancel: () -> Void

    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = TranscriptionStage.loading
    /// How much of the recording has been listened to.
    @State private var fraction = 0.0
    @State private var noteCount: Int?
    @State private var piece: Piece?
    /// How much of the piece is shown.
    @State private var reveal = 0.0
    @State private var levels: [Float] = []
    @State private var failure: String?
    @State private var work: Task<Void, Never>?

    private var entry: LibraryEntry? { library.entry(entryID) }
    private var chosen: TranscriptionSettings { settings ?? entry?.settings ?? TranscriptionSettings() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Writing it down", color: .fjord)
                Text(entry?.title ?? "")
                    .textStyle(.display)
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                    .padding(.top, 6)
                    // Room for two lines, as in the mockup.
                    .frame(minHeight: 86, alignment: .top)
                    .accessibilityAddTraits(.isHeader)
                WaveformView(levels: levels, progress: stage == .writing ? 1 : fraction)
                    .frame(height: 72)
                    .padding(.top, 22)
                HStack {
                    Text(0.0.clockText)
                    Spacer()
                    Text((entry?.duration ?? 0).clockText)
                }
                .textStyle(.footnote)
                .monospacedDigit()
                .foregroundStyle(.stone)
                .padding(.top, Spacing.s8)
                WritingScore(piece: piece, time: chosen.time, reveal: reveal)
                    .padding(.top, 30)
                checklist.padding(.top, 30)
            }
            .padding(.horizontal, Spacing.s24)
            .padding(.top, 28)
            .padding(.bottom, Spacing.s24)
            .centredColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s16) {
                Text("Everything happens on this \(Device.name).\nNothing is uploaded.")
                    .textStyle(.footnote)
                    .foregroundStyle(.stone)
                    .multilineTextAlignment(.center)
                Button(role: .cancel) {
                    work?.cancel()
                    onCancel()
                } label: {
                    Text("Cancel")
                        .textStyle(.headline)
                        .foregroundStyle(.ink)
                        .frame(maxWidth: .infinity, minHeight: Size.primaryButton)
                        .background(.fog, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Spacing.s24)
            .padding(.top, Spacing.s12)
            .padding(.bottom, Spacing.s8)
            .centredColumn()
            // The checklist scrolls under it on a short screen.
            .background(.paper)
        }
        .background(.paper)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let recording = entry?.recording { levels = await RecordingLevels.load(recording) }
        }
        // Not `.task`: opened while a sheet or a swipe is still closing, the screen is told that it
        // disappeared, never that it came back, and the work would stay cancelled. So only Cancel
        // stops it: after Back it finishes on its own and the score is in the library.
        .onAppear {
            if work == nil { work = Task { await transcribe() } }
        }
        .alert("The recording could not be written down", isPresented: .constant(failure != nil)) {
            Button("OK", action: onCancel)
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: Stages

    private enum Progress { case pending, current, done }

    private var checklist: some View {
        let listening: Progress = stage == .writing ? .done : stage == .listening ? .current : .pending
        return VStack(alignment: .leading, spacing: 0) {
            if chosen.filter {
                let cleaning: Progress = stage == .loading || stage == .cleaning ? .current : .done
                row(cleaning, cleaning == .done ? String(localized: "Cleaned up hum and hiss") : String(localized: "Cleaning up hum and hiss"))
                row(listening, heard)
            } else {
                // Without the filter, listening is the first thing that happens.
                row(stage == .loading ? .current : listening, heard)
            }
            row(stage == .writing ? .current : .pending, writing)
        }
        .accessibilityElement(children: .combine)
    }

    private var heard: String {
        guard let noteCount else { return String(localized: "Listening for notes") }
        return String(localized: "Found \(noteCount) notes")
    }

    private var writing: String {
        guard let piece else { return String(localized: "Writing the bars") }
        let bars = piece.barCount
        return String(localized: "Writing bar \(min(Int(reveal * Double(bars)) + 1, bars)) of \(bars)")
    }

    private func row(_ progress: Progress, _ text: String) -> some View {
        HStack(spacing: Spacing.s12) {
            ZStack {
                switch progress {
                case .done:
                    Circle().fill(.fjord)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                case .current:
                    WorkingRing(still: reduceMotion)
                    Circle().fill(.fjord).frame(width: 8, height: 8)
                case .pending:
                    Circle().strokeBorder(.mist, lineWidth: 1.5)
                }
            }
            .frame(width: 24, height: 24)
            Text(text)
                .textStyle(progress == .current ? .headline : .body)
                .monospacedDigit()
                .foregroundStyle(progress == .pending ? .slate : .ink)
        }
        .frame(minHeight: 40)
    }

    // MARK: Work

    private func transcribe() async {
        // A run that was left with Back is still going: it saves, and the score takes this screen's place.
        guard let entry, library.transcribing.insert(entryID).inserted else { return }
        defer { library.transcribing.remove(entryID) }
        var settings = chosen
        do {
            let heard = try await listen(to: entry, filter: settings.filter)
            noteCount = heard.count
            stage = .writing
            // Measured once for a recording, and kept with its settings.
            if settings.beatTrack == nil { settings.beatTrack = await BeatFinder.beats(in: entry.recording) }
            try Task.checkCancellation()
            let piece = Transcriber.piece(from: heard, settings: settings, title: entry.title)
            self.piece = piece
            try await showBars(piece.barCount)
            // Deleted while it was written: nothing to save to.
            guard library.entry(entryID) != nil else { return }
            // Only now: Cancel was possible until here.
            library.save(piece, settings: settings, for: entry.id)
            onDone()
        } catch is CancellationError {
            // Cancel was pressed.
        } catch {
            failure = error.localizedDescription
        }
    }

    /// The notes the model hears in the recording: from the cache, or by listening off the main actor.
    private func listen(to entry: LibraryEntry, filter: Bool) async throws -> [Note] {
        if let cached = await library.heardNotes(for: entry.id), cached.filter == filter {
            try Task.checkCancellation()
            return cached.notes
        }
        let recording = entry.recording
        let (updates, feed) = AsyncStream.makeStream(of: (Double, TranscriptionStage).self, bufferingPolicy: .bufferingNewest(1))
        let work = Task.detached(priority: .userInitiated) {
            defer { feed.finish() }
            return try Transcriber.transcribe(file: recording, filter: filter) { feed.yield(($0, $1)) }
        }
        let heard = try await withTaskCancellationHandler {
            for await (done, now) in updates {
                fraction = done
                stage = now
            }
            return try await work.value
        } onCancel: {
            work.cancel()
        }
        if library.entry(entry.id) != nil { await library.saveTranscription(heard, filter: filter, for: entry.id) }
        try Task.checkCancellation()
        return heard.notes
    }

    /// The bars appear one after the other: a third of a second each, three seconds at most.
    private func showBars(_ count: Int) async throws {
        if !reduceMotion {
            let length = min(Double(count) / 3, 3)
            let start = Date()
            while reveal < 1 {
                try await Task.sleep(for: .milliseconds(16))
                reveal = min(Date().timeIntervalSince(start) / length, 1)
            }
        }
        reveal = 1
        try await Task.sleep(for: .milliseconds(400))
    }
}

/// The mark of the step that is being worked on: an arc going round, so that a long step does not look stuck.
/// `still`: a plain ring, for Reduce Motion.
private struct WorkingRing: View {
    let still: Bool
    @State private var turning = false

    var body: some View {
        if still {
            Circle().strokeBorder(.fjord, lineWidth: 1.5)
        } else {
            ZStack {
                Circle().strokeBorder(.mist, lineWidth: 1.5)
                Circle()
                    .inset(by: 0.75)
                    .trim(from: 0, to: 0.3)
                    .stroke(.fjord, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(turning ? 360 : 0))
                    .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
            }
            .onAppear { turning = true }
        }
    }
}

/// The score area: an empty staff, then the bars of the piece appearing two at a time behind the cursor.
private struct WritingScore: View {
    let piece: Piece?
    let time: TimeSignature
    /// The fraction of the piece that is shown.
    let reveal: Double

    @State private var width = 0.0
    @State private var layout: ScoreLayout?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let layout {
                if piece == nil {
                    ScoreSystemView(layout: layout, system: 0, revealFraction: 0)
                } else {
                    let unit = Double(layout.units.lowerBound) + reveal * Double(layout.units.count)
                    ScoreSystemView(
                        layout: layout, system: layout.position(ofUnit: unit)?.system ?? 0, cursorUnit: unit,
                        revealFraction: reveal)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        .onGeometryChange(for: Double.self) { $0.size.width } action: {
            width = $0
            write()
        }
        .onChange(of: piece) { write() }
        // The checklist says what happens.
        .accessibilityHidden(true)
    }

    private func write() {
        guard width > 0 else { return }
        // No final barline: the piece is not finished while it is being written.
        let style = ScoreStyle(staffSpace: StaffSpace.transcribing, showBarNumbers: true, showFinalBarline: false)
        layout = ScoreLayout(
            piece: piece ?? Piece(title: "", time: time), width: width, barsPerSystem: 2, style: style,
            barRange: piece == nil ? 0..<2 : nil)
    }
}

#Preview("Transcribing") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-transcribing-\(UUID().uuidString)"))
    let take = library.newRecordingURL()
    library.add(recording: take.id, duration: 48)
    return NavigationStack {
        TranscribingView(entryID: take.id, onDone: {}, onCancel: {})
    }
    .environment(library)
}
