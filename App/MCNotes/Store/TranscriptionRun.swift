import Foundation
import MCNotesCore

/// One recording being written down: the work, and how far it has come. The library keeps it for as long
/// as it runs, so that a screen that is opened again shows the same run instead of starting another.
/// It ends by saving the piece, by `cancel`, or with `failure`.
///
/// What was heard is cached in the library; when the cache fits the noise filter setting
/// and was heard by the current way of listening (`HeardNotes.fits`), the listening
/// is skipped. Nothing else is saved before the last bar has appeared: until then `cancel` leaves the
/// entry, its score and its settings as they were.
@MainActor
@Observable
final class TranscriptionRun {
    /// The settings the score is written with; they are saved together with it.
    let settings: TranscriptionSettings
    private(set) var stage = TranscriptionStage.loading
    /// How much of the recording has been listened to.
    private(set) var fraction = 0.0
    private(set) var noteCount: Int?
    private(set) var piece: Piece?
    /// How much of the piece is shown.
    private(set) var reveal = 0.0
    private(set) var failure: String?
    /// The piece is in the library.
    private(set) var isSaved = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let leave: () -> Void

    /// `animated`: the bars appear one after the other before the piece is saved.
    init(entry: LibraryEntry, settings: TranscriptionSettings, library: Library, animated: Bool) {
        self.settings = settings
        leave = { [weak library] in library?.runs[entry.id] = nil }
        task = Task {
            await work(entry, library: library, animated: animated)
            // Not after `cancel`: a new run may have taken the place.
            if !Task.isCancelled { leave() }
        }
    }

    /// Stops the work. The entry can be written down again at once.
    func cancel() {
        guard let task, !task.isCancelled else { return }
        task.cancel()
        leave()
    }

    private func work(_ entry: LibraryEntry, library: Library, animated: Bool) async {
        var settings = settings
        do {
            let heard = try await listen(to: entry, library: library)
            noteCount = heard.count
            stage = .writing
            // Measured once for a recording, and kept with its settings.
            if settings.beatTrack == nil { settings.beatTrack = await BeatFinder.beats(in: entry.recording) }
            try Task.checkCancellation()
            let piece = Transcriber.piece(from: heard, settings: settings, title: entry.title)
            self.piece = piece
            try await showBars(piece.barCount, animated: animated)
            // Deleted while it was written: nothing to save to.
            guard library.entry(entry.id) != nil else { return }
            // Only now: cancelling was possible until here.
            library.save(piece, settings: settings, for: entry.id)
            isSaved = true
        } catch is CancellationError {
            // Cancelled.
        } catch {
            failure = error.localizedDescription
        }
    }

    /// The notes the model hears in the recording: from the cache, or by listening off the main actor.
    private func listen(to entry: LibraryEntry, library: Library) async throws -> [Note] {
        let filter = settings.filter
        let cached = await library.heardNotes(for: entry.id)
        if settings.usesKeys, let keys = await library.keys(for: entry.id) {
            // Nothing to listen to. After a transcription from the sound, Compare gets the keys back.
            if cached == nil || cached?.filter != nil { await library.useKeys(keys, for: entry.id) }
            try Task.checkCancellation()
            return keys.notes
        }
        if let cached, cached.fits(filter: filter) {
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
    private func showBars(_ count: Int, animated: Bool) async throws {
        if animated {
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
